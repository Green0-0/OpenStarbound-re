--! tier: sim
--! tags: movement, monster, smoke
--! description: The clean movement model is opt-in: a monster has none of the new parameters and falls with plain vanilla gravity
--! timeout: 1200

scenario = {
  world = { type = "arena", size = {300, 200}, floor = 40 }
}

local NEW_FIELDS = {
  "groundAcceleration", "groundDeceleration", "groundTurnAcceleration",
  "airAcceleration", "airDeceleration", "airTurnAcceleration",
  "fallGravityFactor", "apexHangGravityFactor", "apexHangSpeedThreshold",
  "maxFallSpeed", "ceilingCornerCorrection"
}

function scenario.run(t)
  local g = t.world.info().gravity
  local sp = t.world.spawnPoint()
  local id = t.world.spawnMonster(t.param("monster", "poptop"), {sp[1], 40 + 100}, {level = 1, aggressive = false})
  t.require(id ~= nil, "monster_spawned")
  t.wait(3)

  -- 1. configuration: nothing opted in
  local mp = t.world.callScript(id, "mcontroller.baseParameters")
  t.require(type(mp) == "table", "monster_base_parameters_readable")
  for _, field in ipairs(NEW_FIELDS) do
    t.check(mp[field] == nil, "monster_has_no_" .. field)
  end
  for _, field in ipairs({"coyoteTime", "jumpBufferTime", "jumpReleaseVelocityFactor"}) do
    t.check(mp.airJumpProfile[field] == nil, "monster_has_no_" .. field)
  end

  -- 2. behaviour: constant vanilla gravity on the way down, no fall factor, no speed cap.
  -- Friction makes the measured value slightly lower than g * gravityMultiplier.
  t.waitUntil(function() return t.world.velocity(id)[2] < -15 end, 200, "monster_falling")
  local v1 = t.world.velocity(id)[2]
  t.wait(6)
  local v2 = t.world.velocity(id)[2]
  local fallGravity = (v1 - v2) / (6 / 60)
  local expected = g * mp.gravityMultiplier
  t.metric("monster_fall_gravity", fallGravity)
  t.metric("monster_expected_gravity", expected)
  t.between(fallGravity, expected * 0.8, expected * 1.02, "monster_falls_with_vanilla_gravity")

  -- the air time query works for every actor
  local airTime = t.world.callScript(id, "mcontroller.airTime")
  t.metric("monster_air_time", airTime or -1)
  t.check(type(airTime) == "number" and airTime > 0.2, "air_time_counts_while_falling")

  local fastest = 0
  local lastY
  t.waitUntil(function()
    local v = t.world.velocity(id)
    local p = t.world.position(id)
    if not v or not p then return true end
    fastest = math.min(fastest, v[2])
    local resting = lastY ~= nil and math.abs(p[2] - lastY) < 0.001 and p[2] < 46
    lastY = p[2]
    return resting
  end, 600, "monster_landed")
  t.metric("monster_max_fall_speed", -fastest)
  -- the player is capped at 50; a 100 tile vanilla fall gets far beyond that
  t.gt(-fastest, 70, "monster_fall_speed_not_capped")

  if t.world.exists(id) then
    -- polled: the monster's AI may hop around
    t.waitUntil(function()
      return not t.world.exists(id) or t.world.callScript(id, "mcontroller.airTime") == 0
    end, 180, "air_time_zero_on_ground")
    t.check((t.world.callScript(id, "mcontroller.groundTime") or 0) > 0, "ground_time_counts_on_ground")
    t.check(t.world.callScript(id, "mcontroller.jumpBuffered") == false, "monster_never_buffers_jumps")
  end
end
