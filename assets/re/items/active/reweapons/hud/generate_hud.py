#!/usr/bin/env python3
"""Generates the re-weapon HUD sprites (charge bar, energy gauge, ammo pips).

Run from anywhere:  python3 generate_hud.py
Output goes next to this script. The colours mirror /re/combat.config:hud.colors; the
fills themselves are drawn by reweaponanimation.lua as polys so they move smoothly, the
sprites here are the frames, glosses and icons around them.

Geometry (pixels, origin = sprite centre; reweaponanimation.lua must agree):
  chargeframe.png  40 x 8   fill area 36 x 4 at (2, 2)
  energyframe.png  32 x 6   fill area 28 x 2 at (2, 2)
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))

OUTLINE = (18, 16, 26, 255)
BACK = (44, 40, 58, 255)
BACK_DARK = (33, 30, 45, 255)
RIM = (86, 80, 108, 255)
CLEAR = (0, 0, 0, 0)


def save(img, name):
    img.save(os.path.join(HERE, name))
    print("wrote", name, img.size)


def frame(w, h, name):
    """Rounded 1px outline, 1px rim, dark inner track with a subtle top shade."""
    img = Image.new("RGBA", (w, h), CLEAR)
    d = ImageDraw.Draw(img)
    d.rectangle([1, 0, w - 2, h - 1], fill=OUTLINE)
    d.rectangle([0, 1, w - 1, h - 2], fill=OUTLINE)
    d.rectangle([1, 1, w - 2, h - 2], fill=RIM)
    d.rectangle([2, 2, w - 3, h - 3], fill=BACK)
    d.line([2, 2, w - 3, 2], fill=BACK_DARK)
    # rim corners back to outline so the frame reads as rounded
    for x, y in ((1, 1), (w - 2, 1), (1, h - 2), (w - 2, h - 2)):
        img.putpixel((x, y), OUTLINE)
    save(img, name)


def gloss(w, h, name, ticks=()):
    """Transparent overlay drawn above the fill: top highlight, bottom shade, tick marks."""
    img = Image.new("RGBA", (w, h), CLEAR)
    d = ImageDraw.Draw(img)
    d.line([2, 2, w - 3, 2], fill=(255, 255, 255, 70))
    if h - 3 > 3:
        d.line([2, h - 3, w - 3, h - 3], fill=(0, 0, 0, 60))
    for t in ticks:
        x = 2 + round((w - 4) * t)
        d.line([x, 2, x, h - 3], fill=(18, 16, 26, 110))
    save(img, name)


def glow(w, h, name):
    """Soft halo behind the charge bar when the charge is full (tinted by the script)."""
    img = Image.new("RGBA", (w, h), CLEAR)
    cx, cy = (w - 1) / 2, (h - 1) / 2
    for y in range(h):
        for x in range(w):
            dx = max(0.0, abs(x - cx) - (w / 2 - 5)) / 5.0
            dy = abs(y - cy) / (h / 2)
            dist = (dx * dx + dy * dy) ** 0.5
            a = max(0.0, 1.0 - dist)
            img.putpixel((x, y), (255, 255, 255, int(150 * a * a)))
    save(img, name)


def diamond(name, fill, core):
    """7x7 secondary-ready indicator."""
    img = Image.new("RGBA", (7, 7), CLEAR)
    for y in range(7):
        for x in range(7):
            m = abs(x - 3) + abs(y - 3)
            if m == 3:
                img.putpixel((x, y), OUTLINE)
            elif m == 2:
                img.putpixel((x, y), fill)
            elif m < 2:
                img.putpixel((x, y), core)
    save(img, name)


def pip(name, body, tip, shade):
    """4x7 ammo pip (a little cartridge)."""
    img = Image.new("RGBA", (4, 7), CLEAR)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 1, 3, 6], fill=OUTLINE)
    d.rectangle([1, 0, 2, 0], fill=OUTLINE)
    d.rectangle([1, 1, 2, 2], fill=tip)
    d.rectangle([1, 3, 2, 5], fill=body)
    img.putpixel((2, 5), shade)
    img.putpixel((2, 4), shade)
    save(img, name)


def main():
    frame(40, 8, "chargeframe.png")
    gloss(40, 8, "chargegloss.png", ticks=(0.25, 0.5, 0.75))
    glow(52, 18, "chargeglow.png")
    frame(32, 6, "energyframe.png")
    gloss(32, 6, "energygloss.png")
    diamond("ready_on.png", (72, 200, 255, 255), (214, 246, 255, 255))
    diamond("ready_off.png", (44, 40, 58, 255), (58, 54, 76, 255))
    pip("ammopip.png", (255, 214, 110, 255), (255, 244, 200, 255), (214, 150, 60, 255))
    pip("ammopip_empty.png", (56, 50, 60, 255), (70, 62, 72, 255), (44, 40, 52, 255))


if __name__ == "__main__":
    main()
