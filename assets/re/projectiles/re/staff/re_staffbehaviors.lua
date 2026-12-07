-- Reusable projectile behaviours written for the test staves (framework.md 11.2). Load with
--   "reProjectile" : { "scripts" : [ "/projectiles/re/staff/re_staffbehaviors.lua" ], "behaviors" : [ ... ] }
-- or spec.behaviorScripts / spec.behaviors. Nothing in here is staff specific.
--
--   grow         scale eases from `from` to `to` (sprite, damage poly and collision poly grow together)
--   fieldEffect  keeps a status effect on every enemy inside a circle (scaled with the projectile)
--   anchor       pins the projectile to where it spawned (zero speed projectiles that traits may push)

require "/scripts/re/util.lua"

-- ------------------------------------------------------------------ grow
-- { type = "grow", from = 0.4, to = 1.3, time = 0.5, delay = 0, ease = "outQuad" }
-- Multiplies the scale the projectile was spawned with (size stat, parent scale), so
-- "Weapon / Projectile Size" traits still apply. `time` may be "life": the projectile's own
-- time to live (so lifetime traits stretch the growth with the flight).
reBehavior("grow", {
  init = function(b)
    local c = b.config
    b.base = projectile.scale()
    b.from, b.to = c.from or 0.1, c.to or 1
    b.time = c.time or 0.4
    if b.time == "life" then b.time = math.max(0.02, projectile.timeToLive() - (c.delay or 0)) end
    b.ease = re.ease[c.ease or "outQuad"] or re.ease.outQuad
    projectile.setScale(b.base * b.from)
  end,
  update = function(b, dt)
    if b.done then return end
    local t = b.age - (b.config.delay or 0)
    if t < 0 then return end
    local k = math.min(1, t / math.max(0.01, b.time))
    projectile.setScale(b.base * re.lerp(b.ease(k), b.from, b.to))
    if k >= 1 then b.done = true end
  end
})

-- ------------------------------------------------------------------ fieldEffect
-- { type = "fieldEffect", effect = "re_icefield" | {names}, radius = 7, interval = 0.2,
--   duration = 0.5, lineOfSight = false, delay = 0 }
-- Every `interval` seconds each entity the owner can damage within radius * scale blocks of
-- the projectile gets the status effect(s) for `duration` seconds (through the vanilla
-- "applyStatusEffect" entity message every primary status script answers), so the effect
-- ends `duration` after an entity leaves or the field is gone. Use a duration > interval.
reBehavior("fieldEffect", {
  init = function(b)
    b.timer = b.config.delay or 0
    local effects = b.config.effect
    if type(effects) ~= "table" then effects = { effects } end
    b.effects = effects
  end,
  update = function(b, dt)
    b.timer = b.timer - dt
    if b.timer > 0 then return end
    local c = b.config
    b.timer = c.interval or 0.2
    local source = b.owner or entity.id()
    local pos = mcontroller.position()
    local radius = (c.radius or 5) * projectile.scale()
    local ids = re.findEnemies(source, pos, radius, { lineOfSight = c.lineOfSight == true })
    for i = 1, #ids do
      for j = 1, #b.effects do
        world.sendEntityMessage(ids[i], "applyStatusEffect", b.effects[j], c.duration or 0.5, source)
      end
    end
  end
})

-- ------------------------------------------------------------------ anchor
-- { type = "anchor" }   The projectile never leaves its spawn point (fields, eruptions):
-- speed traits or homing cannot drag a zone away from where it was placed.
reBehavior("anchor", {
  init = function(b)
    b.position = mcontroller.position()
    mcontroller.setVelocity({0, 0})
  end,
  update = function(b, dt)
    mcontroller.setPosition(b.position)
    mcontroller.setVelocity({0, 0})
  end
})
