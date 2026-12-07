-- cook: shared helper that puts meat / fish tags (doc/cooking-overhaul/DESIGN.md section 2) on items produced
-- by Lua (fishing, traps, ranch animals, scripted machines, smashed flesh objects). Owner: C4.
-- Engine-produced drops (Monster drop pools, farmables, trees) are tagged in C++ by E2 (engine.md).
--
-- Tag rules (same as the engine's Monster::destroy):
--   * only items whose config has a string `cookMeat` ("meat" | "fish") are tagged; everything else
--     (milk, eggs, bones, prizes ...) passes through untouched;
--   * an item that already has a `cook` parameter is never re-tagged;
--   * tag = { kind = <item's cookMeat>, monster = <source>, world = world.cookWorld(), elite = true? ,
--             catch = <liquid/biome> (fish only) }.
--   * without world.cookWorld (vanilla engine), or on a client while the world tag is still the empty tag
--     (before it is in a world), items stay untagged, i.e. vanilla behaviour.
--
-- Usage (any script context that has `root` and `world`):
--   require "/scripts/cook/tagdrop.lua"
--   cookTag.meat(item, "poptop", nil, false)           -> descriptor (tagged when applicable)
--   cookTag.fish(item, "water", nil, "fishingeel")     -> descriptor
--   cookTag.spawnTagged(item, pos, {monster = "poptop"})  -> entity id (world.spawnItem)
--   cookTag.withSource({monster = "hen"}, fn, ...)     -> runs fn with world.spawnItem / container puts tagging
--   cookTag.wrapWorld(source)                           -> permanently wraps this context's world item functions
-- `item` may be a name string, a descriptor table {name|item, count, parameters|data}, or a treasure/drop
-- option array {name, count, parameters}. `source` is a table {monster, catch, elite, world} or a function
-- returning one (evaluated per item, so world/catch can be read lazily).

cookTag = cookTag or {}

local kindCache = {}
local cachedWorld = nil

local function copyTable(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copyTable(x) end
  return r
end

-- "meat" | "fish" | nil for an item name.
function cookTag.kindOf(name)
  if type(name) ~= "string" or name == "" then return nil end
  local k = kindCache[name]
  if k == nil then
    k = false
    local ok, cfg = pcall(root.itemConfig, name)
    if ok and type(cfg) == "table" and type(cfg.config) == "table" and type(cfg.config.cookMeat) == "string" then
      k = cfg.config.cookMeat
    end
    kindCache[name] = k
  end
  return k or nil
end

-- The world tag of the current world, or nil when the engine has no world.cookWorld or the world is not known yet.
function cookTag.world()
  if cachedWorld then return cachedWorld end
  if type(world) ~= "table" or type(world.cookWorld) ~= "function" then return nil end
  local ok, tag = pcall(world.cookWorld)
  if not ok or type(tag) ~= "table" then return nil end
  -- A client that is not in a world yet gets the empty tag (id "", type "unknown"): do not tag (and do not
  -- cache) then. Server worlds always have a definitive tag, even test arenas without world parameters.
  local isServer = world.isServer and world.isServer()
  if not isServer and (tag.id == nil or tag.id == "") and (tag.type == nil or tag.type == "unknown") then return nil end
  cachedWorld = tag
  return tag
end

-- Liquid name at a position (e.g. "water"), or nil.
function cookTag.liquidAt(position)
  if not position or type(world) ~= "table" or not world.liquidAt then return nil end
  local ok, liq = pcall(world.liquidAt, position)
  if not ok or type(liq) ~= "table" or not liq[1] then return nil end
  if type(liq[1]) == "string" then return liq[1] end
  local okName, name = pcall(root.liquidName, liq[1])
  if okName and type(name) == "string" and name ~= "" then return name end
  return nil
end

-- Fish "catch": the liquid at the position, else the world's primary biome, else the world type.
function cookTag.catchAt(position, worldTag)
  local liquid = cookTag.liquidAt(position)
  if liquid then return liquid end
  worldTag = worldTag or cookTag.world()
  if worldTag then
    if type(worldTag.biome) == "string" and worldTag.biome ~= "" then return worldTag.biome end
    return worldTag.type
  end
  return nil
end

-- Normalises any item form to a fresh descriptor table {name, count, parameters} (nil if not an item).
function cookTag.descriptor(item, count, parameters)
  if type(item) == "string" then
    return { name = item, count = count or 1, parameters = copyTable(parameters) or {} }
  elseif type(item) == "table" then
    if type(item[1]) == "string" then
      return { name = item[1], count = item[2] or 1, parameters = copyTable(item[3]) or {} }
    end
    local name = item.name or item.item
    if type(name) ~= "string" then return nil end
    return { name = name, count = item.count or 1, parameters = copyTable(item.parameters or item.data) or {} }
  end
  return nil
end

-- Builds the tag for an item kind from a source. Returns nil when no world tag is available.
function cookTag.makeTag(kind, source)
  local src = source
  if type(src) == "function" then src = src() end
  src = src or {}
  local w = src.world or cookTag.world()
  if not w then return nil end
  local tag = { kind = kind, world = copyTable(w) }
  if type(src.monster) == "string" and src.monster ~= "" then tag.monster = src.monster end
  if src.elite then tag.elite = true end
  if kind == "fish" then
    local catch = src.catch
    if catch == nil or catch == "@liquid" then catch = cookTag.catchAt(src.position, w) end
    if catch then tag.catch = catch end
  end
  return tag
end

-- Returns descriptor, tagged (bool). The descriptor is always a fresh table; untagged items are returned as is.
function cookTag.tagItem(item, source, count, parameters)
  local d = cookTag.descriptor(item, count, parameters)
  if not d then return nil, false end
  if d.parameters.cook ~= nil then return d, false end
  local kind = cookTag.kindOf(d.name)
  if not kind then return d, false end
  local tag = cookTag.makeTag(kind, source)
  if not tag then return d, false end
  d.parameters.cook = tag
  return d, true
end

-- DESIGN-named helpers.
function cookTag.meat(item, monsterType, worldTag, elite)
  return (cookTag.tagItem(item, { monster = monsterType, world = worldTag, elite = elite }))
end

function cookTag.fish(item, catch, worldTag, monsterType)
  return (cookTag.tagItem(item, { catch = catch, world = worldTag, monster = monsterType }))
end

-- world.spawnItem with tagging. Extra args as world.spawnItem (velocity, intangibleTime).
function cookTag.spawnTagged(item, position, source, count, parameters, velocity, intangibleTime)
  local d, tagged = cookTag.tagItem(item, source, count, parameters)
  if not d then return nil end
  local spawn = (cookTag._orig and cookTag._orig.spawnItem) or world.spawnItem
  if tagged then
    return spawn(d, position, nil, nil, velocity, intangibleTime)
  end
  return spawn(item, position, count, parameters, velocity, intangibleTime)
end

-- Wraps this context's world item functions so every produced meat/fish item gets tagged from `source`.
-- Returns a function that restores the originals. Wrapping twice in one context is a no-op.
function cookTag.wrapWorld(source)
  if type(world) ~= "table" or world.__cookWrapped then return function() end end
  local orig = {
    spawnItem = world.spawnItem,
    containerPutItemsAt = world.containerPutItemsAt,
    containerAddItems = world.containerAddItems,
    containerStackItems = world.containerStackItems,
    containerItemAt = world.containerItemAt
  }
  cookTag._orig = orig
  world.__cookWrapped = true

  world.spawnItem = function(item, position, count, parameters, ...)
    local d, tagged = cookTag.tagItem(item, source, count, parameters)
    if tagged then return orig.spawnItem(d, position, nil, nil, ...) end
    return orig.spawnItem(item, position, count, parameters, ...)
  end

  if orig.containerPutItemsAt then
    world.containerPutItemsAt = function(id, item, slot, ...)
      local d, tagged = cookTag.tagItem(item, source)
      if tagged and orig.containerItemAt then
        -- Keep stacking with an existing stack of the same item (e.g. untagged stock from before the overhaul).
        local ok, cur = pcall(orig.containerItemAt, id, slot)
        if ok and type(cur) == "table" and cur.name == d.name then
          local curCook = cur.parameters and cur.parameters.cook
          if curCook == nil then return orig.containerPutItemsAt(id, item, slot, ...) end
          d.parameters.cook = curCook
        end
      end
      if tagged then return orig.containerPutItemsAt(id, d, slot, ...) end
      return orig.containerPutItemsAt(id, item, slot, ...)
    end
  end

  local function wrapAdd(fn)
    if not fn then return nil end
    return function(id, item, ...)
      local d, tagged = cookTag.tagItem(item, source)
      if tagged then return fn(id, d, ...) end
      return fn(id, item, ...)
    end
  end
  world.containerAddItems = wrapAdd(orig.containerAddItems)
  world.containerStackItems = wrapAdd(orig.containerStackItems)

  return function()
    world.spawnItem = orig.spawnItem
    world.containerPutItemsAt = orig.containerPutItemsAt
    world.containerAddItems = orig.containerAddItems
    world.containerStackItems = orig.containerStackItems
    world.__cookWrapped = nil
    cookTag._orig = nil
  end
end

-- Runs fn(...) with the world wrapped for `source`, then restores. Returns fn's results; errors propagate.
function cookTag.withSource(source, fn, ...)
  if type(world) ~= "table" or world.__cookWrapped then return fn(...) end
  local restore = cookTag.wrapWorld(source)
  local results = table.pack(pcall(fn, ...))
  restore()
  if not results[1] then error(results[2], 0) end
  return table.unpack(results, 2, results.n)
end

-- Source for object scripts: reads the object's `cookSource` config {monster, catch, elite}; catch "@liquid"
-- means "the liquid at the object" (lobster trap).
function cookTag.objectSource()
  local cfg = config.getParameter("cookSource") or {}
  local src = copyTable(cfg)
  if src.monster == nil and type(object) == "table" and object.name then src.monster = object.name() end
  if src.catch == "@liquid" then
    src.position = entity.position()
  end
  return src
end
