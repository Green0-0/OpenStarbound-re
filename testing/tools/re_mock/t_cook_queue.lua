-- Offline test of /scripts/cook/queue.lua (cooking overhaul, DESIGN 8.1) with a fake status table.
-- Run from this directory: lua t_cook_queue.lua   (plain lua 5.3+/luajit, no mock.lua needed)
local REPO = "/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re"
local fails, passes = 0, 0
local function check(cond, name, detail)
  if cond then passes = passes + 1 else fails = fails + 1 print("FAIL " .. name .. (detail ~= nil and (": " .. tostring(detail)) or "")) end
end
local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) <= (eps or 1e-6) end

-- ------------------------------------------------------------------ fakes
local BUFFS = {
  budget = { stepThreshold = 0.25, stepHigh = 0.75 },
  buffs = {
    core_damage = { mode = "L", apply = {
      { kind = "stat", stat = "powerMultiplier", op = "effectiveMultiplier", scale = 0.01 },
      { kind = "stat", stat = "reFood_damage", op = "value", scale = 0.01 } } },
    core_health = { mode = "L", apply = { { kind = "stat", stat = "maxHealth", op = "effectiveMultiplier", scale = 0.01 } } },
    core_defense = { mode = "L", apply = { { kind = "hook", hook = "core_defense" } } },   -- D1's form
    eat_heal = { mode = "I", apply = { { kind = "hook", hook = "eat_heal" } } },
    env_hunger = { mode = "L", hardCap = 50, apply = { { kind = "stat", stat = "foodDelta", op = "baseMultiplier", scale = -0.01 } } },
    off_pierce = { mode = "S", unit = "+1", hardCap = 2, apply = { { kind = "stat", stat = "reFood_pierce", op = "value", scale = 1 } } },
    mob_doublejump = { mode = "S", apply = { { kind = "effect", effect = "doublejump" } } },
    env_glow = { mode = "T", apply = { { kind = "effect", effect = "glow" } } },
    proc_burn = { mode = "C", apply = { { kind = "hook", hook = "proc_burn" } } },
    off_critchance = { mode = "L", hardCap = 35, apply = { { kind = "stat", stat = "critChance", op = "value", scale = 1 } } },
  }
}
local ITEMCFG = {
  cookedmeat = { config = { cookFood = { name = "Cooked Meat", fill = 20, tier = 1,
    buffs = { { id = "core_damage", value = -15 }, { id = "core_defense", value = -15 } } } } },
  fumadnessresource = { config = {} },
}
local S
local function resetS()
  S = { res = { food = 0, health = 100, energy = 100 }, max = { food = 70, health = 100, energy = 100 },
        props = {}, writes = {}, persistent = {}, ephemeral = {}, removed = {}, spawned = {}, setPersistentCalls = 0 }
end
resetS()
root = {
  assetJson = function(p) if p == "/cook/buffs.config" then return BUFFS end error("no asset " .. p) end,
  itemConfig = function(d) local n = type(d) == "table" and d.name or d return ITEMCFG[n] end,
}
sb = { logWarn = function(f, ...) print("WARN " .. string.format(f, ...)) end, logInfo = function() end }
world = { time = function() return 0 end, spawnItem = function(n, p, c) S.spawned[#S.spawned + 1] = { n, c } end }
entity = { entityType = function() return S.kind or "player" end, id = function() return 1 end, position = function() return { 0, 0 } end }
script = { updateDt = function() return 1 / 60 end }
local handlers = {}
message = { setHandler = function(n, f) handlers[n] = f end }
status = {
  isResource = function(n) return S.max[n] ~= nil end,
  resource = function(n) return S.res[n] end,
  resourceMax = function(n) return S.max[n] end,
  resourcePositive = function(n) return S.res[n] > 0 end,
  setResource = function(n, v) S.res[n] = math.max(0, math.min(S.max[n], v)) end,
  modifyResource = function(n, d) S.res[n] = math.max(0, math.min(S.max[n], S.res[n] + d)) end,
  modifyResourcePercentage = function(n, p) S.res[n] = math.max(0, math.min(S.max[n], S.res[n] + p * S.max[n])) end,
  statusProperty = function(n, d) local v = S.props[n] if v == nil then return d end return v end,
  setStatusProperty = function(n, v) S.props[n] = v S.writes[n] = (S.writes[n] or 0) + 1 end,
  setPersistentEffects = function(c, l) S.persistent[c] = l S.setPersistentCalls = S.setPersistentCalls + 1 end,
  clearPersistentEffects = function(c) S.persistent[c] = nil end,
  addEphemeralEffect = function(n, d) S.ephemeral[n] = d end,
  removeEphemeralEffect = function(n) S.removed[n] = true end,
  stat = function() return 0 end,
}
local primaryInit, primaryUpdate = 0, 0
function init() primaryInit = primaryInit + 1 end
function update() primaryUpdate = primaryUpdate + 1 end

dofile(REPO .. "/assets/cook/scripts/cook/queue.lua")
local Q = cookQueue
local st = Q.state

local function mods()
  local out = {}
  for _, m in ipairs(S.persistent.cookFood or {}) do
    if type(m) == "table" then out[m.stat .. ":" .. (m.amount and "v" or m.baseMultiplier and "b" or "e")] = m.amount or m.baseMultiplier or m.effectiveMultiplier
    else out[m] = true end
  end
  return out
end
local function tick(n) for _ = 1, n or 1 do update(1 / 60) end end
local function food(fill, buffs, extra)
  local cf = { name = "F" .. fill, fill = fill, tier = 3, effectiveness = 1, color = "#ff0000", buffs = buffs }
  for k, v in pairs(extra or {}) do cf[k] = v end
  return { name = "cook_food", count = 1, parameters = { cookFood = cf } }
end
local function eat(d) return handlers["cook.eat"]("cook.eat", true, d) end

-- ------------------------------------------------------------------ non-players do nothing
S.kind = "monster"
init() tick(2)
check(primaryInit == 1 and primaryUpdate == 2, "wrapped init/update call the originals")
check(not st.active and S.props.cookQueue == nil and handlers["cook.eat"] == nil, "inactive for monsters")

-- ------------------------------------------------------------------ eat
S.kind = "player"
init()
check(st.active and handlers["cook.eat"] and handlers["cook.queueInfo"], "active for players, handlers set")
check(eat(food(35, { { id = "core_damage", value = 100 } })) == true, "eat returns true")
check(near(S.res.food, 35), "food resource = queue sum after eat", S.res.food)
check(#S.props.cookQueue == 1 and S.props.cookQueue[1].amount == 35, "queue written on eat")
check(near(S.props.cookTotals.core_damage, 50), "half gauge of +100% damage = +50", S.props.cookTotals.core_damage)
local m = mods()
check(near(m["powerMultiplier:e"], 1.5) and near(m["reFood_damage:v"], 0.5), "stat ops: effectiveMultiplier / value", m["powerMultiplier:e"])

-- second food, totals sum by share
eat(food(35, { { id = "core_damage", value = 50 }, { id = "core_defense", value = 100 } }))
check(near(S.res.food, 70) and #st.queue == 2, "two foods fill the gauge")
check(near(S.props.cookTotals.core_damage, 75), "damage 100*0.5 + 50*0.5 = 75", S.props.cookTotals.core_damage)
check(near(S.props.cookTotals.core_defense, 50), "defense 50")
m = mods()
check(near(m["reDamageTaken:v"], 1 / 1.5 - 1), "defense 50% -> reDamageTaken = 1/1.5 - 1", m["reDamageTaken:v"])

-- ------------------------------------------------------------------ force eat: overflow trims the oldest
eat(food(20, { { id = "core_health", value = 70 } }))
check(#st.queue == 3 and near(st.queue[1].amount, 15), "overflow trimmed oldest 35 -> 15", st.queue[1].amount)
check(near(Q.sum(), 70) and near(S.res.food, 70), "sum stays maxFood")
check(near(S.props.cookTotals.core_health, 20), "70 * 20/70 = 20", S.props.cookTotals.core_health)
-- overflow larger than the oldest entry removes it entirely
eat(food(30, {}))
check(#st.queue == 3 and st.queue[1].name == "F35" and near(st.queue[1].amount, 20), "oldest removed, next trimmed", st.queue[1].amount)

-- ------------------------------------------------------------------ drain from oldest
local before1 = st.queue[1].amount
S.res.food = S.res.food - 5
tick(1)
check(near(st.queue[1].amount, before1 - 5) and near(Q.sum(), 65), "drain comes off the oldest entry")
S.res.food = S.res.food - 22   -- more than the oldest (15 left)
tick(1)
check(#st.queue == 2 and near(Q.sum(), 43), "drain crosses entries", Q.sum())
-- network budget: small drift neither re-applies modifiers nor rewrites the queue property
tick(31)   -- settle the structural change above
local calls = S.setPersistentCalls
local qprop = S.writes.cookQueue
for _ = 1, 120 do S.res.food = S.res.food - 0.001 tick(1) end   -- 2 s of vanilla-like drain
check(S.setPersistentCalls == calls, "drift < 1 % does not re-apply modifiers", S.setPersistentCalls - calls)
check(S.writes.cookQueue == qprop, "drift does not rewrite cookQueue before 5 s")
for _ = 1, 200 do S.res.food = S.res.food - 0.001 tick(1) end   -- past 5 s
check(S.writes.cookQueue == qprop + 1, "drift rewrites cookQueue once after 5 s", S.writes.cookQueue - qprop)
local tot0 = S.writes.cookTotals
S.res.food = S.res.food - 3        -- large drain inside the oldest entry: > 1 % relative
tick(31)
check(S.writes.cookTotals > tot0 and S.setPersistentCalls > calls, "large change re-applies")
-- entry removal is applied (structural) even when totals barely move
local n = #st.queue
qprop = S.writes.cookQueue
S.res.food = S.res.food - st.queue[1].amount
tick(31)
check(#st.queue == n - 1 and S.writes.cookQueue > qprop and #S.props.cookQueue == n - 1, "entry removal rewrites the queue")

-- ------------------------------------------------------------------ plain entries
S.res.food = S.res.food + 10
tick(1)
check(st.queue[#st.queue].plain and near(st.queue[#st.queue].amount, 10), "non-cook gain -> plain entry")
S.res.food = S.res.food + 2
tick(1)
check(near(st.queue[#st.queue].amount, 12) and st.queue[#st.queue - 1].plain ~= true, "gains merge into newest plain entry")
check(#st.queue[#st.queue].buffs == 0 and st.queue[#st.queue].color == Q.PLAIN_COLOR, "plain entry is grey without buffs")

-- ------------------------------------------------------------------ standard food from item config
handlers["cook.clearQueue"](nil, true)
check(#st.queue == 0 and S.res.food == 0, "clearQueue empties queue and food")
eat({ name = "cookedmeat", count = 1, parameters = {} })
check(#st.queue == 1 and st.queue[1].name == "Cooked Meat" and near(st.queue[1].amount, 20), "standard food reads cookFood from item config")
check(near(S.props.cookTotals.core_damage, -15 * 20 / 70), "weakening debuff scaled by share")
m = mods()
check(near(m["reDamageTaken:v"], 1 / (1 - 15 * 20 / 7000) - 1), "negative defense raises damage taken", m["reDamageTaken:v"])
check(eat({ name = "unknownthing", count = 1, parameters = {} }) == false, "items without cookFood are ignored")
local nq = #st.queue
check(handlers["cook.eat"]("cook.eat", false, food(10, { { id = "core_damage", value = 100 } })) == false and #st.queue == nq, "remote cook.eat rejected")
-- values clamped to the food cap (+ the food's own latents)
BUFFS.buffs.core_damage.cap = 150
st.defs = nil
local e1 = Q.entryFor({ fill = 10, buffs = { { id = "core_damage", value = 9999 } } })
check(e1.buffs[1].value == 150, "value clamped to food cap", e1.buffs[1].value)
e1 = Q.entryFor({ fill = 10, buffs = { { id = "core_damage", value = -9999 } } })
check(e1.buffs[1].value == -150, "negative value clamped to -cap")
e1 = Q.entryFor({ fill = 10, buffs = { { id = "core_damage", value = 170 } }, latents = { { id = "core_damage", value = 20 } } })
check(e1.buffs[1].value == 170 and e1.buffs[1].latent, "latents may exceed the cap by their own value")
e1 = Q.entryFor({ fill = 10, buffs = { { id = "core_damage", value = 999 } }, latents = { { id = "core_damage", value = 500 } } })
check(e1.buffs[1].value == 250, "latent allowance capped (5 x 20)", e1.buffs[1].value)

-- ------------------------------------------------------------------ pure totals: modes and caps
local defs = Q.defs()
local function T(queue, maxFood) return Q.computeTotals(queue, maxFood or 100, defs) end
local function E(amount, buffs, eff, tier) return { amount = amount, buffs = buffs, effectiveness = eff or 1, tier = tier or 3 } end
local t = T({ E(20, { { id = "off_pierce", value = 1 } }) })
check(t.off_pierce == nil, "S: 20% share -> inactive")
t = T({ E(25, { { id = "off_pierce", value = 1 } }) })
check(t.off_pierce == 1, "S: 25% share -> +1", t.off_pierce)
t = T({ E(40, { { id = "off_pierce", value = 1 } }), E(40, { { id = "off_pierce", value = 1 } }) })
check(t.off_pierce == 2, "S integer: 80% -> +2", t.off_pierce)
t = T({ E(100, { { id = "off_pierce", value = 2 } }) })
check(t.off_pierce == 2, "S: hard cap 2", t.off_pierce)
t = T({ E(30, { { id = "off_pierce", value = 1 } }, 0.75) })
check(t.off_pierce == nil, "S: share x effectiveness 0.225 < 0.25")
t = T({ E(30, { { id = "off_pierce", value = 1, latent = true } }, 0.75) })
check(t.off_pierce == 1, "S: latent contributions ignore effectiveness")
t = T({ E(50, { { id = "mob_doublejump", value = 1 } }) })
check(t.mob_doublejump == 1, "S on/off -> 1")
t = T({ E(30, { { id = "env_glow", value = 1 } }, 1, 5), E(10, { { id = "env_glow", value = 1 } }, 1, 7) })
check(t.env_glow == 7, "T: total = highest tier of carrying foods", t.env_glow)
t = T({ E(50, { { id = "proc_burn", value = 20 } }) })
check(near(t.proc_burn, 10), "C: chance linear in share")
t = T({ E(100, { { id = "off_critchance", value = 25 } }), E(100, { { id = "off_critchance", value = 25 } }) }, 100)
check(t.off_critchance == 35, "L: hard cap 35", t.off_critchance)
t = T({ E(100, { { id = "env_hunger", value = -80 } }) })
check(t.env_hunger == -50, "hard cap is symmetric", t.env_hunger)
t = T({ E(50, { { id = "unknown_buff", value = 10 } }) })
check(near(t.unknown_buff, 5), "unknown ids are linear and reported")
t = T({ E(100, { { id = "eat_heal", value = 20 } }) })
check(t.eat_heal == nil, "mode I ids never become totals")
local dm = Q.buildModifiers({ core_defense = 100 }, defs)
check(#dm == 1 and dm[1].stat == "reDamageTaken" and near(dm[1].amount, -0.5), "core_defense hook form -> reDamageTaken -0.5")
local defsStat = { buffs = { core_defense = { apply = { { kind = "stat", stat = "reDamageTaken", op = "value", scale = 0.01 } } } } }
dm = Q.buildModifiers({ core_defense = 100 }, defsStat)
check(#dm == 1 and near(dm[1].amount, -0.5), "core_defense stat form -> one modifier, not two")
dm = Q.buildModifiers({ core_defense = 50 }, { buffs = {} })
check(#dm == 1 and near(dm[1].amount, 1 / 1.5 - 1), "core_defense without catalogue entry still applies")
local mm = Q.buildModifiers({ mob_doublejump = 1, env_hunger = 35, proc_burn = 4 }, defs)
local sawEffect, sawStat, sawHunger = false, false, false
for _, x in ipairs(mm) do
  if x == "cook_doublejump" then sawEffect = true end
  if type(x) == "table" and x.stat == "cook_mob_doublejump" and x.amount == 1 then sawStat = true end
  if type(x) == "table" and x.stat == "foodDelta" and near(x.baseMultiplier, 0.65) then sawHunger = true end
end
check(sawEffect and sawStat, "effect kind: cook_<effect> + stat cook_<id>")
check(sawHunger, "env_hunger -> foodDelta baseMultiplier 0.65")
check(#mm == 3, "hooks add nothing", #mm)

-- ------------------------------------------------------------------ maxFood change (race perks)
handlers["cook.clearQueue"](nil, true)
eat(food(35, { { id = "core_damage", value = 100 } }))
eat(food(14, { { id = "core_health", value = 50 } }))
-- engine (StatSet::update): a maxStat resource keeps its percentage when the max changes
local function setMax(m) S.res.food = S.res.food * m / S.max.food S.max.food = m end
setMax(100)
tick(31)
check(#st.queue == 2 and not st.queue[#st.queue].plain, "maxFood rise (uti_appetite) adds no plain entry", #st.queue)
check(near(st.queue[1].amount, 50) and near(st.queue[2].amount, 20), "entries scale with the max", st.queue[1].amount)
check(near(S.props.cookTotals.core_damage, 50) and near(S.props.cookTotals.core_health, 10), "shares unchanged by a max change", S.props.cookTotals.core_damage)
setMax(60)
tick(31)
check(#st.queue == 2 and near(st.queue[1].amount, 30) and near(Q.sum(), S.res.food), "maxFood drop drains nothing", st.queue[1].amount)
-- a max change between ticks, then eating: the queue catches up first
setMax(70)
eat(food(7, {}))
check(#st.queue == 3 and near(st.queue[1].amount, 35) and near(Q.sum(), 56) and near(S.res.food, 56), "eat after an unseen max change", Q.sum())

-- ------------------------------------------------------------------ hunger disabled / admin (engine resets food to max)
handlers["cook.clearQueue"](nil, true)
eat(food(70, { { id = "core_damage", value = 100 } }))
for _ = 1, 120 do
  S.res.food = S.res.food - 0.001      -- stat tick drains
  tick(1)
  S.res.food = S.max.food              -- Player::update resetResource("food")
end
check(#st.queue == 1 and st.queue[1].amount > 69.99, "reset-to-max mode: buffs do not drain away", st.queue[1].amount)
check(not st.queue[#st.queue].plain, "no plain entries pile up")

-- ------------------------------------------------------------------ on-eat effects
handlers["cook.clearQueue"](nil, true)
S.res.health, S.res.energy = 50, 10
eat(food(10, {}, { onEat = { { id = "eat_heal", value = 20 }, { id = "eat_energy", value = 50 }, { id = "eat_cleanse" },
  { id = "eat_warm" }, { id = "eat_cool", value = 30 }, { id = "eat_madness", value = 7 }, { id = "eat_drunk", value = 2 },
  { id = "eat_rush" }, { id = "eat_glow" }, { id = "eat_novelty", effect = "nude" } } }))
check(S.res.health == 70 and S.res.energy == 60, "heal 20% / energy 50%")
local healed
cookBody = { heal = function(a) healed = a end }
eat(food(1, {}, { onEat = { { id = "eat_heal", value = 30 } } }))
check(healed == nil, "eat_heal on cooldown right after the first (entry still added)")
check(st.queue[#st.queue].name == "F1", "food on cooldown still queued")
tick(10 * 60 + 2)
eat(food(1, {}, { onEat = { { id = "eat_heal", value = 30 } } }))
check(near(healed, 30), "eat_heal after cooldown goes through cookBody.heal (overflow -> shd_overheal)", healed)
cookBody = nil
BUFFS.buffs.eat_heal.cooldown = 0
st.defs = nil
local h0 = S.res.health
S.res.health = 10
eat(food(1, {}, { onEat = { { id = "eat_heal", value = 5 } } }))
eat(food(1, {}, { onEat = { { id = "eat_heal", value = 5 } } }))
check(S.res.health == 20, "buffs.config cooldown 0 disables the cooldown", S.res.health)
S.res.health = h0
BUFFS.buffs.eat_heal.cooldown = nil
st.defs = nil
check(S.removed.burning and S.removed.frostslow, "cleanse removes burning / chill")
check(S.ephemeral.cook_eat_warm == 60 and S.ephemeral.cook_eat_cool == 30, "warm 60 s default, cool 30 s")
check(S.spawned[1] and S.spawned[1][1] == "fumadnessresource" and S.spawned[1][2] == 7, "madness spawns FU research items")
check(S.ephemeral.cook_eat_drunk == 60 and S.ephemeral.glow == 120 and S.ephemeral.nude == 60, "drunk / glow / novelty")
check(S.persistent.cookEatRush ~= nil, "rush category on")
tick(30 * 60 + 2)
check(S.persistent.cookEatRush == nil, "rush ends after 30 s")

-- ------------------------------------------------------------------ death / reset
handlers["cook.clearQueue"](nil, true)
eat(food(50, { { id = "core_damage", value = 100 } }))
-- engine: clear properties, refill food on revive, send cook.reset
S.props.cookQueue, S.props.cookTotals, S.persistent.cookFood = nil, nil, nil
S.res.food = 70
check(handlers["cook.reset"]("cook.reset", false) == false and #st.queue == 1 and not st.queue[1].plain, "remote cook.reset rejected")
handlers["cook.reset"]("cook.reset", true)
check(#st.queue == 1 and st.queue[1].plain and near(st.queue[1].amount, 70), "reset: refilled gauge becomes one plain entry")
check(S.props.cookTotals ~= nil and next(S.props.cookTotals) == nil, "reset: totals empty")
check(#S.props.cookQueue == 1 and S.props.cookQueue[1].plain, "reset: old queue not written back")
-- player seen dead
eat(food(20, { { id = "core_damage", value = 100 } }))
S.res.health = 0
tick(1)
check(not Q.hasBuffs(), "dead player loses buff entries")
S.res.health = 100
-- property cleared externally
eat(food(20, { { id = "core_damage", value = 100 } }))
S.props.cookQueue = nil
tick(31)
check(not Q.hasBuffs() and S.props.cookQueue ~= nil, "external property clear drops cached queue")

-- ------------------------------------------------------------------ queueInfo
local info = handlers["cook.queueInfo"]()
check(type(info.queue) == "table" and info.maxFood == 70 and type(info.totals) == "table", "queueInfo shape")

-- ------------------------------------------------------------------ persistence across init
handlers["cook.clearQueue"](nil, true)
eat(food(30, { { id = "core_damage", value = 100 } }))
tick(31)
local saved = S.props.cookQueue
init()
check(#st.queue == 1 and near(st.queue[1].amount, 30) and near(S.props.cookTotals.core_damage, 300 / 7), "init reloads queue from property")
check(saved ~= nil, "saved")

print(string.format("%d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
