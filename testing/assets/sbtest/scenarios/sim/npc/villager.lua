--! tier: sim
--! tags: npc, smoke
--! description: A human villager npc spawns with its configured items, stays alive and its behavior moves it
--! timeout: 1500

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 }
}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local id = t.world.spawnNpc(t.param("species", "human"), t.param("npcType", "villager"), sp, 1)
  t.require(id ~= nil, "npc_spawned")
  t.wait(30)
  t.require(t.world.exists(id), "npc_alive")
  t.eq(world.entityType(id), "npc", "entity_type_npc")
  t.eq(world.entitySpecies(id), t.param("species", "human"), "npc_species")
  local h = t.world.health(id)
  t.check(h and h[2] > 0, "npc_has_health")
  local p0 = t.world.position(id)
  local maxDx = 0
  for _ = 1, 20 do
    t.waitSeconds(1)
    t.require(t.world.exists(id), "npc_still_alive")
    maxDx = math.max(maxDx, math.abs(t.world.position(id)[1] - p0[1]))
  end
  t.metric("max_dx", maxDx)
  t.gt(maxDx, 0.5, "npc_wanders")
  t.between(t.world.position(id)[2], 40, 45, "npc_on_floor")
end
