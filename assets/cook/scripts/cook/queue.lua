-- cook: the food buff queue (doc/cooking-overhaul/DESIGN.md 8.1, runtime.md "Queue").
--
-- Loaded into EVERY status controller through /re/statushooks.config primaryScriptSources
-- (patched in by /re/statushooks.config.patch of the re_cooking source). It only does work
-- for players; for everything else the wrapped init/update are plain pass-throughs.
--
-- State
--   status property cookQueue  : array, oldest first, of
--       { amount, fill, name, icon, directives, color, tier, effectiveness, eatenAt, plain?,
--         buffs = { {id, value, latent?} } }
--   status property cookTotals : { buffId = effective total } (after share, mode and hard cap)
--   persistent effect category "cookFood": stat modifiers + cook_<effect> unique effects
-- The `food` resource is the queue sum; the queue follows the resource every tick
-- (drain from the oldest entry, unknown gains become a grey "plain" entry).
--
-- Messages (handled on the player's master side)
--   cook.eat (itemDescriptor)  -> true   push the food, trim the oldest on overflow, on-eat effects
--   cook.queueInfo ()          -> { queue, totals, weights, food, maxFood }
--   cook.clearQueue ()         -> true   (local only: debug / tests)
--   cook.reset ()              -> true   (sent by the engine after it cleared everything on death)

cookQueue = cookQueue or {}
local Q = cookQueue

Q.PLAIN_COLOR = "#8e8e8e"
Q.RECOMPUTE_INTERVAL = 0.5     -- seconds between recomputations while the queue drains
Q.PROPERTY_CHECK_INTERVAL = 0.5
Q.EPS_DRAIN = 1e-6             -- any loss of food counts (one tick of vanilla drain is ~1e-3)
Q.EPS_GAIN = 1e-4              -- gains below this are float noise
Q.MIN_AMOUNT = 1e-3            -- entries below this are removed
Q.STEP_HIGH = 0.75             -- integer S-mode stats get +1 more at this summed weight
Q.SAVE_DRIFT_INTERVAL = 5     -- amount drift alone rewrites cookQueue at most this often
Q.APPLY_RELATIVE = 0.01        -- drift re-applies modifiers / cookTotals only past 1 % relative change
Q.EAT_COOLDOWN = { eat_heal = 10, eat_energy = 10, eat_rush = 10, eat_madness = 10 }  -- s; buffs.config "cooldown" overrides
Q.LATENT_ALLOWANCE = 100       -- display value a food may exceed a buff's food cap by (latents: 5 x 20)
Q.CATEGORY = "cookFood"
Q.RUSH_CATEGORY = "cookEatRush"

Q.CLEANSE = {
  "burning", "burningnapalm", "frozenburning", "shoggothburn",
  "frostslow", "suddenchill1", "suddenchill2", "suddenchill3",
  "weakpoison", "cattlepoison", "darkwaterpoison", "mercurypoison", "contaminatedpoison",
  "biooozepoison", "biooozepoison2", "biooozepoisonshort", "wretchelpoisoning",
  "slimeslow", "mudslow", "tarslow", "glueslow", "staffslow", "staffslow2", "jungleslow",
  "snowslow", "slushslow", "honeyslow", "honeyslow2", "fumudslow", "fuclayslow",
  "blacktarslow", "cosmicslow", "windslow", "bleedingshort", "bleedinglong", "bleeding05"
}
Q.NOVELTY = { nude = true, cook_eat_novelty = true }

local st = {
  active = false,
  queue = {},
  sum = 0,
  maxFood = 0,
  dirty = true,        -- amounts drifted: totals need recomputing
  saveDirty = false,   -- cookQueue property differs from the state (drift only)
  structural = false,  -- entries added / removed or maxFood changed: write and apply at the next recompute
  saveTimer = 0,
  appliedTotals = nil,
  clock = 0,
  eatReady = {},
  timer = 0,
  propTimer = 0,
  wroteNonEmpty = false,
  totals = {},
  weights = {},
  effectsKey = nil,
  totalsKey = nil,
  rushTimer = nil,
  defs = nil
}
Q.state = st

-- ------------------------------------------------------------------ helpers

local function now()
  local ok, t = pcall(function() return os.time() end)
  if ok and t then return t end
  ok, t = pcall(world.time)
  return ok and t or 0
end

local function num(v, d)
  if type(v) == "number" and v == v then return v end
  return d
end

local function copyBuffs(list, latentIds)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, b in ipairs(list) do
    local id, value
    if type(b) == "table" then
      id, value = b.id or b[1], b.value or b[2]
    end
    if type(id) == "string" and type(value) == "number" then
      local e = { id = id, value = value }
      if latentIds and latentIds[id] and b.latent ~= false then e.latent = true end
      if b.latent == true then e.latent = true end
      out[#out + 1] = e
    end
  end
  return out
end

-- Stable string of a JSON-like value (sorted keys) to detect changes cheaply.
local function key(v)
  local t = type(v)
  if t == "number" then return string.format("%.5g", v) end
  if t ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. key(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
Q.key = key

local function jsonObject()
  if type(jobject) == "function" then return jobject() end
  return {}
end

-- ------------------------------------------------------------------ buff catalogue

function Q.defs()
  if st.defs then return st.defs end
  local ok, cfg = pcall(root.assetJson, "/cook/buffs.config")
  if not ok or type(cfg) ~= "table" then cfg = {} end
  local budget = type(cfg.budget) == "table" and cfg.budget or {}
  local latents = type(cfg.latents) == "table" and cfg.latents or {}
  local latentMax = Q.LATENT_ALLOWANCE
  if type(latents.maxContributions) == "number" and type(latents.legendary) == "number" then
    latentMax = latents.maxContributions * latents.legendary
  end
  st.defs = {
    latentMax = latentMax,
    buffs = type(cfg.buffs) == "table" and cfg.buffs or {},
    stepThreshold = num(budget.stepThreshold, 0.25),
    stepHigh = num(budget.stepHigh, num(budget.stepThresholdHigh, Q.STEP_HIGH))
  }
  return st.defs
end

-- ------------------------------------------------------------------ queue operations

function Q.maxFood()
  if not status.isResource("food") then return 0 end
  return num(status.resourceMax("food"), 0)
end

function Q.sum(queue)
  local s = 0
  for _, e in ipairs(queue or st.queue) do s = s + (e.amount or 0) end
  return s
end

-- Remove `amount` food from the oldest entries. Returns what was removed and how many entries went.
function Q.drain(amount, queue)
  queue = queue or st.queue
  local left, removed = amount, 0
  while left > 0 and #queue > 0 do
    local e = queue[1]
    if e.amount > left then
      e.amount = e.amount - left
      left = 0
      if e.amount < Q.MIN_AMOUNT then table.remove(queue, 1) removed = removed + 1 end
    else
      left = left - e.amount
      table.remove(queue, 1)
      removed = removed + 1
    end
  end
  return amount - left, removed
end

function Q.plainEntry(amount)
  return { amount = amount, fill = amount, name = "Food", color = Q.PLAIN_COLOR, tier = 0,
           buffs = {}, plain = true, effectiveness = 1, eatenAt = now() }
end

-- Food from a non-cook source: grows the newest plain entry, or appends one.
function Q.addPlain(amount, queue)
  queue = queue or st.queue
  local last = queue[#queue]
  if last and last.plain then
    last.amount = last.amount + amount
    last.fill = math.max(last.fill or 0, last.amount)
    return false
  end
  queue[#queue + 1] = Q.plainEntry(amount)
  return true
end

-- Entry for a cookFood block (item parameter, or item config for standard foods).
-- Buff values are clamped to each buff's food cap (both signs), plus what the food's own latents
-- add to that id (at most defs.latentMax): a crafted descriptor cannot carry arbitrary values.
function Q.entryFor(cookFood, defs)
  defs = defs or Q.defs()
  local fill = num(cookFood.fill, 0)
  local latentIds, latentSum = {}, {}
  if type(cookFood.latents) == "table" then
    for _, l in ipairs(cookFood.latents) do
      if type(l) == "table" and type(l.id) == "string" then
        latentIds[l.id] = true
        latentSum[l.id] = (latentSum[l.id] or 0) + math.abs(num(l.value, 0))
      end
    end
  end
  local buffs = copyBuffs(cookFood.buffs, latentIds)
  for _, b in ipairs(buffs) do
    local def = defs.buffs[b.id]
    local cap = def and num(def.cap, nil)
    if cap then
      local limit = cap + math.min(latentSum[b.id] or 0, defs.latentMax or Q.LATENT_ALLOWANCE)
      b.value = math.max(-limit, math.min(limit, b.value))
    end
  end
  return {
    amount = fill,
    fill = fill,
    name = type(cookFood.name) == "string" and cookFood.name or "Food",
    icon = cookFood.icon,
    directives = cookFood.directives,
    color = type(cookFood.color) == "string" and cookFood.color or Q.PLAIN_COLOR,
    tier = num(cookFood.tier, 0),
    effectiveness = num(cookFood.effectiveness, 1),
    recipe = cookFood.recipe,
    uid = cookFood.uid,
    buffs = buffs,
    eatenAt = now()
  }
end

function Q.cookFoodOf(descriptor)
  if type(descriptor) ~= "table" then return nil end
  if type(descriptor.parameters) == "table" and type(descriptor.parameters.cookFood) == "table" then
    return descriptor.parameters.cookFood
  end
  if type(descriptor.cookFood) == "table" then return descriptor.cookFood end   -- bare cookFood
  if type(descriptor.name) == "string" then
    local ok, cfg = pcall(root.itemConfig, { name = descriptor.name, count = 1, parameters = descriptor.parameters or {} })
    if ok and type(cfg) == "table" and type(cfg.config) == "table" and type(cfg.config.cookFood) == "table" then
      return cfg.config.cookFood
    end
  end
  return nil
end

-- Pure part of eating: push, trim to maxFood. Returns the entry (or nil when fill is 0).
function Q.push(queue, entry, maxFood)
  if entry.amount <= 0 then return nil end
  queue[#queue + 1] = entry
  local s = Q.sum(queue)
  if maxFood > 0 and s > maxFood then Q.drain(s - maxFood, queue) end
  return entry
end

function Q.eat(descriptor)
  if not st.active then return false end
  local cookFood = Q.cookFoodOf(descriptor)
  if not cookFood then return false end
  Q.reconcile()   -- catch up with drain / max changes since the last tick before pushing
  local maxFood = Q.maxFood()
  Q.push(st.queue, Q.entryFor(cookFood), maxFood)
  st.sum = Q.sum()
  if status.isResource("food") then status.setResource("food", st.sum) end
  st.sum = math.min(st.sum, num(status.resource("food"), st.sum))
  st.dirty, st.saveDirty, st.structural = true, true, true
  Q.onEat(cookFood.onEat)
  Q.recompute(true)
  return true
end

-- Follow the food resource. Returns true when the queue changed.
function Q.reconcile()
  if not status.isResource("food") then return false end
  -- The engine keeps a maxStat resource's PERCENTAGE when its maximum changes (StatSet::update:
  -- value *= newMax / oldMax), e.g. uti_appetite raising maxFood or FU race perks. Scale the entries
  -- the same way so a max change is neither a plain gain nor a drain (shares stay the same).
  local M = Q.maxFood()
  if st.resMax and st.resMax > 0 and M > 0 and math.abs(M - st.resMax) > 1e-6 then
    local k = M / st.resMax
    for _, e in ipairs(st.queue) do e.amount = e.amount * k end
    st.sum = st.sum * k
    st.structural, st.dirty, st.saveDirty = true, true, true
  end
  st.resMax = M
  local f = num(status.resource("food"), 0)
  local diff = f - st.sum
  if diff < -Q.EPS_DRAIN then
    local _, removed = Q.drain(-diff)
    if removed > 0 then st.structural = true end
  elseif diff > Q.EPS_GAIN then
    if Q.addPlain(diff) then st.structural = true end
  else
    return false
  end
  st.sum = Q.sum()
  if math.abs(st.sum - f) > 1e-6 then
    -- float residue: trust the resource, adjust the newest entry (never below zero)
    local last = st.queue[#st.queue]
    if last then last.amount = math.max(0, last.amount + (f - st.sum)) end
    st.sum = Q.sum()
  end
  st.dirty, st.saveDirty = true, true
  return true
end

-- Death / revive: drop every cached entry (never write the old queue back). Whatever food is left
-- (vanilla revive refills the gauge) becomes one plain, buff-less entry.
function Q.reset()
  st.queue = {}
  st.sum = 0
  if status.isResource("food") then
    local f = num(status.resource("food"), 0)
    if f > Q.EPS_GAIN then Q.addPlain(f) end
    st.sum = Q.sum()
  end
  st.effectsKey, st.totalsKey, st.appliedTotals = nil, nil, nil
  st.wroteNonEmpty = false
  st.dirty, st.saveDirty, st.structural = true, true, true
  Q.recompute(true)
end

function Q.hasBuffs()
  for _, e in ipairs(st.queue) do
    if not e.plain then return true end
  end
  return false
end

function Q.clear(resetFood)
  st.queue = {}
  st.sum = 0
  if resetFood and status.isResource("food") then status.setResource("food", 0) end
  st.dirty, st.saveDirty, st.structural = true, true, true
end

-- ------------------------------------------------------------------ totals (pure)

-- Returns totals { id = effective total }, weights { id = summed share (x effectiveness) }.
function Q.computeTotals(queue, maxFood, defs)
  local totals, weights, tiers, best = {}, {}, {}, {}
  if maxFood <= 0 then return totals, weights end
  local raw = {}
  for _, e in ipairs(queue) do
    local share = (e.amount or 0) / maxFood
    if share > 0 and type(e.buffs) == "table" then
      for _, b in ipairs(e.buffs) do
        raw[b.id] = (raw[b.id] or 0) + b.value * share
        local eff = b.latent and 1 or num(e.effectiveness, 1)
        weights[b.id] = (weights[b.id] or 0) + share * eff
        if math.abs(b.value) > math.abs(best[b.id] or 0) then best[b.id] = b.value end
        tiers[b.id] = math.max(tiers[b.id] or 0, num(e.tier, 0))
      end
    end
  end
  for id, v in pairs(raw) do
    local def = defs.buffs[id] or {}
    local mode = def.mode or "L"
    local total = v
    if mode == "I" then total = 0 end   -- instant (on-eat) ids never live in the queue
    if mode == "S" or mode == "T" then
      total = 0
      local w = weights[id] or 0
      if w + 1e-9 >= defs.stepThreshold then
        if mode == "T" then
          total = tiers[id]
        else
          local integer = def.integer == true or def.unit == "+1"
          local sign = (best[id] or 0) < 0 and -1 or 1
          if integer then
            total = math.max(1, math.floor(math.abs(best[id] or 1) + 0.5))
            if w + 1e-9 >= defs.stepHigh then total = total + 1 end
            total = total * sign
          else
            total = sign
          end
        end
      end
    end
    local cap = num(def.hardCap, nil)
    if cap then total = math.max(-cap, math.min(cap, total)) end
    if math.abs(total) > 1e-9 then totals[id] = total end
  end
  return totals, weights
end

-- Defense total (display %, may be negative) -> reDamageTaken value modifier. d >= -0.9.
function Q.defenseAmount(total)
  local d = math.max(total / 100, -0.9)
  return 1 / (1 + d) - 1
end

-- Stat/effect application list for setPersistentEffects (pure).
function Q.buildModifiers(totals, defs)
  local mods, effects = {}, {}
  local ids = {}
  for id in pairs(totals) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local total = totals[id]
    local def = defs.buffs[id]
    local defense = id == "core_defense"
    if defense then
      -- defense d: incoming damage x 1/(1+d), whatever form buffs.config gives the apply ("hook"
      -- core_defense in D1's data, or a stat apply on reDamageTaken). reDamageTaken is additive with
      -- every other writer (damagepipeline: mult = 1 + sum); bodyhooks builds conditional defense on it.
      mods[#mods + 1] = { stat = "reDamageTaken", amount = Q.defenseAmount(total) }
    end
    for _, a in ipairs(def and type(def.apply) == "table" and def.apply or {}) do
      if defense and (a.kind == "hook" or a.stat == "reDamageTaken") then
        -- already applied above
      elseif a.kind == "stat" and type(a.stat) == "string" then
        local scale = num(a.scale, 1)
        local v = total * scale
        if a.transform == "defense" or a.op == "defense" then
          mods[#mods + 1] = { stat = a.stat, amount = Q.defenseAmount(total * 100 * math.abs(num(a.scale, 0.01))) }
        elseif a.op == "baseMultiplier" then
          mods[#mods + 1] = { stat = a.stat, baseMultiplier = 1 + v }
        elseif a.op == "effectiveMultiplier" then
          mods[#mods + 1] = { stat = a.stat, effectiveMultiplier = math.max(0, 1 + v) }
        else
          mods[#mods + 1] = { stat = a.stat, amount = v }
        end
      elseif a.kind == "effect" then
        local name = a.effect or a.name or id
        if name:sub(1, 5) ~= "cook_" then name = "cook_" .. name end
        if not effects[name] then
          effects[name] = true
          effects[#effects + 1] = name
        end
        mods[#mods + 1] = { stat = "cook_" .. id, amount = total }
      end
      -- kind "hook": read from cookTotals by /scripts/cook/foodhooks.lua
    end
  end
  for _, name in ipairs(effects) do mods[#mods + 1] = name end
  return mods
end

-- ------------------------------------------------------------------ apply

function Q.save()
  status.setStatusProperty("cookQueue", st.queue)
  st.wroteNonEmpty = #st.queue > 0
  st.saveDirty = false
  st.saveTimer = 0
end

-- True when `new` differs from `old` by a new/removed id or by more than `rel` relative on any id.
function Q.totalsMoved(old, new, rel)
  if old == nil then return true end
  for id, v in pairs(new) do
    local o = old[id]
    if o == nil or math.abs(v - o) > rel * math.abs(o) + 1e-9 then return true end
  end
  for id in pairs(old) do
    if new[id] == nil then return true end
  end
  return false
end

-- Network budget: setPersistentEffects / cookTotals only when an entry was added or removed, maxFood
-- changed, or some total moved by more than APPLY_RELATIVE; the cookQueue property only on structural
-- changes or every SAVE_DRIFT_INTERVAL s for plain amount drift (the HUD subtracts sum(amount) - food
-- from the oldest entries, so it stays exact between writes).
function Q.recompute(force)
  local defs = Q.defs()
  local maxFood = Q.maxFood()
  if math.abs(maxFood - st.maxFood) > 0.01 then st.structural = true end
  st.maxFood = maxFood
  local totals, weights = Q.computeTotals(st.queue, maxFood, defs)
  st.totals, st.weights = totals, weights

  if force or st.structural or Q.totalsMoved(st.appliedTotals, totals, Q.APPLY_RELATIVE) then
    local mods = Q.buildModifiers(totals, defs)
    local mk = key(mods)
    if force or mk ~= st.effectsKey then
      status.setPersistentEffects(Q.CATEGORY, mods)
      st.effectsKey = mk
    end
    local tk = key(totals)
    if force or tk ~= st.totalsKey then
      local out = next(totals) and totals or jsonObject()
      status.setStatusProperty("cookTotals", out)
      st.totalsKey = tk
    end
    st.appliedTotals = totals
  end
  if force or st.structural or (st.saveDirty and st.saveTimer >= Q.SAVE_DRIFT_INTERVAL) then Q.save() end
  st.dirty, st.structural = false, false
  st.timer = 0
end

-- ------------------------------------------------------------------ on-eat effects

-- Seconds between two applications of an instant on-eat effect (chain-eating is not infinite healing).
function Q.eatCooldown(id)
  local def = Q.defs().buffs[id]
  if def and type(def.cooldown) == "number" then return def.cooldown end
  return Q.EAT_COOLDOWN[id] or 0
end

function Q.onEat(list)
  if type(list) ~= "table" then return end
  for _, e in ipairs(list) do
    local cd = type(e) == "table" and type(e.id) == "string" and Q.eatCooldown(e.id) or 0
    if cd > 0 and (st.eatReady[e.id] or -math.huge) > st.clock then
      -- on cooldown: the queue entry is still added, the instant effect is skipped
    elseif type(e) == "table" and type(e.id) == "string" then
      if cd > 0 then st.eatReady[e.id] = st.clock + cd end
      local ok, err = pcall(Q.onEatOne, e)
      if not ok then sb.logWarn("cook: on-eat %s failed: %s", e.id, tostring(err)) end
    end
  end
end

local function fuLoaded()
  if st.fu == nil then
    local ok, cfg = pcall(root.itemConfig, "fumadnessresource")
    st.fu = ok and cfg ~= nil
  end
  return st.fu
end

function Q.onEatOne(e)
  local id, v = e.id, num(e.value, nil)
  if id == "eat_heal" then
    -- through bodyhooks (same primary script context) so the overflow feeds shd_overheal
    local amount = (v or 10) / 100 * status.resourceMax("health")
    if type(cookBody) == "table" and type(cookBody.heal) == "function" then
      cookBody.heal(amount)
    else
      status.modifyResource("health", amount)
    end
  elseif id == "eat_energy" then
    if status.isResource("energy") then status.modifyResourcePercentage("energy", (v or 100) / 100) end
  elseif id == "eat_cleanse" then
    for _, name in ipairs(Q.CLEANSE) do status.removeEphemeralEffect(name) end
  elseif id == "eat_warm" then
    status.addEphemeralEffect("cook_eat_warm", v or 60)
  elseif id == "eat_cool" then
    status.addEphemeralEffect("cook_eat_cool", v or 60)
  elseif id == "eat_madness" then
    local n = math.floor((v or 5) + 0.5)
    if n > 0 and fuLoaded() then world.spawnItem("fumadnessresource", entity.position(), n) end
  elseif id == "eat_drunk" then
    status.addEphemeralEffect("cook_eat_drunk", 30 * math.max(0.5, v or 1))
  elseif id == "eat_rush" then
    local p = (v or 20) / 100
    status.setPersistentEffects(Q.RUSH_CATEGORY, {
      { stat = "reFood_attackSpeed", amount = p },
      { stat = "cookEatRushSpeed", amount = p },
      "cook_eat_rush"
    })
    st.rushTimer = num(e.duration, 30)
  elseif id == "eat_glow" then
    status.addEphemeralEffect("glow", v or 120)
  elseif id == "eat_novelty" then
    local name = Q.NOVELTY[e.effect or ""] and e.effect or "cook_eat_novelty"
    status.addEphemeralEffect(name, v or 60)
  else
    sb.logWarn("cook: unknown on-eat effect '%s'", tostring(id))
  end
end

-- ------------------------------------------------------------------ lifecycle

function Q.info()
  return {
    queue = st.queue,
    totals = next(st.totals) and st.totals or jsonObject(),
    weights = next(st.weights) and st.weights or jsonObject(),
    food = status.isResource("food") and status.resource("food") or 0,
    maxFood = Q.maxFood(),
    active = st.active
  }
end

function Q.init()
  local ok, kind = pcall(entity.entityType)
  st.active = ok and kind == "player"
  if not st.active then return end
  local saved = status.statusProperty("cookQueue")
  st.queue = {}
  if type(saved) == "table" then
    for _, e in ipairs(saved) do
      if type(e) == "table" and num(e.amount, 0) > 0 then
        e.buffs = copyBuffs(e.buffs)
        st.queue[#st.queue + 1] = e
      end
    end
  end
  st.sum = Q.sum()
  st.wroteNonEmpty = #st.queue > 0
  st.dirty, st.saveDirty = true, false
  pcall(status.clearPersistentEffects, Q.RUSH_CATEGORY)

  -- local only: the engine (ConsumableItem) sends it with isLocal = true; sbtest scenarios send it
  -- from the sim world / the client's own world, which is local too. Remote entities cannot feed buffs.
  message.setHandler("cook.eat", function(_, isLocal, descriptor)
    if not isLocal then return false end
    return Q.eat(descriptor)
  end)
  message.setHandler("cook.queueInfo", function() return Q.info() end)
  -- engine (Player death / revive, DESIGN 7.2) cleared properties and the "cookFood" effects
  message.setHandler("cook.reset", function(_, isLocal)
    if not isLocal then return false end
    Q.reset()
    return true
  end)
  message.setHandler("cook.clearQueue", function(_, isLocal)
    if not isLocal then return false end
    Q.clear(true)
    Q.recompute(true)
    return true
  end)

  Q.reconcile()
  Q.recompute(true)
end

function Q.update(dt)
  if not st.active then return end
  dt = dt or script.updateDt()
  st.clock = st.clock + dt

  if st.rushTimer then
    st.rushTimer = st.rushTimer - dt
    if st.rushTimer <= 0 then
      st.rushTimer = nil
      status.clearPersistentEffects(Q.RUSH_CATEGORY)
    end
  end

  -- dying loses all food buffs (the engine also clears everything and sends cook.reset)
  if status.isResource("health") and not status.resourcePositive("health") then
    if Q.hasBuffs() then Q.reset() end
    return
  end

  -- someone else (engine death/revive reset, admin tools) cleared the property
  st.propTimer = st.propTimer + dt
  if st.propTimer >= Q.PROPERTY_CHECK_INTERVAL then
    st.propTimer = 0
    if st.wroteNonEmpty and #st.queue > 0 then
      local p = status.statusProperty("cookQueue")
      if type(p) ~= "table" or #p == 0 then Q.reset() end
    end
  end

  Q.reconcile()

  st.timer = st.timer + dt
  st.saveTimer = st.saveTimer + dt
  local maxFood = Q.maxFood()
  if math.abs(maxFood - st.maxFood) > 0.01 then st.structural = true end
  if (st.dirty or st.structural or (st.saveDirty and st.saveTimer >= Q.SAVE_DRIFT_INTERVAL))
      and st.timer >= Q.RECOMPUTE_INTERVAL then
    Q.recompute(false)
  end
end

-- ------------------------------------------------------------------ wrapping

local cookOriginalInit = init
local cookOriginalUpdate = update

function init(...)
  if cookOriginalInit then cookOriginalInit(...) end
  local ok, err = pcall(Q.init)
  if not ok then
    st.active = false
    sb.logWarn("cook: queue init failed: %s", tostring(err))
  end
end

function update(dt, ...)
  if cookOriginalUpdate then cookOriginalUpdate(dt, ...) end
  if st.active then
    local ok, err = pcall(Q.update, dt)
    if not ok then
      st.active = false
      sb.logWarn("cook: queue update failed (disabled until reload): %s", tostring(err))
    end
  end
end
