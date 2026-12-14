#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Webfish
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Puts the product name in the visible strings of every language (called by apply.sh, step 5).

    python3 webfish/brand-strings.py "<app name>"      (from the repository root)

- "FluffyChat" in a value becomes the app name, also in a form a language bends it ("FluffyChatu",
  "FluffyChatista") and next to letters of a script without word boundaries (Japanese, Korean).
  Keys are left alone: ARB keys such as newMessageInFluffyChat are code, not text.
- A text that still points at FluffyChat's website, or that spells the name in a way we cannot find
  (another script), is dropped from that language, which then shows the English text.
- The invite message, which sends people to fluffychat.im, is our own text in English and Dutch.
"""
import glob
import json
import re
import sys

name = sys.argv[1]
# FluffyChat, Fluffychat, "Fluffy Chat", and a word ending a language adds to it
NAME = re.compile(r"fluffy[ -]?chat\w*", re.I)
URL = re.compile(r"fluffy\.?chat\.im|fluffy\.chat", re.I)

OWN = {
    "intl_en.arb": {
        "inviteText": "{username} invited you to " + name + ".\n1. Install the app\n2. Sign in\n3. Open the invite link:\n{link}",
    },
    "intl_nl.arb": {
        "inviteText": "{username} heeft je uitgenodigd voor " + name + ".\n1. Installeer de app\n2. Log in\n3. Open deze uitnodigingslink:\n{link}",
    },
}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def save(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=4)
        f.write("\n")


def texts(data):
    return {k: v for k, v in data.items() if not k.startswith("@") and isinstance(v, str)}


files = sorted(glob.glob("lib/l10n/*.arb"))
# the keys whose English text names the app: in another language they must name it too
named = {k for k, v in texts(load("lib/l10n/intl_en.arb")).items() if NAME.search(v)}
dropped = 0
for path in files:
    data = load(path)
    base = path.rsplit("/", 1)[-1]
    for key, value in texts(data).items():
        if base in OWN and key in OWN[base]:
            data[key] = OWN[base][key]
            continue
        new = NAME.sub(name, value)
        if URL.search(value) or (key in named and name not in new and base != "intl_en.arb"):
            del data[key]
            dropped += 1
            continue
        data[key] = new
    save(path, data)

left = [
    (p, k)
    for p in files
    for k, v in texts(load(p)).items()
    if re.search(r"fluffy|ko-fi\.com", v, re.I)
]
if left:
    sys.exit("webfish/brand-strings.py: FluffyChat is still in the text: %s" % left[:5])
print("webfish/brand-strings.py: %d languages, %d texts left to the English one" % (len(files), dropped))
