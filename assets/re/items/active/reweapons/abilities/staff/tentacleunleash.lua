-- Tentacle Unleash (tentacle staff secondary): swings the staff; a giant tentacle erupts
-- from the ground at the target area and stabs upward: one strong initial hit, then it
-- thrashes for 3 s dealing tick damage and knocking enemies up and away.
--
-- Target area: the aim position, limited to `range` blocks from the caster and not through
-- walls, then snapped down to the ground (at most `maxDrop` blocks below). No ground there =
-- the ability does not start and nothing is spent (deny sound).
--
-- config: energyCost, range (14), maxDrop (10),
--         stabDamage / tickDamage (flat, level 1), stabDelay (seconds after the eruption starts),
--         duration (seconds of tick damage, x secondaryPower; the projectile adds its
--         wind-up / wind-down frames), tentacle / stab (projectile specs), + staffswing keys

require "/scripts/vec2.lua"
require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/staff/staffswing.lua"

local Tentacle = ReAbility.define("tentacleunleash", {})

-- Ground point for the tentacle, or nil.
function Tentacle:findTarget()
  local w, c = self.weapon, self.config
  local origin = mcontroller.position()
  local delta = world.distance(w.input.aimPosition, origin)
  local dist = vec2.mag(delta)
  local range = c.range or 14
  if dist > range then delta = vec2.mul(delta, range / dist) dist = range end
  local target = vec2.add(origin, delta)

  -- not through walls: stop half a block in front of the first tile on the way
  if dist > 0.01 then
    local hit = world.lineTileCollisionPoint(origin, target)
    if hit then
      local reach = math.max(0, vec2.mag(world.distance(hit[1], origin)) - 0.5)
      target = vec2.add(origin, vec2.mul(delta, reach / dist))
    end
  end

  -- snap to the ground below
  local ground = world.lineTileCollisionPoint(target, { target[1], target[2] - (c.maxDrop or 10) })
  if not ground then return nil end
  return { target[1], ground[1][2] }
end

function Tentacle:canStart()
  self.target = self:findTarget()
  if not self.target then
    local w = self.weapon
    if (self.denyTime or -1) < w.time - 0.3 then
      self.denyTime = w.time
      self:playSound("deny")
    end
    return false
  end
  return true
end

function Tentacle:run(atk)
  local c = self.config
  local target = self.target or self:findTarget() or mcontroller.position()
  self.target = nil
  ReStaff.swing(self, function()
    local power = self:stat("secondaryPower")

    local tentacle = re.copy(c.tentacle or { type = "re_tentacle" })
    local cfg = reProjectiles.config(tentacle.type)
    local frameTime = (cfg.animationCycle or 0.4) / (cfg.frameNumber or 8)
    local windup = frameTime * (cfg.windupFrames or 0)
    tentacle.position = target
    tentacle.aimVector = {0, 1}
    tentacle.damage = self:flatDamage(c.tickDamage or 3)
    tentacle.timeToLive = windup + (c.duration or 3) * power + frameTime * (cfg.winddownFrames or 0)
    self:fire(tentacle)

    local stab = re.copy(c.stab or { type = "re_tentaclestab" })
    stab.position = { target[1], target[2] }
    stab.aimVector = {0, 1}
    stab.damage = self:flatDamage(c.stabDamage or 12)
    stab.delay = c.stabDelay or 0.1
    self:fire(stab)
  end)
end
