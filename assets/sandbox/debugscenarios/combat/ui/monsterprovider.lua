-- Enemy provider for browser.lua: every monster type (.monstertype, bosses included) and every
-- NPC type (.npctype) with a species picker. Spawning is server side: the pane messages its
-- source object (sandboxenemymachine), which spawns inside the arena (room 2).
--
-- providerConfig:
--   layoutFile : generated layout json (spawn spot names)
--   defaultLevel
--   bossNotes  : { monsterType : "note shown in the details" }
--   genericBossNote

provider = {}

local cfg, api
local species, palettes, partsByCategory
local arena = {status = nil, pollTimer = 0, frozen = false}

local TEAMS = {"default", "enemy", "friendly", "passive", "ghostly", "pvp", "indiscriminate", "assistant", "environment"}

local rng
local function randomSeed()
  if not rng then rng = sb.makeRandomSource() end
  return rng:randu32() % 2147483646 + 1
end
local function lower(s) return string.lower(tostring(s or "")) end
local function fmt(n)
  if type(n) ~= "number" then return tostring(n) end
  if math.abs(n - math.floor(n)) < 0.005 then return string.format("%d", math.floor(n)) end
  return string.format("%.2f", n)
end
local function source() return pane.sourceEntity() end

function provider.init(providerConfig, browserApi)
  cfg = providerConfig or {}
  api = browserApi
  partsByCategory = {}
  local ok, layout = pcall(root.assetJson, cfg.layoutFile or "/dungeons/sandbox/combat/sandbox_combat_layout.json")
  local names = {}
  if ok and layout and layout.spawnSpots then
    for k in pairs(layout.spawnSpots) do table.insert(names, k) end
  end
  table.sort(names, function(a, b)
    if a == "center" then return true elseif b == "center" then return false end
    return a < b
  end)
  table.insert(names, "random")
  cfg.spots = names
end

-- ------------------------------------------------------------------ index

function provider.sources()
  local out = {}
  for _, spec in ipairs({{"monstertype", "monster"}, {"npctype", "npc"}, {"monsterpart", "part"}}) do
    local ok, list = pcall(root.assetsByExtension, spec[1])
    if ok and list then
      for _, path in ipairs(list) do table.insert(out, {path = path, kind = spec[2]}) end
    end
  end
  return out
end

function provider.indexOne(unit)
  local c = root.assetJson(unit.path)
  if type(c) ~= "table" then return nil end
  if unit.kind == "part" then
    -- collected for the part pickers of generated monsters, not listed
    if c.category and c.type and c.name then
      partsByCategory[c.category] = partsByCategory[c.category] or {}
      local byType = partsByCategory[c.category]
      byType[c.type] = byType[c.type] or {}
      table.insert(byType[c.type], c.name)
    end
    return nil
  end
  if type(c.type) ~= "string" then return nil end
  if unit.kind == "npc" then
    return {
      kind = "npc", id = c.type, path = unit.path,
      title = "^#9fd3ff;NPC:^reset; " .. c.type,
      sub = "npc | " .. unit.path,
      category = "npc",
      search = "npc " .. unit.path
    }
  end
  local bp = type(c.baseParameters) == "table" and c.baseParameters or {}
  local folder = unit.path:match("^/monsters/([^/]+)/") or "monster"
  local isBoss = unit.path:find("/boss", 1, true) ~= nil or lower(c.type):find("boss", 1, true) ~= nil
  local generated = type(c.parts) == "table" and #c.parts > 0
  local title = tostring(c.shortdescription or bp.shortdescription or c.type)
  return {
    kind = "monster", id = c.type, path = unit.path,
    title = (isBoss and "^#ff7070;" or "") .. title .. "^reset;",
    sub = c.type .. " | " .. folder .. (generated and " | generated" or ""),
    category = isBoss and "boss" or folder,
    boss = isBoss, generated = generated,
    categories = c.categories, partTypes = c.parts,
    search = folder .. (isBoss and " boss" or "") .. (generated and " generated" or "") .. " " .. unit.path
  }
end

function provider.filters()
  return {
    {label = "Monsters + NPCs", test = function() return true end},
    {label = "Monsters", test = function(e) return e.kind == "monster" end},
    {label = "Bosses", test = function(e) return e.boss end},
    {label = "Generated (part-based)", test = function(e) return e.generated end},
    {label = "NPCs", test = function(e) return e.kind == "npc" end}
  }
end

-- ------------------------------------------------------------------ lazily built lists

local function speciesList()
  if not species then
    species = {}
    local ok, list = pcall(root.assetsByExtension, "species")
    for _, path in ipairs(ok and list or {}) do
      local ok2, c = pcall(root.assetJson, path)
      if ok2 and type(c) == "table" and c.kind then table.insert(species, c.kind) end
    end
    table.sort(species)
    if #species == 0 then species = {"human"} end
  end
  return species
end

local function paletteList()
  if not palettes then
    palettes = {names = {"default"}, swaps = {}}
    local ok, list = pcall(root.assetsByExtension, "monstercolors")
    for _, path in ipairs(ok and list or {}) do
      local ok2, c = pcall(root.assetJson, path)
      if ok2 and type(c) == "table" and c.name then
        table.insert(palettes.names, c.name)
        palettes.swaps[c.name] = c.swaps or {}
      end
    end
    table.sort(palettes.names, function(a, b)
      if a == "default" then return true elseif b == "default" then return false end
      return a < b
    end)
  end
  return palettes
end

local function partOptions(e)
  -- only safe when the type has exactly one category (the engine picks the category from the seed)
  if not e.generated or type(e.categories) ~= "table" or #e.categories ~= 1 then return nil end
  local byType = partsByCategory[e.categories[1]]
  if not byType then return nil end
  local out = {}
  for _, pt in ipairs(e.partTypes) do
    local names = byType[pt]
    if names and #names > 0 then
      table.sort(names)
      local values = {"random"}
      for _, n in ipairs(names) do table.insert(values, n) end
      table.insert(out, {partType = pt, values = values})
    end
  end
  return out
end

-- ------------------------------------------------------------------ state / options

function provider.newState(e)
  local st = {
    level = cfg.defaultLevel or 6,
    seed = randomSeed(),
    seedHistory = {},
    team = "default",
    count = 1,
    spot = "center",
    aggressive = true
  }
  if e.kind == "npc" then
    st.species = speciesList()[1]
    for _, s in ipairs(speciesList()) do if s == "human" then st.species = s end end
  else
    st.palette = "default"
    st.colorIndex = -1
    st.parts = {}
  end
  return st
end

function provider.options(e, st)
  local o = {}
  if e.kind == "npc" then
    table.insert(o, {id = "species", label = "Species", kind = "enum", values = speciesList()})
  end
  table.insert(o, {id = "level", label = "Level", kind = "int", min = 1, max = 20})
  table.insert(o, {id = "seed", label = "Seed (re-roll)", kind = "custom", display = tostring(st.seed),
    change = function(s, dir)
      if dir > 0 then
        table.insert(s.seedHistory, s.seed)
        s.seed = randomSeed()
      elseif #s.seedHistory > 0 then
        s.seed = table.remove(s.seedHistory)
      end
    end})
  if e.kind == "monster" then
    table.insert(o, {id = "aggressive", label = "Aggressive", kind = "bool"})
  end
  table.insert(o, {id = "team", label = "Damage team", kind = "enum", values = TEAMS})
  table.insert(o, {id = "count", label = "Count", kind = "int", min = 1, max = 30})
  table.insert(o, {id = "spot", label = "Spawn spot", kind = "enum", values = cfg.spots})
  if e.kind == "monster" then
    local pal = paletteList()
    table.insert(o, {id = "palette", label = "Color palette", kind = "enum", values = pal.names,
      onChanged = function(s) s.colorIndex = -1 end})
    local swaps = st.palette ~= "default" and pal.swaps[st.palette] or nil
    if swaps and #swaps > 0 then
      table.insert(o, {id = "colorIndex", label = "Palette entry", kind = "int", min = -1, max = #swaps - 1,
        display = st.colorIndex < 0 and "by seed" or tostring(st.colorIndex)})
    end
    for _, po in ipairs(partOptions(e) or {}) do
      st.parts[po.partType] = st.parts[po.partType] or "random"
      table.insert(o, {id = "part:" .. po.partType, label = "Part: " .. po.partType, kind = "custom",
        display = st.parts[po.partType],
        change = function(s, dir)
          local cur = 1
          for i, v in ipairs(po.values) do if v == s.parts[po.partType] then cur = i end end
          s.parts[po.partType] = po.values[(cur - 1 + dir) % #po.values + 1]
        end})
    end
  end
  return o
end

-- unique parameters shared by portrait, details and spawn
local function buildParameters(e, st, raw)
  local p = jobject()
  if e.kind == "monster" then
    p.aggressive = st.aggressive
    if st.palette and st.palette ~= "default" then
      p.colors = st.palette
      local swaps = paletteList().swaps[st.palette]
      if st.colorIndex >= 0 and swaps and swaps[st.colorIndex + 1] then
        p.colorSwap = swaps[st.colorIndex + 1]
      end
    end
    local sel = jobject()
    local any = false
    for pt, name in pairs(st.parts or {}) do
      if name ~= "random" then sel[pt] = name; any = true end
    end
    if any then p.selectedParts = sel end
  end
  if st.team ~= "default" then p.damageTeamType = st.team end
  if raw then
    for k, v in pairs(raw) do p[k] = v end
  end
  return p
end

-- ------------------------------------------------------------------ describe

local function statBase(settings, stat)
  if type(settings) ~= "table" or type(settings.stats) ~= "table" then return nil end
  local s = settings.stats[stat]
  return type(s) == "table" and tonumber(s.baseValue) or nil
end

local function describeMonster(e, st, raw)
  local p = buildParameters(e, st, raw)
  local lines = {}
  local ok, params = pcall(root.monsterParameters, e.id, st.seed)
  if not ok or type(params) ~= "table" then
    params = {}
    table.insert(lines, "^red;monsterParameters failed: " .. tostring(params))
  end
  params = sb.jsonMerge(params, p)
  local level = st.level
  local function eval(fn, default)
    local ok2, v = pcall(root.evalFunction, fn or default, level)
    return ok2 and v or 1
  end
  local hp = statBase(params.statusSettings, "maxHealth")
  if hp then
    local mult = (tonumber(params.healthMultiplier) or 1) * eval(params.healthLevelFunction, "monsterLevelHealthMultiplier")
    table.insert(lines, string.format("^#ffd75f;Health^reset; %s  (base %s x %s)", fmt(hp * mult), fmt(hp), fmt(mult)))
  end
  local power = (tonumber(params.touchDamageMultiplier) or 1) * eval(params.powerLevelFunction, "monsterLevelPowerMultiplier")
  if type(params.touchDamage) == "table" and tonumber(params.touchDamage.damage) then
    table.insert(lines, string.format("^#ffd75f;Touch damage^reset; %s  (base %s x %s)",
      fmt(params.touchDamage.damage * power), fmt(params.touchDamage.damage), fmt(power)))
  else
    table.insert(lines, string.format("power multiplier at level %s: %s", fmt(level), fmt(power)))
  end
  table.insert(lines, string.format("level %s | seed %s | scale %s | team %s", fmt(level), tostring(st.seed),
    fmt(params.scale), tostring(params.damageTeamType or "enemy")))
  if params.behavior then table.insert(lines, "behavior: " .. tostring(params.behavior)) end
  if type(params.scripts) == "table" then table.insert(lines, "scripts: " .. table.concat(params.scripts, ", ")) end
  if type(params.baseSkills) == "table" or type(params.specialSkills) == "table" then
    table.insert(lines, string.format("skills: base [%s] special [%s] (%s chosen by seed)",
      table.concat(params.baseSkills or {}, ", "), table.concat(params.specialSkills or {}, ", "), tostring(params.skillCount or 2)))
  end
  local ms = params.movementSettings
  if type(ms) == "table" then
    table.insert(lines, string.format("movement: walk %s run %s fly %s gravity %s collision %s",
      fmt(ms.walkSpeed), fmt(ms.runSpeed), fmt(ms.flySpeed), tostring(ms.gravityEnabled), tostring(ms.collisionEnabled)))
  end
  if params.capturable ~= nil then table.insert(lines, "capturable: " .. tostring(params.capturable)) end
  local okc, mc = pcall(root.monsterConfig, e.id)
  if okc and type(mc) == "table" and mc.dropPools then
    table.insert(lines, "drop pools: " .. api.json(mc.dropPools))
  end
  if e.boss then
    table.insert(lines, "^#ff9090;" .. tostring((cfg.bossNotes or {})[e.id] or cfg.genericBossNote or ""))
  end
  if e.generated and type(e.categories) == "table" and #e.categories ~= 1 then
    table.insert(lines, "^#aaaaaa;part pickers hidden: this type has several part categories (picked by seed)")
  end
  table.insert(lines, "file: " .. e.path)
  table.insert(lines, "^#888888;-- spawn parameters --")
  table.insert(lines, api.json(p))

  -- seed-aware portrait (engine extension: third argument); falls back to seed 0 portraits
  local okp, drawables = pcall(root.monsterPortrait, e.id, p, st.seed)
  if not okp then
    table.insert(lines, "^red;portrait failed: " .. tostring(drawables))
    drawables = nil
  end
  return {
    title = tostring(params.shortdescription or e.title),
    sub = e.id .. (e.boss and "\n^#ff7070;boss" or ""),
    drawables = drawables,
    lines = lines
  }
end

local function describeNpc(e, st, raw)
  local p = buildParameters(e, st, raw)
  local lines = {}
  local ok, nc = pcall(root.npcConfig, e.id)
  if ok and type(nc) == "table" then
    local hp = statBase(nc.statusControllerSettings, "maxHealth")
    if hp then table.insert(lines, string.format("^#ffd75f;Base health^reset; %s (before level scaling)", fmt(hp))) end
    local sc = type(nc.scriptConfig) == "table" and nc.scriptConfig or {}
    table.insert(lines, string.format("team %s | behavior %s", tostring(p.damageTeamType or nc.damageTeamType or "enemy"),
      tostring(sc.behavior)))
    if type(nc.scripts) == "table" then table.insert(lines, "scripts: " .. table.concat(nc.scripts, ", ")) end
    if nc.items then table.insert(lines, "items: " .. api.json(nc.items)) end
    if nc.dropPools then table.insert(lines, "drop pools: " .. api.json(nc.dropPools)) end
  else
    table.insert(lines, "^red;npcConfig failed: " .. tostring(nc))
  end
  table.insert(lines, "file: " .. e.path)
  table.insert(lines, "^#888888;-- spawn parameters --")
  table.insert(lines, api.json(p))
  local okp, drawables = pcall(root.npcPortrait, "full", st.species, e.id, st.level, st.seed, p)
  if not okp then
    table.insert(lines, "^red;portrait failed (abstract base type?): " .. tostring(drawables))
    drawables = nil
  end
  return {title = e.id, sub = "NPC, species " .. tostring(st.species), drawables = drawables, lines = lines}
end

function provider.describe(e, st, raw)
  if e.kind == "npc" then return describeNpc(e, st, raw) end
  return describeMonster(e, st, raw)
end

-- ------------------------------------------------------------------ spawn / arena

function provider.spawn(e, st, raw)
  local spec = {
    kind = e.kind, type = e.id, species = st.species,
    level = st.level, seed = st.seed, count = st.count, spot = st.spot,
    parameters = buildParameters(e, st, raw)
  }
  api.track(world.sendEntityMessage(source(), "sandboxSpawn", spec), function(result, err)
    if not result then
      api.message("^red;spawn failed: " .. tostring(err))
    elseif #(result.errors or {}) > 0 then
      api.message(string.format("^orange;spawned %d, %d failed: %s", result.spawned or 0, #result.errors, tostring(result.errors[1])))
    else
      api.message(string.format("spawned %d x %s", result.spawned or 0, e.id))
    end
  end)
  return "spawning..."
end

provider.actions = {
  {label = "Clear", run = function()
    world.sendEntityMessage(source(), "sandboxClearArena")
    return "arena cleared"
  end},
  {label = "Kill all", run = function()
    world.sendEntityMessage(source(), "sandboxKillAll")
    return "killed everything in the arena"
  end},
  {label = "Freeze", run = function()
    arena.frozen = not arena.frozen
    world.sendEntityMessage(source(), "sandboxSetFrozen", arena.frozen)
    widget.setText("action3", arena.frozen and "Unfreeze" or "Freeze")
    return arena.frozen and "arena frozen (paralysis)" or "arena unfrozen"
  end}
}

function provider.update(dt)
  arena.pollTimer = arena.pollTimer - dt
  if arena.pollTimer <= 0 and not arena.pending then
    arena.pollTimer = 0.5
    arena.pending = true
    api.track(world.sendEntityMessage(source(), "sandboxArenaStatus"), function(result)
      arena.pending = false
      if result then
        arena.status = result
        if result.frozen ~= arena.frozen then
          arena.frozen = result.frozen
          widget.setText("action3", arena.frozen and "Unfreeze" or "Freeze")
        end
      end
    end)
  end
end

function provider.status()
  local s = arena.status
  if not s then return "arena: ..." end
  return string.format("arena: %d monsters, %d NPCs, %d drops%s", s.monsters or 0, s.npcs or 0, s.drops or 0,
    s.frozen and "  ^#7fd0ff;[FROZEN]" or "")
end
