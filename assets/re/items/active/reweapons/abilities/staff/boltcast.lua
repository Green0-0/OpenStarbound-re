-- Charged cast (reference "charged" ability for staves): after a full charge, fires the
-- configured projectile(s) in the aim direction through the projectile pipeline.
--
-- config:
--   charge : { time, sound, fullSound, loopSound, animationStates, fullAnimationStates,
--              endAnimationStates, particleEmitter }            (handled by the core)
--   cycleTime : seconds of the cast sequence, hitSlots
--   projectile : reProjectiles.fire spec without damage ({ type, count, spread, speed, ... })
--   damageShare : share of the cycle damage PER PROJECTILE (default 1 / count)
--   castSound, stances : { charge, charged, cast, recover }

require "/items/active/reweapons/reability.lua"

local BoltCast = ReAbility.define("boltcast", {})

function BoltCast:run(atk)
  local c = self.config
  local cast = self:setStance("cast", 0.04) or {}
  self:playSound(c.castSound or "cast")

  local spec = re.copy(c.projectile or {})
  spec.damage = self:damage(c.damageShare or (1 / (spec.count or 1)))
  self:fire(spec)

  self:wait(cast.duration or 0.2)
  local recover = self:setStance("recover", 0.1) or {}
  self:wait(recover.duration or 0.15)
end
