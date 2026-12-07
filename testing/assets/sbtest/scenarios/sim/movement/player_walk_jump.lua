--! tier: sim
--! tags: movement, smoke
--! description: Player runs at the configured runSpeed, walks at walkSpeed and jumps to the expected height
--! timeout: 1500
--! player: true

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 },
  player = { species = "human" }
}

local function settle(t)
  t.waitUntil(function()
    local i = t.world.playerInfo()
    return i.onGround and math.abs(i.velocity[1]) < 0.05
  end, 300, "player_settled")
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 100, sp[2]})
  t.wait(5)
  settle(t)
  local actor = root.assetJson("/default_actor_movement.config")
  local runSpeed, walkSpeed = actor.runSpeed, actor.walkSpeed

  -- run right for 1.5 s
  local x0 = t.world.playerInfo().position[1]
  t.world.playerControl({right = true}, 90)
  t.wait(60)
  local v = t.world.playerInfo().velocity[1]
  t.wait(30)
  local x1 = t.world.playerInfo().position[1]
  t.metric("run_velocity", v)
  t.near(v, runSpeed, runSpeed * 0.05, "run_speed_matches_config")
  t.gt(x1 - x0, runSpeed * 1.2, "run_distance")
  settle(t)

  -- walk left
  t.world.playerControl({left = true, walk = true}, 60)
  t.wait(50)
  local vw = t.world.playerInfo().velocity[1]
  t.metric("walk_velocity", vw)
  t.near(vw, -walkSpeed, walkSpeed * 0.05, "walk_speed_matches_config")
  t.wait(10)
  settle(t)

  -- full height jump (hold jump)
  local y0 = t.world.playerInfo().position[2]
  t.world.playerControl({jump = true}, 30)
  local apex = y0
  for _ = 1, 120 do
    t.wait(1)
    apex = math.max(apex, t.world.playerInfo().position[2])
  end
  local jumpHeight = apex - y0
  t.metric("jump_height", jumpHeight)
  -- re-movement tuning (assets/re/player.config.patch): 7.3 tiles; vanilla was 7.2
  t.between(jumpHeight, t.param("jump_min", 6.8), t.param("jump_max", 7.8), "jump_height_in_range")
  t.check(t.world.playerInfo().onGround, "landed_after_jump")
end
