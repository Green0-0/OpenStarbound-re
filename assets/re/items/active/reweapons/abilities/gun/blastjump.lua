-- Blast Jump (shotgun "secondary"): spends energy (no ammo) on a point-blank blast. The
-- recoil launches the holder OPPOSITE to the aim direction (aim down = rocket jump, aim
-- forward = backwards escape, usable in the air), enemies inside the short cone take
-- damage and are thrown along the aim. Mobility first: the blast is weak for its cost.
--
-- Movement model (doc/combat/movement.md): the launch sets the velocity once; speeds above
-- run speed are not braked in the air, so the player keeps the momentum until landing or
-- steering against it. On the ground a forward blast would be eaten by friction, so a
-- grounded launch always gets at least `minLift` upward speed.
--
-- config: energyCost, baseDamage (flat), range (blocks), halfAngle (radians), knockback,
--         launchSpeed, minLift, activeTime (seconds the cone hits), recover, muzzle,
--         stances { fire, cooldown }
-- Animation (optional): emitters "blast" (cone of sparks, matches range), "blastSmoke",
-- sound "blast".

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/gun/gunkit.lua"

local Blast = ReAbility.define("blastjump", {})

function Blast:update(dt)
  reGun.tick(self.weapon)
end

function Blast:attackInfo()
  return { cycleTime = (self.config.activeTime or 0.05) + (self.config.recover or 0.2), hitSlots = 1 }
end

-- The cone as a polygon relative to the holder's CURRENT position (the holder is already
-- flying away from the blast origin).
function Blast:conePoly(origin, angle)
  local c = self.config
  local range = (c.range or 5) * self:stat("secondaryPower")
  local half = c.halfAngle or 0.42
  local pos = mcontroller.position()
  local ox, oy = origin[1] - pos[1], origin[2] - pos[2]
  local poly = self.poly or {}
  self.poly = poly
  poly[1] = { ox, oy }
  for i = 0, 4 do
    local a = angle - half + half * 2 * i / 4
    -- flat-ish front: the outer points are a little shorter than the centre one
    local r = range * (0.86 + 0.14 * (1 - math.abs(i - 2) / 2))
    poly[i + 2] = { ox + math.cos(a) * r, oy + math.sin(a) * r }
  end
  return poly
end

function Blast:run(atk)
  local w = self.weapon
  local c = self.config
  local o = w:fireOrigin()
  local aim = { o.aimVector[1], o.aimVector[2] }
  local angle = math.atan(aim[2], aim[1])
  -- a muzzle buried in a wall still pushes: the blast starts at the holder instead
  local origin = o.blocked and { o.ownerPosition[1], o.ownerPosition[2] } or { o.position[1], o.position[2] }

  reGun.muzzleFlash(self, c.muzzle or { sound = "blast", emitter = "blast", lightTime = 0.1 })
  self:burstParticles("blastSmoke")
  reGun.recoil(self, 0)

  -- launch on the press tick
  local speed = c.launchSpeed or 46
  local vx, vy = -aim[1] * speed, -aim[2] * speed
  if mcontroller.onGround() then vy = math.max(vy, c.minLift or 9) end
  mcontroller.setVelocity({ vx, vy })
  w:setAirFreeze(false)

  local opts = {
    damage = self:flatDamage(c.baseDamage or 9),
    knockback = { aim[1] * (c.knockback or 45), aim[2] * (c.knockback or 45) },
    kind = c.damageKind or "shotgunbullet",
    ownerSpace = true,
    scale = false,
    -- no ray check: it is cast from the holder, who is already flying away from the muzzle,
    -- and a ray from the launched holder to a short enemy at point blank grazes the ground.
    -- The cone starts at the muzzle (or at the holder when the muzzle is in a wall).
    rayCheck = false
  }
  self:waitReal(c.activeTime or 0.05, function()
    self:melee(self:conePoly(origin, angle), opts)
  end)

  self:setCancelable(true)
  self:waitReal(c.recover or 0.2)
end
