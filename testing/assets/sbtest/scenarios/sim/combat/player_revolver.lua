--! tier: sim
--! tags: combat, item, projectile
--! description: Player equips an iron revolver, fires at a monster and the shots damage it
--! timeout: 1800
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 10, sp[2]})
  t.require(t.world.playerEquip("primary", "ironrevolver"), "revolver_equipped")
  t.wait(10)
  t.eq(t.world.playerInfo().primaryItem, "ironrevolver", "revolver_in_hand")

  local target = t.world.spawnMonster("poptop", {sp[1] + 5, sp[2] + 1}, {level = 1, aggressive = false})
  t.require(target ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(target, "stun", 20)
  local hp0 = t.world.health(target)[1]
  local tp = t.world.position(target)

  local energy0 = t.world.playerInfo().energy
  local maxProjectiles = 0
  t.world.playerControl({primary = true, aim = tp}, 150)
  for _ = 1, 150 do
    t.wait(1)
    local ps = t.world.entities({sp[1] - 30, sp[2] - 10, sp[1] + 30, sp[2] + 10}, {"projectile"})
    maxProjectiles = math.max(maxProjectiles, #ps)
    if not t.world.exists(target) then break end
  end
  t.wait(10)
  local hp1 = t.world.exists(target) and t.world.health(target)[1] or 0
  t.metric("damage_dealt", hp0 - hp1)
  t.metric("energy_used", energy0 - t.world.playerInfo().energy)
  t.gt(maxProjectiles, 0, "revolver_fired_projectiles")
  t.gt(hp0 - hp1, 0, "target_took_damage")
  t.gt(energy0 - t.world.playerInfo().energy, 0, "revolver_used_energy")
end
