#!/usr/bin/env python3
"""Generates the cook_recipe sprites (owner I1, doc/cooking-overhaul/items.md).

Recolours the vanilla blueprint sprites (blue) into a warm recipe card: luminance mapped onto a
brown -> amber -> cream ramp, saturated enough that the per-recipe ?hueshift directive shows.
Needs ../.cache/unpacked-vanilla. Run: python3 assets/cook/items/cook/generate_art.py
"""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", ".."))
VANILLA = os.path.join(os.path.dirname(REPO), ".cache", "unpacked-vanilla")

RAMP = [(0.0, (40, 18, 6)), (0.35, (150, 70, 20)), (0.7, (240, 160, 60)), (1.0, (255, 236, 190))]


def ramp(t):
    for (a, ca), (b, cb) in zip(RAMP, RAMP[1:]):
        if t <= b:
            f = (t - a) / (b - a) if b > a else 0
            return tuple(round(x + (y - x) * f) for x, y in zip(ca, cb))
    return RAMP[-1][1]


def recolour(src, dst):
    im = Image.open(os.path.join(VANILLA, src)).convert("RGBA")
    px = im.load()
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = px[x, y]
            if a == 0 or (r, g, b) == (0, 0, 0):
                continue  # keep transparency and the black outline
            lum = (0.3 * r + 0.59 * g + 0.11 * b) / 255.0
            px[x, y] = ramp(min(1.0, lum * 1.25)) + (a,)
    im.save(os.path.join(HERE, dst))
    print("wrote", dst, im.size)


if __name__ == "__main__":
    recolour("items/generated/blueprint.png", "cook_recipe.png")
    recolour("items/active/randomblueprint/blueprintinhand.png", "cook_recipeinhand.png")
