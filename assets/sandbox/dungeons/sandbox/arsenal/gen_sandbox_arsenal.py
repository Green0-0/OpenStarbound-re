#!/usr/bin/env python3
"""Generator for the "Arsenal & Movement Lab" building (instance world "sandbox_arsenal").

Run:  python3 gen_sandbox_arsenal.py      (needs Pillow)
Writes:
  sandbox_arsenal.png            image dungeon part (1 px = 1 tile, image row 0 = top)
  sandbox_arsenal.dungeon        dungeon definition (tileset + part)
  sandbox_arsenal_layout.json    single source of truth for every coordinate used by Lua
                                 (objects, panes, the lab status effect, tests)
  sandbox_arsenal_preview.png    mock-up at world pixel scale for humans (tiles, sprites, signs;
                                 not an asset the game reads)
  /objects/sandbox/arsenal/sign/images/*.png   one image per wall sign (text baked in)
and patches in place (when the files exist):
  /dungeon_worlds.config.patch            worldSize / dungeonBaseHeight of /sandbox_arsenal
  /debugscenarios/arsenal/arsenal.debugscenario   world.spawn

Engine facts this relies on are the same as for the combat sandbox (see
../combat/gen_sandbox_combat.py): image parts are read bottom-up, a FloatingDungeon world
places its primaryDungeon at x = 0 with the part's bottom edge at
dungeonBaseHeight - partHeight, so world = (imageX, BOTTOM_Y + imageYFromBottom).

Building map (building coordinates, y up; see the preview image):

  y 39..63  LEVEL 2:  TRAINING RANGE (x 2..91) | HUB (x 94..141) | airlock | ARENA (x 148..199)
  y 24..36  LANE B:   gap series, coyote ledge, jump buffer strip, platforms, corner correction
  y  6..18  LANE A:   sprint strip, jump ruler, slopes, platform stairs, water pool
  x 202..213, y 6..72 FALL TOWER (ledges at marked heights)

To change the building: edit the section you need below and rerun. Every object placement is
checked (free space, anchors, no overlap) and every "mark" is checked to be standable.
"""
import json
import math
import os

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "../../.."))
SIGN_DIR = os.path.join(ASSETS, "objects/sandbox/arsenal/sign/images")
SIGN_ASSET_DIR = "/objects/sandbox/arsenal/sign/images/"

# --- world placement (must match dungeon_worlds.config.patch) ------------------------------
WORLD_SIZE = [1000, 600]
MARGIN = 4
B_W, B_H = 216, 75
IMG_W, IMG_H = B_W + 2 * MARGIN, B_H + 2 * MARGIN
BOTTOM_Y = 300
BASE_HEIGHT = BOTTOM_Y + IMG_H

# --- materials --------------------------------------------------------------------------------
WALL = "concrete"
FLOOR = "lightmetal"
MARK = "hazard"               # floor marker tiles (distance marks, firing lines)
PLATFORM = "modernplatform"
GLASS = "glass"
BG_HUB = "smoothmetal"
BG_RANGE = "darksmoothstone"
BG_ARENA = "darksmoothstone"
BG_COURSE = "smoothmetal"
BG_TOWER = "concrete"

# --- grid: cell = [bg, fg, special] -----------------------------------------------------------
# bg / fg: material name or None; special: None | ("object", name, settings) | ("playerstart",)
# | ("liquid", name). A cell that is None is untouched void.
grid = [[None] * B_W for _ in range(B_H)]
PLATFORMS = {PLATFORM}


def cell(bx, by):
    return grid[by][bx]


def setc(bx, by, bg=None, fg=None, special=None):
    assert 0 <= bx < B_W and 0 <= by < B_H, (bx, by)
    grid[by][bx] = [bg, fg, special]


def fill(x0, y0, x1, y1, bg=None, fg=None):
    for by in range(y0, y1 + 1):
        for bx in range(x0, x1 + 1):
            setc(bx, by, bg, fg)


def room(x0, y0, x1, y1, bg):
    fill(x0, y0, x1, y1, bg=bg)


def solid(x0, y0, x1, y1, fg=WALL, bg=WALL):
    fill(x0, y0, x1, y1, bg=bg, fg=fg)


def setfg(bx, by, fg):
    c = cell(bx, by)
    assert c is not None, (bx, by)
    c[1] = fg


def platform(x0, x1, by):
    for bx in range(x0, x1 + 1):
        c = cell(bx, by)
        assert c is not None and c[1] is None, ("platform on non-empty cell", bx, by)
        c[1] = PLATFORM


def is_solid(bx, by):
    c = cell(bx, by)
    return c is not None and c[1] is not None and c[1] not in PLATFORMS


def is_support(bx, by):
    c = cell(bx, by)
    return c is not None and c[1] is not None


def is_free(bx, by):
    c = cell(bx, by)
    return c is not None and c[1] is None


def has_bg(bx, by):
    c = cell(bx, by)
    return c is not None and c[0] is not None


# --- layout bookkeeping -------------------------------------------------------------------------
objects = []      # {name, role, building, parameters}
occupied = {}     # (bx, by) -> object name
marks = {}        # name -> (bx, by): places the player can stand (feet on the tile row by)
stations = []     # teleport menu entries, in order: {id, name, mark}
signs = []        # {key, text, style, building}
dummies = []      # stand configs
lights = 0

SPACES = {  # must match the "spaces" of the .object files
    "sandboxarmorylocker": (3, 2), "sandboxarsenallocker": (3, 2),
    "sandboxenemymachine": (3, 4), "sandboxtraitbench": (3, 4), "sandboxcarddispenser": (3, 4),
    "sandboxtraiteditor": (3, 4), "sandboxweaponconsole": (3, 4), "sandboxrangeconsole": (3, 4),
    "sandboxmovementconsole": (3, 4), "sandboxarenadoor": (1, 5), "sandboxlightpanel": (2, 1),
    "sandboxdummystand": (1, 1), "sandboxturret": (2, 3), "sandboxteleportpad": (3, 1),
    "sandboxsign": (1, 1), "sandboxfloorsign": (1, 1),
}
ANCHORS = {"sandboxarenadoor": "bottomtop", "sandboxlightpanel": "background",
           "sandboxsign": "background", "sandboxfloorsign": "background"}


def obj(name, bx, by, direction="right", parameters=None, role=None):
    w, h = SPACES[name]
    anchor = ANCHORS.get(name, "bottom")
    for dx in range(w):
        for dy in range(h):
            p = (bx + dx, by + dy)
            assert is_free(*p), "%s at %s: space %s is not free" % (name, (bx, by), p)
            assert cell(*p)[2] is None, "%s at %s: space %s has a special brush" % (name, (bx, by), p)
            assert p not in occupied, "%s at %s overlaps %s at %s" % (name, (bx, by), occupied[p], p)
    if "bottom" in anchor:
        for dx in range(w):
            assert is_support(bx + dx, by - 1), "%s at %s: no floor under it" % (name, (bx, by))
    if "top" in anchor:
        for dx in range(w):
            assert is_solid(bx + dx, by + h), "%s at %s: no ceiling above it" % (name, (bx, by))
    if anchor == "background":
        for dx in range(w):
            for dy in range(h):
                assert has_bg(bx + dx, by + dy), "%s at %s: no background" % (name, (bx, by))
    for dx in range(w):
        for dy in range(h):
            occupied[(bx + dx, by + dy)] = name
    settings = {"direction": direction}
    if parameters:
        settings["parameters"] = parameters
    cell(bx, by)[2] = ("object", name, settings)
    objects.append({"name": name, "role": role, "building": [bx, by], "parameters": parameters or {}})


def mark(name, bx, by):
    """A standable spot: 2 free columns x 4 free rows centred on bx+0.5, support below."""
    assert name not in marks, name
    for dy in range(4):
        assert is_free(bx, by + dy), "mark %s: (%d, %d) blocked" % (name, bx, by + dy)
    assert is_support(bx, by - 1), "mark %s at %s: nothing to stand on" % (name, (bx, by))
    marks[name] = (bx, by)


def station(sid, name, bx, by):
    mark("station_" + sid, bx, by)
    stations.append({"id": sid, "name": name, "mark": "station_" + sid})


# --- signs ----------------------------------------------------------------------------------------
FONT = ImageFont.load_default_imagefont()      # crisp 6x11 bitmap font
STYLES = {
    #          text colour        plate colour          border
    "title": ((255, 214, 110), (22, 26, 36, 235), (255, 214, 110, 255)),
    "note": ((225, 230, 240), (22, 26, 36, 215), (90, 100, 120, 255)),
    "number": ((255, 255, 255), (22, 26, 36, 200), None),
    "warn": ((255, 120, 110), (40, 16, 16, 235), (255, 120, 110, 255)),
    "good": ((130, 235, 140), (16, 36, 22, 235), (130, 235, 140, 255)),
}
_sign_keys = set()
os.makedirs(SIGN_DIR, exist_ok=True)
for _old in os.listdir(SIGN_DIR):
    if _old.endswith(".png"):
        os.remove(os.path.join(SIGN_DIR, _old))


def render_sign(text, style):
    colour, plate, border = STYLES[style]
    lines = text.split("\n")
    probe = ImageDraw.Draw(Image.new("RGBA", (1, 1)))
    widths = [probe.textbbox((0, 0), ln, font=FONT)[2] for ln in lines]
    pad = 3 if border else 2
    w = max(widths) + 2 * pad
    h = 11 * len(lines) + 2 * pad - 1
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w - 1, h - 1], fill=plate, outline=border)
    for i, ln in enumerate(lines):
        d.text(((w - widths[i]) // 2, pad - 1 + 11 * i), ln, font=FONT, fill=colour + (255,))
    return img


sign_rects = []   # (key, x0, y0, x1, y1) in building tiles


def _claim_rect(key, x0, y0, x1, y1, allow_overlap=False):
    if not allow_overlap:
        for (k, a0, b0, a1, b1) in sign_rects:
            if x0 < a1 - 0.05 and a0 < x1 - 0.05 and y0 < b1 - 0.05 and b0 < y1 - 0.05:
                raise AssertionError("sign %s (%.1f,%.1f..%.1f,%.1f) overlaps sign %s (%.1f,%.1f..%.1f,%.1f)"
                                     % (key, x0, y0, x1, y1, k, a0, b0, a1, b1))
    sign_rects.append((key, x0, y0, x1, y1))


def place_sign_image(key, img, bx, by, align="center", pos=None):
    """Place a prepared image as a sign object. align: where the tile (bx, by) sits relative to
    the image: "center" (image centred on the tile centre) or "bottomleft" (image's bottom-left
    corner on the tile's bottom-left corner)."""
    assert key not in _sign_keys, "duplicate sign key " + key
    _sign_keys.add(key)
    os.makedirs(SIGN_DIR, exist_ok=True)
    img.save(os.path.join(SIGN_DIR, key + ".png"))
    w, h = img.size
    if pos is None:
        pos = [4, 4] if align == "center" else [w / 2.0, h / 2.0]
    cx, cy = bx + pos[0] / 8.0, by + pos[1] / 8.0
    _claim_rect(key, cx - w / 16.0, cy - h / 16.0, cx + w / 16.0, cy + h / 16.0)
    obj("sandboxsign", bx, by, role="sign",
        parameters={"animationParts": {"sign": SIGN_ASSET_DIR + key + ".png"},
                    "animationPosition": pos})
    return key


def sign(key, text, bx, by, style="note"):
    place_sign_image(key, render_sign(text, style), bx, by)
    signs.append({"key": key, "text": text, "style": style, "building": [bx, by]})


def floor_label(key, text, bx, by):
    """Text painted on the face of the (2-thick) floor right under the tile (bx, by). The object
    itself sits in the free tile above the floor; its image is shifted down and drawn over the
    foreground tiles (sandboxfloorsign: render layer ForegroundOverlay)."""
    assert key not in _sign_keys, "duplicate sign key " + key
    _sign_keys.add(key)
    img = render_sign(text, "number")
    os.makedirs(SIGN_DIR, exist_ok=True)
    img.save(os.path.join(SIGN_DIR, key + ".png"))
    obj("sandboxfloorsign", bx, by + 1, role="sign",
        parameters={"animationParts": {"sign": SIGN_ASSET_DIR + key + ".png"},
                    "animationPosition": [4, -16]})
    signs.append({"key": key, "text": text, "style": "floor", "building": [bx, by]})


def ruler_image(tiles, lines):
    """Vertical ruler: a tick and a number every tile, plus labelled reference lines
    (height in tiles, text, colour). Bottom edge = floor level."""
    w, h = 76, tiles * 8 + 1
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, 13, h - 1], fill=(22, 26, 36, 220))
    d.line([13, 0, 13, h - 1], fill=(255, 214, 110, 255))
    for t in range(tiles + 1):
        y = h - 1 - t * 8
        d.line([8 if t % 5 else 3, y, 13, y], fill=(255, 255, 255, 255))
        if 0 < t < tiles:
            d.text((1 if t < 10 else 0, y - 9), str(t), font=FONT, fill=(255, 255, 255, 255))
    for height, text, colour in lines:
        y = h - 1 - int(round(height * 8))
        for x in range(14, w, 3):
            d.point((x, y), fill=colour + (255,))
        tw = d.textbbox((0, 0), text, font=FONT)[2]
        d.rectangle([w - tw - 3, y - 11, w - 1, y - 1], fill=(22, 26, 36, 210))
        d.text((w - tw - 1, y - 11), text, font=FONT, fill=colour + (255,))
    return img


def lip_image():
    """Corner correction aid: pixel ticks 1..6 px either side of the slab edge (image centre)."""
    img = Image.new("RGBA", (31, 14), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, 30, 13], fill=(22, 26, 36, 215))
    for px in range(0, 7):
        colour = (255, 214, 110, 255) if px else (255, 255, 255, 255)
        length = 6 if px == 0 else (3 if px % 2 else 5)
        d.line([15 + px, 0, 15 + px, length], fill=colour)
        d.line([15 - px, 0, 15 - px, length], fill=colour)
    d.text((1, 3), "6", font=FONT, fill=(225, 230, 240, 255))
    d.text((24, 3), "6", font=FONT, fill=(225, 230, 240, 255))
    return img


# --- lights -----------------------------------------------------------------------------------------
def light_grid(x0, y0, x1, y1, dx=9, dy=7, ox=3, top=True):
    """Light panels every dx tiles on rows spaced dy from the top of the rect."""
    global lights
    rows = list(range(y1 if top else y0 + 2, y0, -dy))
    for by in rows:
        for bx in range(x0 + ox, x1, dx):
            for shift in (0, 1, -1, 2, -2, 3, -3, 4, -4):
                p0, p1 = (bx + shift, by), (bx + shift + 1, by)
                hit = any(p0[0] < a1 and a0 < p0[0] + 2 and by < b1 and b0 < by + 1
                          for (_k, a0, b0, a1, b1) in sign_rects + board_rects)
                if (not hit and p0[0] >= x0 and p1[0] <= x1 and is_free(*p0) and is_free(*p1)
                        and p0 not in occupied and p1 not in occupied
                        and cell(*p0)[2] is None and cell(*p1)[2] is None):
                    obj("sandboxlightpanel", p0[0], by, role="light")
                    lights += 1
                    break


# ====================================================================================================
# GEOMETRY
# ====================================================================================================
A_FLOOR, A_TOP = 6, 18          # lane A: stand on row 6, interior rows 6..18
B_FLOOR, B_TOP = 24, 36         # lane B
L2_FLOOR, L2_TOP = 39, 63       # level 2
IN_X0, IN_X1 = 2, 199           # interior x range of the main block
TOWER_X0, TOWER_X1 = 202, 213
TOWER_TOP = 72

# shell
solid(0, 0, 201, L2_TOP + 2)
solid(200, 0, B_W - 1, B_H - 1)
for by in range(0, A_FLOOR):
    for bx in range(0, B_W):
        setfg(bx, by, FLOOR)
room(IN_X0, A_FLOOR, IN_X1, A_TOP, BG_COURSE)
solid(IN_X0, A_TOP + 1, IN_X1, B_FLOOR - 1, fg=FLOOR)
room(IN_X0, B_FLOOR, IN_X1, B_TOP, BG_COURSE)
solid(IN_X0, B_TOP + 1, IN_X1, L2_FLOOR - 1, fg=FLOOR)
room(TOWER_X0, A_FLOOR, TOWER_X1, TOWER_TOP, BG_TOWER)

# ---------------------------------------------------------------------------------- level 2 rooms
RANGE = (2, L2_FLOOR, 91, L2_TOP)
HUB = (94, L2_FLOOR, 141, 50)
TUNNEL = (142, L2_FLOOR, 147, 43)
WINDOW = (142, 45, 147, 49)
ARENA = (148, L2_FLOOR, 199, L2_TOP)
room(*RANGE, BG_RANGE)
room(*HUB, BG_HUB)
room(*ARENA, BG_ARENA)
room(*TUNNEL, BG_HUB)
for by in range(WINDOW[1], WINDOW[3] + 1):
    for bx in range(WINDOW[0], WINDOW[2] + 1):
        setc(bx, by, None, GLASS)
room(92, L2_FLOOR, 93, 43, BG_HUB)                 # doorway range <-> hub

# ---------------------------------------------------------------------------------- hub
# hatch down to the course (hub -> lane B -> lane A)
HATCH_B = (94, 97)        # through rows 37..38
HATCH_A = (100, 103)      # through rows 19..23
for bx in range(HATCH_B[0], HATCH_B[1] + 1):
    setc(bx, 37, BG_COURSE, None)
    setc(bx, 38, BG_HUB, PLATFORM)
platform(HATCH_B[0], HATCH_B[1], 28)
platform(HATCH_B[0], HATCH_B[1], 32)
platform(HATCH_B[0], HATCH_B[1], 35)
for bx in range(HATCH_A[0], HATCH_A[1] + 1):
    for by in range(19, 23):
        setc(bx, by, BG_COURSE, None)
    setc(bx, 23, BG_COURSE, PLATFORM)
platform(HATCH_A[0], HATCH_A[1], 10)
platform(HATCH_A[0], HATCH_A[1], 14)
platform(HATCH_A[0], HATCH_A[1], 18)

SPAWN_B = (99, L2_FLOOR)
cell(*SPAWN_B)[2] = ("playerstart",)
occupied[SPAWN_B] = "playerstart"
mark("spawn", *SPAWN_B)
obj("sandboxteleportpad", 100, L2_FLOOR, role="teleport_hub")
station("hub", "Hub: armory, traits, consoles", 101, L2_FLOOR)
sign("hub_title", "ARSENAL & MOVEMENT LAB", 118, 49, "title")
sign("hub_pad", "WARP", 101, L2_FLOOR + 2)
sign("hub_range", "< RANGE", 96, 46, "good")
sign("hub_course", "v COURSE", 96, 43, "good")
sign("hub_arena", "ARENA >", 138, 47, "warn")

LOCKERS = [("melee", "MELEE", {}), ("staff", "STAFF", {}), ("gun", "GUN", {"sandboxLockerExtra": True})]
for i, (kind, label, extra) in enumerate(LOCKERS):
    x = 105 + 5 * i
    obj("sandboxarsenallocker", x, L2_FLOOR, role="locker_" + kind,
        parameters=dict({"sandboxLockerKind": kind,
                         "shortdescription": "^yellow;Re-weapon Rack: %s^reset;" % label.capitalize()}, **extra))
    sign("locker_" + kind, label, x + 1, L2_FLOOR + 3, "number")
sign("armory", "ARMORY", 111, 45, "title")

MACHINES = [("sandboxtraitbench", "trait_bench", "TRAIT\nBENCH"),
            ("sandboxcarddispenser", "card_dispenser", "TRAIT\nCARDS"),
            ("sandboxtraiteditor", "trait_editor", "TRAIT\nEDIT"),
            ("sandboxweaponconsole", "weapon_console", "WPN\nDEBUG"),
            ("sandboxenemymachine", "enemy_machine", "ENEMY\nSPAWN")]
for i, (name, role, label) in enumerate(MACHINES):
    x = 119 + 5 * i
    params = None
    if name == "sandboxenemymachine":
        params = {"layoutFile": "/dungeons/sandbox/arsenal/sandbox_arsenal_layout.json"}
    obj(name, x, L2_FLOOR, role=role, parameters=params)
    sign("machine_" + role, label, x + 1, L2_FLOOR + 5, "note")

# airlock doors (reused from the combat sandbox)
obj("sandboxarenadoor", 142, L2_FLOOR, parameters={"sandboxDoorSide": "armory"}, role="door_hub")
obj("sandboxarenadoor", 147, L2_FLOOR, direction="left", parameters={"sandboxDoorSide": "arena"},
    role="door_arena")

# ---------------------------------------------------------------------------------- arena
for (x0, x1, y) in [(152, 159, 45), (188, 195, 45), (166, 181, 51), (156, 163, 57), (184, 191, 57)]:
    platform(x0, x1, y)
ARENA_SPOTS = {"center": (174, 42), "left": (154, 42), "right": (193, 42), "air": (174, 57)}
station("arena", "Arena (enemies spawn here)", 150, L2_FLOOR)
sign("arena_title", "ARENA", 174, 62, "warn")

# ---------------------------------------------------------------------------------- training range
DECK_Y = 52                      # top solid row of the 2-thick deck; stand on DECK_Y + 1
DECK_X1 = 49
for bx in range(RANGE[0], DECK_X1 + 1):
    setc(bx, DECK_Y - 1, BG_RANGE, FLOOR)
    setc(bx, DECK_Y, BG_RANGE, FLOOR)
UP = DECK_Y + 1
platform(50, 53, 44)             # two steps up to the deck
platform(50, 53, 49)

sign("range_title", "TRAINING RANGE", 70, 62, "title")
obj("sandboxrangeconsole", 89, L2_FLOOR, role="range_console")
sign("range_console", "RANGE\nSTATS", 90, L2_FLOOR + 5)
station("range", "Training range: firing line", 87, L2_FLOOR)


_dummy_count = [0]
board_rects = []   # LED boards, same format as sign_rects (lights keep clear of them)


def dummy(did, label, bx, by, code=None, high=None, **cfg):
    """A dummy stand on the floor tile (bx, by); the dummy stands on it.
    code: short text painted on the floor face under the dummy (needs a 2-thick floor).
    high: put the LED board on the upper row (default: alternate, so neighbours do not overlap)."""
    if high is None:
        high = _dummy_count[0] % 2 == 1
    _dummy_count[0] += 1
    params = {"dummyId": did, "dummyLabel": label}
    params.update(cfg)
    if high:
        params["boardOffset"] = [0, 2.75]
    obj("sandboxdummystand", bx, by, role="dummy_" + did, parameters=params)
    for dy in range(1, 4):
        assert is_free(bx, by + dy), "dummy %s: no head room" % did
    if code:
        assert is_solid(bx, by - 1) and is_solid(bx, by - 2), "dummy %s: floor too thin for a label" % did
        floor_label("dlabel_" + did, code, bx, by)
    oy = 2.75 if high else 0
    board_rects.append(("board_" + did, bx + 0.5 - 2.25, by + 4.25 + oy, bx + 0.5 + 2.25, by + 4.25 + oy + 2.7))
    dummies.append(dict(params, building=[bx, by]))


# distance lane: firing line at x = 88, the far dummies stand on pedestals so that nearer ones
# do not block the line of fire
FIRE_X = 88
setfg(FIRE_X, L2_FLOOR - 1, MARK)
mark("firing_line", FIRE_X, L2_FLOOR)
sign("firing_line", "FIRING\nLINE", FIRE_X, L2_FLOOR + 9, "good")
dummy("melee", "Melee range (3)", FIRE_X - 3, L2_FLOOR, code="3", high=False)
dummy("d10", "10 tiles", FIRE_X - 10, L2_FLOOR, code="10", high=False)
for dist, ped in ((20, 4), (30, 8)):
    x = FIRE_X - int(round(math.sqrt(dist * dist - ped * ped)))
    solid(x - 1, L2_FLOOR, x + 1, L2_FLOOR + ped - 1, fg=FLOOR, bg=BG_RANGE)
    dummy("d%d" % dist, "%d tiles" % dist, x, L2_FLOOR + ped, code=str(dist), high=False)
for d in range(5, 31, 5):
    setfg(FIRE_X - d, L2_FLOOR - 1, MARK)
    if d not in (10,):
        pass
sign("range_dist", "DISTANCE LANE: 3 / 10 / 20 / 30 tiles", 70, 59)

# lower floor under the deck: target types and the attacking turret
obj("sandboxturret", 3, L2_FLOOR, role="turret")
sign("turret", "ATTACKING DUMMY\n[E] to configure", 9, L2_FLOOR + 9, "warn")
setfg(11, L2_FLOOR - 1, MARK)
mark("turret_spot", 11, L2_FLOOR)
sign("turret_spot", "STAND\nHERE", 11, L2_FLOOR + 5, "good")
station("turret", "Attacking dummy (counter / interrupt)", 12, L2_FLOOR)

TYPES = [
    ("creature", "Creature", "MOB", 18, {}),
    ("npc", "NPC (hostile)", "NPC", 22, {"dummyKind": "npc"}),
    ("boss", "BOSS (immune to boss-immune effects)", "BOSS", 26, {"dummyBoss": True}),
    ("fragile", "Fragile (1 HP, respawns): on-kill", "1HP", 30, {"dummyFragile": True}),
    ("weak_fire", "Weak: fire", "FIRE", 34, {"dummyWeakness": "fire"}),
    ("weak_ice", "Weak: ice", "ICE", 38, {"dummyWeakness": "ice"}),
    ("weak_electric", "Weak: electric", "ELEC", 42, {"dummyWeakness": "electric"}),
    ("weak_poison", "Weak: poison", "PSN", 46, {"dummyWeakness": "poison"}),
]
for did, label, code, x, cfg in TYPES:
    dummy(did, label, x, L2_FLOOR, code=code, **cfg)
sign("types", "TARGET TYPES", 24, L2_FLOOR + 10, "title")
sign("weak", "WEAK TO ELEMENT", 40, L2_FLOOR + 10, "title")
station("types", "Target types (creature, NPC, boss)", 20, L2_FLOOR)

# upper deck: cluster, wall cover
for i, x in enumerate((6, 8, 10, 12, 14)):
    dummy("cluster%d" % (i + 1), "Cluster %d" % (i + 1), x, UP, dummyGroup="cluster")
sign("cluster", "CLUSTER x5", 10, UP + 9, "title")
mark("cluster_spot", 22, UP)
station("cluster", "Cluster of five", 22, UP)

solid(35, UP, 35, UP + 4, fg=WALL, bg=BG_RANGE)          # full wall (5 high, 4 tiles open above)
dummy("wall", "Behind a wall", 32, UP, code="WALL", high=False, dummyGroup="cover")
solid(44, UP, 44, UP + 1, fg=WALL, bg=BG_RANGE)          # low wall (2 high)
dummy("lowwall", "Behind a low wall", 41, UP, code="LOW", high=False, dummyGroup="cover")
platform(27, 29, UP + 4)                                  # a dummy under a platform
dummy("platform", "Under a platform", 28, UP, code="PLAT", high=True, dummyGroup="cover")
sign("cover", "COVER: does it pierce?", 36, UP + 9, "title")
mark("cover_spot", 47, UP)
station("cover", "Wall cover tests", 47, UP)

# ---------------------------------------------------------------------------------- lane B (upper)
# left of the hatches: coyote ledge, jump buffer strip, drop-through platforms, corner correction
sign("laneb", "MOVEMENT COURSE B", 12, B_TOP - 1, "title")
obj("sandboxmovementconsole", 3, B_FLOOR, role="movement_console_b")

# coyote ledge: block stairs up, a plateau, a drop
LEDGE_X0 = 8
for i in range(4):
    solid(LEDGE_X0 + i, B_FLOOR, LEDGE_X0 + i, B_FLOOR + i, fg=FLOOR, bg=BG_COURSE)
LEDGE_TOP_X0, LEDGE_TOP_X1 = LEDGE_X0 + 4, LEDGE_X0 + 11
solid(LEDGE_TOP_X0, B_FLOOR, LEDGE_TOP_X1, B_FLOOR + 3, fg=FLOOR, bg=BG_COURSE)
setfg(LEDGE_TOP_X1, B_FLOOR + 3, MARK)
mark("coyote_ledge", LEDGE_TOP_X0 + 1, B_FLOOR + 4)
station("coyote", "Course B: coyote ledge + jump buffer", LEDGE_TOP_X0 + 1, B_FLOOR + 4)
sign("coyote", "COYOTE TIME\nrun off, THEN jump", LEDGE_TOP_X0 + 5, B_FLOOR + 8, "title")
BUFFER_X0, BUFFER_X1 = LEDGE_TOP_X1 + 3, LEDGE_TOP_X1 + 16
for bx in range(BUFFER_X0, BUFFER_X1 + 1, 3):
    setfg(bx, B_FLOOR - 1, MARK)
sign("buffer", "JUMP BUFFER\njump BEFORE landing", BUFFER_X0 + 10, B_FLOOR + 5, "title")

# drop-through platforms
for by in (B_FLOOR + 4, B_FLOOR + 8):
    platform(42, 53, by)
sign("platforms", "PLATFORMS: down + jump", 47, B_FLOOR + 10, "title")

# ceiling corner correction: slabs with 5 tiles of clearance
LIP_Y = B_FLOOR + 5
lips = []
for i, x0 in enumerate((62, 71, 80)):
    solid(x0, LIP_Y, x0 + 3, LIP_Y + 1, fg=WALL, bg=BG_COURSE)
    lips.append({"x0": x0, "x1": x0 + 4, "y": LIP_Y})
    for edge, key in ((x0, "l"), (x0 + 4, "r")):
        setfg(edge if key == "r" else edge - 1, B_FLOOR - 1, MARK)
        # the image's centre tick sits exactly on the slab edge (a tile boundary)
        place_sign_image("lip%d%s" % (i, key), lip_image(), edge - (0 if key == "r" else 1), LIP_Y - 2,
                         pos=[0 if key == "r" else 8, 4])
sign("corner", "CORNER CORRECTION: jump up at a slab edge\n"
     "(clip it by <= 3 px and you slide around)", 73, B_TOP - 2, "title")
station("corner", "Course B: ceiling corner correction", 58, B_FLOOR)

sign("hatch_b", "^ HUB", 95, B_FLOOR + 2, "good")
sign("hatch_a", "v A", 101, B_FLOOR + 2, "good")

# right of the hatches: gap series
station("gaps", "Course B: gap series", 107, B_FLOOR)
GAPS = [3, 5, 7, 9, 10, 11, 12]
GAP_NOTES = {10: "10\nfull run", 11: "11\ncoyote", 12: "12\ncoyote+"}
gap_list = []
x = 111
for g in GAPS:
    for bx in range(x, x + g):
        for by in range(21, B_FLOOR):
            setc(bx, by, BG_COURSE, None)
    setfg(x - 1, B_FLOOR - 1, MARK)
    setfg(x + g, B_FLOOR - 1, MARK)
    sign("gap%d" % g, GAP_NOTES.get(g, str(g)), x + g // 2, B_FLOOR + 3, "number")
    gap_list.append({"width": g, "building": [x, B_FLOOR], "depth": 3})
    x += g + 4
GAPS_END = x
assert GAPS_END <= IN_X1 - 2, GAPS_END
sign("gaps", "GAP SERIES: width in tiles (max running jump ~10.3)", 150, B_TOP - 2, "title")
obj("sandboxmovementconsole", 196, B_FLOOR, role="movement_console_b2")

# ---------------------------------------------------------------------------------- lane A (lower)
sign("lanea", "MOVEMENT COURSE A", 12, A_TOP - 1, "title")
obj("sandboxmovementconsole", 2, A_FLOOR, role="movement_console_a")
SPRINT_X0, SPRINT_X1 = 6, 66
sprint_marks = []
for d in range(0, SPRINT_X1 - SPRINT_X0 + 1, 5):
    bx = SPRINT_X0 + d
    setfg(bx, A_FLOOR - 1, MARK)
    sign("sprint%d" % d, str(d), bx, A_FLOOR + 5, "number")
    sprint_marks.append({"distance": d, "building": [bx, A_FLOOR]})
sign("sprint", "SPRINT STRIP: tiles (run speed 14 t/s)", 36, A_TOP - 3, "title")
station("sprint", "Course A: sprint strip", SPRINT_X0, A_FLOOR)

# jump ruler
RULER_X = 72
place_sign_image("ruler", ruler_image(11, [(1.6, "1 tick 1.6", (160, 200, 255)),
                                          (3.2, "tap 3.2", (130, 235, 140)),
                                          (7.3, "full 7.3", (255, 214, 110))]),
                 RULER_X, A_FLOOR, align="bottomleft")
setfg(RULER_X + 3, A_FLOOR - 1, MARK)
mark("jump_ruler", RULER_X + 3, A_FLOOR)
sign("ruler_title", "JUMP HEIGHT\nstand on the mark", RULER_X + 17, A_FLOOR + 8, "title")
station("ruler", "Course A: jump height ruler", RULER_X + 3, A_FLOOR)

sign("hatch_a_up", "^ B / HUB", 97, A_FLOOR + 2, "good")

# slopes: 1:1 and 1:2 block stairs
x = 106
for i in range(4):
    solid(x + i, A_FLOOR, x + i, A_FLOOR + i, fg=FLOOR, bg=BG_COURSE)
solid(x + 4, A_FLOOR, x + 7, A_FLOOR + 3, fg=FLOOR, bg=BG_COURSE)
for i in range(4):
    solid(x + 8 + i, A_FLOOR, x + 8 + i, A_FLOOR + 3 - i, fg=FLOOR, bg=BG_COURSE)
x = 122
for i in range(6):
    solid(x + i, A_FLOOR, x + i, A_FLOOR + i // 2, fg=FLOOR, bg=BG_COURSE)
solid(x + 6, A_FLOOR, x + 7, A_FLOOR + 2, fg=FLOOR, bg=BG_COURSE)
for i in range(6):
    solid(x + 8 + i, A_FLOOR, x + 8 + i, A_FLOOR + (5 - i) // 2, fg=FLOOR, bg=BG_COURSE)
sign("slopes", "SLOPES 1:1 and 1:2", 120, A_FLOOR + 9, "title")
station("slopes", "Course A: slopes", 104, A_FLOOR)

# platform stairs
for i in range(7):
    platform(139 + i, 139 + i, A_FLOOR + 1 + i)
platform(146, 150, A_FLOOR + 7)
sign("pstairs", "PLATFORM STAIRS", 144, A_FLOOR + 10, "title")

# water pool (sunk into the floor)
POOL = (154, 2, 162, 5)
for by in range(POOL[1], POOL[3] + 1):
    for bx in range(POOL[0], POOL[2] + 1):
        setc(bx, by, BG_COURSE, None, ("liquid", "water"))
sign("pool", "WATER", 158, A_FLOOR + 3, "title")

station("lanea_end", "Course A: fall tower entrance", 196, A_FLOOR)
obj("sandboxteleportpad", 192, A_FLOOR, role="teleport_tower")
sign("tower_arrow", "FALL TOWER >\npad: pick a ledge", 191, A_FLOOR + 7, "warn")
obj("sandboxmovementconsole", 186, A_FLOOR, role="movement_console_a2")
sign("practice", "OPEN FLOOR", 174, A_FLOOR + 9)

# ---------------------------------------------------------------------------------- fall tower
room(200, A_FLOOR, 201, A_FLOOR + 4, BG_TOWER)      # doorway lane A <-> tower
FALLS = [(10, "L", "no damage"), (15, "R", "no damage"), (20, "L", "no damage"),
         (24, "R", "highest safe drop"), (26, "L", "~6 damage"), (30, "R", "~18 damage"),
         (40, "L", "~48 damage"), (50, "R", "~78 damage"), (60, "L", "~108: lethal")]
fall_list = []
last_sign_y = -100
for height, side, note in FALLS:
    y = A_FLOOR + height                 # stand row
    x0 = TOWER_X0 if side == "L" else TOWER_X1 - 2
    solid(x0, y - 1, x0 + 2, y - 1, fg=FLOOR, bg=BG_TOWER)
    edge = x0 + 2 if side == "L" else x0
    setfg(edge, y - 1, MARK)
    sx = x0 + 1
    mark("fall%d" % height, sx, y)
    station("fall%d" % height, "Fall tower: %d tiles (%s)" % (height, note), sx, y)
    style = "good" if "no damage" in note or "safe" in note else "warn"
    short = {"no damage": "safe", "highest safe drop": "safe max", "~108: lethal": "lethal"}.get(note, note.replace(" damage", " dmg"))
    # plates are ~2.5 tiles tall: keep consecutive ones (24 / 26) from overlapping
    sign_y = max(y + 1, last_sign_y + 3)
    last_sign_y = sign_y
    sign("fall%d" % height, "%d: %s" % (height, short), 207, sign_y, style)
    fall_list.append({"height": height, "note": note, "building": [sx, y]})
obj("sandboxteleportpad", 206, A_FLOOR, role="teleport_tower_bottom")
sign("tower", "FALL TOWER", 207, A_FLOOR + 6, "title")
station("tower", "Fall tower: bottom", 210, A_FLOOR)

# ---------------------------------------------------------------------------------- lights
light_grid(RANGE[0], L2_FLOOR, DECK_X1, DECK_Y - 2, dx=8, dy=20)          # under the deck
light_grid(RANGE[0], UP, DECK_X1, L2_TOP, dx=8, dy=20)                    # upper deck
light_grid(DECK_X1 + 1, L2_FLOOR, RANGE[2], L2_TOP, dx=9, dy=8)           # distance lane
light_grid(HUB[0], HUB[1], HUB[2], HUB[3], dx=8, dy=20)
light_grid(HUB[0], HUB[1], HUB[2], HUB[1] + 9, dx=8, dy=20, ox=7)
light_grid(ARENA[0], ARENA[1], ARENA[2], ARENA[3], dx=10, dy=8)
light_grid(TUNNEL[0], TUNNEL[1], TUNNEL[2], TUNNEL[3], dx=3, dy=20, ox=2)
light_grid(IN_X0, A_FLOOR, IN_X1, A_TOP, dx=10, dy=8)
light_grid(IN_X0, B_FLOOR, IN_X1, B_TOP, dx=10, dy=8)
light_grid(TOWER_X0 + 3, A_FLOOR, TOWER_X1 - 3, TOWER_TOP, dx=4, dy=8, ox=1)

# ====================================================================================================
# CHECKS
# ====================================================================================================
for name, (bx, by) in marks.items():
    for dy in range(4):
        assert is_free(bx, by + dy), "mark %s blocked after later edits" % name
    assert is_support(bx, by - 1), "mark %s lost its floor" % name
for d in dummies:
    bx, by = d["building"]
    assert is_solid(bx, by - 1), "dummy %s must stand on solid ground" % d["dummyId"]
assert lights > 60, lights


# ====================================================================================================
# OUTPUT
# ====================================================================================================
def b2w(bx, by):
    return [bx + MARGIN, BOTTOM_Y + by + MARGIN]


def foot(bx, by):
    """World position of a player standing on building tile (bx, by): centre of the tile column,
    feet on the tile row (the player's position is 2.5 above its feet)."""
    w = b2w(bx, by)
    return [w[0] + 0.5, w[1] + 2.5]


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
spawn_foot = [spawn_w[0] + 0.5, spawn_w[1]]            # same convention as the combat sandbox
arena_w = rect_w(ARENA)
vestibule_w = rect_w((143, L2_FLOOR, 146, 43))
spots_w = {k: [b2w(*v)[0] + 0.5, b2w(*v)[1] + 0.5] for k, v in ARENA_SPOTS.items()}

layout = {
    "comment": "Generated by gen_sandbox_arsenal.py; do not edit by hand.",
    "worldSize": WORLD_SIZE,
    "dungeonBaseHeight": BASE_HEIGHT,
    "imageSize": [IMG_W, IMG_H],
    "origin": b2w(0, 0),
    "playerSpawn": spawn_foot,
    "playerSpawnPosition": foot(*SPAWN_B),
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
    "rooms": {
        "range": rect_w(RANGE), "hub": rect_w(HUB), "arena": arena_w,
        "laneA": rect_w((IN_X0, A_FLOOR, IN_X1, A_TOP)), "laneB": rect_w((IN_X0, B_FLOOR, IN_X1, B_TOP)),
        "tower": rect_w((TOWER_X0, A_FLOOR, TOWER_X1, TOWER_TOP)),
    },
    # marks: tile = the tile the feet stand on (world tile coords), position = player position there
    "marks": {k: {"tile": b2w(*v), "position": foot(*v)} for k, v in sorted(marks.items())},
    "stations": [dict(s, position=foot(*marks[s["mark"]])) for s in stations],
    "dummies": [dict(d, world=b2w(*d["building"])) for d in dummies],
    "firingLine": foot(FIRE_X, L2_FLOOR),
    "course": {
        "sprint": [dict(m, world=b2w(*m["building"])) for m in sprint_marks],
        "sprintFloorY": b2w(0, A_FLOOR)[1],
        "ruler": {"tile": b2w(RULER_X + 3, A_FLOOR), "floorY": b2w(0, A_FLOOR)[1]},
        "gaps": [dict(g, world=b2w(*g["building"])) for g in gap_list],
        "falls": [dict(f, position=foot(*f["building"])) for f in fall_list],
        "fallFloorY": b2w(0, A_FLOOR)[1],
        "lips": [{"x0": b2w(l["x0"], 0)[0], "x1": b2w(l["x1"], 0)[0], "y": b2w(0, l["y"])[1],
                  "floorY": b2w(0, B_FLOOR)[1]} for l in lips],
        "pool": rect_w(POOL),
        "coyoteLedge": {"edgeX": b2w(LEDGE_TOP_X1 + 1, 0)[0], "topY": b2w(0, B_FLOOR + 4)[1],
                        "floorY": b2w(0, B_FLOOR)[1]},
    },
    "signs": [dict(s, world=b2w(*s["building"])) for s in signs],
    "objects": [dict(o, world=b2w(*o["building"])) for o in objects
                if o["name"] not in ("sandboxsign", "sandboxfloorsign", "sandboxlightpanel")],
    "counts": {"lights": lights, "signs": len(_sign_keys), "dummies": len(dummies)},
}

# tileset: one entry per distinct cell
tiles = []
_color_of = {}


def tile_key(c):
    return json.dumps(c, sort_keys=True)


def tile_for(c):
    key = tile_key(c)
    if key in _color_of:
        return _color_of[key]
    n = len(tiles) + 1
    rgb = ((n * 53) % 256, (n * 97 + 40) % 256, (n * 151 + 80) % 256)
    while rgb in _color_of.values() or rgb == (255, 255, 255):
        n += 7
        rgb = ((n * 53) % 256, (n * 97 + 40) % 256, (n * 151 + 80) % 256)
    _color_of[key] = rgb
    brush = []
    comment = "untouched (void outside the building)"
    if c is not None:
        bg, fg, special = c
        brush.append(["clear"])
        if bg:
            brush.append(["back", bg])
        if fg:
            brush.append(["front", fg])
        if special:
            brush.append(list(special))
        comment = "%s / %s%s" % (bg or "-", fg or "-", (" + " + str(special[0]) + " " + str(special[1] if len(special) > 1 else "")) if special else "")
    tiles.append({"value": [rgb[0], rgb[1], rgb[2], 255], "comment": comment, "brush": brush})
    return rgb


img = Image.new("RGBA", (IMG_W, IMG_H))
void_rgb = tile_for(None)
for y in range(IMG_H):
    for x in range(IMG_W):
        bx, by = x - MARGIN, y - MARGIN
        c = grid[by][bx] if (0 <= bx < B_W and 0 <= by < B_H) else None
        r, g, b = tile_for(c)
        img.putpixel((x, IMG_H - 1 - y), (r, g, b, 255))
img.save(os.path.join(HERE, "sandbox_arsenal.png"))

# human preview at true world pixel scale (8 px per tile): tiles, object sprites, signs, boards
PREVIEW = {WALL: (90, 90, 96), FLOOR: (150, 156, 170), MARK: (240, 200, 40), PLATFORM: (200, 140, 60),
           GLASS: (140, 200, 230)}
PREVIEW_BG = {BG_HUB: (48, 52, 64), BG_RANGE: (40, 40, 46), BG_TOWER: (56, 56, 60)}
T = 8
prev = Image.new("RGBA", (B_W * T, B_H * T), (10, 10, 14, 255))
pd = ImageDraw.Draw(prev)
for by in range(B_H):
    for bx in range(B_W):
        c = grid[by][bx]
        if c is None:
            continue
        col = PREVIEW_BG.get(c[0], (10, 10, 14))
        if c[1]:
            col = PREVIEW.get(c[1], (200, 0, 200))
        x0, y0 = bx * T, (B_H - 1 - by) * T
        if c[1] == PLATFORM:
            pd.rectangle([x0, y0, x0 + T - 1, y0 + T - 1], fill=PREVIEW_BG.get(c[0], (10, 10, 14)))
            pd.rectangle([x0, y0, x0 + T - 1, y0 + 2], fill=col)
        else:
            pd.rectangle([x0, y0, x0 + T - 1, y0 + T - 1], fill=col)
        if c[2] and c[2][0] == "liquid":
            pd.rectangle([x0, y0, x0 + T - 1, y0 + T - 1], fill=(40, 90, 200))


def paste_bl(image, wx, wy):
    """Paste with the image's bottom-left corner at building position (wx, wy) in tiles."""
    image = image.convert("RGBA")
    prev.alpha_composite(image, (int(round(wx * T)), int(round((B_H - wy) * T - image.height))))


SPRITES = {"sandboxlightpanel": "objects/sandbox/lightpanel/sandboxlightpanel.png",
           "sandboxenemymachine": "objects/sandbox/enemymachine/sandboxenemymachine.png",
           "sandboxarsenallocker": "objects/sandbox/arsenal/locker/sandboxarsenallocker.png",
           "sandboxteleportpad": "objects/sandbox/arsenal/teleportpad/sandboxteleportpad.png",
           "sandboxdummystand": "objects/sandbox/arsenal/dummystand/sandboxdummystand.png"}
for n in ("traitbench", "carddispenser", "traiteditor", "weaponconsole", "rangeconsole", "movementconsole"):
    SPRITES["sandbox" + n] = "objects/sandbox/arsenal/%s/sandbox%s.png" % (n, n)
floor_signs = []
for o in objects:
    bx, by = o["building"]
    name = o["name"]
    if name in ("sandboxsign", "sandboxfloorsign"):
        im = Image.open(os.path.join(ASSETS, o["parameters"]["animationParts"]["sign"].lstrip("/")))
        ax, ay = o["parameters"]["animationPosition"]
        args = (im, bx + ax / 8.0 - im.width / 16.0, by + ay / 8.0 - im.height / 16.0)
        if name == "sandboxfloorsign":
            floor_signs.append(args)
        else:
            paste_bl(*args)
    elif name in SPRITES and os.path.exists(os.path.join(ASSETS, SPRITES[name])):
        paste_bl(Image.open(os.path.join(ASSETS, SPRITES[name])), bx, by)
    else:
        w, h = SPACES[name]
        x0, y0 = bx * T, (B_H - by - h) * T
        pd.rectangle([x0, y0, x0 + w * T - 1, y0 + h * T - 1], outline=(255, 0, 255))
    if name == "sandboxdummystand":
        board = os.path.join(ASSETS, "objects/sandbox/arsenal/dummystand/board.png")
        off = o["parameters"].get("boardOffset", [0, 0])
        tall = 3.7 if o["parameters"].get("dummyKind") == "npc" else 3.5
        pd.rectangle([bx * T - 4, (B_H - by - tall) * T, bx * T + 11, (B_H - by) * T - 1], outline=(255, 70, 70))
        if os.path.exists(board):
            im = Image.open(board)
            paste_bl(im, bx + 0.5 - im.width / 16.0 + off[0], by + 4.25 + off[1])
for args in floor_signs:
    paste_bl(*args)
for name, (bx, by) in marks.items():
    pd.rectangle([bx * T + 3, (B_H - 1 - by) * T + 5, bx * T + 4, (B_H - 1 - by) * T + 7], fill=(255, 255, 255))
prev.convert("RGB").save(os.path.join(HERE, "sandbox_arsenal_preview.png"))

dungeon = {
    "metadata": {
        "name": "sandbox_arsenal",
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
    "parts": [{"name": "building", "rules": [], "def": ["image", ["sandbox_arsenal.png"]]}],
}
with open(os.path.join(HERE, "sandbox_arsenal.dungeon"), "w") as f:
    json.dump(dungeon, f, indent=1)
    f.write("\n")
with open(os.path.join(HERE, "sandbox_arsenal_layout.json"), "w") as f:
    json.dump(layout, f, indent=1)
    f.write("\n")

dw_patch = os.path.join(ASSETS, "dungeon_worlds.config.patch")
if os.path.exists(dw_patch):
    with open(dw_patch) as f:
        ops = json.load(f)
    for op in ops:
        if op.get("path") == "/sandbox_arsenal":
            op["value"]["worldSize"] = WORLD_SIZE
            op["value"]["dungeonBaseHeight"] = BASE_HEIGHT
            op["value"]["dungeonSurfaceHeight"] = BOTTOM_Y
    with open(dw_patch, "w") as f:
        json.dump(ops, f, indent=2)
        f.write("\n")

scen = os.path.join(ASSETS, "debugscenarios/arsenal/arsenal.debugscenario")
if os.path.exists(scen):
    with open(scen) as f:
        d = json.load(f)
    d.setdefault("world", {})["spawn"] = spawn_foot
    with open(scen, "w") as f:
        json.dump(d, f, indent=2)
        f.write("\n")

print("image %dx%d, %d tiles in the tileset, dungeonBaseHeight %d, spawn %s, %d objects (%d lights, %d signs, %d dummies), %d stations"
      % (IMG_W, IMG_H, len(tiles), BASE_HEIGHT, spawn_foot, len(objects), lights, len(_sign_keys), len(dummies), len(stations)))
