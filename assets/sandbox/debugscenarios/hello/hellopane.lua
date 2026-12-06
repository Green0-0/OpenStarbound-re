-- ScriptPane of the "hello" scenario. `scenario` is available in every pane
-- opened while a scenario runs.

local serverResult = "press Server to call hello_server.lua"

function init()
  widget.setText("lblId", "scenario.id() = " .. scenario.id())
end

function update(dt)
  widget.setText("lblStatus", string.format("world: %s\nspectator: %s   running for %s s\n%s",
      scenario.worldId(), tostring(scenario.spectator()), tostring(scenario.getData("hello.seconds") or 0), serverResult))
end

function exitScenario()
  scenario.exit()
end

function restartScenario()
  scenario.restart()
end

function toggleSpectator()
  scenario.setSpectator(not scenario.spectator())
end

function serverCall()
  -- serverCall raises a Lua error on failure; pcall keeps the pane alive.
  local ok, result = pcall(scenario.serverCall, "worldInfo")
  if ok then
    serverResult = string.format("server: world %dx%d, time of day %.2f", result.size[1], result.size[2], result.timeOfDay)
  else
    serverResult = "^red;" .. tostring(result)
  end
end
