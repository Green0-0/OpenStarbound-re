#!/usr/bin/env python3
"""Generates the cooking tooltips (owner I1, doc/cooking-overhaul/items.md).

Writes, next to this file: header.png / footer.png (the vanilla tooltip header and footer widened by
DW px) and one body image per tooltip kind; and in the parent folder the .tooltip files:

  cookfood_s / cookfood_m / cookfood        food (cook_food and static-cookFood items)
  cookrecipe                                recipe cards (cook_recipe)
  cookingredient_s / cookingredient         crops, seeds, saplings, meat, fish

The builders (/scripts/cook/cookitems.lua, CAPACITY table) pick the smallest kind whose line capacity
fits the text of the multi-line "linesLabel"; keep the capacities below and there in sync.
Coordinates: y = 0 is the bottom of the footer (34 px), the body starts at y = 34.

Needs the unpacked vanilla assets in ../.cache/unpacked-vanilla (see CLAUDE.md). Re-run after edits:
  python3 assets/cook/interface/tooltips/cook/generate_tooltips.py
"""
import json
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLTIPS = os.path.dirname(HERE)
REPO = os.path.abspath(os.path.join(HERE, "..", "..", "..", "..", ".."))
VANILLA = os.path.join(os.path.dirname(REPO), ".cache", "unpacked-vanilla", "interface", "tooltips")

DW = 50                 # extra width over vanilla (151 px incl. the 12 px shadow)
W = 151 + DW
PANEL = 139 + DW
FOOT = 34               # footer height
LINE = 10               # px per text line (font 8, lineSpacing 1.2 -> 9.6)
TEXT_W = PANEL - 18     # wrapWidth of the text labels
INSERT_X = 30           # column of the vanilla header/footer that is repeated

BORDER = (98, 98, 98, 241)
FRAME = (45, 45, 45, 236)
DARK = (0, 0, 0, 230)
SHEEN = (22, 22, 22, 232)
SEP = (70, 64, 58, 236)
SHADOW = [(0, 0, 0, 69)] * 10 + [(0, 0, 0, 52), (0, 0, 0, 17)]

HEAD = 47   # header block of the body: icon + three short labels + separator (px from body top)
PAD = 6     # gap between the lines block and the bottom block

# kind -> (lines capacity, bottom block height, header labels)
KINDS = {
    "cookfood_s": ("food", 8, 14),
    "cookfood_m": ("food", 14, 14),
    "cookfood": ("food", 21, 14),
    "cookrecipe": ("recipe", 20, 14),
    "cookingredient_s": ("ingredient", 4, 44),
    "cookingredient": ("ingredient", 10, 44),
}


def widen(name):
    src = Image.open(os.path.join(VANILLA, name)).convert("RGBA")
    w, h = src.size
    out = Image.new("RGBA", (w + DW, h), (0, 0, 0, 0))
    out.paste(src.crop((0, 0, INSERT_X, h)), (0, 0))
    col = src.crop((INSERT_X, 0, INSERT_X + 1, h))
    for i in range(DW):
        out.paste(col, (INSERT_X + i, 0))
    out.paste(src.crop((INSERT_X, 0, w, h)), (INSERT_X + DW, 0))
    out.save(os.path.join(HERE, name))


def body(kind, height):
    img = Image.new("RGBA", (W, height), (0, 0, 0, 0))
    for y in range(height):
        for x in range(PANEL):
            if x == 0 or x == PANEL - 1:
                c = BORDER
            elif x in (1, 2, PANEL - 3, PANEL - 2):
                c = FRAME
            else:
                d = x + y * 0.9  # "/" like the vanilla header and footer
                c = SHEEN if 120 <= d <= 260 else DARK
            img.putpixel((x, y), c)
        for i, c in enumerate(SHADOW):
            img.putpixel((PANEL + i, y), c)
    d = ImageDraw.Draw(img)
    y = HEAD - 5          # separator under the header block (from the top of the body)
    d.line([6, y, PANEL - 7, y], fill=SEP)
    img.save(os.path.join(HERE, "body_%s.png" % kind))


def label(x, y, **kw):
    out = {"type": "label", "position": [x, y], "hAnchor": "left"}
    out.update(kw)
    return out


def tooltip(kind, family, lines, bottom):
    height = HEAD + lines * LINE + PAD + bottom
    body(kind, height)
    top = FOOT + height
    t = {
        "background": {
            "type": "background",
            "fileHeader": "/interface/tooltips/cook/header.png",
            "fileBody": "/interface/tooltips/cook/body_%s.png" % kind,
            "fileFooter": "/interface/tooltips/cook/footer.png",
        },
        "rarityLabel": label(7, 23, centered=True, wrapWidth=126),
        "moneyIcon": {"type": "image", "position": [97 + DW, 23], "file": "/interface/money.png"},
        "priceLabel": label(110 + DW, 23, value="0"),
        # the three short header rows right of the icon
        "headLine1Label": label(56, top - 13, value=""),
        "headLine2Label": label(56, top - 23, value=""),
        "headLine3Label": label(56, top - 33, value=""),
        "linesLabel": label(9, top - HEAD - 1, vAnchor="top", wrapWidth=TEXT_W, lineSpacing=1.2, value=""),
    }
    icon = {"type": "image", "position": [29, top - 22], "file": "", "centered": True,
            "maxSize": [36, 36], "minSize": [32, 32]}
    if family == "recipe":
        # the dish; the card itself is the title icon
        t["dishImage"] = dict(icon)
        t["hintLabel"] = label(9, FOOT + 4, value="", color=[150, 150, 150])
    else:
        t["objectImage"] = dict(icon)
        t["rotTimeLabel"] = label(9, FOOT + 4, value="", color="gray")
    if family == "ingredient":
        t["descriptionLabel"] = label(9, FOOT + bottom, vAnchor="top", wrapWidth=TEXT_W, lineSpacing=1.2,
                                      color=[185, 181, 178])
    header = "// Generated by /interface/tooltips/cook/generate_tooltips.py (%s, %d text lines). Do not edit.\n" % (
        kind, lines)
    with open(os.path.join(TOOLTIPS, kind + ".tooltip"), "w") as f:
        f.write(header + json.dumps(t, indent=2) + "\n")


def itemdescription(kind):
    # Crafting panes (StarCraftingInterface) describe output items with /interface/itemdescriptions/<kind>;
    # give every kind a plain food-style description so nothing logs a missing asset.
    path = os.path.join(TOOLTIPS, "..", "itemdescriptions")
    os.makedirs(path, exist_ok=True)
    src = os.path.join(os.path.dirname(VANILLA), "itemdescriptions", "food.itemdescription")
    with open(src) as f:
        data = f.read()
    with open(os.path.join(path, kind + ".itemdescription"), "w") as f:
        f.write(data)


def main():
    widen("header.png")
    widen("footer.png")
    for kind, (family, lines, bottom) in KINDS.items():
        tooltip(kind, family, lines, bottom)
        itemdescription(kind)
    print("wrote", ", ".join(KINDS))


if __name__ == "__main__":
    main()
