-- re-combat shared helpers. Loaded into weapon scripts, animation scripts, projectile
-- scripts AND every status controller (through damagepipeline.lua), so it must stay tiny,
-- must not require anything, and must not define any global other than `re`.
-- API reference: doc/combat/framework.md

re = re or {}

-- ------------------------------------------------------------------ config

local combatConfig

-- /re/combat.config, cached per Lua context.
function re.config()
  if not combatConfig then
    local ok, cfg = pcall(root.assetJson, "/re/combat.config")
    combatConfig = ok and cfg or {}
    if not ok then sb.logWarn("[re] cannot read /re/combat.config: %s", cfg) end
  end
  return combatConfig
end

-- ------------------------------------------------------------------ safety

local logged = {}

-- Logs a warning once per distinct key (per Lua context).
function re.logOnce(key, fmt, ...)
  key = tostring(key)
  if logged[key] then return end
  logged[key] = true
  local ok, msg = pcall(string.format, fmt, ...)
  sb.logWarn("[re] %s", ok and msg or tostring(fmt))
end

-- pcall with a once-per-distinct-error log. Returns ok, results...
function re.try(tag, fn, ...)
  local ok, a, b, c = pcall(fn, ...)
  if not ok then
    re.logOnce(tostring(tag) .. ":" .. tostring(a), "%s failed: %s", tostring(tag), tostring(a))
    return false
  end
  return true, a, b, c
end

-- ------------------------------------------------------------------ math

function re.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function re.lerp(t, a, b) return a + (b - a) * t end

function re.approach(v, target, step)
  if v < target then return math.min(v + step, target) end
  return math.max(v - step, target)
end

function re.round(v, decimals)
  local m = 10 ^ (decimals or 0)
  return math.floor(v * m + 0.5) / m
end

re.ease = {
  linear = function(t) return t end,
  inQuad = function(t) return t * t end,
  outQuad = function(t) return 1 - (1 - t) * (1 - t) end,
  inOutQuad = function(t) if t < 0.5 then return 2 * t * t end return 1 - 2 * (1 - t) * (1 - t) end,
  outCubic = function(t) local u = 1 - t return 1 - u * u * u end,
  inCubic = function(t) return t * t * t end,
  outBack = function(t) local u = t - 1 return 1 + 2.70158 * u * u * u + 1.70158 * u * u end
}

-- 2D helpers that do not depend on /scripts/vec2.lua (status contexts may not have it).
function re.vadd(a, b) return {a[1] + b[1], a[2] + b[2]} end
function re.vsub(a, b) return {a[1] - b[1], a[2] - b[2]} end
function re.vmul(a, s) return {a[1] * s, a[2] * s} end
function re.vmag(a) return math.sqrt(a[1] * a[1] + a[2] * a[2]) end
function re.vnorm(a)
  local m = math.sqrt(a[1] * a[1] + a[2] * a[2])
  if m < 1e-6 then return {0, 0} end
  return {a[1] / m, a[2] / m}
end
function re.vrotate(a, angle)
  local c, s = math.cos(angle), math.sin(angle)
  return {a[1] * c - a[2] * s, a[1] * s + a[2] * c}
end
function re.vangle(a) return math.atan(a[2], a[1]) end

-- Shortest signed angle from a to b, in (-pi, pi].
function re.angleDiff(a, b)
  local d = (b - a) % (2 * math.pi)
  if d > math.pi then d = d - 2 * math.pi end
  return d
end

-- ------------------------------------------------------------------ tables

function re.copy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = re.copy(x) end
  return c
end

-- Deep merge: returns a new table, values of `over` win; arrays are replaced, not merged.
function re.merge(base, over)
  local out = re.copy(base or {})
  for k, v in pairs(over or {}) do
    if type(v) == "table" and type(out[k]) == "table" and #v == 0 and #out[k] == 0 then
      out[k] = re.merge(out[k], v)
    else
      out[k] = re.copy(v)
    end
  end
  return out
end

function re.contains(list, value)
  if not list then return false end
  for i = 1, #list do
    if list[i] == value then return true end
  end
  return false
end

function re.append(list, more)
  if more then
    for i = 1, #more do list[#list + 1] = more[i] end
  end
  return list
end

-- ------------------------------------------------------------------ entities

local targetTypes = { monster = "creature", npc = "npc", player = "player" }

-- "creature" | "npc" | "player" | "other"
function re.targetType(entityId)
  local ok, t = pcall(world.entityType, entityId)
  return ok and targetTypes[t] or "other"
end

function re.isEnemy(sourceId, targetId)
  if not targetId or targetId == sourceId then return false end
  if not world.entityExists(targetId) then return false end
  local ok, can = pcall(world.entityCanDamage, sourceId, targetId)
  return ok and can == true
end

local enemyQuery = { includedTypes = {"monster", "npc", "player"}, order = "nearest" }

-- Damageable enemies of sourceId around position, nearest first.
-- opts: lineOfSight (bool, from position), exclude (entity id or set {id=true}), max (int)
function re.findEnemies(sourceId, position, radius, opts)
  opts = opts or {}
  local out = {}
  local ok, ids = pcall(world.entityQuery, position, radius, enemyQuery)
  if not ok or not ids then return out end
  local exclude = opts.exclude
  for i = 1, #ids do
    local id = ids[i]
    local skip = (type(exclude) == "table" and exclude[id]) or exclude == id
    if not skip and re.isEnemy(sourceId, id) then
      local pos = world.entityPosition(id)
      if pos and (not opts.lineOfSight or not world.lineTileCollision(position, pos)) then
        out[#out + 1] = id
        if opts.max and #out >= opts.max then break end
      end
    end
  end
  return out
end

function re.nearestEnemy(sourceId, position, radius, opts)
  opts = opts or {}
  local old = opts.max
  opts.max = 1
  local list = re.findEnemies(sourceId, position, radius, opts)
  opts.max = old
  return list[1]
end
