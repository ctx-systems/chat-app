#!/usr/bin/env python3
"""A small client for the App Store Connect API: register the app's bundle IDs, list
apps, builds and bundle IDs, and remove signing certificates a build machine made.

It needs python3 and the openssl command, nothing else. The API key comes from the
environment and is never printed:

  ASC_KEY_ID      the key's ID
  ASC_ISSUER_ID   the issuer ID
  ASC_KEY_PATH    path of the key's .p8 file

  ./ios/scripts/asc.py apps
  ./ios/scripts/asc.py builds --bundle-id org.example.chat
  ./ios/scripts/asc.py bundle-ids
  ./ios/scripts/asc.py register --bundle-id org.example.chat --name "My Chat"
  ./ios/scripts/asc.py revoke-dev-certs --serial 1A2B3C...

Add --dry-run to see the requests without sending them (no key needed).
"""
import argparse
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
# the capabilities each of the three targets needs (see the .entitlements files)
CAPABILITIES = {
    "": ["PUSH_NOTIFICATIONS", "ASSOCIATED_DOMAINS", "APP_GROUPS"],
    ".share": ["APP_GROUPS"],
    ".notifications": ["APP_GROUPS"],
}
DEVELOPMENT_TYPES = ("DEVELOPMENT", "IOS_DEVELOPMENT", "MAC_APP_DEVELOPMENT")


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def der_to_raw(der):
    """An ECDSA signature as openssl writes it (DER: two integers) -> r || s, 32 bytes each."""
    def length(pos):
        first = der[pos]
        if first < 0x80:
            return first, pos + 1
        size = first & 0x7F
        return int.from_bytes(der[pos + 1:pos + 1 + size], "big"), pos + 1 + size

    if der[0] != 0x30:
        raise ValueError("not a DER signature")
    _, pos = length(1)
    parts = []
    for _ in range(2):
        if der[pos] != 0x02:
            raise ValueError("not a DER signature")
        size, pos = length(pos + 1)
        parts.append(int.from_bytes(der[pos:pos + size], "big").to_bytes(32, "big"))
        pos += size
    return b"".join(parts)


def make_token(key_id, issuer_id, key_path, lifetime=600):
    """A signed token (JWT, ES256) for the API, valid for ten minutes."""
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer_id, "iat": now, "exp": now + lifetime, "aud": "appstoreconnect-v1"}
    signing_input = b".".join(
        b64url(json.dumps(part, separators=(",", ":")).encode()) for part in (header, claims)
    )
    signed = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input, capture_output=True, check=False,
    )
    if signed.returncode != 0:
        # openssl's message can quote the file: say only that it failed
        raise SystemExit("asc.py: could not sign with the key in ASC_KEY_PATH")
    return (signing_input + b"." + b64url(der_to_raw(signed.stdout))).decode()


class Client:
    def __init__(self, dry_run):
        self.dry_run = dry_run
        self.token = None

    def _auth(self):
        if self.token is None:
            missing = [n for n in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_PATH") if not os.environ.get(n)]
            if missing:
                raise SystemExit("asc.py: not set: " + ", ".join(missing))
            self.token = make_token(
                os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_PATH"]
            )
        return self.token

    def call(self, method, path, params=None, body=None):
        url = API + path + ("?" + urllib.parse.urlencode(params) if params else "")
        if self.dry_run:
            print("dry run: %s %s" % (method, url))
            if body is not None:
                print(json.dumps(body, indent=2))
            return {"data": []}
        request = urllib.request.Request(url, method=method)
        request.add_header("Authorization", "Bearer " + self._auth())
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            request.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(request, data=data, timeout=60) as response:
                text = response.read()
        except urllib.error.HTTPError as error:
            raise SystemExit("asc.py: %s %s: HTTP %s: %s" % (method, path, error.code, problems(error.read())))
        except urllib.error.URLError as error:
            raise SystemExit("asc.py: %s %s: %s" % (method, path, error.reason))
        return json.loads(text) if text else {}

    def list(self, path, params=None):
        """All items of a list, following the pages."""
        params = dict(params or {}, limit=200)
        items = []
        while True:
            page = self.call("GET", path, params)
            items += page.get("data", [])
            following = page.get("links", {}).get("next")
            if not following:
                return items
            cursor = urllib.parse.parse_qs(urllib.parse.urlparse(following).query).get("cursor")
            if not cursor:
                return items
            params["cursor"] = cursor[0]


def problems(text):
    """The API's error messages, without anything else from the response."""
    try:
        errors = json.loads(text).get("errors", [])
        return "; ".join("%s: %s" % (e.get("title", ""), e.get("detail", "")) for e in errors) or "no detail"
    except (ValueError, AttributeError):
        return "no detail"


def cmd_apps(client, args):
    for app in client.list("/v1/apps", {"fields[apps]": "name,bundleId,sku"}):
        a = app["attributes"]
        print("%s\t%s\t%s\t%s" % (app["id"], a["bundleId"], a["sku"], a["name"]))


def cmd_builds(client, args):
    params = {"sort": "-uploadedDate", "fields[builds]": "version,uploadedDate,processingState,expired"}
    if args.bundle_id:
        apps = client.list("/v1/apps", {"filter[bundleId]": args.bundle_id, "fields[apps]": "bundleId"})
        apps = [a for a in apps if a["attributes"]["bundleId"] == args.bundle_id]
        if not apps and not client.dry_run:
            raise SystemExit("asc.py: no app with bundle ID " + args.bundle_id)
        params["filter[app]"] = apps[0]["id"] if apps else "APP_ID"
    builds = client.call("GET", "/v1/builds", dict(params, limit=args.limit)).get("data", [])
    for build in builds:
        a = build["attributes"]
        print("%s\t%s\t%s%s" % (a["version"], a["uploadedDate"], a["processingState"], "\texpired" if a["expired"] else ""))


def cmd_bundle_ids(client, args):
    for item in client.list("/v1/bundleIds", {"fields[bundleIds]": "identifier,name,platform"}):
        a = item["attributes"]
        print("%s\t%s\t%s\t%s" % (item["id"], a["identifier"], a["platform"], a["name"]))


def cmd_register(client, args):
    """Registers the app's bundle ID and those of its two extensions, with their capabilities.
    What exists already is left alone. The app group itself is made by the signed build
    (the API has no call for it)."""
    existing = {}
    for item in client.list("/v1/bundleIds", {"filter[identifier]": args.bundle_id, "fields[bundleIds]": "identifier"}):
        existing[item["attributes"]["identifier"]] = item["id"]
    for suffix, capabilities in CAPABILITIES.items():
        identifier = args.bundle_id + suffix
        if identifier in existing:
            print("exists: " + identifier)
            resource_id = existing[identifier]
            have = client.list("/v1/bundleIds/%s/bundleIdCapabilities" % resource_id)
            have = {c["attributes"]["capabilityType"] for c in have}
        else:
            created = client.call("POST", "/v1/bundleIds", body={"data": {
                "type": "bundleIds",
                "attributes": {
                    "identifier": identifier,
                    "name": (args.name + suffix.replace(".", " ")).strip(),
                    "platform": "IOS",
                },
            }})
            resource_id = created.get("data", {}).get("id", "BUNDLE_ID") if not client.dry_run else "BUNDLE_ID"
            have = set()
            print("registered: " + identifier)
        for capability in capabilities:
            if capability in have:
                continue
            client.call("POST", "/v1/bundleIdCapabilities", body={"data": {
                "type": "bundleIdCapabilities",
                "attributes": {"capabilityType": capability},
                "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": resource_id}}},
            }})
            print("  enabled: " + capability)


def cmd_revoke_dev_certs(client, args):
    """Removes development certificates by serial number: the ones a build machine made for
    one build and can never use again. Any other kind of certificate is left alone."""
    wanted = {s.strip().upper().lstrip("0") for s in args.serial if s.strip()}
    if not wanted:
        return
    certificates = client.list("/v1/certificates", {"fields[certificates]": "serialNumber,certificateType"})
    for certificate in certificates:
        a = certificate["attributes"]
        if a["serialNumber"].upper().lstrip("0") not in wanted:
            continue
        if a["certificateType"] not in DEVELOPMENT_TYPES:
            print("kept (not a development certificate): " + a["certificateType"])
            continue
        client.call("DELETE", "/v1/certificates/" + certificate["id"])
        print("removed a development certificate")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dry-run", action="store_true", help="show the requests, send nothing")
    commands = parser.add_subparsers(dest="command", required=True)

    commands.add_parser("apps", help="list the apps").set_defaults(run=cmd_apps)

    builds = commands.add_parser("builds", help="list the newest builds")
    builds.add_argument("--bundle-id", help="only this app's builds")
    builds.add_argument("--limit", type=int, default=20)
    builds.set_defaults(run=cmd_builds)

    commands.add_parser("bundle-ids", help="list the registered bundle IDs").set_defaults(run=cmd_bundle_ids)

    register = commands.add_parser("register", help="register the app's bundle IDs")
    register.add_argument("--bundle-id", required=True)
    register.add_argument("--name", required=True, help="a description, only shown to the developer")
    register.set_defaults(run=cmd_register)

    revoke = commands.add_parser("revoke-dev-certs", help="remove development certificates by serial number")
    revoke.add_argument("--serial", action="append", default=[], required=True)
    revoke.set_defaults(run=cmd_revoke_dev_certs)

    args = parser.parse_args()
    args.run(Client(args.dry_run), args)


if __name__ == "__main__":
    main()
