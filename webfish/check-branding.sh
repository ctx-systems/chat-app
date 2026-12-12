#!/bin/sh
# SPDX-FileCopyrightText: 2026 Webfish
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Fails when "FluffyChat" (or its donation, help, website or issue links and pictures) would show up
# in what a user of the app sees. Applies the overlay to a copy of the tree, as a build does, and reads
# the result: so a FluffyChat update that brings a new text, screen or link is caught on its pull request.
# Needs no Flutter. Run from anywhere:   ./webfish/check-branding.sh
#
# What stays, on purpose (the AGPL asks for it): the licence, the copyright headers, and the line in
# the About dialog marked "webfish: attribution". Technical identifiers (package names, the
# im.fluffychat URL scheme, ARB keys) are not text a user sees; the few upstream web addresses the
# app still calls in the background are listed in ALLOWED_ENDPOINTS below, so a new one is noticed.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

(cd "$ROOT" && tar --exclude=./.git --exclude=./build --exclude=./.dart_tool -cf - .) | tar -xf - -C "$WORK"
cd "$WORK"
PROBE="Probe Chat Name"
WEBFISH_APP_NAME="$PROBE" WEBFISH_HOMESERVER="chat.example.org" sh webfish/apply.sh >/dev/null

python3 -I - "$PROBE" <<'PY'
import glob
import json
import os
import re
import sys

probe = sys.argv[1]
problems = []

BRAND = re.compile(r"fluffy[ -]?chat|fluffy\.chat|ko-fi\.com|krille-chan", re.I)

# 1. Every text in every language
for path in sorted(glob.glob("lib/l10n/*.arb")):
    with open(path, encoding="utf-8") as f:
        for key, value in json.load(f).items():
            if not key.startswith("@") and isinstance(value, str) and BRAND.search(value):
                problems.append("%s: text '%s' says FluffyChat: %s" % (path, key, value[:60]))
with open("lib/l10n/intl_en.arb", encoding="utf-8") as f:
    if probe not in json.load(f)["inviteText"]:
        problems.append("lib/l10n/intl_en.arb: the app name is not in the English texts")

# 2. The web shell and the manifests
for path in ["web/index.html", "web/manifest.json", "web/config.json",
             "android/app/src/main/AndroidManifest.xml"]:
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if re.search(r"fluffy[ -]?chat\b", line, re.I) and not re.search(r"im\.fluffychat|chat\.fluffy", line):
                problems.append("%s:%d: %s" % (path, n, line.strip()[:80]))

# 3. Texts and links written in the code. Upstream web addresses the app calls without showing them.
ALLOWED_ENDPOINTS = [
    "push.fluffychat.im",      # push gateway: needs a gateway of our own (README, "Not done yet")
    "crash.fluffy.chat",       # crash reports: switched off in the settings
    "krille-chan/fluffychat/refs/heads/main/recommended_homeservers.json",  # server picker, not shown with a preset server
]
IDENTIFIER = re.compile(r"package:fluffychat/|im\.fluffychat|chat\.fluffy\.fluffychat|fluffychat_(push|sync|download_cache)|sharemedia-|chat\.fluffy\.")
for path in glob.glob("lib/**/*.dart", recursive=True):
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            code = line.strip()
            if code.startswith(("//", "import ", "export ", "part ")) or "webfish: attribution" in code:
                continue
            for literal in re.findall(r"'[^']*'|\"[^\"]*\"", line):
                if BRAND.search(literal) and not IDENTIFIER.search(literal) \
                        and not any(a in literal for a in ALLOWED_ENDPOINTS):
                    problems.append("%s:%d: %s" % (path, n, literal[:80]))

# 4. The post-update dialog, the banner and the mascot
with open("lib/utils/show_update_snackbar.dart", encoding="utf-8") as f:
    update = f.read()
for word in ["showDialog", "launchUrlString", "banner.png", "possibleByYou", "updateInstalled"]:
    if word in update:
        problems.append("lib/utils/show_update_snackbar.dart: the update dialog is back (%s)" % word)
for path in glob.glob("assets/logo/*/banner.png") + glob.glob("assets/logo/*/mascot.png"):
    problems.append("%s: FluffyChat's picture is still in the app" % path)
for path in glob.glob("lib/**/*.dart", recursive=True):
    with open(path, encoding="utf-8") as f:
        if re.search(r"assets/logo/\w+/(banner|mascot)\.png", f.read()):
            problems.append("%s: uses FluffyChat's banner or mascot picture" % path)

# 5. What must stay: the licence, the headers, the attribution in About
for path, needle in [("LICENSE", "GNU AFFERO"), ("lib/main.dart", "Contributors to FluffyChat"),
                     ("lib/utils/platform_infos.dart", "webfish: attribution")]:
    with open(path, encoding="utf-8") as f:
        if needle not in f.read():
            problems.append("%s: lost '%s' (the licence asks for it)" % (path, needle))

if problems:
    print("FluffyChat shows in the app (see webfish/check-branding.sh):")
    for p in problems:
        print("  " + p)
    sys.exit(1)
print("check-branding: no FluffyChat text, link or picture in the app; licence and attribution still there")
PY
