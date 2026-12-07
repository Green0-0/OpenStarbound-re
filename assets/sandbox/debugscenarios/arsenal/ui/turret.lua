-- Configuration pane of the attacking dummy (sandboxturret). Talks to the object that opened
-- it (pane.sourceEntity()), or to the nearest turret when opened without one.
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local turret
local state
local pending
local timer = 0

local function findTurret()
  local id = arsenal.try(pane.sourceEntity)
  if id and world.entityExists(id) and world.entityName(id) == "sandboxturret" then return id end
  local pos = arsenal.try(world.entityPosition, player.id())
  if not pos then return nil end
  local found = arsenal.try(world.objectQuery, pos, 150, { name = "sandboxturret", order = "nearest" }) or {}
  return found[1]
end

function init()
  ui.init("canvas")
  arsenal.paneInit("turret", true)
  turret = findTurret()
end

function uninit()
  arsenal.paneUninit("turret")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

local function send(patch)
  if not turret then return end
  for k, v in pairs(patch) do state.settings[k] = v end      -- optimistic
  local ok, rpc = pcall(world.sendEntityMessage, turret, "sandboxTurretSet", patch)
  if ok then pending = arsenal.promise(rpc) end
end

function update(dt)
  if arsenal.paneUpdate("turret") then return end
  if pending then
    local r = pending:poll()
    if r then
      if r.ok and type(r.value) == "table" then state = r.value end
      pending = nil
    end
  else
    timer = timer - dt
    if timer <= 0 and turret then
      timer = 0.2
      local ok, rpc = pcall(world.sendEntityMessage, turret, "sandboxTurretGet")
      if ok then pending = arsenal.promise(rpc) end
    end
  end

  ui.begin()
  local w, h = ui.size()
  if not turret or not state or type(state.settings) ~= "table" then
    ui.text(8, 10, turret and "contacting the turret..." or "No attacking dummy nearby.", { color = ui.colors.dim })
    ui.finish()
    return
  end
  local s, r = state.settings, state.ranges or {}
  local y = 6
  if ui.toggle("enabled", 8, y, w - 16, 12, "Attacking", s.enabled) then send({ enabled = not s.enabled }) end
  y = y + 18

  local function slider(id, label, key, range, step, unit)
    range = range or { 0, 1 }
    ui.text(8, y + 2, label)
    local v, changed = ui.slider(id, 70, y, 100, 11, s[key] or range[1], range[1], range[2], { step = step })
    ui.text(w - 8, y + 2, string.format(step >= 1 and "%.0f %s" or "%.2f %s", v, unit), { align = "right", color = ui.colors.title })
    if changed then send({ [key] = v }) end
    y = y + 16
  end
  slider("interval", "Every", "interval", r.interval, 0.05, "s")
  slider("telegraph", "Telegraph", "telegraph", r.telegraph, 0.05, "s")
  slider("damage", "Damage", "damage", r.damage, 1, "")
  slider("knockback", "Knockback", "knockback", { 0, 60 }, 1, "")

  ui.text(8, y + 2, "Attack")
  if ui.button("shot", 70, y, 48, 12, "Projectile", { active = s.mode == "shot" }) then send({ mode = "shot" }) end
  if ui.button("zone", 122, y, 48, 12, "Melee zone", { active = s.mode == "zone" }) then send({ mode = "zone" }) end
  y = y + 18

  local status = "paused"
  if s.enabled and not state.active then status = "idle (no player in range)"
  elseif s.enabled then
    status = string.format("%s   next hit in %.2f s   hits so far %d", state.phase == "warn" and "^#ffd63c;TELEGRAPH^reset;" or "waiting",
      state.timeToAttack or 0, state.attacks or 0)
  end
  ui.text(8, y, status, { color = ui.colors.dim })
  ui.text(8, h - 22, "You must be able to take damage: god mode OFF in the weapon console (F5).", { color = ui.colors.dim, wrap = w - 16 })
  ui.finish()
end
