#!/usr/bin/env python3
"""Generates the data assets of the cooking overhaul's body hooks (runtime.md "Body hooks").

  - marker status effects cook_<id> for every body-side buffs.config "effect" apply (the queue adds
    them as persistent effects; /scripts/cook/bodyhooks.lua does the actual work), except the ones
    written by hand (cook_env_glow);
  - cook_uti_pets_1 .. 10 (pets / crew buff, +10% .. +100% damage and defense);
  - .patch files appending /scripts/cook/hazardscale.lua to FU / vanilla hazard effects, with
    effectConfig.cookHazard;
  - .patch files appending /scripts/cook/techcost.lua to every vanilla / FU tech.

Re-run after FU updates or buffs.config changes:  python3 tools/cook/gen_body_assets.py
Reads the unpacked trees in ../.cache/unpacked-{vanilla,fu}.
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
COOK = os.path.join(REPO, "assets", "cook")
CACHE = os.path.normpath(os.path.join(REPO, "..", ".cache"))
TREES = [os.path.join(CACHE, "unpacked-fu"), os.path.join(CACHE, "unpacked-vanilla")]

BODY_PREFIXES = ("def_", "shd_", "sus_", "en_", "mob_", "env_", "uti_")
HAND_WRITTEN = {"cook_env_glow"}

# effect name -> cookHazard value (string or list; {"kind", "liquid"} entries are liquid-conditional)
HAZARDS = {}
def hz(kinds, *names):
    for n in names:
        HAZARDS[n] = kinds

hz("heat", "ffbiomeheat1", "ffbiomeheat2", "ffbiomeheat3", "heatweathernew", "heatweathernew2",
   "desertweathernew", "desertweathernewdeadly", "heatwave1", "heatwave2", "heatwave3", "jungleweathernew")
hz("cold", "coldweathernew", "ffbiomecold0", "ffbiomecold1", "ffbiomecold2", "ffbiomecold3", "ffbiomecold4",
   "suddenchill1", "suddenchill2", "suddenchill3", "nitrogenfreeze")
hz("rad", "radioactiveweathernew2", "radioactiveweathernew3", "radiationburn")
hz(["rad", {"kind": "liquid_irradium", "liquid": 47}], "radioactiveweathernew")
hz("toxic", "biomepoison1", "biomepoison2", "biomepoison3", "biomepoisongas", "poisonweathernew",
   "protoweather", "protoweather2", "sulphuricweathernew", "sulphuricweathernew2", "sulphuricweathernew3",
   "sulphuricweathernew4", "sulphuricweatherstorm", "sulphuricweatherstorm2", "sulphuricweatherstorm3",
   "mercurypoison")
hz("dark", "aetherweathernew", "aetherweathernew2", "aetherweathernew3")
hz("pressure", "gasworld1", "gasworld2", "gasworld3", "mountainmass")
hz("storm", "ffbiomeelectric1", "ffbiomeelectric2", "ffbiomeelectric3")
# insanitynew3unknown is left alone: it already resists with mentalProtection (env_madness stat)
hz("madness", "insanitynew", "insanitynew2", "insanitynew3", "insanitynew3arena",
   "duncetteinsanity", "insanity2")
hz(["madness", {"kind": "liquid_elder", "liquid": 45}], "insanity")
hz("liquid_lava", "melting", "moltenmetal", "moltenmetal2", "moltenmetal3")
hz("liquid_acid", "sulphuricacideffect")
hz("liquid_tar", "tarslow", "blacktarslow")
hz("liquid_pus", "puseffect", "biooozepoison", "biooozepoison2", "biooozepoisonshort", "biooozepoisonlongterm")
hz("liquid_darkwater", "darkwaterpoison")


def load_json(path):
    s = open(path, encoding="utf-8", errors="replace").read()
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    out, i, n, in_str = [], 0, len(s), False
    while i < n:  # strip // comments outside strings
        c = s[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(s[i + 1]); i += 2; continue
            if c == '"': in_str = False
        elif c == '"':
            in_str = True; out.append(c)
        elif c == "/" and i + 1 < n and s[i + 1] == "/":
            while i < n and s[i] != "\n": i += 1
            continue
        else:
            out.append(c)
        i += 1
    s = re.sub(r",(\s*[}\]])", r"\1", "".join(out))
    return json.loads(s)


def write(rel, data):
    path = os.path.join(COOK, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(json.dumps(data, indent=2) + "\n")


def find_files(ext):
    found = {}
    for tree in reversed(TREES):  # FU wins over vanilla for the same path
        for dp, _, fs in os.walk(tree):
            for fn in fs:
                if fn.endswith(ext):
                    full = os.path.join(dp, fn)
                    found[os.path.relpath(full, tree)] = full
    return found


def main():
    written = 0
    buffs = load_json(os.path.join(COOK, "cook", "buffs.config"))["buffs"]

    # ---- marker effects
    for bid, d in sorted(buffs.items()):
        if not bid.startswith(BODY_PREFIXES):
            continue
        for a in d.get("apply", []):
            if a.get("kind") != "effect":
                continue
            name = a.get("effect") or a.get("name") or bid
            if not name.startswith("cook_"):
                name = "cook_" + name
            if name in HAND_WRITTEN:
                continue
            write("stats/effects/cook/%s.statuseffect" % name, {
                "name": name,
                "_comment": "Marker for the food buff %s: the work is done by /scripts/cook/bodyhooks.lua "
                            "(doc/cooking-overhaul/runtime.md, Body hooks). Generated by tools/cook/gen_body_assets.py." % bid,
                "defaultDuration": 1,
                "scripts": []
            })
            written += 1

    # ---- pets / crew buff tiers
    for n in range(1, 11):
        f = n / 10.0
        data = {
            "name": "cook_uti_pets_%d" % n,
            "_comment": "uti_pets: +%d%% damage and defense for the player's pets and crew (sent by bodyhooks.lua). Generated by tools/cook/gen_body_assets.py." % (n * 10),
            "defaultDuration": 3,
            "effectConfig": {"bonus": f},
            "scripts": ["/scripts/cook/petbuff.lua"],
        }
        write("stats/effects/cook/pets/cook_uti_pets_%d.statuseffect" % n, data)
        written += 1

    # ---- hazard patches
    effects = find_files(".statuseffect")
    by_name = {}
    for rel, full in effects.items():
        try:
            d = load_json(full)
        except Exception as e:
            print("skip (parse):", rel, e, file=sys.stderr)
            continue
        if d.get("name") in HAZARDS:
            by_name.setdefault(d["name"], []).append((rel, d))
    missing = sorted(set(HAZARDS) - set(by_name))
    for name, items in sorted(by_name.items()):
        for rel, d in items:
            ops = [{"op": "add", "path": "/scripts/-", "value": "/scripts/cook/hazardscale.lua"}]
            if isinstance(d.get("effectConfig"), dict):
                ops.append({"op": "add", "path": "/effectConfig/cookHazard", "value": HAZARDS[name]})
            else:
                ops.append({"op": "add", "path": "/effectConfig", "value": {"cookHazard": HAZARDS[name]}})
            write(rel + ".patch", ops)
            written += 1

    # ---- tech patches
    techs = find_files(".tech")
    for rel, full in sorted(techs.items()):
        try:
            d = load_json(full)
        except Exception as e:
            print("skip (parse):", rel, e, file=sys.stderr)
            continue
        if not isinstance(d.get("scripts"), list):
            print("skip (no scripts):", rel, file=sys.stderr)
            continue
        write(rel + ".patch", [{"op": "add", "path": "/scripts/-", "value": "/scripts/cook/techcost.lua"}])
        written += 1

    print("wrote %d files; hazard effects not found: %s" % (written, ", ".join(missing) or "none"))


if __name__ == "__main__":
    main()
