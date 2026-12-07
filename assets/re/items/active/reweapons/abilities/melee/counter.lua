-- Counter ("secondary", built from scratch): a guard stance.
--
--   * costs energyCostPercent of the energy limit up front (the core spends it), then
--     drains drainPerSecond while the button is held; ends when the button is released or
--     the energy runs out, but never before the counter window has passed
--   * the holder cannot walk, jump or use techs while guarding
--   * every damage request against the holder is negated (w:setDamageNegation)
--   * an enemy attack negated within the first counterWindow seconds is a PARRY: flash and
--     sound, the holder turns to the attacker and immediately thrusts for baseDamage with
--     heavy knockback, and restoreFraction of the energy limit comes back. The holder stays
--     invulnerable until the thrust has landed.
--   * attacks negated after the window are just blocked (small flash, block sound)
--
-- Visuals: the stance, plus the draw handler counter.draw.lua (shield arc, closing ring
-- while the window is open, parry burst) driven by w:setDrawData("counter", ...).
--
-- config:
--   energyCostPercent = 0.5, drainPerSecond, counterWindow = 0.2, restoreFraction = 0.3
--   (window and restore are scaled by the secondaryPower stat)
--   baseDamage : flat level-1 damage of the counter thrust, knockback, hitStop
--   bodyArea : owner space poly (facing right) also hit by the thrust: the attacker is
--              usually touching the holder
--   swoosh = "fire", sounds: "guard", "parry", "block", "counterStrike", damageKind
--   stances : { guard, strike, recover, lower }

require "/items/active/reweapons/reability.lua"

local Counter = ReAbility.define("counter", {})

local BODY_AREA = { {-1.0, -2.5}, {3.5, -2.5}, {3.5, 1.75}, {-1.0, 1.75} }

function Counter:init()
  self.window = 0
  self.countered = false
  self.blocks = 0
  self.seq = 0
end

function Counter:showState(state)
  self.weapon:setDrawData("counter", { state = state, seq = self.seq, blocks = self.blocks, window = self.windowTime })
end

-- hook: a damage request against the holder was negated (runs before the coroutine resumes)
function Counter:damageNegated(w, notification)
  if w.active ~= self or not self.guarding then return end
  local source = notification.sourceEntityId
  if not self.countered and self.window > 0 and source and source ~= w.ownerId and world.entityExists(source) then
    self.countered = true
    self.attackerId = source
  elseif not self.countered then
    self.blocks = self.blocks + 1
    self:playSound("block")
    self:showState(self.window > 0 and "window" or "hold")
  end
end

function Counter:run(atk)
  local w = self.weapon
  local c = self.config
  local power = self:stat("secondaryPower")
  local window = (c.counterWindow or 0.2) * power
  local drain = c.drainPerSecond or 40

  self.window = window
  self.windowTime = window
  self.countered = false
  self.attackerId = nil
  self.guarding = true
  self.seq = self.seq + 1

  w:setDamageNegation(true)
  w:setTechLock(true)
  self:setStance("guard", 0.04)
  self:playSound("guard")
  self:showState("window")

  local holding = false
  self:waitUntil(function(elapsed, dt)
    w:lockMovement()
    self.window = window - elapsed
    if self.countered then return true end
    if not holding and elapsed >= window then
      holding = true
      self:showState("hold")
    end
    local energyLeft = w:drainEnergy(drain * dt, "drain")
    -- a tap still guards for the whole counter window
    if elapsed < window then return false end
    return not self:held() or not energyLeft
  end)
  self.window = 0

  if self.countered then
    w:addEnergy((c.restoreFraction or 0.3) * w.energyMax * power, "counter")

    local attackerPos = self.attackerId and world.entityExists(self.attackerId) and world.entityPosition(self.attackerId)
    if attackerPos then
      local dx = world.distance(attackerPos, mcontroller.position())[1]
      if dx ~= 0 then w.aimDirection = dx > 0 and 1 or -1 end
    end

    self:showState("parry")
    self:playSound("parry")
    local strike = self:setStance("strike") or {}
    w:updateAim()
    self:setAnimationState("swoosh", c.swoosh or "fire", true)
    self:playSound("counterStrike")
    self:burstParticles(atk.element .. "swoosh")

    local damage = self:flatDamage(c.baseDamage or 30)
    local opts = { damage = damage, knockback = c.knockback or 70, knockbackMode = "facing", kind = c.damageKind }
    local bodyOpts = { damage = damage, knockback = c.knockback or 70, knockbackMode = "facing", kind = c.damageKind, ownerSpace = true }
    local body = {}
    for i, p in ipairs(c.bodyArea or BODY_AREA) do body[i] = { p[1] * w.aimDirection, p[2] } end
    self:waitReal(strike.duration or 0.18, function()
      w:lockMovement()
      self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
      self:melee(body, bodyOpts)
    end)

    self.guarding = false
    w:setDamageNegation(false)
    w:setTechLock(false)
    local recover = self:setStance("recover", 0.08) or {}
    self:setCancelable(true)
    self:waitReal(recover.duration or 0.25)
  else
    self.guarding = false
    w:setDamageNegation(false)
    w:setTechLock(false)
    self:showState("end")
    local lower = self:setStance("lower", 0.08) or {}
    self:setCancelable(true)
    self:waitReal(lower.duration or 0.15)
  end
end

function Counter:interrupt(reason)
  self.guarding = false
  self.window = 0
  self.weapon:setTechLock(false)
  if reason ~= "uninit" then self:showState("end") end
end
