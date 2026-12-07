-- cookgen.lua: deterministic generation for the cooking / agriculture overhaul.
-- Contract: doc/cooking-overhaul/DESIGN.md section 3. API docs: doc/cooking-overhaul/cookgen.md.
--
-- Pure: needs only `root.assetJson` (plus optional root.monsterConfig / root.monsterParameters /
-- root.itemConfig, all wrapped in pcall) and plain Lua 5.3. No world access, no hidden RNG state.
-- Randomness comes from a pure-Lua 64-bit hash + splitmix64 generator seeded from the inputs, so the
-- same inputs give the same outputs in builder scripts, panes, status/object scripts and offline tools.
--
-- Cost: item builders run in a fresh Lua context per build, so everything a builder needs (variety,
-- meat, resolvePlant, ingredient, describeBuff, buffColor) reads only small keyed sub-paths
-- ("/cook/buffs.config:buffs.<id>") and the generated /cook/cookindex.config (latent candidate pools,
-- crops with display names). Whole data files are loaded only by pickRecipe / rollRecipe (and by the
-- fallbacks when the index is missing). Regenerate the index with tools/cook/gen_cookindex.lua.
--
-- Load with: require "/scripts/cook/cookgen.lua"   (defines the global `cookgen`)

cookgen = cookgen or {}
local CG = cookgen

local PATHS = {
  cookgen = "/cook/cookgen.config",
  buffs = "/cook/buffs.config",
  themes = "/cook/themes.config",
  crops = "/cook/crops.config",
  meats = "/cook/meats.config",
  recipes = "/cook/recipes.config",
  wildcrops = "/cook/wildcrops.config",
  index = "/cook/cookindex.config"
}

local cache = {}

-- Drop every cached asset and derived result (tests, hot reload).
function CG.reset()
  cache = {}
end

---------------------------------------------------------------------------------------------------
-- Small helpers

local floor, abs, exp, min, max = math.floor, math.abs, math.exp, math.min, math.max

local function isArray(t)
  return type(t) == "table" and (t[1] ~= nil or next(t) == nil)
end

local function sortedKeys(t)
  local keys = {}
  if type(t) ~= "table" then return keys end
  for k in pairs(t) do
    if type(k) == "string" then keys[#keys + 1] = k end
  end
  table.sort(keys)
  return keys
end

local function contains(list, v)
  if type(list) ~= "table" then return false end
  for _, x in ipairs(list) do
    if x == v then return true end
  end
  return false
end

local function asList(v)
  if v == nil then return {} end
  if type(v) == "table" then return v end
  return { v }
end

local function clamp(v, a, b)
  if v < a then return a end
  if v > b then return b end
  return v
end

local function round(v)
  return floor(v + 0.5)
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = copy(v) end
  return r
end

local function capitalize(s)
  s = tostring(s or "")
  return (s:gsub("^%l", string.upper))
end

local function stripColour(s)
  if type(s) ~= "string" then return s end
  return (s:gsub("%^[^;]*;", ""))
end

-- Normalise a value into a stable string key (JSON numbers may arrive as 12345 or 12345.0).
local function keyOf(v)
  local t = type(v)
  if t == "nil" then return "~" end
  if t == "number" then
    if v == floor(v) and abs(v) < 2 ^ 53 then return string.format("%d", v) end
    return string.format("%.6f", v)
  end
  if t == "boolean" then return v and "T" or "F" end
  return tostring(v)
end

---------------------------------------------------------------------------------------------------
-- Hashing and random numbers (pure Lua, 64-bit integers, identical on every Lua 5.3+)

local FNV_OFFSET = -3750763034362895579 -- 0xcbf29ce484222325
local FNV_PRIME = 1099511628211         -- 0x100000001b3

local function fnv64(s, h)
  h = h or FNV_OFFSET
  for i = 1, #s do
    h = (h ~ s:byte(i)) * FNV_PRIME
  end
  return h
end

-- cookgen.hash(...) -> 64-bit integer from any number of string/number/bool parts.
function CG.hash(...)
  local n = select("#", ...)
  local h = FNV_OFFSET
  for i = 1, n do
    h = fnv64(keyOf((select(i, ...))), h)
    h = fnv64("\31", h)
  end
  return h
end

local Rng = {}
Rng.__index = Rng

local GOLDEN = -7046029254386353131 -- 0x9E3779B97F4A7C15
local MIX1 = -4658895280553007687   -- 0xBF58476D1CE4E5B9
local MIX2 = -7723592293110705685   -- 0x94D049BB133111EB

function Rng:next64()
  self.s = self.s + GOLDEN
  local z = self.s
  z = (z ~ (z >> 30)) * MIX1
  z = (z ~ (z >> 27)) * MIX2
  return z ~ (z >> 31)
end

-- [0, 1)
function Rng:float()
  return (self:next64() >> 11) * (1.0 / 9007199254740992.0)
end

-- integer in [a, b]
function Rng:int(a, b)
  a, b = floor(a), floor(b)
  if b <= a then return a end
  return a + min(b - a, floor(self:float() * (b - a + 1)))
end

function Rng:range(a, b)
  return a + (b - a) * self:float()
end

-- entries: array of { key, weight }; returns key, index (nil when the total weight is 0)
function Rng:weighted(entries)
  local total = 0
  for _, e in ipairs(entries) do
    if e[2] > 0 then total = total + e[2] end
  end
  if total <= 0 then return nil end
  local r = self:float() * total
  for i, e in ipairs(entries) do
    if e[2] > 0 then
      r = r - e[2]
      if r < 0 then return e[1], i end
    end
  end
  for i = #entries, 1, -1 do
    if entries[i][2] > 0 then return entries[i][1], i end
  end
end

-- cookgen.rng(...) -> generator seeded by hashing the parts.
function CG.rng(...)
  return setmetatable({ s = CG.hash(...) }, Rng)
end

---------------------------------------------------------------------------------------------------
-- Asset access (cached; keyed sub-paths wherever possible)

local function assetJson(path)
  if not root or not root.assetJson then return nil end
  local ok, v = pcall(root.assetJson, path)
  if ok then return v end
  return nil
end

-- Valid key sets of the data files (cookindex.config "keys"), so lookups of missing keys never reach
-- the engine: a missing "<file>:<key>" path logs an asset error even when the Lua pcall catches it.
-- keys[file][top] = true (leaf) or a set of valid second-level keys. Files without an entry are unchecked.
local keyed
local function knownKey(file, query)
  if file == "index" then return true end
  if cache.keys == nil then
    local ok, v = false, nil
    if root and root.assetJson then ok, v = pcall(root.assetJson, PATHS.index .. ":keys") end
    cache.keys = (ok and type(v) == "table") and v or false
  end
  local ks = cache.keys and cache.keys[file]
  if type(ks) ~= "table" then return true end
  local top, rest = query:match("^([^%.%[]+)(.*)$")
  if not top then return true end
  local entry = ks[top]
  if entry == nil then return false end
  if type(entry) == "table" then
    local second = rest:match("^%.([^%.%[]+)")
    if second and entry[second] == nil then return false end
  end
  return true
end

-- Keyed read "<file>:<query>", cached; nil when missing.
keyed = function(file, query)
  cache.keyed = cache.keyed or {}
  local full = PATHS[file] .. ":" .. query
  local v = cache.keyed[full]
  if v == nil then
    -- a whole file already in memory answers without another engine round trip
    local whole = cache.data and cache.data[file]
    if whole and not query:find("[%.%[]") then
      v = whole[query]
    elseif knownKey(file, query) then
      v = assetJson(full)
    end
    if v == nil then v = false end
    cache.keyed[full] = v
  end
  if v == false then return nil end
  return v
end

-- A table whose fields are read lazily from the top level of a data file.
local function lazyFile(file)
  return setmetatable({}, { __index = function(_, k) return keyed(file, k) end })
end

-- cookgen.data(name) -> the whole parsed /cook/<name>.config ({} when missing). Only for iteration.
function CG.data(name)
  cache.data = cache.data or {}
  local d = cache.data[name]
  if d == nil then
    d = assetJson(PATHS[name] or name) or {}
    cache.data[name] = d
  end
  return d
end

local function cfg()
  if not cache.cfg then cache.cfg = lazyFile("cookgen") end
  return cache.cfg
end

local function themesData()
  if not cache.themes then cache.themes = lazyFile("themes") end
  return cache.themes
end

local function cropsTop()
  if not cache.cropsTop then cache.cropsTop = lazyFile("crops") end
  return cache.cropsTop
end

local function index()
  if not cache.index then cache.index = lazyFile("index") end
  return cache.index
end

local function budgetConfig()
  if cache.budget then return cache.budget end
  local b = copy(cfg().budget or {})
  local over = keyed("buffs", "budget")
  if type(over) == "table" then
    for k, v in pairs(over) do b[k] = copy(v) end
  end
  b.tiers = b.tiers or { 100, 120, 140, 160, 180, 190, 200 }
  b.fixedShare = b.fixedShare or 0.6
  b.slots = b.slots or { fixed = { 1, 1, 2, 2, 2, 3, 3 }, random = { 1, 1, 2, 2, 2, 3, 3 } }
  b.tradeoffChance = b.tradeoffChance or 0.15
  b.tradeoffRefund = b.tradeoffRefund or 0.75
  cache.budget = b
  return b
end

-- Latent tunables: buffs.config "latents" wins, cookgen.config fills the gaps.
local function latentConfig()
  if cache.latent then return cache.latent end
  local c = cfg()
  local l = keyed("buffs", "latents") or {}
  local lb = c.latentBudget or {}
  local stats = l.stats or {}
  local cstats = c.latentStats or {}
  local r = {
    budget = {
      common = 0,
      uncommon = l.uncommon or lb.uncommon or 10,
      rare = l.rare or lb.rare or 15,
      legendary = l.legendary or lb.legendary or 20
    },
    stats = {
      common = { 0, 0 },
      uncommon = stats.uncommon or cstats.uncommon or { 1, 1 },
      rare = stats.rare or cstats.rare or { 1, 2 },
      legendary = stats.legendary or cstats.legendary or { 1, 2 },
      meat = stats.meat or { 1, 1 },
      elite = stats.elite or c.eliteStats or { 1, 2 }
    },
    rarityOdds = l.rarityShare or c.rarityOdds or { common = 75, uncommon = 18, rare = 6, legendary = 1 },
    growthMult = l.growthMult or c.growthMult or { common = 1, uncommon = 1.25, rare = 1.6, legendary = 2.2 },
    themeWeight = l.themeWeight or c.latentThemeWeight or 8,
    primaryThemeWeight = l.primaryThemeWeight,
    typeNudgeWeight = l.typeNudgeWeight or cropsTop().typeNudgeWeight or c.latentTypeNudge or 2,
    traitWeight = l.traitWeight or c.meatTraitWeight or 4,
    meatThemeWeight = l.meatThemeWeight or c.meatThemeWeight or 4,
    meat = l.meat or c.meatBudget or { 5, 10 },
    elite = l.elite or c.eliteBudget or 15,
    maxContributions = l.maxContributions or c.maxLatentContributions or 5,
    signatureChance = l.signatureChance or c.signatureChance or 0.35
  }
  cache.latent = r
  return r
end

-- Core block tunables (cookgen.config "coreBlock").
local function coreConfig()
  if cache.core then return cache.core end
  local cb = cfg().coreBlock or {}
  local r = {
    ids = cb.ids or { "core_damage", "core_defense", "core_health" },
    shareMode = cb.shareMode or 0.80,
    shareDecayLow = cb.shareDecayLow or 6,
    shareDecayHigh = cb.shareDecayHigh or 20,
    splitConcentration = cb.splitConcentration or 8,
    minSlotPoints = cb.minSlotPoints or 4,
    fuShiftUp = cb.fuShiftUp or 0.10,
    fuShiftDown = cb.fuShiftDown or 0.05,
    flavourOfRest = cb.flavourOfRest or 0.5,
    flavourSlots = cb.flavourSlots or { 1, 1, 1, 2, 2, 2, 2 },
    randomSlots = cb.randomSlots or { 1, 1, 1, 1, 2, 2, 2 },
    latentChance = cb.latentChance or 0.55
  }
  r.set = {}
  for _, id in ipairs(r.ids) do r.set[id] = true end
  cache.core = r
  return r
end

---------------------------------------------------------------------------------------------------
-- Buffs

-- Whole buff table (iteration: recipe rolls and index-less fallbacks only).
local function buffTable()
  return CG.data("buffs").buffs or {}
end

-- One buff definition by id (keyed read).
function CG.buffDef(id)
  if type(id) ~= "string" then return nil end
  local whole = cache.data and cache.data.buffs
  if whole and whole.buffs then return whole.buffs[id] end
  return keyed("buffs", "buffs." .. id)
end

local function sortedBuffIds()
  if not cache.buffIds then cache.buffIds = sortedKeys(buffTable()) end
  return cache.buffIds
end

local function hasPool(b, p)
  return contains(b.pools, p)
end

local function isFlat(b)
  return b ~= nil and (b.mode == "S" or b.mode == "T")
end

local function isScaled(b)
  return b == nil or b.mode == nil or b.mode == "L" or b.mode == "C"
end

-- Never rolled as a positive buff.
local function positiveOk(b)
  return b.negativeOnly ~= true and b.mode ~= "I" and b.aliasOf == nil
end

-- Clean rounding: whole numbers from roundWholeAbove up, one decimal below.
local function clean(v)
  local whole = cfg().roundWholeAbove or 10
  if abs(v) >= whole then
    return v >= 0 and round(v) or -round(-v)
  end
  local r = (v >= 0 and round(v * 10) or -round(-v * 10)) / 10
  if r == floor(r) then r = floor(r) end
  return r
end
CG.round = clean

-- Value of a buff bought with `pts` points: value, points actually used.
local function valueFor(b, pts)
  local cost = b.cost or 1
  if cost <= 0 then cost = 1 end
  if isFlat(b) then
    if pts < cost then return 0, 0 end
    if b.mode == "T" then return 1, cost end
    local steps = floor(pts / cost)
    local cap = b.cap or 1
    if type(cap) ~= "number" or cap < 1 then cap = 1 end
    steps = min(steps, floor(cap))
    return steps, steps * cost
  end
  local v = pts / cost
  if type(b.cap) == "number" and b.cap > 0 and v > b.cap then v = b.cap end
  return v, v * cost
end

-- Clean rounding must not distort the value by more than this share (e.g. 0.05 s -> 0.1 s).
local function roundingOk(b, pts)
  if isFlat(b) then return true end
  local v = valueFor(b, pts)
  if v <= 0 then return false end
  return abs(clean(v) - v) <= (cfg().maxRoundingError or 0.25) * v
end

-- Weight factor that steers picks away from buffs whose food cap would waste most of `pts`.
local function capacityFactor(b, pts)
  if isFlat(b) or type(b.cap) ~= "number" or b.cap <= 0 or pts <= 0 then return 1 end
  return max(0.05, min(1, b.cap * (b.cost or 1) / pts))
end

---------------------------------------------------------------------------------------------------
-- Generated index (cookindex.config) and its fallback

local LATENT_POOLS = { "U", "Ra", "L", "M" }
local INDEX_FIELDS = { "cost", "cap", "mode", "signature", "themes" }

local function cropsFrom(d)
  local src = type(d.crops) == "table" and d.crops or d
  local t = {}
  for _, k in ipairs(sortedKeys(src)) do
    local v = src[k]
    if type(v) == "table" and type(v.type) == "string" then t[k] = v end
  end
  return t
end

-- cookgen.buildIndex(buffsData, cropsData, nameOf) -> the content of cookindex.config.
-- nameOf(crop, def) may return a display name (the offline generator reads the item files).
function CG.buildIndex(buffsData, cropsData, nameOf, extraData)
  local idx = { version = 1, latentPools = {}, crops = {}, cropItems = {}, keys = {} }
  -- key sets for knownKey(): top-level keys, with the id maps expanded one level
  local function keySet(data, expand)
    if type(data) ~= "table" then return nil end
    local ks = {}
    for k, v in pairs(data) do
      if expand and expand[k] and type(v) == "table" then
        local sub = {}
        for k2 in pairs(v) do sub[k2] = true end
        ks[k] = sub
      else
        ks[k] = true
      end
    end
    return ks
  end
  local extra = extraData or {}
  -- expand every object-valued top-level key one level (recipes: top level only, entries are looked up whole)
  local function allTables(data)
    local e = {}
    for k, v in pairs(type(data) == "table" and data or {}) do if type(v) == "table" then e[k] = true end end
    return e
  end
  idx.keys.buffs = keySet(buffsData, allTables(buffsData))
  idx.keys.recipes = keySet(extra.recipes)
  idx.keys.meats = keySet(extra.meats, allTables(extra.meats))
  local bt = (buffsData or {}).buffs or {}
  for _, p in ipairs(LATENT_POOLS) do
    local list = {}
    for _, id in ipairs(sortedKeys(bt)) do
      local b = bt[id]
      if type(b) == "table" and hasPool(b, p) and positiveOk(b) then
        local e = { id = id }
        for _, f in ipairs(INDEX_FIELDS) do e[f] = b[f] end
        list[#list + 1] = e
      end
    end
    idx.latentPools[p] = list
  end
  local crops = cropsFrom(cropsData or {})
  -- crops the wild spawner (C3, wildcrops.config "crops") can place; nil = no spawner data
  local placeable = type(extra.wildcrops) == "table" and type(extra.wildcrops.crops) == "table" and extra.wildcrops.crops or nil
  for _, crop in ipairs(sortedKeys(crops)) do
    local def = crops[crop]
    idx.crops[crop] = {
      type = def.type, source = def.source, themes = def.themes, spawnWeight = def.spawnWeight,
      wild = def.wild, spawn = def.spawn,
      placeable = (placeable == nil) and (def.source == nil or def.source == "farm") or (placeable[crop] ~= nil),
      name = def.name or (nameOf and nameOf(crop, def)) or capitalize(crop)
    }
    for _, i in ipairs(def.produce or def.items or {}) do
      if not idx.cropItems[i] then idx.cropItems[i] = { crop = crop } end
    end
    if not idx.cropItems[crop] then idx.cropItems[crop] = { crop = crop } end
    for _, s in ipairs(def.seeds or {}) do idx.cropItems[s] = { crop = crop, seed = true } end
  end
  return idx
end

local function fallbackIndex()
  if not cache.fallbackIndex then
    cache.fallbackIndex = CG.buildIndex(CG.data("buffs"), CG.data("crops"), nil,
      { wildcrops = assetJson(PATHS.wildcrops) })
  end
  return cache.fallbackIndex
end

-- Latent candidates of a pool: array of { id, cost, cap, mode, signature, themes, ... }
local function latentCandidates(pool)
  cache.pools = cache.pools or {}
  local l = cache.pools[pool]
  if l then return l end
  l = keyed("index", "latentPools." .. pool) or fallbackIndex().latentPools[pool] or {}
  cache.pools[pool] = l
  return l
end

local function cropTable()
  if cache.crops then return cache.crops end
  cache.crops = index().crops or fallbackIndex().crops
  return cache.crops
end

function CG.cropDef(crop)
  if type(crop) ~= "string" then return nil end
  return cropTable()[crop]
end

-- item name -> { crop, seed }
local function cropItem(name)
  if type(name) ~= "string" then return nil end
  if not cache.cropItems then cache.cropItems = index().cropItems or fallbackIndex().cropItems end
  return cache.cropItems[name]
end

-- cookgen.cropName(crop) -> display name ("Wheat"), from the index.
function CG.cropName(crop)
  local def = CG.cropDef(crop)
  if def and type(def.name) == "string" then return def.name end
  return capitalize(crop)
end

local function typeNudges()
  return cropsTop().typeNudges or cfg().typeNudges or {}
end

local function meatItemKind(name)
  if type(name) ~= "string" then return nil end
  cache.meatKinds = cache.meatKinds or {}
  local hit = cache.meatKinds[name]
  if hit ~= nil then return hit or nil end
  local e = keyed("meats", "items." .. name) or keyed("meats", "meats." .. name)
  local kind = false
  if type(e) == "table" and (e.kind == "meat" or e.kind == "fish") then kind = e.kind
  elseif e == "meat" or e == "fish" then kind = e end
  cache.meatKinds[name] = kind
  return kind or nil
end

local function itemConfigKeys(name)
  cache.itemCfg = cache.itemCfg or {}
  local hit = cache.itemCfg[name]
  if hit ~= nil then return hit end
  local r = false
  if root and root.itemConfig then
    local ok, ic = pcall(root.itemConfig, name)
    if ok and type(ic) == "table" and type(ic.config) == "table" then
      r = { cookCrop = ic.config.cookCrop, cookMeat = ic.config.cookMeat }
    end
  end
  cache.itemCfg[name] = r
  return r
end

---------------------------------------------------------------------------------------------------
-- Themes and worlds

local function listOfThemes(v)
  if type(v) == "table" then
    if isArray(v) and #v > 0 then return v end
    if type(v.themes) == "table" then return v.themes end
  elseif type(v) == "string" then
    return { v }
  end
  return nil
end

local function themeElement(theme)
  local te = themesData().themeElement or {}
  local e = te[theme]
  if type(e) == "table" then e = e[1] end
  if type(e) == "string" and e ~= "" then return e end
  return nil
end

local function themeOpposites(theme)
  return asList((themesData().themeOpposite or {})[theme])
end

local function isNoPlantType(t)
  if type(t) ~= "string" then return false end
  local c = cfg()
  if contains(c.noPlantPlanetTypes, t) or contains(themesData().noPlantPlanetTypes, t) then return true end
  for _, p in ipairs(c.noPlantPlanetPrefixes or {}) do
    if t:sub(1, #p) == p then return true end
  end
  return false
end

local function keywordThemes(name)
  if type(name) ~= "string" then return nil end
  name = name:lower()
  for _, e in ipairs(themesData().biomeKeywordThemes or {}) do
    if type(e) == "table" and type(e[1]) == "string" and name:find(e[1], 1, true) then return listOfThemes(e[2]) end
  end
  return nil
end

local function worldKey(w)
  return table.concat({ keyOf(w.id), keyOf(w.type), keyOf(w.biome), keyOf(w.tier), keyOf(w.threat), keyOf(w.celestial) }, "|")
end

-- cookgen.worldInfo(worldTag) -> { id, tier, themes, primaryTheme, themeSet, elements, hasPlants, celestial, name }
function CG.worldInfo(w)
  if type(w) ~= "table" then
    return { tier = 1, themes = {}, themeSet = {}, elements = {}, hasPlants = false, celestial = false }
  end
  cache.world = cache.world or {}
  local key = worldKey(w)
  local hit = cache.world[key]
  if hit then return hit end

  local c = cfg()
  local tMin, tMax = c.tierMin or 1, c.tierMax or 7
  local tier = w.tier
  if type(tier) ~= "number" then tier = round(tonumber(w.threat) or 1) end
  tier = clamp(floor(tier + 0.5), tMin, tMax)

  local celestial = w.celestial
  if celestial == nil then
    celestial = type(w.id) == "string" and w.id:sub(1, 14) == "CelestialWorld"
  end

  local th = themesData()
  local planet = th.planetThemes or {}
  local biome = th.biomeThemes or {}
  local themes = listOfThemes(planet[w.type or ""])
    or listOfThemes(biome[w.biome or ""])
    or listOfThemes(biome[w.type or ""])
    or keywordThemes(w.type) or keywordThemes(w.biome)
    or listOfThemes(th.defaultThemes) or c.defaultThemes or { "earth" }

  local themeSet, elements = {}, {}
  for i, t in ipairs(themes) do
    themeSet[t] = (i == 1) and "primary" or "other"
    local e = themeElement(t)
    if e and not elements[e] then elements[e] = (i == 1) and "primary" or "other" end
  end

  local nonCel = c.nonCelestialHasPlants
  if nonCel == nil then nonCel = th.nonCelestialHasPlants end
  -- Non-celestial worlds whose type is a known planet type (FU planet-like instances, test planets) count as
  -- planets too; ships, stations, dungeon instances and the like have other types and stay plantless.
  local planetLike = type(w.type) == "string" and type(th.planetThemes) == "table" and th.planetThemes[w.type] ~= nil
  local hasPlants = w.id ~= nil and (celestial or nonCel == true or planetLike) and not isNoPlantType(w.type)

  local info = {
    id = w.id, tier = tier, themes = themes, primaryTheme = themes[1], themeSet = themeSet,
    elements = elements, hasPlants = hasPlants and true or false, celestial = celestial and true or false,
    name = w.name or ""
  }
  cache.world[key] = info
  return info
end

-- themes.config "favoured": theme -> set of buff ids
local function favouredSets()
  if cache.favoured then return cache.favoured end
  local th = themesData()
  local src = th.favoured or th.themeBuffs or {}
  local sets = {}
  for theme, ids in pairs(src) do
    if type(ids) == "table" then
      sets[theme] = {}
      for _, id in ipairs(ids) do sets[theme][id] = true end
    end
  end
  cache.favoured = sets
  return sets
end

local ELEMENT_PREFIXES = { "off_el_", "def_res_" }

-- How strongly a buff matches a world's themes: "primary", "other" or nil.
local function themeMatch(id, b, info)
  local best = nil
  local function note(level)
    if level == "primary" then best = "primary" elseif not best then best = level end
  end
  for _, t in ipairs(b.themes or {}) do
    local lvl = info.themeSet[t]
    if lvl then note(lvl) end
  end
  local fav = favouredSets()
  for t, lvl in pairs(info.themeSet) do
    if fav[t] and fav[t][id] then note(lvl) end
  end
  for _, p in ipairs(ELEMENT_PREFIXES) do
    if id:sub(1, #p) == p then
      local lvl = info.elements[id:sub(#p + 1)]
      if lvl then note(lvl) end
    end
  end
  return best
end

local function primaryMult()
  return latentConfig().primaryThemeWeight or themesData().primaryThemeWeight or cfg().primaryThemeMult or 1.5
end

local function themeWeight(id, b, info, mult)
  local m = themeMatch(id, b, info)
  if m == "primary" then return mult * primaryMult() end
  if m == "other" then return mult end
  return 1
end

local function themeWord(theme, index)
  local c = cfg()
  local words = (c.themeWords or {})[theme or ""] or c.fallbackWords or { "Wild" }
  if #words == 0 then words = { "Wild" } end
  return words[((index - 1) % #words) + 1]
end

---------------------------------------------------------------------------------------------------
-- Latent rolls (shared by plants and meat)

-- opts: { budget, pool, statsMin, statsMax, signatureChance, weight = function(id, b) -> w }
local function rollLatents(rng, opts)
  if (opts.budget or 0) <= 0 then return {} end
  local cands = latentCandidates(opts.pool)

  if opts.signatureChance and opts.signatureChance > 0 and rng:float() < opts.signatureChance then
    local entries = {}
    for _, b in ipairs(cands) do
      if b.signature then entries[#entries + 1] = { b, opts.weight(b.id, b) } end
    end
    local b = rng:weighted(entries)
    if b then return { { id = b.id, value = 1, signature = true } } end
  end

  local n = opts.statsMin or 1
  if (opts.statsMax or n) > n and rng:float() < (cfg().secondStatChance or 0.5) then n = n + 1 end
  local per = opts.budget / n
  local flatMin = cfg().latentFlatMinShare or 0.3
  local out, used = {}, {}
  local carry = 0
  for _ = 1, n do
    local pts = per + carry
    local entries = {}
    for _, b in ipairs(cands) do
      if not used[b.id] and not b.signature then
        local ok
        if isFlat(b) then
          ok = (n == 1) and (b.cost or 1) <= pts and (b.cost or 1) >= pts * flatMin
        else
          ok = roundingOk(b, pts)
        end
        if ok then entries[#entries + 1] = { b, opts.weight(b.id, b) * capacityFactor(b, pts) } end
      end
    end
    local b
    -- owner rule: a share of latent picks is one of the three core stats (even odds among them)
    if opts.coreChance and opts.coreChance > 0 and rng:float() < opts.coreChance then
      local coreEntries = {}
      local cset = coreConfig().set
      for _, e in ipairs(entries) do
        if cset[e[1].id] then coreEntries[#coreEntries + 1] = { e[1], 1 } end
      end
      b = rng:weighted(coreEntries)
    end
    b = b or rng:weighted(entries)
    if not b then break end
    used[b.id] = true
    local v, spent = valueFor(b, pts)
    carry = isFlat(b) and 0 or (pts - spent)
    v = clean(v)
    if v ~= 0 then out[#out + 1] = { id = b.id, value = v } end
  end
  return out
end

---------------------------------------------------------------------------------------------------
-- Planet crops and varieties

local function rarityList()
  return cfg().rarities or { "common", "uncommon", "rare", "legendary" }
end

-- cookgen.planetCrops(worldTag) -> { <crop> = { 1, 2, ... } }   (empty on plantless worlds)
-- Only crops the wild spawner can place (index "placeable": wildcrops.config) are listed; tree fruits,
-- kelp and cacti still get varieties through resolvePlant, they are just not advertised here.
-- Types first (typesPerPlanet, each type equally likely before theme affinity), so every type shows up
-- on a large share of planets; then one crop per chosen type, then fill-ups inside the chosen types.
function CG.planetCrops(w)
  local info = CG.worldInfo(w)
  if not info.hasPlants then return {} end
  cache.planet = cache.planet or {}
  local key = keyOf(info.id)
  if cache.planet[key] then return cache.planet[key] end

  local c = cfg()
  local rng = CG.rng("planetCrops", info.id)
  local crops = cropTable()
  local names = sortedKeys(crops)
  local sourceW = c.cropSourceWeight or {}
  local themeW = c.cropThemeWeight or 3
  local typeW = c.cropTypeWeight or {}

  local weightOf, themed = {}, {}
  local byType, typeNames = {}, {}
  for _, crop in ipairs(names) do
    local def = crops[crop]
    local wgt = 0
    if def.wild ~= false and def.spawn ~= false and def.placeable ~= false then
      wgt = (sourceW[def.source or ""] or 1) * (def.spawnWeight or 1)
      for _, t in ipairs(def.themes or {}) do
        if info.themeSet[t] then wgt = wgt * themeW; themed[crop] = true; break end
      end
    end
    weightOf[crop] = wgt
    if wgt > 0 then
      if not byType[def.type] then byType[def.type] = {}; typeNames[#typeNames + 1] = def.type end
      table.insert(byType[def.type], crop)
    end
  end
  table.sort(typeNames)

  -- 1. which types grow here
  local tr = c.typesPerPlanet or { 3, 6 }
  local nTypes = min(#typeNames, max(c.minCropTypes or 3, rng:int(tr[1], tr[2])))
  local typesLeft, chosenTypes = {}, {}
  for _, t in ipairs(typeNames) do typesLeft[#typesLeft + 1] = t end
  for _ = 1, nTypes do
    local entries = {}
    for _, t in ipairs(typesLeft) do
      local wgt = typeW[t] or 1
      for _, crop in ipairs(byType[t]) do
        if themed[crop] then wgt = wgt * (c.typeThemeWeight or 1.5); break end
      end
      entries[#entries + 1] = { t, wgt }
    end
    local t, i = rng:weighted(entries)
    if not t then break end
    table.remove(typesLeft, i)
    chosenTypes[#chosenTypes + 1] = t
  end

  -- 2. one crop per chosen type, then fill up inside the chosen types
  local range = c.cropsPerPlanet or { 6, 11 }
  local want = rng:int(range[1], range[2])
  local chosen, chosenList = {}, {}
  local function take(crop)
    if crop and not chosen[crop] then chosen[crop] = true; chosenList[#chosenList + 1] = crop end
  end
  for _, t in ipairs(chosenTypes) do
    local ce = {}
    for _, crop in ipairs(byType[t]) do ce[#ce + 1] = { crop, weightOf[crop] } end
    take((rng:weighted(ce)))
  end
  while #chosenList < want do
    local entries = {}
    for _, t in ipairs(chosenTypes) do
      for _, crop in ipairs(byType[t]) do
        if not chosen[crop] then entries[#entries + 1] = { crop, weightOf[crop] } end
      end
    end
    local crop = rng:weighted(entries)
    if not crop then break end
    take(crop)
  end

  local cw = c.varietyCountWeights or { 0.5, 0.35, 0.15 }
  local countEntries = {}
  for i, wgt in ipairs(cw) do countEntries[#countEntries + 1] = { i, wgt } end
  table.sort(chosenList)
  local result = {}
  for _, crop in ipairs(chosenList) do
    local n = CG.rng("varietyCount", info.id, crop):weighted(countEntries) or 1
    local ids = {}
    for i = 1, n do ids[i] = i end
    result[crop] = ids
  end
  cache.planet[key] = result
  return result
end

local function varietyRarity(worldId, crop, idx)
  if idx == 0 then return "common" end
  local odds = latentConfig().rarityOdds
  local entries = {}
  for _, r in ipairs(rarityList()) do entries[#entries + 1] = { r, odds[r] or 0 } end
  return CG.rng("rarity", worldId, crop, idx):weighted(entries) or "common"
end

-- cookgen.resolvePlant(tag) -> a copy of the tag with .variety set (the tag itself if already resolved)
function CG.resolvePlant(tag)
  if type(tag) ~= "table" or tag.variety ~= nil then return tag end
  local r = copy(tag)
  local info = CG.worldInfo(tag.world)
  if tag.planted == true and info.hasPlants then
    -- Player-planted untagged seed: the planet's common variety of that crop. A listed common variety
    -- when there is one, else the first common index past the listed ones (variety 0 as a last resort).
    local listed = CG.planetCrops(tag.world)[tag.crop or ""] or {}
    for _, i in ipairs(listed) do
      if varietyRarity(info.id, tag.crop, i) == "common" then r.variety = i; return r end
    end
    for i = #listed + 1, #listed + 64 do
      if varietyRarity(info.id, tag.crop, i) == "common" then r.variety = i; return r end
    end
    r.variety = 0
    return r
  end
  local ids = info.hasPlants and CG.planetCrops(tag.world)[tag.crop or ""] or nil
  if not ids or #ids == 0 then
    r.variety = 1
    return r
  end
  local sw = cfg().varietySpawnWeight or {}
  local entries = {}
  for _, i in ipairs(ids) do
    entries[#entries + 1] = { i, sw[varietyRarity(info.id, tag.crop, i)] or 1 }
  end
  r.variety = CG.rng("resolve", info.id, tag.crop, tag.seed):weighted(entries) or ids[1]
  return r
end

-- "?hueshift=40?saturation=10" (empty when both are 0)
function CG.directives(hue, saturation)
  local d = ""
  if hue and hue ~= 0 then d = d .. "?hueshift=" .. keyOf(round(hue)) end
  if saturation and saturation ~= 0 then d = d .. "?saturation=" .. keyOf(round(saturation)) end
  return d
end

-- cookgen.variety(tag) -> { crop, type, variety, rarity, latents, hueShift, saturation, directives,
--                           name, cropName, theme, growthMult, planetId, varietyKey }   (read-only, cached)
function CG.variety(tag)
  if type(tag) ~= "table" or not tag.crop then return nil end
  tag = CG.resolvePlant(tag)
  local info = CG.worldInfo(tag.world)
  local idx = tag.variety or 1
  cache.variety = cache.variety or {}
  local key = keyOf(info.id) .. "|" .. tag.crop .. "|" .. keyOf(idx) .. "|" .. keyOf(info.hasPlants)
  if cache.variety[key] then return cache.variety[key] end

  local c = cfg()
  local lc = latentConfig()
  local def = CG.cropDef(tag.crop) or {}
  local cropName = CG.cropName(tag.crop)
  local v = {
    crop = tag.crop, type = def.type, variety = idx, rarity = "common", latents = {},
    hueShift = 0, saturation = 0, directives = "", name = cropName, cropName = cropName,
    growthMult = lc.growthMult.common or 1, planetId = info.id
  }
  if info.id then v.varietyKey = keyOf(info.id) .. ":plant:" .. tag.crop .. ":" .. keyOf(idx) end

  if info.hasPlants then
    local rarity = varietyRarity(info.id, tag.crop, idx)
    v.rarity = rarity
    v.growthMult = lc.growthMult[rarity] or 1
    local range = lc.stats[rarity] or { 1, 1 }
    local nudges = {}
    for _, id in ipairs(typeNudges()[def.type or ""] or {}) do nudges[id] = true end
    local tw, nw = lc.themeWeight, lc.typeNudgeWeight
    if rarity ~= "common" then
      v.latents = rollLatents(CG.rng("latents", info.id, tag.crop, idx), {
        budget = lc.budget[rarity] or 0,
        pool = (c.latentPools or {})[rarity] or ({ uncommon = "U", rare = "Ra", legendary = "L" })[rarity],
        statsMin = range[1], statsMax = range[2],
        signatureChance = (rarity == "legendary") and lc.signatureChance or 0,
        coreChance = coreConfig().latentChance,
        weight = function(id, b)
          return themeWeight(id, b, info, tw) * (nudges[id] and nw or 1)
        end
      })
    end

    -- Theme colour: variety i follows theme (i-1) mod #themes.
    local theme = info.themes[((idx - 1) % max(1, #info.themes)) + 1]
    local pal = (c.palette or {})[theme or ""] or {}
    local crng = CG.rng("colour", info.id, tag.crop, idx)
    local hj, sj = c.hueJitter or 0, c.saturationJitter or 0
    v.hueShift = round((pal.hue or 0) + crng:range(-hj, hj))
    v.saturation = round((pal.saturation or 0) + crng:range(-sj, sj) + ((c.raritySaturation or {})[rarity] or 0))
    v.theme = theme
    local base = CG.hash(info.id, tag.crop) % 1024
    v.name = themeWord(theme, base + idx) .. " " .. cropName
  end
  v.directives = CG.directives(v.hueShift, v.saturation)
  for _, l in ipairs(v.latents) do l.source = v.name .. " (" .. capitalize(v.rarity) .. ")" end
  cache.variety[key] = v
  return v
end

---------------------------------------------------------------------------------------------------
-- Meat and fish

local function monsterData(monster)
  cache.monster = cache.monster or {}
  local hit = cache.monster[monster]
  if hit ~= nil then return hit end
  local m = { type = monster, baseParameters = {} }
  if root and root.monsterConfig then
    local ok, mc = pcall(root.monsterConfig, monster)
    if ok and type(mc) == "table" then
      m.baseParameters = mc.baseParameters or {}
      m.shortdescription = mc.shortdescription
      m.categories = mc.categories
    end
  end
  if next(m.baseParameters) == nil and root and root.monsterParameters then
    local ok, p = pcall(root.monsterParameters, monster)
    if ok and type(p) == "table" then
      m.baseParameters = p
      m.shortdescription = m.shortdescription or p.shortdescription
    end
  end
  local name = stripColour(m.shortdescription)
  if type(name) ~= "string" or name == "" then name = capitalize(monster) end
  m.name = name
  cache.monster[monster] = m
  return m
end

-- Dotted path lookup inside a table ("baseParameters.movementSettings.flySpeed").
local function getPath(t, path)
  if type(path) ~= "string" then return nil end
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

local ELEMENTS = { "physical", "fire", "ice", "electric", "poison", "shadow", "cosmic", "radioactive" }

local function hasKeyword(text, words)
  for _, w in ipairs(type(words) == "table" and words or {}) do
    if type(w) == "string" and text:find(w, 1, true) then return true end
  end
  return false
end

local function heuristics()
  if cache.heur == nil then cache.heur = keyed("meats", "heuristics") or false end
  return cache.heur or nil
end

-- One trait rule block of meats.config "heuristics" (any rule matching sets the trait).
local function ruleMatches(rule, m, text, element)
  if hasKeyword(text, rule.keywords) then return true end
  local behavior = getPath(m, rule.behaviorPath or "baseParameters.behavior")
  if type(behavior) == "string" then
    if contains(rule.behaviors, behavior) then return true end
    if type(rule.behaviorContains) == "string" and behavior:lower():find(rule.behaviorContains, 1, true) then return true end
  end
  for _, k in ipairs(type(rule.presentKeys) == "table" and rule.presentKeys or {}) do
    if getPath(m, k) ~= nil then return true end
  end
  if rule.gravityEnabledFalse and getPath(m, rule.gravityEnabledFalse) == false then return true end
  if rule.fromElement and element == rule.fromElement then return true end
  local function inList(pathKey, listKey)
    local v = rule[pathKey] and getPath(m, rule[pathKey])
    return v ~= nil and contains(rule[listKey], v)
  end
  if inList("bodyMaterialPath", "bodyMaterialKinds") or inList("monsterClassPath", "monsterClasses")
    or inList("damageBarPath", "damageBars") or inList("damageTeamTypePath", "damageTeamTypes") then
    return true
  end
  for _, cat in ipairs(type(m.categories) == "table" and m.categories or {}) do
    for _, w in ipairs(type(rule.categoryContains) == "table" and rule.categoryContains or {}) do
      if tostring(cat):lower():find(w, 1, true) then return true end
    end
  end
  if rule.boundBoxPath and rule.boundBoxAreaMin then
    local box = getPath(m, rule.boundBoxPath)
    local scale = tonumber(rule.scalePath and getPath(m, rule.scalePath)) or 1
    if type(box) == "table" and #box == 4 and type(box[1]) == "number" then
      if abs((box[3] - box[1]) * (box[4] - box[2])) * scale * scale >= rule.boundBoxAreaMin then return true end
    end
  end
  for _, k in ipairs(sortedKeys(rule)) do
    local prefix = k:match("^(.+)Path$")
    if prefix and prefix ~= "behavior" and prefix ~= "boundBox" and prefix ~= "scale" then
      local v = getPath(m, rule[k])
      local minV = rule[prefix .. "Min"]
      if type(minV) == "number" then
        if type(v) == "number" and v >= minV then return true end
      elseif rule[prefix .. "s"] == nil and not ({ bodyMaterial = 1, monsterClass = 1, damageBar = 1, damageTeamType = 1 })[prefix] then
        if v == true or (type(v) == "number" and v >= 1) then return true end
      end
    end
  end
  return false
end

local function elementOf(m, text, eh)
  for _, p in ipairs(type(eh.damageKindPaths) == "table" and eh.damageKindPaths or {}) do
    local kind = getPath(m, p)
    if type(kind) == "string" then
      kind = kind:lower()
      local keys = sortedKeys(eh.damageKinds or {})
      table.sort(keys, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
      for _, k in ipairs(keys) do
        if kind:find(k, 1, true) then return eh.damageKinds[k] end
      end
    end
  end
  local best, bestV = nil, nil
  local thr = eh.resistanceThreshold or 0.6
  for _, e in ipairs(ELEMENTS) do
    if e ~= "physical" then
      local res = eh.resistancePath and getPath(m, (eh.resistancePath:gsub("<element>", e)))
      local imm = eh.immunityPath and getPath(m, (eh.immunityPath:gsub("<element>", e)))
      if type(res) == "number" and res >= thr and (not eh.immunityPath or (type(imm) == "number" and imm >= 1))
        and (not bestV or res > bestV) then
        best, bestV = e, res
      end
    end
  end
  if best then return best end
  for _, e in ipairs(ELEMENTS) do
    if hasKeyword(text, (eh.keywords or {})[e]) then return e end
  end
  return eh.default
end

-- Fallback (no meats.config heuristics): cookgen.config traitHeuristics.
local function fallbackTraits(m, text, traits)
  local h = cfg().traitHeuristics or {}
  for _, trait in ipairs(sortedKeys(h.keywords or {})) do
    if hasKeyword(text, h.keywords[trait]) then traits[trait] = 1 end
  end
  local p = m.baseParameters
  local function stat(s) return getPath(p, "statusSettings.stats." .. s .. ".baseValue") end
  for _, e in ipairs(ELEMENTS) do
    local v = stat(e .. "Resistance")
    if e ~= "physical" and type(v) == "number" and v >= (h.elementResistance or 0.5) then traits["element_" .. e] = 1 end
  end
  local phys = stat("physicalResistance")
  if type(phys) == "number" and phys >= (h.armouredPhysical or 0.3) then traits.armoured = 1 end
  local hp = stat("maxHealth")
  if type(hp) == "number" and hp >= (h.largeHealth or 80) then traits.large = 1 end
  local ms = p.movementSettings
  if type(ms) == "table" then
    if ms.gravityEnabled == false then traits.flying = 1 end
    if type(ms.flySpeed) == "number" and ms.flySpeed >= (h.fastFlySpeed or 20) then traits.fast = 1 end
    if type(ms.runSpeed) == "number" and ms.runSpeed >= (h.fastRunSpeed or 14) then traits.fast = 1 end
  end
  local kind = tostring(getPath(p, "touchDamage.damageSourceKind") or ""):lower()
  for _, e in ipairs(ELEMENTS) do
    if e ~= "physical" and kind:find(e, 1, true) then traits["element_" .. e] = 1 end
  end
end

-- cookgen.monsterTraits(monsterType) -> { <trait> = weight factor (1, or 0.5 for theme-derived) }
function CG.monsterTraits(monster)
  cache.traits = cache.traits or {}
  if cache.traits[monster] then return cache.traits[monster] end
  local traits = {}
  local pseudo = keyed("meats", "pseudoMonsterTraits." .. monster)
  if type(pseudo) == "table" then
    for _, t in ipairs(pseudo) do traits[t] = 1 end
  else
    local m = monsterData(monster)
    local parts = { monster, m.shortdescription or "" }
    for _, c in ipairs(type(m.categories) == "table" and m.categories or {}) do parts[#parts + 1] = tostring(c) end
    local text = table.concat(parts, " "):lower()
    local h = heuristics()
    if h then
      local eh = type(h.element) == "table" and h.element or {}
      local element = elementOf(m, text, eh)
      if element and not (element == "physical" and eh.physicalMeansNone) then traits["element_" .. element] = 1 end
      for _, trait in ipairs(sortedKeys(h)) do
        local rule = h[trait]
        if trait ~= "element" and type(rule) == "table" and not isArray(rule) then
          if trait == "predator" then
            -- hostile unless a critter or a passive/friendly team
            traits.__predatorRule = rule
          elseif ruleMatches(rule, m, text, element) then
            traits[trait] = 1
          end
        end
      end
      local pr = traits.__predatorRule
      traits.__predatorRule = nil
      if pr and not traits.critter then
        local team = getPath(m, pr.damageTeamTypePath or "baseParameters.damageTeamType")
        if not contains(pr.notDamageTeamTypes, team) then traits.predator = 1 end
      end
    else
      fallbackTraits(m, text, traits)
    end
  end
  for _, t in ipairs(asList(keyed("meats", "monsterTraits." .. monster))) do traits[t] = 1 end
  cache.traits[monster] = traits
  return traits
end

local function fishTraits(catch)
  catch = tostring(catch or "")
  local traits = {}
  local def = keyed("meats", "fishDefaultTraits") or cfg().fishBaseTraits or { "aquatic" }
  for _, t in ipairs(def) do traits[t] = 1 end
  local listed = keyed("meats", "fishCatchTraits." .. catch) or (cfg().catchTraits or {})[catch]
  if type(listed) == "table" then
    for _, t in ipairs(listed) do traits[t] = 1 end
  else
    local lc = catch:lower()
    for _, e in ipairs(keyed("meats", "fishCatchKeywords") or {}) do
      if type(e) == "table" and type(e[1]) == "string" and lc:find(e[1], 1, true) then
        for _, t in ipairs(asList(e[2])) do traits[t] = 1 end
        break
      end
    end
  end
  return traits
end

local function traitBuffSets()
  if cache.traitBuffs then return cache.traitBuffs end
  local sets = {}
  local function add(src)
    for trait, ids in pairs(type(src) == "table" and src or {}) do
      if type(ids) == "table" then
        sets[trait] = sets[trait] or {}
        for _, id in ipairs(ids) do sets[trait][id] = true end
      end
    end
  end
  local own = keyed("meats", "traitBuffs") or keyed("meats", "traits")
  if own then add(own) else add(cfg().traitBuffs) end
  cache.traitBuffs = sets
  return sets
end

-- cookgen.meat(tag) -> { kind, creature, latents, name, hueShift, saturation, directives, planetId,
--                        varietyKey, traits, elite }   (read-only, cached)
function CG.meat(tag)
  if type(tag) ~= "table" then return nil end
  local kind = tag.kind == "fish" and "fish" or "meat"
  local creature = (kind == "fish") and (tag.catch or "water") or (tag.monster or "unknown")
  local info = CG.worldInfo(tag.world)
  local elite = tag.elite == true
  cache.meat = cache.meat or {}
  local key = table.concat({ kind, creature, keyOf(info.id), keyOf(elite), keyOf(info.primaryTheme) }, "|")
  if cache.meat[key] then return cache.meat[key] end

  local c = cfg()
  local lc = latentConfig()
  local traits = (kind == "fish") and fishTraits(creature) or CG.monsterTraits(creature)
  if traits.elite then elite = true end
  -- Creatures without an element take the world's primary element at half trait weight.
  local hasElement = false
  for t in pairs(traits) do if t:sub(1, 8) == "element_" then hasElement = true end end
  local effTraits = traits
  if not hasElement and info.primaryTheme then
    local e = themeElement(info.primaryTheme)
    if e then
      effTraits = copy(traits)
      effTraits["element_" .. e] = 0.5
    end
  end
  local baseName
  if kind == "fish" then baseName = capitalize(creature)
  elseif keyed("meats", "pseudoMonsterTraits." .. creature) then baseName = capitalize(creature)
  else baseName = monsterData(creature).name end
  local r = {
    kind = kind, creature = creature, latents = {}, name = baseName, hueShift = 0, saturation = 0,
    planetId = info.id, traits = traits, elite = elite
  }
  if info.id then
    r.varietyKey = keyOf(info.id) .. ":" .. kind .. ":" .. creature .. (elite and ":elite" or "")
    local rng = CG.rng("meat", kind, creature, info.id, elite)
    local budget
    if elite then budget = lc.elite else budget = rng:int(lc.meat[1] or 5, lc.meat[2] or 10) end
    local statRange = elite and lc.stats.elite or lc.stats.meat
    local sets = traitBuffSets()
    local trW = keyed("meats", "traitWeight") or lc.traitWeight
    local thW = keyed("meats", "themeWeight") or lc.meatThemeWeight
    -- pseudo monsters (heck bushes, meat plants...) bring their own themes
    local winfo = info
    local extra = keyed("meats", "pseudoMonsterThemes." .. creature)
    if type(extra) == "table" then
      winfo = copy(info)
      for _, t in ipairs(extra) do
        if not winfo.themeSet[t] then winfo.themeSet[t] = "other" end
        local e = themeElement(t)
        if e and not winfo.elements[e] then winfo.elements[e] = "other" end
      end
    end
    r.latents = rollLatents(rng, {
      budget = budget, pool = c.meatPool or "M", statsMin = statRange[1], statsMax = statRange[2],
      signatureChance = 0,
      coreChance = coreConfig().latentChance,
      weight = function(id, b)
        local f = 0
        for trait, factor in pairs(effTraits) do
          if sets[trait] and sets[trait][id] and factor > f then f = factor end
        end
        local w = (f > 0) and max(1, trW * f) or 1
        return w * themeWeight(id, b, winfo, thW)
      end
    })
    local pal = (c.palette or {})[info.primaryTheme or ""] or {}
    r.hueShift = pal.hue or 0
    r.saturation = pal.saturation or 0
    r.theme = info.primaryTheme
    local words = (c.themeWords or {})[info.primaryTheme or ""] or c.fallbackWords or { "Wild" }
    r.name = themeWord(info.primaryTheme, (CG.hash(info.id, creature) % max(1, #words)) + 1) .. " " .. baseName
  end
  r.directives = CG.directives(r.hueShift, r.saturation)
  local src = r.name .. (elite and " (Elite)" or "")
  for _, l in ipairs(r.latents) do l.source = src end
  cache.meat[key] = r
  return r
end

---------------------------------------------------------------------------------------------------
-- Ingredients

-- cookgen.ingredient(itemDescriptor) -> { name, kind = "plant"|"meat"|"fish"|"seed"|"item", type, crop,
--     planetId, latents, varietyKey, display, varietyName, rarity, tag }
function CG.ingredient(d)
  if type(d) == "string" then d = { name = d } end
  if type(d) ~= "table" then return nil end
  local name = d.name or d.item
  local params = type(d.parameters) == "table" and d.parameters or {}
  local tag = type(params.cook) == "table" and params.cook or nil
  local ci = cropItem(name)
  local ing = { name = name, kind = "item", latents = {}, display = name }

  local kind
  if ci and ci.seed then
    kind = "seed"
  elseif tag and (tag.kind == "plant" or tag.kind == "meat" or tag.kind == "fish") then
    kind = tag.kind
  elseif ci then
    kind = "plant"
  else
    kind = meatItemKind(name)
    if not kind then
      local ic = itemConfigKeys(name)
      if ic and ic.cookCrop then kind = "plant"; ci = { crop = ic.cookCrop }
      elseif ic and (ic.cookMeat == "meat" or ic.cookMeat == "fish") then kind = ic.cookMeat end
    end
  end
  ing.kind = kind or "item"

  if ing.kind == "plant" then
    local crop = (tag and tag.crop) or (ci and ci.crop) or name
    ing.crop = crop
    ing.type = (CG.cropDef(crop) or {}).type
    if tag and type(tag.world) == "table" and tag.world.id then
      local ptag = copy(tag)
      ptag.crop = crop
      ptag = CG.resolvePlant(ptag)
      local v = CG.variety(ptag)
      ing.planetId = tag.world.id
      ing.varietyKey = v.varietyKey
      ing.latents = v.latents
      ing.rarity = v.rarity
      ing.varietyName = v.name
      ing.display = v.name
      ing.tag = ptag
    else
      ing.varietyName = CG.cropName(crop)
      ing.display = ing.varietyName
    end
  elseif ing.kind == "meat" or ing.kind == "fish" then
    ing.type = ing.kind
    if tag and type(tag.world) == "table" and tag.world.id then
      local m = CG.meat({ kind = ing.kind, monster = tag.monster, catch = tag.catch, world = tag.world, elite = tag.elite })
      ing.planetId = tag.world.id
      ing.varietyKey = m.varietyKey
      ing.latents = m.latents
      ing.display = m.name
      ing.varietyName = m.name
      ing.tag = tag
    end
  end
  return ing
end

---------------------------------------------------------------------------------------------------
-- Recipes

local function recipeTable()
  local d = CG.data("recipes")
  if type(d.recipes) == "table" and d.recipes.inputs == nil then return d.recipes end
  return d
end

-- One recipe definition (keyed read).
function CG.recipeDef(id)
  if type(id) ~= "string" then return nil end
  local whole = cache.data and cache.data.recipes
  local r
  if whole then r = recipeTable()[id] else r = keyed("recipes", id) end
  if type(r) == "table" and type(r.inputs) == "table" then return r end
  return nil
end

local function sortedRecipeIds()
  if cache.recipeIds then return cache.recipeIds end
  local t = recipeTable()
  local ids = {}
  for _, k in ipairs(sortedKeys(t)) do
    if type(t[k]) == "table" and type(t[k].inputs) == "table" then ids[#ids + 1] = k end
  end
  cache.recipeIds = ids
  return ids
end

-- Drop weight of a recipe on a planet of tier t (0 when outside its window or not a blueprint).
function CG.dropWeight(def, t)
  if def.generic or def.blueprint == false or def.drop == false or def.joke == true then return 0 end
  local win = def.tierWindow or { def.minTier or 1, 7 }
  if t < (win[1] or 1) or t > (win[2] or 7) then return 0 end
  local c = cfg()
  local w
  if def.universal then
    w = c.universalWeight or 0.6
  else
    local pT = def.preferredTier or win[1] or 1
    local sigma = c.dropSigma or 1
    w = exp(-((t - pT) ^ 2) / (2 * sigma * sigma))
  end
  return w * (def.dropWeight or 1)
end

-- cookgen.pickRecipe(worldTag, seed) -> recipeId or nil (plantless worlds never get recipes)
function CG.pickRecipe(w, seed)
  local info = CG.worldInfo(w)
  if not info.hasPlants then return nil end
  cache.pickEntries = cache.pickEntries or {}
  local entries = cache.pickEntries[info.tier]
  if not entries then
    entries = {}
    local t = recipeTable()
    for _, id in ipairs(sortedRecipeIds()) do
      local wgt = CG.dropWeight(t[id], info.tier)
      if wgt > 0 then entries[#entries + 1] = { id, wgt } end
    end
    cache.pickEntries[info.tier] = entries
  end
  return (CG.rng("pickRecipe", info.id, seed):weighted(entries))
end

local function flavourPool(flavour)
  local f = (themesData().flavours or {})[flavour]
  if type(f) ~= "table" then return {} end
  if isArray(f) then return f end
  return f.pool or f.buffs or f.fixed or {}
end

local function recipeFlavours(def)
  local fl = def.flavours
  if type(fl) == "string" then fl = { fl } end
  if type(fl) == "table" and #fl > 0 then return fl end
  local c = cfg()
  for _, inp in ipairs(def.inputs or {}) do
    if inp.type and (c.flavourByType or {})[inp.type] then return { c.flavourByType[inp.type] } end
  end
  local df = themesData().defaultFlavour
  if type(df) == "table" then df = df[def.category or "food"] or df.food end
  return { type(df) == "string" and df or c.defaultFlavour or "hearty" }
end

-- FU effect translation -> list of fixed buff ids, number of forced trade-off slots
local function translateEffects(def)
  local th = themesData()
  local map = th.fuEffectMap or {}
  local patterns = th.fuEffectPatterns or {}
  local ids, seen, tradeoffs = {}, {}, 0
  local function addId(id)
    if type(id) ~= "string" or seen[id] then return end
    local b = CG.buffDef(id)
    if b and positiveOk(b) and (b.cost or 0) > 0 then seen[id] = true; ids[#ids + 1] = id end
  end
  local function entry(e)
    if type(e) == "string" then
      if e == "tradeoff" then tradeoffs = tradeoffs + 1 else addId(e) end
    elseif type(e) == "table" then
      if isArray(e) then
        for _, x in ipairs(e) do entry(x) end
      else
        for _, x in ipairs(asList(e.buffs or e.fixed or e.id)) do addId(x) end
        if e.tradeoff then tradeoffs = tradeoffs + 1 end
      end
    end
  end
  for _, eff in ipairs(asList(def.fuEffects)) do
    local name = type(eff) == "table" and (eff.effect or eff.name) or eff
    if type(name) == "string" then
      local m = map[name]
      if m == nil then
        for _, p in ipairs(patterns) do
          if type(p) == "table" and type(p[1]) == "string" and name:match(p[1]) then m = p[2]; break end
        end
      end
      if m == nil then
        -- "maxhealthboost*" style keys
        for _, k in ipairs(sortedKeys(map)) do
          if k:find("*", 1, true) then
            local pat = "^" .. k:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
            if name:match(pat) then m = map[k]; break end
          end
        end
      end
      entry(m)
    end
  end
  return ids, tradeoffs
end

local function tradeoffSet(flavours)
  local src = themesData().tradeoffs or {}
  local set = {}
  for _, f in ipairs(flavours) do
    local e = src[f]
    if type(e) == "table" and not isArray(e) then e = e.buffs or e.ids end
    for _, id in ipairs(asList(e)) do if type(id) == "string" then set[id] = true end end
  end
  return set
end

-- cookgen.slotCounts(tier) -> { core = 3, flavour = n, random = n } (recipe roll layout of that tier)
function CG.slotCounts(tier)
  local cc = coreConfig()
  local t = clamp(floor(tier or 1), 1, 7)
  return { core = #cc.ids, flavour = cc.flavourSlots[t] or 1, random = cc.randomSlots[t] or 1 }
end

-- Core share s in [0,1]: asymmetric Laplace with mode m, decay lo below and hi above, truncated to [0,1],
-- sampled by inverse CDF.
function CG.sampleCoreShare(rng, m, lo, hi)
  local cc = coreConfig()
  m, lo, hi = m or cc.shareMode, lo or cc.shareDecayLow, hi or cc.shareDecayHigh
  local massLow = (1 - exp(-lo * m)) / lo
  local massHigh = (1 - exp(-hi * (1 - m))) / hi
  local v = rng:float() * (massLow + massHigh)
  local s
  if v < massLow then
    s = m + math.log(lo * v + exp(-lo * m)) / lo
  else
    s = m - math.log(max(1e-300, 1 - hi * (v - massLow))) / hi
  end
  return clamp(s, 0, 1)
end

local function normal(rng)
  local u1 = 1 - rng:float()
  local u2 = rng:float()
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

-- Gamma(alpha, 1) sample (Marsaglia-Tsang; alpha < 1 by the boost alpha+1 then u^(1/alpha)).
local function gammaSample(rng, alpha)
  if alpha < 1 then
    return gammaSample(rng, alpha + 1) * (1 - rng:float()) ^ (1 / alpha)
  end
  local d = alpha - 1 / 3
  local c = 1 / math.sqrt(9 * d)
  for _ = 1, 64 do
    local x = normal(rng)
    local v = 1 + c * x
    if v > 0 then
      v = v * v * v
      local u = 1 - rng:float()
      if math.log(u) < 0.5 * x * x + d - d * v + d * math.log(v) then return d * v end
    end
  end
  return alpha -- practically unreachable; keeps the function total
end

-- Symmetric Dirichlet(alpha, ... n times) weights.
function CG.sampleSplit(rng, n, alpha)
  alpha = alpha or coreConfig().splitConcentration
  local g, sum = {}, 0
  for i = 1, n do g[i] = gammaSample(rng, alpha); sum = sum + g[i] end
  for i = 1, n do g[i] = (sum > 0) and g[i] / sum or 1 / n end
  return g
end

-- cookgen.rollRecipe(recipeId, worldTag, seed) -> cookRecipe (DESIGN section 6) or nil
-- Layout (owner rule, buffs.md 13): a core block of s x B (s random, asymmetric Laplace with mode 0.8) split
-- over core_damage, core_defense, core_health by Dirichlet(8,8,8) weights; the rest, half flavour fixed buffs and
-- half random buffs.
function CG.rollRecipe(recipeId, w, seed)
  local def = CG.recipeDef(recipeId)
  if not def then return nil end
  local info = CG.worldInfo(w)
  local c = cfg()
  local cc = coreConfig()
  local bud = budgetConfig()
  local t = info.tier
  local B = bud.tiers[t] or bud.tiers[#bud.tiers]
  local rng = CG.rng("rollRecipe", info.id, recipeId, seed)
  local coreShare = CG.sampleCoreShare(rng)
  local corePts = B * coreShare
  local fixedPts = B * (1 - coreShare) * cc.flavourOfRest
  local randPts = B * (1 - coreShare) - fixedPts
  -- fewer slots when the rest is small; slots below minSlotPoints are skipped (their points go to the core)
  local nF = min(max(1, cc.flavourSlots[t] or 1), floor(fixedPts / cc.minSlotPoints))
  local nR = min(max(0, cc.randomSlots[t] or 1), floor(randPts / cc.minSlotPoints))
  local skipped = 0
  if nF <= 0 then nF = 0; skipped = skipped + fixedPts; fixedPts = 0 end
  if nR <= 0 then nR = 0; skipped = skipped + randPts; randPts = 0 end
  local bt = buffTable()
  local ids = sortedBuffIds()
  local maxSig = bud.maxSignaturesPerFood or c.maxSignaturesPerFood or 1
  local isCore = cc.set

  local flavours = recipeFlavours(def)
  local poolSet, poolList = {}, {}
  for _, f in ipairs(flavours) do
    for _, id in ipairs(flavourPool(f)) do
      if bt[id] and not isCore[id] and positiveOk(bt[id]) and not poolSet[id] then poolSet[id] = true; poolList[#poolList + 1] = id end
    end
  end
  local translated, forcedTradeoffs = translateEffects(def)

  local buffs, byId = {}, {}
  local sigCount = 0
  local function addBuff(id, value, flags)
    local e = { id = id, value = value }
    for k, v in pairs(flags or {}) do e[k] = v end
    buffs[#buffs + 1] = e
    byId[id] = e
    if bt[id].signature then sigCount = sigCount + 1 end
    return e
  end
  local function candidateOk(b, pts)
    if not positiveOk(b) then return false end
    if isFlat(b) then
      if (b.cost or 1) > pts then return false end
      if b.signature and sigCount >= maxSig then return false end
      return true
    end
    return roundingOk(b, pts)
  end

  -- Core block: Dirichlet split (mode = even); FU effects that map to a core stat nudge the weights.
  local shares, coreShift = CG.sampleSplit(rng, #cc.ids, cc.splitConcentration), {}
  for _, id in ipairs(translated) do
    if isCore[id] and not coreShift[id] then
      coreShift[id] = true
      for i, cid in ipairs(cc.ids) do
        shares[i] = shares[i] * ((cid == id) and (1 + cc.fuShiftUp) or (1 - cc.fuShiftDown))
      end
    end
  end
  local sum = 0
  for _, s in ipairs(shares) do sum = sum + s end
  local coreSpill = 0
  for i, id in ipairs(cc.ids) do
    if bt[id] then
      local v, used = valueFor(bt[id], corePts * shares[i] / sum)
      coreSpill = coreSpill + corePts * shares[i] / sum - used
      addBuff(id, v, { fixed = true, core = true })
    else
      coreSpill = coreSpill + corePts * shares[i] / sum
    end
  end
  local shifted = {}
  for _, id in ipairs(cc.ids) do if coreShift[id] then shifted[#shifted + 1] = id end end

  -- Flavour fixed buffs: translated non-core FU stats first, then the flavour pool (themes x1.5).
  local fixedIds = {}
  local per = (nF > 0) and fixedPts / nF or 0
  for _, id in ipairs(translated) do
    if not isCore[id] and #fixedIds < nF then fixedIds[#fixedIds + 1] = id end
  end
  local chosen = {}
  for _, id in ipairs(fixedIds) do chosen[id] = true end
  local ftw = c.fixedThemeWeight or 1.5
  while #fixedIds < nF do
    local entries = {}
    for _, id in ipairs(poolList) do
      local b = bt[id]
      if not chosen[id] and candidateOk(b, per) then
        entries[#entries + 1] = { id, themeWeight(id, b, info, ftw) * capacityFactor(b, per) }
      end
    end
    if #entries == 0 then
      for _, id in ipairs(ids) do
        local b = bt[id]
        if not chosen[id] and not isCore[id] and hasPool(b, "F") and candidateOk(b, per) then
          entries[#entries + 1] = { id, themeWeight(id, b, info, ftw) * capacityFactor(b, per) }
        end
      end
    end
    local id = rng:weighted(entries)
    if not id then break end
    chosen[id] = true
    fixedIds[#fixedIds + 1] = id
  end
  local spill = 0
  if #fixedIds == 0 then
    spill = fixedPts
    if nR == 0 then skipped = skipped + spill; spill = 0 end
  else
    per = fixedPts / #fixedIds
    for _, id in ipairs(fixedIds) do
      local pts = per + spill
      local v, used = valueFor(bt[id], pts)
      spill = pts - used
      if v ~= 0 then addBuff(id, v, { fixed = true }) end
    end
  end

  -- Random slots (never core ids; trade-offs never core).
  local rtw = bud.themeWeightRandom or c.randomThemeWeight or 2
  local rfw = bud.flavourWeightRandom or c.randomFlavourWeight or 1.5
  local toSet = tradeoffSet(flavours)
  local opposites, oppositeRes = {}, {}
  for _, th in ipairs(info.themes) do
    for _, o in ipairs(themeOpposites(th)) do
      opposites[o] = true
      local e = themeElement(o)
      if e then oppositeRes["def_res_" .. e] = true end
    end
  end
  local glass = themesData().glassCannon
  local carry = spill
  local slotPts = nR > 0 and randPts / nR or 0
  if nR == 0 then carry = carry + randPts end
  local extraMin = c.extraSlotMinPoints or 8
  local maxSlots = nR + (c.maxExtraSlots or 1)
  local s = 0
  while s < nR or (s < maxSlots and carry >= extraMin) do
    s = s + 1
    local extra = s > nR
    local pts = (extra and 0 or slotPts) + carry
    carry = 0
    local forcedPick = nil
    local tradeoff = not extra and ((s <= forcedTradeoffs) or rng:float() < bud.tradeoffChance)
    if tradeoff then
      local nid
      if type(glass) == "table" and type(glass.negative) == "string" and bt[glass.negative] and not byId[glass.negative]
        and not isCore[glass.negative] and rng:float() < (glass.chance or 0) then
        nid = glass.negative
        if type(glass.bonus) == "string" and bt[glass.bonus] and not isCore[glass.bonus] then forcedPick = glass.bonus end
      else
        local entries = {}
        for _, id in ipairs(ids) do
          local b = bt[id]
          local listed = toSet[id]
          if not byId[id] and not isCore[id] and isScaled(b) and not b.signature and b.mode ~= "I"
            and ((b.negative == true and hasPool(b, "R")) or b.negativeOnly == true or (listed and b.negative ~= false)) then
            local wgt = listed and (c.tradeoffFlavourWeight or 4) or 1
            if oppositeRes[id] then
              wgt = wgt * (c.tradeoffOppositeWeight or 2)
            else
              for _, th in ipairs(b.themes or {}) do
                if opposites[th] then wgt = wgt * (c.tradeoffOppositeWeight or 2); break end
              end
            end
            entries[#entries + 1] = { id, wgt }
          end
        end
        nid = rng:weighted(entries)
      end
      if nid then
        local nb = bt[nid]
        local limit = (nb.unit or ""):find("%", 1, true) and (c.tradeoffMaxPercent or 50) or nil
        if type(nb.cap) == "number" and nb.cap > 0 then
          limit = min(limit or nb.cap, nb.cap * (c.tradeoffMaxCapShare or 1))
        end
        local nv, nused = valueFor({ cost = nb.cost, cap = limit, mode = nb.mode }, pts * (c.tradeoffSize or 0.5))
        if nv ~= 0 then
          addBuff(nid, -nv, { tradeoff = true })
          pts = pts + nused * bud.tradeoffRefund
        end
      end
    end
    if pts > 1e-6 then
      local id
      if forcedPick and (not byId[forcedPick] or (byId[forcedPick].fixed and not byId[forcedPick].core)) then
        id = forcedPick
      else
        local entries = {}
        for _, cid in ipairs(ids) do
          if not isCore[cid] then
            local b = bt[cid]
            local existing = byId[cid]
            local ok
            if existing then
              -- Rule 4: a random roll that hits a flavour fixed id merges into it, up to the cap.
              ok = existing.fixed and not existing.merged and not isFlat(b) and existing.value > 0
                and not (type(b.cap) == "number" and existing.value >= b.cap)
            else
              ok = hasPool(b, "R") and candidateOk(b, pts)
            end
            if ok then
              local wgt = themeWeight(cid, b, info, rtw)
              if poolSet[cid] then wgt = wgt * rfw end
              if existing then
                wgt = wgt * capacityFactor({ cap = b.cap and (b.cap - existing.value), cost = b.cost }, pts)
              else
                wgt = wgt * capacityFactor(b, pts)
              end
              entries[#entries + 1] = { cid, wgt }
            end
          end
        end
        id = rng:weighted(entries)
      end
      if id then
        local b = bt[id]
        local existing = byId[id]
        if existing then
          local curPts = existing.value * (b.cost or 1)
          local v, used = valueFor(b, curPts + pts)
          existing.value = v
          existing.merged = true
          pts = curPts + pts - used
        else
          local v, used = valueFor(b, pts)
          if v ~= 0 then
            addBuff(id, v, {})
            pts = pts - used
          end
        end
      end
    end
    -- what the caps refused spills into the next slot
    carry = carry + max(0, pts)
  end

  -- Leftover points (and anything the core caps refused): spread evenly over the core block, then
  -- non-core linear buffs, all under their caps.
  carry = carry + coreSpill + skipped
  if carry > 1e-6 then
    local coreEntries = {}
    for _, e in ipairs(buffs) do if e.core then coreEntries[#coreEntries + 1] = e end end
    for _ = 1, 3 do
      if carry <= 1e-6 or #coreEntries == 0 then break end
      -- in proportion to the core split (keeps the rolled shape)
      local total = 0
      for _, e in ipairs(coreEntries) do total = total + max(e.value, 1e-9) end
      local pool = carry
      carry = 0
      for _, e in ipairs(coreEntries) do
        local b = bt[e.id]
        local add = pool * max(e.value, 1e-9) / total
        local curPts = e.value * (b.cost or 1)
        local v, used = valueFor(b, curPts + add)
        carry = carry + curPts + add - used
        e.value = v
      end
    end
    for _, e in ipairs(buffs) do
      if carry <= 1e-6 then break end
      local b = bt[e.id]
      if not e.core and e.value > 0 and not isFlat(b) then
        local curPts = e.value * (b.cost or 1)
        local v, used = valueFor(b, curPts + carry)
        carry = curPts + carry - used
        e.value = v
      end
    end
  end

  local final = {}
  for _, e in ipairs(buffs) do
    e.merged = nil
    e.value = clean(e.value)
    if e.value ~= 0 then final[#final + 1] = e end
  end

  local pal = (c.palette or {})[info.primaryTheme or ""] or {}
  local hj, sj = c.hueJitter or 0, c.saturationJitter or 0
  local hue = round((pal.hue or 0) + rng:range(-hj, hj))
  local sat = round((pal.saturation or 0) + rng:range(-sj, sj))
  return {
    uid = keyOf(info.id) .. "/" .. recipeId .. "/" .. keyOf(seed),
    recipe = recipeId, tier = t, world = w, seed = seed,
    name = def.name, variantName = def.variantName,
    station = def.station, category = def.category,
    hueShift = hue, saturation = sat, theme = info.primaryTheme,
    budget = B, coreShare = floor(coreShare * 1000 + 0.5) / 1000,
    coreShift = (#shifted > 0) and shifted or nil, buffs = final
  }
end

---------------------------------------------------------------------------------------------------
-- Matching

local function plantTypeSet()
  if cache.plantTypes then return cache.plantTypes end
  local s = {}
  for _, t in ipairs(cfg().plantTypes or { "starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus" }) do s[t] = true end
  local types = cropsTop().types
  for _, t in ipairs(type(types) == "table" and isArray(types) and types or {}) do s[t] = true end
  cache.plantTypes = s
  return s
end

local function inputItems(inp)
  if inp.item == nil then return nil end
  return asList(inp.item)
end

local function accepts(inp, ing)
  if inp.type then
    if inp.type == "meat" or inp.type == "fish" then return ing.kind == inp.type end
    return ing.kind == "plant" and ing.type == inp.type
  end
  local items = inputItems(inp)
  return items ~= nil and contains(items, ing.name)
end

-- Can this input slot hold a planet-tagged ingredient?
function CG.inputMatchable(inp)
  if inp.type then
    return inp.type == "meat" or inp.type == "fish" or plantTypeSet()[inp.type] == true
  end
  for _, name in ipairs(inputItems(inp) or {}) do
    local ci = cropItem(name)
    if (ci and not ci.seed) or meatItemKind(name) then return true end
  end
  return false
end

-- Normalise the ingredient list: descriptors, or { descriptor = d, count = n, slot = i }.
local function prepare(ingredients)
  local stacks = {}
  for i, e in ipairs(ingredients or {}) do
    local d, slot = e, nil
    if type(e) == "table" and type(e.descriptor) == "table" then d, slot = e.descriptor, e.slot
    elseif type(e) == "table" and type(e.item) == "table" then d, slot = e.item, e.slot
    elseif type(e) == "table" then slot = e.slot end
    local ing = (type(e) == "table" and type(e.ingredient) == "table") and e.ingredient or CG.ingredient(d)
    if ing then
      local cnt = (type(e) == "table" and e.count) or (type(d) == "table" and d.count) or 1
      stacks[#stacks + 1] = { index = i, descriptor = d, count = cnt, ingredient = ing, slot = slot }
    end
  end
  return stacks
end

local function assign(def, planet, stacks, n)
  local avail = {}
  for i, s in ipairs(stacks) do avail[i] = s.count end
  local slots, missing = {}, {}
  local inputs = def.inputs or {}
  local anyPreassigned = false
  for _, s in ipairs(stacks) do if s.slot then anyPreassigned = true end end

  local function isPlanet(s) return planet ~= nil and s.ingredient.planetId == planet end

  local order = {}
  for i, inp in ipairs(inputs) do
    local cands, pc = 0, 0
    for _, s in ipairs(stacks) do
      if accepts(inp, s.ingredient) then cands = cands + 1; if isPlanet(s) then pc = pc + 1 end end
    end
    order[#order + 1] = { i = i, specific = inp.type == nil, cands = cands, pc = pc }
  end
  table.sort(order, function(a, b)
    if a.specific ~= b.specific then return a.specific end
    if a.pc ~= b.pc then return a.pc < b.pc end
    if a.cands ~= b.cands then return a.cands < b.cands end
    return a.i < b.i
  end)

  for _, o in ipairs(order) do
    local inp = inputs[o.i]
    local need = (inp.count or 1) * n
    local slot = { input = inp, need = need, items = {}, matchable = CG.inputMatchable(inp), planetMatch = false }
    slots[o.i] = slot
    local cands = {}
    for si, s in ipairs(stacks) do
      local okSlot = (not anyPreassigned) or s.slot == o.i
      if okSlot and avail[si] > 0 and accepts(inp, s.ingredient) then cands[#cands + 1] = si end
    end
    table.sort(cands, function(a, b)
      local pa, pb = isPlanet(stacks[a]), isPlanet(stacks[b])
      if pa ~= pb then return pa end
      if anyPreassigned then return a < b end
      local fa, fb = avail[a] >= need, avail[b] >= need
      if fa ~= fb then return fa end
      if avail[a] ~= avail[b] then return avail[a] > avail[b] end
      return a < b
    end)
    local left = need
    for _, si in ipairs(cands) do
      if left <= 0 then break end
      local take = min(left, avail[si])
      avail[si] = avail[si] - take
      left = left - take
      local s = stacks[si]
      slot.items[#slot.items + 1] = { index = s.index, descriptor = s.descriptor, count = take, ingredient = s.ingredient }
      if isPlanet(s) then slot.planetCount = (slot.planetCount or 0) + take end
    end
    -- cook (K1): a slot filled from several stacks counts as "from the recipe's planet" only when the
    -- majority of its items (by count, more than half) are; one planet item among foreign ones is not enough.
    slot.planetMatch = (slot.planetCount or 0) * 2 > need
    slot.have = need - left
    if left > 0 then missing[#missing + 1] = { slot = o.i, input = inp, need = need, have = need - left } end
  end
  table.sort(missing, function(a, b) return a.slot < b.slot end)
  return slots, missing
end

-- cookgen.match(cookRecipe, ingredients, count) -> { ok, slots, missing, maxCount, matchable, planetMatches }
function CG.match(cookRecipe, ingredients, count)
  count = max(1, floor(count or 1))
  local def = type(cookRecipe) == "table" and CG.recipeDef(cookRecipe.recipe) or nil
  if not def then return { ok = false, slots = {}, missing = {}, maxCount = 0, matchable = 0, planetMatches = 0, error = "unknown recipe" } end
  local planet = type(cookRecipe.world) == "table" and cookRecipe.world.id or nil
  local stacks = prepare(ingredients)
  local slots, missing = assign(def, planet, stacks, count)

  -- Most crafts affordable (doubling, then bisection).
  local lo, hi = 0, 1
  while hi <= 4096 do
    local _, m = assign(def, planet, stacks, hi)
    if #m > 0 then break end
    lo = hi
    hi = hi * 2
  end
  if hi <= 4096 then
    while hi - lo > 1 do
      local mid = (lo + hi) // 2
      local _, m = assign(def, planet, stacks, mid)
      if #m == 0 then lo = mid else hi = mid end
    end
  end

  local matchable, planetMatches = 0, 0
  for i = 1, #(def.inputs or {}) do
    local s = slots[i]
    if s and s.matchable then
      matchable = matchable + 1
      if s.planetMatch then planetMatches = planetMatches + 1 end
    end
  end
  return { ok = #missing == 0, slots = slots, missing = missing, maxCount = lo,
           matchable = matchable, planetMatches = planetMatches }
end

-- Effectiveness rule of DESIGN section 3. Returns value, reason.
function CG.effectiveness(matchable, planetMatches)
  local e = cfg().effectiveness or {}
  local base = e.base or 0.75
  if matchable <= 0 or planetMatches <= 0 then return base, "no ingredient from the recipe's planet" end
  if matchable == 1 then return e.singleSlotMatch or 1.0, "the only planet ingredient matches" end
  if planetMatches == 1 then return e.oneMatch or 0.9, "1 ingredient from the recipe's planet" end
  return e.twoMatches or 1.0, planetMatches .. " ingredients from the recipe's planet"
end

---------------------------------------------------------------------------------------------------
-- Cooking

-- cookgen.cook(cookRecipe, ingredients, count) -> { food, effectiveness, reason, latents, dropped, count, match }
-- or nil, match when the ingredients do not satisfy the recipe.
function CG.cook(cookRecipe, ingredients, count)
  count = max(1, floor(count or 1))
  local m = CG.match(cookRecipe, ingredients, count)
  if not m.ok then return nil, m end
  local def = CG.recipeDef(cookRecipe.recipe)
  local eff, reason = CG.effectiveness(m.matchable, m.planetMatches)

  -- Latents: union over distinct varietyKeys, slot order, at most N contributions.
  local maxC = latentConfig().maxContributions
  local seen, contrib, dropped = {}, {}, {}
  for i = 1, #(def.inputs or {}) do
    local slot = m.slots[i]
    for _, it in ipairs(slot and slot.items or {}) do
      local ing = it.ingredient
      if ing.varietyKey and not seen[ing.varietyKey] then
        seen[ing.varietyKey] = true
        for _, l in ipairs(ing.latents or {}) do
          local e = { id = l.id, value = l.value, source = l.source or ing.display, signature = l.signature }
          if #contrib < maxC then contrib[#contrib + 1] = e else dropped[#dropped + 1] = e end
        end
      end
    end
  end

  -- Final buffs: recipe x effectiveness (linear and chance modes), plus latents; same ids sum.
  local final, byId = {}, {}
  for _, b in ipairs(cookRecipe.buffs or {}) do
    local bd = CG.buffDef(b.id)
    local v = isScaled(bd) and b.value * eff or b.value
    local e = { id = b.id, value = v }
    final[#final + 1] = e
    byId[b.id] = e
  end
  for _, l in ipairs(contrib) do
    local e = byId[l.id]
    if e then
      if isFlat(CG.buffDef(l.id)) then
        e.value = max(e.value, l.value) -- on/off effects do not stack within one food
      else
        e.value = e.value + l.value
      end
    else
      e = { id = l.id, value = l.value, latent = true }
      final[#final + 1] = e
      byId[l.id] = e
    end
  end
  local buffs = {}
  for _, e in ipairs(final) do
    e.value = clean(e.value)
    if e.value ~= 0 then buffs[#buffs + 1] = e end
  end

  -- Name: variantName with the variety in variantSlot (default: the first typed slot).
  local name = def.name or cookRecipe.name or cookRecipe.recipe
  local variant = def.variantName or cookRecipe.variantName
  if type(variant) == "string" and variant:find("{variety}", 1, true) then
    local vname
    local order = {}
    if type(def.variantSlot) == "number" then order[1] = def.variantSlot end
    for i = 1, #(def.inputs or {}) do order[#order + 1] = i end
    for _, i in ipairs(order) do
      local inp = def.inputs[i]
      local slot = m.slots[i]
      if inp and inp.type and slot and slot.items[1] then
        vname = slot.items[1].ingredient.varietyName or slot.items[1].ingredient.display
        if vname then break end
      end
    end
    if vname then name = (variant:gsub("{variety}", function() return vname end)) end
  end

  local food = {
    recipe = cookRecipe.recipe, uid = cookRecipe.uid, name = name, icon = def.icon,
    directives = CG.directives(cookRecipe.hueShift, cookRecipe.saturation),
    tier = cookRecipe.tier, fill = def.fill, effectiveness = eff, world = cookRecipe.world,
    category = def.category, buffs = buffs, latents = contrib, dropped = dropped,
    onEat = copy(def.onEat or {}), rottingMultiplier = def.rottingMultiplier or 1.0
  }
  food.color = CG.buffColor(food)
  return {
    food = food, effectiveness = eff, reason = reason, latents = contrib, dropped = dropped,
    count = count * (def.outputCount or 1), match = m
  }
end

---------------------------------------------------------------------------------------------------
-- Display

local function fmtNumber(v)
  v = clean(v)
  if v == floor(v) then return string.format("%d", v) end
  return string.format("%.1f", v)
end
CG.formatNumber = fmtNumber

-- cookgen.describeBuff(id, value) -> "+12% Fire Damage"
function CG.describeBuff(id, value)
  value = value or 0
  local b = CG.buffDef(id)
  if not b then return (value < 0 and "-" or "+") .. fmtNumber(abs(value)) .. " " .. tostring(id) end
  local s = fmtNumber(abs(value))
  if isFlat(b) and value > 0 and (b.mode == "T" or b.cap == nil or (type(b.cap) == "number" and b.cap <= 1)) then
    local desc = b.desc
    if type(desc) == "string" then return (desc:gsub("{v}", function() return s end)) end
    return b.name or id
  end
  if value < 0 and type(b.descNeg) == "string" then
    return (b.descNeg:gsub("{v}", function() return s end))
  end
  local text
  if type(b.desc) == "string" and b.desc:find("{v}", 1, true) then
    text = b.desc:gsub("{v}", function() return s end)
  else
    local unit = b.unit or ""
    local u = unit:gsub("^[%+%-]", "")
    local sign = unit:sub(1, 1) == "-" and "-" or "+"
    text = sign .. s .. (u == "%" and "%" or (u ~= "" and (" " .. u) or "")) .. " " .. (b.name or id)
  end
  if value < 0 then
    local first = text:sub(1, 1)
    if first == "+" then text = "-" .. text:sub(2)
    elseif first == "-" then text = "+" .. text:sub(2)
    else text = "-" .. text end
  end
  return text
end

local function hexToRgb(h)
  if type(h) ~= "string" then return nil end
  h = h:gsub("^#", "")
  if #h < 6 then return nil end
  return tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16)
end

-- cookgen.buffColor(cookFood) -> "#rrggbb": the dominant buff's group colour, tinted by the planet theme.
function CG.buffColor(food)
  local c = cfg()
  local colors = c.groupColors or {}
  local best, bestPts = nil, 0
  for _, e in ipairs(type(food) == "table" and food.buffs or {}) do
    local b = CG.buffDef(e.id)
    if b and e.value > 0 then
      local pts = e.value * (b.cost or 1)
      if pts > bestPts then best, bestPts = b, pts end
    end
  end
  local base = best and (colors[best.group or ""] or colors.default) or colors.plain or "#9a9a9a"
  local r, g, bl = hexToRgb(base)
  if not r then return "#9a9a9a" end
  local theme = nil
  if type(food) == "table" and type(food.world) == "table" then theme = CG.worldInfo(food.world).primaryTheme end
  local tc = theme and ((c.palette or {})[theme] or {}).color
  local tr, tg, tb = hexToRgb(tc)
  local mix = best and (c.themeColorMix or 0) or 0
  if tr and mix > 0 then
    r = r + (tr - r) * mix
    g = g + (tg - g) * mix
    bl = bl + (tb - bl) * mix
  end
  return string.format("#%02x%02x%02x", round(r), round(g), round(bl))
end

-- Rarity colour for tooltips.
function CG.rarityColor(rarity)
  return (cfg().rarityColor or {})[rarity or "common"] or "#ffffff"
end

return CG
