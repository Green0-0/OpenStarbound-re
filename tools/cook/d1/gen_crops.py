#!/usr/bin/env python3
# Generates assets/cook/cook/crops.config (agent D1) from disposition.json and the merged vanilla+FU farmables.
import json, pickle, collections
OD = collections.OrderedDict
ROOT = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re'
OUT = ROOT + '/assets/cook/cook/crops.config'
disp = json.load(open(ROOT + '/doc/cooking-overhaul/disposition.json'))
pools, farm = pickle.load(open('/tmp/claude-1000/s/368780764203/scratchpad/audit/plants.pkl', 'rb'))
items = pickle.load(open('/tmp/claude-1000/s/368780764203/scratchpad/audit/items.pkl', 'rb'))
BUFFS = json.load(open(ROOT + '/assets/cook/cook/buffs.config'))['buffs']

TYPES = ['starch', 'fruit', 'vegetable', 'legume', 'spice', 'sweetener', 'brewing', 'fungus']  # 'nut' removed 2026-12-07: tearnut is a legume
EL = ['physical', 'fire', 'ice', 'electric', 'poison', 'shadow', 'cosmic', 'radioactive']
NUDGES = OD([
    ('starch', ['core_health', 'env_hunger', 'uti_appetite', 'sus_regen_ooc']),
    ('fruit', ['sus_regen', 'sus_regen_ooc', 'en_regen', 'en_max', 'sus_healbonus']),
    ('vegetable', ['core_defense'] + ['def_res_' + e for e in EL] + ['def_res_all']),
    ('legume', ['core_defense', 'def_knockback', 'def_stagger', 'def_contact']),
    ('spice', ['off_el_' + e for e in EL]),
    ('sweetener', ['en_max', 'en_regen', 'mob_speed']),
    ('brewing', ['off_atkspeed', 'off_chargespeed', 'en_max', 'en_regen']),
    ('fungus', ['def_dot', 'env_glow', 'sus_regen_still', 'env_nightvision']),
])
for v in NUDGES.values():
    for i in v:
        assert i in BUFFS, i

COLOR = {
    'wheat': '#e3c46a', 'rice': '#f2eee0', 'corn': '#f2d23a', 'potato': '#b8915a', 'currentcorn': '#5ad0f0', 'dunestalk': '#d8a85a',
    'banana': '#f5e04a', 'grapes': '#7a3a9a', 'kiwi': '#7ab03a', 'pineapple': '#e8c040', 'avesmingo': '#f0904a', 'pussplum': '#c8b84a',
    'neonmelon': '#5af07a', 'oculemon': '#f0e85a', 'kadavancactus': '#5aa060', 'solusberry': '#f08a2a', 'plasmango': '#e85ac8',
    'phasefruit': '#8a5af0', 'thornfruit': '#c84a6a', 'fusnowberry': '#d0f0ff', 'varanberry': '#a03a5a',
    'carrot': '#f0801a', 'tomato': '#e03a2a', 'automato': '#a0a8b0', 'beakseed': '#e8d0a0', 'feathercrown': '#e05a8a',
    'toxictop': '#9ae03a', 'wartweed': '#7a8a3a', 'dirturchin': '#8a6040', 'boneboo': '#f0e8d0', 'coralcreep': '#f07a6a',
    'reefpod': '#3ab0c0', 'diodia': '#c0f05a', 'boltbulb': '#f0f05a', 'eggshoot': '#e8e0c0', 'violiroot': '#8a3ac8',
    'leafshell': '#5a9a4a', 'whitespineshell': '#f0f0f0', 'pearlpea': '#d0e8c0', 'bolbohn': '#c09a5a',
    'chili': '#d82a1a', 'cinnamon': '#9a5a2a', 'avikanspices': '#c87a3a', 'mint': '#6ae0a0', 'sugar': '#f8f8f0', 'cocoa': '#6a3a20',
    'coffeebeans': '#5a3a20', 'hops': '#9ac85a', 'shroom': '#c84a3a',
    'redapple': '#d82a2a', 'cherry': '#b8102a', 'peach': '#f0a87a', 'pear': '#c8d85a', 'orange': '#f0901a', 'alienfruit': '#a05af0',
    'coconut': '#8a6040', 'tearnut': '#c8a07a', 'kelp': '#3a7a3a', 'cacti': '#5aa05a',
}

# Non-farmable world plants/objects that drop a crop (searched in the merged data; see data.md).
# Non-farmable world plants/objects that drop a crop: stems/foliage computed from dropConfig in the merged data
# (treedrops.json), objects found by breakDrop search (see data.md).
OTHER = json.load(open('/tmp/claude-1000/s/368780764203/scratchpad/d1/treedrops.json'))
OTHER.setdefault('shroom', {})['objects'] = ['redcap', 'redcap2', 'redcap3']
OTHER.setdefault('cacti', {})['objects'] = ['cactusy1', 'cactusy2']
# item name of the produce when it differs from the crop id
PRODUCE = {}

crops = OD()
def entry(crop, typ, source):
    objs = sorted({f[0] for f in farm if crop in f[4]}, key=lambda n: (n.startswith('wild'), n))
    by = sorted({x for f in farm if crop in f[4] for x in f[4]
                 if x != crop and x not in objs and x != 'plantfibre' and not x.endswith('seed')})
    e = OD()
    e['type'] = typ
    e['source'] = source
    e['produce'] = [PRODUCE.get(crop, crop)]
    e['seeds'] = objs
    o = OTHER.get(crop, {})
    e['objects'] = objs + o.get('objects', [])
    if o.get('stems') or o.get('foliage'):
        e['plants'] = OD([('stems', o.get('stems', [])), ('foliage', o.get('foliage', []))])
    e['baseGrowth'] = 1.0
    e['color'] = COLOR[crop]
    if by:
        e['byproducts'] = by
    it = items.get(PRODUCE.get(crop, crop))
    if it is None:
        raise SystemExit('missing item ' + crop)
    e['itemPath'] = it['path']
    crops[crop] = e

for typ, lst in disp['crops'].items():
    for c in lst:
        entry(c, typ, 'farm')
for typ, lst in disp['trees'].items():
    for c in lst:
        entry(c, 'legume' if typ == 'nut' else typ, 'tree')  # 'nut' merged into legume (tearnut)
for typ, lst in disp['wild'].items():
    for c in lst:
        entry(c, typ, 'wild')

# notes
crops['thornfruit']['notes'] = 'The farmable object thornplant is its own seed item (no separate seed).'
crops['shroom']['notes'] = 'Only mushroomseed is farmable; wild shrooms come from mushroom stalks and redcap objects.'
crops['whitespineshell']['notes'] = 'Farmable whitespine/wildwhitespine; "whitespine" (the plant item) is the seed.'
crops['coconut']['notes'] = 'coconut is a thrownitem (items/throwables/coconut.thrownitem), still a food ingredient by name.'
crops['carrot']['notes'] = 'snowman/fancysnowman objects also drop carrots; they are not plants and are not tagged.'
for c in ('solusberry', 'plasmango', 'violiroot'):
    crops[c]['notes'] = 'byproducts (ore/phase matter) are not crops and are never tagged.'

for c, e in crops.items():
    assert e['seeds'] or e['source'] != 'farm', c

doc = OD()
doc['//'] = ('cook crops (agent D1): every repurposed food plant -> type, source, produce, seeds and placed objects, '
             'tree/wild plant parts, colour hint. See doc/cooking-overhaul/data.md.')
doc['types'] = TYPES
doc['typeNames'] = OD([('starch', 'Starch'), ('fruit', 'Fruit'), ('vegetable', 'Vegetable'), ('legume', 'Legume'), ('spice', 'Spice'),
                       ('sweetener', 'Sweetener'), ('brewing', 'Brewing'), ('fungus', 'Fungus')])
doc['typeNudges'] = NUDGES
doc['typeNudgeWeight'] = 2.0
doc['crops'] = crops
seedmap = OD()
for c, e in crops.items():
    for s in e['objects']:
        seedmap[s] = c
    for part in ('stems', 'foliage'):
        for s in e.get('plants', {}).get(part, []):
            seedmap.setdefault(part + ':' + s, c)
doc['objectCrop'] = seedmap
json.dump(doc, open(OUT, 'w'), indent=2)
open(OUT, 'a').write('\n')
print(len(crops), 'crops')
