-- Generic scripted behaviour for re-weapon projectiles (DESIGN 3.5). A projectile opts in
-- with  "scripts" : ["/projectiles/re/reprojectile.lua"], "scriptDelta" : 1  and gets its
-- behaviours from the "reProjectile" config key / spawn parameter:
--   "reProjectile" : { "behaviors" : [ { "type" : "homing", "target" : "aim" }, ... ],
--                      "scripts" : [ "/path/custombehaviors.lua" ] }
-- The spawn pipeline (reProjectiles.fire: spec.behaviors / spec.behaviorScripts) appends to
-- the config's lists. Built-in behaviours and the custom behaviour interface are documented
-- in doc/combat/framework.md ("Projectile behaviours").

require "/scripts/vec2.lua"
require "/scripts/re/util.lua"

reBehaviors = reBehaviors or {}

-- reBehavior("name", { init = function(b) end, update = function(b, dt) end,
--                      hit = function(b, entityId, damageRequest) end,
--                      bounce = function(b) end, destroy = function(b) end })
-- b = { config = <behavior entry>, owner = <entity id>, age = seconds, ... your fields }
function reBehavior(name, def)
  reBehaviors[name] = def
end

local function each(method, a, b)
  local list = self.reBehaviors
  if not list then return end
  for i = 1, #list do
    local inst = list[i]
    local fn = inst.def[method]
    if fn then
      local ok, err = pcall(fn, inst, a, b)
      if not ok then re.logOnce("behavior:" .. inst.config.type .. method .. tostring(err), "projectile behaviour %s.%s failed: %s", inst.config.type, method, tostring(err)) end
    end
  end
end

function init()
  local cfg = config.getParameter("reProjectile", {})
  for _, script in ipairs(cfg.scripts or {}) do
    re.try("behaviour script " .. tostring(script), require, script)
  end
  self.reBehaviors = {}
  local owner = projectile.sourceEntity()
  for _, entry in ipairs(cfg.behaviors or {}) do
    local def = reBehaviors[entry.type]
    if def then
      self.reBehaviors[#self.reBehaviors + 1] = { def = def, config = entry, owner = owner, age = 0 }
    else
      re.logOnce("behaviortype:" .. tostring(entry.type), "unknown projectile behaviour '%s'", tostring(entry.type))
    end
  end
  each("init")
end

function update(dt)
  local list = self.reBehaviors
  if not list then return end
  for i = 1, #list do list[i].age = list[i].age + dt end
  each("update", dt)
end

function hit(entityId, damageRequest) each("hit", entityId, damageRequest) end
function bounce() each("bounce") end
function destroy() each("destroy") end

-- ------------------------------------------------------------------ helpers

local function speedOf(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

-- Turns the velocity toward `target` by at most maxTurn radians, keeping the speed.
local function steerToward(target, maxTurn)
  local vel = mcontroller.velocity()
  local speed = speedOf(vel)
  if speed < 0.01 then return end
  local to = world.distance(target, mcontroller.position())
  local diff = re.angleDiff(re.vangle(vel), re.vangle(to))
  diff = re.clamp(diff, -maxTurn, maxTurn)
  local nv = re.vrotate(vel, diff)
  mcontroller.setVelocity(nv)
end

-- ------------------------------------------------------------------ homing
-- { type = "homing", target = "aim" | "enemy", turnRate = 6 (rad/s), range = 25,
--   delay = 0, duration = nil, stopDistance = 1.5 (aim only) }
-- "aim": turns toward the owner's cursor (world.entityAimPosition(owner)) and stops homing
-- once it gets there. "enemy": turns toward the nearest damageable enemy in line of sight.
reBehavior("homing", {
  init = function(b)
    b.retarget = 0
  end,
  update = function(b, dt)
    local c = b.config
    if b.done or b.age < (c.delay or 0) then return end
    if c.duration and b.age > (c.delay or 0) + c.duration then b.done = true return end
    local target
    if (c.target or "aim") == "aim" then
      if not b.owner or not world.entityExists(b.owner) then return end
      target = world.entityAimPosition(b.owner)
      if not target then return end
      if re.vmag(world.distance(target, mcontroller.position())) < (c.stopDistance or 1.5) then
        b.done = true
        return
      end
    else
      b.retarget = b.retarget - dt
      if b.retarget <= 0 or not b.targetId or not world.entityExists(b.targetId) then
        b.retarget = 0.15
        b.targetId = re.nearestEnemy(b.owner or entity.id(), mcontroller.position(), c.range or 25, { lineOfSight = true })
      end
      if not b.targetId then return end
      target = world.entityPosition(b.targetId)
      if not target then return end
    end
    steerToward(target, (c.turnRate or 6) * dt)
  end
})

-- ------------------------------------------------------------------ decelerate
-- { type = "decelerate", delay = 0, time = 0.6, toSpeed = 0, explode = true, ease = "outQuad" }
-- Slows from the current speed to toSpeed over `time` seconds; with explode the projectile
-- dies when it gets there (its actionOnReap is the explosion).
reBehavior("decelerate", {
  update = function(b, dt)
    local c = b.config
    local t = b.age - (c.delay or 0)
    if t < 0 or b.done then return end
    local vel = mcontroller.velocity()
    if not b.startSpeed then b.startSpeed = speedOf(vel) end
    local k = math.min(1, t / math.max(0.01, c.time or 0.6))
    local ease = re.ease[c.ease or "outQuad"] or re.ease.outQuad
    local speed = re.lerp(ease(k), b.startSpeed, c.toSpeed or 0)
    local cur = speedOf(vel)
    if cur > 0.01 then
      mcontroller.setVelocity({ vel[1] / cur * speed, vel[2] / cur * speed })
    end
    if k >= 1 then
      b.done = true
      if c.explode ~= false then projectile.die() end
    end
  end
})

-- ------------------------------------------------------------------ redirectOnHit
-- { type = "redirectOnHit", range = 20, speed = nil }
-- After hitting an entity (and surviving: needs pierces left) the projectile turns to the
-- nearest enemy it has not hit yet.
reBehavior("redirectOnHit", {
  init = function(b)
    b.hitSet = {}
    b.speed = speedOf(mcontroller.velocity())
  end,
  update = function(b, dt)
    local s = speedOf(mcontroller.velocity())
    if s > 0.5 then b.speed = s end
  end,
  hit = function(b, entityId)
    b.hitSet[entityId] = true
    if projectile.pierceCount() == 0 and projectile.timeToLive() <= 0 then return end
    local pos = mcontroller.position()
    local nextId = re.nearestEnemy(b.owner or entity.id(), pos, b.config.range or 20, { lineOfSight = true, exclude = b.hitSet })
    if not nextId then return end
    local to = re.vnorm(world.distance(world.entityPosition(nextId), pos))
    local speed = b.config.speed or b.speed
    mcontroller.setVelocity({ to[1] * speed, to[2] * speed })
  end
})

-- ------------------------------------------------------------------ maxRange
-- { type = "maxRange", range = 18 }   dies after travelling this many blocks.
reBehavior("maxRange", {
  init = function(b)
    b.travelled = 0
    b.last = mcontroller.position()
  end,
  update = function(b, dt)
    local pos = mcontroller.position()
    b.travelled = b.travelled + re.vmag(world.distance(pos, b.last))
    b.last = pos
    if b.travelled >= (b.config.range or 18) then projectile.die() end
  end
})
