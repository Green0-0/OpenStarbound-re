-- re-combat trait registry, validation, stat aggregation and hook dispatch.
-- Usable from any Lua context that has `root` (weapon scripts, animation scripts, panes,
-- item build scripts). API reference: doc/combat/framework.md section "Traits".

require "/scripts/re/util.lua"

reTraits = reTraits or {}
reTraits.scripts = reTraits.scripts or {}   -- id -> hook table, filled by reTraits.define

local ALL_CATEGORIES = {"melee", "staff", "gun"}

-- ------------------------------------------------------------------ registry

local registry, ordered

local function normalise(def, path)
  if type(def) ~= "table" or type(def.id) ~= "string" then
    re.logOnce("trait:" .. tostring(path), "trait file %s has no string id, ignored", tostring(path))
    return nil
  end
  def.path = path
  def.name = def.name or def.id
  def.description = def.description or ""
  def.rarity = def.rarity or "common"
  if not re.contains(re.config().rarities or {}, def.rarity) then
    re.logOnce("traitrarity:" .. def.id, "trait %s has unknown rarity %s, using common", def.id, tostring(def.rarity))
    def.rarity = "common"
  end
  def.categories = def.categories or ALL_CATEGORIES
  def.stats = def.stats or {}
  def.config = def.config or {}
  return def
end

-- id -> definition for every /**/*.retrait asset. Cached per Lua context.
function reTraits.registry()
  if registry then return registry end
  registry, ordered = {}, {}
  local ok, files = pcall(root.assetsByExtension, "retrait")
  if not ok or type(files) ~= "table" then
    re.logOnce("traitscan", "root.assetsByExtension('retrait') failed: %s", tostring(files))
    return registry
  end
  local paths = {}
  for k, v in pairs(files) do
    paths[#paths + 1] = type(v) == "string" and v or k
  end
  table.sort(paths)
  for _, path in ipairs(paths) do
    local okJson, def = pcall(root.assetJson, path)
    if okJson then
      def = normalise(def, path)
      if def then
        if registry[def.id] then
          re.logOnce("traitdup:" .. def.id, "duplicate trait id %s (%s and %s), keeping the first", def.id, registry[def.id].path, path)
        else
          registry[def.id] = def
          ordered[#ordered + 1] = def
        end
      end
    else
      re.logOnce("traitjson:" .. path, "cannot parse %s: %s", path, tostring(def))
    end
  end
  local rank = {}
  for i, r in ipairs(re.config().rarities or {}) do rank[r] = i end
  table.sort(ordered, function(a, b)
    local ra, rb = rank[a.rarity] or 0, rank[b.rarity] or 0
    if ra ~= rb then return ra < rb end
    return a.id < b.id
  end)
  return registry
end

function reTraits.get(id)
  return reTraits.registry()[id]
end

-- All definitions (sorted by rarity, then id), optionally only those valid for a category.
function reTraits.list(category)
  reTraits.registry()
  if not category then return ordered end
  local out = {}
  for _, def in ipairs(ordered) do
    if re.contains(def.categories, category) then out[#out + 1] = def end
  end
  return out
end

function reTraits.rarityColor(rarity)
  local colors = re.config().rarityColors or {}
  return colors[rarity] or "#ffffff"
end

-- "^#rrggbb;Name^reset;"
function reTraits.coloredName(id)
  local def = reTraits.get(id)
  if not def then return tostring(id) end
  return string.format("^%s;%s^reset;", reTraits.rarityColor(def.rarity), def.name)
end

-- ------------------------------------------------------------------ item helpers

-- The trait list ({ {id=, source=}, ... }) of an item descriptor or item config.
function reTraits.ofItem(item)
  if type(item) ~= "table" then return {} end
  local list = item.parameters and item.parameters.reTraits
  if list == nil then list = item.reTraits end
  if list == nil and item.name then
    local ok, cfg = pcall(root.itemConfig, item)
    if ok and cfg then list = (cfg.parameters and cfg.parameters.reTraits) or (cfg.config and cfg.config.reTraits) end
  end
  return re.copy(list or {})
end

-- The re-weapon category of an item descriptor ("melee" | "staff" | "gun"), or nil.
function reTraits.itemCategory(item)
  if type(item) ~= "table" then return nil end
  local ok, cfg = pcall(root.itemConfig, item)
  if not ok or not cfg then return nil end
  local rw = cfg.config and cfg.config.reWeapon
  return rw and rw.category or nil
end

-- ------------------------------------------------------------------ validation

-- Returns cleanedList, problems. Invalid entries are dropped (never raised).
function reTraits.validate(category, list)
  local cfg = re.config()
  local maxTraits, maxLegendary = cfg.maxTraits or 4, cfg.maxLegendary or 1
  local out, problems, seen, legendary = {}, {}, {}, 0
  for _, entry in ipairs(list or {}) do
    if type(entry) == "string" then entry = { id = entry, source = "inherent" } end
    local id = type(entry) == "table" and entry.id or nil
    local def = id and reTraits.get(id)
    if not def then
      problems[#problems + 1] = "unknown trait " .. tostring(id)
    elseif seen[id] then
      problems[#problems + 1] = "duplicate trait " .. id
    elseif category and not re.contains(def.categories, category) then
      problems[#problems + 1] = "trait " .. id .. " is not available for " .. tostring(category)
    elseif #out >= maxTraits then
      problems[#problems + 1] = "more than " .. maxTraits .. " traits, dropped " .. id
    elseif def.rarity == "legendary" and legendary >= maxLegendary then
      problems[#problems + 1] = "more than " .. maxLegendary .. " legendary trait, dropped " .. id
    else
      seen[id] = true
      if def.rarity == "legendary" then legendary = legendary + 1 end
      out[#out + 1] = { id = id, source = entry.source or "inherent" }
    end
  end
  return out, problems
end

-- Can trait `id` be put on a weapon of `category` holding `list`?  replaceIndex (optional)
-- is the 1-based index of the entry it would replace. Returns ok, reason.
function reTraits.canAdd(category, list, id, replaceIndex)
  local def = reTraits.get(id)
  if not def then return false, "unknown" end
  if category and not re.contains(def.categories, category) then return false, "category" end
  local cfg = re.config()
  local count, legendary = 0, 0
  for i, entry in ipairs(list or {}) do
    if i ~= replaceIndex then
      if entry.id == id then return false, "duplicate" end
      count = count + 1
      local other = reTraits.get(entry.id)
      if other and other.rarity == "legendary" then legendary = legendary + 1 end
    end
  end
  if count >= (cfg.maxTraits or 4) then return false, "full" end
  if def.rarity == "legendary" and legendary >= (cfg.maxLegendary or 1) then return false, "legendary" end
  return true
end

-- Ids that reTraits.canAdd accepts for this weapon (optionally replacing replaceIndex).
function reTraits.candidates(category, list, replaceIndex)
  local out = {}
  for _, def in ipairs(reTraits.list(category)) do
    if not def.hidden and reTraits.canAdd(category, list, def.id, replaceIndex) then out[#out + 1] = def.id end
  end
  return out
end

-- A random id out of reTraits.candidates, weighted by /re/combat.config:rarityWeights. nil if none.
function reTraits.randomCandidate(category, list, replaceIndex)
  local ids = reTraits.candidates(category, list, replaceIndex)
  if #ids == 0 then return nil end
  local weights, total = re.config().rarityWeights or {}, 0
  for _, id in ipairs(ids) do total = total + (weights[reTraits.get(id).rarity] or 1) end
  local roll = math.random() * total
  for _, id in ipairs(ids) do
    roll = roll - (weights[reTraits.get(id).rarity] or 1)
    if roll <= 0 then return id end
  end
  return ids[#ids]
end

-- ------------------------------------------------------------------ stats

function reTraits.statType(name)
  local t = (re.config().stats or {})[name]
  if type(t) == "table" then t = t.type end
  return t == "mult" and "mult" or "add"
end

-- Sums a list of stat tables ({name = bonus}) into effective values:
-- "mult" stats: max(0, 1 + sum), "add" stats: sum. Every vocabulary stat is present.
function reTraits.aggregateStats(statTables)
  local sums = {}
  for _, stats in ipairs(statTables) do
    for name, value in pairs(stats) do
      if type(value) == "number" then sums[name] = (sums[name] or 0) + value end
    end
  end
  local out = {}
  for name, _ in pairs(re.config().stats or {}) do
    out[name] = reTraits.statType(name) == "mult" and 1 or 0
  end
  for name, sum in pairs(sums) do
    if reTraits.statType(name) == "mult" then out[name] = math.max(0, 1 + sum) else out[name] = sum end
  end
  return out
end

-- ------------------------------------------------------------------ scripts

-- Called by trait scripts: reTraits.define("my_trait", { hitDealt = function(self, w, hit, atk) ... end })
function reTraits.define(id, hooks)
  reTraits.scripts[id] = hooks
end

-- ------------------------------------------------------------------ manager (weapon script side)

local Manager = {}
Manager.__index = Manager

-- Builds trait instances for a weapon. `weapon` is the ReWeapon context (may be nil for
-- read-only uses such as tooltips).
function reTraits.newManager(weapon, category, list)
  local m = setmetatable({}, Manager)
  local cleaned, problems = reTraits.validate(category, list)
  for _, p in ipairs(problems) do re.logOnce("traitvalid:" .. p, "weapon trait list: %s", p) end
  m.list = cleaned
  m.instances = {}
  m.byId = {}
  m.targetEntries = {}
  m.onHitEntries = {}
  for _, entry in ipairs(cleaned) do
    local def = reTraits.get(entry.id)
    if def.script and weapon then re.try("trait script " .. def.script, require, def.script) end
    local inst = { id = def.id, def = def, config = def.config, source = entry.source, weapon = weapon, state = {} }
    local hooks = weapon and reTraits.scripts[def.id]
    if def.script and weapon and not hooks then
      re.logOnce("traitnohooks:" .. def.id, "%s did not call reTraits.define('%s', ...)", def.script, def.id)
    end
    if hooks then setmetatable(inst, { __index = hooks }) end
    m.instances[#m.instances + 1] = inst
    m.byId[def.id] = inst
    for _, e in ipairs(def.target or {}) do m.targetEntries[#m.targetEntries + 1] = reTraits.prepareEntry(e, def) end
    for _, e in ipairs(def.onHit or {}) do m.onHitEntries[#m.onHitEntries + 1] = reTraits.prepareEntry(e, def) end
  end
  return m
end

-- System traits: the ids in /re/combat.config "systemTraits" (mods patch that list; the
-- cooking overhaul adds "cook_food"). Every re-weapon runs them as hook receivers only: no
-- validation, no declarative stats / target / onHit, never in the item's reTraits, so they
-- are never listed (tooltips, cards, bench, re.weaponState), counted or rolled.
function reTraits.systemInstances(weapon)
  local out = {}
  for _, id in ipairs(re.config().systemTraits or {}) do
    local def = reTraits.get(id)
    if not def then
      re.logOnce("systemtrait:" .. tostring(id), "system trait %s does not exist", tostring(id))
    else
      if def.script then re.try("trait script " .. def.script, require, def.script) end
      local inst = { id = def.id, def = def, config = def.config, source = "system", weapon = weapon, state = {} }
      local hooks = reTraits.scripts[def.id]
      if hooks then setmetatable(inst, { __index = hooks }) end
      out[#out + 1] = inst
    end
  end
  return out
end

-- Splits the source-side filter (`when`) from the payload that travels in sourceData.
function reTraits.prepareEntry(entry, def)
  local payload = re.copy(entry)
  local when = payload.when
  payload.when = nil
  payload.trait = def and def.id or payload.trait
  if def and def.targetScript and not payload.script then payload.script = def.targetScript end
  return { when = when, payload = payload }
end

-- when = { slot = "primary"|"secondary", kind = "basic"|"charged"|"secondary"|"trait" | {..list..}, proc = bool }
function reTraits.entryApplies(prepared, atk, noProc)
  local when = prepared.when
  if noProc and not (when and when.proc == false) then return false end
  if not when then return true end
  if when.slot and when.slot ~= atk.slot then return false end
  if when.kind then
    if type(when.kind) == "table" then
      if not re.contains(when.kind, atk.kind) then return false end
    elseif when.kind ~= atk.kind then
      return false
    end
  end
  return true
end

function Manager:has(id)
  return self.byId[id] ~= nil
end

function Manager:statTables()
  local out = {}
  for _, inst in ipairs(self.instances) do out[#out + 1] = inst.def.stats end
  return out
end

-- Appends the declarative target / onHit payloads that apply to this attack.
function Manager:fillSourceData(sd, atk, noProc)
  for _, p in ipairs(self.targetEntries) do
    if reTraits.entryApplies(p, atk, noProc) then
      sd.target = sd.target or {}
      sd.target[#sd.target + 1] = p.payload
    end
  end
  for _, p in ipairs(self.onHitEntries) do
    if reTraits.entryApplies(p, atk, noProc) then
      sd.onHit = sd.onHit or {}
      sd.onHit[#sd.onHit + 1] = p.payload
    end
  end
end

-- ------------------------------------------------------------------ hook dispatch

local Dispatcher = {}
Dispatcher.__index = Dispatcher

-- A dispatcher calls `receiver[name](receiver, context, ...)` on every receiver that
-- defines `name`, in registration order, each under pcall.
function reTraits.newDispatcher(context)
  return setmetatable({ context = context, receivers = {}, cache = {} }, Dispatcher)
end

-- exclude (optional): set of hook names never delivered to this receiver.
function Dispatcher:add(receiver, label, exclude)
  self.receivers[#self.receivers + 1] = { receiver = receiver, label = label or tostring(receiver.id or receiver.name or "?"), exclude = exclude }
  self.cache = {}
end

function Dispatcher:listeners(name)
  local list = self.cache[name]
  if list == nil then
    list = {}
    for _, r in ipairs(self.receivers) do
      if type(r.receiver[name]) == "function" and not (r.exclude and r.exclude[name]) then list[#list + 1] = r end
    end
    if #list == 0 then list = false end
    self.cache[name] = list
  end
  return list
end

function Dispatcher:call(name, a, b, c, d)
  local list = self.cache[name]
  if list == nil then list = self:listeners(name) end
  if not list then return end
  local context = self.context
  for i = 1, #list do
    local r = list[i]
    local ok, err = pcall(r.receiver[name], r.receiver, context, a, b, c, d)
    if not ok then
      re.logOnce("hook:" .. r.label .. ":" .. name .. ":" .. tostring(err), "hook %s of %s failed: %s", name, r.label, tostring(err))
    end
  end
end
