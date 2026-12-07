-- Shared by the staff secondaries: the "swings the staff" sequence.
--   ReStaff.swing(ability, impact)
-- wind-up stance (staff raised) -> swing stance (snapped down; `impact()` is called on that
-- tick: spawn the effect there) -> recover stance with an open cancel window.
--
-- ability config read here:
--   swingSound, impactSound   animation sound names (optional)
--   impactEmitter             burst particle emitter (optional)
--   lockMovement              true: the caster stands still until the impact (default false)
--   stances                   { windup = { duration }, swing = { duration }, recover = { duration } }
--                             (ability stances first, then the weapon's)

require "/items/active/reweapons/reability.lua"

ReStaff = ReStaff or {}

function ReStaff.swing(ability, impact)
  local w, c = ability.weapon, ability.config
  local lock = c.lockMovement and function() w:lockMovement() end or nil

  local windup = ability:setStance("windup", 0.05) or {}
  ability:playSound(c.swingSound or "swing")
  ability:waitReal(windup.duration or 0.08, lock)

  local swing = ability:setStance("swing", 0.04) or {}
  ability:playSound(c.impactSound)
  ability:burstParticles(c.impactEmitter)
  impact()
  ability:waitReal(swing.duration or 0.15, lock)

  local recover = ability:setStance("recover", 0.12) or {}
  ability:setCancelable(true)
  ability:waitReal(recover.duration or 0.18)
end
