--! tier: client
--! tags: cooking, ui, sandbox
--! description: The Cooking Lab test kitchen (instance world sandbox_cooking) furnishes itself (stations, ingredient chests, crops of every rarity); screenshots of each zone, the kitchen pane opened from every station kind with learned recipes and ingredients in the bag, a ripe legendary crop harvested into a tagged item, and the Cooking Lab debug pane
--! timeout: 5400

-- The debug scenario framework cannot be launched from the client tier, so this enters the
-- instance world directly; the setup stagehand furnishes it without the scenario host.
-- Shots (look at them, they are the visual check of the debug scenario and of K1's pane in place):
--   kitchen_stations  7 stations in a row (kitchen counter, fermenter, distillery, winepress,
--                     mashing tun, coffee machine, campfire; brewing ones only with FU)
--   kitchen_chests    6 chests; kitchen_farm 8 plots (pairs: ripe + seedling per rarity, varieties
--                     recoloured); kitchen_pen the empty monster pen
--   pane_<station>    the kitchen pane of that station kind, recipe list filled with learned recipes
--   pane_kitchen_interact  the same pane opened by pressing E at the kitchen counter
--   lab_console       the Cooking Lab debug pane (works without the scenario host)
--   farm_harvest      the farm after pressing E on the ripe legendary plot (drops are logged)

require "/sbtest/fixtures/cook/cook_e2e.lua"

local LAYOUT = "/dungeons/sandbox/cooking/sandbox_cooking_layout.json"
local KITCHEN = "/interface/cook/kitchen.config"
local LAB = "/debugscenarios/cooking/ui/console.config"

scenario = { world = { type = "instance", name = "sandbox_cooking" } }

local function goto_(t, c, pos, camera)
  testing.movePlayer({ pos[1] + 0.5, pos[2] + 2.5 })
  t.wait(30)
  c.waitGrounded(120)
  c.setCamera(camera or { pos[1], pos[2] + 4 })
  t.wait(20)
end

-- Placement is checked on the SERVER world (t.world, synchronous in singleplayer): the client
-- world only holds entities inside its window around the player / camera, so a client-side
-- world.objectQuery at the spawn cannot see the chests and plots 70-130 tiles away.
local T
local function objectAt(pos, radius)
  local ids = T.world.entitiesNear({ pos[1] + 1, pos[2] + 1 }, radius or 3, { "object" }) or {}
  return ids[1]
end

-- learned recipes for every station kind, rolled on the home chest planet
local function learnRecipes(t)
  local home = CK.world("forest", 3, 1)
  local known, perStation = {}, {}
  for _, id in ipairs(CK.sortedKeys(CK.recipes(t))) do
    local def = CK.recipes(t)[id]
    local st = type(def) == "table" and def.station or nil
    if st and (perStation[st] or 0) < 4 then
      local ok, rec = pcall(cookgen.rollRecipe, id, home, 100 + (perStation[st] or 0))
      if ok and type(rec) == "table" then
        known[rec.uid or (id .. "/" .. tostring(rec.seed))] = rec
        perStation[st] = (perStation[st] or 0) + 1
      end
    end
  end
  player.setProperty("cookRecipes", known)
  return known, perStation
end

function scenario.run(t)
  T = t
  local c = t.client
  local layout = root.assetJson(LAYOUT)
  t.require(type(layout) == "table" and type(layout.stations) == "table", "layout_file_loads")
  t.require(c.waitGrounded(600), "grounded")
  c.closeWindows()
  CK.gen(t)

  -- ------------------------------------------------------------ the kitchen furnishes itself
  t.waitUntil(function() return world.getProperty("sandboxCooking.setup") == true end, 600, "setup_stagehand_ran")
  local report = world.getProperty("sandboxCooking.setupReport") or {}
  for _, line in ipairs(report) do t.log(line) end
  local failedLines = 0
  for _, line in ipairs(report) do if line:find("^%^red;") then failedLines = failedLines + 1 end end
  t.log("setup lines with problems:", failedLines)

  local present = {}
  for _, st in ipairs(layout.stations) do
    local id = objectAt(st.pos)
    present[st.kind] = id
    if st.kind == "kitchen" or st.kind == "campfire" or st.kind == "coffee" then
      t.check(id ~= nil, "station_" .. st.kind .. "_placed")
    end
  end
  local chests = 0
  for _, p in ipairs(layout.chests) do if objectAt(p) then chests = chests + 1 end end
  t.eq(chests, #layout.chests, "all_chests_placed")
  local plots = 0
  for _, p in ipairs(layout.plots) do if objectAt(p, 2) then plots = plots + 1 end end
  t.eq(plots, #layout.plots, "all_plots_planted")

  -- ------------------------------------------------------------ zone shots
  c.setZoom(2)
  local s1, s7 = layout.stations[1].pos, layout.stations[#layout.stations].pos
  goto_(t, c, layout.playerSpawn, { (s1[1] + s7[1]) / 2, s1[2] + 5 })
  c.checkNotBlank(c.screenshot("kitchen_stations", { ui = false, settle = 10 }), "stations_not_blank")
  local c1, c6 = layout.chests[1], layout.chests[#layout.chests]
  c.setCamera({ (c1[1] + c6[1]) / 2, c1[2] + 5 })
  t.wait(20)
  c.screenshot("kitchen_chests", { ui = false, settle = 5 })
  local fr = layout.farmRect
  c.setCamera({ (fr[1] + fr[3]) / 2, fr[2] + 5 })
  t.wait(20)
  c.screenshot("kitchen_farm", { ui = false, settle = 5 })
  local pr = layout.penRect
  c.setCamera({ (pr[1] + pr[3]) / 2, pr[2] + 5 })
  t.wait(20)
  c.screenshot("kitchen_pen", { ui = false, settle = 5 })
  c.setZoom(3)

  -- ------------------------------------------------------------ kitchen panes
  local known, perStation = learnRecipes(t)
  t.check(next(known) ~= nil, "recipes_learned")
  -- ingredients for the first kitchen recipe, half from its planet
  for _, rec in pairs(known) do
    local def = CK.recipes(t)[rec.recipe]
    if def.station == "kitchen" then
      for _, it in ipairs(CK.ingredientsFor(t, rec, 1)) do it.count = (it.count or 1) * 3; player.giveItem(it) end
      break
    end
  end

  for _, st in ipairs(layout.stations) do
    local id = present[st.kind]
    if id and st.kind ~= "campfire" then
      goto_(t, c, { st.pos[1] - 3, st.pos[2] })
      player.interact("ScriptPane", { baseConfig = KITCHEN, station = st.kind }, id)
      t.wait(40)
      c.screenshot("pane_" .. st.kind, { settle = 5 })
      c.closeWindows()
      t.wait(5)
    end
  end
  t.log("recipes per station:", CK.json(perStation))

  -- the real interaction: E at the kitchen counter
  if present.kitchen then
    local kpos = layout.stations[1].pos
    goto_(t, c, { kpos[1] - 2, kpos[2] })
    c.aimAt({ kpos[1] + 1, kpos[2] + 1 })
    t.wait(5)
    c.pressBind("PlayerInteract")
    t.wait(40)
    c.screenshot("pane_kitchen_interact", { settle = 5 })
    c.aimAt(nil)
    c.closeWindows()
    t.wait(5)
  end

  -- ------------------------------------------------------------ harvest a ripe legendary crop
  local legendaryPlot = layout.plots[7]
  local plant = objectAt(legendaryPlot, 2)
  if plant then
    goto_(t, c, { legendaryPlot[1] - 2, legendaryPlot[2] })
    local before = {}
    for _, d in ipairs(world.itemDropQuery({ legendaryPlot[1] - 6, legendaryPlot[2] - 1 }, { legendaryPlot[1] + 6, legendaryPlot[2] + 6 }) or {}) do before[d] = true end
    c.aimAt({ legendaryPlot[1] + 0.5, legendaryPlot[2] + 1 })
    t.wait(5)
    c.pressBind("PlayerInteract")
    t.wait(60)
    local tagged = 0
    for _, d in ipairs(world.itemDropQuery({ legendaryPlot[1] - 6, legendaryPlot[2] - 1 }, { legendaryPlot[1] + 6, legendaryPlot[2] + 6 }) or {}) do
      local item = world.itemDropItem and world.itemDropItem(d)
      if not before[d] and item and item.parameters and type(item.parameters.cook) == "table" then tagged = tagged + 1 end
    end
    c.aimAt(nil)
    t.log("tagged drops from the ripe legendary plot:", tagged)
    c.screenshot("farm_harvest", { ui = false, settle = 5 })
  end

  -- ------------------------------------------------------------ the debug pane itself
  goto_(t, c, layout.playerSpawn)
  player.interact("ScriptPane", LAB)
  t.wait(30)
  c.checkNotBlank(c.screenshot("lab_console", { settle = 5 }), "lab_console_not_blank")
  c.closeWindows()
  t.wait(5)
end
