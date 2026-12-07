#!/usr/bin/env python3
# Generates assets/cook/cook/meats.config (agent D1): meat/fish items and the monster trait heuristics (buffs.md 12.2).
import json, collections
OD = collections.OrderedDict
ROOT = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re'
OUT = ROOT + '/assets/cook/cook/meats.config'
BUFFS = json.load(open(ROOT + '/assets/cook/cook/buffs.config'))['buffs']
EL = ['physical', 'fire', 'ice', 'electric', 'poison', 'shadow', 'cosmic', 'radioactive']
PROC = {'fire': 'proc_burn', 'ice': 'proc_chill', 'electric': 'proc_shock', 'poison': 'proc_poison',
        'shadow': 'proc_mark', 'cosmic': 'proc_cosmic', 'radioactive': 'proc_radiate', 'physical': 'proc_bleed'}

ITEMS = OD([
    ('alienmeat', {'kind': 'meat', 'name': 'Steak'}),
    ('rawpoultry', {'kind': 'meat', 'name': 'Poultry'}),
    ('rawbacon', {'kind': 'meat', 'name': 'Bacon'}),
    ('rawham', {'kind': 'meat', 'name': 'Ham'}),
    ('rawribmeat', {'kind': 'meat', 'name': 'Ribs'}),
    ('rawtentacle', {'kind': 'meat', 'name': 'Tentacle'}),
    ('fupest', {'kind': 'meat', 'name': 'Pest', 'defaultMonster': 'fupest', 'source': 'pest trap'}),
    ('rawfish', {'kind': 'fish', 'name': 'Fish'}),
    ('fulobster', {'kind': 'fish', 'name': 'Lobster', 'defaultCatch': 'ocean', 'defaultMonster': 'fulobster', 'source': 'lobster trap'}),
])
NOT_TAGGED = OD([
    ('meatchunk', 'Intermediate (4 alienmeat): squashed into recipes, never tagged.'),
    ('frostburntmeat', 'Prepared food (uncategorised loot), not a raw ingredient.'),
    ('deliciousmeat', 'Prepared food.'),
    ('tentacleproduce', 'FU effect-plant produce, kept as is.'),
    ('cookedalienmeat', 'Campfire standard food (static cookFood weakening).'),
])

def els(ids):
    for i in ids:
        assert i in BUFFS, i
        assert 'M' in BUFFS[i]['pools'], ('not M pool', i)
    return ids

TRAIT_BUFFS = OD()
for e in EL:
    cand = ['off_el_' + e, 'def_res_' + e, 'off_anti_' + e]
    if 'M' in BUFFS[PROC[e]]['pools']:
        cand.append(PROC[e])
    TRAIT_BUFFS['element_' + e] = els(cand)
TRAIT_BUFFS['flying'] = els(['mob_jump', 'mob_air', 'def_fall', 'sit_airborne' if 'M' in BUFFS['sit_airborne']['pools'] else 'mob_jump'][:3])
TRAIT_BUFFS['aquatic'] = els(['env_breathmax', 'env_breathregen', 'env_breathdrain', 'mob_swim', 'sus_tidal', 'def_liquid', 'sit_liquid'])
TRAIT_BUFFS['burrowing'] = els(['core_defense', 'def_knockback', 'def_contact', 'uti_mining'])
TRAIT_BUFFS['armoured'] = els(['core_defense', 'def_knockback', 'def_contact', 'def_flat', 'def_stagger'])
TRAIT_BUFFS['large'] = els(['core_health', 'def_knockback'])
TRAIT_BUFFS['fast'] = els(['mob_speed', 'mob_posthurt'])
TRAIT_BUFFS['venomous'] = els(['off_el_poison', 'proc_poison', 'def_res_poison', 'def_dot'])
TRAIT_BUFFS['predator'] = els(['core_damage', 'off_primary', 'sit_creatures', 'proc_bleed'])
TRAIT_BUFFS['critter'] = els(['sus_regen_ooc', 'en_regen', 'uti_meat'])

HEUR = OD()
HEUR['//'] = ('How cookgen infers creature traits from root.monsterConfig(type).config (merged monstertype). '
              'Paths are dotted, under the monstertype JSON. A trait is set when ANY rule of it matches. '
              'Keyword lists are matched as lowercase substrings of: type name, categories, shortdescription.')
HEUR['keywordSources'] = ['type', 'categories', 'shortdescription']
HEUR['element'] = OD([
    ('//', 'First source that yields an element wins. Damage kinds are matched by substring.'),
    ('damageKindPaths', ['baseParameters.touchDamage.damageSourceKind', 'baseParameters.behaviorConfig.damageSourceKind']),
    ('damageKinds', OD([('hellfire', 'fire'), ('fire', 'fire'), ('ice', 'ice'), ('hoarfrost', 'ice'), ('frost', 'ice'),
                        ('electric', 'electric'), ('plasma', 'electric'), ('poison', 'poison'), ('bioweapon', 'poison'),
                        ('insanity', 'shadow'), ('shadow', 'shadow'), ('cosmic', 'cosmic'), ('radioactive', 'radioactive'),
                        ('radiation', 'radioactive')])),
    ('resistancePath', 'baseParameters.statusSettings.stats.<element>Resistance.baseValue'),
    ('immunityPath', 'baseParameters.statusSettings.stats.<element>StatusImmunity.baseValue'),
    ('resistanceThreshold', 0.6),
    ('resistanceRule', 'element with the highest <element>Resistance >= threshold AND <element>StatusImmunity >= 1 (physical excluded)'),
    ('keywords', OD([('fire', ['fire', 'flame', 'magma', 'lava', 'ember', 'inferno', 'burn', 'pyro', 'ash', 'scorch', 'hell']),
                     ('ice', ['ice', 'frost', 'snow', 'glacier', 'cryo', 'arctic', 'frozen', 'nitrogen', 'chill']),
                     ('electric', ['electric', 'volt', 'spark', 'shock', 'storm', 'thunder', 'tesla', 'static', 'plasma']),
                     ('poison', ['toxic', 'poison', 'venom', 'acid', 'sulphur', 'sludge', 'bog', 'blight']),
                     ('shadow', ['shadow', 'dark', 'night', 'void', 'shade', 'ghost', 'haunt', 'lightless']),
                     ('cosmic', ['cosmic', 'aether', 'star', 'astral', 'crystal', 'precursor', 'nebula']),
                     ('radioactive', ['radio', 'irradi', 'nuclear', 'uranium', 'plutonium', 'mutant'])])),
    ('default', 'physical'),
    ('physicalMeansNone', True),
])
HEUR['flying'] = OD([
    ('gravityEnabledFalse', 'baseParameters.movementSettings.gravityEnabled'),
    ('behaviors', ['flyingcritter', 'flying', 'flyingmonster']),
    ('behaviorPath', 'baseParameters.behavior'),
    ('keywords', ['fly', 'flying', 'bird', 'bat', 'bee', 'wing', 'moth', 'butterfly', 'drone', 'wasp', 'hornet', 'avian']),
])
HEUR['aquatic'] = OD([
    ('behaviors', ['swimming', 'blooping']),
    ('presentKeys', ['baseParameters.landedTreasurePool', 'baseParameters.swimSpeed']),
    ('liquidForcePath', 'baseParameters.movementSettings.liquidForce'), ('liquidForceMin', 50),
    ('keywords', ['fish', 'eel', 'squid', 'shark', 'jelly', 'crab', 'seal', 'octo', 'aqua', 'sea', 'reef', 'lobster', 'snuff', 'whale', 'kelp']),
])
HEUR['burrowing'] = OD([
    ('presentKeys', ['baseParameters.burrowProjectile', 'baseParameters.segmentMonster']),
    ('keywords', ['worm', 'burrow', 'mole', 'digger', 'tunnel', 'sandworm']),
])
HEUR['armoured'] = OD([
    ('protectionPath', 'baseParameters.statusSettings.stats.protection.baseValue'), ('protectionMin', 25),
    ('bodyMaterialKinds', ['stone', 'robotic']), ('bodyMaterialPath', 'baseParameters.bodyMaterialKind'),
    ('stunImmunityPath', 'baseParameters.statusSettings.stats.stunImmunity.baseValue'),
    ('keywords', ['golem', 'shell', 'armor', 'armour', 'beetle', 'crab', 'turtle', 'tortoise', 'rock', 'stone', 'mech', 'robot', 'knight']),
])
HEUR['large'] = OD([
    ('maxHealthPath', 'baseParameters.statusSettings.stats.maxHealth.baseValue'), ('maxHealthMin', 300),
    ('boundBoxPath', 'baseParameters.metaBoundBox'), ('scalePath', 'baseParameters.scale'), ('boundBoxAreaMin', 100),
    ('keywords', ['giant', 'large', 'big', 'mega', 'king', 'titan', 'behemoth', 'colossus', 'queen']),
])
HEUR['fast'] = OD([
    ('runSpeedPath', 'baseParameters.movementSettings.runSpeed'), ('runSpeedMin', 15),
    ('flySpeedPath', 'baseParameters.movementSettings.flySpeed'), ('flySpeedMin', 25),
    ('keywords', ['dash', 'swift', 'quick', 'dart', 'raptor', 'hound', 'runner', 'zip', 'skitter']),
])
HEUR['venomous'] = OD([
    ('fromElement', 'poison'),
    ('keywords', ['venom', 'spider', 'scorpion', 'snake', 'serpent', 'wasp', 'sting', 'toxic', 'leech']),
])
HEUR['predator'] = OD([
    ('//', 'Hostile monsters (default when not a critter).'),
    ('notDamageTeamTypes', ['passive', 'friendly', 'assistant', 'ghostly']), ('damageTeamTypePath', 'baseParameters.damageTeamType'),
    ('behaviors', ['monster', 'guardian', 'fuguardian']),
])
HEUR['critter'] = OD([
    ('behaviors', ['walkingcritter', 'flyingcritter', 'farmable', 'farmablebaby', 'farmable2', 'swimming']),
    ('damageTeamTypes', ['passive']), ('damageTeamTypePath', 'baseParameters.damageTeamType'),
    ('keywords', ['critter']),
])
HEUR['elite'] = OD([
    ('//', 'Elite also comes from the drop tag ("elite": true, set by the engine for bosses/elites).'),
    ('monsterClassPath', 'baseParameters.monsterClass'), ('monsterClasses', ['boss', 'guardianboss', 'rare']),
    ('behaviorContains', 'boss'), ('presentKeys', ['baseParameters.bossExtraResistsValue']),
    ('damageBarPath', 'baseParameters.damageBar'), ('damageBars', ['Special']),
    ('categoryContains', ['boss']),
])

# Fish: the tag's "catch" is the fishing pool key (scripts/fishing/fishingspawner.config pools = primary biome) or a liquid.
FISH = OD([
    ('ocean', ['aquatic']), ('tidewater', ['aquatic']), ('toxic', ['aquatic', 'element_poison', 'venomous']),
    ('arctic', ['aquatic', 'element_ice']), ('arcticdark', ['aquatic', 'element_ice', 'element_shadow']),
    ('nitrogensea', ['aquatic', 'element_ice']), ('magma', ['element_fire', 'armoured']),
    ('strangesea', ['aquatic', 'element_shadow']), ('bloodstonesea', ['aquatic', 'large']),
    ('aethersea', ['aquatic', 'element_cosmic']), ('sulphuricocean', ['aquatic', 'element_poison']),
    ('water', ['aquatic']), ('lava', ['element_fire', 'armoured']), ('poison', ['aquatic', 'element_poison']),
    ('liquidnitrogen', ['aquatic', 'element_ice']), ('tar', ['aquatic', 'armoured']), ('slime', ['aquatic']),
    ('healingliquid', ['aquatic']), ('elderfluid', ['aquatic', 'element_shadow']), ('darkwater', ['aquatic', 'element_shadow']),
    ('irradium', ['aquatic', 'element_radioactive']), ('pus', ['aquatic', 'venomous']), ('bioooze', ['aquatic', 'venomous']),
    ('aether', ['aquatic', 'element_cosmic']), ('blood', ['aquatic', 'large']),
    # liquid id spellings (vanilla/FU liquids)
    ('swampwater', ['aquatic', 'venomous']), ('corelava', ['element_fire', 'armoured']), ('ice', ['aquatic', 'element_ice']),
    ('nitrogen', ['aquatic', 'element_ice']), ('liquidnitrogenitem', ['aquatic', 'element_ice']), ('healing', ['aquatic']),
    ('tarliquid', ['aquatic', 'armoured']), ('blacktar', ['aquatic', 'armoured']), ('slimeliquid', ['aquatic']),
    ('acid', ['aquatic', 'element_poison', 'venomous']), ('liquidacid', ['aquatic', 'element_poison', 'venomous']),
    ('sulphuricacid', ['aquatic', 'element_poison', 'venomous']), ('toxicwaste', ['aquatic', 'element_radioactive', 'venomous']),
    ('wastewater', ['aquatic', 'venomous']), ('elder', ['aquatic', 'element_shadow']), ('liquidelderfluid', ['aquatic', 'element_shadow']),
    ('liquiddarkwater', ['aquatic', 'element_shadow']), ('irradiumliquid', ['aquatic', 'element_radioactive']),
    ('radioactiveliquid', ['aquatic', 'element_radioactive']), ('liquidaether', ['aquatic', 'element_cosmic']),
    ('liquidblood', ['aquatic', 'large']), ('liquidpus', ['aquatic', 'venomous']), ('liquidbioooze', ['aquatic', 'venomous']),
    ('milk', ['aquatic', 'large']), ('liquidoil', ['aquatic', 'armoured']), ('liquidfuel', ['aquatic', 'element_fire']),
    ('tentaclejuice', ['aquatic', 'element_shadow']), ('metallichydrogen', ['aquatic', 'element_electric']),
    ('electricliquid', ['aquatic', 'element_electric']),
])
FISH_KEYWORDS = [
    ['lava', ['element_fire', 'armoured']], ['magma', ['element_fire', 'armoured']], ['nitrogen', ['aquatic', 'element_ice']],
    ['ice', ['aquatic', 'element_ice']], ['poison', ['aquatic', 'element_poison']], ['toxic', ['aquatic', 'element_poison']],
    ['acid', ['aquatic', 'element_poison', 'venomous']], ['tar', ['aquatic', 'armoured']], ['elder', ['aquatic', 'element_shadow']],
    ['dark', ['aquatic', 'element_shadow']], ['irrad', ['aquatic', 'element_radioactive']], ['radi', ['aquatic', 'element_radioactive']],
    ['aether', ['aquatic', 'element_cosmic']], ['blood', ['aquatic', 'large']], ['pus', ['aquatic', 'venomous']],
    ['ooze', ['aquatic', 'venomous']], ['heal', ['aquatic']], ['slime', ['aquatic']],
]
PSEUDO = OD([
    ('fulobster', ['aquatic', 'armoured']),
    ('fupest', ['fast', 'venomous', 'critter']),
    ('isn_meatplant', ['large', 'critter']),
    ('heckbush', ['element_fire', 'predator']),
    ('bloodbloom', ['element_fire', 'large']),
    ('corpse', ['element_shadow', 'large']),
])
# Extra theme weight for pseudo monsters (added to the world themes, x themeWeight). C4 request.
PSEUDO_THEMES = OD([
    ('heckbush', ['fire', 'eldritch', 'flesh']), ('bloodbloom', ['flesh', 'fire', 'eldritch']),
    ('corpse', ['flesh', 'shadow']), ('isn_meatplant', ['verdant', 'flesh']),
    ('fulobster', ['aquatic']), ('fupest', ['poison']),
])

for tr in list(FISH.values()) + list(PSEUDO.values()) + [k[1] for k in FISH_KEYWORDS]:
    for t in tr:
        assert t in TRAIT_BUFFS, t

doc = OD()
doc['//'] = ('cook meat and fish (agent D1). items: item name -> kind (meat|fish) for the "cookMeat" config key. '
             'traitBuffs / heuristics: buffs.md 12.2. Budgets live in buffs.config "latents". See doc/cooking-overhaul/data.md.')
doc['items'] = ITEMS
doc['notTagged'] = NOT_TAGGED
doc['traitWeight'] = 4.0
doc['themeWeight'] = 4.0
doc['traitBuffs'] = TRAIT_BUFFS
doc['heuristics'] = HEUR
doc['fishCatchTraits'] = FISH
doc['fishDefaultTraits'] = ['aquatic']
doc['fishCatchKeywords'] = FISH_KEYWORDS
doc['pseudoMonsterTraits'] = PSEUDO
doc['pseudoMonsterThemes'] = PSEUDO_THEMES
doc['elementFromTheme'] = 'Fish/pseudo monsters without an element take the element of the world primary theme (themes.config themeElement) with half trait weight.'
json.dump(doc, open(OUT, 'w'), indent=2)
open(OUT, 'a').write('\n')
print('meats ok')
