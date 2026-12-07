-- Projectile behaviours of the traits re_homing_mouse / re_homing_enemy ("re_home") and
-- re_seeker ("re_redirect", at the end of the file).
-- Projectile script context (loaded by /projectiles/re/reprojectile.lua through
-- spec.behaviorScripts). Works on any pipeline projectile: it only rotates the velocity,
-- never changes the speed, so decelerating, bouncing, gravity and tick-damage projectiles
-- keep their own motion.
--
-- { type = "re_home", target = "aim" | "enemy",
--   turnRadius = 8,        -- blocks: base turn rate = speed / turnRadius (same curve at any speed)
--   minTurnRate = 1.5, maxTurnRate = 10,   -- rad/s clamp of the turn rate
--   range = 22,            -- enemy: acquisition radius around the projectile
--   closeTurnRate = 14,    -- rad/s cap used only when the target is inside the turning circle
--   delay = 0.03,          -- seconds before it starts turning
--   stopDistance = 1 }     -- aim: stops homing once it gets this close to the cursor
--
-- The turn rate is bounded, so shots curve instead of snapping; close to the target the
-- rate rises to what a pursuit curve needs (still capped by maxTurnRate) so a shot does
-- not orbit a target that sits inside its turning circle.
-- "enemy": nearest damageable enemy in line of sight, re-picked every 0.15 s. Enemies this
-- projectile already hit are skipped unless it deals repeated (tick) damage.

local RETARGET = 0.15

reBehavior("re_home", {
  init = function(b)
    b.retarget = 0
    b.hitSet = {}
    b.opts = { lineOfSight = true, exclude = b.hitSet }
    -- tick-damage projectiles (damageRepeatTimeout) may hit the same enemy again: keep it
    b.repeats = config.getParameter("damageRepeatTimeout") ~= nil
  end,

  hit = function(b, entityId)
    if b.repeats then return end
    b.hitSet[entityId] = true
    if b.targetId == entityId then
      b.targetId = nil
      b.retarget = 0
    end
  end,

  update = function(b, dt)
    local c = b.config
    if b.done or b.age < (c.delay or 0.03) then return end
    local vel = mcontroller.velocity()
    local speed = math.sqrt(vel[1] * vel[1] + vel[2] * vel[2])
    if speed < 0.5 then return end
    local pos = mcontroller.position()

    local target
    if (c.target or "enemy") == "aim" then
      if not b.owner or not world.entityExists(b.owner) then return end
      target = world.entityAimPosition(b.owner)
      if not target then return end
    else
      b.retarget = b.retarget - dt
      if b.retarget <= 0 or not b.targetId or not world.entityExists(b.targetId) then
        b.retarget = RETARGET
        b.targetId = re.nearestEnemy(b.owner or entity.id(), pos, c.range or 22, b.opts)
      end
      if not b.targetId then return end
      target = world.entityPosition(b.targetId)
      if not target then return end
    end

    local to = world.distance(target, pos)
    local dist = math.sqrt(to[1] * to[1] + to[2] * to[2])
    if (c.target or "enemy") == "aim" and dist < (c.stopDistance or 1) then
      b.done = true
      return
    end
    local diff = re.angleDiff(re.vangle(vel), re.vangle(to))
    local adiff = math.abs(diff)
    local maxRate = c.maxTurnRate or 10
    local rate = re.clamp(speed / (c.turnRadius or 8), c.minTurnRate or 1.5, maxRate)
    -- pursuit curvature needed to still reach the target from here
    local need = 2.2 * speed * (adiff > 1.5708 and 1 or math.sin(adiff)) / math.max(dist, 0.5)
    if need > rate then rate = math.min(need, maxRate) end
    -- the target sits inside the turning circle (fast projectile, target close and off to
    -- the side): the bounded turn can never reach it and the shot would orbit. Only then
    -- the turn may tighten up to closeTurnRate.
    if dist < 2 * (speed / maxRate) * (adiff > 1.5708 and 1 or math.sin(adiff)) then rate = math.min(math.max(need, rate), c.closeTurnRate or 14) end
    local turn = rate * dt
    if adiff < turn then turn = adiff end
    if turn < 1e-4 then return end
    mcontroller.setVelocity(re.vrotate(vel, diff < 0 and -turn or turn))
  end
})

-- Projectile behaviour "re_redirect" of the trait re_seeker:
-- { type = "re_redirect", range = 20 }
-- After a hit the projectile survives (it needs pierces left) it points at the closest
-- enemy in line of sight that it has not hit yet and keeps its speed. The hit callback runs
-- inside the engine's damage pass, so it only records the hit; the turn itself is done in
-- the next update, from the position the projectile really is at.
reBehavior("re_redirect", {
  init = function(b)
    b.hitSet = {}
    b.opts = { lineOfSight = true, exclude = b.hitSet }
    b.speed = 0
    b.pending = false
    b.redirects = 0
  end,

  hit = function(b, entityId)
    b.hitSet[entityId] = true
    b.pending = true
  end,

  update = function(b, dt)
    local vel = mcontroller.velocity()
    local speed = math.sqrt(vel[1] * vel[1] + vel[2] * vel[2])
    if not b.pending then
      if speed > 0.5 then b.speed = speed end
      return
    end
    b.pending = false
    -- the final hit stops the projectile (pierces used up): nothing to redirect
    if speed < 0.5 or b.speed < 0.5 then return end
    local pos = mcontroller.position()
    local nextId = re.nearestEnemy(b.owner or entity.id(), pos, b.config.range or 20, b.opts)
    if not nextId then return end
    local tp = world.entityPosition(nextId)
    if not tp then return end
    local to = re.vnorm(world.distance(tp, pos))
    if to[1] == 0 and to[2] == 0 then return end
    mcontroller.setVelocity({ to[1] * b.speed, to[2] * b.speed })
    b.redirects = b.redirects + 1
  end
})
