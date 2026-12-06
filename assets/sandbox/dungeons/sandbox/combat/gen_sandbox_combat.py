#!/usr/bin/env python3
"""Generator for the sandbox combat-testing building (instance world "sandbox_combat").

Run:  python3 gen_sandbox_combat.py      (needs Pillow)
Writes, next to this script:
  sandbox_combat.png           image dungeon part (1 px = 1 tile, image row 0 = top)
  sandbox_combat.dungeon       dungeon definition (tileset + part)
  sandbox_combat_layout.json   single source of truth for coordinates used by Lua and by
                               /debugscenarios/combat/combat.debugscenario (spawn point)

Engine facts this relies on (source/game/StarDungeon*.cpp, StarWorldServer.cpp):
  * Image parts are read bottom-up (png row 0 is the TOP of the part, y=0 is the bottom row).
  * A FloatingDungeon world places its primaryDungeon at x = 0 and, for an anchor part without
    worldGen* rules, with the part's BOTTOM edge at dungeonBaseHeight - partHeight.
    So world = (imageX, BASE_HEIGHT - IMG_H + imageYFromBottom).
  * Objects are placed at the pixel position; their "spaces" are relative to that tile.
  * The primary dungeon gets DungeonId 0; metadata "protected": true protects it.

To extend the building: edit the paint_* calls below and rerun; then copy the printed spawn
into combat.debugscenario ("world.spawn") if it changed (the script also patches it in place).
"""
import json
import os

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))

# --- world placement (must match dungeon_worlds.config.patch) ------------------------------
WORLD_SIZE = [1000, 600]
MARGIN = 4                       # empty border around the building inside the image
B_W, B_H = 100, 29               # building size in tiles
IMG_W, IMG_H = B_W + 2 * MARGIN, B_H + 2 * MARGIN
BOTTOM_Y = 300                   # world y of the image's bottom row
BASE_HEIGHT = BOTTOM_Y + IMG_H   # dungeonBaseHeight for dungeon_worlds.config

# --- tileset --------------------------------------------------------------------------------
WALL_FG, WALL_BG = "concrete", "concrete"
FLOOR_FG = "lightmetal"
ROOM_BG = "smoothmetal"
ARENA_BG = "darksmoothstone"
PLATFORM = "modernplatform"
GLASS = "glass"

tiles = []        # tileset entries
_color_of = {}    # key -> rgb


def tile(key, comment, brush):
    """Register a tileset entry with a unique, deterministic colour."""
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
SOLID = tile("solid", "protected wall", [["clear"], ["back", WALL_BG], ["front", WALL_FG]])
FLOOR = tile("floor", "protected floor", [["clear"], ["back", WALL_BG], ["front", FLOOR_FG]])
ROOM = tile("room", "armory interior", [["clear"], ["back", ROOM_BG]])
ARENA = tile("arena", "arena interior", [["clear"], ["back", ARENA_BG]])
PLAT = tile("platform", "arena platform", [["clear"], ["back", ARENA_BG], ["front", PLATFORM]])
WINDOW = tile("window", "observation glass", [["clear"], ["front", GLASS]])

grid = [[NOTHING] * IMG_W for _ in range(IMG_H)]   # grid[y][x], y up, image coords


def b2i(bx, by):
    return bx + MARGIN, by + MARGIN


def fill(key, x0, y0, x1, y1):
    """Fill building-coordinate rect, inclusive."""
    for by in range(y0, y1 + 1):
        for bx in range(x0, x1 + 1):
            ix, iy = b2i(bx, by)
            grid[iy][ix] = key


def put(key, bx, by):
    ix, iy = b2i(bx, by)
    grid[iy][ix] = key


# --- geometry (building coordinates, y up, (0,0) = bottom-left wall tile) -------------------
ROOM1 = (2, 2, 31, 13)        # armory interior (inclusive)
DIVIDER = (32, 37)            # x range of the wall between rooms
TUNNEL = (32, 2, 37, 6)       # airlock passage (doors at both ends)
WINDOW_R = (32, 8, 37, 12)    # glass window through the divider
ARENA_R = (38, 2, 97, 26)     # arena interior

fill(SOLID, 0, 0, B_W - 1, B_H - 1)
fill(FLOOR, 0, 0, B_W - 1, 1)
fill(ROOM, *ROOM1)
fill(NOTHING, 0, 16, 31, B_H - 1)           # nothing above the armory ceiling (y 14..15)
fill(ROOM, *TUNNEL)
fill(WINDOW, *WINDOW_R)
fill(ARENA, *ARENA_R)
for (x0, x1, y) in [(44, 53, 9), (82, 91, 9), (60, 75, 15), (46, 53, 20), (82, 89, 20)]:
    fill(PLAT, x0, y, x1, y)

# --- objects --------------------------------------------------------------------------------
objects = []   # for the layout file


def obj(name, bx, by, direction="right", parameters=None, base=ROOM, role=None):
    settings = {"direction": direction}
    if parameters:
        settings["parameters"] = parameters
    key = "obj:%s:%s:%s" % (name, direction, json.dumps(parameters, sort_keys=True))
    tile(key, "object " + name, [["clear"], ["back", ROOM_BG if base == ROOM else ARENA_BG],
                                 ["object", name, settings]])
    put(key, bx, by)
    objects.append({"name": name, "role": role, "building": [bx, by]})


SPAWN_B = (4, 2)
tile("playerstart", "player start", [["clear"], ["back", ROOM_BG], ["playerstart"]])
put("playerstart", *SPAWN_B)

LOCKERS = [("weapons", "Generated Weapons"), ("uniques", "Unique Weapons, Shields & Throwables"),
           ("armor", "Armor Sets"), ("augments", "Augments, Collars & Healing")]
for i, (kind, label) in enumerate(LOCKERS):
    obj("sandboxarmorylocker", 6 + 3 * i, 2,
        parameters={"sandboxLockerKind": kind,
                    "shortdescription": "^yellow;Armory Locker: %s^reset;" % label},
        role="locker_" + kind)
obj("sandboxweaponmachine", 19, 2, role="weapon_machine")
obj("sandboxenemymachine", 23, 2, role="enemy_machine")
obj("sandboxarmormachine", 27, 2, role="armor_machine")
obj("sandboxarenadoor", 32, 2, parameters={"sandboxDoorSide": "armory"}, role="door_armory")
obj("sandboxarenadoor", 37, 2, direction="left", parameters={"sandboxDoorSide": "arena"},
    role="door_arena")
for bx in (6, 14, 22, 29):
    obj("sandboxlightpanel", bx, 13, role="light")
for bx in range(42, 96, 10):
    obj("sandboxlightpanel", bx, 26, base=ARENA, role="light")
# extra rows: background-walled rooms get no ambient light, the arena was dark with one row
for ly in (8, 17):
    for bx in range(45, 96, 10):
        obj("sandboxlightpanel", bx, ly, base=ARENA, role="light")

# --- sanity checks: object anchors / free space --------------------------------------------
SPACES = {  # must match the "spaces" of the .object files in /objects/sandbox/
    "sandboxarmorylocker": [(x, y) for x in range(3) for y in range(2)],
    "sandboxweaponmachine": [(x, y) for x in range(3) for y in range(4)],
    "sandboxenemymachine": [(x, y) for x in range(3) for y in range(4)],
    "sandboxarmormachine": [(x, y) for x in range(3) for y in range(4)],
    "sandboxarenadoor": [(0, y) for y in range(5)],
    "sandboxlightpanel": [(0, 0), (1, 0)],
}
ANCHORS = {"sandboxarmorylocker": "bottom", "sandboxweaponmachine": "bottom",
           "sandboxenemymachine": "bottom", "sandboxarmormachine": "bottom",
           "sandboxarenadoor": "bottomtop", "sandboxlightpanel": "background"}
HAS_FG = {SOLID, FLOOR, PLAT, WINDOW}
HAS_BG = {SOLID, FLOOR, ROOM, ARENA, PLAT}


def kind_at(bx, by):
    ix, iy = b2i(bx, by)
    k = grid[iy][ix]
    if k.startswith("obj:") or k == "playerstart":
        return ROOM if (bx <= 37) else ARENA
    return k


occupied = {}
for o in objects:
    bx, by = o["building"]
    sp = SPACES[o["name"]]
    for (dx, dy) in sp:
        p = (bx + dx, by + dy)
        assert kind_at(*p) not in HAS_FG, "%s at %s: space %s blocked" % (o["name"], o["building"], p)
        assert p not in occupied, "%s overlaps %s at %s" % (o["name"], occupied[p], p)
        occupied[p] = o["name"]
    a = ANCHORS[o["name"]]
    if "bottom" in a:
        ymin = min(y for _, y in sp)
        for (dx, dy) in sp:
            if dy == ymin:
                assert kind_at(bx + dx, by + dy - 1) in HAS_FG, "%s bottom anchor" % o["name"]
    if "top" in a:
        ymax = max(y for _, y in sp)
        for (dx, dy) in sp:
            if dy == ymax:
                assert kind_at(bx + dx, by + dy + 1) in HAS_FG, "%s top anchor" % o["name"]
    if a == "background":
        for (dx, dy) in sp:
            assert kind_at(bx + dx, by + dy) in HAS_BG, "%s background anchor" % o["name"]
# player start: two free tiles wide, 3 tall, floor below
for dy in range(3):
    assert kind_at(SPAWN_B[0], SPAWN_B[1] + dy) not in HAS_FG
assert kind_at(SPAWN_B[0], SPAWN_B[1] - 1) in HAS_FG


# --- coordinates ------------------------------------------------------------------------------
def b2w(bx, by):
    ix, iy = b2i(bx, by)
    return [ix, BOTTOM_Y + iy]


def rect_w(r):
    x0, y0 = b2w(r[0], r[1])
    x1, y1 = b2w(r[2] + 1, r[3] + 1)
    return [x0, y0, x1, y1]


enemy = next(o for o in objects if o["role"] == "enemy_machine")
enemy_w = b2w(*enemy["building"])


def rel(p):
    return [p[0] - enemy_w[0], p[1] - enemy_w[1]]


def rel_rect(r):
    return [r[0] - enemy_w[0], r[1] - enemy_w[1], r[2] - enemy_w[0], r[3] - enemy_w[1]]


spawn_w = b2w(*SPAWN_B)
spawn_foot = [spawn_w[0] + 0.5, spawn_w[1]]
arena_w = rect_w(ARENA_R)
vestibule_w = rect_w((33, 2, 36, 6))
spots_b = {"center": (68, 8), "left": (45, 8), "right": (91, 8), "air": (68, 18)}
spots_w = {k: [b2w(*v)[0] + 0.5, b2w(*v)[1] + 0.5] for k, v in spots_b.items()}

layout = {
    "comment": "Generated by gen_sandbox_combat.py; do not edit by hand.",
    "worldSize": WORLD_SIZE,
    "dungeonBaseHeight": BASE_HEIGHT,
    "imageSize": [IMG_W, IMG_H],
    "playerSpawn": spawn_foot,
    "arenaRect": arena_w,
    "vestibuleRect": vestibule_w,
    "spawnSpots": spots_w,
    "relativeToEnemyMachine": {
        "machine": enemy_w,
        "playerSpawn": rel(spawn_foot),
        "arenaRect": rel_rect(arena_w),
        "vestibuleRect": rel_rect(vestibule_w),
        "spawnSpots": {k: rel(v) for k, v in spots_w.items()},
    },
    "objects": [dict(o, world=b2w(*o["building"])) for o in objects],
}

# --- write files ------------------------------------------------------------------------------
img = Image.new("RGBA", (IMG_W, IMG_H))
for y in range(IMG_H):
    for x in range(IMG_W):
        r, g, b = _color_of[grid[y][x]]
        img.putpixel((x, IMG_H - 1 - y), (r, g, b, 255))
img.save(os.path.join(HERE, "sandbox_combat.png"))

dungeon = {
    "metadata": {
        "name": "sandbox_combat",
        "species": "generic",
        "rules": [],
        "anchor": ["building"],
        "gravity": 80,
        "breathable": True,
        "maxRadius": 1000000,
        "maxParts": 1,
        "protected": True,
    },
    "tiles": tiles,
    "parts": [{"name": "building", "rules": [], "def": ["image", ["sandbox_combat.png"]]}],
}
with open(os.path.join(HERE, "sandbox_combat.dungeon"), "w") as f:
    json.dump(dungeon, f, indent=2)
    f.write("\n")
with open(os.path.join(HERE, "sandbox_combat_layout.json"), "w") as f:
    json.dump(layout, f, indent=2)
    f.write("\n")

# keep the world placement in sync with dungeon_worlds.config.patch
dw_patch = os.path.normpath(os.path.join(HERE, "../../../dungeon_worlds.config.patch"))
if os.path.exists(dw_patch):
    with open(dw_patch) as f:
        ops = json.load(f)
    for op in ops:
        if op.get("path") == "/sandbox_combat":
            op["value"]["worldSize"] = WORLD_SIZE
            op["value"]["dungeonBaseHeight"] = BASE_HEIGHT
            op["value"]["dungeonSurfaceHeight"] = BOTTOM_Y
    with open(dw_patch, "w") as f:
        json.dump(ops, f, indent=2)
        f.write("\n")

# keep the scenario's spawn in sync if the scenario file exists
scen = os.path.normpath(os.path.join(HERE, "../../../debugscenarios/combat/combat.debugscenario"))
if os.path.exists(scen):
    with open(scen) as f:
        d = json.load(f)
    d.setdefault("world", {})["spawn"] = spawn_foot
    with open(scen, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")

print("image %dx%d, dungeonBaseHeight %d, player spawn %s, arena %s"
      % (IMG_W, IMG_H, BASE_HEIGHT, spawn_foot, arena_w))
