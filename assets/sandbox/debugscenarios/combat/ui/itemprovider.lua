-- Item provider for browser.lua: any item asset type, configured by a providerConfig:
--   extensions      : item file extensions to scan (see ItemDatabase::scanItems)
--   includeTags     : keep files whose itemTags contain one of these (case-insensitive)
--   includeCategories: ... or whose category is one of these
--   includeExtensions: ... or whose extension is one of these (e.g. every .augment)
--   includeAbilities: true -> ... or that define primaryAbility/primaryAbilityType (weapons)
--   includeAll      : true -> no include filter (an "any item" machine)
--   excludePathContains, excludeNamePrefixes: drop matches (e.g. NPC-only weapons)
--   defaultLevel    : level used for generated (builder) items
-- Spawning gives the item to the player (player.giveItem), built with the shown seed so the
-- preview slot, tooltip and the spawned item are identical.

provider = {}

local RARITIES = {"common", "uncommon", "rare", "legendary", "essential"}
local RARITY_COLOR = {common = "^#dddddd;", uncommon = "^#5fd35f;", rare = "^#5fa8ff;",
  legendary = "^#c77dff;", essential = "^#ffd75f;"}

local cfg, api

local rng
local function randomSeed()
  if not rng then rng = sb.makeRandomSource() end
  return rng:randu32() % 2147483646 + 1
end

local function lower(s) return string.lower(tostring(s or "")) end
local function set(list)
  local s = {}
  for _, v in ipairs(list or {}) do s[lower(v)] = true end
  return s
end
local function fmt(n)
  if type(n) ~= "number" then return tostring(n) end
  if math.abs(n - math.floor(n)) < 0.005 then return string.format("%d", math.floor(n)) end
  return string.format("%.2f", n)
end

function provider.init(providerConfig, browserApi)
  cfg = providerConfig or {}
  api = browserApi
  cfg.tagSet = set(cfg.includeTags)
  cfg.catSet = set(cfg.includeCategories)
  cfg.extSet = set(cfg.includeExtensions)
end

function provider.sources()
  local out = {}
  for _, ext in ipairs(cfg.extensions or {"activeitem"}) do
    local ok, list = pcall(root.assetsByExtension, ext)
    if ok and list then
      for _, path in ipairs(list) do table.insert(out, {path = path, ext = ext}) end
    end
  end
  return out
end

local function included(unit, c)
  for _, p in ipairs(cfg.excludePathContains or {}) do
    if unit.path:find(p, 1, true) then return false end
  end
  for _, p in ipairs(cfg.excludeNamePrefixes or {}) do
    if c.itemName:sub(1, #p) == p then return false end
  end
  if cfg.includeAll then return true end
  if cfg.extSet[lower(unit.ext)] then return true end
  if cfg.catSet[lower(c.category)] then return true end
  if type(c.itemTags) == "table" then
    for _, t in ipairs(c.itemTags) do
      if cfg.tagSet[lower(t)] then return true end
    end
  end
  if cfg.includeAbilities and (c.primaryAbility ~= nil or c.primaryAbilityType ~= nil) then return true end
  return false
end

function provider.indexOne(unit)
  local c = root.assetJson(unit.path)
  if type(c) ~= "table" or type(c.itemName) ~= "string" or not included(unit, c) then return nil end
  -- Items removed by /items/re_limbo.config (doc/combat/limbo.md) still have an asset file but
  -- are not in the item database: root.itemFile is nil for them. Do not list what cannot be spawned.
  if root.itemFile and root.itemFile(c.itemName) == nil then return nil end
  local rarity = lower(c.rarity or "common")
  local title = tostring(c.shortdescription or c.itemName)
  local tags = {}
  for _, t in ipairs(type(c.itemTags) == "table" and c.itemTags or {}) do table.insert(tags, tostring(t)) end
  return {
    id = c.itemName,
    path = unit.path,
    ext = unit.ext,
    title = (RARITY_COLOR[rarity] or "") .. title .. "^reset;",
    sub = string.format("%s | %s", tostring(c.category or unit.ext), c.itemName),
    category = tostring(c.category or unit.ext),
    rarity = rarity,
    level = tonumber(c.level),
    builder = c.builder ~= nil,
    search = table.concat(tags, " ") .. " " .. unit.ext .. " " .. rarity,
    iconItem = {name = c.itemName, count = 1, parameters = jobject()}
  }
end

function provider.filters()
  local list = {{label = "Any rarity", test = function() return true end}}
  for _, r in ipairs(RARITIES) do
    table.insert(list, {label = "Rarity: " .. r, test = function(e) return e.rarity == r end})
  end
  table.insert(list, {label = "Generated (random) only", test = function(e) return e.builder end})
  table.insert(list, {label = "Fixed items only", test = function(e) return not e.builder end})
  return list
end

-- ------------------------------------------------------------------ configuration

local function baseConfig(e)
  if not e.baseConfig then
    e.baseConfig = root.assetJson(e.path)
  end
  return e.baseConfig
end

function provider.newState(e)
  local c = baseConfig(e)
  return {
    level = math.floor(e.builder and (cfg.defaultLevel or 6) or (tonumber(c.level) or 1)),
    seed = nil,          -- filled from the first build
    seedHistory = {},
    element = "default",
    alt = "default",
    color = -1,
    count = 1
  }
end

local function builderConfig(e)
  local bc = baseConfig(e).builderConfig
  return type(bc) == "table" and bc[1] or nil
end

function provider.options(e, st)
  local opts = {}
  table.insert(opts, {id = "level", label = "Level", kind = "int", min = 1, max = 20})
  if e.builder then
    table.insert(opts, {id = "seed", label = "Seed (re-roll)", kind = "custom", display = tostring(st.seed),
      change = function(s, dir)
        if dir > 0 then
          table.insert(s.seedHistory, s.seed)
          s.seed = randomSeed()
        elseif #s.seedHistory > 0 then
          s.seed = table.remove(s.seedHistory)
        end
      end})
    local bc = builderConfig(e)
    if bc and type(bc.elementalType) == "table" and #bc.elementalType > 0 then
      local values = {"default"}
      for _, v in ipairs(bc.elementalType) do table.insert(values, v) end
      table.insert(opts, {id = "element", label = "Element", kind = "enum", values = values})
    end
    if bc and type(bc.altAbilities) == "table" and #bc.altAbilities > 0 then
      local values = {"default"}
      for _, v in ipairs(bc.altAbilities) do table.insert(values, v) end
      table.insert(opts, {id = "alt", label = "Alt ability", kind = "enum", values = values})
    end
  end
  local colors = baseConfig(e).colorOptions
  if type(colors) == "table" and #colors > 1 then
    table.insert(opts, {id = "color", label = "Color", kind = "int", min = -1, max = #colors - 1,
      display = st.color < 0 and "default" or tostring(st.color)})
  end
  table.insert(opts, {id = "count", label = "Count", kind = "int", min = 1, max = 1000,
    step = 1})
  table.insert(opts, {id = "count", label = "Count x10", kind = "custom", display = "-10 / +10",
    change = function(s, dir) s.count = math.max(1, math.min(1000, s.count + 10 * dir)) end})
  return opts
end

-- builds the concrete descriptor (fully resolved by the item's build script)
local function descriptor(e, st, raw)
  local params = jobject()
  params.level = st.level
  if st.seed then params.seed = st.seed end
  if st.element ~= "default" then params.elementalType = st.element end
  if st.alt ~= "default" then params.altAbilityType = st.alt end
  if st.color >= 0 then params.colorIndex = st.color end
  if raw then
    for k, v in pairs(raw) do params[k] = v end
  end
  local desc = {name = e.id, count = 1, parameters = params}
  local built = root.createItem(desc)
  if built and built.parameters and built.parameters.seed and not st.seed then
    st.seed = built.parameters.seed
  end
  return built or desc
end

local function abilityLines(lines, label, ab, dmgMult)
  if type(ab) ~= "table" then return end
  local name = ab.name or ab.type or "?"
  table.insert(lines, string.format("^#ffd75f;%s:^reset; %s (%s)", label, tostring(name), tostring(ab.type or ab.class or "")))
  local fireTime = tonumber(ab.fireTime)
  local baseDps = tonumber(ab.baseDps)
  if baseDps then
    table.insert(lines, string.format("  DPS %s  (base %s x lvl mult %s)", fmt(baseDps * dmgMult), fmt(baseDps), fmt(dmgMult)))
  end
  if fireTime and fireTime > 0 then
    local s = string.format("  fire time %ss, rate %s/s", fmt(fireTime), fmt(1 / fireTime))
    if baseDps then s = s .. string.format(", %s dmg/hit", fmt(baseDps * fireTime * dmgMult)) end
    table.insert(lines, s)
  end
  if tonumber(ab.energyUsage) then table.insert(lines, string.format("  energy %s/s", fmt(tonumber(ab.energyUsage)))) end
  if ab.projectileType then
    local pt = type(ab.projectileType) == "table" and table.concat(ab.projectileType, ",") or tostring(ab.projectileType)
    table.insert(lines, string.format("  projectile %s x%s", pt, tostring(ab.projectileCount or 1)))
  end
  if ab.fireType then table.insert(lines, "  fire type " .. tostring(ab.fireType)) end
end

function provider.describe(e, st, raw)
  local desc = descriptor(e, st, raw)
  local ic = root.itemConfig(desc)
  local c = ic and ic.config or baseConfig(e)
  local p = ic and ic.parameters or {}
  local function val(k) if p[k] ~= nil then return p[k] end return c[k] end
  local level = tonumber(val("level")) or 1
  local lines = {}
  local itemType = select(2, pcall(root.itemType, e.id))
  table.insert(lines, string.format("type %s | category %s | rarity %s | level %s",
    tostring(itemType), tostring(val("category")), tostring(val("rarity")), fmt(level)))
  if val("twoHanded") ~= nil then table.insert(lines, "two handed: " .. tostring(val("twoHanded"))) end
  if val("elementalType") then table.insert(lines, "element: " .. tostring(val("elementalType"))) end

  local dmgMult = tonumber(c.damageLevelMultiplier)
  if not dmgMult then
    local ok, m = pcall(root.evalFunction, "weaponDamageLevelMultiplier", level)
    dmgMult = ok and m or 1
  end
  abilityLines(lines, "Primary", c.primaryAbility, dmgMult)
  abilityLines(lines, "Special", c.altAbility, dmgMult)

  if type(c.tooltipFields) == "table" then
    local keys = {}
    for k in pairs(c.tooltipFields) do table.insert(keys, k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
      local v = c.tooltipFields[k]
      if type(v) ~= "table" then table.insert(parts, k:gsub("Label$", "") .. "=" .. fmt(v)) end
    end
    if #parts > 0 then table.insert(lines, "tooltip: " .. table.concat(parts, ", ")) end
  end

  if type(c.leveledStatusEffects) == "table" then
    table.insert(lines, "^#ffd75f;Armor stats at level " .. fmt(level) .. ":^reset;")
    for _, s in ipairs(c.leveledStatusEffects) do
      local ok, f = pcall(root.evalFunction, s.levelFunction, level)
      f = ok and f or 1
      if s.amount then
        table.insert(lines, string.format("  %s +%s", tostring(s.stat), fmt(s.amount * f)))
      elseif s.baseMultiplier then
        table.insert(lines, string.format("  %s x%s", tostring(s.stat), fmt(1 + (s.baseMultiplier - 1) * f)))
      elseif s.effectiveMultiplier then
        table.insert(lines, string.format("  %s x%s (effective)", tostring(s.stat), fmt(1 + (s.effectiveMultiplier - 1) * f)))
      end
    end
  end
  if type(c.statusEffects) == "table" and #c.statusEffects > 0 then
    local names = {}
    for _, s in ipairs(c.statusEffects) do
      table.insert(names, type(s) == "table" and (tostring(s.stat or s.effect or "?") .. " " .. fmt(s.amount or s.baseMultiplier or "")) or tostring(s))
    end
    table.insert(lines, "status effects: " .. table.concat(names, ", "))
  end
  if type(c.augment) == "table" then
    local effects = {}
    for _, ef in ipairs(c.augment.effects or {}) do
      table.insert(effects, type(ef) == "table" and api.json(ef) or tostring(ef))
    end
    table.insert(lines, string.format("augment: %s (%s) %s", tostring(c.augment.name), tostring(c.augment.type),
      table.concat(effects, ", ")))
  end
  if type(c.itemTags) == "table" and #c.itemTags > 0 then
    table.insert(lines, "tags: " .. table.concat(c.itemTags, ", "))
  end
  table.insert(lines, "file: " .. e.path)
  if c.description then table.insert(lines, "^#aaaaaa;" .. tostring(c.description)) end
  table.insert(lines, "^#888888;-- parameters --")
  table.insert(lines, api.json(p))

  return {
    title = tostring(val("shortdescription") or e.id),
    sub = string.format("%s\nseed %s", e.id, tostring(p.seed or "-")),
    item = desc,
    lines = lines
  }
end

function provider.spawn(e, st, raw)
  local desc = descriptor(e, st, raw)
  local maxStack = tonumber(baseConfig(e).maxStack) or 1
  local remaining = st.count
  local given = 0
  while remaining > 0 and given < 200 do
    local n = math.min(remaining, math.max(1, maxStack))
    player.giveItem({name = desc.name, count = n, parameters = desc.parameters})
    remaining = remaining - n
    given = given + 1
  end
  return string.format("gave %d x %s", st.count, e.id)
end
