--! tier: sim
--! tags: status, combat, smoke
--! description: The burning status effect deals floor(2.5% max health)+1 per second for its duration
--! profiles: vanilla
--! timeout: 900

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local id = t.world.spawnMonster("poptop", {sp[1], sp[2] + 1}, {level = 3, aggressive = false})
  t.require(id ~= nil, "monster_spawned")
  t.wait(20)
  local hp = t.world.health(id)
  local perTick = math.floor(hp[2] * 0.025) + 1
  t.log("max health", hp[2], "expected damage per tick", perTick)

  t.require(t.world.applyStatusEffect(id, "burning", 5), "burning_applied")
  t.wait(2)
  local effects = t.world.statusEffects(id) or {}
  local active = false
  for _, e in ipairs(effects) do if e == "burning" then active = true end end
  t.check(active, "burning_active")

  local samples, last = {}, t.world.health(id)[1]
  local decrements = {}
  for _ = 1, 7 * 60 do
    t.wait(1)
    local cur = t.world.health(id)[1]
    if cur < last - 1e-3 then table.insert(decrements, last - cur) end
    last = cur
  end
  local total = hp[1] - last
  t.metric("burn_total", total)
  t.metric("burn_ticks", #decrements)
  t.between(#decrements, 4, 5, "burn_tick_count")
  for i, d in ipairs(decrements) do
    t.near(d, perTick, 0.01, "burn_tick_" .. i .. "_amount")
  end
end
