-- Server scripts of the "cooking" debug scenario (scenario.serverCall). Runs in the player's
-- current WorldServer.
require "/debugscenarios/cooking/lib/kitchen.lua"

local function layout()
  return root.assetJson(scenario.config().layoutFile)
end

-- Furnish the kitchen (normally done by the setup stagehand). force = clear and rebuild.
function setupKitchen(force)
  return kitchen.setup(layout(), force == true)
end

function setupReport()
  return world.getProperty(kitchen.REPORT_PROPERTY) or {}
end

-- Spawns `count` monsters of `monsterType` in the pen (or at pos). Their meat drops are
-- tagged by the engine (DESIGN.md 7.3) with this world's tag.
function spawnMonsters(monsterType, level, count, pos)
  local l = layout()
  pos = pos or l.penSpawn
  local ids = {}
  for i = 1, math.max(1, math.min(10, count or 1)) do
    local ok, id = pcall(world.spawnMonster, monsterType or "poptop", { pos[1] + (i - 1) * 1.5 - 3, pos[2] },
      { level = level or 1, aggressive = false })
    if ok and id then ids[#ids + 1] = id end
  end
  return ids
end

-- Kills every monster in the pen (meat drops on the floor).
function killPen()
  local r = layout().penRect
  local n = 0
  for _, id in ipairs(world.monsterQuery({ r[1], r[2] }, { r[3], r[4] }) or {}) do
    pcall(world.callScriptedEntity, id, "status.setResource", "health", 0)
    n = n + 1
  end
  return n
end

function worldTag()
  return world.cookWorld and world.cookWorld() or nil
end
