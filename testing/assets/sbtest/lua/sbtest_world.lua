-- sbtest server-side world helpers (t.world.*). Contract: testing/DESIGN.md
-- and testing/docs/sim.md ("t.world API").
--
-- Every function takes and returns plain JSON-able data (numbers, strings,
-- tables, entity ids), never functions, so a host can forward calls by name
-- (the client tier forwards t.world.<name>(...) to the in-process server).
--
-- Requires a server world script context (`world`, `root`, `sb`) plus the
-- host `testing` table. Functions marked [host] need host callbacks; the sim
-- host (sbtest_tool sim) implements all of them.

sbtestWorld = sbtestWorld or {}
local W = sbtestWorld

local function host(name)
  local f = testing and testing[name]
  if not f then error("sbtestWorld: host does not provide testing." .. name, 3) end
  return f
end

local function vec(v)
  if type(v) ~= "table" then error("expected position {x, y}, got " .. tostring(v), 3) end
  return {v[1] or v.x, v[2] or v.y}
end

local seedCounter = 0
local function nextSeed()
  seedCounter = seedCounter + 1
  local base = 1234
  if testing and testing.config then
    local ok, c = pcall(testing.config)
    if ok and c and c.seed then base = c.seed end
  end
  return (base * 7919 + seedCounter * 104729) % 2147483647
end

-- Tell the host to keep the area around a scenario spawned entity simulated.
local function track(id)
  if id and testing and testing.trackEntity then pcall(testing.trackEntity, id) end
  return id
end

local function copy(t)
  local r = {}
  if type(t) == "table" then for k, v in pairs(t) do r[k] = v end end
  return r
end

-- World info -------------------------------------------------------------

-- {type, size={w,h}, spawnPoint={x,y}, floor?, buildSeconds, seed, timeOfDay,
--  dayLength, gravity, threatLevel, ticks, playerId?, worldParameters?} [host]
function W.info() return host("worldInfo")() end

-- Default spawn position (arena: center, 2.5 tiles above the floor). [host]
function W.spawnPoint() return host("worldInfo")().spawnPoint end

-- Arena floor height (first empty row), nil for non arena worlds. [host]
function W.floor() return host("worldInfo")().floor end

function W.entityCount() return host("entityCount")() end

-- Spawning ---------------------------------------------------------------

-- params: any monster parameters, plus level (default 1), seed (default
-- derived from run seed), aggressive (default true). Returns id or nil.
function W.spawnMonster(monsterType, pos, params)
  params = copy(params)
  if params.seed == nil then params.seed = nextSeed() end
  if params.aggressive == nil then params.aggressive = true end
  return track(world.spawnMonster(monsterType, vec(pos), params))
end

-- Returns npc id or nil.
function W.spawnNpc(species, npcType, pos, level, params, seed)
  return track(world.spawnNpc(vec(pos), species, npcType, level or 1, seed or nextSeed(), params or jobject()))
end

-- dir: {x, y} direction (normalized by the engine); sourceId optional.
-- Without a sourceId the engine gives projectiles a null damage team (they hit
-- nothing), so params.damageTeam defaults to {type="indiscriminate"} then.
function W.spawnProjectile(projectileType, pos, dir, params, sourceId, trackSource)
  params = copy(params)
  if sourceId == nil and params.damageTeam == nil then params.damageTeam = {type = "indiscriminate", team = 0} end
  if next(params) == nil then params = jobject() end
  return track(world.spawnProjectile(projectileType, vec(pos), sourceId, dir and vec(dir) or {1, 0}, trackSource or false, params))
end

function W.spawnItem(name, pos, count, params)
  return track(world.spawnItem(name, vec(pos), count or 1, params or jobject()))
end

function W.spawnVehicle(name, pos, params)
  return track(world.spawnVehicle(name, vec(pos), params or jobject()))
end

function W.spawnStagehand(stagehandType, pos, params)
  return track(world.spawnStagehand(vec(pos), stagehandType, params or jobject()))
end

-- dir: 1 / -1 (default 1). Returns bool.
function W.placeObject(name, pos, dir, params)
  return world.placeObject(name, vec(pos), dir or 1, params or jobject())
end

-- Places a dungeon with its anchor at pos. Returns bool. [host]
function W.placeDungeon(name, pos, force)
  return host("placeDungeon")(name, vec(pos), force ~= false)
end

-- Tiles / liquids --------------------------------------------------------

-- layer: "foreground" | "background"; material: name or nil/"empty" to clear. [host]
function W.setTile(pos, layer, material)
  return host("setTile")(vec(pos), layer or "foreground", material or "empty")
end

-- rect: {x1, y1, x2, y2} (max exclusive). Returns number of tiles set. [host]
function W.fillRect(rect, layer, material)
  return host("fillRect")(rect, layer or "foreground", material or "empty")
end

function W.clearRect(rect, layer)
  if layer then return host("fillRect")(rect, layer, "empty") end
  return host("fillRect")(rect, "foreground", "empty") + host("fillRect")(rect, "background", "empty")
end

function W.material(pos, layer) return world.material(vec(pos), layer or "foreground") end

-- liquid: name ("water", "lava", ...) or nil to clear; level default 1. [host]
function W.setLiquid(pos, liquid, level) return host("setLiquid")(vec(pos), liquid or "", level or 1) end

function W.fillLiquid(rect, liquid, level)
  local n = 0
  for x = rect[1], rect[3] - 1 do
    for y = rect[2], rect[4] - 1 do
      host("setLiquid")({x, y}, liquid or "", level or 1)
      n = n + 1
    end
  end
  return n
end

-- {liquidName, level} or nil
function W.liquidAt(pos)
  local l = world.liquidAt(vec(pos))
  if not l then return nil end
  local name = l[1]
  if type(name) == "number" then name = root.liquidName(name) end
  return {name, l[2]}
end

-- Total liquid level in a rect (sum of per tile levels).
function W.liquidAmount(rect, liquid)
  local total = 0
  for x = rect[1], rect[3] - 1 do
    for y = rect[2], rect[4] - 1 do
      local l = W.liquidAt({x + 0.5, y + 0.5})
      if l and (not liquid or l[1] == liquid) then total = total + l[2] end
    end
  end
  return total
end

-- Environment ------------------------------------------------------------

function W.setTimeOfDay(fraction) host("setTimeOfDay")(fraction) end
function W.timeOfDay() return world.timeOfDay() end
function W.setGravity(g) host("setGravity")(g) end
-- Force a weather type in every weather domain; nil/"clear" = no weather. [host]
function W.setWeather(name) host("setWeather")(name or "clear") end
function W.gravity(pos) return world.gravity(vec(pos)) end

-- Keep a region loaded/simulated even with no entities in it. [host]
function W.keepAlive(rect) host("keepAlive")(rect) end

-- Entities ----------------------------------------------------------------

function W.exists(id) return id ~= nil and world.entityExists(id) end

-- {current, max} or nil
function W.health(id)
  local h = world.entityHealth(id)
  if not h then return nil end
  return {h[1], h[2]}
end

function W.position(id) return world.entityPosition(id) end
function W.velocity(id) return world.entityVelocity(id) end
function W.entityType(id) return world.entityType(id) end
function W.typeName(id) return world.entityTypeName(id) end

-- Real damage through the target's damage pipeline (status controller
-- scripts, armor). damageType default "IgnoresDef" so the exact amount is
-- applied; use "Damage" to go through defense. kind = damage source kind
-- (elemental kind, e.g. "fire"). Returns {applied=bool, notifications=[...]}. [host]
function W.damage(id, amount, damageType, kind, sourceId)
  return host("damage")(id, amount, damageType or "IgnoresDef", kind or "", sourceId)
end

-- Kills an entity with health, or removes (dies) anything else. Returns bool.
function W.kill(id)
  if not world.entityExists(id) then return false end
  local h = world.entityHealth(id)
  if h and h[2] and h[2] > 0 then
    host("damage")(id, h[2] * 10 + 1000, "IgnoresDef", "", nil)
    return true
  end
  return host("removeEntity")(id, true)
end

-- Removes without dying (no drops / death effects).
function W.remove(id) return host("removeEntity")(id, false) end

-- rect: {x1, y1, x2, y2}; kinds: list of entity type names
-- ("monster","npc","player","projectile","itemDrop","object","vehicle",
-- "stagehand","plant") or nil for all. Returns list of ids.
function W.entities(rect, kinds)
  local opts = {}
  if kinds then opts.includedTypes = kinds end
  return world.entityQuery({rect[1], rect[2]}, {rect[3], rect[4]}, opts)
end

-- Entities within radius of pos.
function W.entitiesNear(pos, radius, kinds)
  local opts = {}
  if kinds then opts.includedTypes = kinds end
  return world.entityQuery(vec(pos), radius, opts)
end

-- Status ------------------------------------------------------------------

function W.applyStatusEffect(id, effect, duration, sourceId)
  return host("applyStatusEffect")(id, effect, duration, sourceId)
end
function W.stat(id, name) return host("stat")(id, name) end
function W.resource(id, name) return host("resource")(id, name) end
-- list of active unique status effect names
function W.statusEffects(id) return host("statusEffects")(id) end

-- Call a function in an entity's script context (monster/npc/object).
function W.callScript(id, fn, ...) return world.callScriptedEntity(id, fn, ...) end

-- Player (only when the scenario runs with --! player: true) [host] --------

function W.playerId() return host("playerId")() end

-- {id, inWorld, dead, position, velocity, onGround, liquidPercentage, facing,
--  health, maxHealth, energy, species, primaryItem?, altItem?, techs}
function W.playerInfo() return host("playerInfo")() end

-- item: name or item descriptor {name=, count=, parameters=}
function W.playerGive(item) return host("playerGive")(item) end

-- slot: "primary" | "alt" | "swap" | "head" | "chest" | "legs" | "back" | ...
function W.playerEquip(slot, item) return host("playerEquip")(slot, item) end
function W.playerEquipTech(tech) return host("playerEquipTech")(tech) end
function W.playerSetPosition(pos) return host("playerSetPosition")(vec(pos)) end
function W.playerAim(pos) return host("playerAim")(vec(pos)) end

-- controls: {left, right, up, down, jump, walk, primary, alt, special=n,
-- aim={x,y}} held for `ticks` ticks (default 1), then released. A new call
-- replaces the previous controls. Use t.wait(ticks) after it to let them run.
function W.playerControl(controls, ticks) return host("playerControl")(controls or jobject(), ticks or 1) end
function W.playerRelease() return host("playerControl")(jobject(), 1) end
function W.playerControlTicksLeft() return host("playerControlTicksLeft")() end

-- which: "primary" | "alt"; holds fire for `ticks` ticks aiming at aimPos.
function W.playerFire(which, ticks, aimPos)
  local c = {}
  c[which or "primary"] = true
  if aimPos then c.aim = vec(aimPos) end
  return host("playerControl")(c, ticks or 1)
end

return sbtestWorld
