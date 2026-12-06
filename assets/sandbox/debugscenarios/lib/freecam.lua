-- Reusable free camera for debug scenarios (client side: host scripts or panes).
--
--   require "/debugscenarios/lib/freecam.lua"
--   function init() freecam.init({ speed = 40 }) end
--   function update(dt) freecam.update(dt) end
--
-- Active only while scenario.spectator() is true (or freecam.alwaysActive).
-- Moves the camera through scenario.setCameraOverride, so X wraps around the
-- world and Y is clamped by the engine. Ignores input while a text box has
-- focus or the Esc menu is open.
--   pan:  WASD / arrow keys, hold Shift to go faster
--   zoom: mouse wheel, PageUp / PageDown or = / -  (camera.setPixelRatio;
--         the player's zoom setting is restored when the scenario ends)

freecam = {
  speed = 40,            -- tiles per second at zoom 3
  fastMultiplier = 4,
  zoomStep = 1.25,
  minZoom = 1,
  maxZoom = 10,
  alwaysActive = false
}

function freecam.init(params)
  for k, v in pairs(params or {}) do
    freecam[k] = v
  end
end

function freecam.active()
  return freecam.alwaysActive or scenario.spectator()
end

local function held(...)
  for _, key in ipairs({...}) do
    if input.key(key) then return true end
  end
  return false
end

local function pressed(...)
  for _, key in ipairs({...}) do
    if input.keyDown(key) then return true end
  end
  return false
end

function freecam.zoom(direction)
  local ratio = camera.pixelRatio()
  if direction > 0 then
    ratio = ratio * freecam.zoomStep
  else
    ratio = ratio / freecam.zoomStep
  end
  ratio = math.max(freecam.minZoom, math.min(freecam.maxZoom, ratio))
  camera.setPixelRatio(ratio, true)
end

function freecam.update(dt)
  if not freecam.active() or scenario.inputFocus() then return end

  local dx, dy = 0, 0
  if held("A", "Left") then dx = dx - 1 end
  if held("D", "Right") then dx = dx + 1 end
  if held("W", "Up") then dy = dy + 1 end
  if held("S", "Down") then dy = dy - 1 end

  if dx ~= 0 or dy ~= 0 then
    local speed = freecam.speed * 3 / math.max(0.25, camera.pixelRatio())
    if held("LShift", "RShift") then speed = speed * freecam.fastMultiplier end
    local pos = scenario.cameraOverride() or camera.position()
    scenario.setCameraOverride({pos[1] + dx * speed * dt, pos[2] + dy * speed * dt})
  end

  for _, event in ipairs(input.events()) do
    if event.type == "MouseWheel" and not event.processed then
      freecam.zoom(event.data.mouseWheel)
    end
  end
  if pressed("PageUp", "=") then freecam.zoom(1) end
  if pressed("PageDown", "-") then freecam.zoom(-1) end
end
