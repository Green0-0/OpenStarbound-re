-- Server-side scripts of the "hello" scenario, called with scenario.serverCall.
-- Runs inside the player's current WorldServer (full server `world` table).

function worldInfo()
  local size = world.size()
  return {
    size = size,
    timeOfDay = world.timeOfDay(),
    scenario = scenario.id()
  }
end
