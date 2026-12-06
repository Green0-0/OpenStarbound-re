-- Host driver for the sim tier (sbtest_tool sim). Runs inside a server world
-- script context that has `world`, `root`, `sb`, the C++ `testing` table and,
-- in player mode, `player`. See testing/docs/sim.md.
require "/sbtest/lua/sbtest.lua"
require "/sbtest/lua/sbtest_world.lua"

function init()
  sbtest.extend("world", sbtestWorld)
  sbtest.load()
end

function update(dt)
  if not sbtest.done() then
    sbtest.update(dt)
  end
end
