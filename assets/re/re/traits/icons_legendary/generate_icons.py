#!/usr/bin/env python3
"""Icons of the three legendary traits (16x16, dark 1px outline, orange legendary frame).
Run from anywhere: python3 generate_icons.py   (needs Pillow). Writes next to this file."""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))

FRAME = (255, 178, 60, 255)        # /re/combat.config rarityColors.legendary
FRAME_DARK = (196, 112, 28, 255)
BG_TOP = (58, 36, 22, 255)
BG_BOTTOM = (30, 18, 16, 255)
OUTLINE = (18, 12, 10, 255)

PALETTE = {
    "s": (236, 242, 248, 255),   # steel light
    "d": (160, 178, 198, 255),   # steel shade
    "g": (255, 207, 90, 255),    # gold
    "h": (150, 96, 48, 255),     # grip
    "o": (255, 150, 46, 255),    # orbit / motion
    "c": (255, 236, 170, 255),   # core
    "y": (255, 226, 104, 255),   # halo
    "m": (176, 190, 206, 255),   # gun metal
    "l": (240, 246, 252, 255),   # gun highlight
    "k": (96, 110, 128, 255),    # gun dark
    "b": (184, 126, 62, 255),    # wood
    "p": (104, 196, 255, 255),   # orb
    "w": (255, 255, 255, 255),   # white
    "q": (255, 214, 130, 255),   # sparkle
}

ICONS = {
    "legend_orbiting_blades": [
        ".....s......",
        ".....s......",
        ".....d......",
        "....ggg.....",
        ".s...h....s.",
        ".s........s.",
        ".d...c....d.",
        "ggg......ggg",
        ".h.o....o.h.",
        "....oooo....",
        "............",
        "............",
    ],
    "legend_gun_halo": [
        "...yyyyyy...",
        "..y......y..",
        "..y......y..",
        "...yyyyyy...",
        "............",
        ".mmmmmmmmm..",
        ".mllllllkm..",
        ".mmmmmmm....",
        "..mk.m......",
        "..mk........",
        "..mm........",
        "............",
    ],
    "legend_living_staff": [
        "........ppp.",
        ".......pwwp.",
        ".......pwpp.",
        "......bppp..",
        ".....b......",
        "....b....q..",
        "...b........",
        "..b...q.....",
        ".b..........",
        "b......q....",
        "............",
        "............",
    ],
}


def build(rows):
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    px = img.load()
    for y in range(16):
        for x in range(16):
            edge = x in (0, 15) or y in (0, 15)
            corner = x in (0, 15) and y in (0, 15)
            if corner:
                continue                       # clipped corners
            if edge:
                near_corner = (x in (1, 14)) or (y in (1, 14))
                px[x, y] = FRAME_DARK if near_corner else FRAME
            else:
                t = (y - 1) / 13.0
                px[x, y] = tuple(int(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)) + (255,)
    # pictogram: 12x12 placed at (2, 2), with a 1px dark outline (4-neighbourhood)
    solid = set()
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch != ".":
                solid.add((i + 2, j + 2))
    for (x, y) in solid:
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in solid and 1 <= n[0] <= 14 and 1 <= n[1] <= 14:
                px[n[0], n[1]] = OUTLINE
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch != ".":
                px[i + 2, j + 2] = PALETTE[ch]
    return img


if __name__ == "__main__":
    for name, rows in ICONS.items():
        assert len(rows) == 12 and all(len(r) == 12 for r in rows), name
        build(rows).save(os.path.join(HERE, name + ".png"))
        print("wrote", name + ".png")
