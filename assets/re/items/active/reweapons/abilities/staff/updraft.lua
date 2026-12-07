-- Updraft (wind staff secondary): slams the staff down; a column of wind erupts under the
-- caster. It launches the caster upward (works in the air too) and throws every enemy in
-- the column up and away with a small hit. A reposition, not an attack: the wind staff casts a
-- slow zone (Hurricane) and has to hold still to charge, so Updraft gets it out of a
-- corner and above the fight, and it gives the air charge back: jump or updraft, hang in
-- the air while charging (once per airtime, by the core) and drop a Hurricane from above.
--
-- config: energyCost, baseDamage (flat, level 1), launchSpeed (blocks/s; height = v^2 / 240
--         for the player; x sqrt(secondaryPower) so the HEIGHT scales with the stat),
--         refreshAirCharge (true), gustOffset ({x, y} from the caster to the base of the
--         column), projectile (spec), castSound, stances { swing, recover }

require "/items/active/reweapons/reability.lua"

local Updraft = ReAbility.define("updraft", {})

function Updraft:run(atk)
  local w, c = self.weapon, self.config
  local power = self:stat("secondaryPower")

  local swing = self:setStance("swing", 0.04) or {}
  self:playSound(c.castSound or "swing")

  local pos = mcontroller.position()
  local offset = c.gustOffset or {0, -2}
  local spec = re.copy(c.projectile or { type = "re_updraft" })
  spec.position = { pos[1] + offset[1], pos[2] + offset[2] }
  spec.aimVector = {0, 1}
  spec.damage = self:flatDamage(c.baseDamage or 4)
  self:fire(spec)

  mcontroller.setYVelocity((c.launchSpeed or 50) * math.sqrt(math.max(0, power)))
  -- the launch is a fresh airtime as far as the air charge is concerned
  if c.refreshAirCharge ~= false then w.airChargeUsed = false end

  self:waitReal(swing.duration or 0.12)
  local recover = self:setStance("recover", 0.12) or {}
  self:setCancelable(true)                      -- start charging on the way up
  self:waitReal(recover.duration or 0.15)
end
