#!/usr/bin/env python3
"""C2 (cooking overhaul): quests, quest generation, treasure, merchants and shops.

Generates the .patch files under assets/cook/ listed in doc/cooking-overhaul/content.md (section C2).
Reads the unpacked vanilla and FU caches (../.cache/unpacked-vanilla, ../.cache/unpacked-fu) and builds,
for every target file, both the vanilla-only view and the merged vanilla+FU view (FU .patch applied), so
every patch works in both profiles:

* list edits use OpenStarbound's value-based ops ("search"): remove/replace the first element matching
  the search value, a no-op when nothing matches;
* every group of ops is wrapped in its own sub-array behind a "test" that the parent path exists, so a
  path missing in one profile only skips that group (debug log), never errors.

Run:  python3 tools/cook/gen_c2_content.py   (idempotent; rewrites only its own files)
"""
import copy, json, os, sys, zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'testing'))
from sbtest_py import sbjson  # noqa: E402

VAN = os.path.abspath(os.path.join(ROOT, '..', '.cache', 'unpacked-vanilla'))
FU = os.path.abspath(os.path.join(ROOT, '..', '.cache', 'unpacked-fu'))
OUT = os.path.join(ROOT, 'assets', 'cook')
DISPO = os.path.join(ROOT, 'doc', 'cooking-overhaul', 'disposition.json')

WRITTEN = []

# --------------------------------------------------------------------------------------------
# loading

def parse(path):
    with open(path, 'rb') as f:
        return sbjson.parse_bytes(f.read())[0]

def ptr(path):
    if path in ('', '/'):
        return []
    return [p.replace('~1', '/').replace('~0', '~') for p in path.split('/')[1:]]

def _get(doc, parts):
    for p in parts:
        doc = doc[int(p)] if isinstance(doc, list) else doc[p]
    return doc

def _op(doc, op):
    o = op['op']; parts = ptr(op['path'])
    if o == 'test':
        try:
            v = _get(doc, parts); ok = ('value' not in op) or v == op['value']
        except Exception:
            ok = False
        if op.get('inverse'):
            ok = not ok
        if not ok:
            raise KeyError('test')
        return doc
    if o in ('add', 'replace'):
        val = copy.deepcopy(op['value'])
        if not parts:
            return val
        parent = _get(doc, parts[:-1]); k = parts[-1]
        if isinstance(parent, list):
            if k == '-': parent.append(val)
            elif o == 'add': parent.insert(int(k), val)
            else: parent[int(k)] = val
        else:
            parent[k] = val
        return doc
    if o == 'remove':
        parent = _get(doc, parts[:-1]); k = parts[-1]
        if isinstance(parent, list): del parent[int(k)]
        else: del parent[k]
        return doc
    return doc

def apply_patch(doc, patch):
    if isinstance(patch, list) and patch and isinstance(patch[0], list):
        for ps in patch:
            doc = apply_patch(doc, ps)
        return doc
    trial = copy.deepcopy(doc)
    try:
        for op in patch:
            trial = _op(trial, op)
        return trial
    except Exception:
        return doc

def views(asset):
    """-> (vanilla_only or None, merged or None)"""
    rel = asset.lstrip('/')
    van = parse(os.path.join(VAN, rel)) if os.path.exists(os.path.join(VAN, rel)) else None
    merged = copy.deepcopy(van)
    if os.path.exists(os.path.join(FU, rel)):
        merged = parse(os.path.join(FU, rel))
    if merged is not None and os.path.exists(os.path.join(FU, rel + '.patch')):
        merged = apply_patch(merged, parse(os.path.join(FU, rel + '.patch')))
    return van, merged

def esc(k):
    return str(k).replace('~', '~0').replace('/', '~1')

def write_patch(asset, groups, note=None):
    """groups: list of op lists; each becomes a guarded sub-array."""
    groups = [g for g in groups if g]
    if not groups:
        return
    path = os.path.join(OUT, asset.lstrip('/') + '.patch')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    lines = []
    for g in groups:
        lines.append('  ' + json.dumps(g, ensure_ascii=False))
    with open(path, 'w') as f:
        f.write('[\n' + ',\n'.join(lines) + '\n]\n')
    WRITTEN.append((asset + '.patch', note or ''))

def guarded(parent, ops):
    """[test parent exists, ops...] or [] when there are no ops"""
    return [{'op': 'test', 'path': parent}] + ops if ops else []

def dedupe(ops):
    seen, out = set(), []
    for o in ops:
        s = json.dumps(o, sort_keys=True)
        if s in seen and o['op'] != 'remove' and 'search' not in o:
            continue
        seen.add(s); out.append(o)
    return out

# --------------------------------------------------------------------------------------------
# what is removed, what replaces it

dispo = json.load(open(DISPO))
NOT_FOOD = {  # outputs of the FU food shops that are not food at all
    'ancientmonument', 'ancientmonument2', 'ancientserpentstatue', 'cafemug', 'conquerorchest', 'conquerorhead',
    'conquerorlegs', 'darkcapeback', 'darkchest', 'darkhead', 'darklegs', 'darkmatter', 'duncette', 'fu_lootbox',
    'fumementomori', 'fuwitchhat', 'gyrostabilizer', 'liquidpus', 'matterconverter', 'oonfortaglobule',
    'precursorgel', 'shadowmarker', 'shadowshrine', 'shadowshrine2', 'shadowshrine3', 'shadowspikeblock',
    'shadowwallblock', 'shoategg', 'spookybed', 'starbuckshuman', 'stationtransponder', 'togocoffee', 'witchwand',
    'unstableparticles'}
GENERIC_KEPT = {'caramel', 'chocolate', 'bottledwater'}  # rebalance R9 generic ingredients / plain water

def harvested_plants():
    """Removed-list items that are farmable harvests (FU shadow-store plants): crops, not dishes (C3's)."""
    _, m = views('/treasure/cropharvest.treasurepools')
    out = set()
    def walk(j):
        if isinstance(j, dict):
            for v in j.values(): walk(v)
        elif isinstance(j, list):
            for v in j: walk(v)
        elif isinstance(j, str): out.add(j)
    walk(m)
    return out

REMOVED = set(dispo['removed_cooked_foods']) - NOT_FOOD - GENERIC_KEPT
REMOVED -= harvested_plants()

CAMPFIRE_VEG = ['bakedpotato', 'roastedcarrot', 'cookedtomato', 'boiledrice', 'roastedmushrooms', 'popcorn',
                'boiledpearlpeas', 'toast']
CAMPFIRE_MEAT = ['cookedalienmeat', 'cookedbacon', 'cookedham', 'cookedpoultry', 'cookedribmeat']
GROSS = ('orphan', 'eyeball', 'severed', 'babyhead', 'brain', 'fetus', 'skin', 'flesh', 'greg', 'bowel', 'blam')
FISH = ('fish', 'sushi', 'seafood', 'ocean', 'reef', 'lobster', 'crab', 'shrimp', 'brine', 'eel', 'tuna', 'clam',
        'garflipp', 'sashimi', 'kelp', 'coral')
MEAT = ('meat', 'ham', 'bacon', 'rib', 'burger', 'sausage', 'steak', 'chicken', 'poultry', 'tentacle', 'jerky',
        'horkul', 'kebab', 'hotdog', 'pasty', 'meatpie', 'roastdinner', 'quichelorraine', 'pizza', 'chick')
DRINK = ('juice', 'shake', 'punch', 'cola', 'soda', 'ade', 'coffee', 'mocha', 'latte', 'flatwhite', 'espresso',
         'wine', 'beer', 'ale', 'lager', 'rum', 'mead', 'whiskey', 'vodka', 'brandy', 'schnapps', 'spirit',
         'cider', 'milk', 'smoothie', 'nog', 'cyanider', 'kahla', 'lambic', 'stout', 'champagne', 'vintage',
         'drink', 'kilvrat', 'tea', 'cocoa', 'pinacolada', 'ambrosia', 'spritz', 'perry', 'poire', 'weyene', 'pozest')

def pick(lst, name):
    return lst[zlib.crc32(name.encode()) % len(lst)]

def substitute(name):
    n = name.lower()
    if any(k in n for k in GROSS): return 'alienmeat'
    if any(k in n for k in FISH): return 'cookedfish'
    if any(k in n for k in DRINK): return 'bottledwater'
    if any(k in n for k in MEAT): return pick(CAMPFIRE_MEAT, name)
    return pick(CAMPFIRE_VEG, name)

def item_name(it):
    if isinstance(it, str): return it
    if isinstance(it, list) and it and isinstance(it[0], str): return it[0]
    if isinstance(it, dict): return it.get('name') or it.get('item')
    return None

def with_name(it, new):
    if isinstance(it, str): return new
    if isinstance(it, list): return [new] + list(it[1:])
    it = dict(it); it['name'] = new; return it

# --------------------------------------------------------------------------------------------
# treasure

TREASURE_OVERRIDES = {
    ('elduuhealingItem', 'kahla'): 'bandage',
    ('garflippTreasure', 'garflipp'): 'rawfish',
    ('horkulbeasthuntTreasure', 'horkulsausage'): 'rawham',
    ('vendingtreasure', 'cannedfood'): 'popcorn',
}
# fills of four canned foods in the ship lockers: one becomes a recipe, three standard foods
STARTER_FILLS = ['cook_recipe', 'bakedpotato', 'roastedcarrot', 'cookedfish']
REWRITTEN_POOLS = {'extrafood'}

TREASURE_FILES = ['biome', 'elduucommon', 'extradungeons', 'fftreasure', 'fuquesttreasure', 'futenantloot',
                  'futreasurepools', 'hunting', 'madness', 'microdungeons', 'nightarstart', 'shiplocker',
                  'smashable', 'tenantgifts', 'questrewards', 'common']

# cook_recipe share of one roll, per pool (all levels)
RECIPE_SHARE = {
    'common': {'basicTreasure': 0.015, 'valuableTreasure': 0.04},
    'fftreasure': {p: 0.015 for p in ['ffbasicTreasure', 'ffatropusTreasure', 'ffbeechestLoot', 'ffchemTreasure',
                                      'ffelderTreasure', 'ffmetallicChest', 'ffmetallicbigChest', 'ffprimevalTreasure',
                                      'ffrainforestTreasure', 'ffshadowTreasure', 'ffwastelandChest']},
    'tenantgifts': {'villagerGift': 0.03, 'merchantGift': 0.03},
    'futenantloot': {'futenantLoot': 0.03},
}
QUEST_REWARD_RECIPES = {  # questrewards: weight added to each tier's single roll, and the count given
    'lowValueQuestRewards': (0.5, 1), 'mediumValueQuestRewards': (0.5, 1), 'highValueQuestRewards': (0.5, 2)}

EXTRAFOOD_LEVELS = [0, 1, 2, 3, 4, 5]
EXTRAFOOD_ENTRIES = ([{'weight': 1.0, 'item': n} for n in CAMPFIRE_VEG + CAMPFIRE_MEAT + ['cookedfish']]
                     + [{'weight': 0.5, 'item': 'cook_recipe'}])

def treasure_ops(view, fname):
    groups = {}
    if not isinstance(view, dict): return groups
    for pool, levels in view.items():
        if pool in REWRITTEN_POOLS or not isinstance(levels, list): continue
        for li, lvl in enumerate(levels):
            if not (isinstance(lvl, list) and len(lvl) > 1 and isinstance(lvl[1], dict)): continue
            for key in ('pool', 'fill'):
                entries = lvl[1].get(key)
                if not isinstance(entries, list): continue
                parent = '/%s/%d/1/%s' % (esc(pool), li, key)
                starter_i = 0
                for e in entries:
                    if not isinstance(e, dict) or 'item' not in e: continue
                    n = item_name(e['item'])
                    if n not in REMOVED: continue
                    if 'StarterTreasure' in pool or pool == 'starterTreasure':
                        new = STARTER_FILLS[starter_i % len(STARTER_FILLS)]; starter_i += 1
                    else:
                        new = TREASURE_OVERRIDES.get((pool, n)) or substitute(n)
                    ne = dict(e); ne['item'] = with_name(e['item'], new)
                    groups.setdefault(parent, []).append({'op': 'replace', 'path': parent, 'search': e, 'value': ne})
    return groups

def recipe_weight(entries, share):
    tot = sum(float(e.get('weight', 0)) for e in entries if isinstance(e, dict))
    return round(share * tot / (1 - share), 5)

def gen_treasure():
    for f in TREASURE_FILES:
        asset = '/treasure/%s.treasurepools' % f
        van, merged = views(asset)
        groups = {}
        for v in (merged, van):
            for parent, ops in treasure_ops(v, f).items():
                groups.setdefault(parent, []).extend(ops)
        out = [guarded(p, dedupe(ops)) for p, ops in groups.items()]
        if f == 'extradungeons':
            out.append([{'op': 'test', 'path': '/extrafood'},
                        {'op': 'replace', 'path': '/extrafood',
                         'value': [[lv, {'pool': EXTRAFOOD_ENTRIES}] for lv in EXTRAFOOD_LEVELS]}])
        for pool, share in RECIPE_SHARE.get(f, {}).items():
            for li, lvl in enumerate(merged.get(pool, [])):
                entries = lvl[1].get('pool', [])
                parent = '/%s/%d/1/pool' % (pool, li)
                out.append([{'op': 'test', 'path': parent},
                            {'op': 'add', 'path': parent + '/-',
                             'value': {'weight': recipe_weight(entries, share), 'item': 'cook_recipe'}}])
        if f == 'questrewards':
            for pool, (w, cnt) in QUEST_REWARD_RECIPES.items():
                for li, _ in enumerate(merged.get(pool, [])):
                    parent = '/%s/%d/1/pool' % (pool, li)
                    out.append([{'op': 'test', 'path': parent},
                                {'op': 'add', 'path': parent + '/-',
                                 # cook_recipe has maxStack 1, so a count > 1 would be clamped to one card:
                                 # pairs come from the fill pool cookRecipePair (assets/cook/treasure/cook.treasurepools)
                                 'value': {'weight': w, 'pool': 'cookRecipePair'} if cnt > 1
                                 else {'weight': w, 'item': 'cook_recipe'}}])
        write_patch(asset, out)
    path = os.path.join(OUT, 'treasure', 'cook.treasurepools')
    with open(path, 'w') as f:
        f.write(json.dumps({'cookRecipePair': [[0, {'fill': [{'item': 'cook_recipe'}, {'item': 'cook_recipe'}]}]]},
                           indent=2) + '\n')
    WRITTEN.append(('/treasure/cook.treasurepools', 'new pool'))

# --------------------------------------------------------------------------------------------
# merchants, vending, shops

RECIPE_STOCK = {'item': {'name': 'cook_recipe'}, 'rarity': 0.5, 'price': 400}
MERCHANT_ADD = {  # pool -> {level index or 'all': [entries]}
    'chefmerchant': {'all': [dict(RECIPE_STOCK, rarity=0.7)],
                     0: [{'item': {'name': n}} for n in ['bakedpotato', 'roastedcarrot', 'cookedtomato', 'boiledrice',
                                                          'roastedmushrooms', 'cookedfish', 'cookedalienmeat']]},
    'bartendermerchant': {'all': [RECIPE_STOCK, {'item': {'name': 'bottledwater'}}]},
    'barkeep': {'all': [RECIPE_STOCK]},
    'barista': {'all': [RECIPE_STOCK, {'item': {'name': 'coffeebeans'}, 'rarity': 0.5}]},
    'parlorvendor': {'all': [RECIPE_STOCK]},
    'itamae': {'all': [RECIPE_STOCK, {'item': {'name': 'cookedfish'}}]},
    'foolcook': {'all': [RECIPE_STOCK, {'item': {'name': 'popcorn'}}]},
    'elduukharpub': {'all': [RECIPE_STOCK]},
    'shroommerchant': {1: [{'item': {'name': 'roastedmushrooms'}}, {'item': {'name': 'shroom'}}]},
    'foodgoodsmerchant': {'all': [{'item': {'name': 'bakedpotato'}}, {'item': {'name': 'toast'}}]},
}
FALLBACK_STOCK = [{'item': {'name': n}} for n in ['bakedpotato', 'roastedcarrot', 'popcorn']]

def gen_merchantpools():
    asset = '/npcs/merchantpools.config'
    van, merged = views(asset)
    groups = {}
    for v in (merged, van):
        for pool, levels in v.items():
            if not isinstance(levels, list): continue
            for li, lvl in enumerate(levels):
                parent = '/%s/%d/1' % (esc(pool), li)
                for e in lvl[1]:
                    n = item_name(e.get('item')) if isinstance(e, dict) else None
                    if n in REMOVED:
                        groups.setdefault(parent, []).append(
                            {'op': 'remove', 'path': parent, 'search': {'item': {'name': n}}})
    out = []
    for parent, ops in groups.items():
        # count per name: the max over both views, so each occurrence is removed once
        cnt = {}
        for o in ops:
            cnt.setdefault(o['search']['item']['name'], []).append(o)
        need = {}
        for v in (merged, van):
            pool, li = ptr(parent)[0], int(ptr(parent)[1])
            try: lst = v[pool][li][1]
            except Exception: continue
            c = {}
            for e in lst:
                n = item_name(e.get('item'))
                if n in REMOVED: c[n] = c.get(n, 0) + 1
            for n, k in c.items(): need[n] = max(need.get(n, 0), k)
        flat = []
        for n, k in sorted(need.items()):
            flat += [{'op': 'remove', 'path': parent, 'search': {'item': {'name': n}}}] * k
        out.append(guarded(parent, flat))
    for pool, adds in MERCHANT_ADD.items():
        for li, lvl in enumerate(merged.get(pool, [])):
            entries = list(adds.get('all', [])) + list(adds.get(li, []))
            parent = '/%s/%d/1' % (pool, li)
            out.append(guarded(parent, [{'op': 'add', 'path': parent + '/-', 'value': e} for e in entries]))
    # any level left empty gets standard food
    for pool, levels in merged.items():
        if not isinstance(levels, list): continue
        for li, lvl in enumerate(levels):
            left = [e for e in lvl[1] if item_name(e.get('item')) not in REMOVED]
            if not left and pool not in MERCHANT_ADD:
                parent = '/%s/%d/1' % (pool, li)
                out.append(guarded(parent, [{'op': 'add', 'path': parent + '/-', 'value': e} for e in FALLBACK_STOCK]))
    write_patch(asset, out)

VENDING_ADD = {
    '/objects/generic/labfurniture/vendingmachine/labvendingmachine.object': ['popcorn'],
    '/objects/human/vendingmachine/vendingmachine.object': ['popcorn', 'chocolate'],
    '/objects/protectorate/objects/protectoratelobbyvending/protectoratelobbyvending.object': ['chocolate'],
    '/objects/space/stationvendingmachine/stationvendingmachine.object': ['chocolate'],
    '/objects/hylotl/hylotldrinks/hylotldrinks.object': [],
    '/objects/peacekeeper/peacekeepervendingmachine/peacekeepervendingmachine.object': ['popcorn', 'chocolate', 'toast'],
    '/objects/themed/corsair/corsairsshelf/corsairsshelf.object': ['bottledwater'],
    '/objects/outpost/infinityexpress/infinityexpress.object': [],
}

def interact_items_ops(asset, parent):
    van, merged = views(asset)
    need = {}
    for v in (merged, van):
        if v is None: continue
        try: lst = _get(v, ptr(parent))
        except Exception: continue
        c = {}
        for e in lst:
            n = item_name(e.get('item')) if isinstance(e, dict) else None
            if n in REMOVED: c[n] = c.get(n, 0) + 1
        for n, k in c.items(): need[n] = max(need.get(n, 0), k)
    ops = []
    for n, k in sorted(need.items()):
        ops += [{'op': 'remove', 'path': parent, 'search': {'item': n}}] * k
    return ops

def gen_vending():
    for asset, adds in VENDING_ADD.items():
        ops = interact_items_ops(asset, '/interactData/items')
        ops += [{'op': 'add', 'path': '/interactData/items/-', 'value': {'item': n}} for n in adds]
        write_patch(asset, [guarded('/interactData/items', ops)])
    asset = '/npcs/unsorted-anid/humansmuggler.npctype'
    p = '/scriptConfig/merchant/interactData/items'
    write_patch(asset, [guarded(p, interact_items_ops(asset, p))])

def string_list_ops(view, parent):
    try: lst = _get(view, ptr(parent))
    except Exception: return []
    c = {}
    for s in lst:
        if s in REMOVED: c[s] = c.get(s, 0) + 1
    ops = []
    for n, k in sorted(c.items()):
        ops += [{'op': 'remove', 'path': parent, 'search': n}] * k
    return ops

def gen_shops():
    asset = '/interface/scripted/spaceStation/spaceStationData.config'
    _, m = views(asset)
    out = []
    for key in m['shop']['potentialStock']:
        p = '/shop/potentialStock/%s' % esc(key)
        out.append(guarded(p, string_list_ops(m, p)))
    write_patch(asset, out)
    asset = '/interface/scripted/cropshipper/cropshippergui.config'
    van, m = views(asset)
    a, b = string_list_ops(m, '/acceptItems'), string_list_ops(van, '/acceptItems')
    write_patch(asset, [guarded('/acceptItems', a if len(a) >= len(b) else b)])

def gen_dungeon_shops():
    """In-map merchant objects in FU dungeons carry their stock as an embedded JSON string."""
    for dp, dn, fn in os.walk(os.path.join(FU, 'dungeons')):
        for f in sorted(fn):
            if not f.endswith('.json'): continue
            full = os.path.join(dp, f)
            raw = open(full, errors='replace').read()
            if 'interactData' not in raw: continue
            doc = parse(full)
            ops = []
            def walk(j, path):
                if isinstance(j, dict):
                    for k, v in j.items(): walk(v, path + '/' + esc(k))
                elif isinstance(j, list):
                    for i, v in enumerate(j): walk(v, path + '/' + str(i))
                elif isinstance(j, str) and 'interactData' in j:
                    try: params = json.loads(j)
                    except Exception: return
                    if not isinstance(params, dict) or not isinstance(params.get('interactData'), dict): return
                    items = params['interactData'].get('items')
                    if not isinstance(items, list): return
                    keep = [e for e in items if item_name(e.get('item') if isinstance(e, dict) else None) not in REMOVED]
                    if len(keep) == len(items): return
                    if not keep:
                        keep = [{'item': n} for n in ['bakedpotato', 'cookedfish', 'bottledwater']]
                    params['interactData']['items'] = keep
                    ops.append([{'op': 'test', 'path': path, 'value': j},
                                {'op': 'replace', 'path': path, 'value': json.dumps(params, indent=2)}])
            walk(doc, '')
            if ops:
                asset = '/' + os.path.relpath(full, FU)
                write_patch(asset, ops)

# --------------------------------------------------------------------------------------------
# quest generation

COOKING_POOL_ENTRY = {
    'templateId': 'cooking.generated', 'difficulty': 0.1,
    'participants': {'questGiver': {'turnInQuest': True}},
    'cost': 0.1, 'priority': 2,
    'merging': {'output': 'cookedItems'},
    'preconditions': [['itemList', 'cookedItems', 'cookedFood', 'count'], ['isCookedFood', 'cookedFood'],
                      ['<', 0, 'count']],
    'postconditions': [['owns', 'player', 'cookedFood', 'count']],
}
COOKING_TEXT = {
    'default': {
        'floran': [
            "Now for the worst part! Floran hatesss cooking! ^green;Cook ^orange;<cookedItems>^green; for Floran^white;, any dish you know. Floran will pay with a recipe!",
            "Next <player> needss to ^green;cook Floran ^orange;<cookedItems>^white;. Any recipe, any kitchen. Floran givess a recipe back!"],
        'glitch': [
            "Confused. ^green;I require ^orange;<cookedItems>^white;, prepared from any recipe you have learned. I will repay you with a recipe of my own.",
            "Composed. ^green;Now you just need to cook ^orange;<cookedItems>^white; at a kitchen. Any recipe will do. I have a recipe card for your trouble."],
        'default': [
            "Now comes the tricky part - cooking. ^green;Cook ^orange;<cookedItems>^white; at any kitchen, from whatever recipe you know. I'll trade you one of my recipes for it.",
            "This needs a proper meal. ^green;Whip up ^orange;<cookedItems>^white; from any recipe you've learned. I've got a recipe card you can have in return."]}}

def gen_questgen():
    write_patch('/quests/generated/pools/cookedfood.config',
                [[{'op': 'test', 'path': '/0/1'}, {'op': 'replace', 'path': '/0/1', 'value': ['cook_food']}]])
    van, m = views('/quests/generated/pools/gifts.config')
    a, b = string_list_ops(m, '/0/1'), string_list_ops(van, '/0/1')
    ops = (a if len(a) >= len(b) else b) + [{'op': 'add', 'path': '/0/1/-', 'value': 'cook_food'}]
    write_patch('/quests/generated/pools/gifts.config', [guarded('/0/1', ops)])
    write_patch('/quests/generated/pools/farmable.config', [guarded('/0/1', [
        {'op': 'replace', 'path': '/0/1', 'search': ['coffeeseed', 'coffee'], 'value': ['coffeeseed', 'coffeebeans']}])])
    write_patch('/quests/generated/questpools/common.config', [[
        {'op': 'test', 'path': '/quests/cooking'},
        {'op': 'replace', 'path': '/quests/cooking', 'value': COOKING_POOL_ENTRY}]])
    write_patch('/quests/generated/templates/cooking.questtemplate', [
        [{'op': 'test', 'path': '/parameters/ingredients'}, {'op': 'remove', 'path': '/parameters/ingredients'}],
        [{'op': 'test', 'path': '/parameters/recipes'}, {'op': 'remove', 'path': '/parameters/recipes'}],
        [{'op': 'replace', 'path': '/parameters/cookedItems/example', 'value': {'items': [{'name': 'cook_food', 'count': 1}]}},
         {'op': 'replace', 'path': '/rewards', 'value': [[['cook_recipe', 1]]]},
         {'op': 'replace', 'path': '/scriptConfig/generatedText/text', 'value': COOKING_TEXT}]])

# --------------------------------------------------------------------------------------------
# quests

def recipe(rid):
    return ['cook_recipe', 1, {'recipe': rid}]

def cond(item, count=1, desc=None):
    c = {'type': 'gatherItem', 'itemName': item, 'count': count, 'consume': False}
    if desc: c['description'] = desc
    return c

COOKED = lambda what: what + ': <current> / <required>'

def q(asset, **fields):
    ops = []
    for k, v in fields.items():
        path = {'conditions': '/scriptConfig/conditions', 'turnIn': '/scriptConfig/turnInDescription',
                'giveBlueprints': '/scriptConfig/giveBlueprints'}.get(k, '/' + k)
        ops.append({'op': 'add' if k == 'turnIn' else 'replace', 'path': path, 'value': v})
    write_patch(asset, [ops])

BOOZE = '/quests/fu_questlines/outpost/booze/'

def gen_quests():
    q(BOOZE + '2brew_b.questtemplate',
      title='Brewing II',
      text="Brewing is all about ^orange;recipes^reset; nowadays. Every recipe is written for the world it was found on: brew it with ingredients grown on that same world and it comes out stronger. Start simple: harvest 2 ^orange;Wheat^reset; from the seeds I gave you. Any starch crop works in my recipes, wheat is just easy.",
      completionText="Good. Here's my old ^green;Wart Wine^reset; recipe, read it to learn it. Wart Wine takes a fruit, a vegetable, a sweetener and a starch, plus water, timber for the barrel and a bottle. Take these ^orange;Bottles^reset; and some ^orange;Sugarcane Seeds^reset; too.",
      rewards=[[['bottle', 5], ['sugarcaneseed', 5], recipe('cook_wartwine')]],
      conditions=[cond('wheat', 2)])
    q(BOOZE + '2brew_c.questtemplate',
      title='Brewing III',
      text="Gather what the Wart Wine needs: 2 ^orange;Grapes^reset;, 2 ^orange;Wartweed^reset; and some ^orange;Sugar^reset;. Any fruit or vegetable will do in the brew itself, but let's stick to tradition.",
      completionText="Nice. Now we have everything we need to make a delicious wart wine.",
      conditions=[cond('grapes', 2), cond('wartweed', 2), cond('sugar', 1)])
    q(BOOZE + '2brew_d.questtemplate',
      text="And now let's make some ^green;Wart Wine^reset;. Open the ^orange;Fermenter^reset;, pick the Wart Wine recipe and put in a fruit, a vegetable, a sugar, a starch, water, timber and a bottle.",
      conditions=[cond('cook_food', 1, COOKED('Brew Wart Wine at the Fermenter'))])
    q(BOOZE + '4malt.questtemplate',
      title='Barrel Wood',
      text="Good booze ages in wood. Most of my recipes want some ^orange;Timber^reset; for the barrel. Bring me 2 pieces of it.",
      completionText="That'll do. Keep some timber around, you'll be using a lot of it.",
      turnIn="Bring the ^orange;timber^reset; to me at the ^orange;Science Outpost^reset;",
      conditions=[cond('darkwoodmaterial', 2)])
    q(BOOZE + '5wort.questtemplate',
      title='Fizz',
      text="Beer needs fizz. Get some ^orange;Carbon Dioxide^reset; and a few ^orange;Hops^reset;, and I'll give you a beer recipe worth brewing.",
      completionText="Here's my ^green;Wheat Beer^reset; recipe. Now we have everything we need to make ^green;beer^reset;, the glory of the Gods.",
      turnIn="Bring the ^orange;carbon dioxide and hops^reset; to me at the ^orange;Science Outpost^reset;",
      rewards=[[['bottle', 3], recipe('cook_wheatbeer')]],
      conditions=[cond('fu_carbondioxide', 1), cond('hops', 2)])
    q(BOOZE + '6beer.questtemplate',
      text="It's ^blue;beer time^reset;! Brew 3 ^green;Wheat Beers^reset; at the ^orange;Fermenter^reset;. You'll need hops, a starch, a sweetener, carbon dioxide, water and an empty bottle each.",
      conditions=[cond('cook_food', 3, COOKED('Brew Wheat Beer at the Fermenter'))])
    q(BOOZE + '7distill.questtemplate',
      text="Let's get what we need for our next beverage. Gather some ^green;apples, pears, grapes and peaches^reset;. Any four fruit work in a still, but these are the classics.",
      completionText="Now let's move on to something a little harder. Something with some oomph! Here's my ^green;Rectified Spirits^reset; recipe.",
      rewards=[[recipe('cook_rectifiedspirits')]],
      conditions=[cond('redapple', 1), cond('pear', 1), cond('grapes', 1), cond('peach', 1)])
    q(BOOZE + '8spirits.questtemplate',
      text="So *hic* with all these fruits we're ready to make some ^green;shpirits^white;. Four fruits, a starch, a sweetener, timber and a bottle. Bring all to the ^green;distiller^reset; and do yer magic! *hic*",
      completionText="Nice work! Now, we'll have one last recipe to do. Here, take my ^green;Taelon Mead^reset; recipe.",
      rewards=[[recipe('cook_taelonmead')]],
      conditions=[cond('cook_food', 1, COOKED('Distill Rectified Spirits'))])
    q(BOOZE + '9merrymead.questtemplate',
      text="I's not able ter *hic* do much ter help. Make ^green;mead^reset;. Hard work. You'll need shome ^orange;Pure Honey^reset;, a ^orange;Gold Honeycomb^reset;, caramel and fruit, all in the ^green;distiller^reset;. Bring some for me to *hic* taste when you're done!",
      conditions=[cond('cook_food', 1, COOKED('Distill Taelon Mead'))])
    q('/quests/fu_questlines/outpost/kevin_tasks/create_clothingfabricator3b.questtemplate',
      text="You ever wonder how many ^orange;home-cooked meals^reset; you can fit in a refrigerator? I do! Let's find out, shall we? If you were to cook say...20 ^orange;dishes^reset; of anything at all, I'd be ever so thankful.",
      turnIn="Bring ^red;Kevin, your overlord^reset; 20 cooked ^orange;Dishes^reset;",
      conditions=[{'type': 'gatherItem', 'itemName': 'cook_food', 'count': 20, 'consume': True,
                   'description': COOKED('Cook any dishes')}])
    q('/quests/fu_questlines/outpost/khe_stuff/khecoinbreadcrumb.questtemplate',
      giveBlueprints=[], rewards=[[recipe('cook_miracleambrosia')]])
    q('/quests/fu_questlines/outpost/khe_stuff/khecrystalbreadcrumb.questtemplate',
      giveBlueprints=[], rewards=[[recipe('cook_soulleafspritz')]])
    q('/quests/food/firstcrops.questtemplate',
      completionText="Finally, farming begins to pay off! I found a ^orange;recipe^white; tucked in the seed bag: crops grown here should cook up nicely with it. I should see what else I can find to grow.",
      rewards=[[['cook_recipe', 1]]])

# --------------------------------------------------------------------------------------------

def main():
    WRITTEN.clear()
    gen_quests(); gen_questgen(); gen_treasure(); gen_merchantpools(); gen_vending(); gen_shops(); gen_dungeon_shops()
    for p, _ in WRITTEN: print(p)
    print(len(WRITTEN), 'patch files;', len(REMOVED), 'removed foods')

if __name__ == '__main__':
    main()
