--! tier: sim
--! tags: perf, monster
--! description: 100 poptops in an arena for 10 seconds; reports world tick time
--! timeout: 1200
--! slow: true

scenario = {
  world = { type = "arena", size = {600, 150}, floor = 40 }
}

function scenario.run(t)
  local n = t.param("count", 100)
  local ids = {}
  for i = 1, n do
    local id = t.world.spawnMonster(t.param("monster", "poptop"), {50 + (i * 5) % 500, 45 + (i % 5) * 3}, {level = 1})
    if id then table.insert(ids, id) end
  end
  t.eq(#ids, n, "all_spawned")
  local w0 = t.wallClock()
  t.wait(600)
  local wall = t.wallClock() - w0
  local alive = 0
  for _, id in ipairs(ids) do if t.world.exists(id) then alive = alive + 1 end end
  t.metric("alive", alive)
  t.metric("wall_per_600_ticks", wall)
  t.metric("speedup_with_monsters", 10 / wall)
  t.gt(alive, n * 0.9, "monsters_survive")
end
