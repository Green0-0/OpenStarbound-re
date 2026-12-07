#!/usr/bin/env python3
"""Generates the small sprites used by the gun abilities:
  markreticle.png  bracket reticle drawn on enemies tagged by Ricochet Mark (17x17)
  markpip.png      one ricochet charge (3x3)
  casing.png       ejected brass casing particle (3x2)
  shell.png        ejected shotgun shell particle (4x2)
Run from anywhere:  python3 generate_gun_art.py
"""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUTLINE = (30, 20, 16, 255)
GOLD_L, GOLD, GOLD_D = (255, 244, 176, 255), (255, 208, 84, 255), (206, 142, 40, 255)


def save(img, name):
    img.save(os.path.join(HERE, name))
    print("wrote", name, img.size)


def reticle():
    s = 17
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    px = img.load()
    core = set()
    arm = 4
    for i in range(arm):
        for (cx, cy, dx, dy) in ((1, 1, 1, 1), (s - 2, 1, -1, 1), (1, s - 2, 1, -1), (s - 2, s - 2, -1, -1)):
            core.add((cx + dx * i, cy))
            core.add((cx, cy + dy * i))
    # centre dot + ticks
    c = s // 2
    core.add((c, c))
    for d in (3, 4):
        core.update({(c + d, c), (c - d, c), (c, c + d), (c, c - d)})
    for (x, y) in core:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                p = (x + dx, y + dy)
                if p not in core and 0 <= p[0] < s and 0 <= p[1] < s:
                    px[p[0], p[1]] = OUTLINE
    for (x, y) in core:
        px[x, y] = GOLD if (x + y) % 2 == 0 else GOLD_L
    return img


def pip():
    img = Image.new("RGBA", (3, 3), OUTLINE)
    img.putpixel((1, 1), GOLD_L)
    return img


def strip(colors):
    img = Image.new("RGBA", (len(colors), 2), (0, 0, 0, 0))
    for x, (top, bottom) in enumerate(colors):
        img.putpixel((x, 0), top)
        img.putpixel((x, 1), bottom)
    return img


def main():
    save(reticle(), "markreticle.png")
    save(pip(), "markpip.png")
    save(strip([(GOLD_D, GOLD_D), (GOLD_L, GOLD), (GOLD, GOLD_D)]), "casing.png")
    red_l, red_d = (236, 84, 64, 255), (168, 44, 40, 255)
    save(strip([(GOLD, GOLD_D), (red_l, red_d), (red_l, red_d), (red_d, red_d)]), "shell.png")


if __name__ == "__main__":
    main()
