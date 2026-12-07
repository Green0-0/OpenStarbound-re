--! tier: sim
--! tags: movement, smoke
--! description: Clean movement, vertical: full vs tap jump height, rise and fall gravity, apex timing, fall damage heights, max fall speed
--! timeout: 3600
--! player: true

-- Expected (assets/re/player.config.patch, doc/combat/movement.md), world gravity 80:
-- full jump 7.3 tiles with the apex after 0.37 s, 4-tick tap 3.2 tiles (44 %),
-- rise gravity 120, fall gravity 204 tiles/s^2 (up to 30 tiles/s), max fall speed 50 tiles/s,
-- no fall damage from 20 tiles, about 48 damage from 40 tiles.

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local function settle(t)
  t.world.playerRelease()
  t.waitUntil(function()
    local i = t.world.playerInfo()
    return i.onGround and math.abs(i.velocity[1]) < 0.05
  end, 400, "player_settled")
  t.wait(3)
end

-- Jump holding the button for holdTicks; returns height, ticks to apex, ticks in the air.
local function jump(t, holdTicks)
  local y0 = t.world.playerInfo().position[2]
  t.world.playerControl({jump = true}, holdTicks)
  local apex, apexTick, airTicks, left = y0, 0, 0, false
  for n = 1, 200 do
    t.wait(1)
    local i = t.world.playerInfo()
    if i.position[2] > apex + 0.0001 then apex = i.position[2]; apexTick = n end
    if not i.onGround then left = true end
    if left and i.onGround then airTicks = n; break end
  end
  return apex - y0, apexTick, airTicks
end

function scenario.run(t)
  local g = t.world.info().gravity
  t.wait(5)
  settle(t)
  local mp = t.world.playerInfo().movementParameters
  t.require(mp.airJumpProfile.jumpReleaseVelocityFactor ~= nil, "player_uses_clean_jump")

  -- 1. full jump
  local fullHeight, apexTick, airTicks = jump(t, 60)
  t.metric("full_jump_height", fullHeight)
  t.metric("full_jump_apex_seconds", apexTick / 60)
  t.metric("full_jump_air_seconds", airTicks / 60)
  t.between(fullHeight, t.param("jump_min", 6.8), t.param("jump_max", 7.8), "full_jump_height")
  t.between(apexTick / 60, 0.3, 0.45, "full_jump_time_to_apex")
  settle(t)

  -- 2. tap jump (4 ticks, 67 ms): roughly 40 % of the full height
  local tapHeight = jump(t, 4)
  t.metric("tap_jump_height", tapHeight)
  t.metric("tap_jump_ratio", tapHeight / fullHeight)
  t.between(tapHeight / fullHeight, t.param("tap_ratio_min", 0.3), t.param("tap_ratio_max", 0.55), "tap_jump_about_40_percent")
  settle(t)

  -- shortest possible press still leaves the ground, and is lower again
  local minHeight = jump(t, 1)
  t.metric("min_jump_height", minHeight)
  t.between(minHeight, 0.8, tapHeight, "one_tick_jump_is_a_small_hop")
  settle(t)

  -- intermediate hold lengths give intermediate heights (monotonic control)
  local midHeight = jump(t, 10)
  t.metric("mid_jump_height", midHeight)
  t.gt(midHeight, tapHeight + 0.5, "longer_hold_jumps_higher")
  t.lt(midHeight, fullHeight - 0.3, "early_release_lower_than_full")
  settle(t)

  -- 3. gravity while rising vs falling, measured on the velocity
  t.world.playerControl({jump = true}, 60)
  t.wait(4)
  local v1 = t.world.playerInfo().velocity[2]
  t.wait(6)
  local v2 = t.world.playerInfo().velocity[2]
  local riseGravity = (v1 - v2) / (6 / 60)
  t.world.playerRelease()
  t.waitUntil(function() return t.world.playerInfo().velocity[2] < -8 end, 120, "falling")
  local f1 = t.world.playerInfo().velocity[2]
  t.wait(4)
  local f2 = t.world.playerInfo().velocity[2]
  local fallGravity = (f1 - f2) / (4 / 60)
  t.metric("rise_gravity", riseGravity)
  t.metric("fall_gravity", fallGravity)
  local expectedRise = g * mp.gravityMultiplier
  -- 12 %: air friction adds a little to the measured deceleration on the way up
  t.near(riseGravity, expectedRise, expectedRise * 0.12, "rise_gravity_is_base_gravity")
  t.near(fallGravity, expectedRise * mp.fallGravityFactor, expectedRise * mp.fallGravityFactor * 0.12, "fall_gravity_is_stronger")
  t.gt(fallGravity, riseGravity * 1.4, "falls_noticeably_faster_than_it_rises")
  settle(t)

  -- 4. fall damage and max fall speed. /stats/player_primary.lua counts the distance fallen
  -- faster than 40 tiles/s and hurts when that exceeds 14 tiles. In vanilla (gravity 120) the
  -- highest harmless drop is 20.75 tiles; the clean model must be at least as forgiving
  -- (fastFallSpeed / terminalGravityFactor delay the 40 tiles/s point: harmless up to ~24).
  local sp = t.world.spawnPoint()

  -- Drops the player from `height` tiles; returns health lost and the highest fall speed.
  local function drop(height)
    t.world.playerSetPosition({sp[1], sp[2]})
    t.wait(5)
    settle(t)
    local before = t.world.playerInfo().health
    t.world.playerSetPosition({sp[1], sp[2] + height})
    local fastest = 0
    for _ = 1, 600 do
      t.wait(1)
      local i = t.world.playerInfo()
      if i.dead then return before, -fastest, true end
      fastest = math.min(fastest, i.velocity[2])
      if i.onGround and i.position[2] < sp[2] + 1 then break end
    end
    t.wait(5)   -- let the status script apply the landing
    local i = t.world.playerInfo()
    return before - (i.dead and 0 or i.health), -fastest, i.dead
  end

  -- nothing else may be draining health while we measure
  local idleBefore = t.world.playerInfo().health
  t.wait(60)
  t.near(t.world.playerInfo().health, idleBefore, 0.001, "no_health_loss_while_standing")

  local lost, speed, dead = drop(t.param("safe_height", 20))
  t.metric("health_lost_from_20_tiles", lost)
  t.metric("fall_speed_from_20_tiles", speed)
  t.check(not dead, "survives_vanilla_safe_drop")
  t.near(lost, 0, 0.001, "no_fall_damage_from_vanilla_safe_height")

  lost, speed, dead = drop(t.param("hurt_height", 40))
  t.metric("health_lost_from_40_tiles", lost)
  t.metric("max_fall_speed", speed)
  t.check(not dead, "survives_40_tile_drop")
  -- expected (40 - 10 tiles before reaching 40 tiles/s - 14) * 3 = 48
  t.between(lost, t.param("hurt_min", 20), t.param("hurt_max", 80), "fall_damage_from_40_tiles")
  t.near(speed, mp.maxFallSpeed, 1.0, "fall_speed_capped_at_maxFallSpeed")
  t.check(t.world.playerInfo().onGround, "landed_after_fall")
end
