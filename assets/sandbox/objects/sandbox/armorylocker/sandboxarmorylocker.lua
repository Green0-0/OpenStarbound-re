-- Sandbox armory locker (server side container script).
-- Fills itself at runtime by ENUMERATING the loaded item assets (so it follows mods such as
-- Frackin' Universe), falling back to a small curated vanilla list. One locker per "kind"
-- (object parameter sandboxLockerKind): weapons | uniques | armor | augments.
-- Refills when found completely empty (config refillWhenEmpty).

local FILES_PER_TICK = 80

local RARITY_ORDER = { common = 1, uncommon = 2, rare = 3, legendary = 4, essential = 5 }

local FALLBACK = {
  weapons = {
    { "commonbroadsword", 3 }, { "rarebroadsword", 6 }, { "commonshortsword", 3 }, { "rareshortsword", 6 },
    { "commondagger", 3 }, { "raredagger", 6 }, { "commonaxe", 3 }, { "rareaxe", 6 },
    { "commonhammer", 3 }, { "rarehammer", 6 }, { "commonspear", 3 }, { "rarespear", 6 },
    { "commonpistol", 3 }, { "rarepistol", 6 }, { "commonmachinepistol", 3 }, { "raremachinepistol", 6 },
    { "commonassaultrifle", 3 }, { "rareassaultrifle", 6 }, { "commonshotgun", 3 }, { "rareshotgun", 6 },
    { "commonsniperrifle", 3 }, { "raresniperrifle", 6 }, { "commonrocketlauncher", 3 }, { "rarerocketlauncher", 6 },
    { "commongrenadelauncher", 3 }, { "raregrenadelauncher", 6 }
  },
  uniques = {
    { "flamethrower", 6 }, { "neopistol", 6 }, { "adaptablecrossbow", 6 }, { "spaceplasmarifle", 6 },
    { "bomb", 1, 20 }, { "javelin", 1, 20 }
  },
  armor = {
    { "apextier1head", 1 }, { "apextier1chest", 1 }, { "apextier1pants", 1 }
  },
  augments = {
    { "healthaugment1", 1 }, { "damageaugment1", 1 }, { "lightaugment1", 1 },
    { "bandage", 1, 50 }, { "salve", 1, 20 }
  }
}

function init()
  self.kind = config.getParameter("sandboxLockerKind", "weapons")
  self.refill = config.getParameter("refillWhenEmpty", true)
  self.size = world.containerSize(entity.id()) or 64
  self.checkTimer = 1
  if not storage.filled then
    startBuild()
  end
end

function update(dt)
  if self.job then
    stepBuild()
    return
  end
  self.checkTimer = self.checkTimer - dt
  if self.checkTimer <= 0 then
    self.checkTimer = 2
    if self.refill and storage.filled and isEmpty() then
      startBuild()
    end
  end
end

function isEmpty()
  local items = world.containerItems(entity.id())
  if not items then return false end
  for _, v in pairs(items) do
    if v then return false end
  end
  return true
end

-- ------------------------------------------------------------------ enumeration (chunked)

local EXTENSIONS = {
  weapons = { "activeitem" },
  uniques = { "activeitem", "thrownitem" },
  armor = { "head", "chest", "legs" },
  augments = { "augment" }
}

function startBuild()
  local files = {}
  for _, ext in ipairs(EXTENSIONS[self.kind] or {}) do
    local ok, list = pcall(root.assetsByExtension, ext)
    if ok and list then
      for _, path in ipairs(list) do
        table.insert(files, { path = path, ext = ext })
      end
    end
  end
  table.sort(files, function(a, b) return a.path < b.path end)
  self.job = { files = files, index = 1, entries = {} }
end

function stepBuild()
  local job = self.job
  local last = math.min(#job.files, job.index + FILES_PER_TICK - 1)
  for i = job.index, last do
    local f = job.files[i]
    local ok, cfg = pcall(root.assetJson, f.path)
    if ok and type(cfg) == "table" and cfg.itemName then
      table.insert(job.entries, makeEntry(f, cfg))
    end
  end
  job.index = last + 1
  if job.index > #job.files then
    local items = selectItems(job.entries)
    if #items == 0 then items = fallbackItems() end
    fill(items)
    self.job = nil
    storage.filled = true
  end
end

local function hasTag(cfg, tag)
  for _, t in ipairs(cfg.itemTags or {}) do
    if type(t) == "string" and t:lower() == tag then return true end
  end
  return false
end

function makeEntry(f, cfg)
  local dir = f.path:match("^(.*)/[^/]*$") or ""
  return {
    name = cfg.itemName,
    ext = f.ext,
    path = f.path,
    dir = dir,
    category = type(cfg.category) == "string" and cfg.category or f.ext,
    rarity = RARITY_ORDER[tostring(cfg.rarity or "common"):lower()] or 1,
    level = tonumber(cfg.level),
    builder = cfg.builder ~= nil,
    weapon = hasTag(cfg, "weapon") or cfg.primaryAbility ~= nil or cfg.primaryAbilityType ~= nil,
    shield = tostring(cfg.category):lower() == "shield" or hasTag(cfg, "shield"),
    npc = f.path:find("/npc/", 1, true) ~= nil or cfg.itemName:sub(1, 3) == "npc",
    leveled = cfg.leveledStatusEffects ~= nil,
    tags = cfg.itemTags or {},
    maxStack = tonumber(cfg.maxStack) or 1
  }
end

local function item(name, level, count)
  local params = jobject()
  if level then params.level = level end
  return { name = name, count = count or 1, parameters = params }
end

local function byRarityThenName(a, b)
  if a.rarity ~= b.rarity then return a.rarity < b.rarity end
  return a.name < b.name
end

function selectItems(entries)
  local out = {}
  local cap = self.size

  if self.kind == "weapons" then
    -- generated (builder) weapons: per category lowest rarity @3, highest @6, middle @4
    local cats, catNames = {}, {}
    for _, e in ipairs(entries) do
      if e.weapon and e.builder and not e.npc and not e.shield and e.category ~= "uniqueWeapon" then
        if not cats[e.category] then cats[e.category] = {}; table.insert(catNames, e.category) end
        table.insert(cats[e.category], e)
      end
    end
    table.sort(catNames)
    for pass = 1, 3 do
      for _, c in ipairs(catNames) do
        local list = cats[c]
        table.sort(list, byRarityThenName)
        local pick
        if pass == 1 then pick = list[1] and { list[1], 3 }
        elseif pass == 2 and #list > 1 then pick = { list[#list], 6 }
        elseif pass == 3 and #list > 2 then pick = { list[math.ceil(#list / 2)], 4 } end
        if pick and #out < cap then table.insert(out, item(pick[1].name, pick[2])) end
      end
    end

  elseif self.kind == "uniques" then
    local shields, thrown, uniques = {}, {}, {}
    for _, e in ipairs(entries) do
      if not e.npc then
        if e.shield then table.insert(shields, e)
        elseif e.ext == "thrownitem" then table.insert(thrown, e)
        elseif e.weapon and (not e.builder or e.category == "uniqueWeapon") then table.insert(uniques, e) end
      end
    end
    for _, l in ipairs({ shields, thrown, uniques }) do table.sort(l, byRarityThenName) end
    for i = #uniques, 1, -1 do if #out < cap - 6 - math.min(#shields, 8) then table.insert(out, item(uniques[i].name, 6)) end end
    for i = #shields, 1, -1 do if #out < cap - 4 then table.insert(out, item(shields[i].name, 6)) end end
    for _, e in ipairs(thrown) do
      if #out < cap and (e.name:find("bomb") or e.name:find("grenade") or e.name:find("javelin") or e.name:find("shuriken")) then
        table.insert(out, item(e.name, nil, math.min(e.maxStack, 50)))
      end
    end

  elseif self.kind == "armor" then
    -- complete combat sets (head+chest+legs in one directory), several per level and class
    local dirs = {}
    for _, e in ipairs(entries) do
      if e.leveled then
        dirs[e.dir] = dirs[e.dir] or { dir = e.dir, parts = {} }
        dirs[e.dir].parts[e.ext] = e
      end
    end
    local byLevel, levels = {}, {}
    for _, d in pairs(dirs) do
      if d.parts.head and d.parts.chest and d.parts.legs then
        local lvl = math.floor(d.parts.chest.level or 1)
        if not byLevel[lvl] then byLevel[lvl] = {}; table.insert(levels, lvl) end
        table.insert(byLevel[lvl], d)
      end
    end
    table.sort(levels)
    local function classOf(dir)
      for _, c in ipairs({ "accelerator", "manipulator", "separator" }) do
        if dir:lower():find(c) then return c end
      end
      return "none"
    end
    for _, lvl in ipairs(levels) do
      local list = byLevel[lvl]
      table.sort(list, function(a, b) return a.dir < b.dir end)
      local seen = {}
      for _, d in ipairs(list) do
        local c = classOf(d.dir)
        if not seen[c] and #out + 3 <= cap then
          seen[c] = true
          for _, part in ipairs({ "head", "chest", "legs" }) do
            table.insert(out, item(d.parts[part].name, lvl))
          end
        end
      end
    end

  elseif self.kind == "augments" then
    local list = {}
    for _, e in ipairs(entries) do
      local c = e.category:lower()
      if c == "eppaugment" or c == "petcollar" then table.insert(list, e) end
    end
    table.sort(list, function(a, b)
      if a.category ~= b.category then return a.category < b.category end
      return a.name < b.name
    end)
    for _, e in ipairs(list) do
      if #out < cap - 3 then table.insert(out, item(e.name)) end
    end
    for _, h in ipairs({ { "bandage", 50 }, { "salve", 20 }, { "nanowrap", 20 } }) do
      table.insert(out, item(h[1], nil, h[2]))
    end
  end
  return out
end

function fallbackItems()
  local out = {}
  for _, f in ipairs(FALLBACK[self.kind] or {}) do
    table.insert(out, item(f[1], f[2], f[3]))
  end
  return out
end

function fill(items)
  local added = 0
  for _, it in ipairs(items) do
    -- unknown item names (fallback list vs. mods) are skipped instead of erroring
    local ok, leftover = pcall(world.containerAddItems, entity.id(), it)
    if ok and not leftover then added = added + 1 end
  end
  sb.logInfo("[sandbox] armory locker '%s' filled with %s/%s items", self.kind, added, #items)
end
