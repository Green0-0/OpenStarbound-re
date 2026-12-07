-- Live movement readout of the arsenal sandbox (docked HUD pane; F7 toggles it).
-- The numbers come from the lab status effect ("sandboxArsenal.telemetry"), which is the only
-- script context with the player's mcontroller (airTime / groundTime / jumpBuffered).
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local lips = {}
local heartbeat = 0

function init()
  ui.init("canvas")
  arsenal.paneInit("movehud", false)
  arsenal.ensureLab()
  arsenal.set("hud", true)
  lips = (arsenal.layout().course or {}).lips or {}
end

function uninit()
  arsenal.paneUninit("movehud")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

local function yesno(v)
  if v == nil then return "^#9aa4b8;n/a^reset;" end
  return v and "^#82eb8c;yes^reset;" or "^#ff786e;no^reset;"
end

local function f(v, d) return arsenal.fmt(v, d) end

-- overlap in pixels between the player's bounding box (half width 0.75) and the nearest
-- ceiling slab edge of the corner correction test, when standing next to it
local function lipOverlap(pos)
  local best
  for _, lip in ipairs(lips) do
    if pos[2] < lip.y and pos[2] > lip.floorY then
      local overlap
      if pos[1] < lip.x0 then overlap = pos[1] + 0.75 - lip.x0
      elseif pos[1] > lip.x1 then overlap = lip.x1 - (pos[1] - 0.75) end
      if overlap and overlap > -1.5 and (not best or overlap > best) then best = overlap end
    end
  end
  return best
end

function update(dt)
  if arsenal.paneUpdate("movehud") then return end
  if arsenal.get("hud") == false then
    pane.dismiss()
    return
  end
  heartbeat = heartbeat - dt
  if heartbeat <= 0 then
    heartbeat = 0.5
    arsenal.set("telemetryUntil", (arsenal.try(world.time) or 0) + 2)
  end

  ui.begin()
  local w, h = ui.size()
  local t = arsenal.get("telemetry")
  ui.text(5, 3, "MOVEMENT", { color = ui.colors.title })
  if ui.button("close", w - 13, 2, 11, 10, "x") then
    arsenal.set("hud", false)
  end
  if type(t) ~= "table" or type(t.velocity) ~= "table" then
    ui.text(5, 16, "waiting for the lab effect...", { color = ui.colors.dim })
    ui.finish()
    return
  end
  if t.overrides then ui.text(52, 3, "TUNED", { color = ui.colors.accent }) end

  local vx, vy = t.velocity[1], t.velocity[2]
  local y = 14
  -- speedometer
  local speed = math.abs(vx)
  ui.rect(5, y + 9, w - 10, 4, ui.colors.track)
  ui.rect(5, y + 9, math.floor((w - 10) * math.min(1, speed / 28)), 4, speed > 14.5 and ui.colors.warn or ui.colors.fill)
  ui.rect(5 + math.floor((w - 10) * 0.5), y + 8, 1, 6, ui.colors.title)     -- 14 t/s mark
  ui.text(5, y, string.format("speed ^#ffd66e;%5.1f^reset; t/s   peak %s   vy %s", speed, f(t.peakSpeed), f(vy)))
  y = y + 16
  ui.text(5, y, string.format("accel %s t/s2   x %.2f  y %.2f", f(t.accel, 0), t.position[1], t.position[2]), { color = ui.colors.dim })
  y = y + 9
  ui.text(5, y, "ground " .. yesno(t.onGround) .. "  buffered " .. yesno(t.jumpBuffered) .. "  canJump " .. yesno(t.canJump))
  y = y + 9
  if t.hasQueries then
    ui.text(5, y, string.format("airTime %s s   groundTime %s s", f(t.airTime, 2), f(t.groundTime, 2)))
  else
    ui.text(5, y, "airTime / groundTime: not available in this build", { color = ui.colors.warn })
  end
  y = y + 9
  ui.text(5, y, string.format("0>run %s ticks (%s t)   stop %s ticks (slide %s)",
    t.accelTicks and tostring(t.accelTicks) or "-", f(t.accelDistance, 2),
    t.stopTicks and tostring(t.stopTicks) or "-", f(t.stopSlide, 2)))
  y = y + 9
  ui.text(5, y, string.format("jump: height ^#ffd66e;%s^reset;  length ^#ffd66e;%s^reset;  air %s s",
    f(t.jumpHeight, 2), f(t.jumpLength, 2), f(t.jumpAirTime, 2)))
  y = y + 9
  ui.text(5, y, string.format("apex now %s   fall %s -> %s t/s", f(t.apex, 2), f(t.fall, 1), f(t.landSpeed, 1)))
  y = y + 9
  ui.text(5, y, string.format("coyote %s ms   buffer %s ms", t.coyote and f(t.coyote * 1000, 0) or "-",
    t.buffer and f(t.buffer * 1000, 0) or "-"))
  y = y + 9
  local overlap = lipOverlap(t.position)
  if overlap then
    local px = overlap * 8
    local color = (px > 0 and px <= 3.2) and ui.colors.good or (px > 3.2 and ui.colors.warn or ui.colors.dim)
    ui.text(5, y, string.format("slab edge overlap: %.1f px (corrects up to 3.2)", px), { color = color })
  else
    local e = type(t.events) == "table" and t.events[1]
    if e then ui.text(5, y, tostring(e.text), { color = ui.colors.accent }) end
  end
  y = y + 9
  local e2 = type(t.events) == "table" and t.events[overlap and 1 or 2]
  if e2 then ui.text(5, y, tostring(e2.text), { color = ui.colors.dim }) end
  ui.finish()
end
