#!/usr/bin/env python3
"""Generates the body background of the re-weapon tooltip (/interface/tooltips/reweapon.tooltip).

It matches the vanilla tooltip header / footer (151 px wide: 139 px panel + 12 px drop
shadow) but is taller, with section separators for stats / abilities / traits.
Row positions here and label positions in reweapon.tooltip must agree (y measured from
the bottom of the body; the footer below it is 34 px tall).
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 151, 180
PANEL = 139

BORDER = (98, 98, 98, 241)
FRAME = (45, 45, 45, 236)
DARK = (0, 0, 0, 230)
SHEEN = (22, 22, 22, 232)
LINE = (58, 58, 64, 236)
SHADOW = [(0, 0, 0, 69)] * 10 + [(0, 0, 0, 52), (0, 0, 0, 17)]

# separators, y from the bottom of the body
SEPARATORS = (141, 105, 50)


def main():
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for y in range(H):
        for x in range(PANEL):
            if x == 0 or x == PANEL - 1:
                c = BORDER
            elif x in (1, 2, PANEL - 3, PANEL - 2):
                c = FRAME
            else:
                # the same diagonal sheen band the vanilla bodies have
                d = x + (H - 1 - y) * 0.9
                c = SHEEN if 95 <= d <= 215 else DARK
            img.putpixel((x, y), c)
        for i, c in enumerate(SHADOW):
            img.putpixel((PANEL + i, y), c)
    d = ImageDraw.Draw(img)
    for sy in SEPARATORS:
        y = H - 1 - sy
        d.line([6, y, PANEL - 7, y], fill=LINE)
    img.save(os.path.join(HERE, "reweaponbody.png"))
    print("wrote reweaponbody.png", img.size)


if __name__ == "__main__":
    main()
