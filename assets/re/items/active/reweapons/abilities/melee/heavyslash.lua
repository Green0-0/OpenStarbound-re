-- Charged heavy slash (reference "charged" ability): after a full charge, a short windup
-- and one wide, hard-hitting swing (it never moves the holder). The whole sequence is forced.
--
-- config:
--   charge : { time, sound, fullSound, ... }      (handled by the core)
--   cycleTime : seconds of the release sequence (the core adds charge.time for damage/energy)
--   swoosh = "fire", sound, damageShare = 1, knockback, hitSlots,
--   stances : { charge, charged, windup, fire, recover }

require "/items/active/reweapons/reability.lua"

local HeavySlash = ReAbility.define("heavyslash", {})

function HeavySlash:run(atk)
  local w = self.weapon
  local c = self.config

  local windup = self:setStance("windup", 0.05) or {}
  self:wait(windup.duration or 0.08)

  local fire = self:setStance("fire") or {}
  w:updateAim()
  self:setAnimationState("swoosh", c.swoosh or "fire", true)
  self:playSound(c.sound or "heavy")
  self:burstParticles(atk.element .. "swoosh")

  local opts = {
    damage = self:damage(c.damageShare or 1),
    knockback = c.knockback or 35,
    knockbackMode = c.knockbackMode or "facing",
    kind = c.damageKind
  }
  self:wait(fire.duration or 0.2, function()
    self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
  end)

  local recover = self:setStance("recover", 0.08) or {}
  self:wait(recover.duration or 0.2)
end
