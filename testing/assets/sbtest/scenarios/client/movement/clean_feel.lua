--! tier: client
--! tags: movement
--! description: Clean movement through real key input: snappy start and stop, full vs tap jump, buffered jump; screenshots of run and jump apex
--! timeout: 2400

-- Numbers: assets/re/player.config.patch, doc/combat/movement.md. Limits are looser than
-- in the sim scenarios (sim/movement/clean_*): key events arrive a tick or two later.

scenario = {
  world = { type = "arena" }
}

-- Highest point reached over the next `ticks` ticks, relative to the current position.
local function trackJump(t, c, ticks)
  local base = c.position()[2]
  local peak = base
  for _ = 1, ticks do
    t.wait(1)
    peak = math.max(peak, c.position()[2])
  end
  return peak - base
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded_at_start")

  -- 1. start: holding right reaches run speed almost at once
  c.holdBind("PlayerRight")
  local startTicks = 61
  for n = 1, 60 do
    t.wait(1)
    if c.velocity()[1] > 13 then startTicks = n; break end
  end
  t.metric("key_to_run_speed_ticks", startTicks)
  t.lt(startTicks, 11, "run_speed_within_10_ticks_of_key_down")
  t.wait(20)
  c.screenshot("running", {ui = false, settle = 0})

  -- 2. stop: releasing stops within a fraction of a tile
  local x0 = c.position()[1]
  c.releaseBind("PlayerRight")
  local stopTicks = 61
  for n = 1, 60 do
    t.wait(1)
    if math.abs(c.velocity()[1]) < 0.3 then stopTicks = n; break end
  end
  t.wait(10)
  local slide = c.position()[1] - x0
  t.metric("key_up_to_stop_ticks", stopTicks)
  t.metric("stop_distance", slide)
  t.lt(stopTicks, 10, "stops_within_9_ticks_of_key_up")
  t.lt(slide, 1.5, "stop_slide_small")
  c.waitGrounded(120)

  -- 3. full jump
  c.holdBind("PlayerJump")
  local fullHeight = trackJump(t, c, 35)
  c.releaseBind("PlayerJump")
  c.waitGrounded(200)
  t.metric("full_jump_height", fullHeight)
  t.between(fullHeight, 6.5, 8.0, "full_jump_height")

  -- and once more for a picture near the apex (0.37 s after take-off)
  t.wait(10)
  c.holdBind("PlayerJump")
  t.wait(20)
  local shot = c.screenshot("jump_apex", {ui = false, settle = 0})
  c.releaseBind("PlayerJump")
  c.checkNotBlank(shot, "jump_apex_shot_not_blank")
  c.waitGrounded(200)

  -- 4. tap jump is much lower
  t.wait(10)
  local tapBase = c.position()[2]
  c.pressBind("PlayerJump", 3)
  local tapPeak = tapBase
  for _ = 1, 60 do
    t.wait(1)
    tapPeak = math.max(tapPeak, c.position()[2])
  end
  local tapHeight = tapPeak - tapBase
  t.metric("tap_jump_height", tapHeight)
  t.between(tapHeight / fullHeight, 0.2, 0.6, "tap_jump_well_below_full")
  c.waitGrounded(200)

  -- 5. buffered jump: press again just before landing and keep holding
  t.wait(10)
  local ground = c.position()[2]
  c.pressBind("PlayerJump", 25)
  local pressed = false
  for _ = 1, 120 do
    t.wait(1)
    local p = c.player()
    if p.velocity[2] < -10 and p.position[2] - ground < 2.5 then
      c.holdBind("PlayerJump")
      pressed = true
      break
    end
  end
  t.require(pressed, "reached_buffer_press_point")
  local second = trackJump(t, c, 40)
  c.releaseBind("PlayerJump")
  t.metric("buffered_jump_height", second)
  t.gt(second, 4.0, "buffered_jump_fires_on_landing")
  c.waitGrounded(200)
end
