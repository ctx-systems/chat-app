#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Webfish
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Generates every icon in webfish/overlay/ from webfish/logo-src.jpg.

Run from the repository root:  python3 webfish/make-icons.py   (needs Pillow)
The source is a flat JPEG, so the transparent whale is cut out by colour. Replace this with the
designer's vector artwork when it exists; the output paths stay the same.
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "overlay"
src = Image.open(ROOT / "logo-src.jpg").convert("RGB")
TEAL = src.getpixel((8, 8))
L = Image.LANCZOS


def cutouts():
    """(whale in colour on transparent, white silhouette of the dark parts on transparent)"""
    colour = Image.new("RGBA", src.size)
    mono = Image.new("RGBA", src.size)
    cp, mp = colour.load(), mono.load()
    sp = src.load()
    for y in range(src.height):
        for x in range(src.width):
            r, g, b = sp[x, y]
            d = ((r - TEAL[0]) ** 2 + (g - TEAL[1]) ** 2 + (b - TEAL[2]) ** 2) ** 0.5
            a = max(0, min(255, int((d - 18) / 22 * 255)))
            cp[x, y] = (r, g, b, a)
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            m = max(0, min(255, int((120 - lum) / 40 * 255)))
            mp[x, y] = (255, 255, 255, m)
    box = colour.getbbox()
    return colour.crop(box), mono.crop(box)


WHALE, MONO = cutouts()


def square(n):
    return src.resize((n, n), L)


def centred(img, n, fill, bg=(0, 0, 0, 0)):
    """img scaled so its longest side is fill*n, centred on an n*n canvas"""
    canvas = Image.new("RGBA", (n, n), bg)
    s = fill * n / max(img.size)
    im = img.resize((max(1, round(img.width * s)), max(1, round(img.height * s))), L)
    canvas.alpha_composite(im, ((n - im.width) // 2, (n - im.height) // 2))
    return canvas


def save(img, rel):
    p = OUT / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    img.save(p)


# Flutter assets (shown inside the app)
for f in ("logo", "logo_standalone", "logo_font"):
    save(square(1024), f"assets/logo/img/{f}.png")
save(centred(WHALE, 1024, 0.9), "assets/logo/img/logo_foreground.png")
save(centred(MONO, 1024, 0.9), "assets/logo/img/logo_mono.png")
save(Image.new("RGB", (1024, 1024), TEAL), "assets/logo/img/logo_background.png")
for f in ("logo_mini", "logo_font_mini"):
    save(square(256), f"assets/logo/mini/{f}.png")
save(centred(MONO, 256, 0.9), "assets/logo/mini/logo_mono_mini.png")

# Web
for n in (16, 32, 48, 192, 512):
    save(square(n), f"web/icons/Icon-{n}.png")
for n in (192, 512):
    save(centred(WHALE, n, 0.6, TEAL + (255,)).convert("RGB"), f"web/icons/Icon-maskable-{n}.png")
save(square(32), "web/favicon.png")

# Android (mdpi = 1x)
RES = "android/app/src/main/res"
for dpi, k in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
    save(square(round(48 * k)), f"{RES}/mipmap-{dpi}/ic_launcher.png")
    n = round(108 * k)
    save(centred(WHALE, n, 0.92), f"{RES}/drawable-{dpi}/ic_launcher_foreground.png")
    save(centred(MONO, n, 0.92), f"{RES}/drawable-{dpi}/ic_launcher_monochrome.png")
    save(Image.new("RGB", (n, n), TEAL), f"{RES}/drawable-{dpi}/ic_launcher_background.png")
    save(centred(MONO, round(24 * k), 1.0), f"{RES}/drawable-{dpi}/notifications_icon.png")
    save(centred(WHALE, round(177 * k), 0.8), f"{RES}/drawable-{dpi}/splash.png")
print("teal", TEAL, "whale", WHALE.size)
