--! tier: sim
--! tags: cooking, farming
--! description: A tagged wheat seed grows (variety resolved, growth multiplier set by the plant script) and its harvested wheat and seeds carry the plant tag; plant fibre stays generic
--! timeout: 3600

-- Expected (doc/cooking-overhaul/content.md "C3", DESIGN.md 2 and 7.3):
--  * the C3 patches are loaded: wheat / wheatseed carry cookCrop = "wheat", the seed runs /scripts/cook/farmableplant.lua;
--  * the planted object resolves its tag (parameter cook.variety set) and sets cookGrowthMult to
--    cookgen.variety(tag).growthMult (1.0 common, 1.25 uncommon, 1.6 rare, 2.2 legendary);
--  * after growing (stage durations shortened through the "stages" parameter) and harvesting, every dropped
--    wheat and wheatseed has parameters.cook with the same crop, world id and seed as the planted tag
--    (engine FarmableObject::harvest tagging, E2); plantfibre has no cook parameter.

scenario = { world = { type = "arena", size = {200, 100}, floor = 30 } }

local WORLD_TAG = { id = "CelestialWorld:11:-7:23:4:2", type = "forest", biome = "forest", threat = 3, tier = 3,
                    name = "Sbtest Farm", celestial = true }

local function dropsNear(pos, radius)
  local out = {}
  for _, id in ipairs(world.itemDropQuery(pos, radius)) do
    local d = world.itemDropItem(id)
    if d then out[#out + 1] = d end
  end
  return out
end

function scenario.run(t)
  local seedCfg = root.itemConfig("wheatseed").config
  t.require(seedCfg.cookCrop == "wheat", "wheatseed_has_cookCrop", seedCfg.cookCrop)
  t.require(root.itemConfig("wheat").config.cookCrop == "wheat", "wheat_has_cookCrop")
  -- object items drop "scripts" from their item config (ItemDatabase::addObjectDropItem), so read the
  -- patched object asset itself
  local objCfg = root.assetJson("/objects/farmables/wheat/wheatseed.object")
  local hasScript = false
  for _, s in ipairs(objCfg.scripts or {}) do if s == "/scripts/cook/farmableplant.lua" then hasScript = true end end
  t.require(hasScript, "wheatseed_runs_plant_script")

  local floor = t.world.floor()
  local x = math.floor(t.world.spawnPoint()[1])
  local pos = { x, floor }
  -- wheat is 2 tiles wide and needs tilled anchors
  world.placeMod({ x, floor - 1 }, "foreground", "tilled", nil, false)
  world.placeMod({ x + 1, floor - 1 }, "foreground", "tilled", nil, false)
  t.wait(2)

  local tag = { kind = "plant", crop = "wheat", world = WORLD_TAG, seed = 4242 }
  local params = {
    cook = tag,
    consumeSoilMoisture = false,
    stages = { { duration = { 1, 1 } }, { duration = { 1, 1 } }, { alts = 5, harvestPool = "wheatHarvest" } }
  }
  t.require(t.world.placeObject("wheatseed", pos, 1, params), "tagged_seed_placed")
  local id = world.objectAt(pos)
  t.require(id ~= nil, "seed_object_found")

  -- plant script: variety written back, growth multiplier set
  t.waitUntil(function() local c = world.getObjectParameter(id, "cook") return type(c) == "table" and c.variety ~= nil end,
    120, "variety_resolved")
  local cook = world.getObjectParameter(id, "cook")
  t.eq(cook.crop, "wheat", "object_tag_crop")
  t.eq(cook.seed, 4242, "object_tag_seed")
  local ok = pcall(require, "/scripts/cook/cookgen.lua")
  if ok and cookgen then
    local v = cookgen.variety(cook)
    t.near(world.getObjectParameter(id, "cookGrowthMult", 1), v.growthMult, 1e-6, "growth_mult_matches_variety")
    t.metric("variety_growth_mult", v.growthMult)
    t.check(v.growthMult >= 1, "rarer_is_not_faster", v.rarity)
  end

  -- grow to the harvest stage (2 stages of 1 s, x growthMult <= 2.2)
  t.waitUntil(function() return world.farmableStage(id) == 2 end, 60 * 15, "grown_to_harvest_stage")

  -- harvest the way tools, the harvester beam and the kheAA turret do: plantish tile damage
  local center = world.entityPosition(id)
  world.damageTiles({ pos }, "foreground", center, "plantish", 1, 1)
  t.wait(20)

  local drops = dropsNear(center, 6)
  t.check(#drops > 0, "harvest_dropped_items", #drops)
  local wheat, seeds, fibre = 0, 0, 0
  for _, d in ipairs(drops) do
    local c = d.parameters and d.parameters.cook
    if d.name == "wheat" or d.name == "wheatseed" then
      t.check(type(c) == "table", d.name .. "_tagged")
      if type(c) == "table" then
        t.eq(c.kind, "plant", d.name .. "_tag_kind")
        t.eq(c.crop, "wheat", d.name .. "_tag_crop")
        t.eq(c.world and c.world.id, WORLD_TAG.id, d.name .. "_tag_world")
        t.eq(c.seed, 4242, d.name .. "_tag_seed")
        t.check(c.variety ~= nil, d.name .. "_tag_resolved")
      end
      if d.name == "wheat" then wheat = wheat + d.count else seeds = seeds + d.count end
    elseif d.name == "plantfibre" then
      fibre = fibre + d.count
      t.check(c == nil, "plantfibre_untagged")
    end
  end
  t.check(wheat > 0, "harvest_gave_wheat", wheat)
  t.metric("harvest_wheat", wheat)
  t.metric("harvest_seeds", seeds)
  t.metric("harvest_fibre", fibre)
end
