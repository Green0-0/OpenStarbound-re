--! tier: client
--! tags: multiplayer
--! description: Tier 6: client joins a running starbound_server (config "connect"), reaches the arena, walks and screenshots
--! timeout: 1800
--! slow: true

-- Needs the runner to start dist/starbound_server with the same asset sources
-- (including testing/assets) and to put "connect": "host:port" in the client
-- config. t.world is not available here (the server is out of process).

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  local info = c.worldInfo()
  t.require(info ~= nil, "in_world")
  t.check(info.singleplayer == false, "connected_to_remote_server", info)
  t.check(string.find(info.id, "sbtest_client_arena", 1, true) ~= nil, "arena_world", info.id)
  t.require(c.waitGrounded(600), "grounded")
  local x0 = c.position()[1]
  c.move("right", 45)
  c.waitGrounded(200)
  t.metric("walk_dx", c.position()[1] - x0)
  t.gt(c.position()[1] - x0, 3, "walked_on_server")
  local ok = pcall(function() t.world.health(c.playerId()) end)
  t.check(not ok, "t_world_unavailable_in_multiplayer")
  local shot = c.screenshot("multiplayer_arena", { stable = true })
  c.checkNotBlank(shot, "mp_shot_not_blank")
end
