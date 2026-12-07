#!/usr/bin/env python3
"""Generator for the kitchen pane art (/interface/cook/*.png).

Run:  python3 gen_kitchen_art.py        (needs Pillow and the unpacked vanilla assets in
                                         ../.cache/unpacked-vanilla, see doc/cooking-overhaul)
Writes, next to this script:
  header.png / body.png / footer.png   window frame (vanilla crafting header/footer widened to the
                                        kitchen width; body drawn in the vanilla crafting palette)
  rowbg.png / rowselected.png / rowunavailable.png   recipe list rows (style of craftablebackground)
  linebg.png                            preview list line background (transparent, sets line size)
  swatch.png                            white colour swatch, tinted at runtime with ?multiply=
  planetmatch.png                       small marker: ingredient is from the recipe's planet
  maxbutton.png / maxbuttonhover.png    "MAX" count button

The pane coordinates used here must stay in sync with kitchen.config (see LAYOUT below).
"""
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
VANILLA = os.path.normpath(os.path.join(HERE, "../../../../../.cache/unpacked-vanilla/interface"))

# Vanilla crafting palette (sampled from /interface/crafting/cookingbody.png)
BLUE = (28, 79, 111, 255)        # outer frame line
FILL = (20, 20, 20, 232)         # window body
BAND = (0, 0, 0, 243)            # dark band under the title
BLACK = (0, 0, 0, 255)
PANEL = (26, 26, 26, 255)        # list panels
PANEL2 = (34, 34, 34, 255)       # lighter panel
STRIP = (74, 74, 74, 240)        # panel title strips
FIELD = (10, 10, 10, 255)        # text fields
SHADOW = (0, 0, 0, 51)
CLEAR = (0, 0, 0, 0)

# Layout (pane coordinates, origin bottom left, like kitchen.config)
FRAME_W = 421                    # frame x 0..420 (vanilla crafting: 337)
DELTA = FRAME_W - 337
IMG_W = 364 + DELTA              # vanilla image width + widening (shadow + transparent margin kept)
FOOTER_H = 34
BODY_H = 280
BODY_Y0 = FOOTER_H               # body spans pane y 34..313
BODY_Y1 = FOOTER_H + BODY_H - 1
BAND_ROWS = 12

LEFT = (4, 170)                  # recipe list panel x range
RIGHT = (176, 416)               # right column x range


def vimg(rel):
    return Image.open(os.path.join(VANILLA, rel)).convert("RGBA")


def widen(src):
    """Widen a vanilla 364-wide frame image by DELTA columns, repeating a middle column."""
    w, h = src.size
    out = Image.new("RGBA", (w + DELTA, h), CLEAR)
    cut = 180
    out.paste(src.crop((0, 0, cut, h)), (0, 0))
    mid = src.crop((cut, 0, cut + 1, h))
    for x in range(cut, cut + DELTA):
        out.paste(mid, (x, 0))
    out.paste(src.crop((cut, 0, w, h)), (cut + DELTA, 0))
    return out


class Body:
    def __init__(self):
        self.im = Image.new("RGBA", (IMG_W, BODY_H), CLEAR)
        self.d = ImageDraw.Draw(self.im)

    def row(self, y):
        return BODY_Y1 - y

    def rect(self, x0, y0, x1, y1, fill, outline=None):
        """Pane-coordinate rectangle, inclusive."""
        self.d.rectangle([x0, self.row(y1), x1, self.row(y0)], fill=fill, outline=outline)

    def hline(self, x0, x1, y, color):
        self.d.line([x0, self.row(y), x1, self.row(y)], fill=color)

    def panel(self, x0, y0, x1, y1, fill=PANEL, strip_h=0):
        self.rect(x0, y0, x1, y1, fill, BLACK)
        if strip_h:
            self.rect(x0 + 1, y1 - strip_h, x1 - 1, y1 - 1, STRIP)
            self.hline(x0 + 1, x1 - 1, y1 - strip_h - 1, BLACK)
        # soft inner highlight on the bottom edge, like the vanilla panels
        self.hline(x0 + 1, x1 - 1, y0 + 1, (40, 40, 40, 255) if fill == PANEL else (46, 46, 46, 255))


def magnifier(img, x, y):
    """9x9 search glyph (lens + handle) at image pixel x, y (top left)."""
    d = ImageDraw.Draw(img)
    d.ellipse([x, y, x + 6, y + 6], outline=(190, 220, 240, 255), fill=(90, 140, 180, 255))
    d.point([(x + 2, y + 2), (x + 3, y + 2), (x + 2, y + 3)], fill=(235, 245, 255, 255))
    d.line([x + 6, y + 6, x + 8, y + 8], fill=(200, 120, 60, 255), width=2)


def make_body():
    b = Body()
    im, d = b.im, b.d
    # frame: blue edge lines, translucent body, drop shadow on the right
    d.rectangle([0, 0, FRAME_W - 1, BODY_H - 1], fill=FILL)
    d.line([0, 0, 0, BODY_H - 1], fill=BLUE)
    d.line([FRAME_W - 1, 0, FRAME_W - 1, BODY_H - 1], fill=BLUE)
    d.rectangle([FRAME_W, 0, FRAME_W + 7, BODY_H - 1], fill=SHADOW)
    # dark band under the title (same as vanilla: 12 rows, first row opaque)
    d.rectangle([1, 0, FRAME_W - 2, BAND_ROWS - 1], fill=BAND)
    d.line([1, 0, FRAME_W - 2, 0], fill=BLACK)

    # left: recipe list panel with title strip, search field under it
    b.panel(LEFT[0], 60, LEFT[1], 297, strip_h=12)
    b.rect(LEFT[0], 38, LEFT[1], 55, PANEL2, BLACK)
    b.rect(LEFT[0] + 15, 41, LEFT[1] - 4, 52, FIELD, (74, 74, 74, 255))
    magnifier(im, LEFT[0] + 4, b.row(51))

    # right: recipe header, ingredients, preview
    b.panel(RIGHT[0], 266, RIGHT[1], 297, fill=PANEL2)
    b.rect(RIGHT[0] + 4, 271, RIGHT[0] + 23, 290, FIELD, (74, 74, 74, 255))   # dish icon well
    b.panel(RIGHT[0], 152, RIGHT[1], 262, strip_h=16)
    b.panel(RIGHT[0], 60, RIGHT[1], 148, strip_h=12)
    # footer row (count + cook): a slim well behind the controls
    b.rect(RIGHT[0], 38, RIGHT[1], 55, PANEL2, BLACK)
    im.save(os.path.join(HERE, "body.png"))


def make_frame():
    widen(vimg("crafting/craftingheader.png")).save(os.path.join(HERE, "header.png"))
    widen(vimg("crafting/craftingfooter.png")).save(os.path.join(HERE, "footer.png"))


def rounded_row(w, h, color, left_color=None, left_w=22):
    im = Image.new("RGBA", (w, h), CLEAR)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=2, fill=color)
    if left_color:
        d.rounded_rectangle([0, 0, left_w - 1, h - 1], radius=2, fill=left_color)
        d.rectangle([left_w - 2, 0, left_w - 1, h - 1], fill=left_color)
    return im


def make_rows():
    w, h = 152, 24
    rounded_row(w, h, (255, 255, 255, 22), (255, 255, 255, 40)).save(os.path.join(HERE, "rowbg.png"))
    rounded_row(w, h, (255, 255, 255, 70), (255, 255, 255, 110)).save(os.path.join(HERE, "rowselected.png"))
    rounded_row(w, h, (40, 40, 40, 150)).save(os.path.join(HERE, "rowunavailable.png"))
    Image.new("RGBA", (226, 10), CLEAR).save(os.path.join(HERE, "linebg.png"))


def make_small():
    # colour swatch: white rounded bar, tinted at runtime
    sw = Image.new("RGBA", (5, 16), CLEAR)
    d = ImageDraw.Draw(sw)
    d.rounded_rectangle([0, 0, 4, 15], radius=1, fill=(255, 255, 255, 255))
    d.line([1, 1, 1, 14], fill=(255, 255, 255, 255))
    sw.save(os.path.join(HERE, "swatch.png"))

    # planet marker: a tiny globe with a ring, 7x7
    pm = Image.new("RGBA", (7, 7), CLEAR)
    d = ImageDraw.Draw(pm)
    d.ellipse([0, 0, 6, 6], fill=(40, 30, 10, 255))
    d.ellipse([1, 1, 5, 5], fill=(255, 205, 70, 255))
    d.point([(2, 2)], fill=(255, 245, 200, 255))
    pm.save(os.path.join(HERE, "planetmatch.png"))

    # MAX button, same shape language as /interface/button.png
    for name, base, text in (("maxbutton.png", (74, 74, 74, 255), (220, 220, 220, 255)),
                             ("maxbuttonhover.png", (110, 110, 110, 255), (255, 255, 255, 255))):
        im = Image.new("RGBA", (19, 11), CLEAR)
        d = ImageDraw.Draw(im)
        d.rounded_rectangle([0, 0, 18, 10], radius=1, fill=BLACK)
        d.rounded_rectangle([1, 1, 17, 9], radius=1, fill=base)
        # 3x5 pixel font "MAX"
        glyphs = {
            "M": ["X.X", "XXX", "XXX", "X.X", "X.X"],
            "A": [".X.", "X.X", "XXX", "X.X", "X.X"],
            "X": ["X.X", "X.X", ".X.", "X.X", "X.X"],
        }
        x = 4
        for ch in "MAX":
            for gy, line in enumerate(glyphs[ch]):
                for gx, c in enumerate(line):
                    if c == "X":
                        d.point((x + gx, 3 + gy), fill=text)
            x += 4
        im.save(os.path.join(HERE, name))



if __name__ == "__main__":
    make_frame()
    make_body()
    make_rows()
    make_small()
    print("kitchen art written to", HERE)
