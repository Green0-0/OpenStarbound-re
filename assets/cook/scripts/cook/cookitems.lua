-- /scripts/cook/cookitems.lua (owner I1, doc/cooking-overhaul/items.md, DESIGN 8.4)
-- Display of the cooking items: tooltip text, names, icons, rarity and prices of cook_food, cook_recipe and
-- of tagged crops, seeds, saplings, meat and fish. Shared by the builder scripts in
-- /items/buildscripts/cook/ and by the cook_recipe active item. Needs only root, sb and cookgen; every
-- cookgen call is protected so a missing or failing cookgen never breaks an item (it falls back to the
-- item's plain look and logs once).

cookitems = cookitems or {}

local GREY = "#9a9a9a"
local DIM = "#5e5e5e"
local HEAD = "#ffd27f"
local GOOD = "#b8f0b0"
local BAD = "#ff6a5a"

-- Line capacity of every tooltip kind (generate_tooltips.py KINDS: keep in sync), smallest first.
cookitems.CAPACITY = {
  food = { { "cookfood_s", 8 }, { "cookfood_m", 14 }, { "cookfood", 21 } },
  recipe = { { "cookrecipe", 20 } },
  ingredient = { { "cookingredient_s", 4 }, { "cookingredient", 10 } }
}

cookitems.ITEM_RARITY = { common = "Common", uncommon = "Uncommon", rare = "Rare", legendary = "Legendary" }
cookitems.TIER_RARITY = { "Common", "Common", "Uncommon", "Uncommon", "Rare", "Rare", "Legendary" }
cookitems.STATIONS = {
  kitchen = "Kitchen", fermenter = "Fermenter", distillery = "Distillery", winepress = "Wine Press",
  mashingtun = "Mashing Tun", coffee = "Coffee Machine"
}
cookitems.RECIPE_CARD = "/items/cook/cook_recipe.png"
cookitems.DEFAULT_FOOD_ICON = "/items/generic/food/tier1/meatstew.png"

------------------------------------------------------------------------------------------------ cookgen

local warned = {}
local function warnOnce(key, fmt, ...)
  if warned[key] then return end
  warned[key] = true
  if sb and sb.logWarn then sb.logWarn("[cook] " .. fmt, ...) end
end

function cookitems.cookgen()
  if type(cookgen) == "table" then return cookgen end
  local ok, err = pcall(require, "/scripts/cook/cookgen.lua")
  if not ok then warnOnce("require", "cookitems: cookgen.lua unavailable: %s", tostring(err)) end
  return type(cookgen) == "table" and cookgen or nil
end

-- Protected cookgen.<name>(...); nil on a missing module/function or an error.
function cookitems.call(name, ...)
  local cg = cookitems.cookgen()
  if not cg or type(cg[name]) ~= "function" then
    warnOnce("missing:" .. name, "cookitems: cookgen.%s missing", name)
    return nil
  end
  local ok, a, b = pcall(cg[name], ...)
  if not ok then
    warnOnce("fail:" .. name, "cookitems: cookgen.%s failed: %s", name, tostring(a))
    return nil
  end
  return a, b
end

local function asset(path)
  local ok, v = pcall(root.assetJson, path)
  if ok then return v end
  return nil
end

local cfgCache
function cookitems.config()
  if cfgCache == nil then cfgCache = asset("/cook/cookgen.config") or {} end
  return cfgCache
end

-- One recipe of recipes.config (only the entry is converted, not the whole file).
function cookitems.recipeDef(recipeId)
  if type(recipeId) ~= "string" or recipeId == "" then return nil end
  local def = cookitems.call("recipeDef", recipeId)
  if type(def) == "table" then return def end
  -- no direct keyed fallback: a missing key logs an engine error (cookgen.recipeDef checks the index)
  return nil
end

local function cropEntry(crop)
  if not crop then return nil end
  local c = cookitems.call("cropDef", crop)
  return type(c) == "table" and c or nil
end

------------------------------------------------------------------------------------------------ text

function cookitems.color(hex, text)
  return "^" .. hex .. ";" .. text .. "^reset;"
end
local color = cookitems.color

function cookitems.rarityColor(rarity)
  local rc = cookitems.config().rarityColor or {}
  return rc[rarity or "common"] or ({ common = "#ffffff", uncommon = "#4ad04a", rare = "#4a9cff",
    legendary = "#ffa526" })[rarity or "common"] or "#ffffff"
end

function cookitems.tierColor(tier)
  local r = ({ "common", "common", "uncommon", "uncommon", "rare", "rare", "legendary" })[cookitems.clampTier(tier)]
  return cookitems.rarityColor(r)
end

function cookitems.clampTier(tier)
  tier = math.floor((tonumber(tier) or 1) + 0.5)
  return math.max(1, math.min(7, tier))
end

function cookitems.titleCase(s)
  s = tostring(s or ""):gsub("[_%-]", " ")
  return (s:gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end))
end

local function num(v)
  v = tonumber(v) or 0
  if math.abs(v - math.floor(v + 0.5)) < 0.05 then return string.format("%d", math.floor(v + 0.5)) end
  return string.format("%.1f", v)
end
cookitems.num = num

-- Shared buff text (cookgen.describeBuff), with a plain fallback.
function cookitems.buffText(id, value)
  local text = cookitems.call("describeBuff", id, value)
  if type(text) == "string" and text ~= "" then return text end
  value = tonumber(value) or 0
  return string.format("%s%s %s", value >= 0 and "+" or "", num(value), cookitems.titleCase(id))
end

-- A buff line coloured by sign; trade-offs are always red.
function cookitems.buffLine(buff, indent)
  local text = cookitems.buffText(buff.id, buff.value)
  local neg = (tonumber(buff.value) or 0) < 0 or buff.tradeoff
  local line = (indent or "  ") .. color(neg and BAD or GOOD, text)
  if buff.tradeoff then line = line .. color(GREY, "  trade-off") end
  return line
end

function cookitems.worldName(w)
  if type(w) ~= "table" then return nil end
  if type(w.name) == "string" and w.name ~= "" then return w.name end
  if w.celestial == false then
    local t = w.type or "unknown"
    if tostring(t):find("ship") then return "a ship" end
    return cookitems.titleCase(t)
  end
  return cookitems.titleCase(w.type or "unknown world")
end

-- "Planet: Foo III b (Forest, T3)"; untagged -> grey "No planet".
function cookitems.worldLine(w, label)
  if type(w) ~= "table" then return color(GREY, "No planet") end
  local extra = {}
  local kind = w.biome ~= nil and w.biome ~= "" and w.biome or w.type
  if kind and kind ~= "" and kind ~= "unknown" then table.insert(extra, cookitems.titleCase(kind)) end
  if w.tier then table.insert(extra, "T" .. cookitems.clampTier(w.tier)) end
  local text = (label or "Planet") .. ": " .. (cookitems.worldName(w) or "?")
  if #extra > 0 then text = text .. " " .. color(GREY, "(" .. table.concat(extra, ", ") .. ")") end
  return text
end

local function heading(text, note)
  local s = color(HEAD, text)
  if note then s = s .. " " .. color(GREY, note) end
  return s
end

-- Picks the smallest tooltip kind of a family that holds #lines; truncates past the largest.
function cookitems.fitLines(family, lines)
  local kinds = cookitems.CAPACITY[family]
  for _, k in ipairs(kinds) do
    if #lines <= k[2] then return k[1], lines end
  end
  local last = kinds[#kinds]
  local out = {}
  for i = 1, last[2] - 1 do out[i] = lines[i] end
  table.insert(out, color(GREY, string.format("  ... %d more", #lines - (last[2] - 1))))
  return last[1], out
end

------------------------------------------------------------------------------------------------ icons

-- Existence of an image asset, checked with root.assetOrigin (nil for a missing asset, no exception and no
-- engine error log). Frame (":frame") and directives ("?...") are stripped; results are cached per path for
-- this build context. Relative paths (item directory) and engines without assetOrigin count as existing.
local existsCache = {}
function cookitems.imageExists(path)
  if type(path) ~= "string" or path == "" then return false end
  local file = path:match("^[^?:]*")
  if file:sub(1, 1) ~= "/" then return true end
  local hit = existsCache[file]
  if hit ~= nil then return hit end
  local ok = true
  if root and root.assetOrigin then
    local r, origin = pcall(root.assetOrigin, file)
    ok = r and origin ~= nil
  end
  existsCache[file] = ok
  return ok
end

-- Keeps only directive operations whose referenced images exist (e.g. ?addmask=/x.png;0;0,
-- ?blendmult=/y.png). Purely numeric operations (hueshift, saturation...) always stay.
function cookitems.safeDirectives(directives)
  if type(directives) ~= "string" or directives == "" then return "" end
  if directives:sub(1, 1) ~= "?" then directives = "?" .. directives end
  local out = {}
  for op in directives:gmatch("%?([^?]*)") do
    local good = true
    for ref in op:gmatch("(/[^;?=]+)") do
      if not cookitems.imageExists(ref) then good = false; break end
    end
    if good and op ~= "" then out[#out + 1] = "?" .. op end
  end
  return table.concat(out)
end

-- icon if its image exists, else fallback; directives sanitised and appended.
function cookitems.safeIcon(icon, fallback, directives)
  if not cookitems.imageExists(icon) then icon = fallback end
  return icon .. cookitems.safeDirectives(directives)
end

function cookitems.directives(hueShift, saturation)
  local d = ""
  hueShift = tonumber(hueShift) or 0
  saturation = tonumber(saturation) or 0
  if math.floor(hueShift + 0.5) ~= 0 then d = d .. "?hueshift=" .. math.floor(hueShift + 0.5) end
  if math.floor(saturation + 0.5) ~= 0 then d = d .. "?saturation=" .. math.floor(saturation + 0.5) end
  return d
end

-- Appends directives to an inventoryIcon (string, or array of drawables).
function cookitems.tintIcon(icon, directives)
  directives = cookitems.safeDirectives(directives)
  if directives == "" or icon == nil then return icon end
  if type(icon) == "string" then return icon .. directives end
  if type(icon) == "table" then
    local out = {}
    for i, d in ipairs(icon) do
      local c = {}
      for k, v in pairs(d) do c[k] = v end
      if type(c.image) == "string" then c.image = c.image .. directives end
      out[i] = c
    end
    return out
  end
  return icon
end

------------------------------------------------------------------------------------------------ worlds

-- The current world tag (world.cookWorld, else a best-effort fallback from world/player callbacks).
function cookitems.currentWorld()
  if world and world.cookWorld then
    local ok, tag = pcall(world.cookWorld)
    if ok and type(tag) == "table" then return tag end
  end
  if not world then return nil end
  local threat = 1
  if world.threatLevel then threat = tonumber(world.threatLevel()) or 1 end
  local id = (player and player.worldId and player.worldId()) or ""
  local wtype = world.type and world.type() or "unknown"
  return { id = id, type = wtype, biome = wtype, threat = threat, tier = cookitems.clampTier(threat), name = "",
    celestial = id:sub(1, 14) == "CelestialWorld" }
end

------------------------------------------------------------------------------------------------ food

-- Static display of a cookFood block (cook_food items and items with a static "cookFood" config, e.g. the
-- campfire standard food). Returns { name, icon, category, tier, rarity, price, lines, kind, fields }.
function cookitems.foodDisplay(food, config)
  config = config or {}
  local def = cookitems.recipeDef(food.recipe) or {}
  local tier = food.tier and cookitems.clampTier(food.tier) or nil
  local fill = tonumber(food.fill) or tonumber(def.fill) or 0
  local eff = tonumber(food.effectiveness)

  local lines = {}
  if food.world then table.insert(lines, cookitems.worldLine(food.world, "Recipe from")) end

  table.insert(lines, heading("Buffs", "at a full gauge"))
  local buffs = food.buffs or {}
  if #buffs == 0 then table.insert(lines, color(GREY, "  none")) end
  for _, b in ipairs(buffs) do table.insert(lines, cookitems.buffLine(b)) end

  local latents, dropped = food.latents or {}, food.dropped or {}
  if #latents > 0 or #dropped > 0 then
    table.insert(lines, heading("Latent", "(included above)"))
    for _, l in ipairs(latents) do
      local s = "  " .. color(GOOD, cookitems.buffText(l.id, l.value))
      if l.source then s = s .. color(GREY, "  " .. l.source) end
      table.insert(lines, s)
    end
    for _, l in ipairs(dropped) do
      table.insert(lines, "  " .. color(DIM, cookitems.buffText(l.id, l.value) .. "  " .. (l.source or "") ..
        " (dropped: max 5)"))
    end
  end

  local onEat = food.onEat or {}
  if #onEat > 0 then
    table.insert(lines, heading("On eat"))
    for _, e in ipairs(onEat) do table.insert(lines, "  " .. cookitems.buffText(e.id, e.value)) end
  end

  local kind, fitted = cookitems.fitLines("food", lines)

  local fields = {
    headLine1Label = tier and color(cookitems.tierColor(tier), "Tier " .. tier) or color(GREY, "Standard food"),
    headLine2Label = "Fill " .. num(fill),
    headLine3Label = "",
    linesLabel = table.concat(fitted, "\n")
  }
  if eff then
    local c = eff >= 0.999 and GOOD or (eff >= 0.85 and "#ffe04a" or "#ffa040")
    fields.headLine3Label = "Cooked at " .. color(c, num(eff * 100) .. "%")
  end

  local category = food.category or def.category or config.category or "food"
  if category ~= "drink" then category = "food" end
  local rarity = tier and cookitems.TIER_RARITY[tier] or "Common"
  -- price: grows with fill and tier; standard food stays cheap
  local price = tier and math.floor(fill * (4 + 2 * tier) * (eff or 1) + 0.5) or math.floor(fill * 2 + 0.5)

  return {
    name = food.name or def.name, icon = food.icon or def.icon, directives = food.directives or "",
    category = category, tier = tier, rarity = rarity, price = price, kind = kind, fields = fields, lines = lines
  }
end

------------------------------------------------------------------------------------------------ recipes

local function inputLine(input)
  local count = tonumber(input.count) or 1
  if input.type then
    return string.format("  %dx %s %s", count, cookitems.titleCase(input.type), color(GREY, "(any)"))
  end
  local name = input.item
  local ok, cfg = pcall(root.itemConfig, input.item)
  if ok and type(cfg) == "table" and cfg.config then
    name = (cfg.parameters and cfg.parameters.shortdescription) or cfg.config.shortdescription or name
  end
  return string.format("  %dx %s", count, tostring(name))
end

-- "Smudged" text of a card whose origin world has no plant life.
cookitems.SMUDGED = "The handwriting is smudged: this card came from a world without plant life."

-- Is an origin tag (parameter "cookOrigin", engine-stamped) one a recipe can be rolled from?
function cookitems.originReadable(origin)
  if type(origin) ~= "table" then return nil end
  local info = cookitems.call("worldInfo", origin)
  if type(info) ~= "table" then return nil end
  return info.hasPlants and true or false
end

-- Display of a cook_recipe (rolled: cookRecipe set; unrolled: nil). origin = the "cookOrigin" parameter.
function cookitems.recipeDisplay(recipe, origin)
  if type(recipe) ~= "table" then
    local readable = cookitems.originReadable(origin)
    local lines, name, desc, head
    if readable == false then
      name, head = "Smudged Recipe", color(GREY, "Smudged")
      desc = cookitems.SMUDGED
      lines = { cookitems.worldLine(origin, "Found on"), "", color(GREY, "The handwriting is smudged."),
        color(GREY, "Nothing grows where it was found,"), color(GREY, "so it can never be read.") }
    elseif readable then
      name, head = "Unread Recipe", color(GREY, "Unread")
      desc = "A recipe card found on " .. (cookitems.worldName(origin) or "a planet") .. ". Hold it to read it."
      lines = { cookitems.worldLine(origin, "Found on"), "", "Hold it to decipher it." }
    else
      name, head = "Unread Recipe", color(GREY, "Unread")
      desc = "A recipe card in an unfamiliar hand. Hold it on a planet with plant life to read it."
      lines = { color(GREY, "The handwriting makes sense only where"), color(GREY, "the dish was first cooked."),
        "", "Hold it on a planet with plant life", "to decipher it." }
    end
    local kind, fitted = cookitems.fitLines("recipe", lines)
    return {
      name = name, rarity = "Common", price = 50, icon = cookitems.RECIPE_CARD, kind = kind, description = desc,
      fields = {
        headLine1Label = head, headLine2Label = "", headLine3Label = "",
        linesLabel = table.concat(fitted, "\n"), hintLabel = "", dishImage = cookitems.RECIPE_CARD
      }
    }
  end

  local def = cookitems.recipeDef(recipe.recipe) or {}
  local tier = cookitems.clampTier(recipe.tier)
  local name = recipe.name or def.name or cookitems.titleCase(recipe.recipe)
  local hue = cookitems.directives(recipe.hueShift, recipe.saturation)

  local lines = { cookitems.worldLine(recipe.world) }
  table.insert(lines, heading("Ingredients"))
  for _, input in ipairs(def.inputs or {}) do table.insert(lines, inputLine(input)) end
  if not def.inputs then table.insert(lines, color(GREY, "  unknown recipe")) end

  local fixed, random = {}, {}
  for _, b in ipairs(recipe.buffs or {}) do
    table.insert(b.fixed and fixed or random, b)
  end
  table.insert(lines, heading("Fixed buffs", "at a full gauge, 100%"))
  for _, b in ipairs(fixed) do table.insert(lines, cookitems.buffLine(b)) end
  if #fixed == 0 then table.insert(lines, color(GREY, "  none")) end
  if #random > 0 then
    table.insert(lines, heading("Random buffs"))
    for _, b in ipairs(random) do table.insert(lines, cookitems.buffLine(b)) end
  end
  for _, e in ipairs(def.onEat or {}) do
    if _ == 1 then table.insert(lines, heading("On eat")) end
    table.insert(lines, "  " .. cookitems.buffText(e.id, e.value))
  end

  local kind, fitted = cookitems.fitLines("recipe", lines)
  local station = cookitems.STATIONS[def.station or "kitchen"] or cookitems.titleCase(def.station)
  local category = def.category == "drink" and "Drink" or "Food"
  local where = cookitems.worldName(recipe.world) or "an unknown world"
  return {
    name = "Recipe: " .. name,
    rarity = cookitems.TIER_RARITY[tier], price = 50 + 40 * tier,
    icon = cookitems.safeIcon(cookitems.RECIPE_CARD, cookitems.RECIPE_CARD, hue),
    description = string.format("A tier %d recipe for %s, found on %s.", tier, name, where),
    kind = kind,
    fields = {
      headLine1Label = color(cookitems.tierColor(tier), "Tier " .. tier),
      headLine2Label = station,
      headLine3Label = category .. color(GREY, "  fill " .. num(def.fill or 0)),
      linesLabel = table.concat(fitted, "\n"),
      hintLabel = "Use to learn",
      dishImage = cookitems.safeIcon(def.icon, cookitems.RECIPE_CARD, hue)
    }
  }
end

------------------------------------------------------------------------------------------------ ingredients

-- Display of a crop / seed / sapling (kind "plant") or a meat / fish item. Resolves the tag; returns
-- { tag = resolved tag or nil, changed = bool, name, rarity, priceMult, directives, kind, fields }.
-- name / rarity / directives are nil when the item keeps its own.
function cookitems.ingredientDisplay(family, config, parameters)
  local tag = parameters.cook
  local out = { tag = tag, changed = false }
  local lines = {}
  local head1, head2, head3 = "", "", ""
  local latents

  if family == "plant" then
    local crop = (type(tag) == "table" and tag.crop) or config.cookCrop
    local entry = cropEntry(crop)
    local ptype = entry and entry.type
    if type(tag) == "table" and tag.kind == "plant" then
      local resolved = tag
      if tag.variety == nil then
        resolved = cookitems.call("resolvePlant", tag) or tag
        if resolved.variety ~= nil then out.tag, out.changed = resolved, true end
      end
      local v = cookitems.call("variety", resolved)
      if type(v) == "table" then
        ptype = v.type or ptype
        out.name = v.name
        out.rarity = cookitems.ITEM_RARITY[v.rarity or "common"]
        out.priceMult = ({ common = 1, uncommon = 1.5, rare = 2.5, legendary = 5 })[v.rarity or "common"] or 1
        out.directives = cookitems.directives(v.hueShift, v.saturation)
        head2 = color(cookitems.rarityColor(v.rarity), cookitems.titleCase(v.rarity or "common") .. " variety")
        latents = v.latents
        if v.growthMult and v.growthMult > 1.001 then
          head3 = color(GREY, string.format("Grows x%s slower", num(v.growthMult)))
        end
      end
      table.insert(lines, cookitems.worldLine(resolved.world))
    else
      table.insert(lines, color(GREY, "No planet"))
    end
    head1 = ptype and cookitems.titleCase(ptype) or color(GREY, "Plant")
  else
    local kindName = (type(tag) == "table" and tag.kind) or config.cookMeat or "meat"
    head1 = cookitems.titleCase(kindName)
    if type(tag) == "table" and (tag.kind == "meat" or tag.kind == "fish") then
      local m = cookitems.call("meat", tag)
      if type(m) == "table" then
        out.creature = m.name
        out.directives = cookitems.directives(m.hueShift, m.saturation)
        latents = m.latents
      end
      if tag.kind == "fish" then
        if tag.catch then head2 = "Caught in " .. cookitems.titleCase(tag.catch) end
      else
        head2 = "From " .. (out.creature or cookitems.titleCase(tag.monster or "a creature"))
      end
      if tag.elite then
        out.rarity = "Rare"
        out.priceMult = 2
        head3 = color(cookitems.rarityColor("rare"), "Elite")
      end
      table.insert(lines, cookitems.worldLine(tag.world))
    else
      table.insert(lines, color(GREY, "No planet"))
    end
  end

  if latents and #latents > 0 then
    table.insert(lines, heading("Latent buffs"))
    for _, l in ipairs(latents) do
      table.insert(lines, "  " .. color(GOOD, cookitems.buffText(l.id, l.value)))
    end
  end

  -- raw crops / meat converted to standard food carry a static cookFood block (C1)
  local food = parameters.cookFood or config.cookFood
  if type(food) == "table" then
    local eat = "Eaten raw: fill " .. num(food.fill or 0)
    table.insert(lines, heading(eat))
    for _, b in ipairs(food.buffs or {}) do table.insert(lines, cookitems.buffLine(b)) end
  end

  local kind, fitted = cookitems.fitLines("ingredient", lines)
  out.kind = kind
  out.fields = { headLine1Label = head1, headLine2Label = head2, headLine3Label = head3,
    linesLabel = table.concat(fitted, "\n") }
  return out
end

------------------------------------------------------------------------------------------------ builders

-- The builder each crop/meat item had before re_cooking pointed it at ours. An item may name it
-- explicitly with "cookBaseBuilder" (false = none); otherwise it is inferred.
function cookitems.baseBuilderPath(config)
  if config.cookBaseBuilder ~= nil then
    return config.cookBaseBuilder or nil
  end
  if config.objectName == "sapling" or config.category == "sapling" then
    return "/items/buildscripts/buildsapling.lua"
  end
  if config.itemAgingScripts or config.foodValue or config.tooltipKind == "food" then
    return "/items/buildscripts/buildfood.lua"
  end
  return nil
end

local baseCache = {}
-- Loads a builder script and returns its build function without clobbering ours (each builder defines
-- the global "build").
function cookitems.loadBuilder(path)
  if baseCache[path] ~= nil then return baseCache[path] or nil end
  local mine = build
  build = nil
  local ok, err = pcall(require, path)
  local fn = build
  build = mine
  if not ok or type(fn) ~= "function" then
    warnOnce("builder:" .. path, "cookitems: base builder %s unusable: %s", path, tostring(err))
    fn = nil
  end
  baseCache[path] = fn or false
  return fn
end

function cookitems.chainBase(directory, config, parameters, level, seed)
  local path = cookitems.baseBuilderPath(config)
  if path then
    local fn = cookitems.loadBuilder(path)
    if fn then
      local ok, c, p = pcall(fn, directory, config, parameters, level, seed)
      if ok and type(c) == "table" then return c, (type(p) == "table" and p or parameters) end
      warnOnce("run:" .. path, "cookitems: base builder %s failed: %s", path, tostring(c))
    end
  end
  return config, parameters
end

-- Shared builder body of buildcrop.lua (family "plant") and buildmeat.lua (family "meat").
function cookitems.buildIngredient(family, directory, config, parameters, level, seed)
  config, parameters = cookitems.chainBase(directory, config, parameters, level, seed)
  local ok, d = pcall(cookitems.ingredientDisplay, family, config, parameters)
  if not ok then
    warnOnce("ingredient", "cookitems: ingredient display failed: %s", tostring(d))
    return config, parameters
  end

  if d.changed then parameters.cook = d.tag end
  local isObject = config.objectName ~= nil

  local name
  if d.name then
    if isObject then
      local suffix = (config.objectName == "sapling" or config.category == "sapling") and "Sapling" or "Seed"
      name = d.name .. " " .. suffix
    else
      name = d.name
    end
  elseif d.creature and config.shortdescription then
    name = config.shortdescription .. " (" .. d.creature .. ")"
  end
  if name then
    -- object items: the placed object and the tooltip title read the object's parameters
    if isObject then parameters.shortdescription = name else config.shortdescription = name end
  end
  if d.rarity then config.rarity = d.rarity end
  if d.priceMult and config.price then config.price = math.floor(config.price * d.priceMult + 0.5) end
  if d.directives and d.directives ~= "" then
    -- saplings: buildsapling put the icon into parameters
    if parameters.inventoryIcon ~= nil then
      parameters.inventoryIcon = cookitems.tintIcon(parameters.inventoryIcon, d.directives)
    elseif config.inventoryIcon ~= nil then
      config.inventoryIcon = cookitems.tintIcon(config.inventoryIcon, d.directives)
    end
  end

  config.tooltipKind = d.kind
  config.tooltipFields = config.tooltipFields or {}
  for k, v in pairs(d.fields) do config.tooltipFields[k] = v end
  return config, parameters
end

-- Rot time text as vanilla rotting.lua shows it.
function cookitems.rotTimeText(timeToRot)
  if not timeToRot then return "^green;Does not spoil^reset;" end
  local list = asset("/items/rotting.config:rotTimeDescriptions") or {}
  for _, desc in ipairs(list) do
    if timeToRot <= desc[1] then return desc[2] end
  end
  return list[#list] and list[#list][2] or ""
end
