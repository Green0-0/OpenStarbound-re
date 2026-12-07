-- Server side furnishing of the cooking test kitchen (instance world "sandbox_cooking").
-- Used by the setup stagehand (first load) and by cooking_server.lua ("Rebuild kitchen").
-- Needs the server `world` table. Every step is pcall-guarded and reported, so a missing
-- object (vanilla profile: no fermenter...) or a missing cookgen only skips that part.

require "/debugscenarios/cooking/lib/cooklab.lua"

kitchen = kitchen or {}

kitchen.DONE_PROPERTY = "sandboxCooking.setup"
kitchen.REPORT_PROPERTY = "sandboxCooking.setupReport"

-- Fake planets of the ingredient chests (type, tier, n). The first one is "home": the
-- debug pane's default planet, so its ingredients match recipes rolled there.
kitchen.CHEST_PLANETS = {
  { "forest", 3, 1 }, { "desert", 3, 1 }, { "snow", 5, 1 }, { "volcanic", 6, 1 }
}

local function objectExists(name)
  return cooklab.try(root.itemConfig, name) ~= nil
end

local function place(candidates, pos, params, report, label)
  for _, name in ipairs(candidates) do
    if objectExists(name) then
      local ok, placed = pcall(world.placeObject, name, pos, 1, params or {})
      if ok and placed then
        report[#report + 1] = string.format("%s: %s at %d,%d", label, name, pos[1], pos[2])
        return name
      end
    end
  end
  report[#report + 1] = string.format("^red;%s: none of %s could be placed at %d,%d", label, table.concat(candidates, "/"), pos[1], pos[2])
  return nil
end

local function containerAt(pos)
  local ids = world.objectQuery({ pos[1] - 1, pos[2] - 1 }, { pos[1] + 3, pos[2] + 3 }) or {}
  for _, id in ipairs(ids) do
    if cooklab.try(world.containerSize, id) then return id end
  end
end

local function fillChest(pos, items, report, label)
  local id = containerAt(pos)
  if not id then
    report[#report + 1] = "^red;" .. label .. ": no container"
    return
  end
  local n = 0
  for _, item in ipairs(items) do
    if item and pcall(world.containerAddItems, id, item) then n = n + 1 end
  end
  report[#report + 1] = string.format("%s: %d stacks", label, n)
end

-- One stack of every plant type, meat and fish from `w`, plus specific inputs of the recipes.
function kitchen.planetChest(w)
  local items = {}
  for i, ptype in ipairs(cooklab.PLANT_TYPES) do
    items[#items + 1] = cooklab.ingredient(ptype, w, 20, nil, 1)
  end
  items[#items + 1] = cooklab.ingredient("meat", w, 20, nil, 1)
  items[#items + 1] = cooklab.ingredient("fish", w, 20, nil, 1)
  return items
end

-- Untagged ingredients plus the common specific inputs of recipes.config.
function kitchen.basicsChest()
  local items, seen = {}, {}
  for _, ptype in ipairs(cooklab.PLANT_TYPES) do
    local crop = cooklab.cropsOfType(ptype)[1]
    if crop then items[#items + 1] = { name = crop, count = 20 } end
  end
  local counts = {}
  for _, def in pairs(cooklab.recipes()) do
    for _, input in ipairs(type(def) == "table" and def.inputs or {}) do
      local name = input.item and cooklab.inputItem(input)
      if type(name) == "string" then counts[name] = (counts[name] or 0) + 1 end
    end
  end
  local specific = cooklab.sortedKeys(counts)
  table.sort(specific, function(a, b) if counts[a] ~= counts[b] then return counts[a] > counts[b] end return a < b end)
  for _, name in ipairs(specific) do
    if #items >= 32 then break end
    if not seen[name] and cooklab.itemExists(name) then
      seen[name] = true
      items[#items + 1] = { name = name, count = 50 }
    end
  end
  return items
end

-- Plots: two crops of different types per rarity (common, uncommon, rare, legendary); the
-- first of each pair is mature (harvest it), the second a seedling.
function kitchen.plantPlots(plots, report)
  local gen, err = cooklab.gen()
  if not gen then
    report[#report + 1] = "^red;crops: " .. tostring(err)
    return
  end
  local crops = cooklab.crops()
  local typesWithCrops = {}
  for _, ptype in ipairs(cooklab.PLANT_TYPES) do
    for _, name in ipairs(cooklab.cropsOfType(ptype)) do
      local entry = crops[name]
      if type(entry.objects) == "table" and entry.objects[1] and objectExists(entry.objects[1]) then
        typesWithCrops[#typesWithCrops + 1] = { crop = name, object = entry.objects[1] }
        break
      end
    end
  end
  if #typesWithCrops == 0 then
    report[#report + 1] = "^red;crops: no farmable object in crops.config"
    return
  end
  local plot = 1
  for r, rarity in ipairs(cooklab.RARITIES) do
    for k = 1, 2 do
      local pos = plots[plot]
      plot = plot + 1
      if not pos then return end
      local pick = typesWithCrops[((r - 1) * 2 + k - 1) % #typesWithCrops + 1]
      local tag, info = cooklab.findVariety(pick.crop, rarity, "forest", 4, rarity == "legendary" and 600 or 300)
      if tag then
        local stages = (cooklab.try(root.itemConfig, pick.object) or {}).config
        stages = stages and stages.stages or {}
        local params = { cook = tag, startingStage = (k == 1) and math.max(0, #stages - 1) or 0 }
        place({ pick.object }, pos, params, report, string.format("plot %s %s (%s)", rarity, pick.crop, info.name or "?"))
      else
        report[#report + 1] = string.format("^red;plot %s %s: no variety of that rarity found", rarity, pick.crop)
      end
    end
  end
end

function kitchen.clear(layout)
  local r = layout.kitchenRect
  for _, id in ipairs(world.objectQuery({ r[1], r[2] }, { r[3], r[4] }) or {}) do
    pcall(world.breakObject, id, true)
  end
  for _, id in ipairs(world.itemDropQuery({ r[1], r[2] }, { r[3], r[4] }) or {}) do
    pcall(world.takeItemDrop, id)
  end
end

-- Returns the report (list of lines). `force` clears and rebuilds.
function kitchen.setup(layout, force)
  if world.getProperty(kitchen.DONE_PROPERTY) and not force then
    return world.getProperty(kitchen.REPORT_PROPERTY) or {}
  end
  local report = {}
  if force then kitchen.clear(layout) end

  for _, st in ipairs(layout.stations or {}) do
    place(cooklab.STATIONS[st.kind] or { st.kind }, st.pos, {}, report, "station " .. st.kind)
  end

  local chests = layout.chests or {}
  for i, p in ipairs(kitchen.CHEST_PLANETS) do
    local pos = chests[i]
    if pos then
      local w = cooklab.fakeWorld(p[1], p[2], p[3])
      local label = "chest " .. w.name
      if place(cooklab.CHESTS, pos, { shortdescription = w.name }, report, label) then
        fillChest(pos, kitchen.planetChest(w), report, label)
      end
    end
  end
  local here = cooklab.try(world.cookWorld)
  if here and chests[#kitchen.CHEST_PLANETS + 1] then
    local pos = chests[#kitchen.CHEST_PLANETS + 1]
    if place(cooklab.CHESTS, pos, { shortdescription = "This world" }, report, "chest this world") then
      fillChest(pos, kitchen.planetChest(here), report, "chest this world")
    end
  end
  local basics = chests[#kitchen.CHEST_PLANETS + 2]
  if basics and place(cooklab.CHESTS, basics, { shortdescription = "Untagged + recipe basics" }, report, "chest basics") then
    fillChest(basics, kitchen.basicsChest(), report, "chest basics")
  end

  kitchen.plantPlots(layout.plots or {}, report)

  world.setProperty(kitchen.DONE_PROPERTY, true)
  world.setProperty(kitchen.REPORT_PROPERTY, report)
  for _, line in ipairs(report) do sb.logInfo("[sandbox cooking] %s", line) end
  return report
end
