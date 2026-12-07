-- Shared helpers of the "cooking" debug scenario (client pane, server script, setup stagehand).
-- Only `root`, `sb` and cookgen are needed, so it works in every script context.
-- Everything goes through the cookgen API of doc/cooking-overhaul/DESIGN.md section 3; the data
-- files are read defensively because their exact top-level layout is owned by other agents.

cooklab = cooklab or {}

local GEN_PATH = "/scripts/cook/cookgen.lua"

cooklab.RARITIES = { "common", "uncommon", "rare", "legendary" }
cooklab.PLANT_TYPES = { "starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus", "nut" }
cooklab.INGREDIENT_TYPES = { "starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus", "nut", "meat", "fish" }
cooklab.FALLBACK_PLANETS = { "garden", "forest", "desert", "savannah", "jungle", "snow", "tundra", "ocean",
  "arctic", "volcanic", "magma", "toxic", "midnight", "scorched", "decayed", "tidewater" }
cooklab.NO_PLANT_PLANETS = { moon = true, asteroids = true, barren = true, barren2 = true, gasgiant = true }

-- station kind -> object candidates (first that exists wins; FU names first, vanilla fallback)
cooklab.STATIONS = {
  kitchen = { "humankitchencounter", "woodencookingtable", "outpostcookingtable" },
  fermenter = { "fermenter" },
  distillery = { "distillery" },
  winepress = { "winepress" },
  mashingtun = { "mashingtun" },
  coffee = { "coffeemachine" },
  campfire = { "campfire", "campfirenew" }
}
cooklab.CHESTS = { "woodenchest", "woodencrate", "outpostcargocrate" }

function cooklab.try(fn, ...)
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
  return nil
end

-- cookgen loader: nil + reason when the module is missing (other agents' work in progress)
function cooklab.gen()
  if type(cookgen) == "table" then return cookgen end
  local ok, err = pcall(require, GEN_PATH)
  if ok and type(cookgen) == "table" then return cookgen end
  return nil, "cookgen not available (" .. tostring(err or GEN_PATH) .. ")"
end

local function assetJson(path)
  return cooklab.try(root.assetJson, path)
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end
cooklab.sortedKeys = sortedKeys

function cooklab.itemExists(name)
  return type(name) == "string" and cooklab.try(root.itemConfig, name) ~= nil
end

-- crop name -> entry ({type, source, seeds, objects}), whatever the file's nesting
function cooklab.crops()
  if cooklab._crops then return cooklab._crops end
  local cfg = assetJson("/cook/crops.config") or {}
  local src = type(cfg.crops) == "table" and cfg.crops or cfg
  local out = {}
  for name, entry in pairs(src) do
    if type(entry) == "table" and type(entry.type) == "string" then out[name] = entry end
  end
  cooklab._crops = out
  return out
end

function cooklab.cropsOfType(ptype)
  local list = {}
  for _, name in ipairs(sortedKeys(cooklab.crops())) do
    if cooklab.crops()[name].type == ptype and cooklab.itemExists(name) then list[#list + 1] = name end
  end
  return list
end

-- meat/fish item -> "meat" | "fish"
function cooklab.meats()
  if cooklab._meats then return cooklab._meats end
  local cfg = assetJson("/cook/meats.config") or {}
  local src = type(cfg.items) == "table" and cfg.items or (type(cfg.meats) == "table" and cfg.meats) or cfg
  local out = {}
  for name, entry in pairs(src) do
    local kind = type(entry) == "table" and entry.kind or entry
    if (kind == "meat" or kind == "fish") then out[name] = kind end
  end
  cooklab._meats = out
  return out
end

function cooklab.meatsOfKind(kind)
  local list = {}
  for _, name in ipairs(sortedKeys(cooklab.meats())) do
    if cooklab.meats()[name] == kind and cooklab.itemExists(name) then list[#list + 1] = name end
  end
  if #list == 0 then
    local fallback = kind == "fish" and { "rawfish", "fish" } or { "alienmeat", "rawham", "rawpoultry" }
    for _, n in ipairs(fallback) do if cooklab.itemExists(n) then list[#list + 1] = n end end
  end
  return list
end

function cooklab.planetTypes()
  if cooklab._planets then return cooklab._planets end
  local themes = assetJson("/cook/themes.config") or {}
  local list = sortedKeys(type(themes.planetThemes) == "table" and themes.planetThemes or {})
  if #list == 0 then list = cooklab.FALLBACK_PLANETS end
  cooklab._planets = list
  return list
end

-- A fake planet world tag (DESIGN.md section 2). `n` makes distinct planets of one type.
function cooklab.fakeWorld(ptype, tier, n)
  tier = math.max(1, math.min(7, math.floor(tonumber(tier) or 1)))
  n = math.floor(tonumber(n) or 1)
  return {
    id = string.format("CelestialWorld:sandbox:%s:%d:%d", ptype, tier, n),
    type = ptype, biome = ptype,
    threat = tier, tier = tier,
    name = string.format("Test %s %d (T%d)", ptype, n, tier),
    celestial = true
  }
end

function cooklab.plantItem(tag, count)
  return { name = tag.crop, count = count or 1, parameters = { cook = tag } }
end

function cooklab.meatItem(item, monster, worldTag, count, elite)
  return { name = item, count = count or 1,
    parameters = { cook = { kind = "meat", monster = monster or "poptop", world = worldTag, elite = elite or nil } } }
end

function cooklab.fishItem(item, catch, worldTag, count)
  return { name = item, count = count or 1, parameters = { cook = { kind = "fish", catch = catch or "water", world = worldTag } } }
end

-- Finds a plant tag of `crop` with the wanted rarity. Varieties exist per planet, so this walks
-- fake planets of `ptype` (n = 1..tries) and their varieties. Returns tag, varietyInfo.
function cooklab.findVariety(crop, rarity, ptype, tier, tries)
  local gen = cooklab.gen()
  if not gen then return nil end
  tries = tries or 300
  for n = 1, tries do
    local w = cooklab.fakeWorld(ptype, tier, n)
    local ids = {}
    local pc = cooklab.try(gen.planetCrops, w)
    if type(pc) == "table" and type(pc[crop]) == "table" then ids = pc[crop] end
    for _, v in ipairs(ids) do
      local tag = { kind = "plant", crop = crop, world = w, seed = n * 7919 + v, variety = v }
      local info = cooklab.try(gen.variety, tag)
      if info and info.rarity == rarity then return tag, info end
    end
    -- crops that do not grow wild there still get a variety from the seed
    local tag = cooklab.try(gen.resolvePlant, { kind = "plant", crop = crop, world = w, seed = n * 104729 })
    if tag then
      local info = cooklab.try(gen.variety, tag)
      if info and info.rarity == rarity then return tag, info end
    end
  end
  return nil
end

-- A tagged ingredient of `itype` (plant type, "meat" or "fish") from `worldTag`. For plants a
-- variety of `rarity` is searched on planets of the same type when rarity is not "common"/nil.
function cooklab.ingredient(itype, worldTag, count, rarity, pick)
  pick = pick or 1
  if itype == "meat" then
    local list = cooklab.meatsOfKind("meat")
    if #list == 0 then return nil end
    return cooklab.meatItem(list[(pick - 1) % #list + 1], "poptop", worldTag, count)
  elseif itype == "fish" then
    local list = cooklab.meatsOfKind("fish")
    if #list == 0 then return nil end
    return cooklab.fishItem(list[(pick - 1) % #list + 1], "water", worldTag, count)
  end
  local list = cooklab.cropsOfType(itype)
  if #list == 0 then return nil end
  local crop = list[(pick - 1) % #list + 1]
  if rarity and rarity ~= "any" then
    local tag = cooklab.findVariety(crop, rarity, worldTag.type, worldTag.tier)
    if tag then return cooklab.plantItem(tag, count) end
    return nil
  end
  local gen = cooklab.gen()
  local tag = { kind = "plant", crop = crop, world = worldTag, seed = 1000 + pick }
  if gen then tag = cooklab.try(gen.resolvePlant, tag) or tag end
  return cooklab.plantItem(tag, count)
end

function cooklab.isMatchable(input)
  if type(input) ~= "table" then return false end
  local gen = cooklab.gen()
  if gen and gen.inputMatchable then return gen.inputMatchable(input) == true end
  return type(input.type) == "string"
end

function cooklab.inputItem(input)
  if type(input.item) == "table" then return input.item[1] end
  return input.item
end

function cooklab.recipes()
  local all = assetJson("/cook/recipes.config") or {}
  if type(all.recipes) == "table" then all = all.recipes end
  return all
end

function cooklab.recipeDef(recipeId)
  local gen = cooklab.gen()
  if gen and gen.recipeDef then return gen.recipeDef(recipeId) end
  return cooklab.recipes()[recipeId]
end

-- a planet-tagged descriptor for a specific crop / meat item input
function cooklab.taggedSpecific(name, worldTag, count, pick)
  local gen = cooklab.gen()
  if gen and gen.cropDef and gen.cropDef(name) then
    local tag = { kind = "plant", crop = name, world = worldTag, seed = 2000 + (pick or 1) }
    return { name = name, count = count, parameters = { cook = cooklab.try(gen.resolvePlant, tag) or tag } }
  end
  local ing = gen and cooklab.try(gen.ingredient, { name = name })
  if ing and ing.kind == "fish" then return cooklab.fishItem(name, "water", worldTag, count) end
  return cooklab.meatItem(name, "poptop", worldTag, count)
end

-- Rolls a recipe for a world tag. `recipeId` optional (else cookgen.pickRecipe).
function cooklab.rollRecipe(worldTag, seed, recipeId)
  local gen, err = cooklab.gen()
  if not gen then return nil, err end
  local id = recipeId
  if not id then
    local ok, r = pcall(gen.pickRecipe, worldTag, seed)
    if not ok then return nil, "pickRecipe: " .. tostring(r) end
    if not r then return nil, "no recipe for " .. tostring(worldTag.type) .. " (no plants there?)" end
    id = r
  end
  local ok, rolled = pcall(gen.rollRecipe, id, worldTag, seed)
  if not ok then return nil, "rollRecipe: " .. tostring(rolled) end
  return rolled
end

function cooklab.recipeItem(cookRecipe)
  return { name = "cook_recipe", count = 1, parameters = { cookRecipe = cookRecipe } }
end

-- Ingredient descriptors (one per recipe input, in slot order) for a rolled recipe.
-- `matching` = how many planet-matchable slots get an ingredient from the recipe's planet;
-- the others come from `otherWorld` (default: a planet of another id).
function cooklab.ingredientsFor(cookRecipe, matching, otherWorld, rarity)
  local def = cooklab.recipeDef(cookRecipe.recipe) or {}
  local home = cookRecipe.world
  otherWorld = otherWorld or cooklab.fakeWorld(home and home.type or "garden", cookRecipe.tier or 1, 9999)
  local list, matched = {}, 0
  for i, input in ipairs(def.inputs or {}) do
    local count = input.count or 1
    if cooklab.isMatchable(input) then
      local w = otherWorld
      if matched < (matching or 0) then w = home; matched = matched + 1 end
      local item
      if input.type then
        item = cooklab.ingredient(input.type, w, count, rarity, i)
      else
        item = cooklab.taggedSpecific(cooklab.inputItem(input), w, count, i)
      end
      if not item then return nil, "no ingredient for " .. tostring(input.type or cooklab.inputItem(input)) end
      list[#list + 1] = item
    else
      list[#list + 1] = { name = cooklab.inputItem(input), count = count }
    end
  end
  return list
end

-- Cooks `cookRecipe` with generated ingredients. Returns the cookgen.cook result table.
function cooklab.cook(cookRecipe, ingredients, count)
  local gen, err = cooklab.gen()
  if not gen then return nil, err end
  local ok, res, match = pcall(gen.cook, cookRecipe, ingredients, count or 1)
  if not ok then return nil, "cook: " .. tostring(res) end
  if not res then return nil, "ingredients do not satisfy the recipe: " .. sb.printJson(match and match.missing or {}) end
  return res
end

-- A ready test food (cookFood table) for a planet type / tier / seed.
function cooklab.testFood(ptype, tier, seed, matching)
  local w = cooklab.fakeWorld(ptype, tier, 1)
  local rec, err = cooklab.rollRecipe(w, seed)
  if not rec then return nil, err end
  local ings, ierr = cooklab.ingredientsFor(rec, matching or 2)
  if not ings then return nil, ierr end
  local res, cerr = cooklab.cook(rec, ings, 1)
  if not res then return nil, cerr end
  return res.food, res
end

function cooklab.foodItem(cookFood, count)
  return { name = "cook_food", count = count or 1, parameters = { cookFood = cookFood } }
end

function cooklab.describe(id, value)
  local gen = cooklab.gen()
  local text = gen and cooklab.try(gen.describeBuff, id, value)
  return text or string.format("%s %+.1f", tostring(id), tonumber(value) or 0)
end

function cooklab.describeList(buffs, sep)
  local parts = {}
  for _, b in ipairs(buffs or {}) do parts[#parts + 1] = cooklab.describe(b.id, b.value) end
  return table.concat(parts, sep or ", ")
end

-- Readable summary of a cookQueue (oldest first)
function cooklab.queueText(queue, maxFood)
  if type(queue) ~= "table" or #queue == 0 then return "queue: empty" end
  local lines, sum = {}, 0
  for i, e in ipairs(queue) do
    sum = sum + (tonumber(e.amount) or 0)
    lines[#lines + 1] = string.format("%d. %s  %.1f/%s  T%s  %s", i, tostring(e.name or "plain"),
      tonumber(e.amount) or 0, tostring(e.fill or "?"), tostring(e.tier or "-"), cooklab.describeList(e.buffs))
  end
  table.insert(lines, 1, string.format("queue: %d entries, %.1f / %s", #queue, sum, tostring(maxFood or "?")))
  return table.concat(lines, "\n")
end

function cooklab.totalsText(totals)
  if type(totals) ~= "table" then return "cookTotals: none" end
  local lines = {}
  -- accept both { id = value } and { {id, value} } shapes
  if #totals > 0 then
    for _, b in ipairs(totals) do lines[#lines + 1] = cooklab.describe(b.id, b.value) end
  else
    for _, id in ipairs(sortedKeys(totals)) do
      local v = totals[id]
      if type(v) == "table" then v = v.value end
      if type(v) == "number" then lines[#lines + 1] = cooklab.describe(id, v) end
    end
  end
  if #lines == 0 then return "cookTotals: empty" end
  return "cookTotals:\n" .. table.concat(lines, "\n")
end
