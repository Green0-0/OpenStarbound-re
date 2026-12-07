-- re-combat TARGET side. Appended (through /re/statushooks.config) to the primary script
-- list of EVERY status controller: players, NPCs, monsters, vanilla or modded. It wraps the
-- entity's own applyDamageRequest / update / init.
--
-- Rules for this file: never raise, cost (almost) nothing for damage that does not come
-- from a re-weapon, never change behaviour of the wrapped script beyond what is documented
-- in doc/combat/framework.md ("Damage pipeline").
--
--   every request     : stat reNegateDamage > 0  -> fully negated, reported as a
--                        notification with damageDealt 0 and negated = true
--                        stat reDamageTaken (additive fraction) scales the damage
--   re-weapon requests : sourceData.target modifiers, stat reDamageTaken_<element>,
--                        sourceData.onHit effects; notifications get sourceData, killed,
--                        targetHealthBefore, targetMaxHealth, targetType, boss, negated

require "/scripts/re/util.lua"

reTarget = reTarget or {}
reTarget.modifiers = reTarget.modifiers or {}   -- type -> function(entry, ctx) -> multiplier
reTarget.effects = reTarget.effects or {}       -- type -> function(entry, ctx, result)

local STACK_CATEGORY = "re_stacks"

-- Per status controller state (each status controller has its own Lua context).
local st = {
  active = false,      -- anything to do in update?
  stacks = {},         -- id -> { count, timer, gainTimer, entry }
  stackCount = 0,
  dots = {},           -- list of { remaining, tick, interval, perTick, sourceId, sd, kind }
  tickers = {},        -- id -> function(dt) -> keep
  cooldowns = {},      -- key -> remaining seconds
  seen = {},           -- weapon uid -> true (first-hit tracking)
  scratch = {},        -- free for handler scripts (ctx.state)
  time = 0
}

local info            -- cached { targetType, hasHealth, bossClass }
local allowedScripts  -- set of loadable handler scripts
local triedScripts = {}

-- ------------------------------------------------------------------ registration API

-- reTarget.modifier("type", function(entry, ctx) return multiplier end)
function reTarget.modifier(name, fn) reTarget.modifiers[name] = fn end
-- reTarget.effect("type", function(entry, ctx, result) end)
function reTarget.effect(name, fn) reTarget.effects[name] = fn end

-- Runs fn(dt) every tick of this status controller until it returns false / nil.
function reTarget.addTicker(id, fn)
  st.tickers[id] = fn
  st.active = true
end

-- Internal cooldown helper for handlers: true when `key` is ready; starts it for `seconds`.
function reTarget.cooldown(key, seconds)
  if (st.cooldowns[key] or 0) > 0 then return false end
  if seconds and seconds > 0 then
    st.cooldowns[key] = seconds
    st.active = true
  end
  return true
end

-- ------------------------------------------------------------------ entity facts

local function entityInfo()
  if info then return info end
  info = { targetType = "other", hasHealth = false, bossClass = false }
  pcall(function()
    info.targetType = re.targetType(entity.id())
    info.hasHealth = status.isResource("health")
    if world.entityType(entity.id()) == "monster" then
      local params = root.monsterParameters(world.monsterType(entity.id()))
      local classes = (re.config().boss or {}).monsterClasses or {}
      info.bossClass = params ~= nil and re.contains(classes, params.monsterClass)
    end
  end)
  return info
end

-- Is this entity a boss? stat reBoss > 0, status property reBoss, or monsterClass listed
-- in /re/combat.config:boss.monsterClasses.
function reTarget.isBoss()
  if status.stat("reBoss") > 0 then return true end
  if entityInfo().bossClass then return true end
  return status.statusProperty("reBoss", false) == true
end

function reTarget.targetType()
  return entityInfo().targetType
end

-- Distance in blocks between the attack origin and this entity (0 without an origin).
function reTarget.distance(ctx)
  if ctx.dist then return ctx.dist end
  local origin = ctx.sourceData.origin
  if type(origin) ~= "table" then
    ctx.dist = 0
  else
    ctx.dist = re.vmag(world.distance(mcontroller.position(), origin))
  end
  return ctx.dist
end

-- ------------------------------------------------------------------ handler lookup

local function scriptAllowed(path)
  if not allowedScripts then
    allowedScripts = {}
    pcall(function()
      for _, p in ipairs(root.assetJson("/re/statushooks.config").targetScripts or {}) do allowedScripts[p] = true end
      for k, v in pairs(root.assetsByExtension("retrait")) do
        local file = type(v) == "string" and v or k
        local ok, def = pcall(root.assetJson, file)
        if ok and type(def) == "table" and type(def.targetScript) == "string" then allowedScripts[def.targetScript] = true end
      end
    end)
  end
  return allowedScripts[path] == true
end

local function lookup(registry, entry)
  local h = registry[entry.type]
  if h then return h end
  local script = entry.script
  if type(script) == "string" and not triedScripts[script] then
    triedScripts[script] = true
    if scriptAllowed(script) then
      re.try("target script " .. script, require, script)
    else
      re.logOnce("targetscript:" .. script, "target handler script %s is not listed by any .retrait targetScript or /re/statushooks.config:targetScripts", script)
    end
    h = registry[entry.type]
  end
  if not h then re.logOnce("targethandler:" .. tostring(entry.type), "no target-side handler for type '%s'", tostring(entry.type)) end
  return h
end

-- ------------------------------------------------------------------ built-in modifiers

-- { type = "targetType", is = "creature" | "npc" | "player" | "other" | {list}, multiplier = 1.4 }
reTarget.modifiers.targetType = function(entry, ctx)
  local is = entry.is
  if type(is) == "table" then
    if not re.contains(is, ctx.targetType) then return 1 end
  elseif is ~= ctx.targetType then
    return 1
  end
  return entry.multiplier or 1
end

-- { type = "targetHealth", above = 0.999, below = nil, multiplier = 2 }   (fractions of max health, before the hit)
reTarget.modifiers.targetHealth = function(entry, ctx)
  local f = ctx.healthFraction
  if entry.above and f < entry.above then return 1 end
  if entry.below and f > entry.below then return 1 end
  return entry.multiplier or 1
end

-- { type = "distance", base = 0.5, perBlock = -0.05, start = 0, min = 0, max = 0.5 }
-- multiplier = 1 + clamp(base + perBlock * max(0, distance - start), min, max)
reTarget.modifiers.distance = function(entry, ctx)
  local d = math.max(0, reTarget.distance(ctx) - (entry.start or 0))
  local bonus = (entry.base or 0) + (entry.perBlock or 0) * d
  return 1 + re.clamp(bonus, entry.min or 0, entry.max or math.huge)
end

-- { type = "stat", stat = "fireResistance", above = 0, below = nil, multiplier = 1.5 }
reTarget.modifiers.stat = function(entry, ctx)
  local v = status.stat(entry.stat)
  if entry.above and not (v > entry.above) then return 1 end
  if entry.below and not (v < entry.below) then return 1 end
  return entry.multiplier or 1
end

-- { type = "weakness", element = nil (attack element), multiplier = 1.5 }
-- applies when the target's resistance stat for the element is negative (it is weak to it)
reTarget.modifiers.weakness = function(entry, ctx)
  local element = entry.element or ctx.element
  if not element or element == "physical" then return 1 end
  if status.stat(element .. "Resistance") < 0 then return entry.multiplier or 1 end
  return 1
end

-- { type = "boss", multiplier = x }  /  { type = "notBoss", multiplier = x }
reTarget.modifiers.boss = function(entry, ctx) return ctx.boss and (entry.multiplier or 1) or 1 end
reTarget.modifiers.notBoss = function(entry, ctx) return ctx.boss and 1 or (entry.multiplier or 1) end

-- ------------------------------------------------------------------ built-in effects

local function gate(entry, ctx, key)
  if entry.bossImmune and ctx.boss then return false end
  if entry.firstHit and not ctx.firstHit then return false end
  if entry.targetTypes and not re.contains(entry.targetTypes, ctx.targetType) then return false end
  if entry.chance and math.random() > entry.chance then return false end
  if entry.cooldown and not reTarget.cooldown(key, entry.cooldown) then return false end
  return true
end

-- { type = "statusEffect", effect = "name" | {names}, duration = 5, cooldown = nil, firstHit = false,
--   bossImmune = false, chance = nil, targetTypes = nil }
reTarget.effects.statusEffect = function(entry, ctx, result)
  local effects = entry.effect
  if type(effects) ~= "table" then effects = { effects } end
  if not gate(entry, ctx, "fx:" .. tostring(effects[1])) then return end
  for _, name in ipairs(effects) do
    status.addEphemeralEffect(name, entry.duration, ctx.sourceId)
  end
end

local function applyStacks()
  local mods, n = {}, 0
  for _, s in pairs(st.stacks) do
    n = n + 1
    for stat, per in pairs(s.entry.stats or {}) do
      mods[#mods + 1] = { stat = stat, amount = per * s.count }
    end
  end
  st.stackCount = n
  if #mods == 0 then
    status.clearPersistentEffects(STACK_CATEGORY)
  else
    status.setPersistentEffects(STACK_CATEGORY, mods)
  end
end

-- { type = "stack", id = "name", max = 10, duration = 5, interval = 0, bossImmune = false,
--   stats = { reDamageTaken = 0.03 },   -- per stack, applied as stat value modifiers
--   effect = "statusEffectName" }       -- optional, re-applied for `duration` on every hit
-- Movement slows: stats = { reSlow = 0.2 } together with effect = "re_slow" (that effect turns
-- the reSlow stat into a speed modifier every tick; primary scripts tick too rarely for that).
reTarget.effects.stack = function(entry, ctx, result)
  local id = entry.id or "stack"
  if entry.bossImmune and ctx.boss then return end
  if entry.firstHit and not ctx.firstHit then return end
  local s = st.stacks[id]
  if not s then
    s = { count = 0, timer = 0, gainTimer = 0, entry = entry }
    st.stacks[id] = s
  end
  s.entry = entry
  s.timer = entry.duration or 5
  if s.gainTimer <= 0 and s.count < (entry.max or 1) then
    s.count = s.count + 1
    s.gainTimer = entry.interval or 0
  end
  st.active = true
  applyStacks()
  if entry.effect then status.addEphemeralEffect(entry.effect, entry.duration or 5, ctx.sourceId) end
end

-- { type = "dot", fraction = 0.3, duration = 5, interval = 0.5, damageKind = "default", bossImmune = false }
-- Deals fraction * (damage dealt by the hit) over `duration`; every application stacks.
reTarget.effects.dot = function(entry, ctx, result)
  if entry.bossImmune and ctx.boss then return end
  if result.damage <= 0 or result.killed then return end
  local duration = entry.duration or 5
  local interval = entry.interval or 0.5
  local ticks = math.max(1, math.floor(duration / interval + 0.5))
  local sd = ctx.sourceData
  st.dots[#st.dots + 1] = {
    ticksLeft = ticks,
    tick = interval,
    interval = interval,
    perTick = result.damage * (entry.fraction or 0.3) / ticks,
    sourceId = ctx.sourceId,
    kind = entry.damageKind or "default",
    sd = { re = true, weapon = sd.weapon, attack = sd.attack, kind = "trait", slot = sd.slot, ability = sd.ability,
           element = sd.element, noProc = true, dot = true, tag = entry.tag or "dot" }
  }
  st.active = true
end

-- ------------------------------------------------------------------ update

local function reUpdate(dt)
  st.time = st.time + dt
  local busy = false

  for key, t in pairs(st.cooldowns) do
    t = t - dt
    if t <= 0 then st.cooldowns[key] = nil else st.cooldowns[key] = t busy = true end
  end

  if st.stackCount > 0 then
    local changed = false
    for id, s in pairs(st.stacks) do
      s.timer = s.timer - dt
      s.gainTimer = s.gainTimer - dt
      if s.timer <= 0 then
        st.stacks[id] = nil
        changed = true
      else
        busy = true
      end
    end
    if changed then applyStacks() end
  end

  local dots = st.dots
  if #dots > 0 then
    local alive = status.resourcePositive("health")
    for i = #dots, 1, -1 do
      local d = dots[i]
      d.tick = d.tick - dt
      if not alive then
        table.remove(dots, i)
      elseif d.tick <= 0 then
        d.tick = d.tick + d.interval
        d.ticksLeft = d.ticksLeft - 1
        if d.ticksLeft <= 0 then table.remove(dots, i) end
        status.applySelfDamageRequest({
          damageType = "IgnoresDef",
          damage = d.perTick,
          damageSourceKind = d.kind,
          sourceEntityId = d.sourceId,
          sourceData = d.sd
        })
      end
    end
    if #dots > 0 then busy = true end
  end

  for id, fn in pairs(st.tickers) do
    local ok, keep = pcall(fn, dt)
    if not ok then re.logOnce("ticker:" .. tostring(id) .. tostring(keep), "target ticker %s failed: %s", tostring(id), tostring(keep)) end
    if ok and keep then busy = true else st.tickers[id] = nil end
  end

  st.active = busy
end

-- ------------------------------------------------------------------ damage

-- What travels back to the attacker (and to every client in range): ids and short strings only.
local function trimSourceData(sd)
  return {
    re = true, weapon = sd.weapon, attack = sd.attack, kind = sd.kind, slot = sd.slot,
    ability = sd.ability, element = sd.element, noProc = sd.noProc, dot = sd.dot, tag = sd.tag
  }
end

-- Before the entity's own applyDamageRequest. Returns:
--   "negate"            the request is swallowed and reported as negated
--   "skip"              the request does not apply to this entity at all
--   ctx (table) | nil   continue (ctx only for re-weapon requests)
local function before(dr)
  local sd = dr.sourceData
  local isRe = type(sd) == "table" and sd.re == true

  if isRe and sd.exclude ~= nil and sd.exclude == entity.id() then return "skip" end
  -- sourceData.only = entityId: the request applies to that entity alone (targeted chain hits)
  if isRe and sd.only ~= nil and sd.only ~= entity.id() then return "skip" end

  if dr.damageType ~= "Status" and status.stat("reNegateDamage") > 0 then
    return "negate"
  end

  local taken = status.stat("reDamageTaken")
  if not isRe then
    if taken ~= 0 and type(dr.damage) == "number" then dr.damage = dr.damage * math.max(0, 1 + taken) end
    return nil
  end

  local facts = entityInfo()
  local health, maxHealth = 0, 0
  if facts.hasHealth then
    health = status.resource("health")
    maxHealth = status.resourceMax("health") or 0
  end
  local ctx = {
    request = dr,
    sourceData = sd,
    sourceId = dr.sourceEntityId,
    targetId = entity.id(),
    targetType = facts.targetType,
    boss = reTarget.isBoss(),
    healthBefore = health,
    maxHealth = maxHealth,
    healthFraction = maxHealth > 0 and health / maxHealth or 0,
    element = sd.element or "physical",
    firstHit = sd.weapon ~= nil and not st.seen[sd.weapon],
    state = st.scratch,
    multiplier = 1
  }

  local mult = 1 + taken + status.stat("reDamageTaken_" .. ctx.element)
  if mult < 0 then mult = 0 end
  local target = sd.target
  if type(target) == "table" then
    for i = 1, #target do
      local entry = target[i]
      local h = type(entry) == "table" and lookup(reTarget.modifiers, entry)
      if h then
        local ok, m = pcall(h, entry, ctx)
        if ok and type(m) == "number" then
          mult = mult * m
        elseif not ok then
          re.logOnce("modifier:" .. tostring(entry.type) .. tostring(m), "target modifier %s failed: %s", tostring(entry.type), tostring(m))
        end
      end
    end
  end
  ctx.multiplier = mult
  if type(dr.damage) == "number" then dr.damage = dr.damage * mult end
  return ctx
end

-- After the entity's own applyDamageRequest (re-weapon requests only).
local function after(ctx, notifications)
  local sd = ctx.sourceData
  local damage, healthLost = 0, 0
  for i = 1, #notifications do
    damage = damage + (notifications[i].damageDealt or 0)
    healthLost = healthLost + (notifications[i].healthLost or 0)
  end
  local killed = ctx.healthBefore > 0 and entityInfo().hasHealth and not status.resourcePositive("health")
  local trimmed = trimSourceData(sd)
  for i = 1, #notifications do
    local n = notifications[i]
    n.sourceData = trimmed
    n.killed = killed
    n.targetHealthBefore = ctx.healthBefore
    n.targetMaxHealth = ctx.maxHealth
    n.targetType = ctx.targetType
    n.boss = ctx.boss
    n.negated = false
    n.targetMultiplier = ctx.multiplier
  end

  -- The engine reports self damage (DOT ticks) with the damaged entity itself as the
  -- causing entity, so the attacker never sees it in status.inflictedDamageSince. Hand the
  -- notification to the attacker's held weapon directly (reweapon.lua: "re.remoteHit").
  if sd.dot and ctx.sourceId and ctx.sourceId ~= ctx.targetId then
    for i = 1, #notifications do
      pcall(world.sendEntityMessage, ctx.sourceId, "re.remoteHit", notifications[i])
    end
  end

  if #notifications > 0 then
    local onHit = sd.onHit
    if type(onHit) == "table" and #onHit > 0 then
      local result = { damage = damage, healthLost = healthLost, killed = killed, notifications = notifications }
      for i = 1, #onHit do
        local entry = onHit[i]
        local h = type(entry) == "table" and lookup(reTarget.effects, entry)
        if h then
          local ok, err = pcall(h, entry, ctx, result)
          if not ok then
            re.logOnce("effect:" .. tostring(entry.type) .. tostring(err), "target effect %s failed: %s", tostring(entry.type), tostring(err))
          end
        end
      end
    end
    if sd.weapon ~= nil then st.seen[sd.weapon] = true end
  end
end

-- A fully negated request is still reported to both sides (DESIGN 3.3): damageDealt 0,
-- negated = true. hitType ShieldHit / kind "shield" give the block effect instead of a "0".
local function negatedNotification(dr)
  local sd = dr.sourceData
  local facts = entityInfo()
  return {{
    sourceEntityId = dr.sourceEntityId,
    targetEntityId = entity.id(),
    position = mcontroller.position(),
    damageDealt = 0,
    healthLost = 0,
    hitType = "ShieldHit",
    damageSourceKind = "shield",
    targetMaterialKind = status.statusProperty("targetMaterialKind"),
    sourceData = type(sd) == "table" and sd.re == true and trimSourceData(sd) or nil,
    negated = true,
    killed = false,
    targetType = facts.targetType,
    boss = false,
    negatedDamage = dr.damage,
    negatedDamageType = dr.damageType,
    negatedDamageSourceKind = dr.damageSourceKind
  }}
end

-- ------------------------------------------------------------------ wrapping

local originalApply = applyDamageRequest
local originalUpdate = update
local originalInit = init

if originalApply then
  function applyDamageRequest(damageRequest)
    local ok, ctx = pcall(before, damageRequest)
    if not ok then
      re.logOnce("pipeline:before:" .. tostring(ctx), "damage pipeline (before) failed: %s", tostring(ctx))
      ctx = nil
    end
    if ctx == "skip" then return {} end
    if ctx == "negate" then
      local okN, notifications = pcall(negatedNotification, damageRequest)
      if okN then return notifications end
      re.logOnce("pipeline:negate:" .. tostring(notifications), "damage pipeline (negate) failed: %s", tostring(notifications))
      return {}
    end

    local notifications = originalApply(damageRequest)

    if ctx and type(notifications) == "table" then
      local okA, err = pcall(after, ctx, notifications)
      if not okA then re.logOnce("pipeline:after:" .. tostring(err), "damage pipeline (after) failed: %s", tostring(err)) end
    end
    return notifications
  end
end

function update(dt, ...)
  if originalUpdate then originalUpdate(dt, ...) end
  if st.active then
    local ok, err = pcall(reUpdate, dt or script.updateDt())
    if not ok then
      re.logOnce("pipeline:update:" .. tostring(err), "damage pipeline (update) failed: %s", tostring(err))
      st.active = false
    end
  end
end

function init(...)
  if originalInit then originalInit(...) end
  -- stack modifiers must never survive a reload: the timers that expire them do not
  pcall(status.clearPersistentEffects, STACK_CATEGORY)
end
