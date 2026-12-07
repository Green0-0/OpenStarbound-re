-- kitchencore.lua: pure logic of the kitchen pane (owner: K1, DESIGN.md 8.3).
--
-- No widget, player or world access: the pane (/interface/cook/kitchen.lua) and the sbtest
-- scenarios hand in an inventory adapter, so the whole cook flow (matching, auto-fill,
-- effectiveness, max count, consume + give) can be tested headless.
--
--   inv = {
--     items   = function() -> list of item descriptors (one per stack, any order)
--     count   = function(descriptor) -> exact count held (parameters included)
--     consume = function(descriptor) -> truthy when exactly descriptor.count were taken
--     give    = function(descriptor)
--   }
--
-- cookgen (DESIGN.md 3) is optional at load time: the module works without it (generic recipes,
-- name-only matching), so a missing or broken cookgen shows a message instead of a dead pane.

cookKitchen = cookKitchen or {}
local K = cookKitchen

local okGen, genErr = pcall(require, "/scripts/cook/cookgen.lua")
K.cookgenError = (not okGen) and tostring(genErr) or nil

local function gen()
  if okGen and type(cookgen) == "table" then return cookgen end
  return nil
end

-- ------------------------------------------------------------------ small helpers

local function safeJson(path, default)
  local ok, res = pcall(root.assetJson, path)
  if ok and res ~= nil then return res end
  return default
end

-- Deep copy that keeps metatables: tables converted from Json carry a __typehint (array/object)
-- and __nils; losing them would turn an empty array parameter into an object, and the exact
-- (parameter-equal) inventory matching would then miss the item.
local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  local mt = getmetatable(v)
  if mt then setmetatable(r, mt) end
  return r
end
K.copy = copy

-- Canonical JSON-ish key (sorted object keys) so equal parameters give equal keys.
local function canon(v)
  local t = type(v)
  if t == "table" then
    local n = #v
    local isArray = n > 0 or next(v) == nil
    if isArray then
      for k in pairs(v) do
        if type(k) ~= "number" then isArray = false break end
      end
    end
    local parts = {}
    if isArray then
      for i = 1, n do parts[#parts + 1] = canon(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local x = v[k]
      if x == nil then x = v[tonumber(k)] end
      parts[#parts + 1] = string.format("%q:%s", k, canon(x))
    end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif t == "string" then
    return string.format("%q", v)
  elseif t == "number" then
    if v == math.floor(v) then return string.format("%d", v) end
    return string.format("%.6g", v)
  else
    return tostring(v)
  end
end
K.canon = canon

function K.itemKey(desc)
  local params = desc.parameters
  if params == nil or next(params) == nil then return desc.name .. "|" end
  return desc.name .. "|" .. canon(params)
end

function K.single(desc, count)
  return { name = desc.name, count = count or 1, parameters = copy(desc.parameters or {}) }
end

-- ------------------------------------------------------------------ data

function K.config()
  if not K._config then
    local r = safeJson("/cook/recipes.config", {})
    if type(r.recipes) == "table" and r.recipes.inputs == nil then r = r.recipes end
    K._config = {
      recipes = r,   -- a wrapped { "recipes": {...} } form is accepted too
      cookgen = safeJson("/cook/cookgen.config", {}),
    }
  end
  return K._config
end

function K.effectivenessConfig()
  local e = K.config().cookgen.effectiveness or {}
  return {
    base = e.base or 0.75,
    singleSlotMatch = e.singleSlotMatch or 1.0,
    oneMatch = e.oneMatch or 0.9,
    twoMatches = e.twoMatches or 1.0,
  }
end

function K.rarityColor(rarity)
  local c = (K.config().cookgen.rarityColor or {})[rarity or "common"]
  return c or "#ffffff"
end

-- Does an asset exist? (directives and frame selectors stripped). Uses root.assetOrigin when the engine
-- has it, else whether root.imageSize succeeds.
function K.assetExists(path)
  if type(path) ~= "string" or path == "" then return false end
  local base = path:gsub("[?:].*$", "")
  if root.assetOrigin then
    local ok, origin = pcall(root.assetOrigin, base)
    return ok and origin ~= nil
  end
  return (pcall(root.imageSize, base))
end

local itemExistsCache = {}
-- Does an item exist in the loaded assets? (e.g. FU-only items in the vanilla profile do not)
function K.itemExists(name)
  if type(name) ~= "string" then return false end
  if itemExistsCache[name] == nil then
    local ok, cfg = pcall(root.itemConfig, { name = name, count = 1, parameters = {} })
    itemExistsCache[name] = ok and cfg ~= nil
  end
  return itemExistsCache[name]
end

-- Vanilla icon used when a recipe's dish icon is missing (recipes.config points at FU sprites, which the
-- vanilla-only profile does not have; an item whose icon is missing cannot even be created).
K.FALLBACK_ICON = "/items/generic/food/tier1/meatstew.png"

-- Makes a cookFood block safe to give: a missing icon is replaced by the fallback (directives kept).
function K.sanitizeFood(food)
  if type(food) == "table" and not K.assetExists(food.icon) then
    food.icon = K.FALLBACK_ICON
  end
  return food
end

-- Station of a recipe definition (recipes.config "station", default kitchen).
local function stationOf(def)
  return def.station or "kitchen"
end

-- The plain output item of a generic recipe (R9): "output" (or "item"), else the first original.
function K.genericOutput(def)
  local name = def.output or def.item
  if type(name) == "table" then name = name.name or name.item end
  if not name and type(def.originals) == "table" then name = def.originals[1] end
  return name
end

-- Recipe list entries for a station.
--   learned: player property cookRecipes ({ uid = cookRecipe })
-- Entry: { key, recipeId, def, cookRecipe (nil for generic), generic, name, tier, planet, worldId }
function K.entries(station, learned, recipes)
  recipes = recipes or K.config().recipes
  local list = {}
  for uid, cr in pairs(learned or {}) do
    local def = type(cr) == "table" and recipes[cr.recipe or ""] or nil
    if def and stationOf(def) == station then
      local world = cr.world or {}
      list[#list + 1] = {
        key = tostring(cr.uid or uid), recipeId = cr.recipe, def = def, cookRecipe = cr, generic = false,
        name = cr.name or def.name or cr.recipe, tier = cr.tier or world.tier or 1,
        planet = (world.name and world.name ~= "") and world.name or nil, worldId = world.id,
      }
    end
  end
  for id, def in pairs(recipes) do
    if type(def) == "table" and def.generic and stationOf(def) == station and K.genericOutput(def)
      and K.itemExists(K.genericOutput(def)) then
      list[#list + 1] = {
        key = "generic:" .. id, recipeId = id, def = def, generic = true,
        name = def.name or id, tier = nil, planet = nil, worldId = nil,
      }
    end
  end
  return list
end

-- Input slots of a recipe: { index, type | item, count, matchable }
function K.slots(def)
  local slots = {}
  local g = gen()
  for i, input in ipairs(def.inputs or {}) do
    local items = input.item or input.name
    if type(items) == "string" then items = { items } end
    local matchable = input.type ~= nil
    if g and g.inputMatchable then
      local ok, m = pcall(g.inputMatchable, input)
      if ok then matchable = m == true end
    end
    slots[i] = {
      index = i,
      type = input.type,
      items = items,                       -- specific input: accepted item names (alternatives)
      item = items and items[1] or nil,    -- the one shown when empty
      count = math.max(1, math.floor(input.count or 1)),
      matchable = matchable,
    }
  end
  return slots
end

-- ------------------------------------------------------------------ ingredients

local ingredientCache = {}

function K.clearCache()
  ingredientCache = {}
end

-- cookgen.ingredient of a descriptor (cached by exact key). Never errors.
function K.ingredient(desc)
  local key = K.itemKey(desc)
  local hit = ingredientCache[key]
  if hit ~= nil then return hit or nil end
  local res = false
  local g = gen()
  if g and g.ingredient then
    local ok, r = pcall(g.ingredient, K.single(desc, 1))
    if ok and type(r) == "table" then res = r end
  end
  ingredientCache[key] = res
  return res or nil
end

-- Aggregate stacks of the same exact item into one pool entry.
-- Pool entry: { key, desc (count 1), count, ing }
function K.pool(inv)
  local byKey, list = {}, {}
  for _, desc in ipairs(inv.items() or {}) do
    if type(desc) == "table" and desc.name and (desc.count or 1) > 0 then
      local key = K.itemKey(desc)
      local e = byKey[key]
      if not e then
        e = { key = key, desc = K.single(desc, 1), count = 0 }
        byKey[key] = e
        list[#list + 1] = e
      end
      e.count = e.count + (desc.count or 1)
    end
  end
  for _, e in ipairs(list) do e.ing = K.ingredient(e.desc) end
  table.sort(list, function(a, b) return a.key < b.key end)
  return list, byKey
end

-- Does a pool entry fit a slot?
-- Same rule as cookgen's matcher: typed plant slots take plants of that type, meat/fish slots take
-- that kind, specific slots take the listed item names (tagged or not).
function K.accepts(slot, entry)
  if slot.items then
    for _, n in ipairs(slot.items) do
      if entry.desc.name == n then return true end
    end
    return false
  end
  local ing = entry.ing
  if not ing then return false end
  if slot.type == "meat" or slot.type == "fish" then return ing.kind == slot.type end
  return ing.kind == "plant" and ing.type == slot.type
end

local function latentSum(ing)
  local s = 0
  for _, l in ipairs((ing and ing.latents) or {}) do
    s = s + math.abs(tonumber(l.value or l[2]) or 0)
  end
  return s
end

function K.fromPlanet(entry, worldId)
  return worldId ~= nil and entry and entry.ing and entry.ing.planetId ~= nil and entry.ing.planetId == worldId
end

-- Selection model: sel[i] = ordered list of pool entries the slot may draw from (several stacks:
-- other varieties of the same type, or the same exact item; one exact item split over several bags is
-- already one pool entry). K.alloc takes the items for N cooks from those lists in priority order.
-- An empty list (or nil) = the slot is empty.

local function priority(rEntry, slot, pinned)
  return function(a, b)
    if pinned then
      local pa, pb = a.key == pinned, b.key == pinned
      if pa ~= pb then return pa end
    end
    local pa = slot.matchable and K.fromPlanet(a, rEntry.worldId) and 1 or 0
    local pb = slot.matchable and K.fromPlanet(b, rEntry.worldId) and 1 or 0
    if pa ~= pb then return pa > pb end
    local la, lb = latentSum(a.ing), latentSum(b.ing)
    if la ~= lb then return la > lb end
    if a.count ~= b.count then return a.count > b.count end
    return a.key < b.key
  end
end

-- All pool entries a slot accepts, best first: recipe's planet (planet-matchable slots), then most
-- latents, then largest stack.
function K.candidates(rEntry, slot, pool, pinned)
  local list = {}
  for _, e in ipairs(pool) do
    if K.accepts(slot, e) and e.count > 0 then list[#list + 1] = e end
  end
  table.sort(list, priority(rEntry, slot, pinned))
  return list
end

-- Auto-fill. keep: slot -> pool key pinned first (a dropped / clicked item); blank: slot -> true for
-- slots the player cleared (they stay empty).
function K.autofill(rEntry, pool, keep, blank)
  local sel = {}
  for i, slot in ipairs(K.slots(rEntry.def)) do
    if blank and blank[i] then sel[i] = {}
    else sel[i] = K.candidates(rEntry, slot, pool, keep and keep[i]) end
  end
  return sel
end

-- Allocation order: specific-item slots first, then typed slots with fewer candidates (like cookgen).
local function allocOrder(slots, sel)
  local order = {}
  for i, slot in ipairs(slots) do order[#order + 1] = { i = i, specific = slot.type == nil, n = #(sel[i] or {}) } end
  table.sort(order, function(a, b)
    if a.specific ~= b.specific then return a.specific end
    if a.n ~= b.n then return a.n < b.n end
    return a.i < b.i
  end)
  return order
end

-- Items for n cooks. countFn(desc) -> exact count held (default: pool counts).
-- Returns parts (slot -> { { entry, n } ... }), ok, short (slot -> missing items).
function K.alloc(rEntry, sel, n, countFn)
  n = math.max(1, math.floor(n or 1))
  local slots = K.slots(rEntry.def)
  local avail, parts, short, ok = {}, {}, {}, true
  for _, o in ipairs(allocOrder(slots, sel)) do
    local i = o.i
    local need = slots[i].count * n
    local list = {}
    for _, e in ipairs(sel[i] or {}) do
      if avail[e.key] == nil then avail[e.key] = countFn and (countFn(e.desc) or 0) or e.count end
      if need <= 0 then break end
      local take = math.min(need, avail[e.key])
      if take > 0 then
        list[#list + 1] = { entry = e, n = take }
        avail[e.key] = avail[e.key] - take
        need = need - take
      end
    end
    parts[i] = list
    if need > 0 then ok = false short[i] = need end
  end
  return parts, ok, short
end

function K.complete(rEntry, sel, countFn)
  local _, ok = K.alloc(rEntry, sel, 1, countFn)
  return ok
end

-- Items taken per pool key for the allocation: { key = { entry, n } }
function K.needs(parts)
  local needs = {}
  for _, list in pairs(parts) do
    for _, p in ipairs(list) do
      local x = needs[p.entry.key]
      if not x then x = { entry = p.entry, n = 0 } needs[p.entry.key] = x end
      x.n = x.n + p.n
    end
  end
  return needs
end

-- How many times the recipe can be cooked (largest n whose allocation succeeds, at most 999).
function K.maxCount(rEntry, sel, countFn)
  local function fits(n) local _, ok = K.alloc(rEntry, sel, n, countFn) return ok end
  if not fits(1) then return 0 end
  local lo, hi = 1, 2
  while hi <= 999 and fits(hi) do lo = hi hi = hi * 2 end
  if hi > 999 then
    if fits(999) then return 999 end
    hi = 999
  end
  while hi - lo > 1 do
    local mid = (lo + hi) // 2
    if fits(mid) then lo = mid else hi = mid end
  end
  return lo
end

-- Planet items of a slot's allocation and whether they are the majority (cookgen's rule: more than
-- half of the slot's items by count come from the recipe's planet).
function K.slotPlanet(rEntry, slot, list)
  local planet, total = 0, 0
  for _, p in ipairs(list or {}) do
    total = total + p.n
    if K.fromPlanet(p.entry, rEntry.worldId) then planet = planet + p.n end
  end
  return planet > 0 and planet * 2 > total, planet, total
end

-- Local effectiveness (spec + DESIGN 3) with a readable reason, for n cooks.
function K.effectiveness(rEntry, sel, n, countFn)
  local cfg = K.effectivenessConfig()
  if rEntry.generic then return nil, "Generic recipe: no buffs" end
  local parts = K.alloc(rEntry, sel, n or 1, countFn)
  local matchable, matched = 0, 0
  for i, slot in ipairs(K.slots(rEntry.def)) do
    if slot.matchable then
      matchable = matchable + 1
      local need = slot.count * math.max(1, n or 1)
      local _, planet = K.slotPlanet(rEntry, slot, parts[i])
      if planet * 2 > need then matched = matched + 1 end
    end
  end
  local planet = rEntry.planet or "the recipe's planet"
  if matchable == 0 then
    return cfg.base, "No planet ingredient in this recipe"
  elseif matched == 0 then
    if matchable == 1 then
      return cfg.base, string.format("Use an ingredient from %s for %d%%", planet, math.floor(cfg.singleSlotMatch * 100 + 0.5))
    end
    return cfg.base, string.format("No slot mostly from %s (1: %d%%, 2: %d%%)", planet,
      math.floor(cfg.oneMatch * 100 + 0.5), math.floor(cfg.twoMatches * 100 + 0.5))
  elseif matchable == 1 then
    return cfg.singleSlotMatch, string.format("Ingredient from %s", planet)
  elseif matched == 1 then
    return cfg.oneMatch, string.format("1 slot from %s (2 for %d%%)", planet, math.floor(cfg.twoMatches * 100 + 0.5))
  end
  return cfg.twoMatches, string.format("%d slots from %s", matched, planet)
end

-- Ingredient list handed to cookgen.match / cookgen.cook: the allocation as pre-assigned entries
-- ({ descriptor, count, slot }, cookgen.md; several per slot), so cookgen uses exactly these items.
function K.ingredientList(parts)
  local list = {}
  local idx = {}
  for i in pairs(parts) do idx[#idx + 1] = i end
  table.sort(idx)
  for _, i in ipairs(idx) do
    for _, p in ipairs(parts[i]) do
      list[#list + 1] = { descriptor = K.single(p.entry.desc, p.n), count = p.n, slot = i, ingredient = p.entry.ing }
    end
  end
  return list
end

-- Preview for count cooks. Returns
--   { complete, generic, effectiveness, reason, food, latents, dropped, output, error, matchMissing, parts }
function K.preview(rEntry, sel, count, countFn)
  count = math.max(1, count or 1)
  local parts, ok = K.alloc(rEntry, sel, count, countFn)
  local res = { complete = ok, generic = rEntry.generic, parts = parts }
  res.effectiveness, res.reason = K.effectiveness(rEntry, sel, count, countFn)
  local outCount = math.max(1, math.floor(rEntry.def.outputCount or 1)) * count
  if rEntry.generic then
    res.output = { name = K.genericOutput(rEntry.def), count = outCount, parameters = {} }
    return res
  end
  if not res.complete then return res end
  local g = gen()
  if not (g and g.cook) then
    res.error = "Cooking data unavailable" .. (K.cookgenError and (": " .. K.cookgenError) or "")
    return res
  end
  local ingredients = K.ingredientList(parts)
  if g.match then
    local okm, m = pcall(g.match, rEntry.cookRecipe, ingredients, count)
    if okm and type(m) == "table" and m.ok == false then
      res.matchMissing = m.missing or {}
      sb.logWarn("[cook] kitchen: cookgen.match disagrees with the pane for %s: %s", rEntry.recipeId, sb.printJson(m.missing or {}))
    end
  end
  local okc, r = pcall(g.cook, rEntry.cookRecipe, ingredients, count)
  if not okc or type(r) ~= "table" or type(r.food) ~= "table" then
    res.error = okc and "These ingredients do not fit the recipe" or ("Cannot cook: " .. tostring(r))
    return res
  end
  res.food = K.sanitizeFood(r.food)
  res.effectiveness = r.effectiveness or r.food.effectiveness or res.effectiveness
  res.latents = r.latents or r.food.latents or {}
  res.dropped = r.dropped or r.food.dropped or {}
  res.output = { name = "cook_food", count = outCount, parameters = { cookFood = r.food } }
  return res
end

-- Max stack of an item (parameters may override the config). The adapter may answer itself
-- (inv.maxStack), else root.itemConfig; unknown -> 1000 (the engine default).
function K.maxStack(desc, inv)
  if inv and inv.maxStack then
    local ok, n = pcall(inv.maxStack, desc)
    if ok and tonumber(n) and n >= 1 then return math.floor(n) end
  end
  local p = desc.parameters or {}
  if tonumber(p.maxStack) and p.maxStack >= 1 then return math.floor(p.maxStack) end
  local ok, cfg = pcall(root.itemConfig, { name = desc.name, count = 1, parameters = p })
  if ok and type(cfg) == "table" and type(cfg.config) == "table" then
    local m = tonumber((cfg.parameters or {}).maxStack) or tonumber(cfg.config.maxStack)
    if m and m >= 1 then return math.floor(m) end
  end
  return 1000
end

-- Gives desc.count items in stacks of at most maxStack: an item descriptor with a count above the
-- item's maxStack is clamped by the engine, so a single giveItem of 2 bottled water (maxStack 1)
-- would hand out only 1.
function K.giveStacks(inv, desc)
  local total = math.floor(desc.count or 1)
  local size = K.maxStack(desc, inv)
  while total > 0 do
    local n = math.min(total, size)
    inv.give(K.single(desc, n))
    total = total - n
  end
end

-- Cook. Re-allocates against the live inventory (robust to changes since the preview), consumes
-- the exact items (every stack of every slot) and gives the food. Returns ok, message, output, count.
function K.cook(rEntry, sel, count, inv)
  count = math.floor(count or 1)
  if count < 1 then return false, "Nothing to cook" end
  local live = K.maxCount(rEntry, sel, inv.count)
  if live < 1 then
    if not K.complete(rEntry, sel) then return false, "Fill every ingredient slot first" end
    return false, "Your ingredients changed: missing items"
  end
  count = math.min(count, live)

  local preview = K.preview(rEntry, sel, count, inv.count)
  if preview.error or not preview.complete or not preview.output or not preview.output.name then
    return false, preview.error or "Nothing to cook"
  end
  -- never take ingredients for an output that cannot be created (the engine would drop it silently)
  if not K.itemExists(preview.output.name) then
    return false, "Cannot make " .. tostring(preview.output.name) .. " (item missing)"
  end

  local needs = K.needs(preview.parts)
  local keys = {}
  for k in pairs(needs) do keys[#keys + 1] = k end
  table.sort(keys)
  local consumed = {}
  for _, k in ipairs(keys) do
    local d = K.single(needs[k].entry.desc, needs[k].n)
    local before = inv.count(d)
    local ok = before >= d.count and inv.consume(d)
    if ok and inv.count(d) ~= before - d.count then ok = false end
    if not ok then
      for _, c in ipairs(consumed) do K.giveStacks(inv, c) end
      return false, "Could not take the ingredients; nothing was used"
    end
    consumed[#consumed + 1] = d
  end
  K.giveStacks(inv, preview.output)
  return true, string.format("Cooked %d", preview.output.count), preview.output, count
end

-- ------------------------------------------------------------------ player adapter

-- Inventory adapter over the `player` callbacks (pane, sim player). Lists every bag of
-- /player.config plus the cursor (swap) item; counts and consumes with exact matching, so only the
-- chosen variety (same name, its own parameters) is used.
function K.playerInventory()
  local names = {}
  local ok, bags = pcall(root.assetJson, "/player.config:inventory.itemBags")
  if ok and type(bags) == "table" then
    for name in pairs(bags) do names[#names + 1] = name end
  end
  if #names == 0 then names = { "mainBag", "materialBag", "objectBag", "reagentBag", "foodBag" } end
  table.sort(names)
  return {
    bags = names,
    items = function()
      local out = {}
      for _, bag in ipairs(names) do
        local size = player.itemBagSize(bag) or 0
        for slot = 0, size - 1 do
          local d = player.item({ bag, slot })
          if d then out[#out + 1] = d end
        end
      end
      local swap = player.swapSlotItem()
      if swap then out[#out + 1] = swap end
      return out
    end,
    count = function(desc) return player.hasCountOfItem(desc, true) or 0 end,
    consume = function(desc) return player.consumeItem(desc, false, true) ~= nil end,
    give = function(desc) player.giveItem(desc) end,
  }
end

-- ------------------------------------------------------------------ display helpers

function K.describeBuff(id, value)
  local g = gen()
  if g and g.describeBuff then
    local ok, s = pcall(g.describeBuff, id, value)
    if ok and type(s) == "string" then return s end
  end
  local v = tonumber(value) or 0
  return string.format("%s%s %s", v >= 0 and "+" or "", K.fmt(v), tostring(id))
end

function K.fmt(v)
  v = tonumber(v) or 0
  if math.abs(v - math.floor(v + 0.5)) < 0.05 then return string.format("%d", math.floor(v + 0.5)) end
  return string.format("%.1f", v)
end

local function hsvHex(h)
  h = (h % 360) / 60
  local s, v = 0.55, 0.95
  local c = v * s
  local x = c * (1 - math.abs(h % 2 - 1))
  local r, g, b
  if h < 1 then r, g, b = c, x, 0 elseif h < 2 then r, g, b = x, c, 0 elseif h < 3 then r, g, b = 0, c, x
  elseif h < 4 then r, g, b = 0, x, c elseif h < 5 then r, g, b = x, 0, c else r, g, b = c, 0, x end
  local m = v - c
  return string.format("%02x%02x%02x", math.floor((r + m) * 255), math.floor((g + m) * 255), math.floor((b + m) * 255))
end

-- Row colour (hex without '#'): cookgen.buffColor of the recipe's buffs, else from its hue shift.
function K.recipeColor(rEntry)
  if rEntry.generic then return "9a9a9a" end
  local cr = rEntry.cookRecipe or {}
  local g = gen()
  if g and g.buffColor then
    local ok, c = pcall(g.buffColor, { buffs = cr.buffs or {}, tier = cr.tier, recipe = cr.recipe })
    if ok and type(c) == "string" and #c >= 7 then return c:gsub("^#", ""):sub(1, 6) end
  end
  return hsvHex(90 + (tonumber(cr.hueShift) or 0))
end

function K.directives(rEntry)
  local cr = rEntry.cookRecipe
  if cr and tonumber(cr.hueShift) and cr.hueShift ~= 0 then
    return string.format("?hueshift=%d", math.floor(cr.hueShift))
  end
  return ""
end

return K
