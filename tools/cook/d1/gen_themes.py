#!/usr/bin/env python3
# Generates assets/cook/cook/themes.config (agent D1). Source: buffs.md 11, 9, audit.md 6.9, merged FU planet data.
import json, collections, pickle
OD = collections.OrderedDict
OUT = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/cook/cook/themes.config'
BUFFS = json.load(open('/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/cook/cook/buffs.config'))['buffs']

THEMES = OD([
    # id: (display name, hue hint for recolouring, element, opposite)
    ('verdant', ('Verdant', '#5fbf4a', 'poison', ['fire'])),
    ('aquatic', ('Aquatic', '#3f8fd8', 'ice', ['fire', 'electric'])),
    ('arid', ('Arid', '#d8b24a', 'fire', ['aquatic'])),
    ('fire', ('Fire', '#e8592a', 'fire', ['ice'])),
    ('ice', ('Ice', '#9fe0ff', 'ice', ['fire'])),
    ('electric', ('Electric', '#f2e23a', 'electric', ['aquatic'])),
    ('poison', ('Poison', '#8fd13a', 'poison', ['light'])),
    ('radiation', ('Radiation', '#b8f53a', 'radioactive', ['verdant'])),
    ('shadow', ('Shadow', '#5a3a8a', 'shadow', ['light'])),
    ('light', ('Light', '#fff2a8', None, ['shadow'])),
    ('cosmic', ('Cosmic', '#8a6ae8', 'cosmic', ['earth'])),
    ('gravity', ('Gravity', '#6a7aa0', 'physical', ['aquatic'])),
    ('earth', ('Earth', '#9a7048', 'physical', ['cosmic'])),
    ('crystal', ('Crystal', '#e07ae8', 'cosmic', ['flesh'])),
    ('fungal', ('Fungal', '#c07ad0', 'poison', ['radiation'])),
    ('flesh', ('Flesh', '#c8404a', 'physical', ['crystal'])),
    ('slime', ('Slime', '#5ae0a0', 'poison', ['fire'])),
    ('tar', ('Tar', '#3a3040', 'fire', ['fire'])),
    ('eldritch', ('Eldritch', '#a02a8a', 'shadow', ['light'])),
    ('industrial', ('Industrial', '#a0a8b0', 'electric', ['verdant'])),
    ('temporal', ('Temporal', '#40d0c8', 'cosmic', ['earth'])),
])

# buffs.md 11.2 "favoured buffs", as ids
FAVOURED = {
    'verdant': ['sus_regen', 'sus_healbonus', 'shd_thorns', 'uti_greenthumb', 'proc_entangle', 'sus_photosynth'],
    'aquatic': ['env_breathmax', 'env_breathregen', 'env_breathdrain', 'mob_swim', 'mob_waterwalk', 'sus_tidal', 'uti_fishing', 'sit_liquid', 'def_liquid'],
    'arid': ['mob_speed', 'def_dodge', 'env_heat', 'def_res_fire', 'sit_day'],
    'fire': ['off_el_fire', 'def_res_fire', 'proc_burn', 'sit_momentum', 'sit_lowhp_self'],
    'ice': ['off_el_ice', 'def_res_ice', 'proc_chill', 'proc_freeze', 'sit_debuffed'],
    'electric': ['en_max', 'en_regen', 'en_delay', 'off_atkspeed', 'proc_shock', 'proc_chain', 'sit_fullenergy'],
    'poison': ['off_el_poison', 'def_res_poison', 'proc_poison', 'def_dot', 'proc_corrode'],
    'radiation': ['off_el_radioactive', 'def_res_radioactive', 'proc_radiate', 'env_rad'],
    'shadow': ['off_critchance', 'off_critdmg', 'sit_execute', 'sit_night', 'def_dodge', 'uti_stealth', 'sit_firsthit'],
    'light': ['sit_fullhp_self', 'def_fullhp', 'shd_barrier', 'sus_healbonus', 'sus_cleanse', 'sit_day'],
    'cosmic': ['en_max', 'en_regen', 'mob_jump', 'mob_air', 'off_projlife', 'sit_far', 'proc_cosmic', 'en_techcost'],
    'gravity': ['off_knockback', 'mob_lowgrav', 'mob_feather', 'def_stagger', 'env_pressure'],
    'earth': ['core_defense', 'def_knockback', 'uti_mining', 'uti_oreluck', 'def_flat', 'def_still'],
    'crystal': ['shd_barrier', 'shd_onkill', 'shd_onhit', 'shd_block', 'def_hitcap', 'uti_sense', 'uti_mining', 'sit_fresh_target'],
    'fungal': ['sus_regen', 'def_dot', 'env_glow', 'env_nightvision', 'proc_poison'],
    'flesh': ['core_health', 'proc_lifeleech', 'sus_onkill', 'proc_bleed', 'sit_lowhp_self'],
    'slime': ['def_fall', 'proc_sticky', 'def_liquid', 'def_iframes'],
    'tar': ['proc_sticky', 'proc_corrode', 'env_liquid_tar', 'env_liquid_lava', 'def_contact'],
    'eldritch': ['proc_fear', 'proc_mark', 'sit_bosses', 'env_madness', 'uti_loot'],
    'industrial': ['sit_npcs', 'uti_mech', 'uti_pixels', 'uti_pickup', 'off_projspeed', 'off_projlife', 'off_ammo'],
    'temporal': ['off_atkspeed', 'off_chargespeed', 'def_iframes', 'sus_secondwind', 'uti_research'],
}

# buffs.md 11.1, plus D1 additions marked below
PLANET = OD([
    ('forest', ['verdant']), ('jungle', ['verdant', 'poison']), ('thickjungle', ['verdant', 'poison']),
    ('garden', ['verdant', 'light']), ('eden', ['verdant', 'light']),
    ('arboreal', ['verdant', 'earth']), ('arboreal2', ['verdant', 'earth']), ('arborealdark', ['verdant', 'shadow']),
    ('savannah', ['arid', 'verdant']), ('desert', ['arid', 'fire']),
    ('desertwastes', ['arid', 'radiation']), ('desertwastesdark', ['arid', 'shadow', 'radiation']),
    ('tidewater', ['aquatic', 'verdant']), ('ocean', ['aquatic']),
    ('strangesea', ['aquatic', 'eldritch']), ('nitrogensea', ['aquatic', 'ice']),
    ('aethersea', ['cosmic', 'aquatic', 'light']), ('sulphuricocean', ['poison', 'aquatic']),
    ('snow', ['ice']), ('snowdark', ['ice', 'shadow']), ('tundra', ['ice', 'earth']), ('tundradark', ['ice', 'earth', 'shadow']),
    ('icewaste', ['ice']), ('icewastedark', ['ice', 'shadow']), ('arcticdark', ['ice', 'shadow']), ('icemoon', ['ice', 'cosmic']),
    ('frozenvolcanic', ['ice', 'fire', 'earth']), ('volcanic', ['fire', 'earth']),
    ('magma', ['fire', 'earth']), ('magmadark', ['fire', 'shadow']),
    ('infernus', ['fire', 'eldritch']), ('infernusdark', ['fire', 'eldritch', 'shadow']),
    ('moon_volcanic', ['fire', 'cosmic']), ('scorchedcity', ['fire', 'industrial']),
    ('toxic', ['poison']), ('bog', ['poison', 'slime', 'aquatic']),
    ('sulphuric', ['poison', 'earth']), ('sulphuricdark', ['poison', 'shadow']),
    ('irradiated', ['radiation']), ('urbanwasteland', ['industrial', 'radiation']), ('urbanwasteland2', ['industrial', 'radiation']),
    ('metallicmoon', ['industrial', 'electric', 'earth']), ('chromatic', ['crystal', 'light', 'electric']),
    ('crystalmoon', ['crystal', 'cosmic']), ('mountainous', ['earth']),
    ('superdense', ['gravity', 'earth']), ('astral', ['cosmic', 'gravity', 'light']),
    ('tabularasa', ['cosmic', 'light']), ('midnight', ['shadow', 'cosmic']),
    ('shadow', ['shadow']), ('moon_shadow', ['shadow', 'cosmic']),
    ('lightless', ['shadow', 'eldritch']), ('penumbra', ['shadow', 'eldritch']),
    ('fungus', ['fungal']), ('slimeworld', ['slime']),
    ('tarball', ['tar', 'fire']), ('bloodstone', ['flesh', 'earth']),
    ('bloodstonesea', ['flesh', 'aquatic']), ('atropus', ['flesh', 'verdant']),
    ('atropusdark', ['flesh', 'shadow']), ('alien', ['eldritch', 'flesh']),
    ('shoggothbiome', ['eldritch', 'flesh', 'slime']), ('protoworld', ['temporal', 'poison']),
    ('protoworlddark', ['temporal', 'shadow']), ('ffunknown', ['temporal', 'eldritch']),
    # D1 additions: planet types without plants (themes still drive meat/fish latents there)
    ('arctic', ['ice']), ('barren', ['earth']), ('cyberspace', ['electric', 'industrial']),
    ('moon', ['cosmic', 'earth']), ('moon_stone', ['earth', 'cosmic']), ('moon_desert', ['arid', 'cosmic']),
    ('moon_toxic', ['poison', 'cosmic']),
    ('fugasgiant', ['gravity', 'cosmic']), ('fugasgiant2', ['gravity', 'cosmic']), ('fugasgiant3', ['gravity', 'cosmic']),
    ('fugasgiant4', ['gravity', 'cosmic']), ('fugasgiant5', ['gravity', 'cosmic']),
    ('tentacle', ['eldritch', 'flesh']), ('futentaclet10', ['eldritch', 'flesh']),
    ('asteroids', ['cosmic', 'earth']),
])

# audit.md 6.9: no wild farmables at all in the merged data (verified against biome placeables), plus asteroid fields.
# Moons that FU gives plants (moon_volcanic, moon_shadow, crystalmoon, icemoon, metallicmoon) keep plants.
NO_PLANT = ['arctic', 'barren', 'cyberspace', 'fugasgiant', 'fugasgiant2', 'fugasgiant3', 'fugasgiant4', 'fugasgiant5',
            'futentaclet10', 'moon', 'moon_desert', 'moon_stone', 'moon_toxic', 'tentacle', 'asteroids']

# Primary-biome fallback: every planet type id is also a biome id of the same name; these are the extra ones.
BIOME = OD([
    ('autumnforest', ['verdant', 'earth']), ('aliendesert', ['arid', 'eldritch']), ('alienforest', ['verdant', 'eldritch']),
    ('birchforest', ['verdant']), ('pineforest', ['verdant', 'ice']), ('snowyforest', ['ice', 'verdant']), ('taiga', ['ice', 'verdant']),
    ('flowerforest', ['verdant', 'light']), ('rainbowforest', ['light', 'crystal']), ('cloudforest', ['verdant', 'aquatic']),
    ('hauntedforest', ['shadow', 'eldritch']), ('hauntedgraveyard', ['shadow', 'eldritch']), ('deadwood', ['shadow', 'earth']),
    ('corruptedforest', ['eldritch', 'shadow']), ('primevalforest', ['verdant', 'temporal']), ('meadow', ['verdant', 'light']),
    ('swamp', ['slime', 'poison']), ('murkyswamp', ['slime', 'poison']), ('blackslimebog', ['slime', 'tar']),
    ('crystalswamp', ['crystal', 'slime']), ('crystaldesert', ['crystal', 'arid']), ('crystalplain', ['crystal']), ('prism', ['crystal', 'light']),
    ('energyorbforest', ['electric', 'light']), ('supermatterzone', ['cosmic', 'radiation']), ('wartfield', ['flesh', 'poison']),
    ('goreforest', ['flesh']), ('bloodgulch', ['flesh']), ('bloodstonefield', ['flesh', 'earth']), ('cellfield', ['flesh', 'slime']),
    ('hellhive', ['flesh', 'eldritch']), ('ffhive', ['flesh', 'eldritch']), ('futentacle', ['eldritch', 'flesh']),
    ('elder', ['eldritch']), ('eyepatch', ['eldritch', 'flesh']), ('bones', ['flesh', 'shadow']),
    ('tar', ['tar']), ('pitchfield', ['tar', 'fire']), ('hellfirefield', ['fire', 'eldritch']), ('sulphuricmagma', ['fire', 'poison']),
    ('sulphuricplain', ['poison', 'earth']), ('icefire', ['ice', 'fire']), ('ashgarden', ['fire', 'earth']),
    ('steamspring', ['aquatic', 'fire']), ('hotsprings', ['aquatic', 'fire']), ('spring', ['aquatic', 'verdant']),
    ('oasis', ['aquatic', 'arid']), ('desertoasis', ['aquatic', 'arid']), ('dryriverbed', ['arid', 'earth']), ('finesand', ['arid']),
    ('reddesert', ['arid', 'fire']), ('badlands', ['arid', 'earth']), ('calichefield', ['arid', 'earth']), ('cactiplace', ['arid', 'verdant']),
    ('estuary', ['aquatic', 'verdant']), ('breakwater', ['aquatic']), ('corrupt', ['eldritch']), ('corruptmoon', ['eldritch', 'cosmic']),
    ('mushroom', ['fungal']), ('bioluminescence', ['fungal', 'light']), ('giantflowers', ['verdant', 'light']),
    ('fieldofbracken', ['verdant']), ('blisterbushfield', ['poison', 'flesh']), ('irradiatedwaste', ['radiation']), ('biowastes', ['radiation', 'poison']),
    ('wastelandmini', ['radiation', 'industrial']), ('metalworks', ['industrial']), ('metalhive', ['industrial', 'electric']),
    ('metaljungle', ['industrial', 'verdant']), ('parkinglot', ['industrial']), ('rust', ['industrial', 'earth']),
    ('precursorsurface', ['temporal', 'cosmic']), ('magicsnowland', ['ice', 'light']), ('glacial', ['ice']), ('ice', ['ice']),
    ('alpine', ['earth', 'ice']), ('highlands', ['earth']), ('colourful', ['light', 'crystal']), ('icepines', ['ice', 'verdant']),
    ('orchardapple', ['verdant']), ('orchardcherry', ['verdant']), ('orchardpeach', ['verdant']), ('orchardpear', ['verdant']),
    # instance / non-celestial world types
    ('outpost', ['industrial', 'light']), ('museum', ['temporal', 'light']), ('playerstation', ['industrial', 'cosmic']),
    ('lunarbase', ['cosmic', 'industrial']), ('protectorate', ['light', 'industrial']), ('ancientgateway', ['temporal', 'cosmic']),
    ('ship', ['industrial', 'cosmic']), ('shipworld', ['industrial', 'cosmic']),
])
# Substring fallback for anything else (instance names, modded biomes). First match wins.
KEYWORDS = [
    ['shoggoth', ['eldritch', 'flesh']], ['tentacle', ['eldritch', 'flesh']], ['cultist', ['eldritch']], ['elder', ['eldritch']],
    ['precursor', ['temporal']], ['ancient', ['temporal', 'earth']], ['time', ['temporal']],
    ['magma', ['fire', 'earth']], ['volcan', ['fire', 'earth']], ['lava', ['fire']], ['infern', ['fire']], ['fire', ['fire']],
    ['frost', ['ice']], ['snow', ['ice']], ['ice', ['ice']], ['arctic', ['ice']], ['penguin', ['ice']],
    ['toxic', ['poison']], ['poison', ['poison']], ['sulphur', ['poison']],
    ['radi', ['radiation']], ['nuclear', ['radiation']],
    ['electric', ['electric']], ['cyber', ['electric', 'industrial']], ['tech', ['industrial', 'electric']],
    ['night', ['shadow']], ['dark', ['shadow']], ['shadow', ['shadow']], ['haunt', ['shadow', 'eldritch']], ['ninja', ['shadow']],
    ['crystal', ['crystal']], ['prism', ['crystal']], ['fung', ['fungal']], ['mushroom', ['fungal']], ['shroom', ['fungal']],
    ['slime', ['slime']], ['tar', ['tar']], ['blood', ['flesh']], ['gore', ['flesh']], ['flesh', ['flesh']],
    ['ocean', ['aquatic']], ['sea', ['aquatic']], ['water', ['aquatic']], ['hydro', ['aquatic']], ['reef', ['aquatic']],
    ['desert', ['arid']], ['sand', ['arid']], ['pyramid', ['arid', 'temporal']],
    ['jungle', ['verdant', 'poison']], ['forest', ['verdant']], ['garden', ['verdant', 'light']], ['fae', ['verdant', 'light']],
    ['moon', ['cosmic', 'earth']], ['lunar', ['cosmic', 'earth']], ['space', ['cosmic']], ['star', ['cosmic']], ['sky', ['cosmic', 'light']],
    ['asteroid', ['cosmic', 'earth']], ['gravity', ['gravity']],
    ['cave', ['earth']], ['mine', ['earth', 'industrial']], ['ruin', ['earth', 'temporal']], ['temple', ['temporal', 'light']],
    ['station', ['industrial', 'cosmic']], ['ship', ['industrial', 'cosmic']], ['base', ['industrial']], ['facility', ['industrial']],
    ['lab', ['industrial', 'radiation']], ['city', ['industrial']], ['fort', ['earth', 'industrial']], ['arena', ['earth', 'flesh']],
    ['mission', ['industrial']], ['vault', ['temporal', 'crystal']],
]

# buffs.md 11.3 flavours. detect = data for the recipe pipeline (D2): a recipe's flavours are every flavour whose
# rules match its ORIGINAL recipe (inputs before squashing, output name, station, FU effects). Score = number of
# matched rule groups; take the highest-scoring flavour as primary, others as secondary. flavourOrder breaks ties.
FLAVOURS = OD([
    ('hearty', {'pool': ['core_health', 'core_defense', 'def_knockback', 'sus_regen'],
                'detect': {'anyTypes': ['meat', 'fish'], 'minTypeCount': {'starch': 2},
                           'nameKeywords': ['stew', 'pie', 'roast', 'steak', 'burger', 'feast', 'casserole', 'meal', 'dumpling', 'curry', 'chowder', 'goulash']}}),
    ('savory', {'pool': ['core_damage', 'core_health', 'off_primary'],
                'detect': {'allTypes': ['meat', 'vegetable'],
                           'nameKeywords': ['grill', 'kebab', 'skewer', 'sandwich', 'taco', 'burrito', 'wrap', 'noodle', 'ramen', 'sushi', 'pizza']}}),
    ('fresh', {'pool': ['sus_regen', 'sus_healbonus', 'en_regen', 'mob_speed'],
               'detect': {'anyTypes': ['fruit', 'vegetable'], 'noTypes': ['meat', 'fish'],
                          'nameKeywords': ['salad', 'juice', 'smoothie', 'slaw', 'salsa', 'gazpacho', 'fresh']}}),
    ('baked', {'pool': ['core_health', 'env_hunger', 'def_contact'],
               'detect': {'items': ['bread', 'dunebun', 'flour', 'dough', 'toast'],
                          'nameKeywords': ['bread', 'pie', 'cake', 'muffin', 'cookie', 'bun', 'toast', 'pizza', 'pastry', 'donut', 'tart',
                                           'pancake', 'waffle', 'loaf', 'crumble', 'scone', 'bagel', 'croissant', 'biscuit', 'cupcake']}}),
    ('spicy', {'pool': ['off_el_fire', 'def_res_fire', 'proc_burn', 'env_cold'],
               'detect': {'items': ['chili', 'avikanspices', 'ignuschili', 'hellfireplant'],
                          'fuEffects': ['burning', 'nova', 'fireblock1', 'lavaimmunity', 'heatimmunity', 'fireStatusImmunity', 'frozenburning'],
                          'nameKeywords': ['spicy', 'chili', 'hot', 'curry', 'pepper', 'fire', 'flame', 'inferno', 'salsa']}}),
    ('frozen', {'pool': ['def_res_ice', 'env_heat', 'off_el_ice', 'proc_chill'],
                'detect': {'items': ['fusnowberry', 'snowball', 'ice', 'liquidnitrogen'],
                           'fuEffects': ['iceblock1', 'iceblock2', 'liquidnitrogenimmunity', 'coldimmunity', 'ffextremecoldimmunityicon'],
                           'nameKeywords': ['ice cream', 'icecream', 'frozen', 'snow', 'sorbet', 'popsicle', 'chilled', 'frost', 'slush', 'iced', 'gelato']}}),
    ('sweet', {'pool': ['en_max', 'en_regen', 'mob_speed', 'mob_jump'],
               'detect': {'anyTypes': ['sweetener'], 'items': ['sugar', 'caramel', 'chocolate'],
                          'fuEffects': ['sugar_food', 'fruit_dessert', 'plant_dessert', 'fruit_dairy_dessert', 'dairy_dessert'],
                          'nameKeywords': ['candy', 'jam', 'cake', 'dessert', 'sweet', 'sugar', 'caramel', 'chocolate', 'fudge', 'syrup', 'jelly', 'pudding', 'cupcake', 'donut']}}),
    ('caffeinated', {'pool': ['off_atkspeed', 'off_chargespeed', 'en_delay', 'mob_speed'],
                     'detect': {'items': ['coffeebeans', 'cocoa'], 'stations': ['coffee'],
                                'fuEffects': ['strongcoffee1', 'strongcoffee2', 'strongcoffee3', 'strongcoffee4'],
                                'nameKeywords': ['coffee', 'cocoa', 'espresso', 'latte', 'mocha', 'cappuccino', 'americano', 'macchiato', 'cola']}}),
    ('boozy', {'pool': ['core_damage', 'off_knockback', 'def_res_all', 'sit_lowhp_self'],
               'detect': {'stations': ['fermenter', 'distillery', 'winepress', 'mashingtun'],
                          'fuEffects': ['booze', 'booze2', 'booze3', 'goldmead', 'larvalmead'],
                          'nameKeywords': ['beer', 'ale', 'wine', 'rum', 'vodka', 'whisky', 'whiskey', 'mead', 'cider', 'schnapps', 'sake', 'gin', 'brandy', 'liqueur', 'spirits', 'stout', 'lager']}}),
    ('dairy', {'pool': ['core_defense', 'def_knockback', 'def_res_physical'],
               'detect': {'items': ['milk', 'liquidmilk', 'milkcarton', 'cheese', 'fubutter'],
                          'fuEffects': ['dairy_food', 'sourmilk'],
                          'nameKeywords': ['cheese', 'milk', 'butter', 'cream', 'yogurt', 'yoghurt']}}),
    ('honeyed', {'pool': ['sus_regen', 'sus_healbonus', 'shd_barrier'],
                 'detect': {'itemPatterns': ['honeyjar$', 'comb$', '^honey'],
                            'fuEffects': ['honeyheal1', 'honeyheal2', 'honeyheal3', 'honeyheal4', 'honeyheal5', 'fedhoney'],
                            'nameKeywords': ['honey', 'mead', 'nectar']}}),
    ('seafood', {'pool': ['env_breathmax', 'mob_swim', 'sus_tidal', 'def_res_ice'],
                 'detect': {'anyTypes': ['fish'], 'items': ['kelp', 'coralcreep', 'reefpod', 'rawfish', 'fulobster', 'whitespineshell'],
                            'fuEffects': ['fish_food', 'swimboost2', 'swimboostcola', 'breathprotectionvehicle'],
                            'nameKeywords': ['fish', 'sushi', 'lobster', 'crab', 'kelp', 'seaweed', 'reef', 'coral', 'chowder', 'bisque', 'shrimp', 'calamari']}}),
    ('fungal', {'pool': ['def_dot', 'def_res_poison', 'env_glow', 'sus_regen_still'],
                'detect': {'anyTypes': ['fungus'], 'items': ['shroom'], 'itemPatterns': ['shroom'],
                           'fuEffects': ['glow', 'ghostlyglow', 'glowpurple2'],
                           'nameKeywords': ['mushroom', 'shroom', 'fungus', 'truffle', 'spore']}}),
    ('toxic', {'pool': ['off_el_poison', 'def_res_poison', 'proc_poison'],
               'detect': {'items': ['toxictop', 'liquidpoison', 'toxicwaste'],
                          'fuEffects': ['weakpoison', 'poisonimmunitycrystal', 'fupoisonresistance', 'fupoisonresistance2', 'fupoisonresistance3', 'poisonblock', 'cattlepoison'],
                          'nameKeywords': ['toxic', 'poison', 'venom', 'acid', 'sludge']}}),
    ('gross', {'pool': ['env_madness', 'def_dot', 'def_res_poison', 'uti_loot'],
               'detect': {'items': ['fupest', 'pussplum', 'wartweed', 'rottenfood', 'boneboo', 'eggshoot', 'tentacleproduce'],
                          'fuEffects': ['madnessgain', 'madnessgain05', 'madnessgain2', 'madnessgain3', 'insanity', 'insanity2', 'insanitynew', 'pusimmunity'],
                          'nameKeywords': ['rot', 'offal', 'pus', 'bug', 'pest', 'putrid', 'plague', 'gross', 'awful', 'sewer', 'fetus', 'brain', 'eyeball', 'mystery', 'murder']}}),
    ('mineral', {'pool': ['core_defense', 'def_res_electric', 'def_res_physical', 'en_max'],
                 'detect': {'itemPatterns': ['ore$', 'bar$', 'radien$', '^moon(rock|stone|dust)$', 'crystal$'],
                            'items': ['lead', 'fu_carbon', 'fu_salt', 'liquidoil', 'liquidfuel', 'robosnax'],
                            'fuEffects': ['robot_food', 'herb_robo_meal', 'heal_radien1'],
                            'nameKeywords': ['robo', 'bolt', 'circuit', 'mineral', 'rock', 'metal', 'byte', 'kb', 'gb', 'oil']}}),
    ('exotic', {'pool': ['off_el_cosmic', 'off_el_shadow', 'uti_research', 'def_res_cosmic'],
                'detect': {'items': ['phasematter', 'violiroot', 'phasefruit', 'liquidelderfluid', 'liquidaether', 'aetherdust', 'solarium', 'essence', 'voidcrystal'],
                           'itemPatterns': ['^aether', 'elder', 'precursor', 'phase', 'void'],
                           'fuEffects': ['futimewarp', 'cosmicaura', 'shadowaura', 'cosmicblock2', 'cosmicblock3', 'fucosmicresistance', 'entropicward', 'darklightimmunity', 'protoimmunity', 'miracleambrosiacooldown'],
                           'nameKeywords': ['aether', 'precursor', 'phase', 'elder', 'void', 'astral', 'cosmic', 'ambrosia', 'nebula', 'stellar']}}),
])
FLAVOUR_ORDER = ['boozy', 'caffeinated', 'toxic', 'gross', 'exotic', 'mineral', 'frozen', 'spicy', 'honeyed', 'dairy',
                 'seafood', 'fungal', 'sweet', 'baked', 'savory', 'hearty', 'fresh']

# buffs.md 11.3 effect translation. Values: list of buff ids, eat_* ids, or the markers "diet", "tradeoff", "ignore".
FUMAP = OD()
def m(names, val):
    for n in names.split():
        FUMAP[n] = val if isinstance(val, list) else [val]
m('maxhealthscalingboostfood maxhealthboost70 maxhealthboost120', 'core_health')
m('maxenergyscalingboostfood maxenergyboost6 percentenergyboost25', 'en_max')
m('ragefood rage rage30', 'core_damage')
m('defense2 defense3 defense6 defenseboost10 defenseboost60', 'core_defense')
m('runboostfood runboost15 runboost25', 'mob_speed')
m('jumpboostfood jumpboost', 'mob_jump')
m('lowgrav', 'mob_lowgrav')
m('regeneration1 regeneration01 regenerationmiraclegrass', 'sus_regen')
m('thorns', 'shd_thorns')
m('critchance1 critchance2', 'off_critchance')
m('glow ghostlyglow glowpurple2', 'env_glow')
m('fu_pickuprange2', 'uti_pickup')
m('energyregenfu05 energyregenfu10', 'en_regen')
m('swimboost2 swimboostcola', 'mob_swim')
for el in ['physical', 'fire', 'ice', 'electric', 'poison', 'shadow', 'cosmic', 'radioactive']:
    for suf in ['', '2', '3']:
        FUMAP['fu%sresistance%s' % (el, suf)] = ['def_res_' + el]
m('furesistall', 'def_res_all')
m('lavaimmunity fireStatusImmunity heatimmunity', ['env_heat', 'def_res_fire'])
m('coldimmunity liquidnitrogenimmunity ffextremecoldimmunityicon', ['env_cold', 'def_res_ice'])
m('radiationimmunity radiationburnimmunity ffextremeradiationimmunity ffextremeradiationimmunityicon', ['env_rad', 'def_res_radioactive'])
m('shadowimmunity darknessimmunity shadowblock darklightimmunity', ['env_dark', 'def_res_shadow'])
m('insanityimmunity', 'env_madness')
m('pusimmunity biooozeimmunity', 'env_liquid_pus')
m('nofalldamage', 'def_fall')
m('breathprotectionvehicle', 'env_breathdrain')
m('iceblock1 iceblock2', 'def_res_ice')
m('physicalblock', 'def_res_physical')
m('cosmicblock2 cosmicblock3', 'def_res_cosmic')
m('fireblock1', 'def_res_fire')
m('electricblock1', 'def_res_electric')
m('poisonblock poisonimmunitycrystal', 'def_res_poison')
m('sulphuricimmunity sulphuricimmunitywhitespine', 'env_toxic')
m('pressureimmunity', 'env_pressure')
m('protoimmunity', 'env_toxic')
m('iceslipimmunity', 'mob_noslip')
m('slushslowimmunity snowslowimmunity', 'mob_slowimm_snow')
m('slimestickimmunity', 'mob_slowimm_slime')
m('beestingimmunity', 'def_dot')
m('electrified', 'proc_shock')
m('burning nova', 'proc_burn')
m('radioactiveaura', 'proc_radiate')
m('shadowaura', 'proc_mark')
m('cosmicaura', 'proc_cosmic')
m('entropicward', 'def_res_all')
m('futimewarp', 'uti_research')
m('weakpoison slow negativehealth negativehealth5 negativehealth10 negativehealth15 melting cattlepoison sourmilk frozenburning', 'tradeoff')
m('honeyheal1 honeyheal2 honeyheal3 honeyheal4 honeyheal5 heal_tier0 heal_tier1 heal_tier2 heal_tier3 heal_tier4 heal_tier5 heal_1 medkitheal bottledwaterheal redstim heal_radien1 corvexputty fedhoney', 'eat_heal')
m('healingwater', ['eat_heal', 'eat_cleanse'])
m('energy_100', 'eat_energy')
m('madnessgain madnessgain05 madnessgain2 madnessgain3 insanity insanity2 insanitynew', 'eat_madness')
m('booze booze2 booze3 goldmead larvalmead', 'eat_drunk')
m('strongcoffee1 strongcoffee2 strongcoffee3 strongcoffee4', 'eat_rush')
m('nude shadowoverlay', 'eat_novelty')
m('madnessloss', 'env_madness')
m('hylotlartifact miracleambrosiacooldown', 'ignore')
m('dontstarve nodamagedummy noenergyregendummy energy_negative_100_hidden cultistshieldAlwaysHidden', 'ignore')
DIET = ('plant_food fruit_food meat_raw meat_cooked meatc_plant_meal plant_dessert cake_meal fruit_dairy_dessert fish_plant_meal fish_food '
        'meat_plant bacon_pancakes_meal plant_dairy_meal dairy_food fruit_cake_meal frenchtoast_meal plant_dairy_dessert pearlpea_pancakes_meal '
        'meatc_fruit_meal fruit_dairy_meal fish_fruit_meal cheeseburger_meal meat_plant_dairy_meal meatr_dairy_dessert dairy_dessert '
        'fishinabone_meal herb_robo_meal meat_plant_fruit_meal fruit_pancakes_meal meatc_fruit_dairy_meal meat_plant_dairy_dessert '
        'fish_plant_dairy_meal meat_plant_cake_meal fruit_dessert sugar_food robot_food')
m(DIET, 'diet')

ONEAT_VALUES = OD([
    ('honeyheal1', 10), ('honeyheal2', 15), ('honeyheal3', 20), ('honeyheal4', 25), ('honeyheal5', 30),
    ('heal_tier0', 5), ('heal_tier1', 10), ('heal_tier2', 15), ('heal_tier3', 20), ('heal_tier4', 25), ('heal_tier5', 30),
    ('heal_1', 10), ('medkitheal', 30), ('bottledwaterheal', 5), ('healingwater', 10), ('redstim', 20), ('heal_radien1', 10),
    ('corvexputty', 15), ('fedhoney', 10),
    ('energy_100', 100),
    ('madnessgain05', 5), ('madnessgain', 10), ('madnessgain2', 20), ('madnessgain3', 30), ('insanity', 10), ('insanity2', 20), ('insanitynew', 10),
    ('booze', 60), ('booze2', 120), ('booze3', 180), ('goldmead', 90), ('larvalmead', 90),
    ('strongcoffee1', 30), ('strongcoffee2', 40), ('strongcoffee3', 50), ('strongcoffee4', 60),
    ('nude', 60), ('shadowoverlay', 60),
])

TRADEOFFS = OD([
    ('spicy', ['def_res_ice', 'env_cold']),
    ('frozen', ['def_res_fire', 'mob_speed']),
    ('boozy', ['neg_tipsy', 'core_defense']),
    ('hearty', ['mob_speed', 'mob_jump']),
    ('savory', ['mob_speed', 'mob_jump']),
    ('sweet', ['env_hunger']),
    ('caffeinated', ['core_health', 'en_delay']),
    ('gross', ['sus_healbonus', 'def_dot']),
    ('toxic', ['core_health', 'sus_healbonus']),
    ('exotic', ['env_madness']),
    ('mineral', ['mob_swim', 'mob_jump']),
    # D1 extrapolations (buffs.md 9 gives no row for these)
    ('fresh', ['def_knockback', 'core_defense']),
    ('baked', ['mob_speed', 'env_hunger']),
    ('dairy', ['mob_speed']),
    ('honeyed', ['env_hunger']),
    ('seafood', ['def_res_electric', 'def_res_fire']),
    ('fungal', ['def_res_radioactive', 'def_res_fire']),
])

def check(ids):
    for i in ids:
        assert i in BUFFS, i

for t, f in FAVOURED.items():
    check(f)
for f in FLAVOURS.values():
    check(f['pool'])
for v in FUMAP.values():
    check([x for x in v if x not in ('diet', 'tradeoff', 'ignore')])
for v in TRADEOFFS.values():
    check(v)
    for x in v:
        assert BUFFS[x]['negative'], x
for k, v in list(PLANET.items()) + list(BIOME.items()):
    for t in v:
        assert t in THEMES, (k, t)

# coverage of planet types in the merged data
files = pickle.load(open('/tmp/claude-1000/s/368780764203/scratchpad/audit/db.pkl', 'rb'))
pt = files['/terrestrial_worlds.config'][1]['planetTypes']
missing = [k for k in pt if k not in PLANET]
assert not missing, missing

doc = OD()
doc['//'] = ('cook themes (agent D1). Sources: buffs.md 11 (themes, flavours, effect translation), 9 (trade-offs), '
             'audit.md 6.9 and the merged FU terrestrial_worlds.config (planet types). See doc/cooking-overhaul/data.md.')
doc['themes'] = OD((k, OD([('name', v[0]), ('color', v[1])])) for k, v in THEMES.items())
doc['planetThemes'] = PLANET
doc['primaryThemeWeight'] = 1.5
doc['noPlantPlanetTypes'] = NO_PLANT
doc['nonCelestialHasPlants'] = False
doc['biomeThemes'] = BIOME
doc['biomeKeywordThemes'] = KEYWORDS
doc['defaultThemes'] = ['earth']
doc['themeElement'] = OD((k, v[2]) for k, v in THEMES.items())
doc['themeElementFallback'] = {'light': ['cosmic', 'physical']}
doc['themeOpposite'] = OD((k, v[3]) for k, v in THEMES.items())
doc['favoured'] = OD((k, FAVOURED[k]) for k in THEMES)
doc['flavours'] = FLAVOURS
doc['flavourOrder'] = FLAVOUR_ORDER
doc['defaultFlavour'] = {'food': 'hearty', 'drink': 'fresh'}
doc['fuEffectMap'] = FUMAP
doc['fuEffectPatterns'] = [['_meal$', 'diet'], ['_dessert$', 'diet'], ['_food$', 'diet'], ['^meat_', 'diet'],
                           ['^negativehealth', 'tradeoff'], ['^honeyheal', 'eat_heal'], ['^heal_', 'eat_heal'],
                           ['^madnessgain', 'eat_madness'], ['^booze', 'eat_drunk'], ['^strongcoffee', 'eat_rush']]
doc['onEatValues'] = ONEAT_VALUES
doc['tradeoffs'] = TRADEOFFS
doc['tradeoffFallback'] = 'Negative resistance of the element of the recipe planet\'s primary theme\'s opposite (themeOpposite -> themeElement -> def_res_<element>).'
doc['glassCannon'] = {'chance': 0.05, 'negative': 'core_defense', 'bonus': 'core_damage',
                      '//': 'buffs.md 9 "glass cannon (any, rare)": a trade-off slot of any flavour may roll -defense, its refund going to core_damage.'}

json.dump(doc, open(OUT, 'w'), indent=2)
open(OUT, 'a').write('\n')
print('themes ok', len(PLANET), 'planet types', len(BIOME), 'biomes', len(FUMAP), 'fu effects')
