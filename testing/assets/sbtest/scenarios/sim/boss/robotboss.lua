--! tier: sim
--! tags: boss, combat, monster
--! description: The vanilla robot boss spawns, engages a player and attacks (spawns projectiles / damages the player)
--! timeout: 3600
--! player: true

scenario = {
  world = { type = "arena", size = {300, 150}, floor = 40 },
  player = { species = "human" }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 20, sp[2]})
  local boss = t.world.spawnMonster(t.param("boss", "robotboss"), {sp[1] + 10, sp[2] + 5}, {level = 1})
  t.require(boss ~= nil, "boss_spawned")
  t.wait(30)
  t.require(t.world.exists(boss), "boss_alive")
  local hp = t.world.health(boss)
  t.log("boss health", hp[1], hp[2])
  t.gt(hp[2], 100, "boss_has_boss_health")

  local p0 = t.world.position(boss)
  local playerHp0 = t.world.playerInfo().health
  local sawProjectiles, moved = 0, 0
  for _ = 1, 40 do
    t.waitSeconds(0.5)
    if not t.world.exists(boss) then break end
    local p = t.world.position(boss)
    moved = math.max(moved, math.abs(p[1] - p0[1]) + math.abs(p[2] - p0[2]))
    local projectiles = t.world.entities({sp[1] - 100, 0, sp[1] + 100, 150}, {"projectile"})
    sawProjectiles = math.max(sawProjectiles, #projectiles)
    -- keep the player alive and in place
    local info = t.world.playerInfo()
    if info.dead then break end
  end
  local playerHp1 = t.world.playerInfo().health
  t.metric("boss_max_displacement", moved)
  t.metric("max_projectiles", sawProjectiles)
  t.metric("player_damage_taken", playerHp0 - playerHp1)
  t.check(moved > 1 or sawProjectiles > 0 or playerHp1 < playerHp0, "boss_acted",
    string.format("moved %.1f, projectiles %d, player damage %.1f", moved, sawProjectiles, playerHp0 - playerHp1))
end
