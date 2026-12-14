#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Webfish
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Draws the placeholder iPhone icon (two speech bubbles on a dark blue square) and writes
every size the app needs into webfish/overlay/ios/, from where apply.sh copies it into the
build. Nothing is taken from other artwork: replace it when there is a real logo.

Needs Pillow. Run from the repository root:   python3 webfish/make-ios-icon.py
"""
import json
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
UPSTREAM = os.path.join(HERE, "..", "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
OUT = os.path.join(HERE, "overlay", "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")

SIZE = 1024
SCALE = 4  # drawn four times as large, then scaled down, for smooth edges
TOP, BOTTOM = (38, 56, 104), (22, 32, 64)  # background, top to bottom
BACK, FRONT = (120, 146, 214), (255, 255, 255)  # the two bubbles


def bubble(draw, box, colour, tail):
    """A rounded rectangle with a small tail at the bottom, on the left or the right."""
    left, top, right, bottom = [v * SCALE for v in box]
    radius = (bottom - top) * 0.32
    draw.rounded_rectangle((left, top, right, bottom), radius=radius, fill=colour)
    reach = 90 * SCALE
    if tail == "left":
        points = [(left + radius, bottom - 4 * SCALE), (left + radius + reach, bottom - 4 * SCALE),
                  (left + radius * 0.55, bottom + reach * 0.85)]
    else:
        points = [(right - radius, bottom - 4 * SCALE), (right - radius - reach, bottom - 4 * SCALE),
                  (right - radius * 0.55, bottom + reach * 0.85)]
    draw.polygon(points, fill=colour)


def draw_icon():
    full = SIZE * SCALE
    image = Image.new("RGB", (full, full))
    draw = ImageDraw.Draw(image)
    for y in range(full):
        t = y / (full - 1)
        draw.line([(0, y), (full, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    bubble(draw, (372, 236, 812, 536), BACK, "right")
    bubble(draw, (212, 432, 692, 752), FRONT, "left")
    # three dots in the front bubble
    for i in range(3):
        cx, cy, r = (352 + i * 100) * SCALE, 592 * SCALE, 30 * SCALE
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=TOP)
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    icon = draw_icon()
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(UPSTREAM, "Contents.json")) as contents:
        entries = json.load(contents)["images"]
    for entry in entries:
        pixels = round(float(entry["size"].split("x")[0]) * int(entry["scale"].rstrip("x")))
        # no transparency: the App Store refuses an icon that has it
        icon.resize((pixels, pixels), Image.LANCZOS).save(os.path.join(OUT, entry["filename"]), optimize=True)
    print("make-ios-icon.py: wrote %d files to %s" % (len({e["filename"] for e in entries}), os.path.relpath(OUT)))


if __name__ == "__main__":
    main()
