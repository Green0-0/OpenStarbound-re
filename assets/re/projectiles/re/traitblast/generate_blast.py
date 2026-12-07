#!/usr/bin/env python3
"""Generates traitblast.png: the burst of the Blast Impact trait (re_traitblast).

5 frames of 44x44 px: a shockwave ring that expands to a radius of 20 px (2.5 blocks, the
radius of the projectile's damage poly at scale 1) and thins out. 1 px dark outline.

Run from anywhere:  python3 generate_blast.py
"""
import math
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SIZE = 44
OUTLINE = (18, 16, 26, 255)
CORE = (255, 252, 232, 255)
MID = (255, 204, 84, 255)
RIM = (255, 128, 52, 255)

# (outer radius, ring thickness, dashes) per frame; thickness >= radius = filled disc
FRAMES = [(7, 7, 0), (13, 6, 0), (17.5, 4, 0), (20, 2.5, 0), (20, 1.5, 10)]


def main():
    img = Image.new("RGBA", (SIZE * len(FRAMES), SIZE), (0, 0, 0, 0))
    c = (SIZE - 1) / 2
    for f, (radius, thick, dashes) in enumerate(FRAMES):
        inner = radius - thick
        for y in range(SIZE):
            for x in range(SIZE):
                dx, dy = x - c, y - c
                d = math.hypot(dx, dy)
                if dashes:
                    a = (math.atan2(dy, dx) / (2 * math.pi)) % 1.0
                    if int(a * dashes * 2) % 2 == 1:
                        continue
                col = None
                if inner <= d <= radius:
                    t = (d - inner) / max(thick, 0.001)
                    if thick > 5:
                        col = CORE if t < 0.55 else (MID if t < 0.85 else RIM)
                    elif thick > 2:
                        col = CORE if 0.3 < t < 0.7 else MID
                    else:
                        col = MID if f < 4 else RIM
                elif radius < d <= radius + 1 or (inner > 0 and inner - 1 <= d < inner):
                    if f < 4:
                        col = OUTLINE
                if col:
                    img.putpixel((f * SIZE + x, y), col)
    img.save(os.path.join(HERE, "traitblast.png"))
    print("wrote traitblast.png", img.size)


if __name__ == "__main__":
    main()
