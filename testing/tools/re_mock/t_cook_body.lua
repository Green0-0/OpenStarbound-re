-- Offline checks of the cooking overhaul's BODY side (/scripts/cook/bodyhooks.lua,
-- hazardscale.lua, techcost.lua). Standalone (own mocks, no conv.py needed):
--   cd testing/tools/re_mock && lua t_cook_body.lua
local ROOT = debug.getinfo(1, "S").source:sub(2):gsub("[^/]*$", "") .. "../../../assets/cook"
local fails, oks = 0, 0
local function check(cond, name, extra)
  if cond then oks = oks + 1 else fails = fails + 1 print("FAIL " .. name .. (extra and (" " .. tostring(extra)) or "")) end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end

local function readJson(path)
  -- tiny JSON-with-comments reader (good enough for our own config files)
  local f = assert(io.open(path)) local s = f:read("a") f:close()
  s = s:gsub("//[^\n]*", "")
  s = s:gsub('"([^"]-)"%s*:', '["%1"]=')
  s = s:gsub("%[", "{"):gsub("%]", "}")
  s = s:gsub('{"([^"]-)"}=', '["%1"]=')
  s = s:gsub("null", "nil")
  return assert(load("return " .. s))()
end

local loaded = {}
function require(p)
  if loaded[p] then return end
  loaded[p] = true
  dofile(ROOT .. p)
end

-- ------------------------------------------------------------------ mocks
local S
local function resetWorld()
  S = { health = 100, maxHealth = 100, energy = 50, absorb = 0, props = {}, stats = {}, persistent = {},
        effects = {}, removed = {}, mods = {}, params = {}, projectiles = {}, items = {}, messages = {},
        vel = { 0, 0 }, onGround = true, liquid = 0, liquidId = 0, pos = { 100, 100 }, buffered = false,
        airTime = 0, entities = {}, active = {}, selfHits = {} }
end
resetWorld()
local BODYCFG = readJson(ROOT .. "/cook/bodyhooks.config")
local BUFFS = { buffs = {
  env_heat = { apply = { { kind = "stat", stat = "cookHazard_heat", scale = 0.01 } } },
  env_liquid_lava = { apply = { { kind = "hook" } } },
  sus_healbonus = { apply = { { kind = "stat", stat = "healingBonus", scale = 0.01 } } },
  mob_speed = { apply = { { kind = "effect", effect = "cook_mob_speed" } } }
} }
root = {
  assetJson = function(p)
    if p == "/cook/bodyhooks.config" then return BODYCFG end
    if p == "/cook/buffs.config" then return BUFFS end
    error("no asset " .. p)
  end,
  effectConfig = function(n) if n == "burning" then return { defaultDuration = 5 } end if n:match("^cook_") or n == "re_trait_shield" then return {} end return nil end,
  monsterParameters = function(t) return { monsterClass = t == "bossy" and "boss" or "standard" } end
}
sb = { logWarn = function(f, ...) print("WARN " .. string.format(f, ...)) end, logInfo = function() end }
script = { updateDt = function() return 1 / 60 end }
entity = { id = function() return 1 end, entityType = function() return S.etype or "player" end }
message = { handlers = {}, setHandler = function(n, f) message.handlers[n] = f end }
status = {
  stat = function(n)
    local v = S.stats[n] or 0
    for _, list in pairs(S.persistent) do for _, m in ipairs(list) do if type(m) == "table" and m.stat == n and m.amount then v = v + m.amount end end end
    return v
  end,
  statusProperty = function(n, d) local v = S.props[n] if v == nil then return d end return v end,
  setStatusProperty = function(n, v) S.props[n] = v end,
  resource = function(n) if n == "health" then return S.health elseif n == "energy" then return S.energy elseif n == "damageAbsorption" then return S.absorb end return 0 end,
  resourceMax = function(n) if n == "health" then return S.maxHealth end return 100 end,
  isResource = function(n) return n == "health" or n == "energy" or n == "damageAbsorption" end,
  resourcePositive = function(n) return status.resource(n) > 0 end,
  setResource = function(n, v) if n == "health" then S.health = math.min(v, S.maxHealth) elseif n == "damageAbsorption" then S.absorb = v elseif n == "energy" then S.energy = v end end,
  modifyResource = function(n, v) status.setResource(n, status.resource(n) + v) end,
  modifyResourcePercentage = function(n, v) status.modifyResource(n, v * status.resourceMax(n)) end,
  consumeResource = function(n, v) status.setResource(n, status.resource(n) - v) return true end,
  overConsumeResource = function(n, v) status.setResource(n, status.resource(n) - v) return true end,
  setPersistentEffects = function(c, l) S.persistent[c] = l end,
  clearPersistentEffects = function(c) S.persistent[c] = nil end,
  addEphemeralEffect = function(n, d) S.effects[#S.effects + 1] = { n, d } end,
  removeEphemeralEffect = function(n) S.removed[#S.removed + 1] = n S.active[n] = nil end,
  activeUniqueStatusEffectSummary = function() local l = {} for n in pairs(S.active) do l[#l + 1] = { n, 1 } end return l end,
  inflictedDamageSince = function(step) return {}, 1 end,
  applySelfDamageRequest = function(dr) S.selfHits[#S.selfHits + 1] = dr end
}
mcontroller = {
  onGround = function() return S.onGround end, velocity = function() return S.vel end,
  liquidPercentage = function() return S.liquid end, liquidId = function() return S.liquidId end,
  running = function() return math.abs(S.vel[1]) > 9 end, zeroG = function() return false end,
  anchorState = function() return nil end, position = function() return S.pos end,
  controlModifiers = function(m) S.mods[#S.mods + 1] = m end, controlParameters = function(p) S.params[#S.params + 1] = p end,
  baseParameters = function() return { airAcceleration = 150, airDeceleration = 150, gravityMultiplier = 1.5, airJumpProfile = { jumpSpeed = 42 } } end,
  jumpBuffered = function() return S.buffered end, airTime = function() return S.airTime end,
  setYVelocity = function(v) S.vel[2] = v S.setY = v end, setVelocity = function(v) S.vel = v end,
  controlApproachYVelocity = function(v, f) S.approachY = v end,
  boundBox = function() return { -1, -2.5, 1, 1.5 } end, facingDirection = function() return 1 end
}
world = {
  entityType = function(id) return (S.entities[id] or {}).type end,
  monsterType = function(id) return (S.entities[id] or {}).monster end,
  entityPosition = function(id) return (S.entities[id] or {}).pos end,
  entityQuery = function(pos, r, opts) local out = {} for id, e in pairs(S.entities) do if e.type == "projectile" then local dx, dy = e.pos[1] - pos[1], e.pos[2] - pos[2] if dx * dx + dy * dy <= r * r then out[#out + 1] = id end end end return out end,
  distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end,
  spawnProjectile = function(t, pos, src, dir, track, params) S.projectiles[#S.projectiles + 1] = { t, pos, params } end,
  underground = function() return false end, timeOfDay = function() return 0.2 end, lightLevel = function() return 1 end,
  rectTileCollision = function() return S.wall or false end, liquidAt = function() return nil end,
  itemDropQuery = function() return {} end, spawnItem = function(d) S.items[#S.items + 1] = d end,
  entityDamageTeam = function() return { type = "friendly", team = 0 } end,
  sendEntityMessage = function(id, n, ...) S.messages[#S.messages + 1] = { id, n, ... } end,
  mod = function() return nil end
}
self = { hitInvulnerabilityTime = 0 }
function DEEP(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = DEEP(x) end return c end
local STATUS0 = {} for k, f in pairs(status) do STATUS0[k] = f end

-- the "player script" underneath: protection-less, like player_primary for IgnoresDef
function applyDamageRequest(dr)
  local dmg = dr.damage
  if S.absorb > 0 then local a = math.min(dmg, S.absorb) S.absorb = S.absorb - a dmg = dmg - a end
  local lost = math.min(dmg, S.health)
  S.health = S.health - lost
  return {{ sourceEntityId = dr.sourceEntityId, targetEntityId = 1, damageDealt = dmg, healthLost = lost,
            hitType = S.health <= 0 and "kill" or "Hit", damageSourceKind = dr.damageSourceKind }}
end
function init() end
function update(dt) end

require "/scripts/cook/bodyhooks.lua"
local B = cookBody
init()   -- loads /cook/bodyhooks.config into B.C()

-- ------------------------------------------------------------------ pure maths
check(near(B.defenseMultiplier(0, 1), 0.5), "defense_100pct_halves")
check(near(B.defenseMultiplier(1, 1), 2 / 3), "defense_core_plus_cond_is_additive")   -- (1+1)/(1+2)
check(near(B.defenseMultiplier(0, -5), 10), "defense_floor_clamps")
local cfg = B.C()
check(near(B.conditionalDefense({ def_lowhp = 50, def_contact = 30 }, { contact = true }, { healthFraction = 0.2 }, cfg), 0.8), "conditional_sum")
check(near(B.conditionalDefense({ def_lowhp = 50 }, {}, { healthFraction = 0.5 }, cfg), 0), "lowhp_only_below_30")
check(near(B.conditionalDefense({ def_still = 40 }, {}, { stillTime = 0.6, healthFraction = 0.5 }, cfg), 0.4), "still_after_delay")
check(near(B.damageMultiplier({ def_dot = 60 }, {}, { dot = true }, { healthFraction = 0.5 }, cfg), 0.4), "dot_reduction")
check(near(B.regenRate({ sus_regen = 10, sus_tidal = 20 }, { inWater = true, healthFraction = 1 }, cfg), 30), "regen_sum")
check(near(B.regenRate({ sus_regen = 10, sus_regen_lowhp = 1 }, { healthFraction = 0.1 }, cfg), 30), "regen_lowhp_x3")
local mods = B.movementModifiers({ mob_speed = 20, mob_jump = 44 }, 0, cfg)
check(near(mods.speedModifier, 1.2) and near(mods.airJumpModifier, 1.2), "movement_modifiers", mods.airJumpModifier)
check(near(B.movementModifiers({ mob_posthurt = 30 }, 1, cfg).speedModifier, 1.3), "posthurt_speed")
local params = B.movementParameters({ mob_air = 50, mob_lowgrav = 40 }, { airAcceleration = 100, gravityMultiplier = 1.5 }, cfg)
check(near(params.airAcceleration, 150) and near(params.gravityMultiplier, 0.9), "movement_params")
local fb = B.fallbackModifiers({ uti_charisma = 20, env_weather = 1, env_hunger = 30 }, cfg.statFallbacks)
local byStat = {} for _, m in ipairs(fb) do byStat[m.stat] = m end
check(byStat.fuCharisma and near(byStat.fuCharisma.amount, 0.2), "fallback_value")
check(byStat.wetImmunity and byStat.wetImmunity.amount == 1, "fallback_flag")
check(byStat.foodDelta and near(byStat.foodDelta.effectiveMultiplier, 0.7), "fallback_multiplier")
local list = { "burning", { effect = "frostslow", duration = 4 }, "glow" }
B.scaleStatusEffects(list, 50, { burning = true, frostslow = true }, function(n) return n == "burning" and 5 or nil end)
check(type(list[1]) == "table" and near(list[1].duration, 2.5) and near(list[2].duration, 2) and list[3] == "glow", "statusdur_scaling")

-- ------------------------------------------------------------------ integration
local function setTotals(t) S.props.cookTotals = t B.refreshTotals(true) end
local function tick(n) for _ = 1, (n or 1) do update(1 / 60) end end
check(B.state.active, "active_for_players")

-- contact hit from a monster, def_contact 100 + core 0 -> halved
S.entities[50] = { type = "monster", monster = "poptop", pos = { 101, 100 } }
setTotals({ def_contact = 100 })
check(B.state.damage, "damage_ids_enable_the_wrapper")
local notes = applyDamageRequest({ damageType = "Damage", damage = 20, sourceEntityId = 50, sourcePosition = { 101, 100 }, damageSourceKind = "default" })
check(near(S.health, 90), "contact_defense_halves_monster_hit", S.health)
-- projectile hit (projectile entity at sourcePosition) is not contact
S.entities[60] = { type = "projectile", pos = { 110, 100 } }
S.health = 100
applyDamageRequest({ damageType = "Damage", damage = 20, sourceEntityId = 50, sourcePosition = { 110, 100 } })
check(near(S.health, 80), "projectile_hit_not_contact", S.health)
setTotals({ def_projectile = 100 })
S.health = 100
applyDamageRequest({ damageType = "Damage", damage = 20, sourceEntityId = 50, sourcePosition = { 110, 100 } })
check(near(S.health, 90), "projectile_defense", S.health)
-- core defense present: conditional adds to it ((1+1)/(1+2))
setTotals({ core_defense = 100, def_boss = 100 })
S.entities[70] = { type = "monster", monster = "bossy", pos = { 101, 100 } }
S.health = 100
applyDamageRequest({ damageType = "Damage", damage = 30, sourceEntityId = 70, sourcePosition = { 101, 100 } })
check(near(S.health, 80), "boss_defense_on_top_of_core", S.health)

-- dot and hazard
setTotals({ def_dot = 50, def_hazard_dmg = 50 })
S.health = 100
applyDamageRequest({ damageType = "IgnoresDef", damage = 10, sourceEntityId = 1, damageSourceKind = "fire" })
check(near(S.health, 95), "dot_halved", S.health)
S.health = 100
applyDamageRequest({ damageType = "IgnoresDef", damage = 10, sourceEntityId = 1, damageSourceKind = "falling" })
check(near(S.health, 95), "fall_is_hazard", S.health)

-- dodge (random stubbed)
local realRandom = math.random
math.random = function() return 0.01 end
setTotals({ def_dodge = 15 })
S.health = 100
notes = applyDamageRequest({ damageType = "Damage", damage = 30, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(S.health == 100 and notes[1].negated == true, "dodge_negates")
math.random = function() return 0.5 end
applyDamageRequest({ damageType = "Damage", damage = 30, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(S.health == 70, "dodge_misses_sometimes")
math.random = realRandom

-- flat, hitcap, second wind, iframes, thorns, onhurt
setTotals({ def_flat = 4 })   -- tier 4 -> 6 per hit
S.health = 100
applyDamageRequest({ damageType = "Damage", damage = 10, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(near(S.health, 96), "flat_reduction", S.health)
setTotals({ def_hitcap = 1 })
S.health = 100
notes = applyDamageRequest({ damageType = "Damage", damage = 80, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(near(S.health, 65) and near(notes[1].healthLost, 35), "hitcap_35pct", S.health)
setTotals({ sus_secondwind = 1 })
S.health = 10
notes = applyDamageRequest({ damageType = "Damage", damage = 50, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(near(S.health, 31) and notes[1].hitType ~= "kill", "second_wind_saves", S.health)
S.health = 10
applyDamageRequest({ damageType = "Damage", damage = 50, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(S.health <= 0, "second_wind_cooldown")
S.health = 100
setTotals({ def_iframes = 0.2, en_onhurt = 10, shd_thorns = 50, mob_posthurt = 20 })
self.hitInvulnerabilityTime = 0.1
S.energy = 50
applyDamageRequest({ damageType = "Damage", damage = 10, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(near(self.hitInvulnerabilityTime, 0.3), "iframes_added", self.hitInvulnerabilityTime)
check(near(S.energy, 60), "energy_on_hurt")
check(#S.projectiles == 1 and near(S.projectiles[1][3].power, 5), "thorns_reflect")
check(B.state.postHurt > 0, "posthurt_timer")
applyDamageRequest({ damageType = "Damage", damage = 10, sourceEntityId = 50, sourcePosition = { 101, 100 } })
check(near(S.energy, 60), "energy_on_hurt_cooldown")

-- status duration on a Status request
setTotals({ def_statusdur = 50 })
local dr = { damageType = "Status", damage = 0, sourceEntityId = 50, statusEffects = { "burning" } }
applyDamageRequest(dr)
check(type(dr.statusEffects[1]) == "table" and near(dr.statusEffects[1].duration, 2.5), "statusdur_on_request")

-- regen + healingBonus(stat) + overheal
S.stats.healingBonus = 0.5
setTotals({ sus_regen = 60, shd_overheal = 10 })   -- 60%/min = 1%/s, x1.5
S.health = 50
tick(60)
check(near(S.health, 51.5, 0.01), "regen_per_second_with_bonus", S.health)
S.health = 100 S.absorb = 0
B.heal(5)
check(near(S.absorb, 5), "overheal_to_shield", S.absorb)
B.heal(50)
check(near(S.absorb, 10), "overheal_capped", S.absorb)
S.stats.healingBonus = nil

-- barrier: refills only after 8 s without damage
S.absorb = 0
setTotals({ shd_barrier = 20 })
B.state.lastDamage = B.state.time
tick(60)
check(S.absorb == 0, "barrier_waits")
tick(60 * 9)
check(near(S.absorb, 20, 0.01), "barrier_full", S.absorb)
setTotals({})
check(near(S.absorb, 0, 0.01), "barrier_removed_with_buff", S.absorb)

-- cleanse
S.active = { burning = true, glow = true }
setTotals({ sus_cleanse = 1 })
tick(2)
check(#S.removed == 1 and S.removed[1] == "burning", "cleanse_removes_negative")

-- movement: mob_speed through "effect" apply still handled here
S.mods = {}
setTotals({ mob_speed = 25 })
tick(1)
check(#S.mods >= 1 and near(S.mods[#S.mods].speedModifier, 1.25), "speed_modifier_applied")
-- double jump: fresh press in the air
setTotals({ mob_doublejump = 1 })
S.onGround = true tick(1)
S.onGround = false S.airTime = 0.3 S.vel = { 0, -5 } S.buffered = true S.setY = nil
tick(1)
check(S.setY == 42, "double_jump", S.setY)
S.setY = nil tick(1)
check(S.setY == nil, "double_jump_once_per_press")
S.onGround = true S.buffered = false S.vel = { 0, 0 } tick(1)

-- stat fallbacks: hook-applied stats go into cookBody, stat-applied ones (sus_healbonus) do not
setTotals({ uti_charisma = 10, sus_healbonus = 30 })
local cat = S.persistent.cookBody or {}
local has = {} for _, m in ipairs(cat) do if type(m) == "table" then has[m.stat] = true end end
check(has.fuCharisma and not has.healingBonus, "fallback_respects_stat_applies")

-- non-players: pure pass-through
-- ------------------------------------------------------------------ hazardscale
loaded = {}
local hz = {}
status.applySelfDamageRequest = function(dr) hz.dmg = dr.damage end
init, update = nil, nil
config = { getParameter = function(k) if k == "cookHazard" then return hz.kinds end end }
hz.kinds = "liquid_lava"
S.props.cookTotals = { env_liquid_lava = 40 }
fuWeatherBase = nil
require "/scripts/cook/hazardscale.lua"
init() update(1 / 60)
status.applySelfDamageRequest({ damage = 30 })
check(near(hz.dmg, 18), "hazard_liquid_scaled_from_totals", hz.dmg)
check(near(cookHazard.multiplier({ "madness", { kind = "liquid_elder", liquid = 45 } }, 45, function(k) return k == "liquid_elder" and 0.5 or 0.1 end), 0.5), "hazard_liquid_conditional")
check(near(cookHazard.multiplier({ "madness", { kind = "liquid_elder", liquid = 45 } }, 1, function(k) return k == "liquid_elder" and 0.5 or 0.1 end), 0.9), "hazard_liquid_condition_off")
check(near(cookHazard.multiplier("heat", nil, function() return 2 end), 0.25), "hazard_cap_75")
-- weather base family, stat path (env_heat is a stat apply)
loaded = {}
init, update = nil, nil
fuWeatherBase = { resistModifier = function(self) return 0.8 end }
hz.kinds = "heat"
S.stats.cookHazard_heat = 0.5
S.props.cookTotals = { env_heat = 50 }
require "/scripts/cook/hazardscale.lua"
init() update(1 / 60)
check(near(fuWeatherBase.resistModifier({}), 0.4), "weather_resist_modifier_scaled", fuWeatherBase.resistModifier({}))
S.stats.cookHazard_heat = 0
check(near(cookBodyShared.fraction("env_heat", "cookHazard_heat", { env_heat = 50 }), 0), "stat_applied_ids_not_counted_twice")

-- ------------------------------------------------------------------ techcost
for k, f in pairs(STATUS0) do status[k] = f end   -- every script has its own `status` table in game
loaded = {}
init, update = nil, nil
S.props.cookTotals = { en_techcost = 50 }
S.energy = 100
require "/scripts/cook/techcost.lua"
init() update(1 / 60)
status.overConsumeResource("energy", 40)
check(near(S.energy, 80), "techcost_halves_energy", S.energy)
check(near(cookTechCost.multiplier(0.9), 0.4), "techcost_cap_60")

-- ------------------------------------------------------------------ uti_stealth / uti_fishing / uti_mech / uti_mining
local ENT = {}
world.entity = function(id) local e = ENT[id] if not e then return nil end return { statusProperty = function(_, n) return e.props[n] end } end
world.entityType = function(id) return (ENT[id] or {}).type or (S.entities[id] or {}).type end
world.entityPosition = function(id) return (ENT[id] or {}).pos or (S.entities[id] or {}).pos end
ENT[5] = { type = "player", pos = { 30, 0 }, props = { cookTotals = { uti_stealth = 50, uti_fishing = 100, uti_mech = 50 } } }
ENT[6] = { type = "monster", pos = { 10, 0 }, props = {} }
loaded = {}
loaded["/scripts/actions/query.lua"] = true
function queryEntity(args) return true, { entity = 6, list = { 6, 5 } } end
require "/scripts/cook/stealthquery.lua"
local okQ, res = queryEntity({ position = { 0, 0 }, range = 40 })
check(okQ and #res.list == 1 and res.list[1] == 6, "stealth_drops_far_player")
okQ, res = queryEntity({ position = { 0, 0 }, range = 80 })
check(okQ and #res.list == 2, "stealth_keeps_near_player")

init, update = nil, nil
function init() self.ownerId = 5 self.spawnTimeRange = { 2, 6 } self.fishingSpawner = { getSpawn = function() return math.random() end } end
require "/scripts/cook/fishinglure.lua"
init()
check(near(self.spawnTimeRange[1], 1) and near(self.spawnTimeRange[2], 3), "fishing_faster_bites")
local realR = math.random
math.random = function(a, b) if a == nil then return 0.5 end return realR(a, b) end
check(near(self.fishingSpawner.getSpawn(), 0.25), "fishing_rarity_roll_halved")
check(math.random() == 0.5, "fishing_random_restored")
math.random = realR

init, update, applyDamage = nil, nil, nil
loaded["/vehicles/modularmech/modularmech.lua"] = true
local mechHit, spawned
function applyDamage(dr) mechHit = dr.damage end
function update() end
local realSpawn = world.spawnProjectile
world.spawnProjectile = function(t, pos, src, dir, track, params) spawned = params.power end
require "/scripts/cook/mechwrap.lua"
self.driverId = 5
update(1)
applyDamage({ damage = 30 })
world.spawnProjectile("x", { 0, 0 }, 5, { 1, 0 }, false, { power = 10 })
check(near(mechHit, 20) and near(spawned, 15), "mech_defense_and_damage", tostring(mechHit) .. " " .. tostring(spawned))
world.spawnProjectile = realSpawn

for k, f in pairs(STATUS0) do status[k] = f end
init, update = nil, nil
local MM = { name = "beamaxe", count = 1, parameters = { tileDamage = 1.2 } }
local MONEY = 100
player = { essentialItem = function() return DEEP(MM) end, giveEssentialItem = function(_, item) MM = item end,
           currency = function() return MONEY end, addCurrency = function(_, n) MONEY = MONEY + n end }
root.itemConfig = function() return { config = { tileDamage = 1 } } end
S.props.cookTotals = { uti_mining = 50 }
require "/scripts/cook/playerbody.lua"
update(1)
check(near(MM.parameters.tileDamage, 1.8), "mining_power_applied", MM.parameters.tileDamage)
update(1.1)
check(near(MM.parameters.tileDamage, 1.8), "mining_power_not_compounded")
MM.parameters.tileDamage = 2.0      -- an FU upgrade rewrote the value
update(1.1)
check(near(MM.parameters.tileDamage, 3.0), "mining_rebases_after_upgrade", MM.parameters.tileDamage)
S.props.cookTotals = {}
update(1.1)
check(near(MM.parameters.tileDamage, 2.0) and MM.parameters.cookMiningApplied == nil, "mining_restored")
S.props.cookTotals = { uti_pixels = 25 }
MONEY = MONEY + 10 update(0.1)
check(MONEY == 112, "pixels_bonus_on_gain_with_carry", MONEY)   -- 2.5 -> 2 now, 0.5 carried
MONEY = MONEY - 50 update(0.1)
check(MONEY == 62, "pixels_spending_ignored", MONEY)
MONEY = MONEY + 2 update(0.1)
check(MONEY == 65, "pixels_carry_paid_no_compounding", MONEY)  -- 0.5 + 0.5 = 1

print(string.format("t_cook_body: %d ok, %d failed", oks, fails))
if fails > 0 then os.exit(1) end
