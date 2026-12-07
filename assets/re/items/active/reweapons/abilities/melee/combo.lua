-- Basic melee combo (reference implementation of a "basic" ability).
-- Every combo step is its own attack instance: windup -> fire (hitbox live) -> recovery
-- (cancelable into the secondary) -> combo window (cancelable into the next step).
-- A step occupies exactly its cycleTime, so sustained DPS equals reWeapon.baseDps.
--
-- config:
--   steps : [ { cycleTime, windup = "<stance>", fire = "<stance>", wait = "<stance>",
--               swoosh = "<state of stateType 'swoosh'>", sound, damageShare = 1,
--               knockback, knockbackMode, hitSlots = 1 } ]
--   (no lunge: a swing never moves the holder)
--   comboWindow : seconds after a step in which the next click continues the combo
--   damageKind, swooshPart = "swoosh", stances = { ... }

require "/items/active/reweapons/reability.lua"

local Combo = ReAbility.define("combo", {})

function Combo:init()
  self.steps = self.config.steps or {}
  self.comboStep = 1
  self.comboExpire = 0
end

-- The step the next use will perform (resets when the combo window has passed).
function Combo:currentStep()
  if self.weapon.time > self.comboExpire or not self.steps[self.comboStep] then self.comboStep = 1 end
  return self.steps[self.comboStep]
end

function Combo:canStart()
  return #self.steps > 0
end

function Combo:attackInfo()
  local step = self:currentStep()
  return { cycleTime = step.cycleTime or 0.5, hitSlots = step.hitSlots or 1 }
end

function Combo:run(atk)
  local w = self.weapon
  local step = self:currentStep()
  local index = self.comboStep
  atk.data.comboStep = index

  local windup = self:setStance(step.windup or ("windup" .. index), 0.04) or {}
  local fire = self:stance(step.fire or ("fire" .. index)) or {}
  local windupTime = math.max(0, (windup.duration or 0.1) - atk.preDelay)
  local fireTime = fire.duration or 0.15
  self:wait(windupTime)

  self:setStance(fire)
  w:updateAim()
  self:setAnimationState("swoosh", step.swoosh or "fire", true)
  self:playSound(step.sound or step.swoosh or "fire")
  self:burstParticles(atk.element .. "swoosh")

  local opts = {
    damage = self:damage(step.damageShare or 1),
    knockback = step.knockback or 10,
    knockbackMode = step.knockbackMode or "facing",
    kind = step.damageKind or self.config.damageKind
  }
  local part = self.config.swooshPart or "swoosh"
  self:wait(fireTime, function()
    self:melee(w:partArea(part), opts)
  end)

  -- the combo continues from the next step if the player clicks in time
  self.comboStep = index < #self.steps and index + 1 or 1
  local window = self.config.comboWindow or 0.3
  local recovery = math.max(0, (step.cycleTime or 0.5) - (windup.duration or 0.1) - fireTime)
  self.comboExpire = w.time + recovery * atk.timeScale + window + 0.1

  self:setStance(step.wait or ("wait" .. index), 0.06)
  self:setCancelable("secondary")
  self:wait(recovery)
  self:setCancelable(true)
  self:waitReal(window)
  self.comboStep = 1
end

function Combo:interrupt(reason)
  if reason ~= "cancel" then self.comboStep = 1 end
end
