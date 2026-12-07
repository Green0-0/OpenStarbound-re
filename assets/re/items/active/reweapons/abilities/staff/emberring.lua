-- Ember Ring (fire staff secondary): slams the staff; a ring of fire bursts outward from
-- the caster. It hits every enemy it reaches once, hardest at point blank (target-side
-- "distance" modifier), throws them back and sets them ablaze (target-side "dot").
-- The fire staff's cast is slow and roots the caster while it charges; this is the answer
-- to whatever closed in meanwhile: it makes room for the next Flare Bomb, it is not one.
--
-- config: energyCost, baseDamage (flat, level 1),
--         closeBonus  { base, perBlock, max }: damage x (1 + clamp(base + perBlock * distance, 0, max))
--         burn        { fraction, duration, interval }: DOT of `fraction` of the hit over `duration` (x secondaryPower)
--         projectile (spec; scale = radius multiplier, x secondaryPower), + staffswing keys

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/staff/staffswing.lua"

local EmberRing = ReAbility.define("emberring", {})

function EmberRing:run(atk)
  local c = self.config
  ReStaff.swing(self, function()
    local power = self:stat("secondaryPower")
    local spec = re.copy(c.projectile or { type = "re_emberring" })
    spec.position = mcontroller.position()
    spec.aimVector = {1, 0}
    spec.damage = self:flatDamage(c.baseDamage or 9)
    spec.scale = (spec.scale or 1) * power

    local close = c.closeBonus or {}
    local burn = c.burn or {}
    local sourceData = { tag = "emberring", target = {}, onHit = {} }
    if (close.max or 0.6) > 0 then
      sourceData.target[1] = { type = "distance", base = close.base or 0.6, perBlock = close.perBlock or -0.12, min = 0, max = close.max or 0.6 }
    end
    if (burn.fraction or 0.6) > 0 then
      sourceData.onHit[1] = { type = "dot", fraction = (burn.fraction or 0.6) * power, duration = burn.duration or 3,
                              interval = burn.interval or 0.5, damageKind = burn.damageKind or "fire", tag = "burn" }
    end
    spec.sourceData = sourceData
    self:fire(spec)
  end)
end
