#!/usr/bin/env python3
# Generates assets/cook/cook/buffs.config from the tables of doc/cooking-overhaul/buffs.md (agent D1).
import json, collections

OUT = '/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/cook/cook/buffs.config'

ELEMENTS = ['physical', 'fire', 'ice', 'electric', 'poison', 'shadow', 'cosmic', 'radioactive']
ELNAME = {e: e.capitalize() for e in ELEMENTS}
# themes whose element (buffs.md 11.2) is e; light counts for cosmic and physical
EL_THEMES = {
    'physical': ['earth', 'gravity', 'flesh', 'light'],
    'fire': ['fire', 'arid', 'tar'],
    'ice': ['ice', 'aquatic'],
    'electric': ['electric', 'industrial'],
    'poison': ['poison', 'verdant', 'fungal', 'slime'],
    'shadow': ['shadow', 'eldritch'],
    'cosmic': ['cosmic', 'crystal', 'temporal', 'light'],
    'radioactive': ['radiation'],
}
EL_PROC = {'fire': 'proc_burn', 'ice': 'proc_chill', 'electric': 'proc_shock', 'poison': 'proc_poison',
           'shadow': 'proc_mark', 'cosmic': 'proc_cosmic', 'radioactive': 'proc_radiate', 'physical': 'proc_bleed'}

B = collections.OrderedDict()

def P(s):
    return s.split() if s else []

def stat(name, op='value', scale=1):
    return {'kind': 'stat', 'stat': name, 'op': op, 'scale': scale}

def hook(id_):
    return {'kind': 'hook', 'hook': id_}

def effect(id_):
    return {'kind': 'effect', 'effect': 'cook_' + id_, 'stat': 'cook_' + id_}

def add(id_, name, group, unit, cost, cap, mode, pools, themes, apply, desc, descNeg='auto',
        hardCap=None, negative=None, signature=False, **extra):
    e = collections.OrderedDict()
    e['name'] = name
    e['group'] = group
    e['unit'] = unit
    e['cost'] = cost
    e['cap'] = cap
    e['hardCap'] = hardCap
    e['mode'] = mode
    e['pools'] = P(pools) if isinstance(pools, str) else pools
    e['themes'] = P(themes) if isinstance(themes, str) else themes
    e['signature'] = signature
    if negative is None:
        negative = default_negative(id_, group, mode)
    e['negative'] = negative
    e['desc'] = desc
    if descNeg == 'auto':
        descNeg = auto_neg(desc)
    if not negative:
        descNeg = None
    e['descNeg'] = descNeg
    e['apply'] = apply if isinstance(apply, list) else [apply]
    for k, v in extra.items():
        e[k] = v
    B[id_] = e

def auto_neg(desc):
    if desc is None:
        return None
    if desc.startswith('+'):
        return '-' + desc[1:]
    if desc.startswith('-'):
        return '+' + desc[1:]
    return None

# buffs.md section 9: every positive L-mode stat of sections 1-7 can be a trade-off, except dodge, crit,
# the hard-capped movement stats and section 8. D1 judgement: also excluded where the negative has no
# sensible meaning (on-kill / on-hit rewards, shields, procs, regen-in-a-situation, flat T/S effects).
NO_NEG = {
    'off_critchance', 'off_critdmg', 'def_dodge', 'mob_lowgrav',
    'sus_onkill', 'sus_onhit', 'en_onhurt', 'en_still', 'en_calm', 'en_onkill',
    'shd_barrier', 'shd_onkill', 'shd_onhit', 'shd_overheal', 'shd_thorns',
    'mob_postkill', 'mob_posthurt', 'proc_lifeleech', 'sus_photosynth', 'sus_tidal',
    'sus_regen_still', 'sus_regen_ooc', 'sit_crowd', 'sit_momentum', 'sit_ramp', 'sit_shielded',
    'def_iframes', 'off_secpower', 'en_techcost',
}

def default_negative(id_, group, mode):
    if mode != 'L':
        return False
    if group in ('utility', 'oneat', 'tradeoff'):
        return False
    if id_ in NO_NEG:
        return False
    return True

# ------------------------------------------------------------------ 1 core
add('core_health', 'Max Health', 'core', '%', 1.0, 150, 'L', 'F R U Ra L M', 'flesh',
    stat('maxHealth', 'effectiveMultiplier', 0.01), '+{v}% Max Health')
add('core_damage', 'Damage', 'core', '%', 1.0, 150, 'L', 'F R U Ra L M', [],
    stat('powerMultiplier', 'effectiveMultiplier', 0.01), '+{v}% Damage',
    notes='powerMultiplier already scales re weapon damage, so no reFood_damage apply (the re bridge ignores it; R2a).')
add('core_defense', 'Defense', 'core', '%', 1.0, 150, 'L', 'F R U Ra L M', 'earth',
    hook('core_defense'), '+{v}% Defense',
    notes='Not linear: incoming damage x 1/(1+d), d = total/100. foodhooks sets reDamageTaken = 1/(1+d)-1 '
          '(clamp d >= -0.9). +100% defense is worth exactly +100% health.')

# ------------------------------------------------------------------ 2.1 weapon stats (re bridge)
def wpn(id_, name, unit, cost, cap, hard, pools, themes, restat, desc, scale=0.01, **kw):
    add(id_, name, 'weapon', unit, cost, cap, kw.pop('mode', 'L'), pools, themes,
        stat('reFood_' + restat, 'value', scale), desc, hardCap=hard, **kw)

wpn('off_primary', 'Primary Damage', '%', 0.7, 150, None, 'F R U Ra M', 'flesh earth', 'primaryDamage', '+{v}% Primary Damage')
wpn('off_basic', 'Uncharged Attack Damage', '%', 0.6, 150, None, 'R U Ra', 'earth flesh', 'basicDamage', '+{v}% Uncharged Attack Damage')
wpn('off_charged', 'Charged Attack Damage', '%', 0.5, 200, None, 'R U Ra', 'gravity temporal', 'chargedDamage', '+{v}% Charged Attack Damage')
wpn('off_secondary', 'Secondary Damage', '%', 0.6, 200, None, 'F R U Ra', 'cosmic electric', 'secondaryDamage', '+{v}% Secondary Ability Damage')
wpn('off_secpower', 'Secondary Power', '%', 0.8, 75, 100, 'R Ra L', 'cosmic eldritch', 'secondaryPower', '+{v}% Secondary Effect Power')
wpn('off_seccost', 'Secondary Energy Cost', '%', 1.2, 40, 60, 'R Ra L', 'electric cosmic', 'secondaryCost',
    '-{v}% Secondary Energy Cost', scale=-0.01, descNeg='+{v}% Secondary Energy Cost',
    notes='Displayed as a reduction: +v means cost x (1 - v/100), hence scale -0.01.')
wpn('off_atkspeed', 'Attack Speed', '%', 1.5, 40, 60, 'F R U Ra L', 'electric temporal', 'attackSpeed', '+{v}% Attack Speed')
wpn('off_chargespeed', 'Charge Speed', '%', 0.8, 75, 100, 'F R U Ra', 'temporal', 'chargeSpeed', '+{v}% Charge Speed')
wpn('off_knockback', 'Knockback Dealt', '%', 0.15, 200, None, 'F R U M', 'gravity', 'knockback', '+{v}% Knockback')
wpn('off_size', 'Weapon Size', '%', 0.3, 75, 120, 'R U Ra', 'crystal gravity', 'size', '+{v}% Weapon and Projectile Size')
wpn('off_projspeed', 'Projectile Speed', '%', 0.15, 100, None, 'R U', 'industrial electric', 'projectileSpeed', '+{v}% Projectile Speed')
wpn('off_projlife', 'Projectile Range', '%', 0.2, 75, None, 'R U', 'cosmic industrial', 'projectileLifetime', '+{v}% Projectile Range')
wpn('off_pierce', 'Penetration', '+1', 30, 1, 2, 'Ra L', 'crystal industrial', 'pierce', '+{v} Penetration',
    scale=1, mode='S', signature=True, integer=True, negative=False, descNeg=None,
    notes='Legendary signature. Integer S stat: +1 at 25% of gauge, +2 at 75%.')
wpn('off_bounce', 'Bouncing Projectiles', '+1', 15, 2, 3, 'Ra L', 'slime crystal', 'bounces', '+{v} Projectile Bounces',
    scale=1, mode='S', integer=True, negative=False, descNeg=None)
add('off_critchance', 'Critical Chance', 'weapon', 'pp', 3.0, 25, 'L', 'F R U Ra L M', 'shadow',
    [hook('off_critchance'), stat('critChance', 'value', 1)], '+{v}% Critical Chance', hardCap=35,
    notes='re weapons roll crits in the hook (computeDamage); FU weapons read critChance (integer percent, crits.lua).')
add('off_critdmg', 'Critical Damage', 'weapon', '%', 0.5, 100, 'L', 'R U Ra L', 'shadow',
    [hook('off_critdmg'), stat('critDamage', 'value', 0.01)], '+{v}% Critical Damage', hardCap=200,
    notes='FU critDamage is a fraction (0.10 = +10%).')
wpn('off_energygain', 'Energy per Hit', '%', 0.8, 75, 100, 'F R U Ra', 'electric', 'energyGain', '+{v}% Energy Gained per Hit')
wpn('off_ammo', 'Ammo Capacity', '%', 0.3, 100, None, 'R U', 'industrial', 'ammoMax', '+{v}% Ammo Capacity')

# ------------------------------------------------------------------ 2.2 elemental
for el in ELEMENTS:
    add('off_el_' + el, ELNAME[el] + ' Damage', 'element', '%', 0.4, 150, 'L', 'F R U Ra L M', EL_THEMES[el],
        hook('off_el_' + el), '+{v}% ' + ELNAME[el] + ' Damage', element=el,
        notes='re weapons only: computeDamage when atk.element == "%s".' % el)
for el in ELEMENTS:
    add('off_anti_' + el, 'Damage vs ' + ELNAME[el] + ' Enemies', 'antielement', '%', 0.3, 150, 'L', 'R U Ra M',
        EL_THEMES[el], hook('off_anti_' + el), '+{v}% Damage vs ' + ELNAME[el] + ' Enemies', element=el,
        notes='Target element affinity (SPEC anti-element). Themed like the element: a planet\'s creatures tend to share it.')

# ------------------------------------------------------------------ 2.3 situational
SIT = [
    ('sit_creatures', 'vs Creatures', 0.5, 100, 'F R U Ra M', 'verdant flesh', '+{v}% Damage vs Creatures'),
    ('sit_npcs', 'vs NPCs', 0.5, 100, 'R U Ra', 'industrial', '+{v}% Damage vs Hostile NPCs'),
    ('sit_bosses', 'vs Bosses', 0.8, 60, 'R Ra L', 'eldritch temporal', '+{v}% Damage vs Bosses'),
    ('sit_fullhp_self', 'At Full Health', 0.5, 100, 'R U Ra', 'light crystal', '+{v}% Damage while at full HP'),
    ('sit_lowhp_self', 'Desperation', 0.35, 150, 'R U Ra M', 'flesh fire', '+{v}% Damage while below 30% HP'),
    ('sit_fresh_target', 'Opener', 0.4, 150, 'R U Ra', 'crystal ice', '+{v}% Damage vs enemies above 90% HP'),
    ('sit_execute', 'Executioner', 0.5, 100, 'R U Ra M', 'shadow flesh', '+{v}% Damage vs enemies below 30% HP'),
    ('sit_close', 'Close Quarters', 0.5, 100, 'R U Ra M', 'earth flesh', '+{v}% Damage within 5 blocks'),
    ('sit_far', 'Long Range', 0.5, 100, 'R U Ra', 'cosmic aquatic', '+{v}% Damage beyond 15 blocks'),
    ('sit_airborne', 'Aerial', 0.4, 100, 'R U Ra', 'gravity cosmic', '+{v}% Damage while airborne'),
    ('sit_grounded', 'Grounded', 0.3, 100, 'R U', 'earth', '+{v}% Damage while on the ground'),
    ('sit_still', 'Steady Aim', 0.4, 100, 'R U Ra', 'crystal earth', '+{v}% Damage while standing still'),
    ('sit_moving', 'On the Move', 0.5, 80, 'R U Ra', 'arid electric', '+{v}% Damage while running'),
    ('sit_night', 'Nocturnal', 0.4, 100, 'R U Ra M', 'shadow fungal', '+{v}% Damage at night or underground'),
    ('sit_day', 'Diurnal', 0.4, 100, 'R U Ra M', 'light verdant arid', '+{v}% Damage in daylight'),
    ('sit_liquid', 'Submerged', 0.3, 120, 'R U Ra M', 'aquatic slime tar', '+{v}% Damage while in liquid'),
    ('sit_firsthit', 'Ambush', 0.4, 150, 'R U Ra', 'shadow', '+{v}% Damage on the first hit on each enemy'),
    ('sit_alone', 'Duelist', 0.4, 100, 'R U Ra', 'shadow ice', '+{v}% Damage when no other enemy is within 12 blocks'),
    ('sit_debuffed', 'Opportunist', 0.5, 100, 'R U Ra', 'ice poison', '+{v}% Damage vs slowed, frozen, feared, marked or burning enemies'),
    ('sit_fullenergy', 'Overclock', 0.4, 100, 'R U Ra', 'electric industrial', '+{v}% Damage while energy is above 80%'),
    ('sit_hazard', 'Hazard Fighter', 0.3, 120, 'R U Ra M', 'radiation fire ice', '+{v}% Damage in a hazardous biome or weather'),
    ('sit_shielded', 'Bulwark', 0.4, 100, 'Ra', 'crystal', '+{v}% Damage while a food barrier is up'),
]
for id_, nm, cost, cap, pools, th, desc in SIT:
    add(id_, nm, 'situational', '%', cost, cap, 'L', pools, th, hook(id_), desc)
add('sit_crowd', 'Crowd Fighter', 'situational', '%/enemy', 2.0, 10, 'L', 'R Ra', 'eldritch flesh', hook('sit_crowd'),
    '+{v}% Damage per enemy within 8 blocks (max 5)', stacksMax=5)
add('sit_momentum', 'Momentum', 'situational', '%/stack', 2.0, 10, 'L', 'R Ra L', 'fire electric', hook('sit_momentum'),
    '+{v}% Damage per kill in the last 10 s (max 5)', stacksMax=5)
add('sit_ramp', 'Relentless', 'situational', '%/stack', 2.5, 5, 'L', 'R Ra', 'electric industrial', hook('sit_ramp'),
    '+{v}% Damage per consecutive hit on the same target (max 10)', stacksMax=10)

# ------------------------------------------------------------------ 2.4 procs
PROC = [
    ('proc_burn', 'Ignite', 1.2, 30, 'F R U Ra M', 'fire', '{v}% chance to Ignite (30% of hit over 3 s)'),
    ('proc_chill', 'Chill', 1.0, 30, 'F R U Ra M', 'ice', '{v}% chance to Chill (20% slow for 2 s)'),
    ('proc_freeze', 'Freeze', 3.0, 15, 'Ra L', 'ice', '{v}% chance to Freeze for 0.5 s'),
    ('proc_shock', 'Shock', 1.5, 30, 'F R U Ra M', 'electric', '{v}% chance to Shock a nearby enemy (40% of hit)'),
    ('proc_poison', 'Envenom', 1.2, 30, 'F R U Ra M', 'poison fungal', '{v}% chance to Poison (4%/s of hit for 5 s, stacks to 5)'),
    ('proc_bleed', 'Bleed', 1.4, 25, 'R U Ra M', 'flesh earth', '{v}% chance to cause Bleeding (50% of hit over 5 s)'),
    ('proc_mark', 'Mark', 1.5, 40, 'R Ra', 'shadow eldritch', '{v}% chance to Mark (+3% damage taken per stack)'),
    ('proc_fear', 'Terrify', 2.5, 30, 'Ra L', 'eldritch shadow', '{v}% chance to Terrify on first hit (flees 2 s)'),
    ('proc_stun', 'Stagger', 2.0, 15, 'R Ra M', 'earth gravity', '{v}% chance to Stagger (0.3 s)'),
    ('proc_radiate', 'Irradiate', 1.5, 25, 'R Ra M', 'radiation', '{v}% chance to Irradiate (+10% damage taken)'),
    ('proc_corrode', 'Corrode', 1.4, 25, 'R Ra M', 'poison tar', '{v}% chance to Corrode (-15% defense for 4 s)'),
    ('proc_entangle', 'Entangle', 2.5, 15, 'Ra M', 'verdant fungal', '{v}% chance to Root for 1 s'),
    ('proc_blind', 'Blind', 2.0, 20, 'Ra', 'light shadow', '{v}% chance to Blind (30% miss for 3 s)'),
    ('proc_sticky', 'Glue', 1.0, 30, 'R U M', 'slime tar', '{v}% chance to Glue (35% slow for 3 s)'),
    ('proc_cosmic', 'Starfall', 2.0, 20, 'Ra L', 'cosmic', '{v}% chance to call Starfall (60% of hit)'),
    ('proc_chain', 'Chain', 2.0, 30, 'Ra L', 'electric', '{v}% chance to Chain to a nearby enemy (50% of hit)'),
    ('proc_energyleech', 'Siphon', 1.0, 25, 'R U Ra', 'electric cosmic', '{v}% chance to gain 1 energy per hit'),
]
for id_, nm, cost, cap, pools, th, desc in PROC:
    add(id_, nm, 'proc', '%', cost, cap, 'C', pools, th, hook(id_), desc, descNeg=None, negative=False)
B['proc_energyleech']['notes'] = 'buffs.md: "+1 energy per hit, per pp" read as a C-mode chance to gain 1 energy per hit.'
add('proc_lifeleech', 'Life Leech', 'proc', '%', 10, 3, 'L', 'Ra L M', 'flesh shadow', hook('proc_lifeleech'),
    'Heal {v}% of damage dealt', descNeg=None,
    notes='Magnitude stat (heal % of damage dealt), so mode L, not C.')

# ------------------------------------------------------------------ 3.1 resistances
for el in ELEMENTS:
    add('def_res_' + el, ELNAME[el] + ' Resistance', 'resistance', '%', 0.35, 60, 'L', 'F R U Ra L M', EL_THEMES[el],
        stat(el + 'Resistance', 'value', 0.01), '+{v}% ' + ELNAME[el] + ' Resistance', hardCap=75, element=el,
        notes='FU resistance stat (1.0 = 100%). hardCap is the food-only total. buffs.md also names P '
              'reDamageTaken_<element>; not applied to avoid double counting with the engine resistance.')
add('def_res_all', 'Elemental Resistance', 'resistance', '%', 1.8, 25, 'L', 'R Ra L', 'crystal light',
    [stat(el + 'Resistance', 'value', 0.01) for el in ELEMENTS if el != 'physical'],
    '+{v}% All Elemental Resistances', hardCap=40)

# ------------------------------------------------------------------ 3.2 conditional defense
DEF = [
    ('def_lowhp', 'Last Stand', 0.35, 150, 'R U Ra M', 'earth flesh', '+{v}% Defense while below 30% HP'),
    ('def_fullhp', 'Pristine', 0.35, 150, 'R U Ra', 'crystal light', '+{v}% Defense while at full HP'),
    ('def_still', 'Brace', 0.4, 120, 'R U Ra', 'earth crystal', '+{v}% Defense while standing still'),
    ('def_moving', 'Evasive', 0.4, 100, 'R U Ra', 'arid verdant', '+{v}% Defense while running'),
    ('def_airborne', 'Aerial Guard', 0.3, 100, 'R U', 'gravity', '+{v}% Defense while airborne'),
    ('def_liquid', 'Tide Guard', 0.3, 120, 'R U M', 'aquatic slime', '+{v}% Defense while in liquid'),
    ('def_projectile', 'Deflection', 0.5, 120, 'R U Ra', 'crystal industrial', '+{v}% Defense vs projectiles'),
    ('def_contact', 'Thick Skin', 0.5, 120, 'R U Ra M', 'earth flesh', '+{v}% Defense vs melee and contact damage'),
    ('def_boss', 'Giant Slayer', 0.6, 80, 'R Ra L', 'temporal eldritch', '+{v}% Defense vs bosses'),
]
for id_, nm, cost, cap, pools, th, desc in DEF:
    add(id_, nm, 'defense', '%', cost, cap, 'L', pools, th, hook(id_), desc,
        notes='Same 1/(1+d) maths as core_defense, only while the condition holds.')
add('def_dot', 'Damage over Time Taken', 'defense', '%', 0.3, 60, 'L', 'R U Ra M', 'fungal poison', hook('def_dot'),
    '-{v}% Damage over Time taken', descNeg='+{v}% Damage over Time taken', notes='Status damage type.')
add('def_hazard_dmg', 'Hazard Damage Taken', 'defense', '%', 0.2, 60, 'L', 'R U M', 'fire earth', hook('def_hazard_dmg'),
    '-{v}% Damage from lava, acid, spikes and falls', descNeg='+{v}% Damage from lava, acid, spikes and falls')
add('def_knockback', 'Knockback Resistance', 'defense', '%', 0.15, 100, 'L', 'F R U M', 'earth gravity',
    [stat('knockbackThreshold', 'baseMultiplier', 0.01), stat('grit', 'value', 0.005)],
    '+{v}% Knockback Resistance',
    notes='knockbackThreshold (base 9) x (1+v/100); grit (knockback x (1-grit)) +0.5 at the 100 cap.')
add('def_fall', 'Fall Damage', 'defense', '%', 0.1, 100, 'L', 'F R U M', 'gravity slime',
    stat('fallDamageMultiplier', 'value', -0.01), '-{v}% Fall Damage', descNeg='+{v}% Fall Damage',
    notes='fallDamageMultiplier base 1.0; 100 at full share means no fall damage (allowed, buffs.md 11.3).')
add('def_statusdur', 'Negative Status Duration', 'defense', '%', 0.4, 50, 'L', 'R U Ra', 'verdant light',
    hook('def_statusdur'), '-{v}% Negative Status Duration', descNeg='+{v}% Negative Status Duration')
add('def_dodge', 'Dodge', 'defense', 'pp', 4.0, 15, 'L', 'R Ra L M', 'arid shadow', hook('def_dodge'),
    '{v}% chance to Dodge attacks', hardCap=20, notes='Rolls reNegateDamage per hit (not for Status damage).')
add('def_flat', 'Thick Hide', 'defense', 'dmg/hit', 12, None, 'T', 'R Ra M', 'earth flesh crystal', hook('def_flat'),
    '-{v} damage taken per hit', descNeg=None, negative=False, tierScale=1.5,
    notes='T mode: the queue total is the food tier; the hook reduces each hit by tierScale x tier. Roll cost = cost x tierScale x tier points.')
add('def_hitcap', 'Unbreakable', 'defense', '', 40, None, 'S', 'L', 'crystal temporal', hook('def_hitcap'),
    'No single hit takes more than 35% of max HP', descNeg=None, signature=True)
add('def_iframes', 'Recovery', 'defense', 's', 150, 0.3, 'L', 'Ra L', 'slime temporal', hook('def_iframes'),
    '+{v} s invulnerability after being hit', notes='buffs.md: 15 pt per 0.1 s.')
add('def_stagger', 'Steadfast', 'defense', '', 12, None, 'S', 'Ra L M', 'earth gravity', stat('stunImmunity', 'value', 1),
    'Immune to stun and stagger', descNeg=None)

# ------------------------------------------------------------------ 3.3 shields
add('shd_barrier', 'Barrier', 'shield', '% max HP', 1.5, 30, 'L', 'R Ra L', 'crystal light cosmic', hook('shd_barrier'),
    'Barrier absorbing {v}% max HP (refills after 8 s unhurt)', descNeg=None,
    notes='Body-side hook using the damageAbsorption resource.')
add('shd_onkill', 'Kill Shield', 'shield', '% max HP', 2.5, 15, 'L', 'R Ra L', 'crystal shadow', hook('shd_onkill'),
    'Gain a {v}% max HP shield per kill (max 50%)', descNeg=None)
add('shd_onhit', 'Hit Shield', 'shield', '% max HP', 8, 3, 'L', 'R Ra', 'crystal electric', hook('shd_onhit'),
    'Gain a {v}% max HP shield per hit (max 20%, once per s)', descNeg=None)
add('shd_block', 'Shield Strength', 'shield', '%', 0.25, 100, 'L', 'R U', 'earth industrial',
    [stat('shieldHealth', 'effectiveMultiplier', 0.01), stat('shieldRegen', 'effectiveMultiplier', 0.01)],
    '+{v}% Shield Health and Regen')
add('shd_perfect', 'Perfect Block', 'shield', '%', 0.3, 100, 'L', 'R U', 'crystal',
    stat('perfectBlockLimitRegen', 'baseMultiplier', 0.01), '+{v}% Perfect Block Regen')
add('shd_overheal', 'Overheal', 'shield', '% max HP', 0.8, 40, 'L', 'Ra L', 'light verdant', hook('shd_overheal'),
    'Healing past max HP becomes a shield (max {v}% HP)', descNeg=None)
add('shd_thorns', 'Thorns', 'shield', '%', 0.4, 100, 'L', 'F R U Ra M', 'verdant crystal flesh', hook('shd_thorns'),
    'Reflect {v}% of melee and contact damage taken', descNeg=None)

# ------------------------------------------------------------------ 4 sustain
add('sus_regen', 'Regeneration', 'sustain', '% max HP/min', 3.0, 25, 'L', 'F R U Ra L M', 'verdant aquatic fungal',
    hook('sus_regen'), '+{v}% max HP regenerated per minute', descNeg='-{v}% max HP per minute (decay)',
    notes='healthRegen is absolute HP/s, so the body hook sets healthRegen = maxHealth x v / 6000 (x healingBonus).')
add('sus_regen_ooc', 'Recuperation', 'sustain', '% max HP/min', 1.0, 60, 'L', 'F R U M', 'verdant light', hook('sus_regen_ooc'),
    '+{v}% max HP per minute out of combat', descNeg=None)
add('sus_regen_still', 'Meditation', 'sustain', '% max HP/min', 1.2, 50, 'L', 'R U Ra', 'earth fungal', hook('sus_regen_still'),
    '+{v}% max HP per minute while standing still', descNeg=None)
add('sus_regen_lowhp', 'Survival Instinct', 'sustain', '', 15, None, 'S', 'Ra', 'flesh', hook('sus_regen_lowhp'),
    'Regeneration x3 below 30% HP', descNeg=None)
add('sus_healbonus', 'Healing Received', 'sustain', '%', 0.4, 100, 'L', 'F R U Ra M', 'light verdant',
    stat('healingBonus', 'value', 0.01), '+{v}% Healing Received', notes='FU healingBonus is a fraction.')
add('sus_onkill', 'Heal on Kill', 'sustain', '% max HP', 4.0, 10, 'L', 'R U Ra M', 'flesh shadow', hook('sus_onkill'),
    'Heal {v}% max HP on kill', descNeg=None)
add('sus_onhit', 'Heal on Hit', 'sustain', '% max HP', 15, 1, 'L', 'Ra L', 'flesh', hook('sus_onhit'),
    'Heal {v}% max HP on hit (once per 0.5 s)', descNeg=None)
add('sus_secondwind', 'Second Wind', 'sustain', '', 60, None, 'S', 'L', 'temporal light fire', hook('sus_secondwind'),
    'A lethal hit leaves you at 1 HP and heals 30% (300 s cooldown)', descNeg=None, signature=True)
add('sus_cleanse', 'Purity', 'sustain', '', 15, None, 'S', 'Ra L', 'light verdant', hook('sus_cleanse'),
    'Removes one negative status every 20 s', descNeg=None)
add('sus_medkit', 'Field Medic', 'sustain', '%', 0.15, 100, 'L', 'R U', 'industrial', hook('sus_medkit'),
    '+{v}% Healing from stims and medkits',
    notes='Hook, not the healingBonus stat: healingBonus is sus_healbonus at 0.4 pt/%; sharing it at 0.15 would be a loophole.')
add('sus_photosynth', 'Photosynthesis', 'sustain', '% max HP/min', 1.2, 50, 'L', 'U Ra L', 'verdant light', hook('sus_photosynth'),
    '+{v}% max HP per minute in sunlight', descNeg=None)
add('sus_tidal', 'Tidal', 'sustain', '% max HP/min', 1.0, 60, 'L', 'U Ra L M', 'aquatic', hook('sus_tidal'),
    '+{v}% max HP per minute while in water', descNeg=None)

# ------------------------------------------------------------------ 5 energy
add('en_max', 'Max Energy', 'energy', '%', 0.5, 100, 'L', 'F R U Ra M', 'electric cosmic',
    [stat('maxEnergy', 'effectiveMultiplier', 0.01), stat('reFood_energyMax', 'value', 0.01)], '+{v}% Max Energy')
add('en_regen', 'Energy Regen', 'energy', '%', 0.5, 100, 'L', 'F R U Ra M', 'electric light',
    stat('energyRegenPercentageRate', 'baseMultiplier', 0.01), '+{v}% Energy Regen')
add('en_delay', 'Energy Regen Delay', 'energy', '%', 0.4, 50, 'L', 'R U Ra', 'electric',
    stat('energyRegenBlockTime', 'baseMultiplier', -0.01), '-{v}% Energy Regen Delay', descNeg='+{v}% Energy Regen Delay', hardCap=70)
add('en_onhurt', 'Adrenal Charge', 'energy', 'energy', 0.6, 30, 'L', 'R U Ra M', 'flesh electric', hook('en_onhurt'),
    '+{v} Energy when hit (once per s)', descNeg=None)
add('en_still', 'Focus', 'energy', 'energy/s', 3.0, 8, 'L', 'R U Ra', 'earth crystal', hook('en_still'),
    '+{v} Energy per second while standing still', descNeg=None)
add('en_calm', 'Calm', 'energy', 'energy/s', 3.0, 8, 'L', 'R U Ra', 'aquatic light', hook('en_calm'),
    '+{v} Energy per second while not attacking', descNeg=None)
add('en_onkill', 'Energy on Kill', 'energy', 'energy', 0.5, 40, 'L', 'R U Ra M', 'shadow fire', hook('en_onkill'),
    '+{v} Energy on kill', descNeg=None)
add('en_overclock', 'Overclock', 'energy', '%', 0.4, 100, 'L', [], [], hook('sit_fullenergy'),
    '+{v}% Damage while energy is above 80%', negative=False, aliasOf='sit_fullenergy',
    notes='buffs.md lists en_overclock as "see sit_fullenergy": an alias, never rolled (no pools). Resolve to sit_fullenergy.')
add('en_techcost', 'Tech Energy Cost', 'energy', '%', 0.4, 40, 'L', 'R U Ra', 'cosmic gravity', hook('en_techcost'),
    '-{v}% Tech Energy Cost', descNeg='+{v}% Tech Energy Cost', hardCap=60)
TECH = [('dash', 'Dash', 'arid electric'), ('jump', 'Jump', 'gravity cosmic'), ('heal', 'Heal', 'verdant light'),
        ('defense', 'Defense', 'earth crystal'), ('phase', 'Phase', 'cosmic temporal'), ('bomb', 'Bomb', 'fire industrial')]
for k, nm, th in TECH:
    add('en_tech_' + k, nm + ' Tech Power', 'energy', '%', 0.25, 100, 'L', 'R U', th,
        stat(k + 'techBonus', 'value', 0.01), '+{v}% ' + nm + ' Tech Power', techKind=k,
        notes='FU %stechBonus is a fraction (1 + bonus).' % k)

# ------------------------------------------------------------------ 6 mobility
add('mob_speed', 'Run Speed', 'mobility', '%', 0.8, 40, 'L', 'F R U Ra M', 'arid electric verdant', effect('mob_speed'),
    '+{v}% Run Speed', hardCap=50, notes='Status effect: mcontroller.controlModifiers speedModifier = 1 + v/100. '
    'Negative allowed although hard-capped: the trade-off table of buffs.md 9 uses -run speed.')
add('mob_jump', 'Jump Height', 'mobility', '%', 0.5, 60, 'L', 'F R U Ra M', 'gravity cosmic', effect('mob_jump'),
    '+{v}% Jump Height', hardCap=80, notes='Status effect: controlModifiers airJumpModifier. The FU jumpModifier stat only affects AI pathing. '
    'Negative allowed (buffs.md 9 uses -jump).')
add('mob_air', 'Air Control', 'mobility', '%', 0.3, 80, 'L', 'R U Ra M', 'cosmic gravity', effect('mob_air'), '+{v}% Air Control')
add('mob_lowgrav', 'Low Gravity', 'mobility', '%', 0.4, 40, 'L', 'R U Ra L', 'gravity cosmic', effect('mob_lowgrav'),
    '-{v}% Gravity', descNeg='+{v}% Gravity', hardCap=60)
add('mob_swim', 'Swim Speed', 'mobility', '%', 0.2, 100, 'L', 'F R U M', 'aquatic', effect('mob_swim'), '+{v}% Swim Speed and Control')
add('mob_climb', 'Climb Speed', 'mobility', '%', 0.1, 100, 'L', 'R U', 'verdant industrial', effect('mob_climb'), '+{v}% Climb Speed')
add('mob_postkill', 'Bloodrush', 'mobility', '%', 0.3, 60, 'L', 'R U Ra', 'fire shadow', hook('mob_postkill'),
    '+{v}% Run Speed for 3 s after a kill', descNeg=None)
add('mob_posthurt', 'Adrenaline', 'mobility', '%', 0.3, 60, 'L', 'R U Ra M', 'flesh arid', hook('mob_posthurt'),
    '+{v}% Run Speed for 3 s after being hit', descNeg=None)
add('mob_feather', 'Feather Fall', 'mobility', '', 10, None, 'S', 'U Ra L', 'gravity cosmic', effect('mob_feather'),
    'Hold jump to glide down slowly', descNeg=None)
add('mob_doublejump', 'Double Jump', 'mobility', '', 35, None, 'S', 'L', 'gravity cosmic', effect('mob_doublejump'),
    'Double jump', descNeg=None, signature=True)
add('mob_wallcling', 'Wall Climber', 'mobility', '', 30, None, 'S', 'L', 'earth slime', effect('mob_wallcling'),
    'Wall slide and wall jump', descNeg=None, signature=True)
add('mob_waterwalk', 'Water Walking', 'mobility', '', 15, None, 'S', 'Ra L M', 'aquatic ice', effect('mob_waterwalk'),
    'Walk on liquids (not lava)', descNeg=None, notes='May reuse FU /stats/effects/waterwalk/waterwalk.lua.')
add('mob_lavawalk', 'Lava Walking', 'mobility', '', 20, None, 'S', 'L', 'fire', effect('mob_lavawalk'),
    'Walk on lava (still burns)', descNeg=None, signature=True)
SLOW = [
    ('mud', 'Mud and Jungle', 'verdant earth', ['fumudslowImmunity', 'fujungleslowImmunity', 'jungleslowImmunity']),
    ('snow', 'Snow and Slush', 'ice', ['snowslowImmunity', 'slushslowImmunity', 'snowslipImmunity']),
    ('slime', 'Slime, Honey and Web', 'slime', ['slimestickImmunity', 'honeyslowImmunity', 'webstickImmunity', 'spiderwebImmunity']),
    ('tar', 'Tar', 'tar', ['blacktarImmunity', 'blacktarslowImmunity', 'tarStatusImmunity']),
    ('sand', 'Sand and Quicksand', 'arid', ['quicksandImmunity']),
]
for k, nm, th, stats in SLOW:
    add('mob_slowimm_' + k, nm + ' Immunity', 'mobility', '', 4, None, 'S', 'U Ra M', th,
        [stat(s, 'value', 1) for s in stats], 'Not slowed by ' + nm.lower(), descNeg=None, slowFamily=k)
B['mob_slowimm_snow']['notes'] = 'Ice slipping is mob_noslip; snowslipImmunity is the snow-slip variant.'
add('mob_noslip', 'Sure Footing', 'mobility', '', 4, None, 'S', 'U', 'ice slime',
    [stat('iceslipImmunity', 'value', 1), stat('slimefrictionImmunity', 'value', 1)], 'No sliding on ice and slime', descNeg=None)

# ------------------------------------------------------------------ 7 environment
HAZ = [('heat', 'Heat', 'F R U Ra M', 'fire arid', 0.15, 60), ('cold', 'Cold', 'F R U Ra M', 'ice', 0.15, 60),
       ('rad', 'Radiation', 'R U Ra M', 'radiation', 0.15, 60), ('toxic', 'Toxic Air', 'R U Ra M', 'poison', 0.15, 60),
       ('dark', 'Darkness', 'R U Ra M', 'shadow', 0.15, 60), ('pressure', 'Pressure', 'R U Ra M', 'gravity', 0.15, 60),
       ('storm', 'Storm', 'R U M', 'electric', 0.1, 80)]
for k, nm, pools, th, cost, cap in HAZ:
    add('env_' + k, nm + ' Protection', 'environment', '%', cost, cap, 'L', pools, th,
        stat('cookHazard_' + k, 'value', 0.01), '-{v}% ' + nm + ' Hazard Severity', descNeg='+{v}% ' + nm + ' Hazard Severity',
        hardCap=75, hazard=k,
        notes='New stat cookHazard_%s (fraction); patched FU hazard effects scale their damage/rate by (1 - stat). Partial only (R5).' % k)
add('env_madness', 'Sanity', 'environment', '%', 0.15, 60, 'L', 'R U Ra M', 'eldritch',
    stat('mentalProtection', 'value', 0.01), '-{v}% Madness Build-up', descNeg='+{v}% Madness Build-up', hardCap=75,
    notes='FU mentalProtection (0.25 in buffStatMentalProtection); fraction.')
LIQ = [('lava', 'Lava', 'fire'), ('acid', 'Acid', 'poison'), ('tar', 'Tar', 'tar'), ('pus', 'Pus and Bio-ooze', 'flesh'),
       ('elder', 'Elder Fluid', 'eldritch'), ('darkwater', 'Dark Water', 'shadow'), ('irradium', 'Irradium', 'radiation')]
for k, nm, th in LIQ:
    add('env_liquid_' + k, nm + ' Resistance', 'environment', '%', 0.1, 75, 'L', 'R U M', th, hook('env_liquid_' + k),
        '-{v}% Damage from ' + nm, descNeg='+{v}% Damage from ' + nm, hardCap=75, liquid=k)
add('env_breathmax', 'Breath Capacity', 'environment', '%', 0.15, 200, 'L', 'F R U M', 'aquatic',
    stat('maxBreath', 'baseMultiplier', 0.01), '+{v}% Breath Capacity')
add('env_breathregen', 'Breath Regen', 'environment', '%', 0.1, 200, 'L', 'R U M', 'aquatic',
    stat('breathRegenerationRate', 'baseMultiplier', 0.01), '+{v}% Breath Regen')
add('env_breathdrain', 'Breath Drain', 'environment', '%', 0.2, 60, 'L', 'R U Ra M', 'aquatic cosmic',
    stat('breathDepletionRate', 'baseMultiplier', -0.01), '-{v}% Breath Drain', descNeg='+{v}% Breath Drain')
add('env_weather', 'Weatherproof', 'environment', '', 3, None, 'S', 'U M', 'arid aquatic',
    [stat('sandstormImmunity', 'value', 1), stat('wetImmunity', 'value', 1), stat('gravrainImmunity', 'value', 1)],
    'Unbothered by sandstorms, rain and gravity rain', descNeg=None)
add('env_hunger', 'Slow Metabolism', 'environment', '%', 0.6, 35, 'L', 'F R U Ra', 'earth',
    stat('foodDelta', 'baseMultiplier', -0.01), '-{v}% Hunger Drain', descNeg='+{v}% Hunger Drain', hardCap=50,
    notes='foodDelta base -0.0583/s. buffs.md themes list "starch, earth"; starch is a plant type (see crops.config typeNudges), not a theme.')
add('env_glow', 'Glow', 'environment', '', 6, None, 'T', 'F R U M', 'light fungal crystal', effect('env_glow'),
    'Emits light', descNeg=None, notes='T mode: the queue total is the food tier; light radius grows with it.')
add('env_nightvision', 'Night Vision', 'environment', '', 12, None, 'S', 'Ra L', 'shadow fungal', hook('env_nightvision'),
    'See better in the dark', descNeg=None, signature=True,
    notes='Engine change (client lighting floor) reads cookTotals.env_nightvision.')

# ------------------------------------------------------------------ 8 utility (never trade-offs)
UTIL = [
    ('uti_pickup', 'Magnetism', 0.05, 150, 'R U', 'industrial', '+{v}% Pickup Range', 'effect'),
    ('uti_mining', 'Miner', 0.15, 100, 'R U Ra M', 'earth crystal', '+{v}% Mining Speed', 'hook'),
    ('uti_oreluck', 'Prospector\'s Luck', 0.3, 50, 'R U Ra', 'earth crystal industrial', '+{v}% chance of extra ore', 'hook'),
    ('uti_pixels', 'Greed', 0.15, 75, 'R U Ra', 'industrial', '+{v}% Pixels from kills and containers', 'hook'),
    ('uti_loot', 'Scavenger', 0.3, 50, 'R U Ra L', 'eldritch shadow', '+{v}% Monster Drop Chance', 'hook'),
    ('uti_meat', 'Hunter', 0.15, 100, 'R U M', 'flesh verdant', '+{v}% Meat Drop Chance', 'hook'),
    ('uti_greenthumb', 'Green Thumb', 0.2, 75, 'F R U Ra', 'verdant fungal', '+{v}% chance of extra harvest', 'hook'),
    ('uti_fishing', 'Angler', 0.1, 100, 'R U M', 'aquatic', '+{v}% Fishing Luck', 'hook'),
    ('uti_capture', 'Tamer', 0.1, 100, 'R U', 'verdant slime', '+{v}% Capture Chance', 'hook'),
    ('uti_research', 'Scholar', 0.2, 50, 'R U Ra', 'temporal cosmic', '+{v}% Research Gained', 'hook'),
    ('uti_pets', 'Pack Leader', 0.2, 100, 'R U Ra', 'verdant slime', '+{v}% Pet and Crew Damage and Defense', 'hook'),
    ('uti_mech', 'Mech Pilot', 0.2, 100, 'R U Ra', 'industrial electric', '+{v}% Mech Damage and Defense', 'hook'),
    ('uti_stealth', 'Stealth', 0.3, 50, 'R Ra M', 'shadow', '-{v}% Monster Aggro Range', 'hook'),
]
for id_, nm, cost, cap, pools, th, desc, kind in UTIL:
    add(id_, nm, 'utility', '%', cost, cap, 'L', pools, th, effect(id_) if kind == 'effect' else hook(id_), desc, descNeg=None)
B['uti_pickup']['notes'] = 'FU pickup range is an aura projectile (fu_auraprojectile.lua), not a stat: status effect cook_uti_pickup.'
B['uti_oreluck']['notes'] = 'Engine tile-drop hook reads cookTotals.uti_oreluck.'
B['uti_loot']['notes'] = 'Engine drop-pool roll reads cookTotals.uti_loot.'
B['uti_greenthumb']['notes'] = 'Harvest hook (with the tagging work, E2/C3).'
add('uti_charisma', 'Charisma', 'utility', '%', 0.15, 30, 'L', 'F R U', 'light industrial',
    stat('fuCharisma', 'baseMultiplier', 0.01), '+{v}% Charisma (better prices)', descNeg=None,
    notes='FU fuCharisma base 1.0, charm bracelet uses baseMultiplier 1.2. Also raises FU crew limit slightly.')
add('uti_sense', 'Prospector', 'utility', '', 15, None, 'T', 'Ra L', 'earth crystal', hook('uti_sense'),
    'Reveals nearby ores every 10 s', descNeg=None, signature=True, notes='T mode: radius grows with the food tier.')
add('uti_appetite', 'Big Appetite', 'utility', '%', 0.5, 40, 'L', 'R U Ra L', 'flesh',
    stat('maxFood', 'baseMultiplier', 0.01), '+{v}% Max Food', descNeg=None,
    notes='FU maxFood stat (base 70). Shares stay relative to the new maxFood. buffs.md themes "starch, flesh": starch is a plant type.')

# ------------------------------------------------------------------ 9 trade-off only
add('neg_tipsy', 'Tipsy', 'tradeoff', '%', 0.2, 50, 'L', 'R', 'eldritch', hook('neg_tipsy'),
    '-{v}% Accuracy (aim spread)', descNeg='+{v}% Aim Spread', negative=True, negativeOnly=True,
    notes='buffs.md 9 boozy trade-off "-accuracy (Tipsy)". Only rolled as a trade-off (value stored negative); never positive.')

# ------------------------------------------------------------------ 10 on-eat
ONEAT = [
    ('eat_heal', 'Instant Heal', '% max HP', 'Heals {v}% max HP', 15),
    ('eat_energy', 'Energy Refill', '% energy', 'Restores {v}% energy', 50),
    ('eat_cleanse', 'Cleanse', '', 'Removes burning, chill, poison and slows', 1),
    ('eat_warm', 'Warming', 's', '{v} s of cold hazard relief', 60),
    ('eat_cool', 'Cooling', 's', '{v} s of heat hazard relief', 60),
    ('eat_madness', 'Unsettling', 'points', '+{v} madness research', 10),
    ('eat_drunk', 'Drunk', 's', 'Drunk for {v} s', 60),
    ('eat_rush', 'Rush', 's', '{v} s burst: +20% run and attack speed', 30),
    ('eat_glow', 'Glowing', 's', 'Glows for {v} s', 120),
    ('eat_novelty', 'Novelty', 's', 'Something odd happens for {v} s', 60),
]
for id_, nm, unit, desc, dv in ONEAT:
    add(id_, nm, 'oneat', unit, 0, None, 'I', [], [], hook(id_), desc, descNeg=None, negative=False, defaultValue=dv)
B['eat_novelty']['variants'] = ['nude', 'colourshift', 'iceblock']
B['eat_madness']['notes'] = 'FU madnessgain=1x, madnessgain2=2x, madnessgain3=3x of the default (see themes.config onEatValues).'

# ------------------------------------------------------------------ assemble
doc = collections.OrderedDict()
doc['//'] = ('cook buff catalogue (agent D1). Source of every number: doc/cooking-overhaul/buffs.md. Format: DESIGN.md section 4. '
             'Generated from tables; see doc/cooking-overhaul/data.md.')
doc['conventions'] = collections.OrderedDict([
    ('values', 'Buff values are display values at 100% gauge share. Trade-offs store negative values. '
               'desc is used for value >= 0, descNeg for value < 0; {v} is the absolute value. descNeg null = never negative.'),
    ('cost', 'Points per displayed unit (1 pt = +1% max health). S/T modes: flat points (T: cost x tierScale x tier when tierScale is set).'),
    ('cap', 'Largest display value one food may show (recipe rolls). hardCap clamps the player total from all foods (both signs).'),
    ('modes', 'L linear; C chance (proc chance linear, magnitude fixed); S step (on at summed share x effectiveness >= stepThreshold; '
              'integer stats +1 more at stepHigh); T step whose strength uses the food tier; I instant on-eat (outside the queue).'),
    ('pools', 'F fixed recipe, R random recipe, U/Ra/L plant latent uncommon/rare/legendary, M meat/fish latent. Empty = never rolled.'),
    ('negative', 'true = may appear as a trade-off (R pool only, buffs.md 9).'),
    ('apply', 'stat: modifier on status stat; value -> amount = total x scale; baseMultiplier/effectiveMultiplier -> 1 + total x scale. '
              'S/T totals are the step level (1, 2) or the tier. hook: implemented by foodhooks keyed by name (== buff id), reading cookTotals. '
              'effect: persistent status effect `effect`, its strength in stat `stat` (cook_<id>) = total.'),
    ('reFood', 'reFood_<re stat> bridge stats feed /re/combat.config "stats": mult stats as fractions (scale 0.01), add stats as counts (scale 1).'),
])
doc['groups'] = ['core', 'weapon', 'element', 'antielement', 'situational', 'proc', 'resistance', 'defense', 'shield',
                 'sustain', 'energy', 'mobility', 'environment', 'utility', 'tradeoff', 'oneat']
doc['elements'] = ELEMENTS
doc['budget'] = collections.OrderedDict([
    ('tiers', [100, 120, 140, 160, 180, 190, 200]), ('fixedShare', 0.6),
    ('slots', {'fixed': [1, 1, 2, 2, 2, 3, 3], 'random': [1, 1, 2, 2, 2, 3, 3]}),
    ('tradeoffChance', 0.15), ('tradeoffRefund', 0.75), ('stepThreshold', 0.25), ('stepHigh', 0.75),
    ('themeWeightRandom', 2.0), ('flavourWeightRandom', 1.5), ('maxSignaturesPerFood', 1),
])
doc['latents'] = collections.OrderedDict([
    ('uncommon', 10), ('rare', 15), ('legendary', 20), ('meat', [5, 10]), ('elite', 15), ('maxContributions', 5),
    ('signatureChance', 0.35), ('stats', {'uncommon': [1, 1], 'rare': [1, 2], 'legendary': [1, 2], 'meat': [1, 1], 'elite': [1, 2]}),
    ('rarityShare', {'common': 0.75, 'uncommon': 0.18, 'rare': 0.06, 'legendary': 0.01}),
    ('growthMult', {'common': 1.0, 'uncommon': 1.25, 'rare': 1.6, 'legendary': 2.2}),
    ('themeWeight', 8.0), ('primaryThemeWeight', 1.5), ('typeNudgeWeight', 2.0), ('traitWeight', 4.0), ('meatThemeWeight', 4.0),
])
doc['buffs'] = B

json.dump(doc, open(OUT, 'w'), indent=2)
open(OUT, 'a').write('\n')
print(len(B), 'buffs')
