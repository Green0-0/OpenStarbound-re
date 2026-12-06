#!/usr/bin/env python3
"""Generates the simple sprites and UI images of the combat sandbox scenario (Pillow).

Run from anywhere: python3 gen_art.py
Writes into /objects/sandbox/** (object sprites) and /debugscenarios/combat/ui/images/**.
All sizes are load-bearing: object "spaces" in the .object files and widget positions in
/debugscenarios/combat/ui/browser.config assume them.
"""
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "../../.."))
OBJ = os.path.join(ASSETS, "objects/sandbox")
UI = os.path.join(ASSETS, "debugscenarios/combat/ui/images")


def save(img, *path):
    p = os.path.join(*path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    img.save(p)


def shade(c, f):
    return tuple(max(0, min(255, int(v * f))) for v in c[:3]) + (255,)


# ---------------------------------------------------------------- machines (24x32 = 3x4 tiles)
SWORD = ["....#", "...#.", "..#..", "##...", ".#..."]
SKULL = [".###.", "#####", "#.#.#", "#####", ".#.#."]
SHIELD = ["#####", "#.#.#", "#####", ".###.", "..#.."]


def machine(color, glyph):
    img = Image.new("RGBA", (24, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    casing, dark, light = (70, 74, 84, 255), (36, 38, 44, 255), (120, 126, 138, 255)
    d.rectangle([1, 0, 22, 31], fill=casing, outline=dark)
    d.rectangle([2, 1, 21, 2], fill=light)
    # screen
    d.rectangle([4, 5, 19, 18], fill=shade(color, 0.35), outline=dark)
    gx, gy = 7, 7
    for y, row in enumerate(glyph):
        for x, ch in enumerate(row):
            if ch == "#":
                d.rectangle([gx + 2 * x, gy + 2 * y, gx + 2 * x + 1, gy + 2 * y + 1], fill=color)
    # stripe and control panel
    d.rectangle([2, 21, 21, 23], fill=color)
    d.rectangle([4, 25, 19, 29], fill=dark)
    for i, c in enumerate([(220, 60, 60, 255), (240, 200, 60, 255), (80, 220, 90, 255)]):
        d.rectangle([6 + 5 * i, 26, 8 + 5 * i, 28], fill=c)
    return img


def locker(color):
    img = Image.new("RGBA", (24, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 1, 23, 15], fill=(92, 84, 70, 255), outline=(40, 36, 30, 255))
    d.rectangle([1, 1, 22, 4], fill=shade(color, 0.9))
    d.rectangle([1, 5, 22, 5], fill=(40, 36, 30, 255))
    d.rectangle([10, 7, 13, 10], fill=(200, 190, 120, 255), outline=(60, 50, 30, 255))
    for x in (3, 19):
        d.rectangle([x, 7, x + 1, 13], fill=(70, 64, 54, 255))
    return img


def light_panel():
    img = Image.new("RGBA", (16, 8), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 2, 15, 6], fill=(60, 62, 70, 255))
    d.rectangle([1, 3, 14, 5], fill=(255, 250, 225, 255))
    return img


def icon(img):
    out = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    small = img.copy()
    small.thumbnail((16, 16))
    out.paste(small, ((16 - small.width) // 2, (16 - small.height) // 2))
    return out


specs = {
    "weaponmachine": ((255, 140, 40, 255), SWORD),
    "enemymachine": ((230, 50, 70, 255), SKULL),
    "armormachine": ((60, 180, 255, 255), SHIELD),
}
for name, (color, glyph) in specs.items():
    im = machine(color, glyph)
    save(im, OBJ, name, "sandbox%s.png" % name)
    save(icon(im), OBJ, name, "sandbox%sicon.png" % name)

lk = locker((200, 170, 60, 255))
save(lk, OBJ, "armorylocker", "sandboxarmorylocker.png")
save(icon(lk), OBJ, "armorylocker", "sandboxarmorylockericon.png")
lp = light_panel()
save(lp, OBJ, "lightpanel", "sandboxlightpanel.png")
save(icon(lp), OBJ, "lightpanel", "sandboxlightpanelicon.png")


# ---------------------------------------------------------------- UI
def panel(w, h, header=False):
    img = Image.new("RGBA", (w, h), (24, 26, 32, 245))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, h - 1], outline=(90, 96, 110, 255))
    if header:
        d.rectangle([1, 1, w - 2, h - 2], fill=(44, 48, 60, 250))
    return img


PANE_W, PANE_H = 420, 286
HEADER_H = 16
save(panel(PANE_W, HEADER_H, True), UI, "header.png")
save(panel(PANE_W, PANE_H - HEADER_H), UI, "body.png")


def box(w, h, fill, outline):
    img = Image.new("RGBA", (w, h), fill)
    ImageDraw.Draw(img).rectangle([0, 0, w - 1, h - 1], outline=outline)
    return img


def button(w, h, name):
    save(box(w, h, (58, 64, 80, 255), (120, 128, 148, 255)), UI, name + ".png")
    save(box(w, h, (80, 90, 116, 255), (170, 180, 205, 255)), UI, name + "hover.png")
    save(box(w, h, (40, 44, 56, 255), (120, 128, 148, 255)), UI, name + "press.png")
    save(box(w, h, (40, 42, 48, 255), (70, 72, 80, 255)), UI, name + "disabled.png")


button(14, 12, "btn14")
button(40, 12, "btn40")
button(60, 12, "btn60")
button(80, 14, "btn80")
save(box(184, 12, (12, 13, 16, 255), (90, 96, 110, 255)), UI, "textbox184.png")
save(box(190, 20, (32, 35, 44, 255), (32, 35, 44, 255)), UI, "row.png")
save(box(190, 20, (52, 58, 76, 255), (110, 120, 150, 255)), UI, "rowselected.png")
save(box(190, 20, (42, 46, 58, 255), (42, 46, 58, 255)), UI, "rowhover.png")
save(box(220, 12, (30, 33, 41, 255), (30, 33, 41, 255)), UI, "optrow.png")
save(box(72, 72, (12, 13, 16, 255), (90, 96, 110, 255)), UI, "portraitbg.png")
print("ok")

# scenario icon for the selection screen
save(machine((230, 50, 70, 255), SWORD), ASSETS, "debugscenarios/combat/icon.png")
