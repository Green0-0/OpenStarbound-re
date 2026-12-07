#!/usr/bin/env python3
"""Generates the sprites of the melee test weapon projectiles.

  swordenergy/swordenergy.png          crescent slash, 4 frames of 20x48, faces +x
  lightningstrike/lightningstrike.png  bolt from above ending at the sprite centre, 4 frames of 32x144
  plungeimpact/plungeimpact.png        ground dust ring, 4 frames of 64x16

Run from anywhere:  python3 generate_sprites.py   (writes into the sub folders next to it)
"""
import math
import os
import random
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))


def save(img, rel):
    path = os.path.join(HERE, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    print("wrote", rel, img.size)


def put(img, x, y, col):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), col)


# ---------------------------------------------------------------- crescent slash

def crescent():
    fw, fh, frames = 20, 48, 4
    img = Image.new("RGBA", (fw * frames, fh), (0, 0, 0, 0))
    cy = (fh - 1) / 2
    # outer circle and the circle that cuts the back out of it
    ox, orad = -12.0, 30.0
    ix, irad = -21.0, 36.0
    core = (240, 252, 255, 255)
    mid = (140, 232, 255, 255)
    rim = (56, 150, 255, 255)
    glow = (56, 150, 255, 110)
    for f in range(frames):
        for y in range(fh):
            for x in range(fw):
                px, py = x + 0.5, y + 0.5 - 0.5
                do = math.hypot(px - ox, py - cy) - orad      # < 0 inside the outer circle
                di = math.hypot(px - ix, py - cy) - irad      # > 0 outside the inner circle
                if do <= 0 and di >= 0:
                    depth = min(-do, di)
                    # shimmer: a bright band travels along the blade
                    band = abs(((y / fh) * 4 - f) % 4 - 2)
                    if depth >= 1.2 or (depth >= 0.6 and band < 0.6):
                        col = core
                    elif depth >= 0.5:
                        col = mid
                    else:
                        col = rim
                    put(img, f * fw + x, y, col)
                elif do <= 1.0 and di >= -1.0 and abs(py - cy) < 22.5:
                    put(img, f * fw + x, y, glow)
        # trailing motes behind the blade
        rnd = random.Random(40 + f)
        for _ in range(7):
            y = rnd.randint(6, fh - 7)
            edge = ox + math.sqrt(max(0.0, orad * orad - (y - cy) ** 2))
            x = int(edge - rnd.randint(5, 9))
            put(img, f * fw + x, y, (140, 232, 255, rnd.choice((90, 140, 190))))
    return img


# ---------------------------------------------------------------- lightning strike

def bolt_path(rnd, x0, y0, x1, y1, step=6, jitter=5):
    pts = [(x0, y0)]
    n = max(1, int(abs(y1 - y0) / step))
    for i in range(1, n):
        t = i / n
        x = x0 + (x1 - x0) * t + rnd.uniform(-jitter, jitter)
        pts.append((x, y0 + (y1 - y0) * t))
    pts.append((x1, y1))
    return pts


def draw_path(img, ox, pts, half, col):
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        n = int(max(abs(bx - ax), abs(by - ay)) * 2) + 1
        for i in range(n + 1):
            t = i / n
            x, y = ax + (bx - ax) * t, ay + (by - ay) * t
            for dx in range(-half, half + 1):
                put(img, ox + int(round(x)) + dx, int(round(y)), col)


def lightning():
    fw, fh, frames = 32, 144, 4
    img = Image.new("RGBA", (fw * frames, fh), (0, 0, 0, 0))
    cx, cy = fw // 2, fh // 2
    white = (255, 255, 255, 255)
    pale = (190, 226, 255, 255)
    blue = (88, 150, 255, 255)
    dim = (88, 150, 255, 120)
    for f in range(frames):
        rnd = random.Random(7 + (0 if f < 2 else f))
        pts = bolt_path(rnd, cx + rnd.uniform(-6, 6), 0, cx, cy)
        ox = f * fw
        if f == 0:
            draw_path(img, ox, pts, 2, blue)
            draw_path(img, ox, pts, 1, pale)
            draw_path(img, ox, pts, 0, white)
        elif f == 1:
            draw_path(img, ox, pts, 1, blue)
            draw_path(img, ox, pts, 0, white)
            # a short fork
            k = len(pts) // 2
            fork = bolt_path(rnd, pts[k][0], pts[k][1], pts[k][0] + rnd.choice((-9, 9)), pts[k][1] + 22, 5, 3)
            draw_path(img, ox, fork, 0, pale)
        elif f == 2:
            draw_path(img, ox, pts, 1, dim)
            draw_path(img, ox, pts, 0, pale)
        else:
            draw_path(img, ox, pts, 0, dim)
        # impact burst at the centre
        radius = (7, 9, 6, 3)[f]
        for a in range(0, 360, 45):
            for r in range(2, radius + 1):
                x = cx + int(round(math.cos(math.radians(a)) * r))
                y = cy + int(round(math.sin(math.radians(a)) * r * 0.7))
                put(img, ox + x, y, white if r < radius - 2 else (pale if f < 2 else dim))
        if f < 3:
            for dy in range(-2, 3):
                for dx in range(-3, 4):
                    if abs(dx) + abs(dy) <= 3:
                        put(img, ox + cx + dx, cy + dy, white)
    return img


# ---------------------------------------------------------------- plunge impact

def plunge_impact():
    fw, fh, frames = 64, 16, 4
    img = Image.new("RGBA", (fw * frames, fh), (0, 0, 0, 0))
    cx = fw / 2
    light = (236, 238, 244, 255)
    mid = (190, 196, 210, 255)
    dark = (128, 134, 152, 255)
    for f in range(frames):
        rnd = random.Random(90 + f)
        reach = (10, 18, 25, 29)[f]          # how far the dust front is from the centre
        height = (9, 11, 8, 5)[f]
        alpha = (255, 255, 200, 120)[f]
        for side in (-1, 1):
            # a front puff and a few trailing blobs along the ground
            blobs = [(reach, height * 0.5, 5.2 - f * 0.8)]
            for i in range(5):
                blobs.append((reach * (i + 1) / 5.0, rnd.uniform(2.0, height * 0.5), rnd.uniform(2.4, 4.0 - f * 0.5)))
            for bx, by, br in blobs:
                px, py = cx + side * bx, fh - 1 - by
                for y in range(fh):
                    for x in range(fw):
                        d = math.hypot(x + 0.5 - px, y + 0.5 - py)
                        if d <= br:
                            col = light if d < br - 1.4 else (mid if d < br - 0.6 else dark)
                            put(img, f * fw + x, y, col[:3] + (alpha,))
        # the shock line on the ground
        for x in range(int(cx - reach), int(cx + reach) + 1):
            if rnd.random() < 0.8:
                put(img, f * fw + x, fh - 1, mid[:3] + (alpha,))
    return img


def main():
    save(crescent(), "swordenergy/swordenergy.png")
    save(lightning(), "lightningstrike/lightningstrike.png")
    save(plunge_impact(), "plungeimpact/plungeimpact.png")


if __name__ == "__main__":
    main()
