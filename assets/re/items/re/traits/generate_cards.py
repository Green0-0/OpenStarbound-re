#!/usr/bin/env python3
"""Generates the inventory icons of the trait card items (16x16, vanilla item-icon scale).

    python3 generate_cards.py

card_<rarity>.png        named card with a gem emblem in the rarity colour
card_<rarity>_blank.png  the same card with an empty window: the build script
                         (/items/buildscripts/re_buildtraitcard.lua) puts the trait's own
                         icon there when the .retrait has one
card_random.png          Random Trait Card (four rarity pips and a "?")
card_unknown.png         a named card without / with an unknown traitId
extractor.png            Trait Extractor
Rarity colours = /re/combat.config:rarityColors.
"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
RARITY = {
    "common": (216, 216, 216),
    "uncommon": (95, 211, 95),
    "rare": (90, 169, 255),
    "legendary": (255, 178, 60),
}
OUTLINE = (18, 18, 22, 255)
PAPER = (38, 40, 48, 255)
PAPER_LIGHT = (56, 59, 70, 255)


def shade(c, f, a=255):
    return (min(255, int(c[0] * f)), min(255, int(c[1] * f)), min(255, int(c[2] * f)), a)


def card(color):
    """12x16 card centred in 16x16: dark outline, rarity rim, paper, clipped corner."""
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([2, 0, 13, 15], fill=OUTLINE)
    d.rectangle([3, 1, 12, 14], fill=shade(color, 1.0))
    d.line([3, 14, 12, 14], fill=shade(color, 0.6))
    d.line([12, 1, 12, 14], fill=shade(color, 0.75))
    d.rectangle([4, 2, 11, 13], fill=PAPER)
    d.line([4, 2, 11, 2], fill=PAPER_LIGHT)
    # rounded corners
    for p in [(2, 0), (13, 0), (2, 15), (13, 15)]:
        img.putpixel(p, (0, 0, 0, 0))
    return img, d


def gem(d, color, cx=7, cy=7):
    d.polygon([(cx, cy - 3), (cx + 1, cy - 3), (cx + 4, cy), (cx + 4, cy + 1), (cx + 1, cy + 4), (cx, cy + 4), (cx - 3, cy + 1), (cx - 3, cy)],
              fill=shade(color, 0.85), outline=shade(color, 0.45))
    d.polygon([(cx, cy - 2), (cx + 1, cy - 2), (cx + 3, cy), (cx - 2, cy)], fill=shade(color, 1.15))
    d.point([(cx - 1, cy - 1)], fill=(255, 255, 255, 255))


def save(img, name):
    img.save(os.path.join(HERE, name))
    print("wrote", name)


def main():
    for rarity, color in RARITY.items():
        img, d = card(color)
        save(img.copy(), "card_%s_blank.png" % rarity)
        gem(d, color)
        save(img, "card_%s.png" % rarity)

    # random: neutral violet rim, "?" and one pip per rarity
    violet = (201, 166, 255)
    img, d = card(violet)
    for p in [(6, 4), (7, 3), (8, 3), (9, 4), (9, 5), (8, 6), (7, 7), (7, 8), (7, 10)]:
        d.point(p, fill=(240, 232, 255, 255))
    for i, color in enumerate(RARITY.values()):
        d.point((5 + i * 2, 12), fill=shade(color, 1.0))
    save(img, "card_random.png")

    img, d = card((120, 120, 120))
    for p in [(6, 5), (7, 4), (8, 4), (9, 5), (9, 6), (8, 7), (7, 8), (7, 9), (7, 11)]:
        d.point(p, fill=(150, 150, 150, 255))
    save(img, "card_unknown.png")

    # extractor: a pair of tongs lifting a gem off a plate
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    steel, steel_d, steel_l = (150, 156, 168, 255), (84, 88, 100, 255), (206, 212, 222, 255)
    d.line([3, 1, 6, 8], fill=OUTLINE, width=3)
    d.line([12, 1, 9, 8], fill=OUTLINE, width=3)
    d.line([3, 1, 6, 8], fill=steel)
    d.line([12, 1, 9, 8], fill=steel_d)
    d.point([(3, 1), (4, 3)], fill=steel_l)
    d.rectangle([6, 0, 9, 2], fill=OUTLINE)
    d.rectangle([7, 1, 8, 1], fill=steel_l)
    gem(d, (255, 214, 110), 7, 9)
    d.rectangle([2, 14, 13, 15], fill=OUTLINE)
    d.line([3, 14, 12, 14], fill=steel_d)
    save(img, "extractor.png")


if __name__ == "__main__":
    main()
