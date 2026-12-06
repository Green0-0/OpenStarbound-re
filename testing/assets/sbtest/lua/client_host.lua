-- sbtest client host driver (testing/DESIGN.md section 4, testing/docs/client.md).
--
-- Loaded by the C++ client test mode (source/client/StarClientTestMode.cpp)
-- into a dedicated Lua context that shares the universe client's LuaRoot, so
-- the scenario can use the client APIs (world, player, status, interface,
-- camera, input, celestial, root, sb, ...) plus `testing`.
--
-- Lifecycle driven by C++:
--   init()                          as soon as the player is in any world:
--                                   loads sbtest + the scenario (not run yet)
--   sbtestClientHost.scenarioWorld() C++ reads scenario.world to pick a world
--   sbtestClientHost.start()        world reached and settled
--   update(dt)                      once per client tick, resumes the scenario

require "/sbtest/lua/sbtest.lua"
require "/sbtest/lua/sbtest_client.lua"

sbtestClientHost = sbtestClientHost or {}

function init()
  if not testing then
    -- Never active outside test mode; C++ only loads this file in test mode.
    return
  end
  sbtest.load()
  if sbtest.done() then return end
  sbtest.extend("client", sbtestClient.make(sbtest))
  sbtest.extend("world", sbtestClient.makeWorldProxy())
end

function sbtestClientHost.scenarioWorld()
  local s = sbtest.scenario
  if s and type(s.world) == "table" then
    return s.world
  end
  return jobject()
end

function sbtestClientHost.start()
  -- Scenario wall time excludes boot and world loading.
  sbtest.startWall = sbtest.wall()
  sbtestClientHost.started = true
end

function update(dt)
  if not sbtestClientHost.started or sbtest.done() then return end
  sbtest.update(dt)
end
