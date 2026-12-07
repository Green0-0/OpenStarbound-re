#!/usr/bin/env python3
"""Generates ammopickup.png / ammopickup.frames (the gun ammo pickup, re_ammopickup).

Strip layout (12x12 px frames):  2 windup frames (spark, white pop), 6 loop frames
(glowing cartridge with a travelling glint, breathing halo and a 1 px bob), 4 winddown
frames (fade out when the pickup expires). The projectile config must use
frameNumber 6, windupFrames 2, winddownFrames 4.

Run from anywhere:  python3 generate_ammopickup.py
(Supersedes the ammo pickup strip written by ../generate_sprites.py.)
"""
import json
import math
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
S = 12
OUTLINE = (30, 20, 16, 255)
TIP_L, TIP_D = (255, 170, 96, 255), (214, 110, 52, 255)
BRASS_L, BRASS_M, BRASS_D = (255, 244, 176, 255), (255, 208, 84, 255), (206, 142, 40, 255)
RIM = (150, 96, 30, 255)
HALO = (255, 220, 120)

# cartridge pixels relative to the frame (x, y from the top), upright, 3 px wide
BODY = {}
BODY[(6, 2)] = TIP_L
for x, col in ((5, TIP_L), (6, TIP_L), (7, TIP_D)):
    BODY[(x, 3)] = col
for x, col in ((5, TIP_D), (6, TIP_D), (7, TIP_D)):
    BODY[(x, 4)] = col
for y in (5, 6, 7, 8):
    BODY[(5, y)] = BRASS_L
    BODY[(6, y)] = BRASS_M
    BODY[(7, y)] = BRASS_D
for x in (5, 6, 7):
    BODY[(x, 9)] = RIM


def frame(halo_radius, halo_alpha, bob=0, glint=None, alpha=1.0, white=0.0):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    c = (S - 1) / 2
    px = img.load()
    # soft halo (behind everything)
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - c, y - c - 0.5 + bob)
            if d <= halo_radius:
                a = halo_alpha * (1 - (d / (halo_radius + 0.6)) ** 2)
                px[x, y] = (HALO[0], HALO[1], HALO[2], int(max(0, min(255, a * alpha))))
    body = {(x, y - bob): col for (x, y), col in BODY.items()}
    # outline
    for (x, y) in body:
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            p = (x + dx, y + dy)
            if p not in body and 0 <= p[0] < S and 0 <= p[1] < S:
                px[p[0], p[1]] = (OUTLINE[0], OUTLINE[1], OUTLINE[2], int(255 * alpha))
    for (x, y), col in body.items():
        if 0 <= y < S:
            r, g, b = (int(col[i] + (255 - col[i]) * white) for i in range(3))
            px[x, y] = (r, g, b, int(255 * alpha))
    if glint is not None:
        gx, gy = glint
        gy -= bob
        if (gx, gy + bob) in BODY:
            px[gx, gy] = (255, 255, 255, int(255 * alpha))
    return img


def spark():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    px = img.load()
    for x, y in ((5, 5), (6, 5), (5, 6), (6, 6)):
        px[x, y] = (255, 255, 255, 255)
    for x, y in ((4, 5), (4, 6), (7, 5), (7, 6), (5, 4), (6, 4), (5, 7), (6, 7)):
        px[x, y] = (255, 232, 150, 255)
    return img


def main():
    frames = [spark(), frame(5.4, 150, white=0.8)]
    loop = 6
    glints = [(5, 8), (5, 6), (6, 4), None, None, None]
    bobs = [0, 0, 1, 1, 1, 0]
    for f in range(loop):
        pulse = 0.5 + 0.5 * math.sin(f / loop * 2 * math.pi)
        frames.append(frame(4.2 + 1.2 * pulse, 70 + 80 * pulse, bob=bobs[f], glint=glints[f]))
    for a in (0.8, 0.55, 0.32, 0.14):
        frames.append(frame(4.4, 80, alpha=a))
    strip = Image.new("RGBA", (S * len(frames), S), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        strip.paste(f, (i * S, 0))
    strip.save(os.path.join(HERE, "ammopickup.png"))
    with open(os.path.join(HERE, "ammopickup.frames"), "w") as fh:
        json.dump({"frameGrid": {"size": [S, S], "dimensions": [len(frames), 1],
                                 "names": [[str(i) for i in range(len(frames))]]}}, fh, indent=2)
        fh.write("\n")
    print("wrote ammopickup.png", strip.size, "frames", len(frames))


if __name__ == "__main__":
    main()
