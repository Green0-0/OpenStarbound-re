#!/usr/bin/env python3
"""Small white effect sprites tinted at draw time (drawable colour) by the legendary
trait draw scripts: soft glow, ring, spark, mote. python3 generate_fx.py (needs Pillow)."""
import math
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))


def quantise(a, levels):
    return int(round(a * levels) / levels * 255)


def glow(size=32, levels=7):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    c = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c) / (size / 2.0)
            a = max(0.0, 1.0 - d) ** 1.6
            if a > 0.02:
                img.putpixel((x, y), (255, 255, 255, quantise(a, levels)))
    return img


def ring(size=32, thickness=1.6):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    c = (size - 1) / 2.0
    r = size / 2.0 - 2.0
    for y in range(size):
        for x in range(size):
            d = abs(math.hypot(x - c, y - c) - r)
            if d <= thickness:
                a = 1.0 if d <= thickness * 0.5 else 0.55
                img.putpixel((x, y), (255, 255, 255, int(a * 255)))
    return img


def spark():
    rows = ["..w..", "..w..", "wwwww", "..w..", "..w.."]
    img = Image.new("RGBA", (5, 5), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == "w":
                img.putpixel((x, y), (255, 255, 255, 255 if (x == 2 and y == 2) or (1 <= x <= 3 and 1 <= y <= 3) else 170))
    return img


def mote():
    img = Image.new("RGBA", (3, 3), (0, 0, 0, 0))
    for (x, y) in ((1, 0), (0, 1), (1, 1), (2, 1), (1, 2)):
        img.putpixel((x, y), (255, 255, 255, 255 if (x, y) == (1, 1) else 150))
    return img


if __name__ == "__main__":
    for name, img in (("glow", glow()), ("ring", ring()), ("spark", spark()), ("mote", mote())):
        img.save(os.path.join(HERE, name + ".png"))
        print("wrote", name + ".png", img.size)
