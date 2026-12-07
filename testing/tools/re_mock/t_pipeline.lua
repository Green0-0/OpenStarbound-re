dofile("mock.lua") dofile("weapon_env.lua")
local S = { stats = {}, health = 100, maxHealth = 100, effects = {}, persistent = {}, selfDamage = {}, props = {} }
entity = { id = function() return 7 end }
world = { entityType = function() return "monster" end, monsterType = function() return "poptop" end, distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end }
mcontroller = { position = function() return {10, 0} end }
status = {
  stat = function(n) return S.stats[n] or 0 end,
  isResource = function(n) return n == "health" end,
  resource = function() return S.health end, resourceMax = function() return S.maxHealth end,
  resourcePositive = function() return S.health > 0 end,
  statusProperty = function(n, d) local v = S.props[n] if v == nil then return d end return v end,
  addEphemeralEffect = function(n, d, src) S.effects[#S.effects+1] = { n, d } end,
  setPersistentEffects = function(c, l) S.persistent[c] = l end,
  clearPersistentEffects = function(c) S.persistent[c] = nil end,
  applySelfDamageRequest = function(r) S.selfDamage[#S.selfDamage+1] = r local n = applyDamageRequest(r) S.lastSelf = n end,
}
-- "vanilla" primary
local inits, updates = 0, 0
function init() inits = inits + 1 end
function update(dt) updates = updates + 1 end
function applyDamageRequest(dr)
  local lost = math.min(S.health, dr.damage)
  S.health = S.health - lost
  return {{ sourceEntityId = dr.sourceEntityId, targetEntityId = 7, position = {10, 0}, damageDealt = dr.damage, healthLost = lost, hitType = S.health <= 0 and "kill" or "hit", damageSourceKind = dr.damageSourceKind, targetMaterialKind = "organic" }}
end
require "/scripts/re/damagepipeline.lua"
init() update(1/60)
check(inits == 1 and updates == 1, "wrapped init/update still call the originals")
-- vanilla request untouched
local n = applyDamageRequest({ damage = 10, damageType = "Damage", sourceEntityId = 3, damageSourceKind = "x" })
check(#n == 1 and n[1].damageDealt == 10 and n[1].sourceData == nil and n[1].negated == nil, "non-re request untouched")
S.health = 100
local function req(extra)
  local sd = { re = true, weapon = "W", attack = 5, kind = "basic", slot = "primary", ability = "a", element = "ice", origin = {0, 0} }
  for k, v in pairs(extra or {}) do sd[k] = v end
  return { damage = 10, damageType = "Damage", sourceEntityId = 3, damageSourceKind = "x", sourceData = sd }
end
n = applyDamageRequest(req({ target = {
  { type = "targetType", is = "creature", multiplier = 1.4 },
  { type = "targetHealth", above = 0.999, multiplier = 2 },
  { type = "distance", base = 0.5, perBlock = -0.05, min = 0, max = 0.5 },   -- 10 blocks -> +0
  { type = "distance", perBlock = 0.02, start = 5, max = 0.4 },                -- 5 blocks past -> +0.1
} }))
check(near(n[1].damageDealt, 10 * 1.4 * 2 * 1.0 * 1.1, 1e-6), "target modifiers", n[1].damageDealt)
check(n[1].sourceData.weapon == "W" and n[1].sourceData.target == nil and n[1].targetType == "creature" and n[1].killed == false and near(n[1].targetHealthBefore, 100) and n[1].negated == false and n[1].boss == false, "notification schema")
-- not at max health anymore
n = applyDamageRequest(req({ target = { { type = "targetHealth", above = 0.999, multiplier = 2 } } }))
check(near(n[1].damageDealt, 10), "max-health modifier off after first hit", n[1].damageDealt)
-- vulnerability stats
S.stats.reDamageTaken = 0.3 S.stats.reDamageTaken_ice = 0.35
n = applyDamageRequest(req())
check(near(n[1].damageDealt, 16.5), "reDamageTaken + element", n[1].damageDealt)
n = applyDamageRequest({ damage = 10, damageType = "Damage", sourceEntityId = 3, damageSourceKind = "x" })
check(near(n[1].damageDealt, 13), "reDamageTaken on vanilla request", n[1].damageDealt)
S.stats = {}
-- exclude
n = applyDamageRequest(req({ exclude = 7 }))
check(#n == 0, "exclude")
-- on hit: status effect with cooldown + firstHit + boss immunity, stack, dot, custom script
S.health = 100 S.maxHealth = 100
local onHit = {
  { type = "statusEffect", effect = "re_freeze", duration = 0.5, cooldown = 2, bossImmune = true },
  { type = "stack", id = "vuln", max = 3, duration = 5, stats = { reDamageTaken = 0.03 } },
  { type = "dot", fraction = 0.3, duration = 5, interval = 0.5 },
  { type = "re_ref_mark", script = "/re/traits/re_ref_mark.target.lua", effect = "glow", duration = 5 },
  { type = "nope" },
}
n = applyDamageRequest(req({ onHit = onHit }))
check(S.effects[1] and S.effects[1][1] == "re_freeze" and S.effects[2] and S.effects[2][1] == "glow", "status effect + custom target script effect", #S.effects)
check(S.persistent.re_stacks and near(S.persistent.re_stacks[1].amount, 0.03), "stack 1")
applyDamageRequest(req({ onHit = onHit })) applyDamageRequest(req({ onHit = onHit })) applyDamageRequest(req({ onHit = onHit }))
check(near(S.persistent.re_stacks[1].amount, 0.09), "stack capped at 3", S.persistent.re_stacks[1].amount)
local freezes = 0 for _, e in ipairs(S.effects) do if e[1] == "re_freeze" then freezes = freezes + 1 end end
check(freezes == 1, "internal cooldown", freezes)
-- dot ticks: 4 dots of 3 total each over 10 ticks -> 0.3 per tick each
local h0 = S.health
for i = 1, 31 do update(1/60) end
check(#S.selfDamage == 4 and near(S.selfDamage[1].damage, 0.3) and S.selfDamage[1].sourceData.noProc == true, "dot tick", #S.selfDamage)
check(S.lastSelf[1].sourceData.dot == true and S.lastSelf[1].sourceData.weapon == "W", "dot notification attributed")
for i = 1, 60 * 6 do update(1/60) end
check(#S.selfDamage == 40 and near(h0 - S.health, 12, 1e-4), "dot total = 30% of 4 hits", h0 - S.health)
check(S.persistent.re_stacks == nil, "stacks expired")
local u = updates update(1/60)
-- boss
S.stats.reBoss = 1 S.effects = {}
for i = 1, 200 do update(1/60) end
applyDamageRequest(req({ onHit = { onHit[1] } }))
check(#S.effects == 0, "boss immune")
S.stats = {}
-- negation
S.stats.reNegateDamage = 1 local hb = S.health
n = applyDamageRequest({ damage = 50, damageType = "Damage", sourceEntityId = 3, damageSourceKind = "x" })
check(#n == 1 and n[1].negated == true and n[1].damageDealt == 0 and S.health == hb and n[1].hitType == "ShieldHit", "negated vanilla hit reported")
n = applyDamageRequest(req())
check(n[1].negated and n[1].sourceData.weapon == "W", "negated re hit reported with sourceData")
S.stats = {}
-- kill
S.health = 5
n = applyDamageRequest(req())
check(n[1].killed == true, "killed flag")
-- hits.lua reads it
require "/scripts/re/hits.lua"
local hit = reHits.toHit(n[1], "W")
check(hit and hit.killed and hit.targetType == "creature" and hit.attackId == 5 and reHits.toHit(n[1], "other") == nil, "hits.toHit")
print("FAILS", FAILS or 0, "LOG", #LOG)
