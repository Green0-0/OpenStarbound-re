--! tier: sim
--! tags: monster, smoke
--! description: A vanilla ground monster spawns, lands on the floor and its AI moves it around
--! timeout: 1500

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local id = t.world.spawnMonster(t.param("monster", "poptop"), {sp[1], sp[2] + 5}, {level = 1})
  t.require(id ~= nil, "monster_spawned")
  t.wait(30)
  t.require(t.world.exists(id), "monster_alive")
  -- lands on the floor (floor top is y = 40)
  -- landed = height unchanged over 10 ticks (entityVelocity keeps a small
  -- gravity component while standing, so do not test velocity == 0)
  local lastY = -1
  t.waitUntil(function()
    t.wait(10)
    local y = t.world.position(id)[2]
    local still = math.abs(y - lastY) < 0.01
    lastY = y
    return still
  end, 60, "monster_landed")
  local p0 = t.world.position(id)
  t.between(p0[2], 40, 45, "monster_rests_on_floor")

  -- AI wanders: track the furthest horizontal distance over 15 seconds
  local maxDx = 0
  for _ = 1, 15 do
    t.waitSeconds(1)
    t.require(t.world.exists(id), "monster_still_alive")
    local p = t.world.position(id)
    maxDx = math.max(maxDx, math.abs(p[1] - p0[1]))
  end
  t.metric("max_dx", maxDx)
  t.gt(maxDx, 1.0, "ai_moved_monster")
  t.lt(t.world.position(id)[2], 60, "monster_did_not_fly_off")
end
