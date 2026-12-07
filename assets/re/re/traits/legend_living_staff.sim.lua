-- Living Staff (staff legendary): the flight model, shared by the weapon script (the
-- authoritative staff, where shots come from) and the draw handler (what every client
-- sees). Both steer the same way toward the same goal, so only state changes and an
-- occasional position sync have to travel. Needs `world`; defines one global table.

reLivingStaff = reLivingStaff or {}
local S = reLivingStaff

local function mag(x, y) return math.sqrt(x * x + y * y) end

-- Idle spot: behind the holder, above the shoulder.
function S.hoverPoint(ownerPos, facing, c)
  local off = c.hoverOffset or { 1.7, 2.3 }
  return { ownerPos[1] - (facing or 1) * off[1], ownerPos[2] + off[2] }
end

-- Where the staff wants to be while it works on a target at tpos: on the line from the
-- target to itself, between minRange and castRange, a little raised, inside the leash.
function S.holdPoint(pos, tpos, ownerPos, c)
  local d = world.distance(pos, tpos)
  local dist = mag(d[1], d[2])
  local dx, dy = 0, 1
  if dist > 0.01 then dx, dy = d[1] / dist, d[2] / dist end
  local rise = c.approachRise or 0.35
  if dy < rise then
    dy = dy + rise
    local m = mag(dx, dy)
    dx, dy = dx / m, dy / m
  end
  local want = math.max(c.minRange or 4.5, math.min(c.castRange or 8, dist))
  local gx, gy = tpos[1] + dx * want, tpos[2] + dy * want
  local o = world.distance({ gx, gy }, ownerPos)
  local od = mag(o[1], o[2])
  local leash = c.leash or 22
  if od > leash then
    gx, gy = ownerPos[1] + o[1] / od * leash, ownerPos[2] + o[2] / od * leash
  end
  return { gx, gy }
end

-- One steering step. s = { pos = {x, y}, vel = {x, y}, rot, blocked }.
function S.step(s, goal, dt, c, maxSpeed)
  if dt <= 0 then return end
  local to = world.distance(goal, s.pos)
  local dist = mag(to[1], to[2])
  local speed = math.min(maxSpeed, dist * (c.arriveGain or 5))
  local wx, wy = 0, 0
  if dist > 0.001 then wx, wy = to[1] / dist * speed, to[2] / dist * speed end

  local ax, ay = wx - s.vel[1], wy - s.vel[2]
  local am = mag(ax, ay)
  local maxStep = (c.acceleration or 85) * dt
  if am > maxStep then ax, ay = ax / am * maxStep, ay / am * maxStep end
  local vx, vy = s.vel[1] + ax, s.vel[2] + ay

  local px, py = s.pos[1], s.pos[2]
  local sp = mag(vx, vy)
  s.blocked = false
  if sp > 0.001 then
    local margin = c.wallMargin or 0.7
    local ux, uy = vx / sp, vy / sp
    local reach = sp * dt + margin
    if world.lineTileCollision(s.pos, { px + ux * reach, py + uy * reach }) then
      -- slide along whichever axis is free
      s.blocked = true
      local sx = vx >= 0 and 1 or -1
      local sy = vy >= 0 and 1 or -1
      local freeX = math.abs(vx) > 0.01 and not world.lineTileCollision(s.pos, { px + sx * (math.abs(vx) * dt + margin), py })
      local freeY = math.abs(vy) > 0.01 and not world.lineTileCollision(s.pos, { px, py + sy * (math.abs(vy) * dt + margin) })
      if freeX and (not freeY or math.abs(vx) >= math.abs(vy)) then
        vy = 0
      elseif freeY then
        vx = 0
      else
        vx, vy = 0, 0
      end
    end
  end
  s.vel[1], s.vel[2] = vx, vy
  s.pos[1], s.pos[2] = px + vx * dt, py + vy * dt
end

-- Rotation of the sprite (0 = upright). Pointing at `aimAt` when given, else leaning
-- into the motion.
function S.turn(s, aimAt, dt, c)
  local want
  if aimAt then
    local d = world.distance(aimAt, s.pos)
    want = math.atan(d[2], d[1]) - math.pi / 2
  else
    local maxLean = c.maxLean or 0.5
    want = math.max(-maxLean, math.min(maxLean, -s.vel[1] * (c.leanPerSpeed or 0.022)))
  end
  local rot = s.rot or 0
  local diff = (want - rot) % (2 * math.pi)
  if diff > math.pi then diff = diff - 2 * math.pi end
  s.rot = rot + diff * math.min(1, dt * (c.turnGain or 9))
end

-- World position of the staff's tip (where it charges and fires).
function S.tip(s, tipOffset)
  local rot = s.rot or 0
  return { s.pos[1] - math.sin(rot) * tipOffset, s.pos[2] + math.cos(rot) * tipOffset }
end
