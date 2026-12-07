-- Ice Field (ice staff secondary): swings the staff; a circular field of ice spreads from
-- where the caster stands and settles at its radius. Enemies inside are slowed by 50% and
-- take 35% more damage from ice attacks (status effect re_icefield, applied by the field
-- projectile's "fieldEffect" behaviour; the vulnerability is the target-side stat
-- reDamageTaken_ice of /scripts/re/damagepipeline.lua). The field itself deals no damage:
-- it is a zone to fight in, not an attack.
--
-- config: energyCost, duration (seconds the field lasts, x secondaryPower),
--         projectile (spec; scale = radius multiplier, x secondaryPower), + staffswing keys

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/staff/staffswing.lua"

local IceField = ReAbility.define("icefield", {})

function IceField:run(atk)
  local c = self.config
  ReStaff.swing(self, function()
    local power = self:stat("secondaryPower")
    local spec = re.copy(c.projectile or { type = "re_icefield" })
    spec.position = mcontroller.position()
    spec.aimVector = {1, 0}
    spec.damage = 0
    spec.scale = (spec.scale or 1) * power
    spec.timeToLive = (c.duration or 6) * power
    self:fire(spec)
  end)
end
