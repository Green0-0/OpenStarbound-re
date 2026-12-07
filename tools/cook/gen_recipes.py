#!/usr/bin/env python3
"""Generate the cooking overhaul recipe set (`assets/cook/cook/recipes.config`).

Contract: doc/cooking-overhaul/DESIGN.md section 5. Rules: doc/cooking-overhaul/rebalance.md R1-R9
(2026-12-07 loosened caps, R3 tier gates). Flavours, FU effect list and on-eat ids: buffs.md 10 and 11.3.
Crop types: doc/cooking-overhaul/disposition.json.

Pipeline
  1. Load the merged vanilla + FU asset view (FU `.patch` files applied, FU overrides vanilla), reading the
     unpacked caches `../.cache/unpacked-vanilla` and `../.cache/unpacked-fu` (relative to the repo root).
     Only item, recipe and ore-distribution files are parsed. Same patch semantics as
     doc/cooking-overhaul/audit-scripts/load.py.
  2. Sources: every food/drink recipe of the kitchen (`craftingfood`, incl. honey table), fermenter, distillery,
     winepress, mashing tun and coffee groups. Not campfire, plating-only, shops, honey extractor/jarrer.
  3. Squash plant/meat intermediates (bread, jams, mashes, wort, malt, yeast water, spirits, juices...) to base
     ingredients; generic intermediates (milk, cheese, butter, egg, honey jars/combs, caramel, chocolate, salt,
     bottle, bottled water...) stay specific inputs. Crops -> plant types, meats -> meat, fish -> fish.
  4. Apply R1-R9, detect flavours / FU effects / on-eat, compute tiers, merge families, write outputs.

Outputs
  assets/cook/cook/recipes.config        recipes keyed by stable id (plus "generic": true always-known recipes)
  doc/cooking-overhaul/recipes.md        human-readable report (one row per recipe, rule notes)

Usage: python3 tools/cook/gen_recipes.py [--cache /tmp/x.pkl] [--check]
  --cache  pickle the parsed asset view there and reuse it on later runs (speed only; output is identical)
  --check  do not write, exit 1 if the generated files differ from the ones on disk
Deterministic: no randomness, all iteration orders sorted.
"""
import argparse, collections, copy, json, math, os, pickle, re, sys

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
CACHE_ROOT = os.path.abspath(os.path.join(REPO, '..', '.cache'))
ROOTS = [('vanilla', os.path.join(CACHE_ROOT, 'unpacked-vanilla')), ('fu', os.path.join(CACHE_ROOT, 'unpacked-fu'))]
OUT_CONFIG = os.path.join(REPO, 'assets', 'cook', 'cook', 'recipes.config')
OUT_REPORT = os.path.join(REPO, 'doc', 'cooking-overhaul', 'recipes.md')
DISPOSITION = os.path.join(REPO, 'doc', 'cooking-overhaul', 'disposition.json')
sys.path.insert(0, os.path.join(REPO, 'testing'))
from sbtest_py import sbjson  # noqa: E402  (Starbound-flavoured JSON: comments, trailing commas)

# ---------------------------------------------------------------------------------------------------------
# 1. Asset loading (merged view)
# ---------------------------------------------------------------------------------------------------------
ITEM_EXT = ('.item', '.consumable', '.object', '.matitem', '.liqitem', '.thrownitem', '.augment', '.activeitem')
WANT_EXT = ITEM_EXT + ('.recipe',)
WANT_FILES = {'/biomes/oredistributions.configfunctions'}


def _ptr(path):
    if path in ('', '/'):
        return []
    return [p.replace('~1', '/').replace('~0', '~') for p in path.split('/')[1:]]


def _get(doc, parts):
    for p in parts:
        doc = doc[int(p)] if isinstance(doc, list) else doc[p]
    return doc


def _apply_op(doc, op):
    o = op['op']
    parts = _ptr(op['path'])
    if o == 'test':
        try:
            v = _get(doc, parts)
            exists = True
        except Exception:
            exists, v = False, None
        ok = (exists and v == op['value']) if 'value' in op else exists
        if op.get('inverse', False):
            ok = not ok
        if not ok:
            raise KeyError('test')
        return doc
    if o in ('add', 'replace'):
        val = copy.deepcopy(op['value'])
        if not parts:
            return val
        parent = _get(doc, parts[:-1])
        k = parts[-1]
        if isinstance(parent, list):
            if k == '-':
                parent.append(val)
            elif o == 'add':
                parent.insert(int(k), val)
            else:
                parent[int(k)] = val
        else:
            if o == 'replace' and k not in parent:
                raise KeyError(k)
            parent[k] = val
        return doc
    if o == 'remove':
        parent = _get(doc, parts[:-1])
        k = parts[-1]
        if isinstance(parent, list):
            del parent[int(k)]
        else:
            del parent[k]
        return doc
    if o in ('move', 'copy'):
        v = copy.deepcopy(_get(doc, _ptr(op['from'])))
        if o == 'move':
            doc = _apply_op(doc, {'op': 'remove', 'path': op['from']})
        return _apply_op(doc, {'op': 'add', 'path': op['path'], 'value': v})
    return doc


def _apply_patch(doc, patch):
    """RFC6902 patch; FU's array-of-arrays form applies each inner array atomically."""
    if isinstance(patch, list) and patch and isinstance(patch[0], list):
        for ps in patch:
            doc = _apply_patch(doc, ps)
        return doc
    if not isinstance(patch, list):
        return doc
    trial = copy.deepcopy(doc)
    try:
        for op in patch:
            trial = _apply_op(trial, op)
        return trial
    except Exception:
        return doc


def load_assets():
    files, patches = {}, []
    for origin, root in ROOTS:
        if not os.path.isdir(root):
            sys.exit('missing unpacked assets: ' + root)
        for dp, dn, fn in os.walk(root):
            dn.sort()
            for f in sorted(fn):
                base = f[:-6] if f.endswith('.patch') else f
                rel = '/' + os.path.relpath(os.path.join(dp, base), root)
                if not (base.endswith(WANT_EXT) or rel in WANT_FILES):
                    continue
                try:
                    j = sbjson.parse_bytes(open(os.path.join(dp, f), 'rb').read())[0]
                except Exception:
                    continue
                if f.endswith('.patch'):
                    patches.append((rel, j))
                else:
                    files[rel] = j
    for target, p in patches:
        if target in files:
            files[target] = _apply_patch(files[target], p)
    return files


def resolve_asset(path):
    """Return the asset path with its on-disk spelling (frame/directives kept), or None when it does not exist.
    A case-insensitive match is accepted (FU ships e.g. 16GBpasty.png referenced as 16gbpasty.png)."""
    rest = path[len(path.split(':')[0].split('?')[0]):]
    path = path[:len(path) - len(rest)]
    for _, root in ROOTS:
        if os.path.isfile(os.path.join(root, path.lstrip('/'))):
            return path + rest
    for _, root in ROOTS:
        d = os.path.join(root, os.path.dirname(path).lstrip('/'))
        if os.path.isdir(d):
            for f in sorted(os.listdir(d)):
                if f.lower() == os.path.basename(path).lower():
                    return os.path.dirname(path) + '/' + f + rest
    return None


# ---------------------------------------------------------------------------------------------------------
# 2. Static tables (decisions; every one is documented in the report)
# ---------------------------------------------------------------------------------------------------------
SOURCE_GROUPS = {'craftingfood': 'kitchen', 'honeytable': 'kitchen', 'fermenter': 'fermenter',
                 'distillery': 'distillery', 'winepress': 'winepress', 'mashingtun': 'mashingtun',
                 'coffee': 'coffee', 'coffeemachine': 'coffee'}
EXCLUDE_GROUPS = {'campfire', 'honeyextractor'}
FOODCAT = {'food', 'preparedfood', 'drink', 'cookingingredient'}
BREWING = {'fermenter', 'distillery', 'winepress', 'mashingtun'}

# Generic intermediates: stay specific inputs, never squashed (R9 + rebalance "generic keepers").
KEEP_GENERIC = {'milk', 'liquidmilk', 'milkcarton', 'cheese', 'fubutter', 'egg', 'fu_salt',
                'bottle', 'bottledwater', 'liquidwater', 'snowball', 'honeybucket', 'fu_liquidhoney', 'waxchunk'}
# R9: always-known plain kitchen recipes (no blueprint, no buffs, produce the plain item).
GENERIC_RECIPES = ['cheese', 'fubutter', 'bottledwater']
# Caramel (sugar) and chocolate (cocoa) are plant-derived, so they are squashed to a sweetener like any other
# intermediate (review 2026-12-07); a cocoa slot merges into the recipe's sugar slot when it has one.

# Intermediates made outside the cooking groups that still have to be squashed (plant/meat derived).
EXTRA_SQUASH = {
    'malt': {'wheat': 1}, 'darkmalt': {'wheat': 1}, 'wheatsprout': {'wheat': 1}, 'soakedwheat': {'wheat': 1},
    'popcorn': {'corn': 1}, 'boiledpearlpeas': {'pearlpea': 1}, 'cookedalienmeat': {'alienmeat': 1},
    'fulobstercooked': {'fulobster': 1}, 'frostburntmeat': {'alienmeat': 1, 'snow': 1}, 'eyepiles': {'oculemon': 1},
    'meatchunk': {'alienmeat': 2},   # 4 alienmeat in FU; halved so meat dishes stay R1-sized (one meat slot of 2)
    'coffee': {'coffeebeans': 1},
    'caramel': {'sugar': 1}, 'chocolate': {'cocoa': 1},
}
# Type overrides on top of disposition.json: tearnut (the only "nut") is a legume (review 2026-12-07).
TYPE_OVERRIDE = {'tearnut': 'legume'}
FISH = {'rawfish', 'fulobster'}
MEAT_KIND_NOTE = 'fupest counted as meat (pest trap critter), fulobster as fish'

# R8: joke / non-food recipes removed from the pool.
JOKES = {'fusoggypaper', 'caramelsoggypaper', 'smallcrayonbox', 'hobbyglue', 'gnomeandveggiesandwich',
         'idiotsandwich', 'greggnog', 'orphanpaste', 'bowelchocolate', 'sentientcookie', 'duncecookie'}
# Not final recipes: pure raw-ingredient intermediates that the kitchen no longer makes.
NOT_FINAL = {'meatchunk', 'chocolate'}   # chocolate: plain item, made at the campfire (C1), squashed here

# R4: thematic planet-matchable input for recipes that would otherwise have none.
R4_ADD = {
    'bluecheese': ('fungus', 1, 'blue mould'), 'sourmilkandbees': ('fruit', 1, 'souring fruit'),
    'pukacolaquantum': ('sweetener', 1, 'cola syrup'), 'butteronastick': ('vegetable', 1, 'the stick: a celery stalk'),
    'fualgaemeal': ('vegetable', 1, 'side greens'), 'fuerithianalgaemeal': ('vegetable', 1, 'side greens'),
    'thelusianwine': ('fruit', 2, 'wine base'), 'timewinderschnapps': ('fruit', 1, 'schnapps fruit'),
    'bowlofbrains': ('meat', 1, 'the brains are meat'), 'oilstew': ('vegetable', 1, 'stew vegetables'),
    'redsnow': ('fruit', 1, 'red berries'), 'honeystraw': ('fruit', 1, 'joins the fruit honey straw family'),
    'fubloodchalice': ('fruit', 1, 'blood-red fruit'),
}
R4_DEFAULT = {'drink': 'fruit', 'food': 'vegetable'}

# Station moves (orchestrator 2026-12-07): malt/wort beers and ales brew in the mashing tun; pressed juices
# (name "Juice"/coconut milk, only fruit/vegetable inputs) go to the winepress. Every station kind gets recipes.
MASHINGTUN = {'beer', 'lager', 'stout', 'darkbeer', 'lightale', 'darkale', 'lambic'}
PRESSED_EXTRA = {'coconutmilk'}

# R7 tweak table for distinct identities without a hand pick: name/flavour class -> candidate second ingredients
TWEAK_CLASSES = [
    ('creamy', r'cream|shake|milk|pudding|smoothie|latte|porridge', [{'item': 'milk'}, {'type': 'sweetener'}]),
    ('dessert', r'cake|pie|tart|crumble|candy|candied|jam|donut|cookie|split|punch|ice cream|meringue|sweet|tea',
     [{'type': 'sweetener'}, {'item': 'milk'}, {'type': 'spice'}]),
    ('savoury', r'stew|soup|salad|salsa|curry|broth|dumpling|bread|potage|parcel|sack|pecker|bone|fritter|dip|'
                r'surprise|bowl|ribs|pasty|pizza|rice|grapes|eye|bolts|smash|slice',
     [{'type': 'spice'}, {'type': 'legume'}, {'type': 'starch'}]),
]
TWEAK_FALLBACK = [{'type': 'spice'}, {'type': 'sweetener'}, {'type': 'legume'}, {'type': 'fungus'}, {'item': 'egg'}]

# R7 tie-breaks for crop-type collisions with distinct identities (input tweaks).
DISTINCT = {
    'corncob': ('add', {'item': 'fubutter', 'count': 1}, 'buttered cob'),
    'mashedpotato': ('add', [{'item': 'milk', 'count': 1}, {'item': 'fubutter', 'count': 1}], 'milk and butter'),
    'dunebun': ('add', {'item': 'fu_salt', 'count': 1}, 'salted bun'),
    'fishfingers': ('add', {'item': 'egg', 'count': 1}, 'egg batter'),
    'fishpie': ('add', {'item': 'milk', 'count': 1}, 'white sauce'),
    'coconutmilk': ('count', 2, 'two fruit per bottle'),
    'whiterum': ('remove', 'darkwoodmaterial', 'unaged: no barrel'),
    'miracleambrosia': ('set', ('liquidhealing', 2), 'less healing water than ambrosia'),
}

# Material progression tiers (R3). Standard ores are derived from FU's oredistributions (min threat level of the
# surface/depth1-3/core distributions, 0.5 -> T1, 1.5 -> T2 ...); bars inherit their ore. Everything below is a
# hand table following FU progression (where the material is found / which station tier makes it).
MANUAL_TIER = {
    # FU special ores and fuels (special-biome distributions are flat, so no data tier)
    'uraniumore': 3, 'plutoniumore': 4, 'zerchesiumbar': 4, 'thoriumrod': 4, 'corruptionore': 6, 'quietusore': 6,
    'effigiumore': 7, 'corruptionseed': 6,
    # chemistry lab products (chemlab1 T2, chemlab2 T3-4, chemlab3 T6) and planet liquids
    'liquidblood': 2, 'liquidpus': 3, 'liquidblacktar': 2, 'liquidsulphuricacid': 3, 'liquidironfu': 3,
    'liquidorganicsoup': 3, 'cryonicextract': 3, 'liquidbioooze': 4, 'liquidcrystal': 4, 'vialproto': 5,
    'liquiddarkwater': 6, 'liquidirradium': 6, 'liquidlava': 2, 'liquidhealing': 2, 'volatilepowder': 2,
    # exotic matter (rebalance R3: quietus/precursor/exotic/dark matter T6-7)
    'phasematter': 5, 'liquidelderfluid': 6, 'liquidmetallichydrogen': 6, 'precursorgrease': 6,
    'unstableparticles': 6, 'liquidaether': 7, 'precursorfluid': 7, 'exoticmatter': 7, 'darkmatter': 7,
    # biome / monster materials
    'fleshblock': 3, 'fleshstrand': 3, 'shoggothflesh': 6, 'erchibudegg': 3, 'corvex': 4, 'alienwoodsap': 2,
    'blisterbushplantfood': 2, 'erithianalgae': 2, 'spidersilkblock': 2,
    # special honey (tier of the bee / comb material)
    'snowhoneyjar': 2, 'greenhoneyjar': 2, 'speedhoneyjar': 2, 'shellhoneyjar': 2, 'hothoneyjar': 3,
    'nocturnalhoneyjar': 3, 'mythicalhoneyjar': 5, 'godlycomb': 6, 'elderhoneyjar': 6,
}

FILLER = ['liquidwater', 'fu_carbondioxide', 'darkwoodmaterial']   # R1 slot-cap drop order
RARITY_SCORE = {'common': 0, 'uncommon': 1, 'rare': 2, 'legendary': 3, 'essential': 0}

# Effects that are not buffs at all (R5 "specials removed"): dropped from fuEffects.
SPECIAL_EFFECTS = {'dontstarve', 'nodamagedummy', 'cultistshieldAlwaysHidden', 'noenergyregendummy',
                   'energy_negative_100_hidden', 'miracleambrosiacooldown', 'fedhoney', 'hylotlartifact'}
DIET_RE = re.compile(r'^(plant|meat|meatc|meatr|fish|fruit|dairy|robot|sugar|cake|herb|frenchtoast|bacon|pearlpea|'
                     r'cheeseburger|fishinabone)(_[a-z]+)*$')

CROP_ALIASES = {'grapes': ['Grape'], 'redapple': ['Apple'], 'pearlpea': ['Pearlpea', 'Pearl Pea'],
                'cacti': ['Cactus', 'Cacti'], 'shroom': ['Mushroom'], 'kadavancactus': ['Kadavan Cactus', 'Kadavan'],
                'fusnowberry': ['Snowberry'], 'solusberry': ['Solus'], 'plasmango': ['Plasmango'],
                'phasefruit': ['Phase'], 'avikanspices': ['Avikan'], 'reefpod': ['Reef'], 'thornfruit': ['Thorn'],
                'neonmelon': ['Neon'], 'toxictop': ['Toxic']}
# Family display names that need more than the bare template ("Stuffed {variety}" -> "Stuffed").
FAMILY_NAME = {'Stuffed': 'Stuffed Vegetable'}
NO_VARIANT_NAME = {'sugar', 'wheat', 'coffeebeans', 'rice', 'cocoa', 'hops'}


# ---------------------------------------------------------------------------------------------------------
# 3. Helpers
# ---------------------------------------------------------------------------------------------------------
def slug(s):
    return re.sub(r'[^a-z0-9]+', '', s.lower())


def strip_markup(s):
    return re.sub(r'\^[^;]*;', '', s or '').strip()


class Data:
    def __init__(self, files):
        self.files = files
        self.items = {}
        for p in sorted(files):
            j = files[p]
            if p.endswith(ITEM_EXT) and isinstance(j, dict):
                n = j.get('itemName') or j.get('objectName')
                if n:
                    self.items[n] = (p, j)
        self.recipes = []
        for p in sorted(files):
            j = files[p]
            if not (p.endswith('.recipe') and isinstance(j, dict) and 'output' in j):
                continue
            out = j['output']
            if isinstance(out, dict):
                on, cnt = out.get('item') or out.get('name'), out.get('count', 1)
            else:
                on, cnt = out[0], (out[1] if len(out) > 1 else 1)
            ins = []
            for e in j.get('input', []):
                if isinstance(e, dict):
                    ins.append((e.get('item') or e.get('name'), e.get('count', 1)))
                else:
                    ins.append((e[0], e[1] if len(e) > 1 else 1))
            self.recipes.append(dict(path=p, out=on, count=cnt, ins=ins, groups=j.get('groups', [])))

    def j(self, n):
        return self.items.get(n, (None, {}))[1]

    def cat(self, n):
        return (self.j(n).get('category') or '').lower()

    def icon(self, n):
        p, j = self.items.get(n, (None, {}))
        ic = j.get('inventoryIcon')
        if isinstance(ic, list):
            ic = ic[0].get('image') if ic and isinstance(ic[0], dict) else None
        if not isinstance(ic, str) or not p:
            return None
        if not ic.startswith('/'):
            ic = os.path.dirname(p) + '/' + ic
        return resolve_asset(ic)

    def name(self, n):
        return strip_markup(self.j(n).get('shortdescription')) or n

    def effects(self, n):
        eff = self.j(n).get('effects') or [[]]
        out = []
        for grp in eff:
            for e in grp:
                e = e if isinstance(e, str) else (e or {}).get('effect')
                if e and e not in out:
                    out.append(e)
        return out


def ore_tiers(data):
    dist = data.files.get('/biomes/oredistributions.configfunctions', {})
    best = {}
    for layer in ('surface', 'depth1', 'depth2', 'depth3', 'core'):
        for lvl, lst in dist.get(layer, []):
            for ore, w in lst:
                if w > 0:
                    best[ore] = min(best.get(ore, 99), lvl)
    tiers = {}
    for ore, lvl in best.items():
        t = max(1, min(7, int(math.ceil(lvl))))
        tiers[ore + 'ore'] = t
        tiers[ore + 'bar'] = t
    return tiers


# ---------------------------------------------------------------------------------------------------------
# 4. Generation
# ---------------------------------------------------------------------------------------------------------
def build(data):
    D = json.load(open(DISPOSITION))
    TYPE = {}
    for sect in ('crops', 'trees', 'wild'):
        for t, lst in D[sect].items():
            for c in lst:
                TYPE[c] = t
    TYPE.update(TYPE_OVERRIDE)
    MEATS = set(D['meat']) - {'meatchunk'}
    HONEY = set(D['bee_products'])
    tiers = ore_tiers(data)
    tiers.update(MANUAL_TIER)

    def kind(n):
        if n in TYPE:
            return TYPE[n]
        if n in FISH:
            return 'fish'
        if n in MEATS:
            return 'meat'
        return None

    # sources
    src = []
    for r in data.recipes:
        g = set(r['groups'])
        if g & EXCLUDE_GROUPS or not (g & set(SOURCE_GROUPS)):
            continue
        if data.cat(r['out']) not in FOODCAT:
            continue
        src.append(r)
    make = collections.defaultdict(list)
    for r in src:
        make[r['out']].append(r)

    def station_of(r):
        g = [x for x in r['groups'] if x in SOURCE_GROUPS]
        st = [SOURCE_GROUPS[x] for x in g]
        if 'coffee' in st:
            return 'coffee'
        if 'kitchen' in st:
            return 'kitchen'
        return st[0]

    def pick_maker(n):
        rs = make[n]
        # prefer a recipe with a planet-matchable input, then kitchen/brewing order, then path
        return sorted(rs, key=lambda r: (not any(kind(i) or i in make or i in EXTRA_SQUASH for i, _ in r['ins']),
                                         r['path']))[0]

    def expand(n, c, ctx, stack=()):
        out = collections.Counter()
        if kind(n) or n in KEEP_GENERIC or n in HONEY or n in stack or len(stack) > 8:
            out[n] += c
            return out
        if n in EXTRA_SQUASH:
            for i, k in EXTRA_SQUASH[n].items():
                out += expand(i, k * c, ctx, stack + (n,))
            return out
        if n not in make:
            out[n] += c
            return out
        r = pick_maker(n)
        per = c / r['count']
        for i, k in r['ins']:
            sub = expand(i, k * per, ctx, stack + (n,))
            if ctx == 'kitchen' and n.endswith('mash'):
                # a mash in a kitchen recipe is just the fruit: water and the darkwood barrel belong to brewing
                sub = collections.Counter({x: v for x, v in sub.items() if kind(x)})
            out += sub
        return out

    # one source per output (duplicates: same output from several stations / recipes)
    outputs = {}
    dupes = collections.defaultdict(list)
    for r in src:
        dupes[r['out']].append(r)
    for n in sorted(dupes):
        outputs[n] = pick_maker(n)

    recipes, dropped, notes = {}, {}, collections.defaultdict(list)
    for n in sorted(outputs):
        r = outputs[n]
        if len(dupes[n]) > 1:
            notes[n].append('dup: %d source recipes, kept %s (%s)' % (len(dupes[n]), station_of(r),
                                                                     ', '.join(f'{i}x{k}' for i, k in r['ins'])))
        if n in GENERIC_RECIPES:
            continue
        if n in JOKES:
            dropped[n] = 'R8 joke/non-food'
            continue
        if n in NOT_FINAL or data.cat(n) == 'cookingingredient':
            dropped[n] = 'intermediate (squashed into its users)'
            continue
        st = 'mashingtun' if n in MASHINGTUN else station_of(r)
        base = collections.Counter()
        squashed = []
        for i, k in r['ins']:
            e = expand(i, k, st)
            if set(e) != {i}:
                squashed.append(i)
            base += e
        if squashed:
            notes[n].append('squash: ' + ', '.join(squashed))
        # R9: seeds are never ingredients
        seeds = [i for i in base if data.cat(i) == 'seed']
        for i in seeds:
            del base[i]
        if seeds:
            notes[n].append('R9: removed seeds ' + ', '.join(seeds))
        if 'cocoa' in base and 'sugar' in base:
            base['sugar'] += base.pop('cocoa')
            notes[n].append('cocoa merged into the sweetener slot')
        base = collections.Counter({i: int(math.ceil(v - 1e-9)) for i, v in base.items()})
        if (n in PRESSED_EXTRA or re.search(r'\bjuice\b', data.name(n), re.I)) and \
                all(kind(i) in ('fruit', 'vegetable') for i in base) and st == 'kitchen':
            st = 'winepress'
            notes[n].append('station: pressed juice -> winepress')
        if n in MASHINGTUN:
            notes[n].append('station: malt/wort drink -> mashingtun')
        recipes[n] = dict(src=r, station=st, base=base)

    # build slot lists
    out = {}
    for n, rec in recipes.items():
        base = rec['base']
        st = rec['station']
        # R2: darkwood (the barrel) at most 2
        if base.get('darkwoodmaterial', 0) > 2:
            notes[n].append('R2: darkwood %d->2' % base['darkwoodmaterial'])
            base['darkwoodmaterial'] = 2
        slots = []
        for i in sorted(base, key=lambda i: (kind(i) is None, -base[i], i)):
            k = kind(i)
            if k:
                slots.append({'type': k, 'count': base[i], '_crop': i})
            else:
                slots.append({'item': i, 'count': base[i]})
        rec['slots'] = slots
        out[n] = rec

    # R4: at least one planet-matchable input
    for n, rec in out.items():
        if not any('type' in s for s in rec['slots']):
            cat = 'drink' if data.cat(n) == 'drink' else 'food'
            t, c, why = R4_ADD.get(n, (R4_DEFAULT[cat], 1, 'default for ' + cat))
            rec['slots'].insert(0, {'type': t, 'count': c})
            notes[n].append('R4: +%s x%d (%s)' % (t, c, why))

    # R1: caps (<= 8 slots, <= 8 per ingredient, <= 24 items)
    for n, rec in out.items():
        slots = rec['slots']
        if len(slots) > 8:
            before = len(slots)
            for f in FILLER:
                if len(slots) > 8:
                    slots[:] = [s for s in slots if s.get('item') != f]
            while len(slots) > 8:
                # merge two slots of the most repeated plant type (keeps every type present)
                cnt = collections.Counter(s['type'] for s in slots if 'type' in s)
                t, m = cnt.most_common(1)[0] if cnt else (None, 0)
                if m < 2:
                    break
                same = [s for s in slots if s.get('type') == t]
                same[-2]['count'] += same[-1]['count']
                same[-2].pop('_crop', None)
                slots.remove(same[-1])
            while len(slots) > 8:
                # last resort: drop the least significant specific input (smallest count, lowest tier)
                cand = [s for s in slots if 'item' in s and s['item'] != 'bottle']
                if not cand:
                    break
                d = min(cand, key=lambda s: (s['count'], tiers.get(s['item'], 1), s['item']))
                slots.remove(d)
                notes[n].append('R1: dropped %s x%d' % (d['item'], d['count']))
            notes[n].append('R1: slots %d->%d' % (before, len(slots)))
        tot = sum(s['count'] for s in slots)
        mx = max(s['count'] for s in slots)
        if mx > 8 or tot > 24:
            f = min(8.0 / mx, 24.0 / tot)
            while True:
                new = [max(1, int(math.ceil(s['count'] * f - 1e-9))) for s in slots]
                if max(new) <= 8 and sum(new) <= 24:
                    break
                f *= 0.95
            for s, c in zip(slots, new):
                s['count'] = c
            notes[n].append('R1: scaled x%.2f (%d->%d items)' % (f, tot, sum(new)))

    # R7: crop-type collisions
    def sig(rec):
        # brewing filler (water, CO2, barrel) is ignored so R1 filler drops do not split a family
        return (rec['station'],) + tuple(sorted((s.get('type') or s['item'], s['count']) for s in rec['slots']
                                                if not (rec['station'] in BREWING and s.get('item') in FILLER)))

    crop_words = {}
    for c in TYPE:
        if c in NO_VARIANT_NAME:
            continue
        words = CROP_ALIASES.get(c, []) + [data.name(c)]
        crop_words[c] = sorted(set(words), key=len, reverse=True)

    def template(n, rec):
        name = data.name(n)
        best = None   # earliest crop word in the name wins
        for s_i, s in enumerate(rec['slots']):
            c = s.get('_crop')
            if not c or c not in crop_words:
                continue
            for w in crop_words[c]:
                pat = re.compile(r'\b' + re.escape(w) + r's?\b', re.I)
                m = pat.search(name)
                if m and (best is None or m.start() < best[0]):
                    best = (m.start(), pat.sub('{variety}', name, count=1), s_i)
        return (best[1], best[2]) if best else (None, None)

    groups = collections.defaultdict(list)
    for n in sorted(out):
        groups[sig(out[n])].append(n)
    families = []   # (members, template)
    for key in sorted(groups):
        mem = groups[key]
        if len(mem) == 1:
            continue
        tmpl = {n: template(n, out[n])[0] for n in mem}
        bytmpl = collections.defaultdict(list)
        for n in mem:
            if tmpl[n]:
                bytmpl[tmpl[n].lower()].append(n)
        fam = []
        if bytmpl:
            tk = sorted(bytmpl, key=lambda t: (-len(bytmpl[t]), t))[0]
            fam = bytmpl[tk]
            plain = tmpl[fam[0]].replace('{variety}', '').strip()
            fam += [n for n in mem if n not in fam and data.name(n).lower() == plain.lower()]
            if len(fam) == 1:
                fam = []
        if fam:
            families.append((sorted(fam), tmpl[fam[0]]))
        rest = [n for n in mem if n not in fam]
        # distinct identities: the first keeps the signature (if no family took it), others get a tweak
        keep = rest[1:] if not fam else rest
        if not fam and rest:
            keep = [n for n in rest if n in DISTINCT] or rest[1:]
            if len(keep) == len(rest):
                keep = keep[1:]
        for n in keep:
            how = DISTINCT.get(n)
            slots = out[n]['slots']
            if how and how[0] == 'add':
                adds = how[1] if isinstance(how[1], list) else [how[1]]
                slots.extend(dict(a) for a in adds)
                notes[n].append('R7: distinct from %s: +%s (%s)' % (
                    '/'.join(x for x in mem if x != n), '+'.join(a.get('type') or a.get('item') for a in adds),
                    how[2]))
            elif how and how[0] == 'remove':
                slots[:] = [x for x in slots if x.get('item') != how[1]]
                notes[n].append('R7: distinct from %s: -%s (%s)' % (
                    '/'.join(x for x in mem if x != n), how[1], how[2]))
            elif how and how[0] == 'set':
                sl = next(s for s in slots if s.get('item') == how[1][0])
                sl['count'] = how[1][1]
                notes[n].append('R7: distinct from %s: %s x%d (%s)' % (
                    '/'.join(x for x in mem if x != n), how[1][0], how[1][1], how[2]))
            elif how:
                first = next(s for s in slots if 'type' in s)
                first['count'] = how[1]
                notes[n].append('R7: distinct from %s: %s x%d (%s)' % (
                    '/'.join(x for x in mem if x != n), first['type'], first['count'], how[2]))
            else:
                # thematic second ingredient by name class, avoiding any other recipe's signature
                name = data.name(n).lower()
                types = set(sl.get('type') for sl in slots)
                if data.cat(n) == 'drink':
                    cls, cands = 'drink', [{'type': 'sweetener'}, {'type': 'fruit'}]
                elif types & {'meat', 'fish'}:
                    cls, cands = 'savoury', TWEAK_CLASSES[2][2]
                else:
                    cls, cands = next(((c, cs) for c, rx, cs in TWEAK_CLASSES if re.search(rx, name)),
                                      ('other', []))
                cands = [c for c in cands + TWEAK_FALLBACK if c.get('type') not in types]
                others = {sig(out[x]) for x in out if x != n}
                def fits():
                    return len(slots) <= 8 and sum(x['count'] for x in slots) <= 24 and \
                        max(x['count'] for x in slots) <= 8
                for c in cands:
                    slots.append(dict(c, count=1))
                    if fits() and sig(out[n]) not in others:
                        notes[n].append('R7: distinct from %s: +%s (%s)' % (
                            '/'.join(x for x in mem if x != n), c.get('type') or c.get('item'), cls))
                        break
                    slots.pop()
                else:
                    # fallback: +1 on the first plant slot, or -1 on the largest slot when the caps are full
                    first = next(s for s in slots if 'type' in s)
                    first['count'] += 1
                    if not fits():
                        first['count'] -= 1
                        first = max(slots, key=lambda x: x['count'])
                        first['count'] -= 1
                    notes[n].append('R7: distinct from %s: %s x%d (count tweak)' % (
                        '/'.join(x for x in mem if x != n), first.get('type') or first.get('item'), first['count']))

    # R7 second pass: same station and name pattern ("{variety} Schnapps"), same variety type and the same set of
    # input kinds (counts and filler ignored) -> one family too (apple juice x6 joins Juice, cherry pie joins Pie)
    def loose_key(n):
        t, si = template(n, out[n])
        if not t:
            return None
        sl = out[n]['slots']
        return (out[n]['station'], t.lower(), sl[si]['type'],
                tuple(sorted(set(s.get('type') or s['item'] for s in sl if s.get('item') not in FILLER))))
    units = {}
    in_fam = {}
    for mem, t in families:
        for m in mem:
            in_fam[m] = (tuple(mem), t)
    for n in sorted(out):
        k = loose_key(n)
        if k is None:
            continue
        u = in_fam.get(n, ((n,), template(n, out[n])[0]))
        units.setdefault(k, [])
        if u not in units[k]:
            units[k].append(u)
    absorbed, joined = set(), []
    for k in sorted(units):
        us = units[k]
        if len(us) < 2:
            continue
        mem = sorted(set(m for u in us for m in u[0]))
        absorbed |= set(mem)
        fam_t = max(us, key=lambda u: (len(u[0]), u[0]))[1]
        joined.append((mem, fam_t))
        for m in mem:
            notes[m].append('R7: joined by name pattern "%s"' % fam_t)
    families = [(mem, t) for mem, t in families if not set(mem) & absorbed] + joined

    # entries
    def fill_of(n, st):
        fv = data.j(n).get('foodValue')
        eff = data.effects(n)
        booze = st in BREWING or any(e.startswith('booze') for e in eff)
        why = None
        if fv is None:
            fv = 15 if booze else 10 if data.cat(n) == 'drink' or n in HONEY else 15
            why = 'R6: no foodValue -> %d' % fv
        elif fv < 5 or fv > 70:
            why = 'R6: fill %s clamped' % fv
            fv = 10 if fv < 0 else fv
        return max(5, min(70, fv)), why

    def onEat(effs, coffee=False):
        res = []
        heal = 0
        HEAL = {'honeyheal1': 50, 'honeyheal2': 80, 'honeyheal3': 100, 'honeyheal4': 115, 'honeyheal5': 125,
                'heal_tier0': 10, 'heal_tier1': 20, 'heal_tier2': 30, 'heal_tier3': 40, 'heal_tier4': 50,
                'heal_tier5': 60, 'medkitheal': 100, 'bottledwaterheal': 10, 'healingwater': 50,
                'heal_radien1': 125}
        for e in effs:
            if e in HEAL:
                heal = max(heal, max(5, min(25, round(HEAL[e] / 5))))
            elif e == 'heal_1':
                heal = 50
        if heal:
            res.append({'id': 'eat_heal', 'value': heal})
        if 'healingwater' in effs:
            res.append({'id': 'eat_cleanse', 'value': 1})
        en = [100 if e == 'energy_100' else int(e[len('percentenergyboost'):] or 25) for e in effs
              if e == 'energy_100' or e.startswith('percentenergyboost')]
        if en:
            res.append({'id': 'eat_energy', 'value': max(en)})
        mad = [int(e[len('madnessgain'):] or 1) for e in effs if re.fullmatch(r'madnessgain\d?', e)]
        if mad:
            res.append({'id': 'eat_madness', 'value': max(mad)})
        bz = [int(e[len('booze'):] or 1) for e in effs if re.fullmatch(r'booze\d?', e)]
        if bz:
            res.append({'id': 'eat_drunk', 'value': max(bz) + 1})   # strength in 30 s doses: booze (60 s) = 2
        cf = [int(e[len('strongcoffee'):] or 1) for e in effs if re.fullmatch(r'strongcoffee\d?|coffee', e)
              for e in [e.replace('coffee', 'strongcoffee') if e == 'coffee' else e]]
        if coffee and not cf:
            cf = [1]   # plain coffee drinks: the basic rush
        if cf:
            res.append({'id': 'eat_rush', 'value': 10 + 5 * max(cf)})   # percent: coffee 15 ... strongcoffee4 30
        if any(e in ('glow', 'ghostlyglow') for e in effs):
            res.append({'id': 'eat_glow', 'value': 120})
        if any(e in ('nude', 'iceblock') for e in effs):
            res.append({'id': 'eat_novelty', 'value': 30})
        return res

    GROSS = {'liquidpus', 'rottingfleshmaterial', 'rottenfood', 'sewage', 'greenslime', 'larva', 'fupest', 'poop',
             'bee_honey_drone', 'fleshstrand', 'fleshblock', 'liquidblood', 'brainyummy', 'liquidorganicsoup',
             'shoggothflesh'}
    EXOTIC = {'liquidaether', 'precursorfluid', 'precursorgrease', 'phasematter', 'liquidelderfluid', 'exoticmatter',
              'darkmatter', 'unstableparticles', 'liquidmetallichydrogen', 'liquidcrystal', 'liquiddarkwater',
              'liquidirradium', 'vialproto'}
    SEAFOOD = {'kelp', 'reefpod', 'coralcreep', 'whitespineshell', 'oceanite'}
    DAIRY = {'milk', 'liquidmilk', 'milkcarton', 'cheese', 'fubutter'}
    BAKED = r'bread|pie|cake|tart|cookie|donut|crumble|pancake|waffle|bun|pasty|quiche|pizza|roll|churro|panini|' \
            r'sandwich|dumpling|muffin|fritter|parcel|swirl'
    FRESH = r'salad|juice|salsa|smoothie|punch|shake'
    FROZEN = r'ice ?cream|snowcone|frozen|icy|slush'

    def flavours(n, rec, effs, st):
        sc = collections.Counter()
        types = [s['type'] for s in rec['slots'] if 'type' in s]
        items_ = set(s['item'] for s in rec['slots'] if 'item' in s) | set(
            s.get('_crop') for s in rec['slots'] if s.get('_crop'))
        name = data.name(n).lower()
        items_ |= set(i for i, _ in rec['src']['ins'])   # original inputs (chocolate, caramel...) for flavour
        if st in BREWING or any(re.fullmatch(r'booze\d?', e) for e in effs):
            sc['boozy'] += 5
        if st == 'coffee' or 'coffeebeans' in items_ or any(e.startswith('strongcoffee') for e in effs):
            sc['caffeinated'] += 4
        if 'cocoa' in items_ or 'chocolate' in items_:
            sc['caffeinated'] += 1
            sc['sweet'] += 1
        if 'meat' in types or 'fish' in types:
            sc['hearty'] += 2
        if types.count('starch') >= 2 or (types and types.count('starch') * 2 >= len(types) and
                                          data.cat(n) != 'drink' and st == 'kitchen'):
            sc['hearty'] += 1
        if ('meat' in types or 'fish' in types) and 'vegetable' in types:
            sc['savory'] += 2
        if re.search(FRESH, name) or (types and set(types) <= {'fruit', 'vegetable'} and st == 'kitchen'):
            sc['fresh'] += 2
        if re.search(BAKED, name):
            sc['baked'] += 2
        if 'spice' in types or any(e in ('burning', 'nova') for e in effs) or 'chili' in items_:
            sc['spicy'] += 2 + ('chili' in items_)
        if items_ & {'snowball', 'iceblock', 'snow', 'cryonicextract'} or re.search(FROZEN, name):
            sc['frozen'] += 2
        if 'sweetener' in types or items_ & {'caramel', 'chocolate'} or re.search(r'jam|candy|dessert|sweet', name):
            sc['sweet'] += 1 + (st == 'kitchen')
        if items_ & DAIRY:
            sc['dairy'] += 1 + bool(items_ & {'cheese', 'fubutter'})
        if any('honey' in i or 'comb' in i for i in items_):
            sc['honeyed'] += 2
        if 'fish' in types or items_ & SEAFOOD:
            sc['seafood'] += 2
        if 'fungus' in types:
            sc['fungal'] += 2
        if 'toxictop' in items_ or any(e in ('weakpoison', 'fupoisonresistance2', 'fupoisonresistance3')
                                       for e in effs) or 'liquidbioooze' in items_:
            sc['toxic'] += 2
        if items_ & GROSS or any(e.startswith('madnessgain') or e.startswith('insanity') for e in effs):
            sc['gross'] += 2
        if any(i.endswith(('ore', 'bar', 'rod')) for i in items_) or 'robot_food' in effs or \
                items_ & {'cobblestonematerial', 'lead', 'nailery'}:
            sc['mineral'] += 2
        if items_ & EXOTIC:
            sc['exotic'] += 2 + len(items_ & EXOTIC)
        order = ['boozy', 'caffeinated', 'exotic', 'spicy', 'frozen', 'gross', 'toxic', 'honeyed', 'seafood',
                 'fungal', 'mineral', 'savory', 'baked', 'hearty', 'fresh', 'dairy', 'sweet']
        fl = sorted((f for f in sc if sc[f] > 0), key=lambda f: (-sc[f], order.index(f)))
        return fl[:3] or (['fresh'] if data.cat(n) == 'drink' else ['hearty'])

    def entry(n, rec):
        st = rec['station']
        effs = data.effects(n)
        fill, fwhy = fill_of(n, st)
        if fwhy:
            notes[n].append(fwhy)
        cnt = rec['src']['count']
        if cnt > 5:
            nf = max(5, min(70, int(round(fill * cnt / 5.0))))
            notes[n].append('R9: output x%d->x5, fill %d->%d' % (cnt, fill, nf))
            fill, cnt = nf, 5
        rarity = (data.j(n).get('rarity') or 'common').lower()
        rot = data.j(n).get('rottingMultiplier')
        if rot is None:   # no explicit value: rots at 1.0 if it has the rotting aging script, else never (0)
            rot = 1.0 if '/scripts/items/rotting.lua' in (data.j(n).get('itemAgingScripts') or []) else 0
        fx = [e for e in effs if e not in SPECIAL_EFFECTS and not DIET_RE.match(e)]
        diet = [e for e in effs if DIET_RE.match(e)]
        dropped_fx = [e for e in effs if e in SPECIAL_EFFECTS]
        if dropped_fx:
            notes[n].append('R5: dropped specials ' + ', '.join(dropped_fx))
        return dict(name=data.name(n), icon=data.icon(n), station=st,
                    category='drink' if data.cat(n) == 'drink' else 'food',
                    inputs=[{k: v for k, v in s.items() if not k.startswith('_')} for s in rec['slots']],
                    outputCount=cnt, fill=fill, rottingMultiplier=rot,
                    flavours=flavours(n, rec, effs, st), fuEffects=fx, dietTags=diet, onEat=onEat(effs, st == 'coffee' or 'coffee' in [i for i, _ in rec['src']['ins']]),
                    rarity=rarity, originals=[n])

    final = {}
    fam_of = {}
    for mem, tmpl in families:
        for n in mem:
            fam_of[n] = (mem, tmpl)
    done = set()
    for n in sorted(out):
        if n in done:
            continue
        if n in fam_of:
            mem, tmpl = fam_of[n]
            es = [entry(m, out[m]) for m in mem]
            # representative: the most common input list among the members (then the first)
            ic = collections.Counter(json.dumps(x['inputs'], sort_keys=True) for x in es)
            rep_i = next(i for i, x in enumerate(es) if json.dumps(x['inputs'], sort_keys=True) == ic.most_common(1)[0][0])
            e = copy.deepcopy(es[rep_i])
            bare = re.sub(r'\s+', ' ', tmpl.replace('{variety}', '')).strip()
            e['name'] = FAMILY_NAME.get(bare, bare)
            e['variantName'] = tmpl
            _, e['variantSlot'] = template(mem[rep_i], out[mem[rep_i]])
            if e['variantSlot'] is None:
                e['variantSlot'] = 0
            e['fill'] = int(round(sorted(x['fill'] for x in es)[len(es) // 2]))
            rots = sorted(x['rottingMultiplier'] for x in es if x['rottingMultiplier'] is not None)
            e['rottingMultiplier'] = rots[len(rots) // 2] if rots else None
            fxc = collections.Counter(f for x in es for f in x['fuEffects'])
            e['fuEffects'] = sorted(fxc, key=lambda f: (-fxc[f], f))
            e['dietTags'] = sorted(set(f for x in es for f in x['dietTags']))
            fl = collections.Counter(f for x in es for f in x['flavours'])
            e['flavours'] = sorted(fl, key=lambda f: (-fl[f], f))[:3]
            oe = {}
            for x in es:
                for o in x['onEat']:
                    oe[o['id']] = max(oe.get(o['id'], 0), o['value'])
            e['onEat'] = [{'id': k, 'value': v} for k, v in sorted(oe.items())]
            e['rarity'] = collections.Counter(x['rarity'] for x in es).most_common(1)[0][0]
            e['icon'] = next((x['icon'] for x in es if x['icon']), None)
            e['originals'] = mem
            for m in mem:
                notes[m].append('R7: merged into "%s" (%d recipes)' % (e['name'], len(mem)))
            final[mem[0]] = e
            done |= set(mem)
        else:
            e = entry(n, out[n])
            tmpl, si = template(n, out[n])
            if tmpl:
                e['variantName'] = tmpl
                e['variantSlot'] = si
            final[n] = e
            done.add(n)

    # families sharing a display name (fruit jam / vegetable jam...): the largest keeps it, others are qualified
    byname = collections.defaultdict(list)
    for n, e in final.items():
        if len(e['originals']) > 1:
            byname[e['name']].append(n)
    for nm, ns in byname.items():
        for n in sorted(ns, key=lambda n: (-len(final[n]['originals']), n))[1:]:
            e = final[n]
            t = e['inputs'][e['variantSlot']].get('type', e['station'])
            e['name'] = '%s %s' % (t.capitalize(), nm)
            for m in e['originals']:
                notes[m].append('R7: family renamed "%s" (name clash)' % e['name'])

    # ids
    result = {}
    used = set()
    for n in sorted(final, key=lambda n: final[n]['name']):
        e = final[n]
        rid = 'cook_' + (slug(e['name']) if len(e['originals']) > 1 else slug(data.name(n)) or n)
        if rid in used:
            rid = 'cook_' + n
        used.add(rid)
        result[rid] = e

    # R3 tiers
    for rid, e in result.items():
        gated = [(tiers.get(s['item'], 1), s['item']) for s in e['inputs'] if 'item' in s]
        mt = max([t for t, _ in gated] + [1])
        e['minTier'] = mt
        e['gatedBy'] = [i for t, i in gated if t > 1 and t == mt]
        tot = sum(s['count'] for s in e['inputs'])
        e['complexity'] = round(len(e['inputs']) + tot / 4.0 + (mt if mt > 1 else 0) +
                                RARITY_SCORE.get(e['rarity'], 0), 2)
    ids = sorted(result, key=lambda r: (result[r]['complexity'], r))
    N = len(ids)
    for rank, rid in enumerate(ids):
        e = result[rid]
        e['preferredTier'] = max(e['minTier'], min(7, 1 + int(7 * rank / N)))
    cand = [r for r in ids if result[r]['minTier'] == 1]
    uni = set()
    # brewing stations: the simplest ~20% of each station's recipes are universal (so brews drop early too)
    for st in sorted(BREWING):
        mine = [r for r in ids if result[r]['station'] == st]
        k = int(math.ceil(0.20 * len(mine)))
        uni |= set([r for r in mine if r in cand][:k])
    nuni = int(round(0.30 * N))
    for r in cand:
        if len(uni) >= nuni:
            break
        if result[r]['station'] not in BREWING:
            uni.add(r)
    for rid in ids:
        e = result[rid]
        e['universal'] = rid in uni
        e['tierWindow'] = [1, 7] if e['universal'] else [max(e['minTier'], e['preferredTier'] - 2), 7]

    # generic always-known recipes (R9)
    generic = {}
    for n in GENERIC_RECIPES:
        r = outputs.get(n)
        if not r:
            continue
        generic['cook_generic_' + slug(data.name(n))] = dict(
            name=data.name(n), icon=data.icon(n), station='kitchen',
            category='drink' if data.cat(n) == 'drink' else 'food', generic=True, output=n,
            inputs=[{'item': i, 'count': k} for i, k in r['ins']], outputCount=r['count'], originals=[n])
    return result, generic, dropped, notes, tiers, families


KEY_ORDER = ['name', 'variantName', 'variantSlot', 'icon', 'station', 'category', 'generic', 'output', 'inputs',
             'outputCount', 'fill', 'rottingMultiplier', 'flavours', 'fuEffects', 'dietTags', 'onEat', 'tierWindow',
             'preferredTier', 'minTier', 'gatedBy', 'universal', 'complexity', 'rarity', 'originals']


def render_config(result, generic):
    lines = ['// GENERATED by tools/cook/gen_recipes.py. Do not edit by hand: change the generator and re-run.',
             '// Format: doc/cooking-overhaul/DESIGN.md section 5; report: doc/cooking-overhaul/recipes.md.',
             '// Extra keys: variantSlot (input index whose variety names a variantName), minTier/gatedBy (R3),',
             '// dietTags (FU diet effects of the original), rarity (original), generic/output (R9 always-known).',
             '{']
    allr = list(sorted(result.items())) + list(sorted(generic.items()))
    for idx, (rid, e) in enumerate(allr):
        od = {k: e[k] for k in KEY_ORDER if k in e and e[k] is not None}
        body = json.dumps(od, separators=(', ', ': '))
        lines.append('  %s: %s%s' % (json.dumps(rid), body, ',' if idx < len(allr) - 1 else ''))
    lines.append('}')
    return '\n'.join(lines) + '\n'


def fmt_inputs(ins):
    return ', '.join(('%s x%d' % (s.get('type') or s['item'], s['count'])) if 'type' in s
                     else ('`%s` x%d' % (s['item'], s['count'])) for s in ins)


def render_report(data, result, generic, dropped, notes, tiers, families, nsrc):
    L = ['# Cooking overhaul: generated recipe set', '',
         'Generated by `tools/cook/gen_recipes.py` (do not edit by hand). Data: `assets/cook/cook/recipes.config`.', '']
    per_tier = collections.Counter(e['preferredTier'] for e in result.values())
    per_min = collections.Counter(e['minTier'] for e in result.values())
    per_st = collections.Counter(e['station'] for e in result.values())
    nuni = sum(e['universal'] for e in result.values())
    merged = sum(len(m) for m, _ in families)
    L += ['## Summary', '',
          '| | count |', '|---|---|',
          '| source recipes (distinct outputs, campfire/shops/honey extractor excluded) | %d |' % nsrc,
          '| dropped (R8 jokes + pure intermediates) | %d |' % len(dropped),
          '| merged by R7 (recipes -> families) | %d -> %d |' % (merged, len(families)),
          '| final blueprint recipes | %d |' % len(result),
          '| universal (window [1,7]) | %d (%.0f%%) |' % (nuni, 100.0 * nuni / len(result)),
          '| generic always-known recipes (R9) | %d |' % len(generic), '',
          'Preferred tier: ' + ', '.join('T%d %d' % (t, per_tier[t]) for t in range(1, 8)) + '  ',
          'Min tier (gates): ' + ', '.join('T%d %d' % (t, per_min[t]) for t in range(1, 8)) + '  ',
          'Stations: ' + ', '.join('%s %d' % kv for kv in sorted(per_st.items())), '']
    L += ['## Rules as applied', '',
          '- **Squash**: every intermediate made by a source recipe is expanded recursively (fractional batches '
          'summed, then rounded up per base ingredient). Also squashed: malt/dark malt/wheat sprout (-> wheat = '
          'starch), popcorn, boiled pearlpeas, cooked alien meat, cooked lobster, frostburnt meat, eye piles, coffee, '
          'meat chunk (-> 2 meat), caramel (-> sugar), chocolate (-> cocoa). In kitchen recipes a fruit mash is just its fruit (water and barrel are brewing). '
          'Kept specific: ' + ', '.join(sorted(KEEP_GENERIC)) + ', all honey jars and combs.',
          '- **Types**: crops/trees/wild pickups from `disposition.json`; ' + MEAT_KIND_NOTE + '.',
          '- **R1**: over 8 slots: drop filler (water, CO2, darkwood), then merge repeated slots of one plant type, '
          'then drop the smallest specific input. '
          'Over 8 of one input or 24 total: scale all counts by one factor, rounded up.',
          '- **R2**: brewing intermediates squashed like the rest; each distinct tree fruit is one `fruit` slot; '
          'darkwood capped at 2.',
          '- **R3**: minTier = highest material tier among the inputs (table below). complexity = slots + items/4 + '
          'minTier (if > 1) + rarity (0-3). preferredTier = complexity rank mapped evenly to 1-7 (at least minTier). '
          'Universal = the 30% lowest-complexity recipes without gated inputs (window [1,7]); the rest get '
          '[max(minTier, pT-2), 7]. Each brewing station (fermenter, distillery, winepress, mashing tun) has its '
          'simplest ~20% ungated recipes universal; the rest of the 30% comes from the other stations.',
          '- **Stations**: malt/wort beers and ales -> mashing tun; pressed juices (only fruit/vegetable inputs) and '
          'coconut milk -> winepress; dual kitchen+coffee -> coffee; other dual kitchen recipes -> kitchen.',
          '- **R4**: recipes without a plant/meat/fish input get a thematic one (noted per row).',
          '- **R6**: fill = foodValue clamped to 5-70; missing: booze 15, drink 10, honey 10, other food 15; '
          'negative -> 10.',
          '- **R7**: recipes whose squashed inputs are identical are merged when their names share a crop pattern '
          '("{variety} Jam"); a recipe whose name equals the bare family name joins it. Other collisions stay '
          'separate with a hand-picked input or a thematic second ingredient by name class (creamy -> milk, dessert -> '
          'sweetener, savoury/meat -> spice, drink -> sweetener; never another recipe\'s inputs; +1 count only as '
          'fallback). Single recipes named after a typed crop also get a `variantName` '
          '(`variantSlot` = the input whose variety names it).',
          '- **R8**: dropped: ' + ', '.join(sorted(JOKES)) + '.',
          '- **R9**: seeds removed from inputs; output capped at 5 with fill scaled to keep the total; cheese, butter '
          'and bottled water are `generic: true` always-known recipes producing the plain item. Caramel and '
          'chocolate are plant-derived: squashed to sweetener (sugar/cocoa; cocoa merges into a sugar slot), no '
          'recipe of their own here (the items stay; C1 makes them at the campfire).',
          '- **tearnut** is a legume (the only former "nut" crop), so nut slots are legume slots.',
          '- **On-eat** (buffs.md 10): heal % = clamp(FU heal amount / 5, 5, 25), full heal (heal_1) 50; '
          'madness = FU valBonus points; drunk = booze level + 1 (30 s doses); rush % = 10 + 5 x coffee level; '
          'glow 120 s; novelty 30 s (units per doc/cooking-overhaul/runtime.md).',
          '- **rottingMultiplier**: the original item value; missing -> 1.0 if the item had the rotting aging script, '
          'else 0 (never rots). Families: median.',
          '- **Coffee**: coffee-station drinks and recipes with coffee get `eat_rush` (15% if no strongcoffee level).',
          '- **R7 second pass**: same station + same name pattern + same variety type + same set of input kinds '
          '(counts and filler ignored) also merge (Apple Juice x6 joins Juice, Cherry Pie joins Pie).',
          '- **fuEffects** = the original item effects minus FU diet tags (kept in `dietTags`) and non-buff specials '
          '(' + ', '.join(sorted(SPECIAL_EFFECTS)) + ').', '']
    L += ['## Material tiers (R3)', '',
          'Standard ores and bars: min threat level in FU `oredistributions` surface/depth/core layers (data). '
          'Others: hand table following FU progression. Anything not listed is T1.', '',
          '| item | tier | source |', '|---|---|---|']
    used = sorted(set(s['item'] for e in result.values() for s in e['inputs'] if 'item' in s))
    for i in used:
        t = tiers.get(i, 1)
        if t > 1:
            L.append('| `%s` | %d | %s |' % (i, t, 'manual' if i in MANUAL_TIER else 'oredistributions'))
    L += ['', '## Recipes', '',
          '| id | name | station | inputs | fill | tier window (pT) | univ | originals | changes |',
          '|---|---|---|---|---|---|---|---|---|']
    for rid in sorted(result):
        e = result[rid]
        nm = e['name'] + (' / ' + e['variantName'] if e.get('variantName') else '')
        ch = []
        byx = collections.OrderedDict()
        for o in e['originals']:
            for x in notes.get(o, []):
                if not x.startswith('R7: merged'):
                    byx.setdefault(x, []).append(o)
        for x, os_ in byx.items():
            multi = len(e['originals']) > 1 and len(os_) < len(e['originals'])
            ch.append(('/'.join(os_) + ': ' if multi else '') + x)
        if len(e['originals']) > 1:
            ch.insert(0, 'R7 merged %d' % len(e['originals']))
        L.append('| `%s` | %s | %s | %s | %d%s | [%d,%d] (%d) | %s | %s | %s |' % (
            rid, nm, e['station'], fmt_inputs(e['inputs']), e['fill'],
            (' x%d' % e['outputCount']) if e['outputCount'] > 1 else '', e['tierWindow'][0], e['tierWindow'][1],
            e['preferredTier'], 'yes' if e['universal'] else '', ', '.join(e['originals']),
            '; '.join(ch).replace('|', '/')))
    L += ['', '## Generic always-known recipes (R9)', '', '| id | output | inputs |', '|---|---|---|']
    for rid in sorted(generic):
        g = generic[rid]
        L.append('| `%s` | `%s` x%d | %s |' % (rid, g['output'], g['outputCount'], fmt_inputs(g['inputs'])))
    L += ['', '## Dropped', '', '| original | reason |', '|---|---|']
    for n in sorted(dropped):
        L.append('| `%s` | %s |' % (n, dropped[n]))
    return '\n'.join(L) + '\n'


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--cache')
    ap.add_argument('--check', action='store_true')
    a = ap.parse_args()
    if a.cache and os.path.exists(a.cache):
        files = pickle.load(open(a.cache, 'rb'))
    else:
        files = load_assets()
        if a.cache:
            pickle.dump(files, open(a.cache, 'wb'))
    data = Data(files)
    result, generic, dropped, notes, tiers, families = build(data)
    sigs = collections.defaultdict(list)
    for r, e in result.items():
        sigs[(e['station'], json.dumps(sorted(e['inputs'], key=lambda i: json.dumps(i, sort_keys=True)),
                                       sort_keys=True))].append(r)
    clash = [v for v in sigs.values() if len(v) > 1]
    if clash:
        sys.exit('R7: recipes with identical inputs: %s' % clash)
    bad = [r for r, e in result.items() if len(e['inputs']) > 8 or sum(i['count'] for i in e['inputs']) > 24 or
           max(i['count'] for i in e['inputs']) > 8]
    if bad:
        sys.exit('R1 caps exceeded: %s' % bad)
    missing = [r for r, e in list(result.items()) + list(generic.items()) if not e.get('icon')]
    if missing:
        print("WARNING no icon for: " + ", ".join(missing), file=sys.stderr)
    nsrc = len(set(e for r in result.values() for e in r['originals'])) + len(dropped) + len(generic)
    cfg = render_config(result, generic)
    rep = render_report(data, result, generic, dropped, notes, tiers, families, nsrc)
    if a.check:
        same = all(os.path.exists(p) and open(p).read() == s for p, s in ((OUT_CONFIG, cfg), (OUT_REPORT, rep)))
        sys.exit(0 if same else 1)
    os.makedirs(os.path.dirname(OUT_CONFIG), exist_ok=True)
    open(OUT_CONFIG, 'w').write(cfg)
    open(OUT_REPORT, 'w').write(rep)
    print('%d recipes (%d universal), %d generic, %d dropped, %d families' % (
        len(result), sum(e['universal'] for e in result.values()), len(generic), len(dropped), len(families)))


if __name__ == '__main__':
    main()
