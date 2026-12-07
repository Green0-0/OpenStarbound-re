-- Offline checks of the cooking overhaul's TARGET side (/scripts/cook/foodweapon.target.lua)
-- running inside the real damage pipeline. Run from this directory after `python3 conv.py`:
--   lua t_cook_target.lua
dofile("mock.lua") dofile("weapon_env.lua")
local SCRIPT = "/scripts/cook/foodweapon.target.lua"
local S
local CLOCK = 0
local function reset()
  S = { stats = {}, health = 1000, maxHealth = 1000, effects = {}, persistent = {}, selfDamage = {}, props = {}, unique = {}, stunned = 0, pos = {10, 0} }
end
reset()
entity = { id = function() return 7 end }
world = { entityType = function() return S.etype or "monster" end, monsterType = function() return "poptop" end,
          distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end, time = function() return CLOCK end,
          sendEntityMessage = function() end }
mcontroller = { position = function() return S.pos end }
status = {
  stat = function(n)   -- base stats + value modifiers of persistent effect categories (re_stacks)
    local v = S.stats[n] or 0
    for _, list in pairs(S.persistent) do for _, m in ipairs(list) do if type(m) == "table" and m.stat == n then v = v + (m.amount or 0) end end end
    return v
  end,
  isResource = function(n) return n == "health" or n == "stunned" end,
  resource = function(n) if n == "stunned" then return S.stunned end return S.health end,
  setResource = function(n, v) if n == "stunned" then S.stunned = v end end,
  resourceMax = function() return S.maxHealth end,
  resourcePositive = function() return S.health > 0 end,
  statusProperty = function(n, d) local v = S.props[n] if v == nil then return d end return v end,
  addEphemeralEffect = function(n, d, src) S.effects[#S.effects+1] = { n, d } S.unique[n] = true end,
  uniqueStatusEffectActive = function(n) return S.unique[n] == true end,
  setPersistentEffects = function(c, l) S.persistent[c] = l end,
  clearPersistentEffects = function(c) S.persistent[c] = nil end,
  applySelfDamageRequest = function(r) S.selfDamage[#S.selfDamage+1] = r applyDamageRequest(r) end,
}
function applyDamageRequest(dr)
  local lost = math.min(S.health, dr.damage)
  S.health = S.health - lost
  S.lastHitType = dr.hitType
  return {{ sourceEntityId = dr.sourceEntityId, targetEntityId = 7, position = {10, 0}, damageDealt = dr.damage, healthLost = lost,
            hitType = S.health <= 0 and "kill" or (dr.hitType or "hit"), damageSourceKind = dr.damageSourceKind, targetMaterialKind = "organic" }}
end
require "/scripts/re/damagepipeline.lua"
init()

local weaponSeq = 0
local function req(target, proc, origin, weapon)
  weaponSeq = weaponSeq + 1
  local sd = { re = true, weapon = weapon or ("W" .. weaponSeq), attack = 5, kind = "basic", slot = "primary", ability = "a", element = "physical",
               origin = origin or {10, 0} }
  if target then target.type = "cook_target" target.script = SCRIPT sd.target = { target } end
  if proc then proc.type = "cook_proc" proc.script = SCRIPT sd.onHit = { proc } end
  return { damage = 10, damageType = "Damage", sourceEntityId = 3, damageSourceKind = "x", hitType = "hit", sourceData = sd }
end
local function dmg(target, proc, origin, weapon)
  local n = applyDamageRequest(req(target, proc, origin, weapon))
  return n[1].damageDealt, n[1]
end
local function tick(seconds) for i = 1, math.floor(seconds * 60 + 0.5) do CLOCK = CLOCK + 1/60 update(1/60) end end
local function effect(name) local c = 0 for _, e in ipairs(S.effects) do if e[1] == name then c = c + 1 end end return c end

-- ------------------------------------------------------------------ cook_target
check(near(dmg({ c = 0.2 }), 12) and near(dmg({ n = 0.2 }), 10), "sit_creatures applies to monsters only")
require(SCRIPT)
local npcCtx = { targetType = "npc", boss = false, healthFraction = 1, sourceData = {}, state = {} }
check(near(reTarget.modifiers.cook_target({ n = 0.3, c = 0.2 }, npcCtx), 1.3), "sit_npcs on NPCs (not sit_creatures)")
reset()
S.stats.reBoss = 1
check(near(dmg({ b = 0.4 }), 14), "sit_bosses on bosses")
reset()
check(near(dmg({ b = 0.4 }), 10), "sit_bosses: not on normal monsters")
reset()
check(near(dmg({ fr = 0.5 }), 15), "sit_fresh_target above 90% HP")
S.health = 850
check(near(dmg({ fr = 0.5 }), 10), "sit_fresh_target: not at 85%")
S.health = 250
check(near(dmg({ ex = 0.6 }), 16), "sit_execute below 30%")
reset()
check(near(dmg({ cl = 0.3 }, nil, {6, 0}), 13), "sit_close full within 5 blocks (4)")
check(near(dmg({ cl = 0.3 }, nil, {0, 0}), 10 * (1 + 0.3 - 0.05 * 5)), "sit_close at 10 blocks: -5 pp per block past 5")
check(near(dmg({ cl = 0.3 }, nil, {-20, 0}), 10), "sit_close gone far away")
check(near(dmg({ fa = 0.3 }, nil, {0, 0}), 10), "sit_far: nothing at 10 blocks")
check(near(dmg({ fa = 0.3 }, nil, {-10, 0}), 10 * 1.25), "sit_far at 20 blocks: +5 pp per block past 15")
check(near(dmg({ fa = 0.3 }, nil, {-40, 0}), 13), "sit_far capped at its value")
check(near(dmg({ cl = -0.2 }, nil, {8, 0}), 8), "negative (trade-off) values reduce damage")
-- first hit per weapon
reset()
check(near(dmg({ fh = 0.25 }, nil, nil, "A"), 12.5) and near(dmg({ fh = 0.25 }, nil, nil, "A"), 10) and near(dmg({ fh = 0.25 }, nil, nil, "B"), 12.5),
  "sit_firsthit: first hit of each weapon on this enemy")
-- ramp
reset()
local ramp = {}
for i = 1, 13 do ramp[i] = dmg({ rp = 0.05 }, nil, nil, "R") tick(0.5) end
check(near(ramp[1], 10) and near(ramp[2], 10.5) and near(ramp[11], 15) and near(ramp[13], 15), "sit_ramp +5% per previous hit, max 10", ramp[11])
tick(2.5)
check(near(dmg({ rp = 0.05 }, nil, nil, "R"), 10), "sit_ramp resets after a 2 s gap")
-- debuffed
reset()
check(near(dmg({ db = 0.35 }), 10), "sit_debuffed: clean target")
S.stats.reSlow = 0.2
check(near(dmg({ db = 0.35 }), 13.5), "sit_debuffed: slowed")
S.stats.reSlow = 0 S.unique.re_trait_fear = true
check(near(dmg({ db = 0.35 }), 13.5), "sit_debuffed: feared")
-- anti element
reset()
S.stats.fireResistance = 0.5
check(near(dmg({ an = { fire = 0.45, ice = 0.3 } }), 14.5), "off_anti_fire: fire-attuned target (fireResistance > 0)")
S.stats.fireResistance = -0.2
check(near(dmg({ an = { fire = 0.45 } }), 10), "off_anti_fire: not on fire-weak targets")
-- Frackin' Universe: a flat 0.1 to every element is armour, not an affinity
S.stats = { physicalResistance = 0.1, fireResistance = 0.1, iceResistance = 0.1, electricResistance = 0.1, poisonResistance = 0.1 }
check(near(dmg({ an = { fire = 0.5, ice = 0.5 } }), 10), "off_anti_*: FU flat 0.1 resistances are no affinity")
S.stats.fireResistance = 0.5
check(near(dmg({ an = { fire = 0.5, ice = 0.5 } }), 15), "off_anti_fire: 0.5 fire over a 0.1 baseline is fire-attuned")
S.stats = { physicalResistance = 0.5, fireResistance = 0.5, iceResistance = 0.5, electricResistance = 0.5, poisonResistance = 0.5 }
check(near(dmg({ an = { fire = 0.5 } }), 10), "off_anti_fire: resisting everything equally is no affinity")
S.stats = {}
-- additive inside the food layer
reset()
check(near(dmg({ c = 0.2, fh = 0.25, fr = 0.5 }), 10 * 1.95), "bonuses add up (1 + 0.2 + 0.25 + 0.5)")
-- crit
reset()
local _, n = dmg({ crit = true }, { p = {}, crit = true })
check(S.lastHitType == "stronghit" and n.hitType == "stronghit", "crit: stronghit request and notification")
S.health = 5
_, n = dmg({ crit = true }, { p = {}, crit = true })
check(n.hitType == "kill", "a killing crit stays a kill")

-- ------------------------------------------------------------------ procs
local function proc(key, extra) local p = { p = { [key] = 1 } } for k, v in pairs(extra or {}) do p[k] = v end return p end
reset()
dmg(nil, proc("burn"))
tick(3.1)
local burn = 0 for _, r in ipairs(S.selfDamage) do if r.sourceData.tag == "cook_burn" then burn = burn + r.damage end end
check(near(burn, 3, 1e-6) and S.selfDamage[1].damageSourceKind == "fire" and S.selfDamage[1].sourceData.noProc, "burn: 30% of the hit over 3 s, fire, noProc", burn)
check(near(dmg({ db = 0.5 }), 10), "debuffed ends with the burn")
reset()
dmg(nil, proc("burn"))
check(near(dmg({ db = 0.5 }), 15), "burning counts as debuffed")

reset()
for i = 1, 7 do dmg(nil, proc("poison")) end
tick(5.1)
local poison = 0 for _, r in ipairs(S.selfDamage) do if r.sourceData.tag == "cook_poison" then poison = poison + r.damage end end
check(near(poison, 5 * 2, 1e-6), "poison: 20% of the hit over 5 s (4%/s), at most 5 stacks", poison)
reset()
dmg(nil, proc("bleed")) tick(5.1)
local bleed = 0 for _, r in ipairs(S.selfDamage) do bleed = bleed + r.damage end
check(near(bleed, 5, 1e-6), "bleed: 50% over 5 s", bleed)

reset()
dmg(nil, proc("chill"))
check(S.persistent.re_stacks and near(S.persistent.re_stacks[1].amount, 0.2) and effect("re_slow") == 1, "chill: 20% slow (re_slow)")
tick(2.1)
check(S.persistent.re_stacks == nil, "chill ends after 2 s")
reset() S.stats.reBoss = 1
dmg(nil, proc("chill")) dmg(nil, proc("sticky")) dmg(nil, proc("freeze")) dmg(nil, proc("fear")) dmg(nil, proc("stun")) dmg(nil, proc("entangle")) dmg(nil, proc("blind"))
check(#S.effects == 0 and S.persistent.re_stacks == nil, "bosses: no chill, sticky, freeze, fear, stun, root, blind")
reset()
dmg(nil, proc("sticky"))
check(near(S.persistent.re_stacks[1].amount, 0.35), "sticky: 35% slow")

reset()
dmg(nil, proc("freeze")) dmg(nil, proc("freeze"))
check(effect("re_trait_freeze") == 1, "freeze 0.5 s, 2 s cooldown per target")
tick(2.1) dmg(nil, proc("freeze"))
check(effect("re_trait_freeze") == 2 and S.effects[#S.effects][2] == 0.5, "freeze again after the cooldown")

reset()
dmg(nil, proc("fear"), nil, "F") dmg(nil, proc("fear"), nil, "F")
check(effect("re_trait_fear") == 1, "fear: first hit of the weapon only")

reset()
dmg(nil, proc("stun")) dmg(nil, proc("stun"))
check(effect("stun") == 1 and near(S.stunned, 0.3), "stun: 0.3 s stagger (stunned resource), 3 s cooldown")
reset()
dmg(nil, proc("entangle")) dmg(nil, proc("entangle"))
check(effect("cook_root") == 1 and S.effects[1][2] == 1, "entangle: cook_root 1 s, 4 s cooldown")

reset()
for i = 1, 12 do dmg(nil, proc("mark")) end
local markAmt for _, m in ipairs(S.persistent.re_stacks or {}) do if m.stat == "reDamageTaken" then markAmt = m.amount end end
check(near(markAmt, 0.3) and effect("re_trait_mark") == 12, "mark: +3% damage taken per stack, 10 stacks", markAmt)
check(near(dmg(), 13), "marked target takes +30%")
tick(5.1)
check(S.persistent.re_stacks == nil, "mark stacks vanish after 5 s")

reset()
dmg(nil, proc("corrode"))
check(near(dmg(), 11.5), "corrode: +15% damage taken")
tick(4.1) reset()   -- the corrode stack lives in the pipeline, not in S
dmg(nil, proc("radiate"))
check(near(dmg(), 11), "irradiate: +10% damage taken")
tick(4.1)
local rad = 0 for _, r in ipairs(S.selfDamage) do if r.sourceData.tag == "cook_radiate" then rad = rad + r.damage end end
check(rad > 0, "irradiate: damage over time", rad)
reset()
dmg(nil, proc("blind"))
check(effect("cook_blind") == 1 and S.effects[1][2] == 3, "blind: cook_blind 3 s")

-- chance roll
reset()
math.randomseed(3)
local hits = 0
for i = 1, 2000 do
  S.effects = {}
  dmg(nil, { p = { blind = 0.25 } })
  if effect("cook_blind") > 0 then hits = hits + 1 end
end
check(hits > 420 and hits < 580, "25% chance procs about a quarter of the hits", hits)
-- no procs on a killing hit
reset() S.health = 5
dmg(nil, proc("blind"))
check(#S.effects == 0, "no procs on the killing blow")

print("FAILS", FAILS or 0, "LOG", #LOG)
