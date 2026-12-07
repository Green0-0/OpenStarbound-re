-- Geometry of the Flying Weapon trait, shared by the weapon script (where shots come
-- from) and the draw handler (where the weapon is drawn) so both agree.
--
-- The weapon lives on the ray from the holder's anchor toward the aim point, `r` blocks
-- out. reFly.limits returns how far it may go:
--   limit     = min(maxDistance, distance to the aim point - stopShort), cut by terrain:
--               the firing point is always BEFORE the aim point and never behind a wall
--   wallLimit = the terrain cut alone (the drawn weapon may lag behind the cursor but
--               must never be drawn inside a wall)
-- Any point of the ray up to `limit` has a clear line to the holder, so the weapon can
-- not get through or around terrain.

reFly = reFly or {}

-- anchor, aim: world positions. Returns dirX, dirY, limit, wallLimit, aimDistance.
-- lastDirX/Y are used when the aim point sits on the anchor.
function reFly.limits(c, anchor, aim, lastDirX, lastDirY)
  local to = world.distance(aim, anchor)
  local dist = math.sqrt(to[1] * to[1] + to[2] * to[2])
  local dx, dy = lastDirX or 1, lastDirY or 0
  if dist > 0.05 then dx, dy = to[1] / dist, to[2] / dist end
  local maxDistance = c.maxDistance or 7
  local limit = math.min(maxDistance, dist - (c.stopShort or 1))
  if limit < 0 then limit = 0 end
  local wallLimit = maxDistance
  local margin = c.wallMargin or 0.75
  local reach = maxDistance + margin
  local hit = world.lineTileCollisionPoint(anchor, { anchor[1] + dx * reach, anchor[2] + dy * reach })
  if hit and hit[1] then
    local h = world.distance(hit[1], anchor)
    wallLimit = math.sqrt(h[1] * h[1] + h[2] * h[2]) - margin
    if wallLimit < 0 then wallLimit = 0 end
  end
  if limit > wallLimit then limit = wallLimit end
  return dx, dy, limit, wallLimit, dist
end

-- Eased step of the distance `r` toward `target` (exponential ease with a minimum speed).
function reFly.approach(r, target, rate, minSpeed, dt)
  local diff = target - r
  if diff == 0 then return r end
  local step = math.abs(diff) * (1 - math.exp(-rate * dt))
  local minStep = minSpeed * dt
  if step < minStep then step = minStep end
  if step >= math.abs(diff) then return target end
  return r + (diff > 0 and step or -step)
end
