-- cook: wild crop spawner (owner: C3). Object cook_wildcrop is placed by biomes (surface placeables patched in by
-- C3, distribution /biomes/distributions.config:cookWildCrops) on every primary surface biome of the plant-bearing
-- planet types. It occupies no tiles. On its first server update it:
--   * asks cookgen.planetCrops(world tag) which crops grow wild on this planet (empty on plantless worlds: the
--     spawner just removes itself, so planets without plants never get crops from it);
--   * picks one of them deterministically from (world id, position) among the crops that have a wild farmable
--     object in /cook/wildcrops.config and fit the spot (submerged crops only under liquid, dry ones only on dry land);
--   * places that wild object, mature, with the plant tag { kind = "plant", crop, world, seed } (variety resolved
--     by cookgen.resolvePlant), then removes itself.
-- So cookgen decides which crops and varieties exist on a planet; this spawner makes sure they are actually found.
-- FU's own wild seeds (biome placed, thematic) stay as they are; the engine tags them at init (DESIGN.md 7.3).
-- Without world.cookWorld or cookgen (vanilla engine / profile) it removes itself and does nothing else.

require "/scripts/cook/planttag.lua"

local function finish()
  object.smash(true)
  script.setUpdateDelta(0)
end

local function immersed(pos)
  local ok, liq = pcall(world.liquidAt, pos)
  return ok and type(liq) == "table" and (tonumber(liq[2]) or 0) >= 0.5
end

local function candidates(cfgData, crops, wet)
  local list = {}
  for crop, _ in pairs(crops) do
    local def = (cfgData.crops or {})[crop]
    if type(def) == "table" and type(def.object) == "string" then
      local under = def.underwater == true
      if under == wet then list[#list + 1] = crop end
    end
  end
  table.sort(list)
  return list
end

local function spawn()
  local cg = cookPlant.cookgen()
  local w = cookPlant.world()
  if not cg or not w then return end
  local okC, crops = pcall(cg.planetCrops, w)
  if not okC or type(crops) ~= "table" or next(crops) == nil then return end
  local okD, cfgData = pcall(root.assetJson, "/cook/wildcrops.config")
  if not okD or type(cfgData) ~= "table" then return end

  local pos = object.position()
  local list = candidates(cfgData, crops, immersed({pos[1] + 0.5, pos[2] + 0.5}))
  if #list == 0 then return end
  local seed = cookPlant.positionSeed(w, pos)
  local first = (seed % #list) + 1
  local tries = math.min(#list, cfgData.placementTries or 3)
  for i = 0, tries - 1 do
    local crop = list[((first - 1 + i) % #list) + 1]
    local def = cfgData.crops[crop]
    local tag = cookPlant.resolve({ kind = "plant", crop = crop, world = w, seed = seed })
    local params = { cook = tag }
    if def.startingStage then params.startingStage = def.startingStage end
    local dir = (seed % 2 == 0) and 1 or -1
    if world.placeObject(def.object, pos, dir, params) then return end
  end
end

function init()
  -- Placement happens in update so it never runs while the sector is still being generated.
  script.setUpdateDelta(config.getParameter("cookSpawnDelay", 2))
end

function update()
  local ok, err = pcall(spawn)
  if not ok then sb.logWarn("cook: wild crop spawner at %s failed: %s", object.position(), err) end
  finish()
end
