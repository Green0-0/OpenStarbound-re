#!/usr/bin/env python3
"""Generates the art of the re_lightningfield status effect.

  clouds.png   storm cloud that hangs over the buffed entity: 3 rows of 4 frames (72x24)
               row "form" (the cloud gathers), "loop" (rolling, an inner flash on frame 3),
               "fade" (blinks: the buff is about to end)
  re_lightningfield_icon.png   16x16 status bar icon

Run from anywhere:  python3 generate_sprites.py
"""
import math
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
FW, FH = 72, 24

OUTLINE = (18, 16, 26, 255)
BELLY = (46, 50, 70, 255)
BODY = (74, 82, 108, 255)
TOP = (120, 130, 162, 255)
FLASH = (214, 232, 255, 255)
GLOW = (150, 172, 214, 255)
BOLT = (255, 246, 150, 255)

# lobes of the cloud: (x, y, radius), y measured from the top of the frame
LOBES = [(14, 15, 6.5), (24, 11, 8.5), (36, 9.5, 9.5), (48, 11.5, 8.5), (58, 15, 6.5), (30, 16, 6), (44, 16, 6)]


def cloud(scale, phase, flash=False, alpha=255):
    img = Image.new("RGBA", (FW, FH), (0, 0, 0, 0))
    cx = FW / 2
    lobes = []
    for i, (x, y, r) in enumerate(LOBES):
        wob = math.sin(phase * math.pi / 2 + i * 1.7)
        lobes.append((cx + (x - cx) * scale + wob * 0.8, 14 + (y - 14) * scale + math.cos(phase * math.pi / 2 + i) * 0.5, r * scale + wob * 0.4))
    for y in range(FH):
        for x in range(FW):
            best = None
            for lx, ly, lr in lobes:
                d = math.hypot(x + 0.5 - lx, (y + 0.5 - ly) * 1.25) - lr
                if best is None or d < best[0]:
                    best = (d, ly, lr)
            d, ly, lr = best
            if d > 1.0 or y > 20:
                continue
            if d > 0 or y == 20:
                col = OUTLINE
            elif y + 0.5 < ly - lr * 0.35 and d > -3.5:
                col = TOP
            elif y >= 17:
                col = BELLY
            else:
                col = BODY
            if flash and col in (BODY, BELLY):
                # sheet lightning inside the cloud: a soft bright core
                e = math.hypot((x + 0.5 - cx) / (17 * scale), (y + 0.5 - 14) / 4.5)
                if e < 0.55:
                    col = FLASH
                elif e < 1.0 and (x + y) % 2 == 0:
                    col = GLOW
            img.putpixel((x, y), col[:3] + (alpha,))
    return img


def sheet():
    img = Image.new("RGBA", (FW * 4, FH * 3), (0, 0, 0, 0))
    for f in range(4):
        img.paste(cloud((0.3, 0.55, 0.85, 1.0)[f], f, alpha=(150, 200, 235, 255)[f]), (f * FW, 0))
        img.paste(cloud(1.0, f, flash=(f == 2)), (f * FW, FH))
        img.paste(cloud(1.0, f, flash=(f == 0), alpha=(255, 110, 255, 110)[f]), (f * FW, FH * 2))
    return img


def icon():
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for y in range(16):
        for x in range(16):
            d = min(math.hypot(x + 0.5 - cx, (y + 0.5 - cy) * 1.2) - r for cx, cy, r in ((5, 6, 3.5), (9, 5, 4.2), (12, 7, 3)))
            if y > 8:
                continue
            if d <= 0:
                img.putpixel((x, y), TOP if y < 5 else BODY)
            elif d <= 1:
                img.putpixel((x, y), OUTLINE)
    for x, y in ((9, 9), (8, 10), (7, 11), (8, 11), (9, 11), (8, 12), (7, 13), (6, 14)):
        img.putpixel((x, y), BOLT)
    for x, y in ((10, 9), (9, 10), (10, 11), (9, 12), (8, 13), (7, 14)):
        img.putpixel((x, y), (214, 150, 40, 255))
    return img


def main():
    sheet().save(os.path.join(HERE, "clouds.png"))
    icon().save(os.path.join(HERE, "re_lightningfield_icon.png"))
    print("wrote clouds.png", (FW * 4, FH * 3), "and re_lightningfield_icon.png")


if __name__ == "__main__":
    main()
