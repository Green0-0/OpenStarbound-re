-- Nova (reference "secondary" for staves): spends energy on a ring of bolts around the
-- caster. Trivial on purpose: it only proves secondary cost handling and flat damage.
--
-- config: energyCost, baseDamage (flat, per projectile), projectile (spec; count = ring size),
--         castSound, stances : { cast, recover }

require "/items/active/reweapons/reability.lua"

local Nova = ReAbility.define("nova", {})

function Nova:run(atk)
  local w = self.weapon
  local c = self.config
  local cast = self:setStance("cast", 0.05) or {}
  self:playSound(c.castSound or "cast")

  local spec = re.copy(c.projectile or {})
  local count = spec.count or 8
  spec.count = count
  spec.spread = 2 * math.pi * (count - 1) / count      -- full ring
  spec.position = mcontroller.position()
  spec.aimVector = {1, 0}
  spec.damage = self:flatDamage(c.baseDamage or 6)
  self:fire(spec)

  self:waitReal(cast.duration or 0.25, function() w:lockMovement() end)
  local recover = self:setStance("recover", 0.1) or {}
  self:setCancelable(true)
  self:waitReal(recover.duration or 0.15)
end
