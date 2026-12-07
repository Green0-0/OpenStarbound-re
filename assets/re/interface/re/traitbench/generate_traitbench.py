#!/usr/bin/env python3
"""Generates the art of the trait bench pane (/interface/re/traitbench/traitbench.config).

    python3 generate_traitbench.py [path/to/unpacked-vanilla]

Style: the vanilla scripted panes (keytrader / weaponupgrade). The header and footer are
3-sliced from the vanilla key trader pane (rounded blue caps, 8 px drop shadow) and
stretched to this pane's width; everything else is drawn here with the vanilla palette
(blue rim 28,79,111; black 230 alpha body; 74-grey frames; 20-grey insets; list rows like
weaponupgrade/listitem.png). Geometry constants are shared with traitbench.config: keep
them in sync (widget y = FOOTER_H + body y, measured from the bottom).
"""
import os
import sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
VANILLA = sys.argv[1] if len(sys.argv) > 1 else os.path.normpath(
    os.path.join(HERE, "../../../../../../.cache/unpacked-vanilla"))

PANEL = 250          # visible width (rim to rim)
SHADOW = 8
W = PANEL + SHADOW
BODY_H = 196
FOOTER_H = 22

RIM = (28, 79, 111, 255)
BODY = (0, 0, 0, 230)
BLACK = (0, 0, 0, 255)
FRAME = (74, 74, 74, 238)
INSET = (20, 20, 20, 240)
SHADE = (0, 0, 0, 51)
ROW_FILL = (13, 13, 13, 200)
ROW_EDGE = (255, 255, 255, 34)
ROW_EDGE_HOVER = (255, 255, 255, 90)
SELECT = (26, 221, 227, 255)      # the cyan of the vanilla upgrade selection
SELECT_DIM = (26, 221, 227, 120)

RARITY = {
    "common": (216, 216, 216),
    "uncommon": (95, 211, 95),
    "rare": (90, 169, 255),
    "legendary": (255, 178, 60),
}

# body layout, y measured from the bottom of the body (as widgets are)
SLOTS_BOX = (4, 160, 245, 192)     # x0, y0, x1, y1 inclusive
ROW_X, ROW_W, ROW_H = 6, 238, 24
ROW_Y = (133, 108, 83, 58)
PREVIEW_BOX = (4, 23, 245, 54)


def save(img, name):
    img.save(os.path.join(HERE, name))
    print("wrote", name, img.size)


def flip_box(box, h):
    x0, y0, x1, y1 = box
    return (x0, h - 1 - y1, x1, h - 1 - y0)


def slice3(src, left, right, width):
    """Horizontal 3-slice of a vanilla cap to a new width."""
    out = Image.new("RGBA", (width, src.size[1]), (0, 0, 0, 0))
    out.paste(src.crop((0, 0, left, src.size[1])), (0, 0))
    mid = src.crop((left, 0, left + 1, src.size[1]))
    for x in range(left, width - right):
        out.paste(mid, (x, 0))
    out.paste(src.crop((src.size[0] - right, 0, src.size[0], src.size[1])), (width - right, 0))
    return out


def caps():
    base = os.path.join(VANILLA, "interface/scripted/keytrader")
    header = Image.open(os.path.join(base, "header.png")).convert("RGBA")
    footer = Image.open(os.path.join(base, "footer.png")).convert("RGBA")
    save(slice3(header, 16, 24, W), "header.png")
    save(slice3(footer, 20, 24, W), "footer.png")


def inset(d, box, h, frame=FRAME, fill=INSET):
    """Black outline, grey frame, dark inset: the weaponupgrade list well."""
    x0, y0, x1, y1 = flip_box(box, h)
    d.rectangle([x0, y0, x1, y1], fill=BLACK)
    d.rectangle([x0 + 1, y0 + 1, x1 - 1, y1 - 1], fill=frame)
    d.rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], fill=BLACK)
    d.rectangle([x0 + 3, y0 + 3, x1 - 3, y1 - 3], fill=fill)


def body():
    img = Image.new("RGBA", (W, BODY_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, PANEL - 1, BODY_H - 1], fill=BODY)
    d.line([0, 0, 0, BODY_H - 1], fill=RIM)
    d.line([PANEL - 1, 0, PANEL - 1, BODY_H - 1], fill=RIM)
    d.rectangle([PANEL, 0, W - 1, BODY_H - 1], fill=SHADE)
    # black seams against the caps, as in the vanilla bodies
    d.line([1, 0, PANEL - 2, 0], fill=BLACK)
    d.line([1, BODY_H - 1, PANEL - 2, BODY_H - 1], fill=BLACK)

    inset(d, SLOTS_BOX, BODY_H)
    inset(d, PREVIEW_BOX, BODY_H, fill=(10, 10, 10, 240))

    # "weapon + card" glyph between the two slot groups
    cx, cy = 124, BODY_H - 1 - 176
    d.line([cx - 3, cy, cx + 3, cy], fill=(110, 110, 110, 255))
    d.line([cx, cy - 3, cx, cy + 3], fill=(110, 110, 110, 255))
    save(img, "body.png")


def row(name, edge, fill=ROW_FILL, well=True, dashed=False):
    img = Image.new("RGBA", (ROW_W, ROW_H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, ROW_W - 1, ROW_H - 1], fill=fill)
    if dashed:
        for x in range(0, ROW_W, 4):
            d.line([x, 0, min(x + 1, ROW_W - 1), 0], fill=edge)
            d.line([x, ROW_H - 1, min(x + 1, ROW_W - 1), ROW_H - 1], fill=edge)
        for y in range(0, ROW_H, 4):
            d.line([0, y, 0, min(y + 1, ROW_H - 1)], fill=edge)
            d.line([ROW_W - 1, y, ROW_W - 1, min(y + 1, ROW_H - 1)], fill=edge)
    else:
        d.rectangle([0, 0, ROW_W - 1, ROW_H - 1], outline=edge)
    if well:
        # icon well (18x18 at 3,3), like an empty inventory cell
        d.rectangle([3, 3, 20, 20], fill=(0, 0, 0, 255))
        d.rectangle([4, 4, 19, 19], fill=(34, 34, 34, 255))
    save(img, name)


def rows():
    row("row.png", ROW_EDGE)
    row("rowhover.png", ROW_EDGE_HOVER, fill=(26, 26, 26, 210))
    row("rowselected.png", SELECT, fill=(10, 30, 34, 215))
    row("rowselectedhover.png", SELECT, fill=(14, 42, 48, 220))
    row("rowtarget.png", SELECT_DIM, fill=(13, 22, 24, 205), dashed=True)
    row("rowempty.png", (255, 255, 255, 22), fill=(8, 8, 8, 150), well=False, dashed=True)
    row("rowemptyhover.png", (255, 255, 255, 60), fill=(16, 16, 16, 170), well=False, dashed=True)

    # white overlays tinted from Lua with ?multiply=rrggbbaa
    flash = Image.new("RGBA", (ROW_W, ROW_H), (255, 255, 255, 255))
    save(flash, "rowflash.png")
    frame = Image.new("RGBA", (18, 18), (0, 0, 0, 0))
    ImageDraw.Draw(frame).rectangle([0, 0, 17, 17], outline=(255, 255, 255, 255))
    save(frame, "iconframe.png")
    stripe = Image.new("RGBA", (2, ROW_H - 2), (255, 255, 255, 255))
    save(stripe, "rowstripe.png")


def slot_backing():
    """Backing images of the two item slots (shown while empty)."""
    for name, glyph in (("slotweapon.png", "sword"), ("slotcard.png", "card")):
        img = Image.new("RGBA", (18, 18), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, 17, 17], fill=(0, 0, 0, 255))
        d.rectangle([1, 1, 16, 16], fill=(42, 42, 42, 255))
        g = (86, 86, 86, 255)
        if glyph == "sword":
            d.line([5, 12, 12, 5], fill=g)
            d.line([6, 12, 13, 5], fill=g)
            d.line([4, 10, 7, 13], fill=g)
            d.point([4, 13], fill=g)
        else:
            d.rectangle([5, 3, 12, 14], outline=g)
            d.line([8, 7, 9, 7], fill=g)
            d.line([8, 10, 9, 10], fill=g)
            d.line([7, 8, 7, 9], fill=g)
            d.line([10, 8, 10, 9], fill=g)
        save(img, name)


def trait_icons():
    """Fallback trait icons (16x16): a faceted gem per rarity, a '?' for unknown ids."""
    def gem(color):
        img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        r, g, b = color
        dark = (r * 5 // 10, g * 5 // 10, b * 5 // 10, 255)
        mid = (r * 8 // 10, g * 8 // 10, b * 8 // 10, 255)
        lite = (min(255, r + 40), min(255, g + 40), min(255, b + 40), 255)
        outline = (r * 3 // 10, g * 3 // 10, b * 3 // 10, 255)
        d.polygon([(7, 1), (8, 1), (14, 7), (14, 8), (8, 14), (7, 14), (1, 8), (1, 7)], fill=mid, outline=outline)
        d.polygon([(7, 3), (8, 3), (12, 7), (8, 7), (7, 7), (3, 7)], fill=lite)
        d.polygon([(4, 9), (11, 9), (8, 12), (7, 12)], fill=dark)
        d.point([(6, 5), (5, 6)], fill=(255, 255, 255, 255))
        return img
    for rarity, color in RARITY.items():
        save(gem(color), "trait_%s.png" % rarity)
    img = gem((120, 120, 120))
    d = ImageDraw.Draw(img)
    for p in [(6, 5), (7, 4), (8, 4), (9, 5), (9, 6), (8, 7), (7, 8), (7, 9), (7, 11)]:
        d.point(p, fill=(20, 20, 20, 255))
    save(img, "trait_unknown.png")


def tooltips():
    """Tooltip bodies for 1..10 text lines below the two title lines (176 px wide)."""
    width = 176
    for lines in range(1, 11):
        h = 6 + 9 + 9 + 4 + 9 * lines + 5
        img = Image.new("RGBA", (width, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, width - 1, h - 1], fill=(98, 98, 98, 241))
        d.rectangle([1, 1, width - 2, h - 2], fill=(45, 45, 45, 236))
        d.rectangle([3, 3, width - 4, h - 4], fill=(0, 0, 0, 236))
        y = 6 + 9 + 9 + 1
        d.line([6, y, width - 7, y], fill=(58, 58, 64, 236))
        save(img, "tooltip_%d.png" % lines)


def icon():
    """Window title icon (24x24): a card over an anvil-dark plate."""
    img = Image.new("RGBA", (24, 24), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([2, 2, 21, 21], fill=(15, 49, 69, 255), outline=RIM)
    d.rectangle([7, 4, 16, 19], fill=(24, 24, 28, 255), outline=(255, 178, 60, 255))
    d.polygon([(11, 8), (12, 8), (15, 11), (15, 12), (12, 15), (11, 15), (8, 12), (8, 11)], fill=(255, 214, 110, 255))
    d.point([(11, 10), (10, 11)], fill=(255, 255, 255, 255))
    save(img, "icon.png")


if __name__ == "__main__":
    caps()
    body()
    rows()
    slot_backing()
    trait_icons()
    tooltips()
    icon()
