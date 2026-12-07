-- Shared helpers of the cooking e2e scenarios (sim tier; most also work in the client tier).
-- They build on the cooking contract (doc/cooking-overhaul/DESIGN.md): cookgen (section 3),
-- recipes.config (5), cookRecipe / cookFood (6), cook.eat + cookQueue / cookTotals (8.1).
--
-- Assumption about cookgen.cook / cookgen.match: `ingredients` is a list of item descriptors,
-- one per recipe input in slot order (count = the input's count). If the cookgen owner chose
-- another shape, change CK.ingredientsFor only.

CK = CK or {}

CK.PLANT_TYPES = { "starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus", "nut" }
CK.PROBE = "sbtest_cookprobe"

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end
CK.sortedKeys = sortedKeys

-- canonical text of a value (sorted keys, so equal tables always print the same)
function CK.json(v)
  local tv = type(v)
  if tv == "table" then
    local n = #v
    local parts = {}
    if n > 0 then
      for i = 1, n do parts[i] = CK.json(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    for _, k in ipairs(sortedKeys(v)) do parts[#parts + 1] = string.format("%q:", tostring(k)) .. CK.json(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif tv == "number" then
    return string.format("%.6g", v)
  elseif tv == "string" then
    return string.format("%q", v)
  end
  return tostring(v)
end

-- ------------------------------------------------------------------ cookgen and data
function CK.gen(t)
  if type(cookgen) ~= "table" then
    local ok, err = pcall(require, "/scripts/cook/cookgen.lua")
    t.require(ok and type(cookgen) == "table", "cookgen_loads", ok and "no global cookgen" or err)
  end
  return cookgen
end

function CK.assetJson(path)
  local ok, v = pcall(root.assetJson, path)
  return ok and v or nil
end

function CK.itemExists(name)
  return type(name) == "string" and pcall(root.itemConfig, name) and root.itemConfig(name) ~= nil
end

function CK.buffsConfig(t)
  CK._buffs = CK._buffs or CK.assetJson("/cook/buffs.config")
  t.require(type(CK._buffs) == "table" and type(CK._buffs.buffs) == "table", "buffs_config_loads")
  return CK._buffs
end

function CK.recipes(t)
  if not CK._recipes then
    local d = CK.assetJson("/cook/recipes.config")
    if type(d) == "table" and type(d.recipes) == "table" then d = d.recipes end
    CK._recipes = d
  end
  t.require(type(CK._recipes) == "table" and next(CK._recipes) ~= nil, "recipes_config_loads")
  return CK._recipes
end

function CK.crops()
  if CK._crops then return CK._crops end
  local cfg = CK.assetJson("/cook/crops.config") or {}
  local src = type(cfg.crops) == "table" and cfg.crops or cfg
  CK._crops = {}
  for name, entry in pairs(src) do
    if type(entry) == "table" and type(entry.type) == "string" then CK._crops[name] = entry end
  end
  return CK._crops
end

function CK.cropsOfType(ptype)
  local list = {}
  for _, name in ipairs(sortedKeys(CK.crops())) do
    if CK.crops()[name].type == ptype and CK.itemExists(name) then list[#list + 1] = name end
  end
  return list
end

function CK.meatsOfKind(kind)
  local cfg = CK.assetJson("/cook/meats.config") or {}
  local src = type(cfg.items) == "table" and cfg.items or (type(cfg.meats) == "table" and cfg.meats) or cfg
  local list = {}
  for _, name in ipairs(sortedKeys(src)) do
    local k = type(src[name]) == "table" and src[name].kind or src[name]
    if k == kind and CK.itemExists(name) then list[#list + 1] = name end
  end
  if #list == 0 then
    for _, n in ipairs(kind == "fish" and { "rawfish" } or { "alienmeat", "rawham" }) do
      if CK.itemExists(n) then list[#list + 1] = n end
    end
  end
  return list
end

-- ------------------------------------------------------------------ tags and items
function CK.world(ptype, tier, n)
  tier = math.max(1, math.min(7, tier or 1))
  return { id = string.format("CelestialWorld:sbtest:%s:%d:%d", ptype, tier, n or 1), type = ptype, biome = ptype,
    threat = tier, tier = tier, name = string.format("sbtest %s %d", ptype, n or 1), celestial = true }
end

-- A tagged ingredient for a typed input. `pick` rotates through the crops / meats of the type.
function CK.ingredient(itype, worldTag, count, pick)
  pick = pick or 1
  if itype == "meat" or itype == "fish" then
    local list = CK.meatsOfKind(itype)
    if #list == 0 then return nil end
    local name = list[(pick - 1) % #list + 1]
    local tag = itype == "meat" and { kind = "meat", monster = "poptop", world = worldTag }
      or { kind = "fish", catch = "water", world = worldTag }
    return { name = name, count = count or 1, parameters = { cook = tag } }
  end
  local list = CK.cropsOfType(itype)
  if #list == 0 then return nil end
  local crop = list[(pick - 1) % #list + 1]
  local tag = { kind = "plant", crop = crop, world = worldTag, seed = 1000 + pick }
  local ok, resolved = pcall(cookgen.resolvePlant, tag)
  return { name = crop, count = count or 1, parameters = { cook = ok and resolved or tag } }
end

function CK.plantItem(tag, count)
  return { name = tag.crop, count = count or 1, parameters = { cook = tag } }
end

-- Searches fake planets for a variety of `crop` with `rarity`, optionally with at least
-- `minLatents` latents. Returns tag, info.
function CK.findVariety(crop, rarity, ptype, tier, tries, minLatents)
  for n = 1, tries or 400 do
    -- each candidate world costs tens of thousands of Lua instructions: yield a tick every few worlds
    -- (scenarios run as coroutines resumed once per tick; t.wait(1) is a plain coroutine.yield)
    if n % 4 == 0 and coroutine.isyieldable() then coroutine.yield() end
    local w = CK.world(ptype or "forest", tier or 4, 100 + n)
    local ids = {}
    local ok, pc = pcall(cookgen.planetCrops, w)
    if ok and type(pc) == "table" and type(pc[crop]) == "table" then ids = pc[crop] end
    local tags = {}
    for _, v in ipairs(ids) do tags[#tags + 1] = { kind = "plant", crop = crop, world = w, seed = n, variety = v } end
    local rok, r = pcall(cookgen.resolvePlant, { kind = "plant", crop = crop, world = w, seed = n * 7 })
    if rok and r then tags[#tags + 1] = r end
    for _, tag in ipairs(tags) do
      local iok, info = pcall(cookgen.variety, tag)
      if iok and info and info.rarity == rarity and #(info.latents or {}) >= (minLatents or 0) then return tag, info end
    end
  end
  return nil
end

-- planet-matchable slot (typed plant / meat / fish, or a specific crop or meat item): cookgen decides
function CK.isMatchable(input)
  if type(input) ~= "table" then return false end
  if type(cookgen) == "table" and cookgen.inputMatchable then return cookgen.inputMatchable(input) == true end
  return type(input.type) == "string"
end

-- first item name of a specific input ("item" may be a string or a list of alternatives)
function CK.inputItem(input)
  if type(input.item) == "table" then return input.item[1] end
  return input.item
end

-- a planet-tagged descriptor for a specific crop / meat item input
function CK.taggedSpecific(name, worldTag, count, pick)
  local crop = cookgen.cropDef and cookgen.cropDef(name) and name
  if crop then
    local ok, tag = pcall(cookgen.resolvePlant, { kind = "plant", crop = crop, world = worldTag, seed = 2000 + (pick or 1) })
    return { name = name, count = count, parameters = { cook = ok and tag or { kind = "plant", crop = crop, world = worldTag, seed = 2000 } } }
  end
  local ing = cookgen.ingredient({ name = name })
  local kind = ing and (ing.kind == "meat" or ing.kind == "fish") and ing.kind or "meat"
  local tag = kind == "meat" and { kind = "meat", monster = "poptop", world = worldTag } or { kind = "fish", catch = "water", world = worldTag }
  return { name = name, count = count, parameters = { cook = tag } }
end

function CK.matchableCount(def)
  local n = 0
  for _, input in ipairs(def.inputs or {}) do if CK.isMatchable(input) then n = n + 1 end end
  return n
end

-- First recipe id (sorted) passing `pred(def)` that can be cooked with the loaded items.
function CK.findRecipe(t, pred)
  local recipes = CK.recipes(t)
  for _, id in ipairs(sortedKeys(recipes)) do
    local def = recipes[id]
    if type(def) == "table" and pred(def, id) then
      local ok = true
      for _, input in ipairs(def.inputs or {}) do
        if input.item and not CK.itemExists(CK.inputItem(input)) then ok = false end
        if input.type and input.type ~= "meat" and input.type ~= "fish" and #CK.cropsOfType(input.type) == 0 then ok = false end
        if (input.type == "meat" or input.type == "fish") and #CK.meatsOfKind(input.type) == 0 then ok = false end
      end
      if ok then return id, def end
    end
  end
  return nil
end

-- Ingredients (one descriptor per input). `fromHome(i, input, k)` decides for the k-th
-- matchable slot whether it comes from the recipe's planet; default: the first `matching`.
function CK.ingredientsFor(t, cookRecipe, matching, other)
  local def = CK.recipes(t)[cookRecipe.recipe]
  t.require(def ~= nil, "recipe_definition_exists", cookRecipe.recipe)
  other = other or CK.world(cookRecipe.world.type, cookRecipe.tier or 1, 777)
  local list, k = {}, 0
  for i, input in ipairs(def.inputs) do
    if CK.isMatchable(input) then
      k = k + 1
      local w = (k <= (matching or 0)) and cookRecipe.world or other
      if input.type then
        list[i] = CK.ingredient(input.type, w, input.count or 1, i)
      else
        list[i] = CK.taggedSpecific(CK.inputItem(input), w, input.count or 1, i)
      end
      t.require(list[i] ~= nil, "ingredient_for_" .. tostring(input.type or CK.inputItem(input)))
    else
      list[i] = { name = CK.inputItem(input), count = input.count or 1 }
    end
  end
  return list
end

function CK.roll(t, worldTag, seed, recipeId)
  local id = recipeId or cookgen.pickRecipe(worldTag, seed)
  t.require(id ~= nil, "recipe_picked", CK.json(worldTag))
  local rec = cookgen.rollRecipe(id, worldTag, seed)
  t.require(type(rec) == "table" and type(rec.buffs) == "table", "recipe_rolled", id)
  return rec
end

-- cookgen.cook returns nil, match when the ingredients do not satisfy the recipe
function CK.cook(t, rec, ingredients, count)
  local ok, res, match = pcall(cookgen.cook, rec, ingredients, count or 1)
  t.require(ok and type(res) == "table" and type(res.food) == "table", "cookgen_cook_" .. tostring(rec.recipe),
    ok and ("missing " .. CK.json(match and match.missing or {})) or res)
  return res
end

-- A cooked test food from planet type `ptype` / tier / seed (all matchable slots matching).
function CK.food(t, ptype, tier, seed)
  local rec = CK.roll(t, CK.world(ptype, tier, 1), seed)
  local res = CK.cook(t, rec, CK.ingredientsFor(t, rec, 99), 1)
  return res.food, rec, res
end

-- Can a cook_food with this cookFood be instantiated in the loaded profile? Recipe icons come
-- from the original (often FU) items; in the vanilla profile a missing icon makes the item a
-- perfectlygenericitem, so profile-agnostic scenarios only use foods whose icon loads.
function CK.foodUsable(food)
  if type(food) ~= "table" then return false end
  if type(food.icon) ~= "string" or food.icon == "" then return true end
  local ok = pcall(root.imageSize, food.icon)
  return ok
end

-- First usable food from (ptype, tier) at seed, seed+1, ... with fill <= maxFill (nil = any).
local FOOD_PLANETS = { "forest", "desert", "snow", "volcanic", "jungle", "ocean", "garden", "savannah" }
function CK.usableFood(t, ptype, tier, seed, maxFill, tries)
  local skipped = 0
  for k = 0, (tries or 120) - 1 do
    local pt = k < 40 and ptype or FOOD_PLANETS[k % #FOOD_PLANETS + 1]
    local w = CK.world(pt, tier, 1)
    local okPick, id = pcall(cookgen.pickRecipe, w, seed + k)
    if okPick and id then
      local okRoll, rec = pcall(cookgen.rollRecipe, id, w, seed + k)
      if okRoll and type(rec) == "table" then
        local okIng, ings = pcall(CK.ingredientsFor, t, rec, 99)
        local okCook, res = false, nil
        if okIng and ings then okCook, res = pcall(cookgen.cook, rec, ings, 1) end
        local food = okCook and type(res) == "table" and res.food or nil
        if food and (maxFill == nil or (food.fill or 0) <= maxFill) and CK.foodUsable(food) then
          if skipped > 0 then t.log("usableFood: skipped", skipped, "rolls (icon missing in this profile or too much fill)") end
          return food, rec, res
        end
        skipped = skipped + 1
      end
    end
  end
  t.require(false, "usable_food_found", string.format("%s T%d seed %d maxFill %s", ptype, tier, seed, tostring(maxFill)))
end

-- n usable foods from different planets whose fills together stay within `budget`.
function CK.foodsFitting(t, n, budget, seed)
  local foods, sum = {}, 0
  for i = 1, n do
    local left = budget - sum
    local per = left / (n - i + 1)
    local food = CK.usableFood(t, FOOD_PLANETS[(i - 1) % #FOOD_PLANETS + 1], 3 + i, (seed or 100) + i * 101, per, 160)
    foods[#foods + 1] = food
    sum = sum + food.fill
  end
  return foods, sum
end

function CK.foodItem(cookFood, count)
  return { name = "cook_food", count = count or 1, parameters = { cookFood = cookFood } }
end

-- buff list -> { id = value }
function CK.buffMap(list)
  local m = {}
  for _, b in ipairs(list or {}) do m[b.id] = (m[b.id] or 0) + (tonumber(b.value) or 0) end
  return m
end

-- cookTotals in either { id = value } or { {id, value} } shape -> { id = value }
function CK.totalsMap(totals)
  if type(totals) ~= "table" then return {} end
  if #totals > 0 then return CK.buffMap(totals) end
  local m = {}
  for k, v in pairs(totals) do
    if type(v) == "number" then m[k] = v elseif type(v) == "table" and type(v.value) == "number" then m[k] = v.value end
  end
  return m
end

-- ------------------------------------------------------------------ player side (sim)
function CK.message(t, name, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), name, ...)
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "message_" .. name, promise:error())
  return promise:result()
end

function CK.attachProbe(t)
  t.world.applyStatusEffect(t.world.playerId(), CK.PROBE, 100000)
  t.wait(3)
  t.require(CK.message(t, "sbtestCook.ping") == true, "cook_probe_attached")
end

-- Player cook state. `queue` / `totals` are the queue script's LIVE state (cook.queueInfo): the networked
-- cookQueue property is only rewritten on structural changes or every 5 s for amount drift, and cookTotals
-- only past a 1 % change (network budget, runtime.md "Queue"). The networked values stay available as
-- `propertyQueue` / `appliedTotals`; `stats` are the applied stats. Messages are handled between world
-- ticks, so `food` and the live queue are always from the same reconciled tick.
function CK.state(t, stats)
  local s = CK.message(t, "sbtestCook.state", stats or {})
  local info = CK.message(t, "cook.queueInfo")
  s.propertyQueue, s.appliedTotals = s.queue, s.totals
  if type(info) == "table" and info.active then
    s.queue = info.queue or {}
    s.totals = info.totals
  end
  return s
end
function CK.setFood(t, v) return CK.message(t, "sbtestCook.setFood", v) end

-- the engine's own message for a consumed cook_food (DESIGN.md 7.2): count-1 descriptor
function CK.eatMessage(t, cookFood)
  world.sendEntityMessage(t.world.playerId(), "cook.eat", CK.foodItem(cookFood, 1))
end

-- real consumption: put `count` foods in the primary hand and use one.
-- Same input sequence as sim/cooking/eat_item (which eats reliably): equip, settle, press primary
-- for 10 ticks, wait. If the press did not consume anything (a lost fire edge), the state is logged
-- and the press is repeated (at most 2 more times), so a test still eats exactly one serving.
function CK.eatItem(t, descriptor)
  t.require(t.world.playerEquip("primary", descriptor), "food_equipped")
  t.wait(10)
  local name = descriptor.name
  local info = t.world.playerInfo() or {}
  t.check(info.primaryItem == name, "food_in_primary_hand", tostring(info.primaryItem))
  local before = player.hasCountOfItem(name)
  for attempt = 1, 3 do
    t.world.playerControl({ primary = true }, 10)
    t.wait(60)
    if player.hasCountOfItem(name) < before then
      if attempt > 1 then t.log("eatItem: consumed on attempt", attempt) end
      return true
    end
    info = t.world.playerInfo() or {}
    t.log("eatItem: press did not consume", name, "attempt", attempt, "hand", tostring(info.primaryItem),
      "alt", tostring(info.altItem), "dead", tostring(info.dead), "effects",
      CK.json(t.world.statusEffects(t.world.playerId()) or {}))
    t.world.playerRelease()
    t.wait(5)
  end
  return false
end

function CK.queueSum(queue)
  local s = 0
  for _, e in ipairs(queue or {}) do s = s + (tonumber(e.amount) or 0) end
  return s
end

-- expected totals from a queue: sum(value_i * amount_i / maxFood), linear buffs only
function CK.expectedTotals(t, queue, maxFood)
  local buffs = CK.buffsConfig(t).buffs
  local m = {}
  for _, e in ipairs(queue or {}) do
    for _, b in ipairs(e.buffs or {}) do
      local def = buffs[b.id]
      if def and (def.mode == nil or def.mode == "L") then
        m[b.id] = (m[b.id] or 0) + b.value * (e.amount or 0) / maxFood
      end
    end
  end
  return m
end
