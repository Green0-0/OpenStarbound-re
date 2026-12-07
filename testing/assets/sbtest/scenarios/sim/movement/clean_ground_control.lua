--! tier: sim
--! tags: movement, smoke
--! description: Clean movement, horizontal: time to run speed, stop time and distance, turn-around, air control
--! timeout: 1800
--! player: true

-- Expected numbers come from assets/re/player.config.patch (doc/combat/movement.md):
-- ground accel 220, decel 300, turn 400, air accel/decel 150 tiles/s^2, runSpeed 14.
-- The limits below are those numbers in ticks plus 2 ticks of slack for input latency.

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 },
  player = { species = "human" }
}

local function settle(t)
  t.world.playerRelease()
  t.waitUntil(function()
    local i = t.world.playerInfo()
    return i.onGround and math.abs(i.velocity[1]) < 0.05
  end, 300, "player_settled")
end

-- Ticks until pred(playerInfo) holds, or limit + 1 when it never does.
local function ticksUntil(t, limit, pred)
  for n = 1, limit do
    t.wait(1)
    if pred(t.world.playerInfo()) then return n end
  end
  return limit + 1
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 100, sp[2]})
  t.wait(5)
  settle(t)

  local mp = t.world.playerInfo().movementParameters
  t.require(mp.groundAcceleration ~= nil, "player_uses_acceleration_model")
  local runSpeed = mp.runSpeed
  local full = runSpeed * 0.95

  -- 1. standing start -> run speed (target: <= 0.1 s)
  t.world.playerControl({right = true}, 120)
  local accelTicks = ticksUntil(t, 30, function(i) return i.velocity[1] >= full end)
  t.metric("ground_accel_ticks", accelTicks)
  t.between(accelTicks, 2, t.param("accel_ticks_max", 7), "run_speed_reached_within_0_1s")
  t.wait(20)
  local v = t.world.playerInfo().velocity[1]
  t.near(v, runSpeed, runSpeed * 0.05, "steady_run_speed")

  -- 2. release -> stop (target: <= 0.06 s, well under a tile of slide)
  local x0 = t.world.playerInfo().position[1]
  t.world.playerRelease()
  local stopTicks = ticksUntil(t, 30, function(i) return math.abs(i.velocity[1]) < 0.3 end)
  t.wait(10)
  local slide = t.world.playerInfo().position[1] - x0
  t.metric("ground_stop_ticks", stopTicks)
  t.metric("ground_stop_distance", slide)
  t.lt(stopTicks, t.param("stop_ticks_max", 6) + 1, "stops_within_0_1s")
  t.lt(slide, t.param("stop_distance_max", 0.9), "stop_slide_under_a_tile")
  t.lt(math.abs(t.world.playerInfo().velocity[1]), 0.05, "no_residual_slide")

  -- 3. full speed right -> full speed left (target: ~0.1 s)
  settle(t)
  t.world.playerControl({right = true}, 40)
  t.wait(40)
  t.world.playerControl({left = true}, 60)
  local turnTicks = ticksUntil(t, 40, function(i) return i.velocity[1] <= -full end)
  t.metric("ground_turn_ticks", turnTicks)
  t.lt(turnTicks, t.param("turn_ticks_max", 9) + 1, "reversal_within_0_15s")
  settle(t)

  -- 4. air control: jump straight up, then steer
  t.world.playerControl({jump = true}, 30)
  t.wait(4)
  t.check(not t.world.playerInfo().onGround, "airborne_for_air_control")
  t.world.playerControl({jump = true, right = true}, 30)
  local airAccelTicks = ticksUntil(t, 30, function(i) return i.velocity[1] >= full end)
  t.metric("air_accel_ticks", airAccelTicks)
  t.check(not t.world.playerInfo().onGround, "still_airborne_at_air_run_speed")
  t.lt(airAccelTicks, t.param("air_accel_ticks_max", 9) + 1, "air_run_speed_within_0_15s")
  t.gt(airAccelTicks, accelTicks - 1, "air_control_not_faster_than_ground")

  t.world.playerControl({jump = true}, 30)
  local airStopTicks = ticksUntil(t, 30, function(i) return math.abs(i.velocity[1]) < 0.3 end)
  t.metric("air_stop_ticks", airStopTicks)
  t.check(not t.world.playerInfo().onGround, "still_airborne_at_air_stop")
  t.lt(airStopTicks, t.param("air_stop_ticks_max", 9) + 1, "air_stop_within_0_15s")
  settle(t)

  -- 5. walking still walks at walkSpeed
  t.world.playerControl({left = true, walk = true}, 60)
  t.wait(40)
  t.near(t.world.playerInfo().velocity[1], -mp.walkSpeed, mp.walkSpeed * 0.05, "walk_speed")
  -- run -> walk slows down instead of coasting
  t.world.playerControl({left = true}, 30)
  t.wait(30)
  t.world.playerControl({left = true, walk = true}, 30)
  local slowTicks = ticksUntil(t, 20, function(i) return math.abs(i.velocity[1]) <= mp.walkSpeed * 1.05 end)
  t.metric("run_to_walk_ticks", slowTicks)
  t.lt(slowTicks, 6, "run_to_walk_slows_quickly")
  settle(t)
end
