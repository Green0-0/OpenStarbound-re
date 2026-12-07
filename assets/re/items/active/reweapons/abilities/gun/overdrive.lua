-- Overdrive (reference "secondary" for guns): spends energy (no ammo) on a quick burst of
-- piercing shots.
--
-- config: energyCost, baseDamage (flat, per shot), shots, interval, projectile (spec),
--         stances : { fire }

require "/items/active/reweapons/reability.lua"

local Overdrive = ReAbility.define("overdrive", {})

function Overdrive:attackInfo()
  return { cycleTime = (self.config.shots or 3) * (self.config.interval or 0.08), hitSlots = 1 }
end

function Overdrive:run(atk)
  local c = self.config
  local damage = self:flatDamage(c.baseDamage or 8)
  for i = 1, (c.shots or 3) do
    local spec = re.copy(c.projectile or {})
    spec.damage = damage
    self:fire(spec)
    pcall(animator.setPartTag, "muzzleFlash", "variant", math.random(1, 3))
    self:setAnimationState("firing", "fire", true)
    self:playSound(c.sound or "fire")
    self:setStance("fire")
    self:waitReal(c.interval or 0.08)
  end
  self:setCancelable(true)
  self:waitReal(c.recover or 0.12)
end
