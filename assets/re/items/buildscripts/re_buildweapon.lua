-- Build script of every re-weapon ("builder" : "/items/buildscripts/re_buildweapon.lua").
-- Fills engine-facing defaults (scripts, 60 Hz delta, two-handed, tooltip kind), copies the
-- inherent traits into the instance, and builds the tooltip. doc/combat/framework.md.

require "/scripts/util.lua"
require "/scripts/re/util.lua"
require "/scripts/re/traits.lua"

local CATEGORY_LABELS = { melee = "Melee Weapon", staff = "Staff", gun = "Gun" }

local function replaceInData(data, pattern, value)
  if type(data) == "table" then
    for k, v in pairs(data) do data[k] = replaceInData(v, pattern, value) end
    return data
  elseif type(data) == "string" then
    return (data:gsub(pattern, value))
  end
  return data
end

local function abilityName(a)
  if not a then return nil end
  return a.name or a.type or (a.script and a.script:match("([^/]+)%.lua$")) or "?"
end

function build(directory, config, parameters, level, seed)
  local function param(key, default)
    if parameters[key] ~= nil then return parameters[key] end
    if config[key] ~= nil then return config[key] end
    return default
  end

  if level and not param("fixedLevel", true) then parameters.level = level end
  local itemLevel = param("level", 1)

  config.reWeapon = config.reWeapon or {}
  local rw = config.reWeapon
  rw.category = rw.category or "melee"
  rw.element = rw.element or config.elementalType or "physical"
  config.elementalType = rw.element
  replaceInData(config, "<elementalType>", rw.element)

  -- engine-facing defaults
  config.twoHanded = true
  config.maxStack = 1
  config.scripts = config.scripts or { "/items/active/reweapons/reweapon.lua" }
  config.animationScripts = config.animationScripts or { "/items/active/reweapons/reweaponanimation.lua" }
  config.scriptDelta = 1
  config.animationDelta = 1
  config.tooltipKind = config.tooltipKind or "reweapon"
  config.damageLevelMultiplier = root.evalFunction("weaponDamageLevelMultiplier", itemLevel)

  -- absolute sprite path for draw handlers that render copies of the weapon
  if not rw.sprite and type(config.inventoryIcon) == "string" then
    rw.sprite = util.absolutePath(directory, config.inventoryIcon)
  end

  -- vanilla gun convention: baseOffset shifts the sprite, muzzleOffset is relative to it
  if config.baseOffset then
    config.animationCustom = config.animationCustom or {}
    local parts = config.animationCustom
    for _, key in ipairs({ "animatedParts", "parts", "middle", "properties" }) do
      parts[key] = parts[key] or {}
      parts = parts[key]
    end
    parts.offset = config.baseOffset
    if rw.muzzleOffset then
      rw.muzzleOffset = { rw.muzzleOffset[1] + config.baseOffset[1], rw.muzzleOffset[2] + config.baseOffset[2] }
    end
  end

  -- traits: the instance list starts as a copy of the inherent (config) list
  if parameters.reTraits == nil and config.reTraits then
    local inherent = {}
    for _, entry in ipairs(config.reTraits) do
      if type(entry) == "string" then entry = { id = entry } end
      inherent[#inherent + 1] = { id = entry.id, source = entry.source or "inherent" }
    end
    parameters.reTraits = inherent
  end
  local traits = reTraits.validate(rw.category, parameters.reTraits or {})
  local statTables = {}
  for _, entry in ipairs(traits) do statTables[#statTables + 1] = reTraits.get(entry.id).stats end
  local stats = reTraits.aggregateStats(statTables)

  -- tooltip
  local abilities = rw.abilities or {}
  local energyMax = (rw.energyMax or 100) * stats.energyMax
  local ammoMax = math.floor((rw.ammoMax or 0) * stats.ammoMax + 0.5)
  local f = {}
  f.subtitle = CATEGORY_LABELS[rw.category] or rw.category
  f.levelLabel = "Lv " .. util.round(itemLevel, 1)
  f.dpsLabel = util.round((rw.baseDps or 10) * config.damageLevelMultiplier * stats.damage * stats.primaryDamage, 1)
  f.energyLabel = string.format("%d / %d", math.floor(math.min(parameters.reEnergy or rw.initialEnergy or 0, energyMax)), math.floor(energyMax + 0.5))
  if ammoMax > 0 then
    f.ammoTitleLabel = "^#ffd66e;Ammo^reset;"
    f.ammoLabel = string.format("%d / %d", math.floor(math.min(parameters.reAmmo or ammoMax, ammoMax)), ammoMax)
  end

  local primaryNames = {}
  if abilities.basic then primaryNames[#primaryNames + 1] = abilityName(abilities.basic) end
  if abilities.charged then primaryNames[#primaryNames + 1] = abilityName(abilities.charged) .. " ^#ffc440;(hold)^reset;" end
  f.primaryLabel = table.concat(primaryNames, " / ")

  local secondary = abilities.secondary
  if secondary then
    local cost = (secondary.energyCost or ((secondary.energyCostPercent or 0) * energyMax)) * stats.secondaryCost
    f.secondaryLabel = string.format("%s ^#48c8ff;(%d)^reset;", abilityName(secondary), math.floor(cost + 0.5))
    f.secondaryDescLabel = secondary.description or ""
  else
    f.secondaryLabel = "-"
  end

  local cfg = re.config()
  f.traitsTitleLabel = #traits > 0 and "Traits" or "^#808080;No traits^reset;"
  f.traitCountLabel = string.format("%d / %d", #traits, cfg.maxTraits or 4)
  for i, entry in ipairs(traits) do
    local mark = (cfg.traitSourceMarks or {})[entry.source] or ""
    -- the tooltip row is ~125 px wide: long trait names are cut so they stay inside the panel
    local def = reTraits.get(entry.id)
    local name = def.name
    if #name > 25 then name = name:sub(1, 23):gsub("%s+$", "") .. "..." end
    f["trait" .. i .. "Label"] = string.format("^%s;%s^reset;", reTraits.rarityColor(def.rarity), name) .. (mark ~= "" and (" " .. mark) or "")
  end
  config.tooltipFields = util.mergeTable(f, config.tooltipFields or {})

  config.price = (config.price or 0) * root.evalFunction("itemLevelPriceMultiplier", itemLevel)

  return config, parameters
end
