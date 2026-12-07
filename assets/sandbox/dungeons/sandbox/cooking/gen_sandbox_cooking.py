#!/usr/bin/env python3
"""Generator for the cooking test kitchen (instance world "sandbox_cooking").

Run:  python3 gen_sandbox_cooking.py      (needs Pillow)
Writes, next to this script:
  sandbox_cooking.png           image dungeon part (1 px = 1 tile, image row 0 = top)
  sandbox_cooking.dungeon       dungeon definition (tileset + part)
  sandbox_cooking_layout.json   every coordinate the Lua side and the sbtest scenarios use

The building is only a shell: one long room with a tilled soil strip and a monster pen.
Stations, chests and crops are placed at runtime by the stagehand "sandboxcookingsetup"
(/debugscenarios/cooking/lib/kitchen.lua), because they need cookgen (planet varieties)
and fall back to other objects when Frackin' Universe is not loaded.

Engine facts (same as gen_sandbox_combat.py): image parts are read bottom-up; a FloatingDungeon
places its primary dungeon at x = 0 with the part's bottom edge at dungeonBaseHeight - height.
Object positions are the object's anchor tile (the tile just above the floor).
"""
import json
import os

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))

WORLD_SIZE = [1000, 600]
MARGIN = 4
B_W, B_H = 160, 22
IMG_W, IMG_H = B_W + 2 * MARGIN, B_H + 2 * MARGIN
BOTTOM_Y = 300
BASE_HEIGHT = BOTTOM_Y + IMG_H

FLOOR_ROWS = 4            # building rows 0..3 are floor
FLOOR_TOP = FLOOR_ROWS    # first interior row (object anchor row)
CEILING = B_H - 2         # rows CEILING.. are roof

tiles = []
_color_of = {}


def tile(key, comment, brush):
    if key in _color_of:
        return key
    n = len(tiles) + 1
    rgb = ((n * 53) % 256, (n * 97 + 40) % 256, (n * 151 + 80) % 256)
    while rgb in _color_of.values() or rgb == (255, 255, 255):
        n += 7
        rgb = ((n * 53) % 256, (n * 97 + 40) % 256, (n * 151 + 80) % 256)
    _color_of[key] = rgb
    tiles.append({"value": [rgb[0], rgb[1], rgb[2], 255], "comment": comment, "brush": brush})
    return key


NOTHING = tile("nothing", "untouched (void outside the building)", [])
SOLID = tile("solid", "wall", [["clear"], ["back", "concrete"], ["front", "concrete"]])
FLOOR = tile("floor", "floor", [["clear"], ["back", "concrete"], ["front", "lightmetal"]])
ROOM = tile("room", "kitchen interior", [["clear"], ["back", "smoothmetal"]])
SOIL = tile("soil", "tilled soil", [["clear"], ["back", "dirt"], ["front", "dirt", "tilled"]])
DIRT = tile("dirt", "dirt under the soil", [["clear"], ["back", "dirt"], ["front", "dirt"]])
FARM = tile("farm", "farm interior", [["clear"], ["back", "dirt"]])
PEN = tile("pen", "monster pen interior", [["clear"], ["back", "darksmoothstone"]])
GLASS = tile("glass", "pen window", [["clear"], ["front", "glass"]])
START = tile("start", "player start", [["clear"], ["back", "smoothmetal"], ["playerstart"]])
SETUP = tile("setup", "kitchen setup stagehand", [["clear"], ["back", "smoothmetal"],
                                                  ["stagehand", {"type": "sandboxcookingsetup"}]])

grid = [[NOTHING] * IMG_W for _ in range(IMG_H)]


def put(key, bx, by):
    grid[by + MARGIN][bx + MARGIN] = key


def fill(key, x0, y0, x1, y1):
    for by in range(y0, y1 + 1):
        for bx in range(x0, x1 + 1):
            put(key, bx, by)


def b2w(bx, by):
    return [bx + MARGIN, BOTTOM_Y + by + MARGIN]


# ---- shell ----------------------------------------------------------------------------------
fill(SOLID, 0, 0, B_W - 1, B_H - 1)
fill(FLOOR, 2, 0, B_W - 3, FLOOR_ROWS - 1)
fill(ROOM, 2, FLOOR_TOP, B_W - 3, CEILING - 1)

# zones (building x, inclusive)
SPAWN_B = (6, FLOOR_TOP)
STATION_X = [14, 22, 30, 38, 46, 54, 62]          # 8 tiles apart
STATION_KINDS = ["kitchen", "fermenter", "distillery", "winepress", "mashingtun", "coffee", "campfire"]
CHEST_X = [72, 76, 80, 84, 88, 92]
FARM_X0, FARM_X1 = 98, 129
PLOT_X = list(range(FARM_X0 + 1, FARM_X1, 4))     # 8 plots
WALL_X = 133
PEN_X0, PEN_X1 = 134, B_W - 3

fill(DIRT, FARM_X0, 0, FARM_X1, FLOOR_ROWS - 2)
fill(SOIL, FARM_X0, FLOOR_ROWS - 1, FARM_X1, FLOOR_ROWS - 1)
fill(FARM, FARM_X0, FLOOR_TOP, FARM_X1, CEILING - 1)
fill(PEN, PEN_X0, FLOOR_TOP, PEN_X1, CEILING - 1)
# pen wall: solid, with a glass window at eye height so you can watch (and shoot over the top)
fill(SOLID, WALL_X, FLOOR_TOP, WALL_X, FLOOR_TOP + 3)
fill(GLASS, WALL_X, FLOOR_TOP + 4, WALL_X, FLOOR_TOP + 6)

put(START, *SPAWN_B)
SETUP_B = (8, FLOOR_TOP + 2)
put(SETUP, *SETUP_B)

# ---- write -----------------------------------------------------------------------------------
img = Image.new("RGBA", (IMG_W, IMG_H))
for iy in range(IMG_H):
    for ix in range(IMG_W):
        rgb = _color_of[grid[iy][ix]]
        img.putpixel((ix, IMG_H - 1 - iy), (rgb[0], rgb[1], rgb[2], 255))
img.save(os.path.join(HERE, "sandbox_cooking.png"))

dungeon = {
    "metadata": {
        "name": "sandbox_cooking",
        "species": "generic",
        "rules": [],
        "anchor": ["kitchen"],
        "gravity": 80,
        "breathable": True,
        "maxRadius": 1000000,
        "maxParts": 1,
        "protected": False,
    },
    "tiles": tiles,
    "parts": [{"name": "kitchen", "rules": [], "def": ["image", ["sandbox_cooking.png"]]}],
}
with open(os.path.join(HERE, "sandbox_cooking.dungeon"), "w") as f:
    json.dump(dungeon, f, indent=2)
    f.write("\n")

spawn = b2w(*SPAWN_B)
spawn_foot = [spawn[0] + 0.5, spawn[1]]
layout = {
    "comment": "Generated by gen_sandbox_cooking.py; do not edit by hand.",
    "worldSize": WORLD_SIZE,
    "dungeonBaseHeight": BASE_HEIGHT,
    "imageSize": [IMG_W, IMG_H],
    "floorY": b2w(0, FLOOR_TOP)[1],
    "playerSpawn": spawn_foot,
    "setupStagehand": [b2w(*SETUP_B)[0] + 0.5, b2w(*SETUP_B)[1] + 0.5],
    "kitchenRect": b2w(2, FLOOR_TOP) + b2w(B_W - 2, CEILING),
    "stations": [{"kind": k, "pos": b2w(x, FLOOR_TOP)} for k, x in zip(STATION_KINDS, STATION_X)],
    "chests": [b2w(x, FLOOR_TOP) for x in CHEST_X],
    "plots": [b2w(x, FLOOR_TOP) for x in PLOT_X],
    "farmRect": b2w(FARM_X0, FLOOR_TOP) + b2w(FARM_X1 + 1, CEILING),
    "penRect": b2w(PEN_X0, FLOOR_TOP) + b2w(PEN_X1 + 1, CEILING),
    "penSpawn": [b2w((PEN_X0 + PEN_X1) // 2, FLOOR_TOP)[0] + 0.5, b2w(0, FLOOR_TOP)[1] + 2.5],
}
with open(os.path.join(HERE, "sandbox_cooking_layout.json"), "w") as f:
    json.dump(layout, f, indent=2)
    f.write("\n")

scen = os.path.join(HERE, "..", "..", "..", "debugscenarios", "cooking", "cooking.debugscenario")
if os.path.exists(scen):
    with open(scen) as f:
        d = json.load(f)
    d.setdefault("world", {})["spawn"] = spawn_foot
    with open(scen, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")

print("image %dx%d, dungeonBaseHeight %d, player spawn %s" % (IMG_W, IMG_H, BASE_HEIGHT, spawn_foot))
