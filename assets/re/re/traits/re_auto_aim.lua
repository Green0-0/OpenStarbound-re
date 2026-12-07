-- Auto Aim: the weapon ignores the cursor. Every tick the `input` hook replaces
-- input.aimPosition (the core derives arm pose, facing, fire origin and aim vector from
-- it) with the position of the nearest damageable enemy in line of sight within
-- config.range blocks. Without a target it aims straight ahead, config.fallbackDistance
-- blocks in the direction the holder last moved (or last had a target), so the weapon
-- never locks the holder's facing. Primary damage +30% is a declarative stat.
-- Weapon script context.
--
-- The target is re-picked every config.retarget seconds; the current target is kept until
-- another enemy is closer than config.switchRatio of its distance (no flicker between two
-- enemies at similar range). The draw handler shows a reticle on the target.
--
-- The aim never snaps: the aim direction (seen from the holder) turns toward the wanted
-- point at most config.turnRate rad/s, easing in over the last config.easeAngle radians
-- (never slower than config.minTurnRate), so the arm swings over to a new target and
-- shots fired mid-swing go where the weapon points.

reTraits.define("re_auto_aim", {
  init = function(self, w)
    local st = self.state
    st.aim = { 0, 0 }
    st.angle = nil              -- current aim direction (radians, from the holder)
    st.dist = self.config.fallbackDistance or 10
    st.timer = 0
    st.targetId = nil
    st.dir = mcontroller.facingDirection()
    if st.dir ~= -1 then st.dir = 1 end
    st.opts = { lineOfSight = true }
    st.sentTarget, st.sentDir = false, nil
    -- tests / sandbox: what the weapon is aiming at (send to the holder)
    message.setHandler("re.autoAim", function()
      return { entity = st.targetId, aimPosition = { st.aim[1], st.aim[2] }, aimAngle = st.angle, direction = st.dir }
    end)
  end,

  valid = function(self, w, id, pos)
    if not id or not world.entityExists(id) or not re.isEnemy(w.ownerId, id) then return nil end
    local tp = world.entityPosition(id)
    if not tp then return nil end
    local d = re.vmag(world.distance(tp, pos))
    if d > (self.config.range or 30) or world.lineTileCollision(pos, tp) then return nil end
    return d
  end,

  pick = function(self, w, pos)
    local st, c = self.state, self.config
    local current = self:valid(w, st.targetId, pos)
    local nearest = re.nearestEnemy(w.ownerId, pos, c.range or 30, st.opts)
    if not current then
      st.targetId = nearest
    elseif nearest and nearest ~= st.targetId then
      local np = world.entityPosition(nearest)
      if np and re.vmag(world.distance(np, pos)) < current * (c.switchRatio or 0.8) then st.targetId = nearest end
    end
  end,

  publish = function(self, w)
    local st, c = self.state, self.config
    local target = st.targetId or false
    if target == st.sentTarget and (target or st.dir == st.sentDir) then return end
    st.sentTarget, st.sentDir = target, st.dir
    if target then
      w:setDrawData(self.id, { entity = target })
    else
      w:setDrawData(self.id, { dir = st.dir, dist = c.fallbackDistance or 10, height = c.aimHeight or 0 })
    end
  end,

  input = function(self, w, input)
    local st, c = self.state, self.config
    local pos = mcontroller.position()
    st.timer = st.timer - w.dt
    if st.timer <= 0 then
      st.timer = c.retarget or 0.1
      self:pick(w, pos)
    end

    local want
    local tp = st.targetId and world.entityExists(st.targetId) and world.entityPosition(st.targetId)
    if tp then
      want = world.distance(tp, pos)
      if want[1] > 0.25 then st.dir = 1 elseif want[1] < -0.25 then st.dir = -1 end
    else
      if st.targetId then
        st.targetId = nil
        st.timer = 0
      end
      local moves = input.moves
      if moves then
        if moves.right and not moves.left then st.dir = 1 elseif moves.left and not moves.right then st.dir = -1 end
      end
      want = { st.dir * (c.fallbackDistance or 10), c.aimHeight or 0 }
    end

    -- turn the aim direction toward `want` at a bounded rate
    local wantAngle = math.atan(want[2], want[1])
    local wantDist = math.max(1.5, math.sqrt(want[1] * want[1] + want[2] * want[2]))
    if not st.angle then
      st.angle, st.dist = wantAngle, wantDist
    else
      local diff = re.angleDiff(st.angle, wantAngle)
      local adiff = math.abs(diff)
      local maxRate = c.turnRate or 4.5
      local rate = math.max(c.minTurnRate or 1.2, maxRate * math.min(1, adiff / (c.easeAngle or 0.6)))
      local turn = math.min(adiff, rate * w.dt)
      st.angle = (st.angle + (diff < 0 and -turn or turn) + math.pi) % (2 * math.pi) - math.pi
      st.dist = st.dist + (wantDist - st.dist) * math.min(1, (c.distanceRate or 10) * w.dt)
      if math.abs(wantDist - st.dist) < 0.02 then st.dist = wantDist end
    end
    st.aim[1] = pos[1] + math.cos(st.angle) * st.dist
    st.aim[2] = pos[2] + math.sin(st.angle) * st.dist
    input.aimPosition = st.aim
    self:publish(w)
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
  end
})
