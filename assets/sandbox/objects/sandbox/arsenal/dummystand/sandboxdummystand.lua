-- Training dummy stand of the arsenal sandbox (server side).
--
-- Spawns one dummy on top of itself and keeps it there (respawns it when it is gone), owns
-- the damage statistics of that dummy and shows them on its LED board:
--   D = DPS over the last dpsWindow seconds (5)     L = last hit     P = peak DPS
-- Interact = reset this dummy's statistics.
--
-- Object parameters (set per stand by gen_sandbox_arsenal.py):
--   dummyId, dummyLabel, dummyGroup
--   dummyKind      "creature" (monster sandboxdummy) | "npc" (npc sandboxdummynpc)
--   dummyBoss, dummyFragile, dummyWeakness   see /scripts/sandbox/arsenal/dummycore.lua
--   boardOffset    {x, y} tiles: moves the LED board (neighbouring boards are staggered)
--
-- Statistics are published as the world property "sandboxArsenal.dummy.<dummyId>" (readable on
-- clients with world.getProperty; the range console pane lists them):
--   { id, label, group, kind, boss, fragile, weakness, standId, entityId, alive,
--     last, lastInfo, total, hits, kills, dps, peak, window }
--
-- Messages / script calls:
--   sandboxDummyReset()            entity message (panes) -> stats
--   sandboxDummyStats()            entity message -> stats
--   sandboxDummyHit(info)          called by the dummy for every hit (see dummycore.lua)
--   sandboxDummyDied(info)         called by the dummy when it dies

local CHARS = 6
local GLYPH = { ["."] = "dot", ["-"] = "dash", [" "] = "blank", k = "k" }

function init()
  self.id = tostring(config.getParameter("dummyId", "dummy"))
  self.label = tostring(config.getParameter("dummyLabel", "Dummy"))
  self.group = config.getParameter("dummyGroup")
  self.kind = config.getParameter("dummyKind", "creature")
  self.boss = config.getParameter("dummyBoss", false) == true
  self.fragile = config.getParameter("dummyFragile", false) == true
  self.weakness = config.getParameter("dummyWeakness")
  self.window = config.getParameter("dpsWindow", 5.0)
  self.respawnTime = config.getParameter("respawnTime", 1.5)
  self.key = "sandboxArsenal.dummy." .. self.id

  self.dummy = nil
  self.respawn = 0.3
  self.board = {}
  self.signature = nil
  resetStats()

  message.setHandler("sandboxDummyReset", function() resetStats() publish(true) return stats() end)
  message.setHandler("sandboxDummyStats", function() return stats() end)
  object.setInteractive(true)

  -- stagger the boards of neighbouring stands (object parameter boardOffset, tiles)
  local offset = config.getParameter("boardOffset", { 0, 0 })
  animator.resetTransformationGroup("board")
  animator.translateTransformationGroup("board", offset)

  pcall(world.setProperty, "sandboxArsenal", true)
  adopt()
  publish(true)
end

function onInteraction(args)
  resetStats()
  publish(true)
  return nil
end

-- ------------------------------------------------------------------ statistics

function resetStats()
  self.stats = { last = 0, lastInfo = "", total = 0, hits = 0, kills = 0, dps = 0, peak = 0 }
  self.events = {}
  self.streakStart = nil
end

local function now()
  return world.time()
end

function sandboxDummyHit(info)
  if type(info) ~= "table" then return end
  local dmg = tonumber(info.damage) or 0
  if dmg <= 0 then return end
  local s = self.stats
  local t = now()
  s.last = dmg
  s.total = s.total + dmg
  s.hits = s.hits + 1
  if info.killed and self.fragile then s.kills = s.kills + 1 end
  local parts = {}
  if info.re then
    parts[#parts + 1] = tostring(info.kind or "?")
    if info.element then parts[#parts + 1] = tostring(info.element) end
    if info.dot then parts[#parts + 1] = "dot" elseif info.noProc then parts[#parts + 1] = "proc" end
    if info.tag then parts[#parts + 1] = tostring(info.tag) end
    if tonumber(info.multiplier) and math.abs(info.multiplier - 1) > 0.001 then
      parts[#parts + 1] = string.format("target x%.2f", info.multiplier)
    end
  else
    parts[#parts + 1] = tostring(info.damageKind or "legacy")
  end
  s.lastInfo = table.concat(parts, ", ")
  if not self.streakStart then self.streakStart = t end
  self.events[#self.events + 1] = { t, dmg }
  refreshDps()
end

function sandboxDummyDied(info)
  self.dummy = nil
  self.respawn = self.respawnTime
end

function refreshDps()
  local t = now()
  local events, window = self.events, self.window
  local first = 1
  while events[first] and events[first][1] <= t - window do first = first + 1 end
  if first > 1 then
    local kept = {}
    for i = first, #events do kept[#kept + 1] = events[i] end
    self.events = kept
    events = kept
  end
  local s = self.stats
  if #events == 0 then
    s.dps = 0
    self.streakStart = nil
    return
  end
  local sum = 0
  for _, e in ipairs(events) do sum = sum + e[2] end
  local elapsed = math.max(1.0, math.min(window, t - (self.streakStart or t)))
  s.dps = sum / elapsed
  if s.dps > s.peak then s.peak = s.dps end
end

function stats()
  local s = self.stats
  return {
    id = self.id, label = self.label, group = self.group, kind = self.kind, boss = self.boss,
    fragile = self.fragile, weakness = self.weakness, standId = entity.id(), entityId = self.dummy,
    alive = self.dummy ~= nil, window = self.window,
    last = s.last, lastInfo = s.lastInfo, total = s.total, hits = s.hits, kills = s.kills,
    dps = s.dps, peak = s.peak
  }
end

-- ------------------------------------------------------------------ LED board + world property

-- number -> exactly CHARS characters, right aligned
function formatNumber(v)
  local text
  if v <= 0 then
    text = "-"
  elseif v < 9999.95 then
    text = string.format("%.1f", v)
  elseif v < 999999.5 then
    text = string.format("%.0f", v)
  else
    text = string.format("%.0fk", v / 1000)
  end
  if #text > CHARS then text = text:sub(1, CHARS) end
  return string.rep(" ", CHARS - #text) .. text
end

local function setLine(line, text)
  for i = 1, CHARS do
    local ch = text:sub(i, i)
    local glyph = GLYPH[ch] or ch
    local tag = "l" .. line .. "c" .. i
    if self.board[tag] ~= glyph then
      self.board[tag] = glyph
      animator.setGlobalTag(tag, glyph)
    end
  end
end

function publish(force)
  local s = self.stats
  local signature = string.format("%.1f|%.1f|%.1f|%.1f|%d|%d|%s", s.dps, s.last, s.peak, s.total, s.hits, s.kills,
    tostring(self.dummy))
  if not force and signature == self.signature then return end
  self.signature = signature
  setLine(1, formatNumber(s.dps))
  setLine(2, formatNumber(s.last))
  setLine(3, formatNumber(s.peak))
  pcall(world.setProperty, self.key, stats())
end

-- ------------------------------------------------------------------ the dummy

local function dummyConfig()
  return {
    standId = entity.id(), id = self.id, label = self.label,
    boss = self.boss, fragile = self.fragile, weakness = self.weakness
  }
end

local function spawnPosition()
  local p = object.position()
  -- monster: collision poly bottom at -1.2; humanoid: -2.5 (the stand sits on the floor row)
  return { p[1] + 0.5, p[2] + (self.kind == "npc" and 2.5 or 1.25) }
end

-- find a dummy of ours that is already standing here (script reload, world reload)
function adopt()
  local p = object.position()
  local found = world.entityQuery({ p[1] - 2, p[2] - 1 }, { p[1] + 3, p[2] + 6 }, {
    includedTypes = { "monster", "npc" }, boundMode = "Position"
  }) or {}
  for _, id in ipairs(found) do
    local ok, did = pcall(world.callScriptedEntity, id, "sandboxDummyId")
    if ok and did == self.id then
      if self.dummy then
        -- a duplicate: remove it quietly
        pcall(world.callScriptedEntity, id, "status.setResource", "health", 0)
      else
        self.dummy = id
        pcall(world.callScriptedEntity, id, "sandboxDummyAdopt", entity.id())
      end
    end
  end
end

function spawnDummy()
  local pos = spawnPosition()
  local ok, id = pcall(function()
    if self.kind == "npc" then
      return world.spawnNpc(pos, config.getParameter("npcSpecies", "human"), "sandboxdummynpc", 1, 1,
        { scriptConfig = { sandboxDummy = dummyConfig() } })
    end
    return world.spawnMonster("sandboxdummy", pos, { level = 1, aggressive = false, sandboxDummy = dummyConfig() })
  end)
  if ok and id then
    self.dummy = id
  else
    if not self.spawnErrorLogged then
      self.spawnErrorLogged = true
      sb.logWarn("[sandbox] dummy stand '%s' could not spawn its dummy: %s", self.id, tostring(id))
    end
    self.respawn = 5
  end
end

function update(dt)
  if self.dummy and not world.entityExists(self.dummy) then
    self.dummy = nil
    self.respawn = math.max(self.respawn, self.fragile and self.respawnTime or 0.5)
  end
  if not self.dummy then
    self.respawn = self.respawn - dt
    if self.respawn <= 0 then
      adopt()
      if not self.dummy then spawnDummy() end
      self.respawn = self.respawnTime
    end
  end
  refreshDps()
  publish(false)
end
