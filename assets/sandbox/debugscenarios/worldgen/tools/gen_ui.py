#!/usr/bin/env python3
"""Generates the translucent UI art of the worldgen debug scenario.
Run: python3 gen_ui.py   (writes into ../ui/)"""
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ui")
os.makedirs(OUT, exist_ok=True)

def save(img, name):
    img.save(os.path.join(OUT, name))

def panel(w, h, fill, border):
    img = Image.new("RGBA", (w, h), fill)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, h - 1], outline=border)
    return img

# control panel: 250 x (336 body + 14 header)
save(panel(250, 336, (12, 16, 26, 175), (90, 110, 150, 200)), "body.png")
save(panel(250, 14, (34, 48, 78, 225), (90, 110, 150, 230)), "header.png")

def button(w, fill, border):
    img = Image.new("RGBA", (w, 12), fill)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, 11], outline=border)
    return img

for w in (14, 30, 46, 60, 78, 120):
    save(button(w, (48, 62, 92, 230), (120, 140, 185, 255)), "btn%d.png" % w)
    save(button(w, (70, 92, 136, 240), (170, 190, 230, 255)), "btn%dhover.png" % w)
    save(button(w, (28, 36, 56, 240), (170, 190, 230, 255)), "btn%dpress.png" % w)

for w in (60, 120, 190, 236):
    save(button(w, (0, 0, 0, 150), (100, 110, 130, 220)), "textbox%d.png" % w)

save(Image.new("RGBA", (232, 11), (255, 255, 255, 12)), "row.png")
save(Image.new("RGBA", (232, 11), (90, 140, 230, 120)), "rowselected.png")

icon = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
d = ImageDraw.Draw(icon)
d.rectangle([0, 0, 15, 15], fill=(20, 30, 50, 255), outline=(120, 150, 200, 255))
d.polygon([(1, 9), (4, 6), (7, 8), (10, 4), (14, 7), (14, 14), (1, 14)], fill=(110, 80, 50, 255))
d.rectangle([3, 11, 6, 12], fill=(20, 30, 50, 255))
d.rectangle([9, 10, 11, 11], fill=(60, 120, 220, 255))
save(icon, "icon.png")
print("ok")
