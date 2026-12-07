-- cook: object script of every crop farmable (seed objects, wild* variants, mushroomseed, thornplant, whitespine).
-- Owner: C3 (doc/cooking-overhaul/content.md "C3"). Appended to the object's "scripts" by the C3 patches, after any
-- script the object already has (it chains init/update/die of the previous script, so scripted farmables such as
-- FU's fu_farmableobject.lua keep working).
--
-- On the master side, once the object carries a plant tag (parameter "cook", set by the planted seed item or, for
-- wild objects, by the engine at init, DESIGN.md 7.3):
--   1. resolves the variety (cookgen.resolvePlant) and writes the resolved tag back (object.setConfigParameter),
--      so harvests (engine, E2) copy a resolved tag onto produce and seeds;
--   2. sets "cookGrowthMult" = cookgen.variety(tag).growthMult (E2 scales stage durations by it: rarer = slower);
--   3. recolours the plant: object.setProcessingDirectives(variety.directives) (hue shift + saturation);
--   4. wild objects (config "cookWild") on celestial worlds cookgen says have no plants are removed (spec: planets
--      without plants have none), unless /cook/wildcrops.config "removeWildOnPlantless" is false.
-- Wild objects that the engine did not tag (older engine build) get the same tag the engine would give them
-- (crop, world, seed from position) when world.cookWorld exists.
-- Without world.cookWorld / cookgen (vanilla engine or vanilla-only profile) nothing happens: vanilla behaviour.
-- Scripted farmables (fu_farmableobject.lua) spawn their harvest from Lua: those drops are tagged here too.

require "/scripts/cook/planttag.lua"

local cookPrevInit = init
local cookPrevUpdate = update
local cookPrevDie = die

local cookFarm = { done = false, tries = 0, hadUpdate = (cookPrevUpdate ~= nil) }

local function cfgFlag(key, default)
  local ok, v = pcall(root.assetJson, "/cook/wildcrops.config:" .. key)
  if ok and v ~= nil then return v end
  return default
end

local function setParam(key, value)
  if object.setConfigParameter then pcall(object.setConfigParameter, key, value) end
end

local function wildTag()
  -- Same shape as the engine's wild tag (DESIGN.md 7.3); only used when the engine did not set one.
  if not config.getParameter("cookWild", false) then return nil end
  local crop = config.getParameter("cookCrop")
  local w = cookPlant.world()
  if type(crop) ~= "string" or not w then return nil end
  return { kind = "plant", crop = crop, world = w, seed = cookPlant.positionSeed(w, object.position()) }
end

local function apply()
  local tag = config.getParameter("cook")
  if type(tag) ~= "table" then
    tag = wildTag()
    if not tag then return false end
  end
  if tag.kind ~= "plant" or type(tag.crop) ~= "string" then return true end

  local cg = cookPlant.cookgen()
  if config.getParameter("cookWild", false) and cg and type(tag.world) == "table" then
    local ok, info = pcall(cg.worldInfo, tag.world)
    if ok and info and info.celestial and not info.hasPlants and cfgFlag("removeWildOnPlantless", true) then
      object.smash(true)
      return true
    end
  end

  local resolved = cookPlant.resolve(tag)
  if resolved.variety ~= tag.variety or config.getParameter("cook") == nil then setParam("cook", resolved) end
  local v = cookPlant.variety(resolved)
  if v then
    local mult = tonumber(v.growthMult) or 1
    if config.getParameter("cookGrowthMult") ~= mult then setParam("cookGrowthMult", mult) end
    if object.setProcessingDirectives and type(v.directives) == "string" then
      object.setProcessingDirectives(v.directives)
    end
  end
  storage.cookTagged = true
  return true
end

local function step()
  if cookFarm.done then return end
  cookFarm.tries = cookFarm.tries + 1
  local ok, finished = pcall(apply)
  if not ok then
    sb.logWarn("cook: farmableplant %s at %s: %s", object.name(), object.position(), finished)
    finished = true
  end
  -- Give the engine a few updates to set the wild tag, then stop.
  if finished or cookFarm.tries >= 4 then
    cookFarm.done = true
    if not cookFarm.hadUpdate then script.setUpdateDelta(0) end
  end
end

-- Tags the Lua-spawned harvest of scripted farmables (fu_farmableobject.lua: dropHarvest / die).
local function withTaggedSpawns(fn, ...)
  local tag = config.getParameter("cook")
  if type(tag) ~= "table" or type(world.spawnItem) ~= "function" then return fn(...) end
  local orig = world.spawnItem
  world.spawnItem = function(item, pos, count, params, ...)
    local d = item
    if type(item) == "string" then d = { name = item, count = count or 1, parameters = params } end
    d = cookPlant.tagItem(d, tag)
    if d ~= item and type(d) == "table" then
      return orig(d.name, pos, d.count or count or 1, d.parameters, ...)
    end
    return orig(item, pos, count, params, ...)
  end
  local res = table.pack(pcall(fn, ...))
  world.spawnItem = orig
  if not res[1] then error(res[2], 0) end
  return table.unpack(res, 2, res.n)
end

function init(...)
  if cookPrevInit then cookPrevInit(...) end
  if type(dropHarvest) == "function" and not cookFarm.wrappedHarvest then
    local inner = dropHarvest
    cookFarm.wrappedHarvest = true
    dropHarvest = function(...) return withTaggedSpawns(inner, ...) end
  end
  -- The object script runs on the master only; clients just render the networked directives.
  step()
end

function update(...)
  if cookPrevUpdate then cookPrevUpdate(...) end
  step()
end

function die(...)
  if cookPrevDie then return withTaggedSpawns(cookPrevDie, ...) end
end
