-- Offline test of the cooking item builders (owner I1, doc/cooking-overhaul/items.md).
-- Plain Lua 5.3/5.4, no engine: a fake root/sb reads JSON assets from assets/cook, then the unpacked FU and
-- vanilla caches (../.cache/unpacked-fu, ../.cache/unpacked-vanilla). Data configs that do not exist yet
-- (crops / recipes / buffs) are replaced by small fixtures below so the builders can still be exercised.
--   cd <repo> && lua5.4 testing/tools/cook_items/t_builders.lua
-- Exit code 0 = all checks passed.

local REPO = (arg and arg[0] or ""):match("^(.*)/testing/tools/cook_items/") or "."
local ROOTS = { REPO .. "/assets/cook", REPO .. "/assets/re", REPO .. "/../.cache/unpacked-fu",
  REPO .. "/../.cache/unpacked-vanilla" }

---------------------------------------------------------------------------------------------- JSON
local function decode(s)
  local i = 1
  local function skip()
    while true do
      local c = s:sub(i, i)
      if c == "" then return end
      if c:match("%s") then i = i + 1
      elseif s:sub(i, i + 1) == "//" then i = (s:find("\n", i, true) or #s) + 1
      elseif s:sub(i, i + 1) == "/*" then i = (select(2, s:find("*/", i + 2, true)) or #s) + 1
      else return end
    end
  end
  local value
  local function str()
    i = i + 1
    local out = {}
    while true do
      local c = s:sub(i, i)
      if c == '"' then i = i + 1; break end
      if c == "\\" then
        local n = s:sub(i + 1, i + 1)
        local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
        if n == "u" then
          local cp = tonumber(s:sub(i + 2, i + 5), 16); i = i + 6
          out[#out + 1] = utf8 and utf8.char(cp) or "?"
        else out[#out + 1] = map[n] or n; i = i + 2 end
      else out[#out + 1] = c; i = i + 1 end
    end
    return table.concat(out)
  end
  function value()
    skip()
    local c = s:sub(i, i)
    if c == "{" then
      i = i + 1; local t = {}
      skip()
      if s:sub(i, i) == "}" then i = i + 1; return t end
      while true do
        skip(); local k = str(); skip(); i = i + 1 -- ':'
        t[k] = value(); skip()
        local d = s:sub(i, i); i = i + 1
        if d == "}" then return t end
      end
    elseif c == "[" then
      i = i + 1; local t = {}
      skip()
      if s:sub(i, i) == "]" then i = i + 1; return t end
      while true do
        t[#t + 1] = value(); skip()
        local d = s:sub(i, i); i = i + 1
        if d == "]" then return t end
      end
    elseif c == '"' then return str()
    elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
    else
      local n = s:match("^-?[%d%.eE%+%-]+", i); i = i + #n
      return tonumber(n)
    end
  end
  return value()
end

local function readFile(path)
  local f = io.open(path, "rb"); if not f then return nil end
  local s = f:read("a"); f:close(); return s
end

local function deepcopy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = deepcopy(v) end
  return o
end

---------------------------------------------------------------------------------------------- fixtures
local FIXTURES = {
  ["/cook/crops.config"] = { wheat = { type = "starch", source = "farm", seeds = { "wheatseed" } },
    carrot = { type = "vegetable", source = "farm", seeds = { "carrotseed" } },
    apple = { type = "fruit", source = "tree" } },
  ["/cook/recipes.config"] = { jam = { name = "Jam", icon = "/items/generic/food/tier2/carrotjuice.png",
    station = "kitchen", category = "food", inputs = { { type = "fruit", count = 1 }, { type = "sweetener", count = 1 },
      { item = "milk", count = 1 } }, outputCount = 1, fill = 35, rottingMultiplier = 1.0, flavours = { "sweet" },
    onEat = { { id = "eat_heal", value = 10 } }, tierWindow = { 1, 7 }, preferredTier = 2, universal = true } },
  ["/cook/buffs.config"] = { buffs = {
    core_health = { name = "Max Health", group = "core", unit = "%", cost = 1, cap = 150, mode = "L",
      pools = { "F", "R", "U", "Ra", "L", "M" }, desc = "+{v}% Max Health" },
    core_damage = { name = "Damage", group = "core", unit = "%", cost = 1, cap = 150, mode = "L",
      pools = { "F", "R", "U", "Ra", "L", "M" }, desc = "+{v}% Damage" },
    mob_speed = { name = "Speed", group = "mobility", unit = "%", cost = 2, cap = 30, mode = "L",
      pools = { "R", "U", "Ra", "L", "M" }, desc = "+{v}% Speed", negative = true } } }
}
local usedFixtures = {}

---------------------------------------------------------------------------------------------- fake engine
local assetCache = {}
local function loadAsset(path)
  if assetCache[path] ~= nil then return assetCache[path] or nil end
  local v
  for _, r in ipairs(ROOTS) do
    local s = readFile(r .. path)
    if s then v = decode(s); break end
  end
  if v == nil and FIXTURES[path] then v = FIXTURES[path]; usedFixtures[#usedFixtures + 1] = path end
  assetCache[path] = v or false
  return v
end

root = {}
function root.assetJson(spec)
  local path, sel = spec:match("^([^:]+):?(.*)$")
  local v = loadAsset(path)
  if v == nil then error("no asset " .. path) end
  for key in sel:gmatch("[^%.]+") do
    if type(v) ~= "table" then error("bad selector " .. spec) end
    v = v[tonumber(key) and tonumber(key) + 1 or key]
    if v == nil then error("no key " .. spec) end
  end
  return deepcopy(v)
end

local itemIndex
local function findItem(name)
  if not itemIndex then
    itemIndex = {}
    for ri = #ROOTS, 1, -1 do
      local p = io.popen('find "' .. ROOTS[ri] .. '/items" "' .. ROOTS[ri] .. '/objects" -type f \\( -name "*.item" -o ' ..
        '-name "*.consumable" -o -name "*.object" -o -name "*.activeitem" \\) 2>/dev/null')
      for file in p:lines() do
        local base = file:match("([^/]+)%.[^.]+$")
        itemIndex[base] = itemIndex[base] or {}
        table.insert(itemIndex[base], 1, file) -- earlier roots win
      end
      p:close()
    end
  end
  for _, file in ipairs(itemIndex[name] or {}) do
    local cfg = decode(readFile(file))
    if cfg and (cfg.itemName == name or cfg.objectName == name) then
      return cfg, file:match("^.*/unpacked%-%a+(/.*/)") or file:match("^.*/assets/%a+(/.*/)")
    end
  end
end

-- Runs an item's builder in a fresh environment, like ItemDatabase::itemConfig.
local loaded
local function runBuilder(builder, directory, config, parameters)
  local saved = build
  build = nil
  loaded = {}
  dofileAsset(builder)
  local c, p = build(directory, config, parameters, nil, nil)
  build = saved
  return c, p
end

function root.itemConfig(desc)
  local name = type(desc) == "table" and desc.name or desc
  local params = type(desc) == "table" and deepcopy(desc.parameters or {}) or {}
  local cfg, dir = findItem(name)
  if not cfg then error("no item " .. tostring(name)) end
  if cfg.builder then
    local env = { build = build, cookitems = cookitems }
    cfg, params = runBuilder(cfg.builder, dir, cfg, params)
  end
  return { directory = dir, config = cfg, parameters = params }
end

local fnvMix = 0
sb = {}
function sb.logWarn(fmt, ...) io.stderr:write("[warn] " .. string.format(fmt, ...) .. "\n") end
function sb.logInfo(fmt, ...) end
function sb.makeRandomSource()
  fnvMix = fnvMix + 1
  return { randu32 = function() return 12345 + fnvMix end }
end
function sb.print(v) return tostring(v) end
function jarray() return {} end
-- like the engine: source path or nil, never an error
originCalls = {}
function root.assetOrigin(path)
  originCalls[#originCalls + 1] = path
  for _, r in ipairs(ROOTS) do
    if readFile(r .. path) then return r end
  end
  return nil
end
function root.treeStemDirectory(n) return "/plants/trees/stems/" .. n .. "/" end
function root.treeFoliageDirectory(n) return "/plants/trees/foliage/" .. n .. "/" end
function jobject() return {} end

function dofileAsset(path)
  for _, r in ipairs(ROOTS) do
    local f = r .. path
    if readFile(f) then return dofile(f) end
  end
  error("no script " .. path)
end

local requiredSet = {}
function require(path)
  if requiredSet[path] then return end
  requiredSet[path] = true
  dofileAsset(path)
end

---------------------------------------------------------------------------------------------- checks
local fails, passes = 0, 0
local function check(cond, msg)
  if cond then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. msg) end
end

local W_PLANT = { id = "CelestialWorld:12:-3:44:5:2", type = "forest", biome = "forest", threat = 3.4, tier = 3,
  name = "Foo III b", celestial = true }
local W_MOON = { id = "CelestialWorld:12:-3:44:5", type = "moon", biome = "moon", threat = 3, tier = 3, name = "Foo III",
  celestial = true }

local function build(name, parameters)
  requiredSet = {}
  local r = root.itemConfig({ name = name, parameters = parameters or {} })
  return r.config, r.parameters
end

local function show(title, c, p)
  print(("--- %s: %s [%s] kind=%s rarity=%s price=%s"):format(title, tostring(p.shortdescription or c.shortdescription),
    type(c.inventoryIcon) == "string" and c.inventoryIcon or "<array>", tostring(c.tooltipKind), tostring(c.rarity),
    tostring(c.price)))
  local f = c.tooltipFields or {}
  for _, k in ipairs({ "headLine1Label", "headLine2Label", "headLine3Label" }) do
    if f[k] and f[k] ~= "" then print("  " .. k .. ": " .. f[k]) end
  end
  for line in tostring(f.linesLabel or ""):gmatch("[^\n]+") do print("  | " .. line) end
  if f.rotTimeLabel then print("  rot: " .. f.rotTimeLabel) end
end

-- The real crop items: point them at our builders the way C3/C4 will.
local function asCrop(name, builder)
  local cfg, dir = findItem(name)
  assert(cfg, name)
  cfg.cookCrop = cfg.cookCrop or name
  return cfg, dir
end

local function buildWith(builder, name, parameters, extra)
  local cfg, dir = findItem(name)
  assert(cfg, "missing item " .. name)
  for k, v in pairs(extra or {}) do cfg[k] = v end
  cfg.builder = builder
  requiredSet = {}
  local c, p = runBuilder(builder, dir, cfg, deepcopy(parameters or {}))
  return c, p
end

local CROP = "/items/buildscripts/cook/buildcrop.lua"
local MEAT = "/items/buildscripts/cook/buildmeat.lua"

-- 1. untagged crop: keeps name/icon, rotting still works, gains "No planet"
do
  local c, p = buildWith(CROP, "carrot", {}, { cookCrop = "carrot" })
  show("untagged carrot", c, p)
  check(c.shortdescription == "Carrot", "untagged carrot keeps its name")
  check(type(p.timeToRot) == "number", "untagged carrot: buildfood chain set timeToRot")
  check(c.tooltipFields.rotTimeLabel ~= nil, "untagged carrot: rot label")
  check(tostring(c.tooltipFields.linesLabel):find("No planet", 1, true), "untagged carrot: No planet line")
  check(c.inventoryIcon == "carroticon.png", "untagged carrot: icon unchanged")
end

-- 2. tagged crop, unresolved variety: resolved, written back, renamed, tinted
do
  local tag = { kind = "plant", crop = "carrot", world = W_PLANT, seed = 12345 }
  local c, p = buildWith(CROP, "carrot", { cook = tag }, { cookCrop = "carrot" })
  show("tagged carrot", c, p)
  check(p.cook and p.cook.variety ~= nil, "tagged carrot: variety written back")
  check(c.shortdescription ~= "Carrot", "tagged carrot: variety name")
  check(c.tooltipFields.linesLabel:find("Foo III b", 1, true), "tagged carrot: planet line")
  check(c.rarity ~= nil, "tagged carrot: rarity")
  local c2, p2 = buildWith(CROP, "carrot", { cook = p.cook }, { cookCrop = "carrot" })
  check(c2.shortdescription == c.shortdescription, "tagged carrot: deterministic rebuild")
  check(c2.inventoryIcon == c.inventoryIcon, "tagged carrot: same icon")
end

-- 3. seed (object item): name goes into parameters so the placed object carries it
do
  local tag = { kind = "plant", crop = "carrot", world = W_PLANT, seed = 12345 }
  local c, p = buildWith(CROP, "carrotseed", { cook = tag }, { cookCrop = "carrot" })
  show("tagged carrot seed", c, p)
  check(type(p.shortdescription) == "string" and p.shortdescription:find("Seed$"), "seed: name in parameters")
  check(p.cook and p.cook.variety ~= nil, "seed: variety in parameters")
  local c3, p3 = buildWith(CROP, "carrotseed", {}, { cookCrop = "carrot" })
  check(p3.shortdescription == nil, "untagged seed keeps its object name")
end

-- 4. sapling: buildsapling chained
do
  local tag = { kind = "plant", crop = "apple", world = W_PLANT, seed = 7 }
  local c, p = buildWith(CROP, "sapling", { cook = tag, stemName = "pineytree" }, {})
  show("tagged sapling", c, p)
  for i, d in ipairs(c.inventoryIcon or {}) do print("  icon", i, d.image) end
  check(type(c.inventoryIcon) == "table" and #c.inventoryIcon >= 1 and c.inventoryIcon[1].image:find("?hueshift=", 1, true), "sapling: buildsapling icon kept and tinted")
  check(type(p.shortdescription) == "string" and p.shortdescription:find("Sapling$"), "sapling: variety name")
end

-- 5. moon tag: no varieties, still a planet line
do
  local tag = { kind = "plant", crop = "wheat", world = W_MOON, seed = 1 }
  local c, p = buildWith(CROP, "wheat", { cook = tag }, { cookCrop = "wheat" })
  show("moon wheat", c, p)
  check(c.tooltipKind:find("^cookingredient"), "moon wheat: tooltip kind")
end

-- 6. meat and fish
do
  local c, p = buildWith(MEAT, "alienmeat", { cook = { kind = "meat", monster = "poptop", world = W_PLANT } },
    { cookMeat = "meat" })
  show("poptop meat", c, p)
  check(type(p.timeToRot) == "number", "meat: rotting chain")
  check(c.tooltipFields.headLine2Label:find("From", 1, true), "meat: creature line")
  local c2, p2 = buildWith(MEAT, "rawfish", { cook = { kind = "fish", catch = "ocean", world = W_PLANT } },
    { cookMeat = "fish" })
  show("ocean fish", c2, p2)
  local c3, p3 = buildWith(MEAT, "alienmeat", { cook = { kind = "meat", monster = "poptop", world = W_PLANT, elite = true } },
    { cookMeat = "meat" })
  check(c3.rarity == "Rare", "elite meat: rare")
  local c4 = buildWith(MEAT, "rawbacon", {}, { cookMeat = "meat" })
  check(c4.tooltipFields.linesLabel:find("No planet", 1, true), "untagged meat: No planet")
end

-- 7. recipe: roll through cookgen, then build
local rolled
do
  requiredSet = {}
  require "/scripts/cook/cookitems.lua"
  local id = cookitems.call("pickRecipe", W_PLANT, 99) or "jam"
  rolled = cookitems.call("rollRecipe", id, W_PLANT, 99)
  check(type(rolled) == "table", "rollRecipe returned a recipe (" .. tostring(id) .. ")")
  local c, p = build("cook_recipe", { cookRecipe = rolled })
  show("rolled recipe", c, p)
  check(c.shortdescription:find("^Recipe: "), "recipe: name")
  check(c.tooltipKind == "cookrecipe", "recipe: tooltip kind")
  local cu = build("cook_recipe", {})
  check(cu.shortdescription == "Unread Recipe", "unrolled recipe")
  check(cookitems.call("worldInfo", W_MOON).hasPlants == false, "moon has no plants (card stays unrolled)")
end

-- 8. food
do
  local food = { recipe = rolled and rolled.recipe or "jam", uid = "x", name = "Frostmelon Jam",
    icon = "/items/generic/food/tier2/carrotjuice.png", directives = "?hueshift=40", tier = 4, fill = 35,
    effectiveness = 0.9, world = W_PLANT,
    buffs = { { id = "core_health", value = 43.2 }, { id = "mob_speed", value = -10 } },
    latents = { { id = "core_damage", value = 10, source = "Frostmelon (Rare)" } },
    dropped = { { id = "mob_speed", value = 5, source = "Dusk Poptop" } },
    onEat = { { id = "eat_heal", value = 10 } }, color = "#7fd0ff", rottingMultiplier = 0.5 }
  local c, p = build("cook_food", { cookFood = food })
  show("food", c, p)
  check(c.shortdescription == "Frostmelon Jam", "food: name")
  check(c.inventoryIcon == "/items/generic/food/tier2/carrotjuice.png?hueshift=40", "food: icon directives")
  check(math.abs((p.timeToRot or 0) - 10800 * 0.5) < 1, "food: timeToRot from rottingMultiplier")
  check(c.rarity == "Uncommon", "food: tier 4 rarity")
  check(c.tooltipFields.linesLabel:find("dropped", 1, true), "food: dropped latent shown")
  local cn, pn = build("cook_food", { cookFood = { name = "Dry Biscuit", tier = 1, fill = 10, rottingMultiplier = 0,
    buffs = {} } })
  check(pn.timeToRot == nil and cn.itemAgingScripts == nil, "food: rottingMultiplier 0 never rots")
  local cd = build("cook_food", { cookFood = { name = "Ale", tier = 2, fill = 10, category = "drink", buffs = {} } })
  check(cd.category == "drink" and cd.emitters[1] == "drinking", "drink category")
  local big = {}
  for i = 1, 30 do big[i] = { id = "core_health", value = i } end
  local cb = build("cook_food", { cookFood = { name = "Feast", tier = 7, fill = 50, buffs = big } })
  check(cb.tooltipKind == "cookfood", "food: long list picks the large tooltip")
  local n = 0
  for _ in cb.tooltipFields.linesLabel:gmatch("[^\n]+") do n = n + 1 end
  check(n <= 21, "food: lines truncated to the large tooltip capacity")
end



-- 8b. icons that do not exist (FU-only art on the vanilla-only profile) fall back; directives sanitised
do
  local food = { recipe = "jam", name = "Ghost Jam", icon = "/items/generic/food/fu_only_missing.png:default",
    directives = "?hueshift=40?addmask=/nope/missing.png;0;0", tier = 2, fill = 20, buffs = {} }
  local c = build("cook_food", { cookFood = food })
  check(c.inventoryIcon == cookitems.DEFAULT_FOOD_ICON .. "?hueshift=40", "missing food icon -> default, bad mask dropped")
  local ok = false
  for _, p in ipairs(originCalls) do if p == "/items/generic/food/fu_only_missing.png" then ok = true end end
  check(ok, "existence checked on the path without frame/directives")
  local c2 = build("cook_food", { cookFood = { name = "Fine", icon = "/items/generic/food/tier1/meatstew.png",
    directives = "hueshift=10", tier = 1, fill = 5, buffs = {} } })
  check(c2.inventoryIcon == "/items/generic/food/tier1/meatstew.png?hueshift=10", "existing icon kept")
  check(readFile(REPO .. "/../.cache/unpacked-vanilla" .. cookitems.DEFAULT_FOOD_ICON) ~= nil, "default food icon is vanilla")
  local rec = { uid = "u", recipe = "nosuchrecipe_xyz", tier = 2, world = W_PLANT, seed = 1, hueShift = 5, buffs = {} }
  local cr = build("cook_recipe", { cookRecipe = rec })
  check(cr.tooltipFields.dishImage == cookitems.RECIPE_CARD .. "?hueshift=5", "recipe with unknown icon -> card sprite")
end

-- 10. cook_recipe active item
local function cardHarness(startParams, startWorld)
  local h = { params = startParams or {}, props = {}, consumed = 0, said = {}, world = startWorld }
  config = { getParameter = function(k, d) local v = h.params[k]; if v == nil then return d end; return v end }
  activeItem = { setArmAngle = function() end, setInstanceValue = function(k, v) h.params[k] = v end,
    setShortDescription = function(v) h.params.shortdescription = v end,
    setDescription = function(v) h.params.description = v end, setInventoryIcon = function(v) h.params.inventoryIcon = v end,
    aimAngleAndDirection = function() return 0, 1 end, ownerAimPosition = function() return { 0, 0 } end,
    setFacingDirection = function() end }
  animator = { setGlobalTag = function() end, playSound = function() end }
  item = { consume = function(n) h.consumed = h.consumed + n; return true end }
  player = { getProperty = function(k, d) if h.props[k] == nil then return d end; return h.props[k] end,
    setProperty = function(k, v) h.props[k] = v end, radioMessage = function(m) h.said[#h.said + 1] = m.text end,
    worldId = function() return h.world.id end }
  world = { cookWorld = function() return h.world end }
  requiredSet = {}
  self = {}
  dofileAsset("/items/cook/cook_recipe.lua")
  init()
  function h.click()
    update(0.016, "primary", false)
    for _ = 1, 20 do update(0.016, "none", false) end
  end
  function h.wait(n) for _ = 1, n do update(0.016, "none", false) end end
  return h
end
local function cardDone() player, world, activeItem, item, animator, config = nil, nil, nil, nil, nil, nil end

-- 10a. no origin: current world rules (moon refuses, planet rolls, learn, duplicate refused)
do
  local h = cardHarness({}, W_MOON)
  check(h.params.cookRecipe == nil, "card: not rolled on a moon")
  h.click()
  check(h.consumed == 0 and #h.said == 1, "card: refused on a moon")
  h.world = W_PLANT
  h.wait(80)
  check(type(h.params.cookRecipe) == "table", "card: rolled after arriving on a planet")
  check(h.params.shortdescription and h.params.shortdescription:find("^Recipe: "), "card: display applied")
  check(h.params.rarity == cookitems.TIER_RARITY[h.params.cookRecipe.tier] and type(h.params.price) == "number",
    "card: rarity and price stored as instance values")
  h.click()
  check(h.consumed == 1, "card: consumed on learn")
  check((h.props.cookRecipes or {})[h.params.cookRecipe.uid] ~= nil, "card: stored in cookRecipes by uid")
  h.click()
  check(h.consumed == 1, "card: duplicate refused, not consumed")
  print("  card messages: " .. table.concat(h.said, " | "))
  cardDone()
end

-- 10b. found on a plant planet, first held on a moon: rolls for the origin
do
  local origin = { id = "CelestialWorld:1:2:3:4", type = "forest", biome = "forest", threat = 6, tier = 6,
    name = "Origin Prime", celestial = true }
  local h = cardHarness({ cookOrigin = origin }, W_MOON)
  local r = h.params.cookRecipe
  check(type(r) == "table" and r.world.id == origin.id, "card: rolled from cookOrigin while on a moon")
  check(type(r) == "table" and r.tier == 6, "card: tiered by the origin planet")
  cardDone()
  local c = build("cook_recipe", { cookOrigin = origin })
  check(c.shortdescription == "Unread Recipe" and c.tooltipFields.linesLabel:find("Origin Prime", 1, true),
    "unrolled card with origin names where it was found")
end

-- 10c. found on a moon, held on a planet: smudged forever, no fallback
do
  local h = cardHarness({ cookOrigin = W_MOON }, W_PLANT)
  h.wait(80)
  check(h.params.cookRecipe == nil, "card: plantless origin never rolls (no fallback)")
  check(h.params.shortdescription == "Smudged Recipe", "card: shows as smudged")
  h.click()
  check(h.consumed == 0 and h.said[1] and h.said[1]:find("smudged", 1, true), "card: smudged message on use")
  cardDone()
  local c = build("cook_recipe", { cookOrigin = W_MOON })
  check(c.shortdescription == "Smudged Recipe", "builder: smudged card")
end

-- 9. tooltip files exist for every kind the builders can choose
do
  for fam, kinds in pairs(cookitems.CAPACITY) do
    for _, k in ipairs(kinds) do
      check(loadAsset("/interface/tooltips/" .. k[1] .. ".tooltip") ~= nil, "tooltip file " .. k[1])
    end
  end
end

if #usedFixtures > 0 then print("(fixtures used for missing assets: " .. table.concat(usedFixtures, ", ") .. ")") end
print(("%d passed, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
