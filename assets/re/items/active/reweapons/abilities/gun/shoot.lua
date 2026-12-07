-- Gun primary (reference "basic" ability for guns): one shot per use, spends ammo.
-- With "auto" : true the core repeats it while the button is held.
--
-- config:
--   cycleTime : seconds between shots (damage per shot = baseDps * cycleTime * damageShare)
--   auto, ammoPerShot = 1, inaccuracy (radians), hitSlots
--   projectile : reProjectiles.fire spec without damage
--   stances : { fire, cooldown }   (weapon stance "idle" is restored by the core)

require "/items/active/reweapons/reability.lua"

local Shoot = ReAbility.define("shoot", {})

function Shoot:init()
  self.emptyTimer = 0
end

function Shoot:update(dt)
  self.emptyTimer = math.max(0, self.emptyTimer - dt)
  if self.flashTimer then
    self.flashTimer = self.flashTimer - dt
    if self.flashTimer <= 0 then
      self.flashTimer = nil
      pcall(animator.setLightActive, "muzzleFlash", false)
    end
  end
end

function Shoot:canStart()
  local w = self.weapon
  if w.ammo + 1e-6 < (self.config.ammoPerShot or 1) then
    if self.emptyTimer <= 0 and w.input.primaryPressed then
      self.emptyTimer = 0.25
      self:playSound("empty")
    end
    return false
  end
  return not w:fireOrigin().blocked
end

function Shoot:muzzleFlash()
  pcall(animator.setPartTag, "muzzleFlash", "variant", math.random(1, self.config.muzzleFlashVariants or 3))
  self:setAnimationState("firing", "fire", true)
  self:burstParticles("muzzleFlash")
  pcall(animator.setLightActive, "muzzleFlash", true)
  self.flashTimer = 0.07
  self:playSound("fire")
end

function Shoot:run(atk)
  local w = self.weapon
  local c = self.config
  if not w:consumeAmmo(c.ammoPerShot or 1) then return end

  local spec = re.copy(c.projectile or {})
  spec.inaccuracy = spec.inaccuracy or c.inaccuracy
  spec.damage = self:damage((c.damageShare or 1) / (spec.count or 1))
  self:fire(spec)
  self:muzzleFlash()

  self:setStance("fire")
  local cooldown = self:stance("cooldown")
  if cooldown then self:setStance(cooldown, cooldown.duration or 0.1) end
  self:wait(c.cycleTime or 0.3)
end
