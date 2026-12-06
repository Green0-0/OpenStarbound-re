-- Host script of the "hello" debug scenario (client side).
-- Runs once the player is in the scenario's world, with the usual client
-- tables (player, world, interface, camera, input, chat, ...) plus `scenario`.
require "/debugscenarios/lib/freecam.lua"

local seconds = 0

function init()
  sb.logInfo("[hello] init: id=%s world=%s greeting=%s", scenario.id(), scenario.worldId(), scenario.config().greeting)
  scenario.setData("hello.seconds", 0)
  freecam.init() -- only does anything while scenario.spectator() is true
  player.interact("ScriptPane", "/debugscenarios/hello/hellopane.config")
end

function update(dt)
  seconds = seconds + dt
  scenario.setData("hello.seconds", math.floor(seconds))
  freecam.update(dt)
  -- F8 re-opens the pane after it was closed.
  if input.keyDown("F8") and not scenario.inputFocus() then
    player.interact("ScriptPane", "/debugscenarios/hello/hellopane.config")
  end
end

function uninit()
  sb.logInfo("[hello] uninit after %s s", math.floor(seconds))
end
