--! tier: client
--! tags: tools
--! description: Ad hoc screenshot tool driven by params: world, position, zoom, entities to spawn, delay, hideUI
--! timeout: 7200

-- Usage (runner): sbtest client client/tools/shot --param world=arena --param zoom=2 ...
-- Params (all optional; strings are JSON-parsed when valid):
--   world      "arena" | "ship" | "instance:<name>" | "celestial:<x:y:z:planet[:sat]>" | full world spec table
--   spawnPoint {x, y}       where the player arrives (world spec spawnPoint)
--   timeOfDay  0..1          fraction of the day (0 = dawn), frozen
--   position   {x, y}        lock the camera here (world tiles); default: follow the player
--   offset     {dx, dy}      camera offset from the player (when no position)
--   playerPos  {x, y}        teleport the player here before shooting
--   zoom       number        camera zoom (pixels per world pixel, default 3)
--   spawn      list of {kind="monster"|"npc"|"item"|"projectile"|"object", type=..., species=..., position={x,y} | offset={dx,dy}, params={...}}
--   equip      item name or descriptor to hold
--   delay      ticks to wait after spawning before the first shot (default 60)
--   hideUI     true: world-only capture (no HUD, no in-world UI)
--   hideHud    true: hide HUD panes but keep in-world UI (nameplates etc.)
--   open       pane name to open first ("inventory", "crafting", "codex", ...)
--   count      number of screenshots (default 1; alias shots), interval = ticks between them (default 30)
--   name       base screenshot name (default "shot")

local P = (sbtest and sbtest.params) or {}

local function worldSpec(w)
  if type(w) == "table" then return w end
  if w == nil or w == "" or w == "arena" then return { type = "arena" } end
  if w == "ship" then return { type = "ship" } end
  if string.sub(w, 1, 1) == "{" and sb and sb.parseJson then return sb.parseJson(w) end
  local kind, rest = string.match(w, "^(%a+):(.+)$")
  if kind == "instance" then return { type = "instance", name = rest } end
  if kind == "planet" then
    local ptype, seed = string.match(rest, "^([^:]+):?(%d*)$")
    return { type = "planet", planetType = ptype or rest, seed = tonumber(seed) }
  end
  if kind == "celestial" then return { type = "celestial", coordinate = rest } end
  return { type = "instance", name = w }
end

scenario = { world = worldSpec(P.world) }
if P.spawnPoint then scenario.world.spawnPoint = P.spawnPoint end
if P.timeOfDay then scenario.world.timeOfDay = P.timeOfDay end

function scenario.run(t)
  local c = t.client
  c.waitGrounded(t.param("groundTimeout", 300))
  if t.param("playerPos") then
    testing.movePlayer(t.param("playerPos"))
    t.wait(10)
  end
  if t.param("zoom") then c.setZoom(t.param("zoom")) end
  if t.param("equip") then c.equip(t.param("equip")) end

  local p = c.position()
  local spawned = {}
  for i, s in ipairs(t.param("spawn", {})) do
    local pos = s.position or s.pos or { p[1] + ((s.offset or {})[1] or (3 * i)), p[2] + ((s.offset or {})[2] or 0) }
    local id
    if s.kind == "npc" then
      id = t.world.spawnNpc(s.species or "human", s.type or "villager", pos, s.level or 1, s.params)
    elseif s.kind == "item" then
      id = t.world.spawnItem(s.type, pos, s.count or 1)
    elseif s.kind == "projectile" then
      id = t.world.spawnProjectile(s.type, pos, s.direction or { 1, 0 }, s.params)
    elseif s.kind == "object" then
      id = t.world.placeObject(s.type, pos, s.direction or 1, s.params)
    else
      id = t.world.spawnMonster(s.type or "poptop", pos, s.params or { level = 1 })
    end
    spawned[#spawned + 1] = id
    t.log("spawned", s.kind or "monster", s.type, "at", pos, "->", id)
  end

  local position = t.param("position")
  if position then
    c.setCamera(position)
  elseif t.param("offset") then
    local o = t.param("offset")
    c.setCamera({ p[1] + o[1], p[2] + o[2] })
  end
  if t.param("open") then c.open(t.param("open")) end

  t.wait(t.param("delay", 60))
  local n = t.param("count", t.param("shots", 1))
  local base = t.param("name", "shot")
  for i = 1, n do
    local name = n > 1 and string.format("%s_%02d", base, i) or base
    local shot = c.screenshot(name, { ui = not t.param("hideUI", false), hideHud = t.param("hideHud", false), settle = 1 })
    t.log("screenshot", name, shot)
    if i < n then t.wait(t.param("interval", 30)) end
  end
  t.log("camera", c.camera())
  t.log("player", c.player())
  t.log("world", c.worldInfo())
end
