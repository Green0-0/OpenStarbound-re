#!/usr/bin/env python3
"""Sprites of the launched orbiting blade (legendary melee trait).
  blank.png          128x128 opaque white canvas: the projectiles show the WEAPON's own sprite
                     through "processing" = ?crop=0;0;W;H?blendmult=<sprite>;0;0
  spectralblade.png  15x45 fallback blade for weapons whose sprite cannot be used that way
  bladeswoosh.png    6 frames of 64x64: the circular swing
python3 generate_sprites.py (needs Pillow)."""
import math
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))


def blank():
    return Image.new("RGBA", (128, 128), (255, 255, 255, 255))


def spectral_blade():
    w, h = 15, 45
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    outline = (60, 30, 12, 255)
    edge = (255, 170, 70, 255)
    core = (255, 236, 190, 255)
    white = (255, 255, 255, 255)
    cx = 7
    solid = {}
    # image y grows downward: tip at the top
    for y in range(0, 31):
        half = 0 if y < 2 else (1 if y < 6 else 2)
        for x in range(cx - half, cx + half + 1):
            solid[(x, y)] = white if x == cx else (core if abs(x - cx) == 1 else edge)
    for x in range(cx - 5, cx + 6):                      # guard
        solid[(x, 31)] = edge
        solid[(x, 32)] = core if abs(x - cx) < 4 else edge
    for y in range(33, 41):                              # grip
        solid[(cx, y)] = edge
        solid[(cx - 1, y)] = (200, 120, 50, 255)
        solid[(cx + 1, y)] = (200, 120, 50, 255)
    for x in range(cx - 1, cx + 2):                      # pommel
        solid[(x, 41)] = core
        solid[(x, 42)] = edge
    for (x, y), c in solid.items():
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in solid and 0 <= n[0] < w and 0 <= n[1] < h:
                img.putpixel(n, outline)
    for (x, y), c in solid.items():
        img.putpixel((x, y), c)
    return img


def swoosh(frames=6, size=64):
    """A crescent that sweeps a full turn (clockwise on screen) and thins out as it goes."""
    sheet = Image.new("RGBA", (size * frames, size), (0, 0, 0, 0))
    c = (size - 1) / 2.0
    outer = size / 2.0 - 2.0
    for f in range(frames):
        t = f / (frames - 1.0)
        head = -math.pi / 2 - t * 2 * math.pi * 0.92          # leading edge angle (screen space)
        length = math.pi * (1.15 - 0.55 * t)                  # arc length behind the head
        fade = 1.0 - 0.75 * t * t
        for y in range(size):
            for x in range(size):
                dx, dy = x - c, y - c
                r = math.hypot(dx, dy)
                if r > outer or r < outer * 0.45:
                    continue
                ang = math.atan2(dy, dx)
                behind = (ang - head) % (2 * math.pi)         # 0 at the head, grows along the tail
                if behind > length:
                    continue
                k = 1.0 - behind / length                     # 1 at the head, 0 at the tail tip
                thickness = outer * (0.10 + 0.34 * k)
                depth = outer - r
                if depth > thickness:
                    continue
                edge = depth / max(0.001, thickness)          # 0 outer rim, 1 inner rim
                a = fade * (0.35 + 0.65 * k) * (1.0 - 0.6 * edge)
                if a < 0.12:
                    continue
                if edge < 0.3 and k > 0.35:
                    col = (255, 255, 255)
                elif edge < 0.65:
                    col = (255, 232, 170)
                else:
                    col = (255, 168, 72)
                alpha = int(round(min(1.0, a) * 5) / 5 * 255)
                sheet.putpixel((f * size + x, y), col + (alpha,))
    return sheet


if __name__ == "__main__":
    for name, img in (("blank", blank()), ("spectralblade", spectral_blade()), ("bladeswoosh", swoosh())):
        img.save(os.path.join(HERE, name + ".png"))
        print("wrote", name + ".png", img.size)
