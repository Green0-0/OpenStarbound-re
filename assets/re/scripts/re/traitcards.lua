-- Trait cards and the trait extractor: the rules of applying them to a re-weapon, as plain
-- functions over item descriptors. No pane, player or world API is used, so the trait bench
-- (/interface/re/traitbench/traitbench.lua), item build scripts and headless tests all go
-- through the same code. Needs `root` only.
--
--   reTraitCards.plan(weapon, tool, index)          what Apply would do (or why it cannot)
--   reTraitCards.apply(weapon, tool, index, opts)   do it: returns the new descriptors
--
-- `weapon` / `tool` are item descriptors ({ name, count, parameters }), `index` is the
-- 1-based trait row the player selected (nil = none). Nothing is mutated; the caller swaps
-- the descriptors it holds for the returned ones, which keeps the operation atomic.
--
-- The rules themselves (limit, one legendary, no duplicates, category, hidden) are
-- reTraits.validate / canAdd / candidates; this file adds what is specific to cards:
-- sources (inherent / random / bound), which rows may be replaced or extracted, the roll.

require "/scripts/re/util.lua"
require "/scripts/re/traits.lua"

reTraitCards = reTraitCards or {}
local C = reTraitCards

-- ------------------------------------------------------------------ config

local cardConfig

-- /re/traitcards.config, cached per Lua context.
function C.config()
  if not cardConfig then
    local ok, cfg = pcall(root.assetJson, "/re/traitcards.config")
    cardConfig = ok and cfg or {}
    if not ok then re.logOnce("traitcards.config", "cannot read /re/traitcards.config: %s", tostring(cfg)) end
    cardConfig.items = cardConfig.items or { random = "re_traitcard_random", named = "re_traitcard", extractor = "re_traitextractor" }
    cardConfig.messages = cardConfig.messages or {}
  end
  return cardConfig
end

-- ------------------------------------------------------------------ descriptors

-- Accepts "name", { name, count, parameters } and the positional { "name", count, parameters }.
-- Returns a fresh { name, count, parameters } (parameters shared, never mutated here) or nil.
function C.descriptor(item)
  if type(item) == "string" then return { name = item, count = 1, parameters = {} } end
  if type(item) ~= "table" then return nil end
  local name = item.name or item.item or item[1]
  if type(name) ~= "string" or name == "" then return nil end
  return { name = name, count = item.count or item[2] or 1, parameters = item.parameters or item[3] or {} }
end

local function itemConfig(item)
  local ok, cfg = pcall(root.itemConfig, item)
  if ok and type(cfg) == "table" then return cfg end
  return nil
end

-- A re-weapon is an item whose (built) config has `reWeapon`.
function C.isWeapon(item)
  item = C.descriptor(item)
  if not item then return false end
  local cfg = itemConfig(item)
  return cfg ~= nil and type(cfg.config) == "table" and type(cfg.config.reWeapon) == "table"
end

-- "random" | "named" | "extractor" | nil, and the trait id of a named card.
function C.toolKind(item)
  item = C.descriptor(item)
  if not item then return nil end
  local items = C.config().items
  if item.name == items.random then return "random" end
  if item.name == items.extractor then return "extractor" end
  if item.name == items.named then return "named", item.parameters.traitId end
  return nil
end

function C.isTool(item)
  return C.toolKind(item) ~= nil
end

-- The card that carries trait `id` (what the extractor returns).
function C.cardItem(id, count)
  return { name = C.config().items.named, count = count or 1, parameters = { traitId = id } }
end

-- category, validated trait list ({ {id=, source=}, ... }) of a weapon descriptor.
function C.weaponTraits(weapon)
  weapon = C.descriptor(weapon)
  if not weapon then return nil, {} end
  local category = reTraits.itemCategory(weapon)
  local list = reTraits.validate(category, reTraits.ofItem(weapon))
  return category, list
end

-- ------------------------------------------------------------------ display helpers

local function assetExists(path)
  if type(path) ~= "string" or path == "" then return false end
  path = path:match("^[^:?]+") or path
  if root.assetOrigin then
    local ok, origin = pcall(root.assetOrigin, path)
    return ok and origin ~= nil
  end
  local ok, size = pcall(root.imageSize, path)
  return ok and size ~= nil
end
C.assetExists = assetExists

-- Everything a UI needs to show trait `id`; never fails (unknown ids get a placeholder).
function C.traitInfo(id)
  local cfg = C.config()
  local def = id and reTraits.get(id)
  if not def then
    return { id = id, known = false, name = tostring(id or "?"), description = "This trait no longer exists.",
             rarity = "common", color = "#808080", icon = cfg.unknownIcon, hasIcon = false, categories = {} }
  end
  local hasIcon = assetExists(def.icon)
  return {
    id = def.id, known = true, name = def.name, description = def.description, rarity = def.rarity,
    color = reTraits.rarityColor(def.rarity), categories = def.categories, hidden = def.hidden,
    hasIcon = hasIcon,
    icon = hasIcon and def.icon or (cfg.fallbackIcons or {})[def.rarity] or cfg.unknownIcon
  }
end

-- "^#rrggbb;Name^reset;" (works for unknown ids too).
function C.coloredName(id)
  local info = C.traitInfo(id)
  return string.format("^%s;%s^reset;", info.color, info.name)
end

local function fill(template, plan)
  if type(template) ~= "string" then return "" end
  local cfg = C.config()
  local tags = {
    trait = plan.traitId and C.coloredName(plan.traitId) or "",
    old = plan.removed and C.coloredName(plan.removed.id) or "",
    category = (cfg.categoryLabels or {})[plan.category or ""] or tostring(plan.category or "this weapon"),
    max = tostring(re.config().maxTraits or 4)
  }
  return (template:gsub("<(%w+)>", function(tag) return tags[tag] end))
end

-- Text for a plan / result state: C.message("fullSelect", plan).
function C.message(key, plan)
  local template = C.config().messages[key]
  if template == nil then return tostring(key) end
  return fill(template, plan or {})
end

-- ------------------------------------------------------------------ rolling

-- Ids a random card may produce for this weapon. `replaceIndex`: the row being replaced
-- (its own trait is never rolled again).
function C.candidates(category, list, replaceIndex)
  local ids = reTraits.candidates(category, list, replaceIndex)
  local replaced = replaceIndex and list[replaceIndex] and list[replaceIndex].id
  if not replaced then return ids end
  local out = {}
  for _, id in ipairs(ids) do
    if id ~= replaced then out[#out + 1] = id end
  end
  return out
end

-- Picks one of C.candidates. `rng` (optional) returns a number in [0, 1).
function C.roll(category, list, replaceIndex, rng)
  local ids = C.candidates(category, list, replaceIndex)
  if #ids == 0 then return nil end
  rng = rng or math.random
  local weights = re.config().rarityWeights or {}
  local function pick(pool) return pool[math.min(#pool, math.floor(rng() * #pool) + 1)] end

  if C.config().rollMode == "trait" then
    local total = 0
    for _, id in ipairs(ids) do total = total + (weights[reTraits.get(id).rarity] or 1) end
    if total <= 0 then return pick(ids) end
    local r = rng() * total
    for _, id in ipairs(ids) do
      r = r - (weights[reTraits.get(id).rarity] or 1)
      if r < 0 then return id end
    end
    return ids[#ids]
  end

  -- "rarity": rarity first (among those that have a candidate), then uniform inside it
  local pools, order, total = {}, {}, 0
  for _, id in ipairs(ids) do
    local rarity = reTraits.get(id).rarity
    if not pools[rarity] then
      pools[rarity] = {}
      order[#order + 1] = rarity
      total = total + math.max(0, weights[rarity] or 1)
    end
    table.insert(pools[rarity], id)
  end
  if total <= 0 then return pick(ids) end
  local r = rng() * total
  for _, rarity in ipairs(order) do
    r = r - math.max(0, weights[rarity] or 1)
    if r < 0 then return pick(pools[rarity]) end
  end
  return pick(pools[order[#order]])
end

-- ------------------------------------------------------------------ plan

local function fail(plan, reason, extra)
  plan.ok = false
  plan.reason = reason
  for k, v in pairs(extra or {}) do plan[k] = v end
  plan.message = C.message(reason, plan)
  return plan
end

-- What applying `tool` to `weapon` with trait row `index` selected would do.
-- Returns a table:
--   ok            bool
--   reason        when not ok: noWeapon, notWeapon, noTool, notTool, unknownTrait, category,
--                 duplicate, inherent, fullSelect, fullInherent, legendarySelect,
--                 legendaryInherent, noCandidates, extractNone, extractSelect,
--                 extractInherent, extractRandom
--   needsSelection  true when picking (another) row would make it possible
--   suggest       row index worth selecting (the legendary to replace, the only bound trait)
--   action        when ok: "add" | "replace" | "extract"
--   index         row that changes (add: #traits + 1)
--   kind          "random" | "named" | "extractor";  traitId (named cards)
--   removed       { id, source } leaving the weapon (replace / extract)
--   destroysCard  replace of a bound trait: its card is lost
--   returns       extract: list of item descriptors given back
--   category, traits (validated list), message (preview text)
function C.plan(weapon, tool, index)
  local plan = { ok = false }
  weapon = C.descriptor(weapon)
  if not weapon then return fail(plan, "noWeapon") end
  if not C.isWeapon(weapon) then return fail(plan, "notWeapon") end
  local category, list = C.weaponTraits(weapon)
  plan.category, plan.traits = category, list

  local kind, traitId = C.toolKind(tool)
  if not C.descriptor(tool) then return fail(plan, "noTool") end
  if not kind then return fail(plan, "notTool") end
  plan.kind = kind

  local maxTraits = re.config().maxTraits or 4
  if type(index) ~= "number" or index < 1 or index > #list then index = nil end
  local target = index and list[index]

  -- ---- extractor
  if kind == "extractor" then
    local bound, only = 0, nil
    for i, entry in ipairs(list) do
      if entry.source == "bound" then bound, only = bound + 1, i end
    end
    if target then
      plan.removed = target
      if target.source == "inherent" then return fail(plan, "extractInherent") end
      if target.source ~= "bound" then return fail(plan, "extractRandom") end
      plan.ok, plan.action, plan.index = true, "extract", index
      plan.returns = { C.cardItem(target.id) }
      plan.message = C.message("extract", plan)
      return plan
    end
    if bound == 0 then return fail(plan, "extractNone") end
    return fail(plan, "extractSelect", { needsSelection = true, suggest = bound == 1 and only or nil })
  end

  -- ---- cards
  local replaceable = 0
  for _, entry in ipairs(list) do
    if entry.source ~= "inherent" then replaceable = replaceable + 1 end
  end
  local function full()
    if replaceable == 0 then return fail(plan, "fullInherent") end
    return fail(plan, "fullSelect", { needsSelection = true })
  end

  if kind == "named" then
    if type(traitId) ~= "string" or not reTraits.get(traitId) then return fail(plan, "unknownTrait") end
    plan.traitId = traitId
    -- category and duplicates do not depend on the selected row
    if category and not re.contains(reTraits.get(traitId).categories, category) then return fail(plan, "category") end
    for _, entry in ipairs(list) do
      if entry.id == traitId then return fail(plan, "duplicate") end
    end
    if target and target.source == "inherent" then
      plan.removed = target
      return fail(plan, "inherent", { needsSelection = replaceable > 0 })
    end
    local ok, reason = reTraits.canAdd(category, list, traitId, index)
    if not ok then
      if reason == "full" then return full() end
      if reason == "legendary" then
        for i, entry in ipairs(list) do
          local def = reTraits.get(entry.id)
          if def and def.rarity == "legendary" and i ~= index then
            plan.removed = entry
            if entry.source == "inherent" then return fail(plan, "legendaryInherent") end
            return fail(plan, "legendarySelect", { needsSelection = true, suggest = i })
          end
        end
      end
      return fail(plan, reason == "category" and "category" or reason == "duplicate" and "duplicate" or "internal")
    end
  else -- random
    if target and target.source == "inherent" then
      plan.removed = target
      return fail(plan, "inherent", { needsSelection = replaceable > 0 })
    end
    if not target and #list >= maxTraits then return full() end
    if #C.candidates(category, list, index) == 0 then return fail(plan, "noCandidates") end
  end

  plan.ok = true
  plan.action = target and "replace" or "add"
  plan.index = index or (#list + 1)
  plan.removed = target or nil
  plan.destroysCard = target ~= nil and target.source == "bound"
  local key = plan.action .. (kind == "random" and "Random" or "")
  plan.message = C.message(key, plan) .. (plan.destroysCard and C.message("destroysCard", plan) or "")
  return plan
end

-- ------------------------------------------------------------------ apply

local function emptyList()
  if jarray then return jarray() end
  return {}
end

-- Applies `tool` to `weapon`. opts (optional): { roll = traitId (forces the random card's
-- result; must be a valid candidate), rng = function }.
-- Not ok: the plan table (see C.plan); nothing changed.
-- Ok: the plan fields plus
--   weapon     the new weapon descriptor: same name and parameters (reUid, reEnergy, reAmmo,
--              everything else untouched), only parameters.reTraits replaced
--   tool       what is left of the tool stack (nil when the last one was used)
--   returned   list of item descriptors to hand to the player (the extracted card)
--   added      { id, source } put on the weapon (add / replace)
--   traits     the new trait list
--   message    result text
function C.apply(weapon, tool, index, opts)
  opts = opts or {}
  weapon, tool = C.descriptor(weapon), C.descriptor(tool)
  local plan = C.plan(weapon, tool, index)
  if not plan.ok then return plan end

  local list = {}
  for i, entry in ipairs(plan.traits) do list[i] = { id = entry.id, source = entry.source } end

  if plan.action == "extract" then
    table.remove(list, plan.index)
  else
    local id = plan.traitId
    if plan.kind == "random" then
      local candidates = C.candidates(plan.category, plan.traits, plan.removed and plan.index or nil)
      id = opts.roll
      if id ~= nil and not re.contains(candidates, id) then return fail(plan, "internal") end
      id = id or C.roll(plan.category, plan.traits, plan.removed and plan.index or nil, opts.rng)
      if not id then return fail(plan, "noCandidates") end
      plan.traitId = id
    end
    plan.added = { id = id, source = plan.kind == "named" and "bound" or "random" }
    list[plan.index] = plan.added
  end

  -- the core has the last word: the new list must survive validation unchanged
  local validated = reTraits.validate(plan.category, list)
  if #validated ~= #list then return fail(plan, "internal") end
  for i, entry in ipairs(list) do
    if validated[i].id ~= entry.id or validated[i].source ~= entry.source then return fail(plan, "internal") end
  end

  -- shallow copy: every other parameter keeps its exact value (and JSON type)
  local parameters = {}
  for k, v in pairs(weapon.parameters) do parameters[k] = v end
  if #list == 0 then
    parameters.reTraits = emptyList()
  else
    parameters.reTraits = list
  end
  plan.weapon = { name = weapon.name, count = weapon.count, parameters = parameters }
  plan.tool = tool.count > 1 and { name = tool.name, count = tool.count - 1, parameters = tool.parameters } or nil
  plan.returned = plan.returns or {}
  plan.traits = list
  plan.message = C.message(plan.action == "extract" and "doneExtract" or plan.action == "replace" and "doneReplace" or "doneAdd", plan)
  return plan
end
