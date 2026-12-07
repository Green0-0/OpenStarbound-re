#!/usr/bin/env python3
"""Generates the sprites of the re-combat test staves (projectiles, staff icons, recoloured
vanilla staff parts). Deterministic: run it again after changing a shape and commit the PNGs.

    python3 generate_sprites.py [path to unpacked vanilla assets]

Projectile sprites are written next to this file (one folder per projectile), staff art to
/items/active/reweapons/test/staff/art/. The hitboxes in the .projectile files are derived
from the numbers marked HITBOX below: change both together.
All sizes are in pixels (8 px = 1 block).
"""
import colorsys
import math
import os
import random
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
STAFF_ART = os.path.join(ASSETS, "items", "active", "reweapons", "test", "staff", "art")
VANILLA = sys.argv[1] if len(sys.argv) > 1 else os.path.normpath(
    os.path.join(ASSETS, "..", "..", "..", ".cache", "unpacked-vanilla"))


def save(img, *path):
    out = os.path.join(*path)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img.save(out)
    print("wrote", os.path.relpath(out, ASSETS), img.size)


def sheet(frames):
    w, h = frames[0].size
    out = Image.new("RGBA", (w * len(frames), h), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        out.paste(f, (i * w, 0))
    return out


def fade(img, k):
    """Multiplies alpha by k."""
    r, g, b, a = img.split()
    a = a.point(lambda v: int(v * k))
    return Image.merge("RGBA", (r, g, b, a))


def over(dst, src):
    return Image.alpha_composite(dst, src)


# ------------------------------------------------------------------ icicle wave
# One crescent of icicles pointing +x. Frame 28 x 48; the projectile grows from 0.4 to 1.3.
# HITBOX: convex "D" from x -4..13, y -23..23.

def icicle(d, tip, length, width, phase):
    x, y = tip
    body = [(x - length, y), (x - length * 0.45, y - width), (x, y), (x - length * 0.45, y + width)]
    d.polygon(body, fill=(126, 205, 255, 255), outline=(44, 104, 178, 255))
    d.line([(x - length + 2, y), (x - 2, y)], fill=(232, 251, 255, 255))
    if phase:
        d.point((x - length * 0.45, y - width + 1), fill=(255, 255, 255, 255))


def iciclewave():
    frames = []
    for f in range(3):
        img = Image.new("RGBA", (28, 48), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        # frost haze behind the front
        for i in range(-5, 6):
            y = 24 + i * 4
            x = 14 + 12 * math.cos(i / 5.5 * 1.25) - 9
            d.line([(x - 6 - (f * 2 + i) % 3, y), (x, y)], fill=(170, 225, 255, 70))
        for i in range(-3, 4):
            a = i / 3.0 * 1.15
            x = 14 + 13 * math.cos(a)
            y = 24 + 22 * math.sin(a)
            length = 13 - abs(i) * 1.2 + ((i + f) % 2)
            icicle(d, (round(x), round(y)), length, 2.4 - abs(i) * 0.15, (i + f) % 3 == 0)
        frames.append(img)
    save(sheet(frames), HERE, "iciclewave", "iciclewave.png")


# ------------------------------------------------------------------ hurricane
# Spinning ball of wind. Frame 44 x 44, 6 loop frames + 6 wind-down frames.
# HITBOX: circle radius 18.

def hurricane_frame(angle, strength=1.0, radius=20.0):
    S = 4                                    # supersampling keeps the thin arcs smooth, then threshold
    img = Image.new("RGBA", (44 * S, 44 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = 22 * S
    d.ellipse([c - 17 * S, c - 17 * S, c + 17 * S, c + 17 * S], fill=(205, 240, 232, int(46 * strength)))
    d.ellipse([c - 11 * S, c - 11 * S, c + 11 * S, c + 11 * S], fill=(225, 250, 244, int(60 * strength)))
    for arm in range(3):
        base = angle + arm * 2 * math.pi / 3
        for layer, (col, wmul) in enumerate([((120, 190, 180), 1.0), ((236, 255, 250), 0.45)]):
            pts = []
            for i in range(0, 40):
                t = i / 39.0
                r = (3 + (radius - 3) * t) * S
                th = base + t * 3.4
                pts.append((c + r * math.cos(th), c + r * math.sin(th)))
            for i in range(len(pts) - 1):
                t = i / 39.0
                w = max(1, int((1.0 + 3.2 * math.sin(math.pi * t)) * wmul * S))
                alpha = int(255 * strength * (0.35 + 0.65 * math.sin(math.pi * min(1, t * 1.15))))
                d.line([pts[i], pts[i + 1]], fill=col + (alpha,), width=w)
    img = img.resize((44, 44), Image.BOX)
    return img


def hurricane():
    frames = [hurricane_frame(-i * (2 * math.pi / 3) / 6) for i in range(6)]
    for i, (k, r) in enumerate([(0.85, 20), (0.7, 19), (0.55, 17), (0.4, 15), (0.26, 13), (0.12, 11)]):
        frames.append(hurricane_frame(-(6 + i) * (2 * math.pi / 3) / 6, k, r))
    save(sheet(frames), HERE, "hurricane", "hurricane.png")


# ------------------------------------------------------------------ tendril (shotgun pellet)
# Frame 96 x 11, the head sits at the frame centre (x 48) and the body trails to the left, so
# the sprite is a long tentacle BEHIND the projectile position. 2 wind-up frames (growing),
# 4 loop frames (travelling wave).  HITBOX: head, x -5..2, y -2.5..2.5.

PURPLE_DARK = (58, 22, 82, 255)
PURPLE = (128, 62, 168, 255)
PURPLE_LIGHT = (203, 140, 232, 255)
PINK = (255, 170, 230, 255)


def tendril_frame(length, phase):
    img = Image.new("RGBA", (96, 11), (0, 0, 0, 0))
    px = img.load()
    for x in range(48 - length, 49):
        t = (x - (48 - length)) / float(max(1, length))          # 0 tail .. 1 head
        amp = 2.6 * (1 - t) ** 0.7 * min(1.0, length / 20.0)
        cy = 5 + amp * math.sin((x * 0.42) + phase)
        half = 0.4 + 2.1 * t ** 0.8
        for y in range(11):
            dy = abs(y - cy)
            if dy <= half + 0.9:
                if dy > half:
                    col = PURPLE_DARK[:3] + (int(120 + 135 * t),)
                elif dy < half * 0.45:
                    col = PURPLE_LIGHT if (x // 3) % 2 == 0 else PINK
                else:
                    col = PURPLE
                if 0 <= x < 96:
                    px[x, y] = col
    # bright head
    for (x, y) in [(48, 5), (49, 5), (47, 4), (47, 6)]:
        px[x, y] = (255, 225, 250, 255)
    return img


def tendril():
    frames = [tendril_frame(14, 0.0), tendril_frame(30, 0.8)]
    frames += [tendril_frame(44, 1.6 + i * math.pi / 2) for i in range(4)]
    save(sheet(frames), HERE, "tendril", "tendril.png")


# ------------------------------------------------------------------ giant tentacle
# Frame 112 x 28. The base sits at the frame centre (x 56) and the tentacle extends to +x; the
# projectile is fired straight up, so +x is "up" in the world and the left half stays empty.
# 4 wind-up frames (eruption), 8 loop frames (sway), 4 wind-down frames (retract).
# HITBOX: x 0..54 (from the base), y -8..8.

def tentacle_frame(length, sway, alpha=1.0):
    S = 3
    img = Image.new("RGBA", (112 * S, 28 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    n = 60
    spine = []
    for i in range(n + 1):
        t = i / float(n)
        x = 56 + length * t
        y = 14 + (1.5 + 4.0 * t) * math.sin(t * 5.2 + sway) * t ** 0.6
        spine.append((x, y, t))
    for pas, (col, shrink) in enumerate([(PURPLE_DARK, 0.0), (PURPLE, 1.1), (PURPLE_LIGHT, 3.2)]):
        for (x, y, t) in spine:
            half = (8.0 * (1 - t) ** 0.85 + 1.3) * min(1.0, length / 26.0 + 0.35) - shrink
            if pas == 2:
                y -= half * 0.35 + 1.0                           # highlight strip along one side
                half = max(0.0, half * 0.45)
            if half <= 0.2:
                continue
            d.ellipse([(x - half) * S, (y - half) * S, (x + half) * S, (y + half) * S], fill=col)
    # suckers along the other side
    for i in range(6, n - 4, 6):
        x, y, t = spine[i]
        half = (8.0 * (1 - t) ** 0.85 + 1.3) * min(1.0, length / 26.0 + 0.35)
        r = max(0.6, half * 0.22)
        cy = y + half * 0.45
        d.ellipse([(x - r) * S, (cy - r) * S, (x + r) * S, (cy + r) * S], fill=PINK)
    img = img.resize((112, 28), Image.LANCZOS)
    # crisp pixel-art edge: threshold alpha
    r, g, b, a = img.split()
    a = a.point(lambda v: 255 if v > 110 else 0)
    img = Image.merge("RGBA", (r, g, b, a))
    # nothing below the ground line
    img.paste((0, 0, 0, 0), (0, 0, 56, 28))
    return fade(img, alpha) if alpha < 1 else img


def tentacle():
    frames = [tentacle_frame(L, 0.3 * i) for i, L in enumerate([12, 30, 48, 55])]
    frames += [tentacle_frame(52, 0.9 + i * 2 * math.pi / 8) for i in range(8)]
    frames += [tentacle_frame(L, 0.9 - 0.4 * i) for i, L in enumerate([44, 32, 20, 9])]
    save(sheet(frames), HERE, "tentacle", "tentacle.png")


# ------------------------------------------------------------------ ice field
# Translucent disc. Frame 112 x 112, radius 56 (= 7 blocks at scale 1). 4 loop frames
# (sparkle), 4 wind-down frames (fade).  HITBOX: the field behaviour uses radius 7 blocks.

def icefield_frame(seed, k=1.0):
    S = 2
    R = 56
    img = Image.new("RGBA", (112 * S, 112 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = 56 * S
    d.ellipse([c - R * S + 1, c - R * S + 1, c + R * S - 1, c + R * S - 1], fill=(120, 200, 255, 40))
    d.ellipse([c - 40 * S, c - 40 * S, c + 40 * S, c + 40 * S], fill=(150, 215, 255, 30))
    # frost spokes
    for i in range(12):
        a = i * math.pi / 6 + 0.13
        for (r0, r1, al) in [(10, 52, 60), (30, 54, 40)]:
            aa = a + (0.0 if r0 == 10 else math.pi / 12)
            d.line([(c + r0 * S * math.cos(aa), c + r0 * S * math.sin(aa)),
                    (c + r1 * S * math.cos(aa), c + r1 * S * math.sin(aa))], fill=(215, 242, 255, al), width=S)
        for rb in (26, 40):
            bx, by = c + rb * S * math.cos(a), c + rb * S * math.sin(a)
            for s in (-1, 1):
                d.line([(bx, by), (bx + 7 * S * math.cos(a + s * 0.9), by + 7 * S * math.sin(a + s * 0.9))],
                       fill=(215, 242, 255, 70), width=S)
    # rim
    d.ellipse([c - R * S + 1, c - R * S + 1, c + R * S - 1, c + R * S - 1], outline=(230, 248, 255, 215), width=2 * S)
    d.ellipse([c - (R - 4) * S, c - (R - 4) * S, c + (R - 4) * S, c + (R - 4) * S], outline=(150, 215, 255, 110), width=S)
    img = img.resize((112, 112), Image.BOX)
    # sparkles (crisp, per frame)
    rnd = random.Random(seed)
    px = img.load()
    for _ in range(26):
        a = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(6, 52)
        x, y = int(56 + r * math.cos(a)), int(56 + r * math.sin(a))
        px[x, y] = (255, 255, 255, 230)
        if rnd.random() < 0.4:
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                px[x + dx, y + dy] = (210, 240, 255, 150)
    return fade(img, k) if k < 1 else img


def icefield():
    frames = [icefield_frame(100 + i) for i in range(4)]
    frames += [icefield_frame(200 + i, k) for i, k in enumerate([0.75, 0.5, 0.28, 0.1])]
    save(sheet(frames), HERE, "icefield", "icefield.png")


# ------------------------------------------------------------------ ember ring
# Ring of fire. Frame 96 x 96, outer radius 44 (= 5.5 blocks at scale 1). 2 loop frames,
# 3 wind-down frames.  HITBOX: disc radius 44 (the ring sweeps the inside while it grows).

def emberring_frame(seed, k=1.0):
    S = 3
    img = Image.new("RGBA", (96 * S, 96 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = 48 * S
    rnd = random.Random(seed)
    d.ellipse([c - 40 * S, c - 40 * S, c + 40 * S, c + 40 * S], fill=(255, 120, 30, 26))
    n = 72
    for (col, rin, rout, jag) in [((200, 40, 16, 235), 35, 44, 3.0), ((255, 138, 28, 245), 36.5, 41.5, 1.6),
                                  ((255, 232, 120, 255), 37.5, 39.5, 0.6)]:
        outer, inner = [], []
        for i in range(n):
            a = i * 2 * math.pi / n
            ro = rout - rnd.uniform(0, jag) - (jag if i % 2 else 0)
            ri = rin + rnd.uniform(0, jag * 0.5)
            outer.append((c + ro * S * math.cos(a), c + ro * S * math.sin(a)))
            inner.append((c + ri * S * math.cos(a), c + ri * S * math.sin(a)))
        ring = Image.new("RGBA", img.size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(ring)
        rd.polygon(outer, fill=col)
        rd.polygon(inner, fill=(0, 0, 0, 0))
        img = over(img, ring)
    img = img.resize((96, 96), Image.LANCZOS)
    r, g, b, a = img.split()
    a = a.point(lambda v: 0 if v < 14 else (v if v < 60 else 255))
    img = Image.merge("RGBA", (r, g, b, a))
    return fade(img, k) if k < 1 else img


def emberring():
    frames = [emberring_frame(1), emberring_frame(2)]
    frames += [emberring_frame(3 + i, k) for i, k in enumerate([0.7, 0.42, 0.18])]
    save(sheet(frames), HERE, "emberring", "emberring.png")


# ------------------------------------------------------------------ updraft
# Column of rising wind. Frame 128 x 56; the base sits at the frame centre (x 64), the
# column extends to +x (the projectile points straight up). 6 frames, plays once.
# HITBOX: x -8..52 (from the base), y -26..26.

def updraft_frame(i, n=6):
    img = Image.new("RGBA", (128, 56), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rnd = random.Random(7)
    k = math.sin(math.pi * (i + 0.6) / (n + 0.2))             # fade in / out
    d.polygon([(58, 4), (112, 12), (116, 28), (112, 44), (58, 52)], fill=(215, 245, 238, int(34 * k)))
    for s in range(22):
        y = rnd.randint(4, 51)
        speed = rnd.uniform(9, 15)
        length = rnd.randint(9, 20)
        x0 = 56 + (rnd.uniform(0, 52) + i * speed) % 58
        squeeze = 1 - 0.35 * (x0 - 56) / 58.0                  # the column narrows toward the top
        yy = 28 + (y - 28) * squeeze
        col = (238, 255, 250, int(235 * k)) if s % 3 else (140, 205, 195, int(220 * k))
        d.line([(x0, yy), (min(120, x0 + length), yy)], fill=col)
        if s % 4 == 0:
            d.line([(x0 + 2, yy + 1), (min(120, x0 + length - 3), yy + 1)], fill=(140, 205, 195, int(150 * k)))
    # dust ring at the base
    for s in range(9):
        y = 6 + s * 5.5 + (i % 2)
        d.line([(56 + i * 1.5, y), (60 + i * 2.5, y)], fill=(250, 255, 252, int(200 * k)))
    img.paste((0, 0, 0, 0), (0, 0, 54, 56))
    return img


def updraft():
    save(sheet([updraft_frame(i) for i in range(6)]), HERE, "updraft", "updraft.png")


# ------------------------------------------------------------------ staff art

def hue_shift(img, shift, sat=1.0, val=1.0):
    img = img.convert("RGBA")
    px = img.load()
    for y in range(img.size[1]):
        for x in range(img.size[0]):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255.0, g / 255.0, b / 255.0)
            h = (h + shift) % 1.0
            s = min(1.0, s * sat)
            v = min(1.0, v * val)
            r, g, b = colorsys.hsv_to_rgb(h, s, v)
            px[x, y] = (int(r * 255), int(g * 255), int(b * 255), a)
    return img


def staff_art():
    base = os.path.join(VANILLA, "items", "active", "weapons", "staff", "generated")
    if not os.path.isdir(base):
        print("vanilla staff parts not found at", base, "- staff art not regenerated")
        return

    def part(kind, name):
        return Image.open(os.path.join(base, kind, name + ".png")).convert("RGBA")

    # recoloured vanilla stones / charge glows for the two themes vanilla has no colour for
    stones = {
        "ice": part("stone", "ice"),
        "fire": part("stone", "fire"),
        "wind": hue_shift(part("stone", "ice"), -0.08, 0.35, 1.1),
        "tentacle": hue_shift(part("stone", "poison"), 0.55, 1.15, 1.0),
    }
    save(stones["wind"], STAFF_ART, "stone_wind.png")
    save(stones["tentacle"], STAFF_ART, "stone_tentacle.png")
    save(hue_shift(part("glow", "ice"), -0.08, 0.35, 1.1), STAFF_ART, "glow_wind.png")
    save(hue_shift(part("glow", "poison"), 0.55, 1.15, 1.0), STAFF_ART, "glow_tentacle.png")

    # inventory icons / reWeapon.sprite: handle + crown + stone flattened (parts are 20 x 50)
    for name, handle, crown, stone in [("icestaff", "1", "3", "ice"), ("firestaff", "9", "1", "fire"),
                                       ("windstaff", "3", "6", "wind"), ("tentaclestaff", "7", "4", "tentacle")]:
        img = Image.new("RGBA", (20, 50), (0, 0, 0, 0))
        for layer in (part("handle", handle), part("crown", crown), stones[stone]):
            img = over(img, layer)
        save(img, STAFF_ART, name + ".png")


if __name__ == "__main__":
    iciclewave()
    hurricane()
    tendril()
    tentacle()
    icefield()
    emberring()
    updraft()
    staff_art()
