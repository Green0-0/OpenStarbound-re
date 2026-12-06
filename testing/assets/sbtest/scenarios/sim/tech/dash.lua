--! tier: sim
--! tags: tech, movement
--! description: Equipping the dash tech and double tapping right makes the player dash faster than run speed
--! timeout: 900
--! player: true

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 },
  player = { species = "human", techs = {"dash"} }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 100, sp[2]})
  t.wait(30)
  local info = t.world.playerInfo()
  t.eq(info.techs[1], "dash", "dash_equipped")
  -- double tap right
  t.world.playerControl({right = true}, 3)
  t.wait(5)
  t.world.playerControl({}, 3)
  t.wait(3)
  t.world.playerControl({right = true}, 20)
  local maxV = 0
  for _ = 1, 20 do
    t.wait(1)
    maxV = math.max(maxV, t.world.playerInfo().velocity[1])
  end
  t.metric("dash_max_velocity", maxV)
  local runSpeed = root.assetJson("/default_actor_movement.config").runSpeed
  t.gt(maxV, runSpeed * 1.5, "dash_faster_than_run")
end
