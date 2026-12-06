--! tier: client
--! tags: smoke
--! description: Boots into the flat test arena, checks the player is alive in the world and takes a screenshot
--! timeout: 600

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local info = t.client.worldInfo()
  t.require(info ~= nil, "in_world", "no world client")
  t.check(string.find(info.id, "sbtest_client_arena", 1, true) ~= nil, "arena_world", info.id)

  t.client.waitGrounded(300)
  local p = t.client.player()
  t.check(p.health > 0, "player_alive", p.health)
  t.check(world.entityExists(p.id), "player_entity_exists")
  t.metric("spawn_x", p.position[1])
  t.metric("spawn_y", p.position[2])

  local shot = t.client.screenshot("arena", { stable = true })
  t.client.checkNotBlank(shot, "arena_not_blank")
  local worldOnly = t.client.screenshot("arena_noui", { ui = false })
  t.client.checkNotBlank(worldOnly, "arena_noui_not_blank")
end
