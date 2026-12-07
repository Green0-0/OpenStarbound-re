#!/usr/bin/env python3
"""Generates the sprites (+ .frames) of the test gun projectiles. Each is a single frame
tracer pointing right (+x), bright head, fading tail, fullbright in the config.
Run from anywhere:  python3 generate_gun_projectiles.py
"""
import json
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))


def tracer(length, head, body, tail, thick=1, fins=None):
    h = 3 if not fins else 5
    img = Image.new("RGBA", (length, h), (0, 0, 0, 0))
    mid = h // 2
    for x in range(length):
        k = x / (length - 1)
        if x >= length - 3:
            col = head
        elif k > 0.45:
            col = body
        else:
            col = (tail[0], tail[1], tail[2], int(40 + 215 * (k / 0.45)))
        img.putpixel((x, mid), col)
        if thick > 1 and x >= length - 5:
            a = 150 if x < length - 1 else 90
            img.putpixel((x, mid - 1), (body[0], body[1], body[2], a))
            img.putpixel((x, mid + 1), (body[0], body[1], body[2], a))
    if fins:
        for x in range(1, 4):
            img.putpixel((x, mid - 2 + (x // 2)), fins)
            img.putpixel((x, mid + 2 - (x // 2)), fins)
    return img


def save(name, img):
    d = os.path.join(HERE, name)
    os.makedirs(d, exist_ok=True)
    img.save(os.path.join(d, name + ".png"))
    with open(os.path.join(d, name + ".frames"), "w") as fh:
        json.dump({"frameGrid": {"size": list(img.size), "dimensions": [1, 1], "names": [["0"]]}}, fh, indent=2)
        fh.write("\n")
    print("wrote", name, img.size)


def main():
    white = (255, 255, 255, 255)
    save("gunbullet", tracer(14, white, (255, 232, 140, 255), (255, 190, 70), thick=2))
    save("gunrifleround", tracer(17, white, (255, 190, 96, 255), (255, 130, 50)))
    save("gunrifleroundhot", tracer(19, white, (255, 150, 70, 255), (255, 70, 30), thick=2))
    save("gunpellet", tracer(7, white, (255, 220, 150, 255), (255, 170, 90)))
    save("gunmarkdart", tracer(13, white, (255, 226, 110, 255), (255, 170, 40), thick=2, fins=(255, 208, 84, 255)))
    save("gunricochet", tracer(18, white, (255, 246, 190, 255), (255, 214, 110), thick=2))
    save("gunsniperround", tracer(26, white, (190, 236, 255, 255), (110, 190, 255), thick=2))


if __name__ == "__main__":
    main()
