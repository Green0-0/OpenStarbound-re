--! tier: sim
--! tags: cooking, farming
--! profiles: fu
--! description: FU growing tray (isn_unifiedgrowingtray.lua + /scripts/cook/traywrap.lua) keeps the plant tag on produce and returned seeds
--! timeout: 7200

-- Expected (doc/cooking-overhaul/content.md "C3"):
--  * fu_growingtray runs /scripts/cook/traywrap.lua after FU's tray script;
--  * a tray fed 5 tagged wheat seeds (with shortened "stages" parameters, which the tray reads) and water
--    outputs wheat whose parameters.cook has the planted crop, world id and seed, and seeds with the same tag;
--  * plant fibre in the output stays untagged.

scenario = { world = { type = "arena", size = {200, 100}, floor = 30 } }

local WORLD_TAG = { id = "CelestialWorld:11:-7:23:4:2", type = "forest", biome = "forest", threat = 3, tier = 3,
                    name = "Sbtest Farm", celestial = true }

function scenario.run(t)
  local trayCfg = root.itemConfig("fu_growingtray")
  t.require(trayCfg ~= nil, "fu_growingtray_exists")
  local wrapped = false
  -- object items drop "scripts" from their item config (ItemDatabase::addObjectDropItem): read the object asset
  local trayObj = root.assetJson("/objects/crafting/fu_growingtray/fu_growingtray.object")
  for _, s in ipairs(trayObj.scripts or {}) do if s == "/scripts/cook/traywrap.lua" then wrapped = true end end
  t.require(wrapped, "tray_runs_traywrap")

  local pos = { math.floor(t.world.spawnPoint()[1]), t.world.floor() }
  t.require(t.world.placeObject("fu_growingtray", pos, 1, {}), "tray_placed")
  t.wait(2)
  local tray = world.objectAt(pos)
  t.require(tray ~= nil, "tray_found")

  local tag = { kind = "plant", crop = "wheat", world = WORLD_TAG, seed = 777 }
  local seed = { name = "wheatseed", count = 5, parameters = {
    cook = tag,
    stages = { { duration = { 2, 2 } }, { duration = { 2, 2 } }, { alts = 5, harvestPool = "wheatHarvest" } } } }
  world.containerPutItemsAt(tray, seed, 0)
  world.containerPutItemsAt(tray, { name = "liquidwater", count = 50 }, 1)

  local function outputs()
    local found = {}
    for slot, item in pairs(world.containerItems(tray) or {}) do
      if item and (item.name == "wheat" or item.name == "plantfibre" or item.name == "wheatseed") then
        found[#found + 1] = item
      end
    end
    return found
  end
  t.waitUntil(function()
    for _, it in ipairs(outputs()) do if it.name == "wheat" then return true end end
    return false
  end, 60 * 90, "tray_produced_wheat")

  local wheat = 0
  for _, it in ipairs(outputs()) do
    local c = it.parameters and it.parameters.cook
    if it.name == "wheat" then
      wheat = wheat + it.count
      t.check(type(c) == "table", "tray_wheat_tagged")
      if type(c) == "table" then
        t.eq(c.crop, "wheat", "tray_wheat_crop")
        t.eq(c.world and c.world.id, WORLD_TAG.id, "tray_wheat_world")
        t.eq(c.seed, 777, "tray_wheat_seed")
      end
    elseif it.name == "wheatseed" and it.count and it.parameters and it.parameters.cook then
      t.eq(it.parameters.cook.seed, 777, "tray_seed_keeps_tag")
    elseif it.name == "plantfibre" then
      t.check(c == nil, "tray_fibre_untagged")
    end
  end
  t.metric("tray_wheat", wheat)
end
