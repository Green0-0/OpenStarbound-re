-- "Attacking dummy" of the arsenal sandbox (server side): hits whoever stands in front of it
-- on a fixed cadence, with a telegraph, so charge interruption, counter / parry timing and
-- damage-taken traits can be tested against a perfectly regular attacker.
--
-- Cycle: wait (interval - telegraph) -> telegraph (eye turns yellow, beep) -> attack.
--   mode "shot": a real projectile (can be dodged, blocked by walls, negated by a counter)
--   mode "zone": an instant melee-like damage area in front of the turret
-- Only runs while a player is within activeRadius.
--
-- Settings live in storage.settings (defaults: object config turretDefaults):
--   { enabled, interval, telegraph, damage, mode, knockback }
-- Messages (from /debugscenarios/arsenal/ui/turret.lua via pane.sourceEntity()):
--   sandboxTurretGet()            -> { settings, ranges, phase, timeToAttack, attacks }
--   sandboxTurretSet(patch)       -> same; values are clamped to the configured ranges

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function init()
  self.defaults = config.getParameter("turretDefaults", {})
  self.ranges = {
    interval = config.getParameter("intervalRange", { 0.3, 10 }),
    telegraph = config.getParameter("telegraphRange", { 0.1, 3 }),
    damage = config.getParameter("damageRange", { 0, 200 })
  }
  self.zone = config.getParameter("zoneSize", { 9, 3 })
  self.projectile = config.getParameter("shotProjectile", "standardbullet")
  self.shotSpeed = config.getParameter("shotSpeed", 40)
  self.activeRadius = config.getParameter("activeRadius", 45)

  storage.settings = sanitize(storage.settings or {})
  self.timer = storage.settings.interval
  self.phase = "idle"
  self.zoneTicks = 0
  self.attacks = 0
  self.playerCheck = 0
  self.playerNear = false

  message.setHandler("sandboxTurretGet", function() return describe() end)
  message.setHandler("sandboxTurretSet", function(_, _, patch)
    if type(patch) == "table" then
      local s = storage.settings
      for k, v in pairs(patch) do s[k] = v end
      storage.settings = sanitize(s)
      self.timer = math.min(self.timer, storage.settings.interval)
      if not storage.settings.enabled then setPhase("idle") end
    end
    return describe()
  end)
  object.setInteractive(true)
  animator.setAnimationState("turret", "idle")
end

function sanitize(s)
  local d = self.defaults
  local out = {}
  out.enabled = s.enabled
  if out.enabled == nil then out.enabled = d.enabled ~= false end
  out.enabled = out.enabled == true
  out.interval = clamp(tonumber(s.interval) or tonumber(d.interval) or 2, self.ranges.interval[1], self.ranges.interval[2])
  out.telegraph = clamp(tonumber(s.telegraph) or tonumber(d.telegraph) or 0.6, self.ranges.telegraph[1], self.ranges.telegraph[2])
  out.telegraph = math.min(out.telegraph, out.interval)
  out.damage = clamp(tonumber(s.damage) or tonumber(d.damage) or 5, self.ranges.damage[1], self.ranges.damage[2])
  out.knockback = clamp(tonumber(s.knockback) or tonumber(d.knockback) or 0, 0, 100)
  out.mode = (s.mode == "zone" or s.mode == "shot") and s.mode or (d.mode == "zone" and "zone" or "shot")
  return out
end

function describe()
  return {
    settings = storage.settings, ranges = self.ranges, phase = self.phase,
    timeToAttack = storage.settings.enabled and self.timer or nil, attacks = self.attacks,
    active = self.playerNear
  }
end

function setPhase(phase)
  if self.phase == phase then return end
  self.phase = phase
  if phase == "warn" then
    animator.setAnimationState("turret", "warn")
    pcall(animator.playSound, "warn")
  elseif phase == "idle" then
    animator.setAnimationState("turret", "idle")
  end
end

-- muzzle: the turret occupies 2x3 tiles and looks along its direction
local function muzzle()
  local p = object.position()
  local dir = object.direction()
  return { p[1] + (dir > 0 and 2.1 or -0.1), p[2] + 2.0 }, dir
end

function attack()
  local s = storage.settings
  local pos, dir = muzzle()
  self.attacks = self.attacks + 1
  animator.setAnimationState("turret", "fire", true)
  if s.mode == "zone" then
    pcall(animator.playSound, "zone")
    local w, h = self.zone[1], self.zone[2]
    local x0, x1 = 0, w
    -- object damage polys are relative to the object position
    local ox = dir > 0 and 2 or -w
    object.setDamageSources({ {
      poly = { { ox + x0, 0 }, { ox + x1, 0 }, { ox + x1, h }, { ox + x0, h } },
      damage = s.damage,
      damageType = s.damage > 0 and "Damage" or "Knockback",
      damageSourceKind = "hammer",
      sourceEntityId = entity.id(),
      team = { type = "enemy", team = 2 },
      knockback = { dir * s.knockback, s.knockback * 0.4 },
      damageRepeatTimeout = 0.25
    } })
    self.zoneTicks = 6
  else
    pcall(animator.playSound, "fire")
    pcall(world.spawnProjectile, self.projectile, pos, entity.id(), { dir, 0 }, false, {
      power = s.damage,
      speed = self.shotSpeed,
      knockback = s.knockback,
      damageTeam = { type = "enemy", team = 2 }
    })
  end
end

function update(dt)
  if self.zoneTicks > 0 then
    self.zoneTicks = self.zoneTicks - 1
    if self.zoneTicks == 0 then object.setDamageSources() end
  end

  self.playerCheck = self.playerCheck - dt
  if self.playerCheck <= 0 then
    self.playerCheck = 0.5
    local found = world.entityQuery(object.position(), self.activeRadius, { includedTypes = { "player" } }) or {}
    self.playerNear = #found > 0
  end

  local s = storage.settings
  if not s.enabled or not self.playerNear then
    setPhase("idle")
    self.timer = s.interval
    return
  end

  self.timer = self.timer - dt
  if self.timer <= 0 then
    attack()
    self.phase = "idle"
    self.timer = self.timer + s.interval
    if self.timer <= 0 then self.timer = s.interval end
  elseif self.timer <= s.telegraph then
    setPhase("warn")
  end
end
