-- Sandbox enemy machine (server side): arena spawner and arena controls.
-- All arena geometry comes from the generated layout file (see
-- /dungeons/sandbox/combat/gen_sandbox_combat.py), relative to this object's tile position.
--
-- Messages (from the browser pane via world.sendEntityMessage(pane.sourceEntity(), ...)):
--   sandboxSpawn(spec)        -> {spawned = n, errors = {...}, ids = {...}}
--      spec = {kind = "monster"|"npc", type, species, level, seed, parameters, count, spot}
--   sandboxArenaStatus()      -> {monsters, npcs, drops, frozen}
--   sandboxClearArena()       -> kills everything in the arena without leaving drops behind
--   sandboxKillAll()          -> kills everything in the arena (drops stay)
--   sandboxSetFrozen(bool)    -> keeps every mob in the arena paralysed while on
--   sandboxArenaInfo()        -> {arenaRect, spots}

function init()
  local layoutFile = config.getParameter("layoutFile", "/dungeons/sandbox/combat/sandbox_combat_layout.json")
  local layout = root.assetJson(layoutFile).relativeToEnemyMachine
  local p = object.position()
  local function abs(v) return {p[1] + v[1], p[2] + v[2]} end
  local function absRect(r) return {p[1] + r[1], p[2] + r[2], p[1] + r[3], p[2] + r[4]} end

  self.arena = absRect(layout.arenaRect)
  self.vestibule = absRect(layout.vestibuleRect)
  self.spots = {}
  self.spotNames = {}
  for name, v in pairs(layout.spawnSpots) do
    self.spots[name] = abs(v)
    table.insert(self.spotNames, name)
  end
  table.sort(self.spotNames)

  -- respawn inside the armory instead of being sent to a (possibly nonexistent) ship
  world.setPlayerStart(abs(layout.playerSpawn), true)

  storage.frozen = storage.frozen or false
  self.freezeTimer = 0
  self.sweepTimer = 0

  message.setHandler("sandboxSpawn", function(_, _, spec) return spawn(spec or {}) end)
  message.setHandler("sandboxArenaStatus", function() return status() end)
  message.setHandler("sandboxArenaInfo", function()
    return {arenaRect = self.arena, spots = self.spots, spotNames = self.spotNames}
  end)
  message.setHandler("sandboxKillAll", function() return killAll(false) end)
  message.setHandler("sandboxClearArena", function() return killAll(true) end)
  message.setHandler("sandboxSetFrozen", function(_, _, frozen)
    storage.frozen = frozen and true or false
    self.freezeTimer = 0
    return storage.frozen
  end)
  object.setInteractive(true)
end

function update(dt)
  if storage.frozen then
    self.freezeTimer = self.freezeTimer - dt
    if self.freezeTimer <= 0 then
      self.freezeTimer = 0.5
      for _, id in ipairs(mobs()) do
        -- short duration, refreshed while frozen: unfreezing just lets it run out
        pcall(world.callScriptedEntity, id, "status.addEphemeralEffect", "paralysis", 1.5)
      end
    end
  end
  if self.sweepTimer > 0 then
    self.sweepTimer = self.sweepTimer - dt
    sweep()
  end
end

-- ------------------------------------------------------------------ queries

local function inRects(fn, types)
  local result, seen = {}, {}
  for _, r in ipairs({self.arena, self.vestibule}) do
    for _, id in ipairs(fn({r[1], r[2]}, {r[3], r[4]}, types)) do
      if not seen[id] then
        seen[id] = true
        table.insert(result, id)
      end
    end
  end
  return result
end

function mobs()
  return inRects(world.entityQuery, {includedTypes = {"monster", "npc"}, boundMode = "Position"})
end

function status()
  local monsters = inRects(world.entityQuery, {includedTypes = {"monster"}, boundMode = "Position"})
  local npcs = inRects(world.entityQuery, {includedTypes = {"npc"}, boundMode = "Position"})
  local drops = inRects(world.itemDropQuery, {boundMode = "Position"})
  return {monsters = #monsters, npcs = #npcs, drops = #drops, frozen = storage.frozen}
end

function killAll(clear)
  local n = 0
  for _, id in ipairs(mobs()) do
    if world.isNpc(id) then
      pcall(world.callScriptedEntity, id, "npc.setDropPools", jarray())
      pcall(world.callScriptedEntity, id, "npc.setPersistent", false)
    end
    pcall(world.callScriptedEntity, id, "status.removeEphemeralEffect", "invulnerable")
    local ok = pcall(world.callScriptedEntity, id, "status.setResource", "health", 0)
    if ok then n = n + 1 end
  end
  if clear then
    for _, id in ipairs(inRects(world.entityQuery, {includedTypes = {"projectile"}, boundMode = "Position"})) do
      pcall(world.callScriptedEntity, id, "projectile.die")
    end
    -- loot and death drops appear a little later: keep sweeping for a few seconds
    self.sweepTimer = 4
    sweep()
  end
  return n
end

function sweep()
  for _, id in ipairs(inRects(world.itemDropQuery, {boundMode = "Position"})) do
    pcall(world.takeItemDrop, id)
  end
end

-- ------------------------------------------------------------------ spawning

local function clampToArena(pos)
  local r = self.arena
  return {
    math.max(r[1] + 2, math.min(r[3] - 2, pos[1])),
    math.max(r[2] + 1, math.min(r[4] - 2, pos[2]))
  }
end

function spotPosition(spot, i, count)
  local base
  if spot == "random" or not self.spots[spot] then
    local r = self.arena
    base = {r[1] + 3 + math.random() * (r[3] - r[1] - 6), self.spots.center and self.spots.center[2] or (r[2] + 6)}
    return clampToArena(base)
  end
  base = self.spots[spot]
  local offset = (i - (count + 1) / 2) * 2.5
  return clampToArena({base[1] + offset, base[2]})
end

function spawn(spec)
  local count = math.max(1, math.min(50, math.floor(tonumber(spec.count) or 1)))
  local result = {spawned = 0, errors = {}, ids = {}}
  for i = 1, count do
    local pos = spotPosition(spec.spot or "center", i, count)
    -- fresh JSON object (an empty plain Lua table would convert to a JSON array)
    local p = jobject()
    for k, v in pairs(spec.parameters or {}) do p[k] = v end
    local ok, idOrErr = pcall(function()
      if spec.kind == "npc" then
        return world.spawnNpc(pos, spec.species, spec.type, spec.level or 1, spec.seed, p)
      else
        p.level = spec.level or p.level
        if spec.seed then p.seed = spec.seed end
        return world.spawnMonster(spec.type, pos, p)
      end
    end)
    if ok and idOrErr then
      result.spawned = result.spawned + 1
      table.insert(result.ids, idOrErr)
      if storage.frozen then
        pcall(world.callScriptedEntity, idOrErr, "status.addEphemeralEffect", "paralysis", 1.5)
      end
    else
      table.insert(result.errors, ok and "spawn returned nil (see log)" or tostring(idOrErr))
    end
  end
  return result
end
