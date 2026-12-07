#!/usr/bin/env python3
"""Offline fixtures for tools/cook/test_cookgen.lua, used only when the real data files in
assets/cook/cook/ are missing. Parses doc/cooking-overhaul/buffs.md and disposition.json into the
formats of DESIGN.md sections 1, 4 and 5. Not an asset: never copied into assets/."""
import json, os, re, math, random

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
DOC = os.path.join(REPO, "doc", "cooking-overhaul")
ELEMENTS = ["physical", "fire", "ice", "electric", "poison", "shadow", "cosmic", "radioactive"]
EXPAND = {
    "<element>": ELEMENTS,
    "<kind>": ["dash", "jump", "heal", "defense", "phase", "bomb"],
    "<family>": ["mud", "snow", "slime", "tar", "sand"],
    "<l>": ["lava", "acid", "tar", "pus", "elderfluid", "darkwater", "irradium"],
}
GROUPS = [("## 1.", "core"), ("### 2.1", "offense"), ("### 2.2", "elemental"), ("### 2.3", "situational"),
          ("### 2.4", "proc"), ("### 3.1", "resistance"), ("### 3.2", "defense"), ("### 3.3", "shield"),
          ("## 4.", "sustain"), ("## 5.", "energy"), ("## 6.", "mobility"), ("## 7.", "environment"),
          ("## 8.", "utility")]


def num(s):
    m = re.search(r"-?\d+(\.\d+)?", s or "")
    return float(m.group(0)) if m else None


def parse_buffs():
    lines = open(os.path.join(DOC, "buffs.md")).read().splitlines()
    buffs, group, header = {}, None, None
    for ln in lines:
        for pre, g in GROUPS:
            if ln.startswith(pre):
                group, header = g, None
        if ln.startswith("## 9."):
            group = None
        if not group or not ln.startswith("|"):
            header = None if not ln.startswith("|") else header
            continue
        cells = [c.strip() for c in ln.strip().strip("|").split("|")]
        if cells[0] == "ID" or cells[0] == "ID pattern":
            header = ["id"] + [c.lower() for c in cells[1:]]
            continue
        if header is None or set(cells[0]) <= set("-"):
            continue
        row = dict(zip(header, cells))
        rid = row["id"].replace("(x8)", "").strip()
        if "see " in row.get("cost", ""):
            continue
        sig = rid.endswith("!")
        rid = rid.rstrip("!")
        name = row.get("buff") or row.get("condition") or row.get("effect") or rid
        cost = num(row.get("cost") or row.get("cost /pp"))
        if cost is None:
            continue
        flat = "flat" in (row.get("cost") or "")
        cap = num(row.get("food cap"))
        hard = num(row.get("hard cap"))
        mode = (row.get("mode") or ("C" if group == "proc" else "L")).split(" ")[0] or "L"
        if flat and mode == "L":
            mode = "S"
        pools = (row.get("pools") or "").split()
        themes = [t.strip() for t in (row.get("themes") or "").split(",") if t.strip() and t.strip() != "by theme"]
        unit = row.get("unit", "+%" if group in ("situational",) else "")
        ids = [rid]
        for k, vals in EXPAND.items():
            if k in rid:
                ids = [rid.replace(k, v) for v in vals]
        for i in ids:
            negative = mode == "L" and group not in ("utility",) and not i.startswith(("def_dodge", "off_crit")) \
                and not (group == "mobility" and hard is not None)
            u = unit or ""
            if "%" in u:
                desc = ("-" if u.startswith("-") else "+") + "{v}% " + name
            elif u:
                desc = "+{v} " + name
            else:
                desc = "+{v} " + name if not flat else name
            buffs[i] = {"name": name, "group": group, "unit": u, "cost": cost, "cap": cap, "hardCap": hard,
                        "mode": mode, "pools": pools, "themes": themes, "signature": sig, "negative": negative,
                        "apply": [{"kind": "hook", "hook": i}], "desc": desc}
    return buffs


def parse_themes(buffs):
    txt = open(os.path.join(DOC, "buffs.md")).read()
    sec = txt.split("### 11.1")[1].split("### 11.2")[0]
    planet = {}
    for ln in sec.splitlines():
        if not ln.startswith("|") or "---" in ln or "Planet type" in ln:
            continue
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        for i in (0, 2):
            if i + 1 < len(c) and c[i]:
                for t in c[i].split(","):
                    planet[t.strip()] = [x.strip() for x in c[i + 1].split(",")]
    sec = txt.split("### 11.2")[1].split("### 11.3")[0]
    elem, opp = {}, {}
    for ln in sec.splitlines():
        if not ln.startswith("|") or "---" in ln or "Theme" in ln:
            continue
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        e = c[1].split(" ")[0]
        elem[c[0]] = e if e in ELEMENTS else None
        opp[c[0]] = [x.strip().split(" ")[0] for x in c[3].split(",")]
    sec = txt.split("### 11.3")[1].split("| Old FU effect")[0]
    flav = {}
    for ln in sec.splitlines():
        if not ln.startswith("|") or "---" in ln or "Flavour" in ln:
            continue
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        key = c[0].split(" ")[0]
        ids = []
        for part in re.split(r",|/", c[1]):
            p = part.strip().split(" ")[0]
            if p and not p.startswith("off_el_") and p not in buffs and ids and ids[-1].startswith("off_el_"):
                p = "off_el_" + p
            if p in buffs:
                ids.append(p)
        flav[key] = ids
    fu = {"maxhealthboost*": "core_health", "maxhealthscalingboostfood": "core_health", "ragefood": "core_damage",
          "runboostfood": "mob_speed", "jumpboostfood": "mob_jump", "regeneration1": "sus_regen",
          "glow": "env_glow", "weakpoison": "tradeoff", "slow": "tradeoff", "burning": ["proc_burn"],
          "fu*resistance*": "def_res_all", "honeyheal*": None}
    trade = {"spicy": ["def_res_ice", "env_cold"], "frozen": ["def_res_fire", "mob_speed"],
             "boozy": ["core_defense"], "hearty": ["mob_speed", "mob_jump"], "sweet": ["env_hunger"],
             "caffeinated": ["core_health", "en_delay"], "gross": ["sus_healbonus", "def_dot"],
             "toxic": ["core_health", "sus_healbonus"], "mineral": ["mob_swim", "mob_jump"]}
    return {"themes": sorted(elem), "planetThemes": planet, "biomeThemes": {"forest": ["verdant"]},
            "themeElement": elem, "themeOpposite": opp, "flavours": flav, "fuEffectMap": fu, "tradeoffs": trade}


def crops():
    d = json.load(open(os.path.join(DOC, "disposition.json")))
    out = {}
    for src in ("crops", "trees", "wild"):
        for t, names in d[src].items():
            for n in names:
                out[n] = {"type": t, "source": {"crops": "farm", "trees": "tree", "wild": "wild"}[src],
                          "seeds": [n + "seed"], "baseGrowth": 1.0}
    return {"crops": out, "types": sorted({v["type"] for v in out.values()}),
            "typeNudges": {"starch": ["core_health", "env_hunger"], "fruit": ["sus_regen", "en_regen"]}}


def meats():
    d = json.load(open(os.path.join(DOC, "disposition.json")))
    items = {m: {"kind": "fish" if "fish" in m else "meat"} for m in d["meat"]}
    return {"items": items}


def recipes():
    rnd = random.Random(7)
    types = ["starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus", "nut", "meat", "fish"]
    flav = ["hearty", "savory", "fresh", "baked", "spicy", "frozen", "sweet", "caffeinated", "boozy", "dairy",
            "honeyed", "seafood", "fungal", "toxic", "gross", "mineral", "exotic"]
    out = {}
    for i in range(80):
        n = rnd.randint(1, 4)
        inputs = [{"type": rnd.choice(types), "count": rnd.randint(1, 2)} for _ in range(n)]
        if rnd.random() < 0.4:
            inputs.append({"item": rnd.choice(["milk", "sugar", "egg", "salt"]), "count": 1})
        pT = rnd.randint(1, 7)
        uni = pT <= 2 and rnd.random() < 0.6
        minT = rnd.choice([1, 1, 1, pT, max(1, pT - 1)])
        out["fx_recipe%02d" % i] = {
            "name": "Fixture Dish %d" % i, "icon": "/items/generic/food/kiwijam.png",
            "station": "kitchen", "category": "food", "inputs": inputs, "outputCount": 1,
            "fill": rnd.randint(5, 70), "rottingMultiplier": 1.0, "flavours": [rnd.choice(flav)],
            "fuEffects": rnd.choice([[], ["runboostfood"], ["weakpoison"], ["glow"]]),
            "onEat": [{"id": "eat_heal", "value": 10}],
            "tierWindow": [1, 7] if uni else [max(minT, pT - 2), 7], "preferredTier": pT, "universal": uni,
            "complexity": n + 1.0, "originals": []}
    out["fx_jam"] = {"name": "Jam", "variantName": "{variety} Jam", "icon": "/items/generic/food/kiwijam.png",
                     "station": "kitchen", "category": "food",
                     "inputs": [{"type": "fruit", "count": 1}, {"type": "sweetener", "count": 1}],
                     "outputCount": 1, "fill": 20, "flavours": ["sweet"], "fuEffects": [], "onEat": [],
                     "tierWindow": [1, 7], "preferredTier": 2, "universal": True}
    return out


def main():
    b = parse_buffs()
    data = {
        "buffs.config": {"budget": {"tiers": [100, 120, 140, 160, 180, 190, 200], "fixedShare": 0.6,
                                    "slots": {"fixed": [1, 1, 2, 2, 2, 3, 3], "random": [1, 1, 2, 2, 2, 3, 3]},
                                    "tradeoffChance": 0.15, "tradeoffRefund": 0.75, "stepThreshold": 0.25},
                         "latents": {"uncommon": 10, "rare": 15, "legendary": 20, "meat": [5, 10], "elite": 15,
                                     "maxContributions": 5, "signatureChance": 0.35},
                         "buffs": b},
        "themes.config": parse_themes(b),
        "crops.config": crops(),
        "meats.config": meats(),
        "recipes.config": recipes(),
    }
    for name, d in data.items():
        with open(os.path.join(HERE, name), "w") as f:
            f.write("// Offline fixture for tools/cook/test_cookgen.lua (generated by make_fixtures.py)\n")
            json.dump(d, f, indent=1, sort_keys=True)
    print("buffs:", len(b), "planet types:", len(data["themes.config"]["planetThemes"]))


main()
