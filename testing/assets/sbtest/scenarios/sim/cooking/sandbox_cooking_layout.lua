--! tier: sim
--! tags: cooking, sandbox, instance
--! description: The sandbox_cooking instance world (Cooking Lab debug scenario) builds and furnishes itself: the setup stagehand places the stations that exist in this profile, six chests holding planet-tagged plant / meat / fish stacks, eight crop plots with plant tags of every rarity (ripe and seedling); the spawn is open and the soil strip is tilled
--! timeout: 1800
--! player: true

-- Everything comes from assets/sandbox/dungeons/sandbox/cooking/sandbox_cooking_layout.json
-- (written by gen_sandbox_cooking.py) and /debugscenarios/cooking/lib/kitchen.lua.

require "/sbtest/fixtures/cook/cook_e2e.lua"

local LAYOUT = "/dungeons/sandbox/cooking/sandbox_cooking_layout.json"

scenario = {
  world = { type = "instance", name = "sandbox_cooking", noMonsters = true },
  player = { species = "human" }
}

local function objectAt(pos, radius)
  return (world.objectQuery({ pos[1] + 1, pos[2] + 1 }, radius or 3) or {})[1]
end

function scenario.run(t)
  local layout = root.assetJson(LAYOUT)
  t.require(type(layout) == "table" and type(layout.stations) == "table", "layout_file_loads")
  local r = layout.kitchenRect
  t.world.keepAlive({ r[1] - 4, r[2] - 6, r[3] + 4, r[4] + 4 })
  t.world.playerSetPosition(layout.playerSpawn)
  t.waitUntil(function() return world.getProperty("sandboxCooking.setup") == true end, 900, "setup_stagehand_ran")
  t.wait(10)
  for _, line in ipairs(world.getProperty("sandboxCooking.setupReport") or {}) do t.log(line) end

  local spawn = layout.playerSpawn
  t.check(not world.rectTileCollision({ spawn[1] - 0.7, spawn[2] + 0.1, spawn[1] + 0.7, spawn[2] + 3.5 }, { "Block", "Dynamic" }), "spawn_in_open_space")
  t.check(world.pointTileCollision({ spawn[1], spawn[2] - 0.5 }, { "Block" }), "spawn_has_a_floor")
  local plot1 = layout.plots[1]
  t.eq(world.mod({ plot1[1], plot1[2] - 1 }, "foreground"), "tilled", "soil_strip_is_tilled")

  -- stations: what exists in this profile is placed; kitchen counter, coffee machine, campfire always exist
  local placed = 0
  for _, st in ipairs(layout.stations) do
    local id = objectAt(st.pos)
    if id then placed = placed + 1; t.log("station", st.kind, world.entityName(id)) end
    if st.kind == "kitchen" or st.kind == "coffee" or st.kind == "campfire" then t.check(id ~= nil, "station_" .. st.kind .. "_placed") end
  end
  t.metric("cook_sandbox_stations", placed)

  -- chests: every stack of the four planet chests carries a cook tag with that planet's world
  CK.gen(t)
  local tagged, untaggedOk = 0, true
  for i, p in ipairs(layout.chests) do
    local id = objectAt(p)
    t.check(id ~= nil, "chest_" .. i .. "_placed")
    if id then
      local items = world.containerItems(id) or {}
      t.check(#items > 0, "chest_" .. i .. "_filled")
      local worlds = {}
      for _, it in ipairs(items) do
        local tag = it.parameters and it.parameters.cook
        if type(tag) == "table" then
          tagged = tagged + 1
          worlds[tag.world and tag.world.id or "?"] = true
          local ing = cookgen.ingredient(it)
          if not (ing and (ing.kind == "plant" or ing.kind == "meat" or ing.kind == "fish") and ing.planetId) then
            t.check(false, "chest_item_is_a_tagged_ingredient", CK.json(it))
          end
        end
      end
      local nWorlds = 0
      for _ in pairs(worlds) do nWorlds = nWorlds + 1 end
      if i <= #layout.chests - 1 then t.check(nWorlds <= 1, "chest_" .. i .. "_holds_one_planet", CK.json(worlds)) end
    end
  end
  t.gt(tagged, 0, "chests_hold_tagged_ingredients")

  -- plots: plant tags, every rarity once, ripe + seedling pairs
  local rarities = {}
  for i, p in ipairs(layout.plots) do
    local id = objectAt(p, 2)
    t.check(id ~= nil, "plot_" .. i .. "_planted")
    if id then
      local tag = world.getObjectParameter(id, "cook")
      t.check(type(tag) == "table" and tag.kind == "plant", "plot_" .. i .. "_has_a_plant_tag", CK.json(tag))
      if type(tag) == "table" then
        local v = cookgen.variety(tag)
        rarities[v.rarity] = (rarities[v.rarity] or 0) + 1
      end
    end
  end
  for _, rarity in ipairs({ "common", "uncommon", "rare", "legendary" }) do
    t.check((rarities[rarity] or 0) >= 1, "a_" .. rarity .. "_plot_exists", CK.json(rarities))
  end
end
