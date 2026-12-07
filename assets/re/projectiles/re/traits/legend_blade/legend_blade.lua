-- Behaviours of the launched orbiting blade (trait legend_orbiting_blades), loaded by
-- /projectiles/re/reprojectile.lua on the projectile's master.
--
-- Parameter "reBlade" (set by /re/traits/legend_orbiting_blades.lua):
--   target = {x, y}       point to fly to
--   targetId              optional entity: the point follows it while it stays near `target`
--   trackRadius           how far the entity may drift from the launch point and still be followed
--   spin                  rad/s while flying (sign = turning direction)
--   angle                 start rotation
--   swing = { type, time, turns, damageKind, knockback }   the swing spawned on arrival

local function mag(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

-- ------------------------------------------------------------------ flight
reBehavior("legendBladeFlight", {
  init = function(b)
    local p = config.getParameter("reBlade", {})
    b.p = p
    b.target = p.target or mcontroller.position()
    b.origin = b.target
    b.angle = p.angle or 0
    b.spin = p.spin or -26
    b.speed = mag(mcontroller.velocity())
    if b.speed < 1 then b.speed = config.getParameter("speed", 70) end
    mcontroller.setRotation(b.angle)
  end,

  update = function(b, dt)
    b.angle = b.angle + b.spin * dt
    mcontroller.setRotation(b.angle)
    if b.arrived then return end

    -- follow the enemy while it stays close to where it was when the blade left
    local id = b.p.targetId
    if id and world.entityExists(id) then
      local tp = world.entityPosition(id)
      if tp and mag(world.distance(tp, b.origin)) <= (b.p.trackRadius or 6) then b.target = tp end
    end

    local pos = mcontroller.position()
    local to = world.distance(b.target, pos)
    local d = mag(to)
    if d <= b.speed * dt + 0.3 then
      b.arrived = true
      local swing = b.p.swing or {}
      -- the last step must not cross terrain either
      local at = b.target
      if world.lineTileCollision(pos, at) then at = pos end
      world.spawnProjectile(swing.type or "re_legendbladeswing", at, projectile.sourceEntity(), {1, 0}, false, {
        power = projectile.power(),
        powerMultiplier = projectile.powerMultiplier(),
        damageSourceData = projectile.sourceData(),
        scale = projectile.scale(),
        processing = config.getParameter("processing"),
        damageKind = swing.damageKind,
        knockback = swing.knockback,
        timeToLive = swing.time,
        speed = 0,
        reBlade = { angle = b.angle, spin = b.spin, time = swing.time, turns = swing.turns }
      })
      projectile.die()
      return
    end
    mcontroller.setVelocity({ to[1] / d * b.speed, to[2] / d * b.speed })
  end
})

-- ------------------------------------------------------------------ swing
-- One eased full turn (turns * 2 pi) over `time`, continuing in the flight's direction.
reBehavior("legendBladeSwing", {
  init = function(b)
    local p = config.getParameter("reBlade", {})
    b.start = p.angle or 0
    b.dir = (p.spin or -1) < 0 and -1 or 1
    b.time = math.max(0.05, p.time or 0.3)
    b.turns = p.turns or 1
    mcontroller.setVelocity({0, 0})
    mcontroller.setRotation(b.start)
  end,

  update = function(b, dt)
    local k = math.min(1, b.age / b.time)
    local eased = 1 - (1 - k) * (1 - k)
    mcontroller.setRotation(b.start + b.dir * eased * b.turns * 2 * math.pi)
  end
})
