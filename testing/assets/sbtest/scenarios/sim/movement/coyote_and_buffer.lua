--! tier: sim
--! tags: movement
--! description: Clean movement, forgiveness: coyote jump inside / outside the window, buffered jump on landing, stale press ignored
--! timeout: 3000
--! player: true

-- assets/re/player.config.patch: coyoteTime 0.1 s (6 ticks), jumpBufferTime 0.1 s (6 ticks).

scenario = {
  world = { type = "arena", size = {400, 140}, floor = 40 },
  player = { species = "human" }
}

local FLOOR = 40          -- top of the arena floor
local LEDGE_TOP = 56      -- top of the test platform: a 16 tile drop, ~0.45 s of falling
local FEET = 2.5          -- player centre above its feet

local function settle(t)
  t.world.playerRelease()
  t.waitUntil(function()
    local i = t.world.playerInfo()
    return i.onGround and math.abs(i.velocity[1]) < 0.05
  end, 400, "player_settled")
  t.wait(3)
end

-- Runs right off the platform edge and returns once the player has been airborne for
-- exactly `ticks` ticks (0 = the first tick onGround reads false).
local function leaveLedge(t, ledgeRight, ticks)
  t.world.playerSetPosition({ledgeRight - 6, LEDGE_TOP + FEET})
  t.wait(5)
  settle(t)
  t.world.playerControl({right = true}, 200)
  local left = false
  for _ = 1, 200 do
    t.wait(1)
    if not t.world.playerInfo().onGround then left = true; break end
  end
  t.require(left, "walked_off_ledge")
  if ticks > 0 then t.wait(ticks) end
end

-- After pressing jump: highest upward speed seen in the next `ticks` ticks.
local function peakUpSpeed(t, ticks)
  local best = -math.huge
  for _ = 1, ticks do
    t.wait(1)
    best = math.max(best, t.world.playerInfo().velocity[2])
  end
  return best
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local mp = t.world.playerInfo().movementParameters
  local profile = mp.airJumpProfile
  t.require(profile.coyoteTime ~= nil and profile.jumpBufferTime ~= nil, "player_has_coyote_and_buffer")
  local jumpSpeed = profile.jumpSpeed * profile.jumpInitialPercentage

  -- platform: x [ledgeLeft, ledgeRight), 2 tiles thick, with open air to the right
  local ledgeRight = math.floor(sp[1]) + 40
  local ledgeLeft = ledgeRight - 20
  t.world.fillRect({ledgeLeft, LEDGE_TOP - 2, ledgeRight, LEDGE_TOP}, "foreground", "dirt")
  t.wait(2)

  -- 1. coyote jump 3 ticks after leaving the ledge: full strength jump
  leaveLedge(t, ledgeRight, 3)
  local yLeave = t.world.playerInfo().position[2]
  t.world.playerControl({right = true, jump = true}, 30)
  local up = peakUpSpeed(t, 4)
  t.metric("coyote_jump_speed", up)
  t.gt(up, jumpSpeed * 0.8, "coyote_jump_inside_window_succeeds")
  -- the fall speed built up before the jump is cancelled, so it rises well above the ledge
  local apex = yLeave
  for _ = 1, 40 do
    t.wait(1)
    apex = math.max(apex, t.world.playerInfo().position[2])
  end
  t.metric("coyote_jump_height_above_ledge", apex - (LEDGE_TOP + FEET))
  t.gt(apex - (LEDGE_TOP + FEET), 5.5, "coyote_jump_is_a_full_jump")
  settle(t)

  -- 2. the same press 10 ticks after leaving: too late, keeps falling
  leaveLedge(t, ledgeRight, 10)
  t.world.playerControl({right = true, jump = true}, 3)
  up = peakUpSpeed(t, 5)
  t.metric("late_jump_speed", up)
  t.lt(up, 0, "coyote_jump_after_window_fails")
  -- and that stale press (released long before landing) must not fire on landing
  t.waitUntil(function() return t.world.playerInfo().onGround end, 200, "landed_after_late_press")
  up = peakUpSpeed(t, 10)
  t.lt(up, 1, "stale_press_does_not_jump_on_landing")
  settle(t)

  -- 3. only one coyote jump: after a normal jump the window is closed
  t.world.playerSetPosition({sp[1], FLOOR + FEET})
  t.wait(5)
  settle(t)
  t.world.playerControl({jump = true}, 2)
  t.wait(5)
  t.world.playerControl({jump = true}, 2)   -- second press, 5 ticks after take-off
  local before = t.world.playerInfo().velocity[2]
  t.wait(2)
  t.lt(t.world.playerInfo().velocity[2], before + 1, "no_second_jump_in_the_air")
  t.waitUntil(function() return t.world.playerInfo().onGround end, 200, "landed_after_hop")
  t.wait(20)
  settle(t)

  -- 4. jump buffering: press again shortly before landing, it fires on landing
  local ground = t.world.playerInfo().position[2]
  t.world.playerControl({jump = true}, 30)
  local pressed = false
  for _ = 1, 200 do
    t.wait(1)
    local i = t.world.playerInfo()
    -- 1-2 ticks before touching down (falling at ~0.8 tiles per tick by then)
    if i.velocity[2] < -10 and i.position[2] - ground < 1.8 then
      t.check(not i.onGround, "buffer_press_made_in_the_air")
      t.world.playerControl({jump = true}, 30)
      pressed = true
      break
    end
  end
  t.require(pressed, "reached_buffer_press_point")
  up = peakUpSpeed(t, 10)
  t.metric("buffered_jump_speed", up)
  t.gt(up, jumpSpeed * 0.8, "buffered_jump_fires_on_landing")
  local peak = ground
  for _ = 1, 40 do
    t.wait(1)
    peak = math.max(peak, t.world.playerInfo().position[2])
  end
  t.gt(peak - ground, 5.5, "buffered_jump_is_a_full_jump")
  settle(t)

  -- 5. a press at the apex (about 20 ticks before landing) is too old to fire
  ground = t.world.playerInfo().position[2]
  t.world.playerControl({jump = true}, 12)
  t.wait(14)
  t.waitUntil(function() return t.world.playerInfo().velocity[2] <= 0 end, 100, "apex_reached")
  t.world.playerControl({jump = true}, 2)
  t.wait(3)
  t.waitUntil(function() return t.world.playerInfo().onGround end, 200, "landed_after_apex_press")
  up = peakUpSpeed(t, 10)
  t.lt(up, 1, "old_press_is_not_buffered")
  t.check(t.world.playerInfo().onGround, "stays_on_ground")
end
