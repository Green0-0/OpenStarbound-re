# C1 generator: writes patch files into assets/cook. Run from /tmp/claude-1000/cook-c1.
import os, json, posixpath
from classify import *

OUT = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/cook'
WRITTEN = []

import sys
sys.path.insert(0, '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/testing')
from sbtest_py import sbjson
APPENDED = []
def write(path, data, suffix='.patch', append=False):
    full = OUT + path + suffix
    if os.path.exists(full):
        if not append: raise SystemExit('exists, refusing to overwrite: ' + full)
        text = open(full).read()
        cur = sbjson.parse_bytes(text.encode())[0]
        sets = data if (data and isinstance(data[0], list)) else [data]
        body = ',\n'.join('  ' + json.dumps(x) for x in sets)
        t = text.rstrip()
        assert t.endswith(']')
        if cur and isinstance(cur[0], dict):   # flat op list: wrap it as the first patch set
            t = '[\n' + t + ',\n  // cook (C1): standard food / blueprint cleanup\n' + body + '\n]\n'
        else:
            t = t[:-1].rstrip() + ',\n  // cook (C1): standard food / blueprint cleanup\n' + body + '\n]\n'
        sbjson.parse_bytes(t.encode())
        open(full, 'w').write(t)
        APPENDED.append(path + suffix)
        return
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, 'w') as f:
        if isinstance(data, str): f.write(data)
        else: f.write(json.dumps(data, indent=1) + '\n')
    WRITTEN.append(path + suffix)

def esc(k): return k.replace('~', '~0').replace('/', '~1')

def recipe_input_name(e): return e.get('item') or e.get('name') if isinstance(e, dict) else e[0]

REMOVED_GROUP = 'cook_removed'
recipe_ops = collections.defaultdict(list)   # path -> list of patch sets
recipe_notes = {}

# 1. neutralise
for r, why in neut:
    recipe_ops[r['path']].append([{'op': 'add', 'path': '/groups', 'value': [REMOVED_GROUP]}])
    recipe_notes[r['path']] = 'neutralised (%s)' % why

# 2. decor from removed food/drink -> pixels (plating table and boozekit bottles)
DECOR_STATIONS = {'platingtable', 'boozekit'}
for r in recs:
    if r['path'] in recipe_ops: continue
    if not set(r['groups']) & DECOR_STATIONS: continue
    raw = files[r['path']][1]
    ins = raw['input']
    bad = [e for e in ins if recipe_input_name(e) in REMOVED]
    if not bad: continue
    o = r['out']; cat = (J(o).get('category') or '').lower()
    if o == 'beerkeg':
        new = [e if recipe_input_name(e) not in REMOVED else {'item': 'bottle', 'count': 9} for e in ins]
        note = 'beer x9 -> bottle x9'
    else:
        price = J(o).get('price') or 0
        new = [e for e in ins if recipe_input_name(e) not in REMOVED] + [{'item': 'money', 'count': max(100, int(price))}]
        note = 'decor: food input -> %d pixels' % max(100, int(price))
    recipe_ops[r['path']].append([{'op': 'test', 'path': '/input', 'value': ins}, {'op': 'replace', 'path': '/input', 'value': new}])
    recipe_notes[r['path']] = note

# 3. non-food recipes that consumed removed foods: swap the input
SWAP = {
    '/recipes/crewcontracts/crewcontract_hobo.recipe': {'bread': ('toast', 1)},
    '/recipes/chemlab/compounds/schrodingerscat.recipe': {'tearnutbuttersandwich': ('tearnut', 3)},
    '/recipes/chemlab/compounds/schrodingerscat2.recipe': {'tearnutbuttersandwich': ('tearnut', 3)},
    '/recipes/madness/bizarrefiction.recipe': {'espresso': ('coffeebeans', 2)},
    '/recipes/madness/bizarreerotica.recipe': {'pitchblack': ('coffeebeans', 2)},
    '/recipes/madness/insaneramblings.recipe': {'americancoffee': ('coffeebeans', 4)},
    '/recipes/madness/impossibletheories.recipe': {'spirits': ('methanol', 1)},
    '/recipes/armory/armors/tier 8/dreamerhead.recipe': {'soulleafspritz': ('fusoulleafseed', 5)},
    '/recipes/armory/armors/tier 8/dreamerpants.recipe': {'soulleafspritz': ('fusoulleafseed', 5)},
    '/recipes/armory/armors/tier 8/dreamerchest.recipe': {'soulleafspritz': ('fusoulleafseed', 5)},
    '/recipes/armory/armors/tier 7/exosuitchestkhe.recipe': {'miracleambrosia': ('genesiberryseed', 5)},
    '/recipes/armory/armors/tier 7/exosuitheadkhe.recipe': {'miracleambrosia': ('genesiberryseed', 5)},
    '/recipes/armory/armors/tier 7/exosuitlegskhe.recipe': {'miracleambrosia': ('genesiberryseed', 5)},
    '/recipes/fu_shipcraftingtable/functional/fu_byosteleporterprecursor.recipe': {'pukacolaquantum': ('liquidelderfluid', 5)},
    '/recipes/starbooze/booze/sb_methanol.recipe': {'applejuice': ('redapple', 2)},
    '/recipes/starbooze/booze/wineglass.recipe': {'grapejuice': ('grapes', 2)},
    # campfire fixes (removed intermediates -> raw crops)
    '/recipes/campfire/potatogrids.recipe': {'mashedpotato': ('potato', 2)},
    '/recipes/campfire/toast.recipe': {'bread': ('wheat', 1)},
    '/recipes/okeatoaster/fu_toast.recipe': {'bread': ('wheat', 1)},
}
for path, m in SWAP.items():
    raw = files[path][1]; ins = raw['input']; ops = []
    for i, e in enumerate(ins):
        n = recipe_input_name(e)
        if n in m:
            cnt = e.get('count', 1) if isinstance(e, dict) else (e[1] if len(e) > 1 else 1)
            item, per = m[n]
            # counts scale with the old count for armour (N spritz -> 5N seeds); 1:1 for the rest
            newc = per * cnt if n in ('soulleafspritz', 'miracleambrosia') else per
            ops.append({'op': 'test', 'path': '/input/%d' % i, 'value': e})
            ops.append({'op': 'replace', 'path': '/input/%d' % i, 'value': {'item': item, 'count': newc}})
    assert ops, path
    recipe_ops[path].append(ops)
    recipe_notes[path] = 'input swapped: ' + ', '.join('%s -> %s' % (k, v[0]) for k, v in m.items())

# 4. group additions: keep generic kitchen recipes craftable at campfire-tier stations (kitchens open the cook pane)
ADD_GROUP = {
    'campfire': ['/recipes/cookingtable1/sides/cheese.recipe', '/recipes/cooking/sides/fubutter.recipe',
                 '/recipes/cookingtable1/desserts/chocolate.recipe', '/recipes/starbooze/booze/caramel.recipe',
                 '/recipes/cooking/sides/meatchunk.recipe',
                 '/recipes/cooking/mains/petfood1.recipe', '/recipes/cooking/mains/petfood2.recipe',
                 '/recipes/cooking/mains/petfood3.recipe', '/recipes/cooking/mains/petfood4.recipe',
                 '/recipes/narcotics/driedradleaf.recipe', '/recipes/narcotics/aethercreep.recipe',
                 '/recipes/narcotics/driedfayshroom.recipe', '/recipes/narcotics/fu_driedghostmushroom.recipe'],
    'boozekit': ['/recipes/starbooze/booze/sb_methanol.recipe', '/recipes/starbooze/booze/sb_methanol2.recipe',
                 '/recipes/starbooze/booze/wineglass.recipe'],
}
for g, paths in ADD_GROUP.items():
    for p in paths:
        assert p in files and p not in [r['path'] for r, _ in neut], p
        recipe_ops[p].append([{'op': 'add', 'path': '/groups/-', 'value': g}])
        recipe_notes[p] = (recipe_notes.get(p, '') + '; ' if p in recipe_notes else '') + 'group +' + g

# 5. cooking collection: campfire / generic foods, completed by crafting their recipes
STANDARD_COOKED = sorted((set(D['campfire_kept']) - EXTRA) | {'fu_toast', 'toastburnt', 'frostburntmeat', 'slushpaste',
                                                              'cheese', 'fubutter', 'chocolate'})
COLLECTION = STANDARD_COOKED + ['caramel']
for r in recs:
    if r['out'] in COLLECTION and r['path'] not in [x['path'] for x, _ in neut]:
        if set(r['groups']) & {'campfire', 'okeatoaster', 'plain', 'craftingfood'} and 'platingtable' not in r['groups']:
            raw = files[r['path']][1]
            if raw.get('collectables', {}).get('cooking') != r['out']:
                recipe_ops[r['path']].append([{'op': 'add', 'path': '/collectables', 'value': {'cooking': r['out']}}])
                recipe_notes[r['path']] = (recipe_notes.get(r['path'], '') + '; ' if r['path'] in recipe_notes else '') + 'collectable'

for p, sets in sorted(recipe_ops.items()):
    write(p, sets[0] if len(sets) == 1 and sets[0][0]['op'] != 'test' else sets)

coll = {}
for i, n in enumerate(COLLECTION):
    coll[n] = {'order': i + 1, 'item': n}
write('/collections/cooking.collection', [
    {'op': 'replace', 'path': '/title', 'value': 'Campfire Cooking'},
    {'op': 'replace', 'path': '/collectables', 'value': coll}])

# 6. standard food items
DIET = {'bacon_pancakes_meal', 'cake_meal', 'cheese_sandwhich', 'cheeseburger_meal', 'dairy_dessert', 'dairy_food', 'egg_food',
        'fish_food', 'fish_fruit_meal', 'fish_plant_dairy_meal', 'fish_plant_meal', 'fishinabone_meal', 'frenchtoast_meal',
        'fruit_cake_meal', 'fruit_dairy_dessert', 'fruit_dairy_meal', 'fruit_dessert', 'fruit_food', 'fruit_pancakes_meal',
        'herb_dessert', 'herb_robo_meal', 'meat_cooked', 'meat_plant', 'meat_plant_cake_meal', 'meat_plant_dairy_dessert',
        'meat_plant_dairy_meal', 'meat_plant_fruit_meal', 'meat_raw', 'meatc_fruit_dairy_meal', 'meatc_fruit_meal',
        'meatc_plant_meal', 'meatr_dairy_dessert', 'pearlpea_pancakes_meal', 'plant_dairy_dessert', 'plant_dairy_meal',
        'plant_dessert', 'plant_food', 'robot_food', 'rock_rad_food', 'sugar_food'}
FLAVOUR = {'burning', 'weakpoison'}   # short negative on-eat effects of raw crops, kept (they weaken, never buff)
WEAKEN = [{'id': 'core_damage', 'value': -15}, {'id': 'core_defense', 'value': -15}]
BUILDFOOD = '/items/buildscripts/cook/buildfood.lua'

def effname(e): return e if isinstance(e, str) else e.get('effect')

def filter_effects(effs, keep):
    out = []
    for opt in effs:
        out.append([e for e in opt if effname(e) in keep])
    return out

def strip_list(l, bad): return [x for x in l if x not in bad]

item_notes = {}
def standard_patch(n, raw):
    v = items[n]; j = v['j']; sets = []
    fv = j['foodValue']
    fill = int(round(fv)) if not raw else max(5, min(10, int(round(fv))))
    icon = j.get('inventoryIcon')
    if isinstance(icon, str) and not icon.startswith('/'): icon = posixpath.dirname(v['path']) + '/' + icon
    cf = {'recipe': 'standard', 'standard': True, 'name': j.get('shortdescription', n), 'icon': icon, 'directives': '',
          'tier': 0, 'fill': fill, 'effectiveness': 1.0, 'buffs': WEAKEN, 'latents': [], 'dropped': [], 'onEat': [],
          'color': '#7e8a6a' if raw else '#8f7556'}
    if j.get('itemAgingScripts') and j.get('rottingMultiplier') is not None: cf['rottingMultiplier'] = j['rottingMultiplier']
    sets.append([{'op': 'test', 'path': '/foodValue'}, {'op': 'remove', 'path': '/foodValue'}])
    sets.append([{'op': 'add', 'path': '/cookFood', 'value': cf}])
    note = ['fill %d' % fill]
    if j.get('effects') is not None:
        ne = filter_effects(j['effects'], DIET | (FLAVOUR if raw else set()))
        if ne != j['effects']:
            sets.append([{'op': 'test', 'path': '/effects', 'value': j['effects']}, {'op': 'replace', 'path': '/effects', 'value': ne}])
            gone = sorted({effname(e) for o in j['effects'] for e in o} - {effname(e) for o in ne for e in o})
            note.append('effects stripped: ' + ', '.join(gone))
    be = j.get('blockingEffects')
    if be and 'wellfed' in be:
        nb = strip_list(be, {'wellfed'})
        sets.append([{'op': 'test', 'path': '/blockingEffects', 'value': be}, {'op': 'replace', 'path': '/blockingEffects', 'value': nb}])
    lb = j.get('learnBlueprintsOnPickup')
    if lb and set(lb) & REMOVED:
        sets.append([{'op': 'test', 'path': '/learnBlueprintsOnPickup', 'value': lb},
                     {'op': 'replace', 'path': '/learnBlueprintsOnPickup', 'value': strip_list(lb, REMOVED)}])
        note.append('learnBlueprintsOnPickup stripped')
    if not raw:
        old = j.get('builder')
        sets.append([{'op': 'add', 'path': '/builder', 'value': BUILDFOOD}])
        if old and old != '/items/buildscripts/buildfood.lua':
            sets.append([{'op': 'add', 'path': '/cookBaseBuilder', 'value': old}])
        elif old:
            sets.append([{'op': 'add', 'path': '/cookBaseBuilder', 'value': old}])
    item_notes[v['path']] = ('raw crop: ' if raw else 'standard food: ') + '; '.join(note)
    return sets

ANIMAL = ['egg', 'milk']
MEAT = sorted(D['meat'])
for n in STANDARD_COOKED + ANIMAL:
    if 'foodValue' not in J(n): continue
    write(items[n]['path'], standard_patch(n, False), append=True)
for n in sorted(CROPS) + MEAT:
    if 'foodValue' not in J(n): continue
    write(items[n]['path'], standard_patch(n, True), append=True)

# 7. learnBlueprintsOnPickup elsewhere (non-standard-food items)
done = {items[n]['path'] for n in STANDARD_COOKED + ANIMAL + sorted(CROPS) + MEAT if 'foodValue' in J(n)}
SHARED = {'/items/generic/meat/rawbacon.consumable', '/items/generic/meat/rawfish.consumable',
          '/items/generic/meat/meatchunk.consumable', '/items/throwables/coconut.thrownitem'}
for n, v in sorted(items.items()):
    lb = v['j'].get('learnBlueprintsOnPickup')
    if not lb or not (set(lb) & REMOVED) or v['path'] in done: continue
    write(v['path'], [[{'op': 'test', 'path': '/learnBlueprintsOnPickup', 'value': lb},
                       {'op': 'replace', 'path': '/learnBlueprintsOnPickup', 'value': strip_list(lb, REMOVED)}]], append=True)
    item_notes[v['path']] = 'learnBlueprintsOnPickup stripped: ' + ', '.join(sorted(set(lb) & REMOVED))

json.dump({'written': WRITTEN, 'appended': APPENDED, 'recipes': recipe_notes, 'items': item_notes, 'removed': sorted(REMOVED)},
          open('/tmp/claude-1000/cook-c1/gen_out.json', 'w'), indent=1)
print(len(WRITTEN), 'files')
