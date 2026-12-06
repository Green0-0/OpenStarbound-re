--! tier: sim
--! tags: projectile, combat, smoke
--! description: A standardbullet travels, hits a monster and deals exactly its power as IgnoresDef damage
--! profiles: vanilla
--! timeout: 900

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local target = t.world.spawnMonster("poptop", {sp[1] + 20, sp[2] + 1}, {level = 1, aggressive = false})
  t.require(target ~= nil, "target_spawned")
  t.wait(60) -- lands on the floor
  -- freeze it in place so the shot geometry is stable
  t.world.applyStatusEffect(target, "stun", 10)
  t.wait(5)
  local hp0 = t.world.health(target)[1]
  local tp = t.world.position(target)

  -- no sourceId: t.world.spawnProjectile gives it an indiscriminate damage team
  local power = 10
  local start = {tp[1] - 15, tp[2]}
  local bullet = t.world.spawnProjectile("standardbullet", start, {1, 0}, {power = power, damageType = "IgnoresDef", speed = 60})
  t.require(bullet ~= nil, "bullet_spawned")
  t.wait(1)
  local bp1 = t.world.position(bullet)
  t.require(bp1 ~= nil, "bullet_exists_after_1_tick")
  t.gt(bp1[1], start[1], "bullet_moves_forward")

  local hitTick
  t.waitUntil(function()
    if not t.world.exists(bullet) then hitTick = t.tick() return true end
    return false
  end, 120, "bullet_reaped")
  t.wait(3)
  local hp1 = t.world.health(target)[1]
  t.metric("damage_dealt", hp0 - hp1)
  t.near(hp0 - hp1, power, 0.01, "bullet_damage_equals_power")
end
