-- World Generation Testing: scenario host script (client side).
--
-- Runs the shared free camera (/debugscenarios/lib/freecam.lua) and keeps the
-- two panes open:
--   control panel  (/debugscenarios/worldgen/ui/controlpanel.lua): options, parameters, Generate
--   minimap        (/debugscenarios/worldgen/ui/minimap.lua): whole-world map, click / drag to move the camera
-- Panes talk to this script through scenario.setData / getData:
--   worldgen.control.open / worldgen.minimap.open  set by the panes in init / uninit
--   worldgen.minimap.wanted   bool, minimap shown at all
--   worldgen.minimap.large    bool, enlarged minimap
--   worldgen.cameraJump       {id = n, pos = {x, y}}: move the camera there
--   worldgen.minimap.hover    timestamp (ms): cursor over the enlarged minimap (zoom goes to the map)

require "/debugscenarios/lib/freecam.lua"

-- While the cursor is over the enlarged minimap (it refreshes the timestamp
-- "worldgen.minimap.hover" every frame), wheel / = - / PageUp / PageDown zoom
-- the map, so the free camera must not zoom too.
local freecamZoom = freecam.zoom
function freecam.zoom(direction)
  local hover = scenario.getData("worldgen.minimap.hover")
  if type(hover) == "number" and sb.millisecondsSinceEpoch() - hover < 300 then return end
  freecamZoom(direction)
end

local cfg
local paneRequested = {}
local paneAttempts = {}
local lastJumpId = nil

local function now()
  return sb.millisecondsSinceEpoch()
end

-- (Re)opens a pane that is wanted but not open. A few attempts only, so a pane
-- that fails to start is not reopened forever.
local function ensurePane(name, wanted)
  if scenario.getData("worldgen." .. name .. ".open") == true then
    paneAttempts[name] = 0
    return
  end
  if not wanted then return end
  local requested = paneRequested[name] and now() - paneRequested[name] < 5000
  if not requested and (paneAttempts[name] or 0) < 3 then
    paneRequested[name] = now()
    paneAttempts[name] = (paneAttempts[name] or 0) + 1
    player.interact("ScriptPane", cfg.panes[name])
  end
end

function init()
  cfg = scenario.config()
  cfg.panes = cfg.panes or {}

  if cfg.spectator ~= false then
    pcall(scenario.setSpectator, true)
  end

  if scenario.getData("worldgen.minimap.wanted") == nil then
    scenario.setData("worldgen.minimap.wanted", true)
  end
  if scenario.getData("worldgen.minimap.large") == nil then
    scenario.setData("worldgen.minimap.large", false)
  end

  -- caves are pitch black otherwise
  if cfg.fullBright ~= false then pcall(scenario.setFullBright, true) end

  freecam.init(cfg.camera or {})
end

function update(dt)
  ensurePane("control", true)
  ensurePane("minimap", scenario.getData("worldgen.minimap.wanted") ~= false)

  if not scenario.inputFocus() then
    if input.keyDown("L") then
      scenario.setFullBright(not scenario.fullBright())
    end
    if input.keyDown("M") then
      scenario.setData("worldgen.minimap.wanted", true)
      scenario.setData("worldgen.minimap.large", not scenario.getData("worldgen.minimap.large"))
    end
  end

  -- (After a warp the framework restarts the spectator camera at the player.)
  local jump = scenario.getData("worldgen.cameraJump")
  if jump and jump.id ~= lastJumpId then
    lastJumpId = jump.id
    if jump.pos then scenario.setCameraOverride(jump.pos) end
  end

  freecam.update(dt)
end

function uninit()
  pcall(scenario.setCameraOverride, nil)
end
