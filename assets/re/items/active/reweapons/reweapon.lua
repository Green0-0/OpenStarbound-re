-- re-weapon core: the one script every re-weapon .activeitem runs (scriptDelta 1 = 60 Hz).
-- State machine, input buffering, charge rules, per-instance energy / ammo, attack
-- instances, damage sources, hit bookkeeping, trait + ability hook dispatch.
-- The definitive API reference is doc/combat/framework.md; keep it in sync.

require "/scripts/util.lua"
require "/scripts/vec2.lua"
require "/scripts/re/util.lua"
require "/scripts/re/traits.lua"
require "/scripts/re/hits.lua"
require "/scripts/re/projectiles.lua"
require "/items/active/reweapons/reability.lua"

ReWeapon = {}
ReWeapon.__index = ReWeapon

local SLOTS = {"basic", "charged", "secondary"}
local TECH_LOCK_CATEGORY = "reWeaponLock"
local CHARGE_CATEGORY = "reWeaponCharge"
local NEGATE_CATEGORY = "reWeaponNegate"
local ABILITY_RESERVED = { init = true, update = true, uninit = true, run = true, interrupt = true }

local attackSeq = math.random(1, 9999) * 100
-- polys that already include the size stat (they came from a scaled animation part)
local prescaled = setmetatable({}, { __mode = "k" })

-- ====================================================================== entry points

function init()
  self.weapon = ReWeapon.new()
  reWeapon = self.weapon
  self.weapon:init()
end

function update(dt, fireMode, shiftHeld, moves)
  self.weapon:update(dt, fireMode, shiftHeld, moves)
end

function uninit()
  if self.weapon then self.weapon:uninit() end
end

-- ====================================================================== construction

function ReWeapon.new()
  local cfg = config.getParameter("reWeapon", {})
  local w = setmetatable({}, ReWeapon)
  w.cfg = cfg
  w.combat = re.config()
  w.category = cfg.category or "melee"
  w.element = cfg.element or config.getParameter("elementalType", "physical")
  w.level = config.getParameter("level", 1)
  w.levelMultiplier = config.getParameter("damageLevelMultiplier", root.evalFunction("weaponDamageLevelMultiplier", w.level))
  w.baseDps = cfg.baseDps or 10
  w.muzzleOffset = cfg.muzzleOffset or config.getParameter("muzzleOffset", {0, 0})
  w.aimOffset = cfg.aimOffset or (w.muzzleOffset[2] - 0.25)
  w.handGrip = cfg.handGrip or config.getParameter("handGrip", "inside")
  w.stances = cfg.stances or {}
  w.sprite = cfg.sprite
  w.ownerId = activeItem.ownerEntityId()

  w.time = 0
  w.dt = 1 / 60
  w.state = "idle"
  w.stateTime = 0
  w.input = { primary = false, secondary = false, primaryPressed = false, primaryReleased = false,
              secondaryPressed = false, secondaryReleased = false, shift = false, moves = {}, aimPosition = {0, 0} }
  w.lastPrimary = false
  w.lastSecondary = false
  w.primaryHeldTime = 0        -- how long primary has been held without interruption
  w.bufPrimary = 0
  w.bufSecondary = 0
  w.recoveryTimer = 0
  w.hitStopTimer = 0
  w.deniedTimer = 0

  w.abilities = {}
  w.attacks = {}               -- id -> attack instance
  w.attackList = {}            -- ordered, for pruning
  w.timers = {}                -- w:after callbacks
  w.statModifiers = {}         -- key -> { stats, remaining }
  w.stats = {}
  w.itemSources = {}
  w.ownerSources = {}
  w.sourcesSet = false
  w.ownerSourcesSet = false
  w.animValues = {}
  w.transformationGroups = {}

  w.aimAngle = 0
  w.aimDirection = 1
  w.cursorAngle = 0
  w.cursorDirection = 1
  w.armRotation = 0
  w.weaponRotation = 0
  w.weaponOffset = {0, 0}
  w.weaponRotationCenter = {0, 0}
  w.armAngularVelocity = 0
  w.weaponAngularVelocity = 0
  w.held = true

  w.airborne = false
  w.airTime = 0
  w.airChargeUsed = false
  w.airFrozen = false
  w.techLocked = false
  w.chargeSeq = 0
  w.denySeq = 0
  return w
end

function ReWeapon:init()
  self:initIdentity()

  self.traits = reTraits.newManager(self, self.category, config.getParameter("reTraits", {}))
  self.dispatcher = reTraits.newDispatcher(self)
  -- system traits (/re/combat.config "systemTraits", e.g. cook_food) first: hook receivers
  -- only, never part of self.traits (not listed, not counted)
  self.systemTraits = reTraits.systemInstances(self)
  for _, inst in ipairs(self.systemTraits) do
    self.dispatcher:add(inst, "system trait " .. inst.id)
  end
  for _, inst in ipairs(self.traits.instances) do
    self.dispatcher:add(inst, "trait " .. inst.id)
  end

  local abilityConfigs = self.cfg.abilities or {}
  for _, slot in ipairs(SLOTS) do
    if abilityConfigs[slot] then
      local ability = ReAbility.instantiate(self, slot, abilityConfigs[slot])
      if ability then
        self.abilities[slot] = ability
        self.dispatcher:add(ability, "ability " .. ability.id, ABILITY_RESERVED)
      end
    end
  end

  for name, group in pairs(self.cfg.transformationGroups or { weapon = {} }) do
    self.transformationGroups[#self.transformationGroups + 1] = {
      name = name,
      offset = group.offset == "muzzle" and self.muzzleOffset or group.offset or {0, 0},
      rotation = util.toRadians(group.rotation or 0),
      rotationCenter = group.rotationCenter,
      muzzle = group.offset == "muzzle",   -- follows the muzzle of the size-scaled weapon sprite
      scale = group.scale ~= false
    }
  end

  self:refreshStats(true)
  self.energy = re.clamp(config.getParameter("reEnergy", self.cfg.initialEnergy or 0), 0, self.energyMax)
  self.ammo = re.clamp(config.getParameter("reAmmo", self.ammoMax), 0, self.ammoMax)
  self.savedEnergy, self.savedAmmo = config.getParameter("reEnergy"), config.getParameter("reAmmo")
  self.persistTimer = 0

  self.tracker = reHits.newTracker(self.uid)
  self.onHitFn = function(hit) self:onHit(hit) end
  self.onTakenFn = function(n, negated) self:onDamageTaken(n, negated) end

  activeItem.setCursor(self.cfg.cursor or "/cursors/reticle0.cursor")
  pcall(animator.setGlobalTag, "paletteSwaps", config.getParameter("paletteSwaps", ""))
  pcall(animator.setGlobalTag, "elementalType", self.element)
  self:applyGlobalTags(self.cfg.globalTags)
  status.clearPersistentEffects(TECH_LOCK_CATEGORY)
  status.clearPersistentEffects(CHARGE_CATEGORY)
  status.clearPersistentEffects(NEGATE_CATEGORY)

  self:registerMessages()

  if self.stances.idle then self:setStance(self.stances.idle) end
  self.input.aimPosition = activeItem.ownerAimPosition()
  self:updateAim()

  for _, slot in ipairs(SLOTS) do
    local ability = self.abilities[slot]
    if ability then re.try("ability " .. ability.id .. ":init", ability.init, ability) end
  end
  self:hook("init")
  self:refreshStats()
  self:pushHud(true)
end

-- Stable per-instance uid, stored in the item parameters.
function ReWeapon:initIdentity()
  self.uid = config.getParameter("reUid")
  if type(self.uid) ~= "string" or self.uid == "" then
    self.uid = sb.makeUuid()
    activeItem.setInstanceValue("reUid", self.uid)
  end
end

function ReWeapon:uninit()
  self:abortAbility("uninit")
  if self.charge then self:endCharge("abort") end
  for _, slot in ipairs(SLOTS) do
    local ability = self.abilities[slot]
    if ability then re.try("ability " .. ability.id .. ":uninit", ability.uninit, ability) end
  end
  self:hook("uninit")
  status.clearPersistentEffects(TECH_LOCK_CATEGORY)
  status.clearPersistentEffects(CHARGE_CATEGORY)
  status.clearPersistentEffects(NEGATE_CATEGORY)
  self:persist(true)
end

-- ====================================================================== hooks / stats

-- Calls hook `name` on every trait (in list order) and then every ability that defines it:
-- receiver[name](receiver, weapon, a, b, c, d). Errors are logged once and swallowed.
function ReWeapon:hook(name, a, b, c, d)
  self.dispatcher:call(name, a, b, c, d)
end

function ReWeapon:hasTrait(id)
  return self.traits:has(id)
end

function ReWeapon:trait(id)
  return self.traits.byId[id]
end

-- Effective value of a stat ("mult" stats are multipliers around 1, "add" stats sums).
function ReWeapon:stat(name)
  local v = self.stats[name]
  if v == nil then return reTraits.statType(name) == "mult" and 1 or 0 end
  return v
end

-- Temporary stat bonuses from abilities / traits, e.g.
-- w:addStatModifier("lightningfield", { attackSpeed = 0.25 }, 7). duration nil = until removed.
function ReWeapon:addStatModifier(key, stats, duration)
  self.statModifiers[key] = { stats = stats, remaining = duration }
  self:refreshStats()
end

function ReWeapon:removeStatModifier(key)
  if self.statModifiers[key] then
    self.statModifiers[key] = nil
    self:refreshStats()
  end
end

function ReWeapon:hasStatModifier(key)
  return self.statModifiers[key] ~= nil
end

-- Re-aggregates trait stats + modifiers, then lets traits adjust them (modifyStats hook).
function ReWeapon:refreshStats(quiet)
  local tables = self.traits:statTables()
  for _, m in pairs(self.statModifiers) do tables[#tables + 1] = m.stats end
  local stats = reTraits.aggregateStats(tables)
  if not quiet then self:hook("modifyStats", stats) end
  self.stats = stats
  self.energyMax = math.max(1, (self.cfg.energyMax or 100) * stats.energyMax)
  self.ammoMax = math.floor((self.cfg.ammoMax or 0) * stats.ammoMax + 0.5)
  if self.energy then
    if self.energy > self.energyMax then self:setEnergy(self.energyMax, "max") end
    if self.ammo > self.ammoMax then self:setAmmo(self.ammoMax, "max") end
    self.secondaryCostValue = self:secondaryCost()
  end
end

-- ====================================================================== energy / ammo

function ReWeapon:setEnergy(value, reason)
  value = re.clamp(value, 0, self.energyMax)
  local old = self.energy
  if value == old then return end
  self.energy = value
  self:hook("energyChanged", old, value, reason)
end

-- Returns the amount actually added.
function ReWeapon:addEnergy(amount, reason)
  local old = self.energy
  self:setEnergy(old + amount, reason or "gain")
  return self.energy - old
end

-- All-or-nothing. Returns true when the energy was spent.
function ReWeapon:consumeEnergy(amount, reason)
  if self.energy + 1e-6 < amount then return false end
  self:setEnergy(self.energy - amount, reason or "spend")
  return true
end

-- Spends up to `amount` (cost over time while held). Returns true while energy is left.
function ReWeapon:drainEnergy(amount, reason)
  self:setEnergy(self.energy - amount, reason or "drain")
  return self.energy > 0
end

function ReWeapon:energyFraction()
  return self.energy / self.energyMax
end

function ReWeapon:setAmmo(value, reason)
  value = re.clamp(value, 0, self.ammoMax)
  local old = self.ammo
  if value == old then return end
  self.ammo = value
  self:hook("ammoChanged", old, value, reason)
end

function ReWeapon:addAmmo(amount, reason)
  local old = self.ammo
  self:setAmmo(old + amount, reason or "gain")
  return self.ammo - old
end

function ReWeapon:consumeAmmo(amount)
  amount = amount or 1
  if self.ammo + 1e-6 < amount then return false end
  self:setAmmo(self.ammo - amount, "spend")
  return true
end

-- Cost of the secondary right now (after the secondaryCost stat and hook).
function ReWeapon:secondaryCost()
  local ability = self.abilities.secondary
  if not ability then return 0 end
  local c = ability.config
  local base = c.energyCost or ((c.energyCostPercent or 0) * self.energyMax)
  local info = { cost = base * self:stat("secondaryCost"), base = base, ability = ability }
  self:hook("secondaryCost", info)
  return math.max(0, info.cost)
end

-- Throttled write of energy / ammo into the item instance (never every tick).
function ReWeapon:persist(force)
  local e = re.round(self.energy, 2)
  local a = re.round(self.ammo, 2)
  if e ~= self.savedEnergy then
    activeItem.setInstanceValue("reEnergy", e)
  end
  local changed = e ~= self.savedEnergy
  if self.ammoMax > 0 and a ~= self.savedAmmo then
    activeItem.setInstanceValue("reAmmo", a)
    self.savedAmmo = a
    changed = true
  end
  self.savedEnergy = e
  if changed then self:persistTooltip() end
  self.persistTimer = self.combat.persistInterval or 1
end

-- Keeps the energy / ammo lines of the tooltip current (the build script only runs when
-- the item is created).
function ReWeapon:persistTooltip()
  local fields = config.getParameter("tooltipFields")
  if type(fields) ~= "table" then return end
  fields.energyLabel = string.format("%d / %d", math.floor(self.energy), math.floor(self.energyMax + 0.5))
  if self.ammoMax > 0 then fields.ammoLabel = string.format("%d / %d", math.floor(self.ammo + 0.001), self.ammoMax) end
  activeItem.setInstanceValue("tooltipFields", fields)
end

-- Spawns an ammo pickup that magnetizes to the holder (guns; see framework.md "Pickups").
function ReWeapon:dropAmmo(position, amount, params)
  local pickup = self.combat.pickup or {}
  local p = re.merge({ reOwner = self.ownerId, reWeapon = self.uid, reAmount = amount or 1 }, params)
  local angle = math.pi * (0.25 + 0.5 * math.random())
  return world.spawnProjectile(self.cfg.ammoPickup or pickup.projectile or "re_ammopickup", position, self.ownerId,
    {math.cos(angle), math.sin(angle)}, false, p)
end

-- ====================================================================== messages

function ReWeapon:registerMessages()
  -- pickup protocol: ("re.ammoPickup", weaponUid, amount) -> rounds of the pickup that were
  -- used up (0 = keep the pickup; less than `amount` = a stack that did not fit keeps the rest)
  message.setHandler("re.ammoPickup", function(_, _, uid, amount)
    if self.ammoMax <= 0 then return 0 end
    local requested = amount or 1
    local info = { uid = uid, amount = requested, accept = true }
    self:hook("ammoPickup", info)
    if not info.accept or self.ammo >= self.ammoMax then return 0 end
    local added = self:addAmmo(info.amount, "pickup")
    if added <= 0 then return 0 end
    self:playSound("ammoPickup")
    if info.amount ~= requested then return requested end
    return added
  end)
  -- rounds the held weapon can still take (0: full or not an ammo weapon). Pickups ask
  -- this before they magnetize, so they stay put while the holder cannot use them.
  message.setHandler("re.ammoNeed", function()
    if self.ammoMax <= 0 then return 0 end
    return math.max(0, self.ammoMax - self.ammo)
  end)
  -- hits the engine cannot attribute to the holder (damage-over-time ticks are self damage
  -- of the target): the target's damage pipeline sends the notification itself
  message.setHandler("re.remoteHit", function(_, _, notification)
    if type(notification) ~= "table" then return end
    local hit = reHits.toHit(notification, self.uid)
    if hit then self:onHit(hit) end
  end)
  -- debug / tests / sandbox
  message.setHandler("re.weaponState", function() return self:describe() end)
  message.setHandler("re.refill", function(_, _, energy, ammo)
    self:setEnergy(energy or self.energyMax, "refill")
    self:setAmmo(ammo or self.ammoMax, "refill")
    self:persist(true)
    return self:describe()
  end)
end

function ReWeapon:describe()
  local last = self.lastAttack
  local traits = {}
  for _, inst in ipairs(self.traits.instances) do traits[#traits + 1] = inst.id end
  return {
    uid = self.uid, category = self.category, state = self.state,
    energy = self.energy, energyMax = self.energyMax, ammo = self.ammo, ammoMax = self.ammoMax,
    secondaryCost = self.secondaryCostValue,
    charge = self.charge and self.charge.progress or nil,
    airFrozen = self.airFrozen,
    traits = traits,
    attackCount = self.attackCount or 0,
    lastAttack = last and { id = last.id, kind = last.kind, ability = last.ability, hits = last.hits,
                            damageMultiplier = last.damageMultiplier, energyBudget = last.energyBudget,
                            lastDamage = last.lastDamage } or nil
  }
end

-- ====================================================================== update

function ReWeapon:update(dt, fireMode, shiftHeld, moves)
  self.dt = dt
  self.time = self.time + dt
  self.stateTime = self.stateTime + dt
  self.fireOriginCache = nil

  self:updateTimers(dt)
  self:updateGround(dt)
  self:readInput(fireMode, shiftHeld, moves)

  self.tracker:pollInflicted(self.onHitFn)
  self.tracker:pollTaken(self.onTakenFn)

  for _, slot in ipairs(SLOTS) do
    local ability = self.abilities[slot]
    if ability then
      ability.dt = dt
      local ok, err = pcall(ability.update, ability, dt)
      if not ok then re.logOnce("abilityupdate:" .. ability.id .. tostring(err), "ability %s update failed: %s", ability.id, tostring(err)) end
    end
  end
  self:hook("update", dt)

  if self.hitStopTimer > 0 then
    self.hitStopTimer = self.hitStopTimer - dt
    if self.hitStopTimer <= 0 then pcall(animator.setAnimationRate, 1) end
  else
    self:stepState(dt)
    self:runThread()
    self:updateAim()
    self:flushDamageSources()
  end

  self:applyMovementControl()
  self:updateAttacks()
  self:pushHud(false)

  self.persistTimer = self.persistTimer - dt
  if self.persistTimer <= 0 then self:persist(false) end
end

function ReWeapon:updateTimers(dt)
  -- a press made while an ability runs stays queued until that ability can be left
  -- (mashing never drops a click); otherwise it expires after input.bufferTime
  if not self.thread then
    self.bufPrimary = math.max(0, self.bufPrimary - dt)
    self.bufSecondary = math.max(0, self.bufSecondary - dt)
  end
  self.deniedTimer = math.max(0, self.deniedTimer - dt)

  local expired = false
  for key, m in pairs(self.statModifiers) do
    if m.remaining then
      m.remaining = m.remaining - dt
      if m.remaining <= 0 then
        self.statModifiers[key] = nil
        expired = true
      end
    end
  end
  if expired then self:refreshStats() end

  local timers = self.timers
  if #timers > 0 then
    for i = #timers, 1, -1 do
      local t = timers[i]
      t.remaining = t.remaining - dt
      if t.remaining <= 0 then
        table.remove(timers, i)
        re.try("timer", t.fn)
      end
    end
  end
end

-- Runs fn() after `seconds` (weapon time; dropped when the weapon is put away).
function ReWeapon:after(seconds, fn)
  self.timers[#self.timers + 1] = { remaining = seconds, fn = fn }
end

-- Own ground tracking: `airborne` is false on ground, in liquid and in zero-g.
function ReWeapon:updateGround(dt)
  local grounded = mcontroller.onGround() or mcontroller.liquidPercentage() > 0.25 or mcontroller.zeroG()
  if grounded then
    self.airborne = false
    self.airTime = 0
    if not self.airFrozen then self.airChargeUsed = false end
  else
    -- while frozen by an air charge the holder is still "in the same airtime"
    self.airborne = true
    self.airTime = self.airTime + dt
  end
end

function ReWeapon:readInput(fireMode, shiftHeld, moves)
  local input = self.input
  input.primary = fireMode == "primary"
  input.secondary = fireMode == "alt"
  input.shift = shiftHeld == true
  input.moves = moves or input.moves
  input.aimPosition = activeItem.ownerAimPosition()
  self:hook("input", input)
  -- aim toward the cursor as of THIS tick, so a shot fired on the press tick is not aimed
  -- with last tick's cursor (updateAim refreshes the arm pose later in the tick)
  self.cursorAngle, self.cursorDirection = activeItem.aimAngleAndDirection(self.aimOffset, input.aimPosition)

  input.primaryPressed = input.primary and not self.lastPrimary
  input.primaryReleased = self.lastPrimary and not input.primary
  input.secondaryPressed = input.secondary and not self.lastSecondary
  input.secondaryReleased = self.lastSecondary and not input.secondary
  self.lastPrimary = input.primary
  self.lastSecondary = input.secondary

  local bufferTime = (self.combat.input or {}).bufferTime or 0.25
  if input.primaryPressed then
    self.bufPrimary = bufferTime
    self.primaryHeldTime = 0
  elseif input.primary then
    self.primaryHeldTime = self.primaryHeldTime + self.dt
  end
  if input.secondaryPressed then self.bufSecondary = bufferTime end
end

-- ====================================================================== state machine

function ReWeapon:setState(state)
  if state == self.state then return end
  local old = self.state
  self.state = state
  self.stateTime = 0
  self:hook("stateChanged", old, state)
end

-- Is an ability coroutine running?
function ReWeapon:busy()
  return self.thread ~= nil
end

function ReWeapon:stepState(dt)
  local state = self.state

  if state == "recovery" then
    self.recoveryTimer = self.recoveryTimer - dt
    if self.recoveryTimer > 0 then return end
    self:enterIdle()
    state = "idle"
  end

  if state == "attack" or state == "charged" or state == "secondary" then
    if not self.thread then
      self:enterIdle()
      state = "idle"
    elseif self.cancelable and self:wantsCancel() then
      self:abortAbility("cancel")
      self:enterIdle()
      state = "idle"
    else
      return
    end
  end

  if state == "idle" then
    self:stepIdle()
  elseif state == "press" then
    self:stepPress(dt)
  elseif state == "charging" then
    self:stepCharging(dt)
  end
end

function ReWeapon:enterIdle()
  self:setState("idle")
  self.cancelable = false
  if self.stances.idle then
    self:setStance(self.stances.idle, self.cfg.idleBlend or 0.08)
  end
end

-- Sends the weapon into recovery (no actions) for `seconds`.
function ReWeapon:recover(seconds, stance)
  self:setState("recovery")
  self.recoveryTimer = seconds or 0
  if stance then self:setStance(stance, 0.05) end
end

function ReWeapon:wantsCancel()
  local c = self.cancelable
  if self.bufSecondary > 0 and (c == true or c == "secondary") and self.abilities.secondary then
    return true
  end
  if c == true or c == "primary" then
    if self.bufPrimary > 0 then return true end
    local basic = self.abilities.basic
    if self.input.primary and basic and basic.config.auto then return true end
  end
  return false
end

function ReWeapon:stepIdle()
  local input = self.input
  if self.bufSecondary > 0 then
    self.bufSecondary = 0
    if self:tryStartSecondary() then return end
  end

  local basic, charged = self.abilities.basic, self.abilities.charged
  local tapTime = (self.combat.input or {}).tapTime or 0.085

  if basic and charged then
    if input.primary then
      -- still held: decide between tap and hold (the charge clock counts from the press)
      self.bufPrimary = 0
      if self.primaryHeldTime >= tapTime then
        self:startCharging(tapTime)
      else
        self:setState("press")
        self.pressTimer = self.primaryHeldTime
        local stance = self:chargeStance(charged, "charge")
        if stance then self:setStance(stance, tapTime) end
      end
    elseif self.bufPrimary > 0 then
      -- pressed and already released: a tap
      self.bufPrimary = 0
      self:startBasic(0)
    end
  elseif basic then
    if self.bufPrimary > 0 or (input.primary and basic.config.auto) then
      self.bufPrimary = 0
      self:startBasic(0)
    end
  elseif charged then
    self.bufPrimary = 0
    if input.primary then self:startCharging(0) end
  end
end

function ReWeapon:stepPress(dt)
  local tapTime = (self.combat.input or {}).tapTime or 0.085
  self.pressTimer = self.pressTimer + dt
  if not self.input.primary then
    self:startBasic(self.pressTimer)
  elseif self.pressTimer >= tapTime then
    self:startCharging(self.pressTimer)
  end
end

function ReWeapon:startBasic(preDelay)
  local basic = self.abilities.basic
  local ok, can = pcall(basic.canStart, basic)
  if not ok or can == false then
    if self.state ~= "idle" then self:enterIdle() end
    return false
  end
  return self:startAbility("basic", { preDelay = preDelay or 0 })
end

function ReWeapon:tryStartSecondary()
  local ability = self.abilities.secondary
  if not ability then return false end
  local ok, can = pcall(ability.canStart, ability)
  if not ok or can == false then return false end
  local cost = self:secondaryCost()
  if not ability.config.manualCost then
    if self.energy + 1e-6 < cost then
      self:denySecondary(cost)
      return false
    end
    self:setEnergy(self.energy - cost, "secondary")
  end
  return self:startAbility("secondary", { cost = cost })
end

function ReWeapon:denySecondary(cost)
  if self.deniedTimer > 0 then return end
  self.deniedTimer = (self.combat.secondary or {}).deniedCooldown or 0.3
  self.denySeq = self.denySeq + 1
  self:playSound("deny")
  self:hook("secondaryDenied", cost)
end

-- ---------------------------------------------------------------------- charging

function ReWeapon:chargeStance(ability, key)
  local c = ability.config.charge or {}
  local name = c[key .. "Stance"] or key
  return ability.stances[name] or self.stances[name]
end

function ReWeapon:startCharging(initialTime)
  local ability = self.abilities.charged
  local ok, can = pcall(ability.canStart, ability)
  if not ok or can == false then
    if self.state ~= "idle" then self:enterIdle() end
    return false
  end
  local chargeCfg = ability.config.charge or {}
  local combatCharge = self.combat.charge or {}
  local c = {
    ability = ability,
    baseDuration = chargeCfg.time or ability.config.chargeTime or 1,
    time = initialTime or 0,
    progress = 0,
    overTime = 0,
    full = false,
    lockMovement = chargeCfg.lockMovement ~= false,
    allowSecondary = false,   -- hooks may set it: a secondary press cancels the charge
    interruptible = self:stat("chargeUninterruptible") <= 0,
    airFreeze = combatCharge.airFreeze ~= false and chargeCfg.airFreeze ~= false and self.airborne and not self.airChargeUsed,
    damageMultiplier = 1,
    allow = false,
    config = chargeCfg
  }
  c.duration = c.baseDuration / math.max(0.05, self:stat("chargeSpeed"))
  self.charge = c
  self:hook("chargeStart", c)
  c.progress = re.clamp(c.time / c.duration, 0, 1)

  if c.airFreeze then
    self.airChargeUsed = true
    self.airFrozen = true
  end
  if c.lockMovement and combatCharge.blockTechs ~= false then self:setTechLock(true) end
  local taken = self:stat("chargeDamageTaken")
  if taken ~= 0 then
    status.setPersistentEffects(CHARGE_CATEGORY, {{ stat = "reDamageTaken", amount = taken }})
  end

  self:setState("charging")
  local stance = self:chargeStance(ability, "charge")
  if stance then self:setStance(stance, 0.1) end
  self:applyNamedStates(chargeCfg.animationStates)
  self:playSound(chargeCfg.sound or "charge")
  self:setParticleEmitterActive(chargeCfg.particleEmitter, true)
  self.chargeSeq = self.chargeSeq + 1
  self:syncChargeHud("charging")
  return true
end

-- Re-sends the charge bar state to the animation script (call after changing charge.time
-- or charge.duration from a hook).
function ReWeapon:syncChargeHud(state)
  local c = self.charge
  self:setAnim("reCharge", {
    seq = self.chargeSeq,
    state = state or (c and "charging") or "none",
    progress = c and re.clamp(c.time / c.duration, 0, 1) or 0,
    duration = c and c.duration or 1,
    over = c and c.overTime or 0
  }, true)
end

function ReWeapon:stepCharging(dt)
  local c = self.charge
  c.time = c.time + dt
  c.progress = re.clamp(c.time / c.duration, 0, 1)
  c.overTime = math.max(0, c.time - c.duration)
  self:hook("chargeUpdate", c, dt)

  if not c.full and c.progress >= 1 then
    c.full = true
    local stance = self:chargeStance(c.ability, "charged")
    if stance then self:setStance(stance, 0.06) end
    self:applyNamedStates(c.config.fullAnimationStates)
    self:applyGlobalTags(c.config.fullGlobalTags)
    self:playSound(c.config.fullSound or "chargeFull")
    self:playSound(c.config.loopSound, -1)
    self:hook("chargeFull", c)
  end

  if c.allowSecondary and self.bufSecondary > 0 and self.abilities.secondary then
    self:endCharge("cancel")
    self:enterIdle()
    self.bufSecondary = 0
    self:tryStartSecondary()
    return
  end

  if not self.input.primary then
    c.allow = c.full
    c.damageMultiplier = 1
    self:hook("chargeRelease", c)
    if c.allow then
      self:endCharge("release")
      self:startAbility("charged", { charge = c })
    else
      self:endCharge("cancel")
      self:recover((self.combat.charge or {}).cancelRecovery or 0.1)
    end
  end
end

-- Damage (or anything else) tries to break the charge. Returns true when it was broken.
function ReWeapon:interruptCharge(cause, notification)
  local c = self.charge
  if not c or self.state ~= "charging" then return false end
  local info = { cause = cause or "damage", notification = notification, prevent = not c.interruptible }
  self:hook("chargeInterrupt", c, info)
  if info.prevent then return false end
  self:endCharge("interrupt")
  self:playSound("chargeInterrupt")
  self:recover((self.combat.charge or {}).interruptRecovery or 0.35)
  return true
end

-- reason: "release" | "cancel" | "interrupt" | "abort"
function ReWeapon:endCharge(reason)
  local c = self.charge
  if not c then return end
  self.charge = nil
  status.clearPersistentEffects(CHARGE_CATEGORY)
  self:stopSound(c.config.sound or "charge")
  self:stopSound(c.config.loopSound)
  self:setParticleEmitterActive(c.config.particleEmitter, false)
  self:applyNamedStates(c.config.endAnimationStates)
  self:applyGlobalTags(c.config.fullGlobalTags, "")
  if reason ~= "release" then
    -- the release keeps the air freeze and tech lock until the charged attack ends
    self.airFrozen = false
    self:setTechLock(false)
  end
  self:hook("chargeEnd", c, reason)
  self.chargeSeq = self.chargeSeq + 1
  self:setAnim("reCharge", { seq = self.chargeSeq, state = reason, progress = c.progress, duration = c.duration, over = c.overTime }, true)
end

-- ---------------------------------------------------------------------- abilities

-- Creates an attack instance (one swing / shot / cast / ability use).
function ReWeapon:newAttack(ability, kind, opts)
  opts = opts or {}
  attackSeq = attackSeq + 1
  local ok, info = pcall(ability.attackInfo, ability, opts)
  if not ok or type(info) ~= "table" then info = { cycleTime = 0.5, hitSlots = 1 } end
  local cycleTime = info.cycleTime or 0.5
  local damageMultiplier = 1
  local charge = opts.charge
  local damageTime = nil
  if kind == "charged" then
    damageMultiplier = (self.combat.chargedDamageBonus or 1.2) * (charge and charge.damageMultiplier or 1)
    cycleTime = cycleTime + (charge and charge.baseDuration or 0)
    -- weapons with a tap/hold choice (melee): a hold costs more than charge + release in
    -- practice (the release comes a moment after the bar fills, the holder stood still and
    -- could be interrupted), so the damage counts that moment too. Without it a charge loop
    -- fell below spamming the basic combo.
    if self.abilities.basic then damageTime = cycleTime + (self.combat.chargedReleaseAllowance or 0.25) end
  end
  local budget = (self.combat.energyGainRate or 5) * cycleTime
  if kind == "secondary" and not ability.config.energyGain then budget = 0 end
  if kind == "trait" then budget = opts.energyBudget or 0 end
  if info.energyBudget then budget = info.energyBudget end
  local atk = {
    id = attackSeq,
    kind = kind,                                            -- "basic" | "charged" | "secondary" | "trait"
    slot = kind == "secondary" and "secondary" or (kind == "trait" and (opts.slot or "primary") or "primary"),
    ability = ability.name,
    abilityRef = ability,
    element = opts.element or ability.config.element or self.element,
    origin = mcontroller.position(),
    cycleTime = cycleTime,
    damageTime = damageTime or cycleTime,                   -- seconds of baseDps one full hit is worth
    hitSlots = math.max(1, info.hitSlots or 1),
    energyBudget = budget,
    energyMultiplier = 1,
    damageMultiplier = damageMultiplier,
    timeScale = kind == "basic" and 1 / math.max(0.05, self:stat("attackSpeed")) or 1,
    hitStop = ability.config.hitStop,
    preDelay = opts.preDelay or 0,
    charge = charge,
    cost = opts.cost,
    hits = 0,
    energyHits = 0,
    kills = 0,
    startTime = self.time,
    ended = false,
    data = {}                                               -- free for abilities / traits
  }
  self.attacks[atk.id] = atk
  self.attackList[#self.attackList + 1] = atk
  self.attackCount = (self.attackCount or 0) + 1
  self.lastAttack = atk
  return atk
end

-- An attack instance that is not driven by an ability coroutine (trait procs, lingering
-- effects). opts: name, kind ("trait"), slot, element, energyBudget, hitSlots, damageMultiplier.
function ReWeapon:newFreeAttack(opts)
  opts = opts or {}
  local pseudo = {
    name = opts.name or "trait", config = { element = opts.element },
    attackInfo = function() return { cycleTime = opts.cycleTime or 0, hitSlots = opts.hitSlots or 1 } end
  }
  local atk = self:newAttack(pseudo, opts.kind or "trait", opts)
  atk.abilityRef = nil
  atk.damageMultiplier = opts.damageMultiplier or 1
  atk.ended = true
  atk.endTime = self.time
  atk.resolved = true
  return atk
end

function ReWeapon:startAbility(slot, opts)
  local ability = self.abilities[slot]
  if not ability then return false end
  local atk = self:newAttack(ability, slot, opts)
  ability.attack = atk
  self.active = ability
  self.activeAttack = atk
  self.cancelable = false
  self:setState(slot == "basic" and "attack" or slot)
  self:hook("attackStart", atk)
  if slot == "secondary" then self:hook("secondaryStart", atk) end
  self.thread = coroutine.create(ability.run)
  self.threadFresh = true
  return true
end

function ReWeapon:runThread()
  local thread = self.thread
  if not thread then return end
  local ability = self.active
  ability.dt = self.dt
  local ok, err
  if self.threadFresh then
    self.threadFresh = false
    ok, err = coroutine.resume(thread, ability, self.activeAttack)
  else
    ok, err = coroutine.resume(thread)
  end
  if not ok then
    re.logOnce("run:" .. ability.id .. tostring(err), "ability %s run failed: %s", ability.id, tostring(err))
    self:finishAbility("error")
    return
  end
  if coroutine.status(thread) == "dead" then
    self:finishAbility(nil)
  end
end

function ReWeapon:setCancelable(value)
  self.cancelable = value
end

-- Stops the running ability coroutine (if any) and calls its interrupt(reason).
function ReWeapon:abortAbility(reason)
  if not self.thread then return end
  self:finishAbility(reason or "abort")
end

function ReWeapon:finishAbility(reason)
  local ability, atk = self.active, self.activeAttack
  self.thread = nil
  self.active = nil
  self.activeAttack = nil
  self.cancelable = false
  self:setDamageNegation(false)
  if reason and ability then
    re.try("ability " .. ability.id .. ":interrupt", ability.interrupt, ability, reason)
  end
  if atk then
    atk.ended = true
    atk.endTime = self.time
    atk.endReason = reason
    if atk.kind == "charged" then
      self.airFrozen = false
      self:setTechLock(false)
    end
    self:hook("attackEnd", atk)
  end
  if ability then
    local recovery = ability.recovery
    ability.recovery = nil
    if recovery and recovery > 0 and reason == nil then
      self:recover(recovery)
    end
  end
end

-- Attack bookkeeping: attackResolved hook and pruning.
function ReWeapon:updateAttacks()
  local list = self.attackList
  if #list == 0 then return end
  local resolveDelay = self.combat.attackResolveDelay or 0.2
  local retention = self.combat.attackRetention or 15
  for i = #list, 1, -1 do
    local atk = list[i]
    if atk.ended then
      if not atk.resolved and self.time - atk.endTime >= resolveDelay then
        atk.resolved = true
        self:hook("attackResolved", atk)
      end
      if self.time - math.max(atk.endTime, atk.lastHitTime or 0) > retention then
        self.attacks[atk.id] = nil
        table.remove(list, i)
      end
    end
  end
end

-- ====================================================================== damage

-- Final (pre owner-power) damage of one hit of `atk`.
-- opts.share: fraction of baseDps * cycleTime (default 1)   |   opts.base: flat level-1 damage
function ReWeapon:attackDamage(atk, opts)
  opts = opts or {}
  local base = opts.base or (self.baseDps * (atk.damageTime or atk.cycleTime) * (opts.share or 1))
  local mult = self.levelMultiplier * atk.damageMultiplier * self:stat("damage")
  if atk.kind == "trait" then
    -- trait procs scale with nothing but the global damage stat
  elseif atk.slot == "secondary" then
    mult = mult * self:stat("secondaryDamage")
  else
    mult = mult * self:stat("primaryDamage") * self:stat(atk.kind == "charged" and "chargedDamage" or "basicDamage")
  end
  local d = { atk = atk, base = base, multiplier = mult }
  self:hook("computeDamage", d)
  local damage = d.base * d.multiplier
  atk.lastDamage = damage
  return damage
end

-- The sourceData of a damage source of `atk` (DESIGN 3.3). `extra` (optional table) is
-- merged in: tag, noProc, exclude, target, onHit, ... Cached per (attack, extra table).
function ReWeapon:sourceData(atk, extra)
  local cache = atk.sdCache
  if not cache then
    cache = {}
    atk.sdCache = cache
  end
  local key = extra or cache
  local sd = cache[key]
  if sd then return sd end
  sd = {
    re = true,
    weapon = self.uid,
    attack = atk.id,
    kind = atk.kind,
    slot = atk.slot,
    ability = atk.ability,
    element = atk.element,
    origin = atk.origin
  }
  local noProc = extra and extra.noProc or false
  self.traits:fillSourceData(sd, atk, noProc)
  if extra then
    for k, v in pairs(extra) do
      if k == "target" or k == "onHit" then
        sd[k] = re.append(sd[k] or {}, v)
      else
        sd[k] = v
      end
    end
  end
  self:hook("sourceData", sd, atk)
  cache[key] = sd
  return sd
end

local function knockbackVector(knockback, mode, aimAngle, aimDirection)
  if type(knockback) == "table" then return knockback end
  if not knockback or knockback == 0 then return 0 end
  mode = mode or "aim"
  if mode == "facing" then
    return {aimDirection * knockback, 0}
  elseif mode == "aim" then
    local v = vec2.rotate({knockback, 0}, aimAngle)
    v[1] = aimDirection * v[1]
    return v
  elseif mode == "up" then
    return {aimDirection * knockback * 0.35, knockback}
  end
  return knockback
end

local function scaleArea(area, s)
  if s == 1 then return area end
  local out = {}
  for i = 1, #area do out[i] = { area[i][1] * s, area[i][2] * s } end
  return out
end

-- Builds one melee damage source for `atk`. `area` is a poly (>= 3 points) or a line
-- (2 points). opts:
--   damage (required, from attackDamage), knockback (number | {x,y}), knockbackMode
--   ("aim" | "facing" | "up" | "none"), kind (damageSourceKind), statusEffects,
--   timeout (seconds between repeated hits on one target; default: one hit per attack),
--   group (string: separate hit group inside the attack), rayCheck (default true),
--   scale (false: ignore the size stat), sourceData (extra sourceData fields)
function ReWeapon:buildDamageSource(atk, area, opts)
  local size = (opts.scale == false or prescaled[area]) and 1 or self:stat("size")
  area = scaleArea(area, size)
  local knockback = opts.knockback
  if type(knockback) == "number" then
    knockback = knockback * self:stat("knockback")
  elseif type(knockback) == "table" and self:stat("knockback") ~= 1 then
    -- explicit {x, y} knockback follows the knockback stat too
    local k = self:stat("knockback")
    knockback = { knockback[1] * k, knockback[2] * k }
  end
  local ds = {
    damage = (opts.damage or 0) * activeItem.ownerPowerMultiplier(),
    sourceEntity = self.ownerId,
    team = activeItem.ownerTeam(),
    damageSourceKind = opts.kind or self.cfg.damageSourceKind,
    statusEffects = opts.statusEffects,
    knockback = knockbackVector(knockback, opts.knockbackMode, self.aimAngle, self.aimDirection),
    rayCheck = opts.rayCheck ~= false,
    damageRepeatGroup = self.uid .. ":" .. atk.id .. (opts.group or ""),
    damageRepeatTimeout = opts.timeout or 30,
    sourceData = self:sourceData(atk, opts.sourceData)
  }
  if #area == 2 then ds.line = area else ds.poly = area end
  self:hook("damageSource", ds, atk)
  return ds
end

-- Activates a melee damage area for THIS tick (call every tick while the hitbox is live).
-- The area is in item space (rotates with the arm, flips with facing) unless
-- opts.ownerSpace is true (relative to the holder's position, +x = right; mirror it
-- yourself with w.aimDirection).
function ReWeapon:meleeDamage(atk, area, opts)
  if not area or #area < 2 then return nil end
  local ds = self:buildDamageSource(atk, area, opts)
  if opts.ownerSpace then
    self.ownerSources[#self.ownerSources + 1] = ds
  else
    self.itemSources[#self.itemSources + 1] = ds
  end
  return ds
end

function ReWeapon:flushDamageSources()
  if #self.itemSources > 0 then
    activeItem.setItemDamageSources(self.itemSources)
    self.itemSources = {}
    self.sourcesSet = true
  elseif self.sourcesSet then
    activeItem.setItemDamageSources({})
    self.sourcesSet = false
  end
  if #self.ownerSources > 0 then
    activeItem.setDamageSources(self.ownerSources)
    self.ownerSources = {}
    self.ownerSourcesSet = true
  elseif self.ownerSourcesSet then
    activeItem.setDamageSources({})
    self.ownerSourcesSet = false
  end
end

-- The damage poly of an animation part in item space (vanilla convention: "damageArea").
-- It follows the part's transformation groups, so it already includes the size stat.
function ReWeapon:partArea(partName, polyName)
  local ok, poly = pcall(animator.partPoly, partName, polyName or "damageArea")
  if not ok or not poly then return nil end
  prescaled[poly] = true
  return poly
end

-- Instant area damage at a world position through an invisible one-tick projectile
-- (chain hits, on-hit explosions, lightning strikes). opts:
--   position (required), damage (required, pre owner-power), radius (blocks, default 1),
--   atk (attack instance to attribute to; default a new "trait" attack), exclude (entity id
--   that must not be hit), noProc (default true: the hit triggers no on-hit trait effects
--   and grants no energy), tag, element, knockback, kind (damageKind), projectile, params
function ReWeapon:strike(opts)
  local atk = opts.atk or self:newFreeAttack({ name = opts.name or "strike", element = opts.element })
  return reProjectiles.fire(self, {
    type = opts.projectile or "re_strike",
    position = opts.position,
    aimVector = {1, 0},
    damage = opts.damage,
    atk = atk,
    scale = (opts.radius or 1),
    applyStats = false,
    noHooks = true,
    knockback = opts.knockback,
    sourceData = { noProc = opts.noProc ~= false, exclude = opts.exclude, tag = opts.tag or "strike" },
    params = re.merge({ damageKind = opts.kind, speed = 0 }, opts.params)
  })
end

-- Freezes the weapon (ability coroutine, animation) for a few frames.
function ReWeapon:hitStop(seconds)
  seconds = math.min(seconds or 0, self.combat.hitStopMax or 0.08)
  if seconds <= 0 then return end
  self.hitStopTimer = math.max(self.hitStopTimer, seconds)
  pcall(animator.setAnimationRate, 0)
end

-- ====================================================================== hits

function ReWeapon:onHit(hit)
  local atk = self.attacks[hit.attackId]
  if not atk then
    -- attack from before this weapon was drawn (or already pruned): no energy budget
    atk = { id = hit.attackId, kind = hit.kind, slot = hit.slot, ability = hit.ability, element = hit.element,
            energyBudget = 0, hitSlots = 1, energyHits = 0, hits = 0, kills = 0, energyMultiplier = 1,
            damageMultiplier = 1, orphan = true, ended = true, data = {} }
  end
  hit.attack = atk
  atk.lastHitTime = self.time

  if hit.negated then
    self:hook("hitNegated", hit, atk)
    return
  end

  atk.hits = atk.hits + 1
  if not hit.noProc and (hit.damage > 0 or hit.killed) then
    if atk.energyBudget > 0 and atk.energyHits < atk.hitSlots
        and re.contains(self.combat.energyTargetTypes, hit.targetType) then
      atk.energyHits = atk.energyHits + 1
      local gain = { amount = atk.energyBudget / atk.hitSlots * atk.energyMultiplier * self:stat("energyGain"), hit = hit, atk = atk }
      self:hook("energyGain", gain)
      if gain.amount > 0 then hit.energyGained = self:addEnergy(gain.amount, "hit") end
    end
    if self.ammoMax > 0 then self:maybeDropAmmo(hit, atk) end
    if atk.hitStop and atk.hits == 1 and not atk.ended then self:hitStop(atk.hitStop) end
  end

  self:hook("hitDealt", hit, atk)
  if hit.killed then
    atk.kills = atk.kills + 1
    self:hook("kill", hit, atk)
  end
end

-- Guns: enemy hits of the primary drop ammo pickups at the hit position.
function ReWeapon:maybeDropAmmo(hit, atk)
  local drop = self.cfg.ammoDrop
  if drop == false or atk.slot ~= "primary" then return end
  drop = drop or {}
  if not re.contains(self.combat.energyTargetTypes, hit.targetType) then return end
  atk.ammoDrops = atk.ammoDrops or 0
  if atk.ammoDrops >= (drop.maxPerAttack or atk.hitSlots) then return end
  if drop.chance and math.random() > drop.chance then return end
  atk.ammoDrops = atk.ammoDrops + 1
  local info = { position = hit.position, amount = drop.amount or 1, hit = hit, atk = atk }
  self:hook("ammoDrop", info)
  if info.amount > 0 and info.position then self:dropAmmo(info.position, info.amount, drop.params) end
end

function ReWeapon:onDamageTaken(notification, negated)
  if negated then
    self:hook("damageNegated", notification)
    return
  end
  if (notification.healthLost or 0) <= 0 and (notification.damageDealt or 0) <= 0 then return end
  self:hook("damageTaken", notification)
  if self.state == "charging" then
    self:interruptCharge("damage", notification)
  elseif self.state == "press" then
    self:enterIdle()
  end
end

-- ====================================================================== movement

function ReWeapon:setTechLock(locked)
  if locked == self.techLocked then return end
  self.techLocked = locked
  if locked then
    status.setPersistentEffects(TECH_LOCK_CATEGORY, {{ stat = "activeMovementAbilities", amount = 1 }})
  else
    status.clearPersistentEffects(TECH_LOCK_CATEGORY)
  end
end

-- While on, EVERY damage request against the holder is negated by the damage pipeline and
-- reported through the damageNegated hook (counter stances). Switched off automatically
-- when the running ability ends or the weapon is put away.
function ReWeapon:setDamageNegation(on)
  on = on == true
  if on == (self.negating == true) then return end
  self.negating = on
  if on then
    status.setPersistentEffects(NEGATE_CATEGORY, {{ stat = "reNegateDamage", amount = 1 }})
  else
    status.clearPersistentEffects(NEGATE_CATEGORY)
  end
end

-- Abilities: release (false) or request (true) the air freeze of the current use.
function ReWeapon:setAirFreeze(frozen)
  self.airFrozen = frozen == true
end

-- No walking / jumping this tick (call every tick while it should hold).
function ReWeapon:lockMovement()
  if self.detached then return end
  mcontroller.controlModifiers({ movementSuppressed = true, jumpingSuppressed = true })
  if mcontroller.onGround() then mcontroller.controlApproachXVelocity(0, 2000) end
end

-- Hang in the air this tick. Velocity reset only: disabling gravity would switch the
-- holder to zero-g parameters and the swim animation (doc/combat/movement.md 1.3).
function ReWeapon:freezeInAir()
  if self.detached then return end
  mcontroller.setVelocity({0, 0})
end

function ReWeapon:applyMovementControl()
  local c = self.charge
  if c and self.state == "charging" and c.lockMovement then self:lockMovement() end
  if self.airFrozen then
    if self.state == "charging" or self.state == "charged" then
      self:freezeInAir()
    else
      self.airFrozen = false
    end
  end
end

-- ====================================================================== stances / aim

function ReWeapon:setHeld(held)
  self.held = held ~= false
  activeItem.setHoldingItem(self.held)
end

-- Detached = the weapon acts on its own, away from the holder (autonomous staff): it no
-- longer turns the holder toward the aim, and lockMovement / freezeInAir do nothing, so
-- no ability can pin the holder while the weapon works. Independent of setHeld.
function ReWeapon:setDetached(detached)
  self.detached = detached == true
end

-- Several traits may want to move / draw / aim the weapon itself (halo, autonomous staff,
-- flying weapon). The one with the highest priority owns the body; the others must stand
-- down while w.bodyOwner is set and is not their id. Returns true while `id` is the owner.
-- Convention: legendary 100, rare 50. w:releaseBody(id) on uninit.
function ReWeapon:claimBody(id, priority)
  priority = priority or 0
  if not self.bodyOwner or self.bodyOwner == id or priority > (self.bodyPriority or 0) then
    self.bodyOwner, self.bodyPriority = id, priority
  end
  return self.bodyOwner == id
end

function ReWeapon:releaseBody(id)
  if self.bodyOwner == id then self.bodyOwner, self.bodyPriority = nil, nil end
end

-- Vanilla-compatible stance table: armRotation, weaponRotation (degrees), weaponOffset,
-- weaponRotationCenter, armAngularVelocity, weaponAngularVelocity, twoHanded, allowRotate,
-- allowFlip, aimAngle, frontArmFrame, backArmFrame, recoil, animationStates, playSounds,
-- burstParticleEmitters. blend (seconds, optional) eases rotations / offset from the
-- current pose instead of snapping.
function ReWeapon:setStance(stance, blend)
  if not stance then return end
  blend = blend or stance.blend
  self.stance = stance
  local arm = util.toRadians(stance.armRotation or 0)
  local weapon = util.toRadians(stance.weaponRotation or 0)
  local offset = stance.weaponOffset or {0, 0}
  if blend and blend > 0 then
    self.blend = { t = 0, d = blend, arm0 = self.armRotation, weapon0 = self.weaponRotation,
                   off0 = { self.weaponOffset[1], self.weaponOffset[2] }, arm1 = arm, weapon1 = weapon, off1 = offset }
  else
    self.blend = nil
    self.armRotation = arm
    self.weaponRotation = weapon
    self.weaponOffset = { offset[1], offset[2] }
  end
  self.weaponRotationCenter = stance.weaponRotationCenter or {0, 0}
  self.armAngularVelocity = util.toRadians(stance.armAngularVelocity or 0)
  self.weaponAngularVelocity = util.toRadians(stance.weaponAngularVelocity or 0)

  self:applyNamedStates(stance.animationStates)
  for _, sound in pairs(stance.playSounds or {}) do self:playSound(sound) end
  for _, emitter in pairs(stance.burstParticleEmitters or {}) do self:burstParticles(emitter) end

  activeItem.setFrontArmFrame(stance.frontArmFrame)
  activeItem.setBackArmFrame(stance.backArmFrame)
  activeItem.setTwoHandedGrip(stance.twoHanded or false)
  activeItem.setRecoil(stance.recoil == true)
end

function ReWeapon:updateAim()
  local dt = self.dt
  local b = self.blend
  if b then
    b.t = b.t + dt
    local k = re.ease.outCubic(math.min(1, b.t / b.d))
    self.armRotation = re.lerp(k, b.arm0, b.arm1)
    self.weaponRotation = re.lerp(k, b.weapon0, b.weapon1)
    self.weaponOffset[1] = re.lerp(k, b.off0[1], b.off1[1])
    self.weaponOffset[2] = re.lerp(k, b.off0[2], b.off1[2])
    if b.t >= b.d then self.blend = nil end
  else
    self.armRotation = self.armRotation + self.armAngularVelocity * dt
    self.weaponRotation = self.weaponRotation + self.weaponAngularVelocity * dt
  end

  local size = self:stat("size")
  for i = 1, #self.transformationGroups do
    local g = self.transformationGroups[i]
    animator.resetTransformationGroup(g.name)
    if size ~= 1 and g.scale then animator.scaleTransformationGroup(g.name, size) end
    animator.translateTransformationGroup(g.name, g.muzzle and self:scaledMuzzleOffset() or g.offset)
    animator.rotateTransformationGroup(g.name, g.rotation, g.rotationCenter)
    animator.translateTransformationGroup(g.name, self.weaponOffset)
    animator.rotateTransformationGroup(g.name, self.weaponRotation, self.weaponRotationCenter)
  end

  local stance = self.stance or {}
  local aimAngle, aimDirection = activeItem.aimAngleAndDirection(self.aimOffset, self.input.aimPosition)
  self.cursorAngle, self.cursorDirection = aimAngle, aimDirection
  if stance.allowRotate then
    self.aimAngle = aimAngle
  elseif stance.aimAngle then
    self.aimAngle = stance.aimAngle
  end
  if stance.allowFlip ~= false then self.aimDirection = aimDirection end

  activeItem.setArmAngle(self.aimAngle + self.armRotation)
  -- 0 clears the override: a detached weapon leaves the holder's facing to their movement
  activeItem.setFacingDirection(self.detached and 0 or self.aimDirection)

  local front = (activeItem.hand() == "primary") == (self.aimDirection < 0)
  local grip = self.handGrip
  if grip == "wrap" then
    activeItem.setOutsideOfHand(front)
  elseif grip == "embed" then
    activeItem.setOutsideOfHand(not front)
  else
    activeItem.setOutsideOfHand(grip == "outside")
  end
end

-- The muzzle offset of the weapon sprite as drawn: the "weapon" transformation group is
-- scaled by the size stat around the hand, so the muzzle moves out with it.
function ReWeapon:scaledMuzzleOffset()
  local size = self:stat("size")
  local groups = self.cfg.transformationGroups
  if size == 1 or (groups and groups.weapon and groups.weapon.scale == false) then return self.muzzleOffset end
  if self.scaledMuzzleSize ~= size then
    self.scaledMuzzleSize = size
    self.scaledMuzzle = { self.muzzleOffset[1] * size, self.muzzleOffset[2] * size }
  end
  return self.scaledMuzzle
end

-- {x * facing, y}
function ReWeapon:faceVector(v)
  return { v[1] * self.aimDirection, v[2] }
end

-- Where shots come from and where they go, after the fireOrigin hook (traits may move the
-- origin: flying weapon, halo, autonomous staff). Cached per tick. Fields:
--   position (world), aimVector (unit), aimAngle, facing, aimPosition, blocked (muzzle inside terrain)
function ReWeapon:fireOrigin()
  local o = self.fireOriginCache
  if o then return o end
  local ownerPos = mcontroller.position()
  local angle, dir = self.cursorAngle, self.cursorDirection
  o = {
    position = vec2.add(ownerPos, activeItem.handPosition(self:scaledMuzzleOffset())),
    aimVector = { math.cos(angle) * dir, math.sin(angle) },
    aimAngle = angle,
    facing = dir,
    aimPosition = self.input.aimPosition,
    ownerPosition = ownerPos
  }
  self:hook("fireOrigin", o)
  if o.blocked == nil then o.blocked = world.lineTileCollision(ownerPos, o.position) end
  self.fireOriginCache = o
  return o
end

function ReWeapon:firePosition() return self:fireOrigin().position end

-- Unit aim vector, optionally with random spread (radians, gaussian).
function ReWeapon:aimVector(inaccuracy)
  local v = self:fireOrigin().aimVector
  if inaccuracy and inaccuracy ~= 0 then return vec2.rotate(v, sb.nrand(inaccuracy, 0)) end
  return { v[1], v[2] }
end

-- ====================================================================== animation helpers

-- Plays an animation sound if the weapon's animation defines it (loops: -1 = until stopped).
function ReWeapon:playSound(name, loops)
  if name and animator.hasSound(name) then
    animator.playSound(name, loops or 0)
    return true
  end
  return false
end

function ReWeapon:stopSound(name)
  if name and animator.hasSound(name) then animator.stopAllSounds(name) end
end

function ReWeapon:setAnimationState(stateType, state, startNew)
  local ok = pcall(animator.setAnimationState, stateType, state, startNew or false)
  if not ok then re.logOnce("animstate:" .. tostring(stateType) .. tostring(state), "no animation state %s.%s", tostring(stateType), tostring(state)) end
  return ok
end

function ReWeapon:applyNamedStates(states)
  if not states then return end
  for stateType, state in pairs(states) do self:setAnimationState(stateType, state) end
end

-- Sets animator global tags from a { tag = value } table (value overrides every entry).
function ReWeapon:applyGlobalTags(tags, value)
  if not tags then return end
  for tag, v in pairs(tags) do pcall(animator.setGlobalTag, tag, value or v) end
end

-- Emitters of the weapon's animation sit at the hand, so a weapon that is not held
-- (w:setHeld(false)) does not start them; whoever draws it elsewhere adds its own effects.
function ReWeapon:burstParticles(name)
  if name and self.held then pcall(animator.burstParticleEmitter, name) end
end

function ReWeapon:setParticleEmitterActive(name, active)
  if name and (self.held or not active) then pcall(animator.setParticleEmitterActive, name, active) end
end

-- Scripted animation parameter with change detection (the master -> every client's
-- animation script channel). force: send even when the value looks unchanged (tables).
function ReWeapon:setAnim(name, value, force)
  if not force and self.animValues[name] == value then return end
  self.animValues[name] = value
  activeItem.setScriptedAnimationParameter(name, value)
end

-- Data for a draw handler of the animation script (reDraw.define(key, ...)); key is a
-- trait id or ability type name. nil removes it.
function ReWeapon:setDrawData(key, data)
  self:setAnim("reDraw_" .. key, data, true)
end

function ReWeapon:pushHud(force)
  self:setAnim("reEnergy", re.round(self.energy, 1), force)
  self:setAnim("reEnergyMax", re.round(self.energyMax, 1), force)
  self:setAnim("reCost", re.round(self.secondaryCostValue or 0, 1), force)
  self:setAnim("reAmmo", math.floor(self.ammo + 0.001), force)
  self:setAnim("reAmmoMax", self.ammoMax, force)
  self:setAnim("reDeny", self.denySeq, force)
  self:setAnim("reBusy", self.state ~= "idle", force)
end
