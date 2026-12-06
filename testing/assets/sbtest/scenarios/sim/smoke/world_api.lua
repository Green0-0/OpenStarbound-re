--! tier: sim
--! tags: smoke
--! description: t.world helpers (tiles, entity queries, damage, kill) behave as documented
--! profiles: vanilla
--! timeout: 900

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 }
}

function scenario.run(t)
  -- tiles
  t.world.fillRect({90, 30, 95, 33}, "foreground", "cobblestone")
  t.eq(world.material({92, 31}, "foreground"), "cobblestone", "fillRect_sets_material")
  t.world.clearRect({90, 30, 95, 33})
  t.eq(world.material({92, 31}, "foreground"), false, "clearRect_clears")
  t.world.setTile({100, 29}, "foreground", nil)
  t.eq(world.material({100, 29}, "foreground"), false, "setTile_nil_clears")
  t.world.setTile({100, 29}, "foreground", "dirt")

  -- entities: item drop, query, remove
  local sp = t.world.spawnPoint()
  local item = t.world.spawnItem("money", {sp[1], sp[2] + 3}, 5)
  t.require(item ~= nil, "spawnItem_returns_id")
  t.wait(2)
  local found = t.world.entities({sp[1] - 5, sp[2] - 5, sp[1] + 5, sp[2] + 10}, {"itemDrop"})
  t.check(#found >= 1, "entities_finds_item", "found " .. #found)
  t.check(t.world.remove(item), "remove_item")
  t.wait(2)
  t.check(not t.world.exists(item), "item_gone")

  -- monster health / damage / kill
  local m = t.world.spawnMonster("poptop", {sp[1] + 10, sp[2]}, {level = 1})
  t.require(m ~= nil, "spawnMonster_returns_id")
  t.wait(10)
  local h = t.world.health(m)
  t.require(h ~= nil and h[2] > 0, "monster_has_health")
  local r = t.world.damage(m, 5)
  t.check(r.applied, "damage_applied")
  t.wait(2)
  t.near(t.world.health(m)[1], h[1] - 5, 0.01, "damage_exact_ignoresdef")
  t.check(t.world.kill(m), "kill_returns_true")
  t.waitUntil(function() return not t.world.exists(m) end, 300, "monster_removed_after_kill")

  t.metric("entity_count", t.world.entityCount())
end
