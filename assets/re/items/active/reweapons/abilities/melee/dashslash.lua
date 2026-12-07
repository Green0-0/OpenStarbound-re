-- Dash Slash (reference "secondary"): spends energy to dash through enemies in the facing
-- direction, cutting everything on the way once. Works in the air.
--
-- config: energyCost, baseDamage (flat, level 1), dashSpeed, dashTime, endSpeed,
--         knockback, swoosh = "fire2", sound, stances : { dash, recover }

require "/items/active/reweapons/reability.lua"

local DashSlash = ReAbility.define("dashslash", {})

function DashSlash:run(atk)
  local w = self.weapon
  local c = self.config
  local dir = w.aimDirection
  local power = self:stat("secondaryPower")

  self:setStance("dash")
  w:updateAim()
  self:setAnimationState("swoosh", c.swoosh or "fire2", true)
  self:playSound(c.sound or "dash")

  local opts = {
    damage = self:flatDamage(c.baseDamage or 12),
    knockback = c.knockback or 20,
    knockbackMode = "facing",
    kind = c.damageKind
  }
  local speed = (c.dashSpeed or 50) * power
  self:waitReal(c.dashTime or 0.16, function()
    mcontroller.controlModifiers({ movementSuppressed = true, jumpingSuppressed = true })
    mcontroller.setVelocity({ dir * speed, 0 })
    self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
  end)
  mcontroller.setVelocity({ dir * (c.endSpeed or 10), 0 })

  local recover = self:setStance("recover", 0.08) or {}
  self:setCancelable(true)
  self:waitReal(recover.duration or 0.15)
end
