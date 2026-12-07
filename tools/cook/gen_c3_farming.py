# C3 generator (doc/cooking-overhaul/content.md "C3"): writes the C3 patches and /cook/wildcrops.config into assets/cook
# from the merged vanilla+FU audit pickles (doc/cooking-overhaul/audit-scripts: run load.py, items.py, plants.py
# into the directory A below first). Re-running overwrites only files marked "cook (C3)"; foreign patches at the
# same path are merged (their op sets kept first).
import pickle, json, os, sys, copy, re
sys.path.insert(0, '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/testing')
from sbtest_py import sbjson
A = os.environ.get('COOK_AUDIT_DIR', '/tmp/claude-1000/cook-c3/audit/')
REPO = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re'
OUT = REPO + '/assets/cook'
FU = '/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-fu'
f = pickle.load(open(A + 'db.pkl', 'rb')); items = pickle.load(open(A + 'items.pkl', 'rb'))
pools, farm = pickle.load(open(A + 'plants.pkl', 'rb'))
d = json.load(open(REPO + '/doc/cooking-overhaul/disposition.json'))
ctype = {c: t for t, l in d['crops'].items() for c in l}
ttype = {c: t for t, l in d['trees'].items() for c in l}
wtype = {c: 'vegetable' for c in d['wild']['vegetable']}
allcrops = {**ctype, **ttype, **wtype}
BUILDER = '/items/buildscripts/cook/buildcrop.lua'
written = []; merged = []

SEG_RE = re.compile(r'^\s*//\s*(cook \((?P<who>[A-Z]\d)\)|foreign op sets)', re.M)

def split_segments(text):
    """Splits an array-of-arrays patch written by the cook agents into (label, comment line, sets) segments.
    Segments start at '// cook (Xn): ...' comment lines (or the C3 generator's '// foreign op sets' line)."""
    body = text.strip()
    assert body.startswith('[') and body.endswith(']')
    body = body[1:-1]
    marks = [(m.start(), m.group('who') or 'foreign') for m in SEG_RE.finditer(body)]
    if not marks or body[:marks[0][0]].strip().strip(','):
        marks = [(0, 'foreign')] + marks
    segs = []
    for i, (pos, who) in enumerate(marks):
        end = marks[i + 1][0] if i + 1 < len(marks) else len(body)
        chunk = body[pos:end]
        lines = chunk.split('\n', 1)
        comment = lines[0].strip() if lines[0].strip().startswith('//') else ''
        rest = lines[1] if comment and len(lines) > 1 else ('' if comment else chunk)
        rest = rest.strip().strip(',').strip()
        sets = sbjson.parse_bytes(('[' + rest + ']').encode('utf-8'))[0] if rest else []
        if sets and isinstance(sets[0], dict): sets = [sets]
        segs.append((who, comment, sets))
    return segs

def write_patch(path, opsets, note):
    """path = asset path of the target file; opsets = list of op lists (array-of-arrays form).
    Op sets of other agents already in the file are kept in place; only the C3 segment is replaced."""
    out = OUT + path + '.patch'
    os.makedirs(os.path.dirname(out), exist_ok=True)
    mine = ('C3', '// cook (C3): ' + note, opsets)
    segs = []
    if os.path.exists(out):
        segs = split_segments(open(out, 'rb').read().decode('utf-8'))
        if any(w != 'C3' and sets for w, c, sets in segs): merged.append(path)
    if any(w == 'C3' for w, c, s in segs):
        segs = [mine if w == 'C3' else (w, c, s) for w, c, s in segs]
    else:
        segs.append(mine)
    parts = []
    for w, comment, sets in segs:
        if not sets: continue
        if not comment: comment = '// foreign op sets (kept by the C3 generator)'
        parts.append('  ' + comment + '\n' + ',\n'.join('  ' + json.dumps(x) for x in sets))
    text = '[\n' + ',\n'.join(parts) + '\n]\n'
    sbjson.parse_bytes(text.encode('utf-8'))
    open(out, 'w').write(text)
    written.append(path + '.patch')

# ---------------------------------------------------------------- crop items
obj2crop = {}
for fm in farm:
    for c in fm[4]:
        if c in ctype: obj2crop[fm[0]] = c
for crop in sorted(allcrops):
    it = items[crop]; j = it['j']
    ops = [{"op": "add", "path": "/cookCrop", "value": crop}]
    b = j.get('builder')
    if b and b != BUILDER:
        ops.append({"op": "add", "path": "/cookBaseBuilder", "value": b})
    ops.append({"op": "add", "path": "/builder", "value": BUILDER})
    write_patch(it['path'], [ops], 'crop item: cookCrop tag key + crop builder (cookBaseBuilder = the builder it had)')

# ---------------------------------------------------------------- seeds / farmable objects
wild_objects = {}
for o in sorted(obj2crop):
    crop = obj2crop[o]; it = items[o]; j = it['j']
    ops = [{"op": "add", "path": "/cookCrop", "value": crop},
           {"op": "add", "path": "/builder", "value": BUILDER}]
    if j.get('builder'):
        ops.insert(1, {"op": "add", "path": "/cookBaseBuilder", "value": j['builder']})
    if j.get('scripts'):
        ops.append({"op": "add", "path": "/scripts/-", "value": "/scripts/cook/farmableplant.lua"})
    else:
        ops.append({"op": "add", "path": "/scripts", "value": ["/scripts/cook/farmableplant.lua"]})
    wild = o.startswith('wild')
    if wild:
        ops.append({"op": "add", "path": "/cookWild", "value": True})
    write_patch(it['path'], [ops], 'farmable crop: cookCrop, crop builder, plant object script' + (', wild variant' if wild else ''))
    if wild or o in ('mushroomseed', 'thornplant'):
        prev = wild_objects.get(crop)
        if prev is None or (wild and not prev.startswith('wild')):
            wild_objects[crop] = o

# sapling: carries a tree's tag (E2 sets crop from each drop's own cookCrop)
write_patch('/objects/generic/sapling/sapling.object',
            [[{"op": "add", "path": "/cookCrop", "value": "sapling"},
              {"op": "add", "path": "/builder", "value": BUILDER}]],
            'sapling: plant-tag carrier (the tree tag rides into the planted tree, E2); buildcrop chains buildsapling.lua')

# ---------------------------------------------------------------- container growers
for o in ('fu_growingtray', 'irongrowingtray', 'isn_hydroponicstray', 'c_communitygarden'):
    write_patch(items[o]['path'], [[{"op": "test", "path": "/scripts"},
                                    {"op": "add", "path": "/scripts/-", "value": "/scripts/cook/traywrap.lua"}]],
                'grower keeps plant tags on produce and scales growth by variety growthMult')

# ---------------------------------------------------------------- wildcrops.config
wc = {}
for crop, o in sorted(wild_objects.items()):
    j = items[o]['j']
    st = j.get('stages', [])
    e = {"object": o, "type": ctype[crop], "startingStage": max(0, len(st) - 1)}
    if (j.get('minImmersion') or 0) > 0.5: e["underwater"] = True
    wc[crop] = e
missing = sorted(c for c in ctype if c not in wc)
cfg = {
  "_comment": "cook (C3): wild crop spawner data (/scripts/cook/wildcrop.lua) and plant script switches. Generated by C3 from the vanilla+FU farmables; crop -> the wild farmable object the spawner places.",
  "removeWildOnPlantless": True,
  "placementTries": 3,
  "crops": wc
}
open(OUT + '/cook/wildcrops.config', 'w').write(json.dumps(cfg, indent=2) + '\n')
written.append('/cook/wildcrops.config')

# ---------------------------------------------------------------- distribution + biome placement
write_patch('/biomes/distributions.config', [[{"op": "add", "path": "/cookWildCrops", "value": {
    "type": "periodic", "octaves": 2, "alpha": 2.0, "beta": 2.0,
    "modulus": 14, "modulusVariance": 4, "densityPeriod": 10, "densityOffset": -0.4, "typePeriod": 10}}]],
    'distribution of the cook_wildcrop spawner (half the density of surfaceCrops)')

sys.path.insert(0, A)
tw = f['/terrestrial_worlds.config'][1]
biomes = {}
for p, (o, j) in f.items():
    if p.endswith('.biome') and isinstance(j, dict) and 'name' in j: biomes[j['name']] = p
PLANT_TYPES = """forest jungle thickjungle garden eden arboreal arboreal2 arborealdark savannah desert desertwastes desertwastesdark tidewater ocean strangesea nitrogensea aethersea sulphuricocean snow snowdark tundra tundradark icewaste icewastedark arcticdark icemoon frozenvolcanic volcanic magma magmadark infernus infernusdark moon_volcanic scorchedcity toxic bog sulphuric sulphuricdark irradiated urbanwasteland urbanwasteland2 metallicmoon chromatic crystalmoon mountainous superdense astral tabularasa midnight shadow moon_shadow lightless penumbra fungus slimeworld tarball bloodstone bloodstonesea atropus atropusdark alien shoggothbiome protoworld protoworlddark ffunknown""".split()
themes_path = OUT + '/cook/themes.config'
if os.path.exists(themes_path):
    try:
        th = sbjson.parse_bytes(open(themes_path, 'rb').read())[0]
        if th.get("planetThemes"): PLANT_TYPES = sorted(k for k in th["planetThemes"] if k not in set(th.get("noPlantPlanetTypes") or []))
    except Exception as e:
        print('themes.config unreadable, using buffs.md 11.1 list', e)
def region_biomes(rn):
    r = tw['regionTypes'].get(rn, {}); bs = set()
    for lvl in r.get('biome', []): bs |= set(lvl[1])
    return bs
prim = {}
for pt in PLANT_TYPES:
    cfgp = tw['planetTypes'].get(pt)
    if not cfgp: print('planet type not in terrestrial_worlds:', pt); continue
    for rn in cfgp['layers'].get('surface', {}).get('primaryRegion', []):
        for bn in region_biomes(rn): prim.setdefault(bn, set()).add(pt)
ITEM = {"mode": "floor", "priority": 0.5, "variants": 1,
        "distribution": "/biomes/distributions.config:cookWildCrops",
        "type": "object", "objectSets": [{"pool": [[1.0, "cook_wildcrop"]], "parameters": {}}]}
biome_rows = []
for bn in sorted(prim):
    if bn not in biomes: print('missing biome', bn); continue
    j = f[biomes[bn]][1]
    if 'surfacePlaceables' in j and isinstance(j['surfacePlaceables'], dict) and 'items' in j['surfacePlaceables']:
        ops = [[{"op": "test", "path": "/surfacePlaceables/items"},
                {"op": "add", "path": "/surfacePlaceables/items/-", "value": ITEM}],
               [{"op": "test", "path": "/surfacePlaceables/items", "inverse": True},
                {"op": "test", "path": "/surfacePlaceables"},
                {"op": "add", "path": "/surfacePlaceables/items", "value": [ITEM]}]]
    else:
        ops = [[{"op": "test", "path": "/surfacePlaceables", "inverse": True},
                {"op": "add", "path": "/surfacePlaceables", "value": {"items": [ITEM]}}],
               [{"op": "test", "path": "/surfacePlaceables/items", "inverse": True},
                {"op": "test", "path": "/surfacePlaceables"},
                {"op": "add", "path": "/surfacePlaceables/items", "value": [ITEM]}],
               [{"op": "test", "path": "/surfacePlaceables/items"},
                {"op": "add", "path": "/surfacePlaceables/items/-", "value": ITEM}]]
    write_patch(biomes[bn], ops, 'wild crop spawner on a primary surface biome of plant planet types: ' + ', '.join(sorted(prim[bn])))
    biome_rows.append((bn, sorted(prim[bn])))

# ---------------------------------------------------------------- research trees
cropobjs = set(obj2crop)
remove_names = set(allcrops) | cropobjs
def research_patch(fname, tree, strings_updates, extra=None):
    j = sbjson.parse_bytes(open(FU + '/zb/researchTree/' + fname, 'rb').read())[0]
    nodes = j['researchTree'][tree]
    opsets = []; changes = {}
    for k in sorted(nodes):
        u = nodes[k].get('unlocks')
        if isinstance(u, list):
            nu = [x for x in u if x not in remove_names]
            if nu != u:
                opsets.append([{"op": "test", "path": "/researchTree/%s/%s/unlocks" % (tree, k), "value": u},
                               {"op": "replace", "path": "/researchTree/%s/%s/unlocks" % (tree, k), "value": nu}])
                changes[k] = sorted(set(u) - set(nu))
    for k, v in strings_updates.items():
        opsets.append([{"op": "test", "path": "/strings/research/" + k},
                       {"op": "replace", "path": "/strings/research/" + k, "value": v}])
    if extra: opsets += extra
    write_patch('/zb/researchTree/' + fname, opsets, 'food crop seeds are planet varieties found in the wild: their seed/produce unlocks are removed')
    return changes
agri_strings = {
  "crops1": ["Basic Crops", "^orange;Tier 1^reset;\n\nFood crops no longer come from a catalogue: every planet grows its own wild varieties of them, and those seeds keep their planet's traits wherever you plant them. Gather wild crops and seeds on planets with plant life (rarer varieties fruit more slowly).\n\nThis research teaches seed science: the ^orange;Design Lab^reset; and the ^cyan;Sprouting Table^reset;, which extracts genetic material from seeds, saplings and produce for the more complex plants."],
  "crops2": ["Advanced Crops", "^orange;Tier 2^reset;\n\nYou've learned to artificially create plants that are not food crops, including the all-important ^yellow;Cotton^reset;, bamboo, algae and miracle grass. Food crops (coffee, sugarcane, cocoa, cinnamon, hops, melons...) are only found as wild planet varieties.\n\nYou're ready to start branching into making various medicinal plants that don't provide satiation, but don't spoil and provide useful buffs like environmental resistance, healing, increased stats, or even act as weapons!\n\nYou'll need ^orange;genes^reset; from this point on - found by processing seeds, saplings and some produce in the ^cyan;Sprouting Table^reset; or its upgrades."],
  "kadavan": ["Kadavan Crops", "^orange;Tier 2^reset;\n\nYou've studied the strange Avikan crops of the desert planet Kadavan. Bolbohn, dunestalk, Avikan spices and Kadavan cactus now grow wild on arid worlds as planet varieties: gather their seeds there. This research no longer unlocks recipes."]
}
agri_extra = [[{"op": "test", "path": "/researchTree/fu_agriculture/kadavan/price", "value": [["fuscienceresource", 500], ["cacti", 10]]},
               {"op": "replace", "path": "/researchTree/fu_agriculture/kadavan/price", "value": [["fuscienceresource", 100]]}]]
ch1 = research_patch('fu_agriculture.config', 'fu_agriculture', agri_strings, agri_extra)
ch2 = research_patch('madness.config', 'frackinuniversemadness', {})
json.dump({'written': written, 'merged': merged, 'wildcrops': wc, 'missingWild': missing,
           'biomes': biome_rows, 'research': {'fu_agriculture': ch1, 'madness': ch2}},
          open(os.path.join(A, 'c3_report.json'), 'w'), indent=1)
print(len(written), 'files;', 'merged into existing:', merged); print('crops without wild object:', missing)
print('biomes patched:', len(biome_rows)); print('research', ch1, ch2)
