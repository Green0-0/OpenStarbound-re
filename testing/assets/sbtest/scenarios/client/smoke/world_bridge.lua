--! tier: client
--! tags: smoke
--! description: Every [host] t.world helper works through the client's in-process server bridge (tiles, liquids, time, stats, damage) and the result is visible client-side
--! timeout: 900

-- Guards the client <-> server bridge: t.world here must behave like the sim tier's.
scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  t.client.waitGrounded(300)
  local p = t.client.position()
  local bx, by = math.floor(p[1]) + 6, math.floor(p[2])

  -- worldInfo comes from the shared C++ host callbacks
  local info = t.world.info()
  t.require(type(info) == "table" and info.size ~= nil, "server_world_info", info)

  -- tiles: build a 3x3 block next to the player, then read it back on the server
  local n = t.world.fillRect({ bx, by, bx + 3, by + 3 }, "foreground", "cobblestone")
  t.eq(n, 9, "fill_rect_count")
  t.eq(t.world.material({ bx + 1, by + 1 }, "foreground"), "cobblestone", "server_tile_set")
  t.check(t.world.setTile({ bx + 1, by + 1 }, "foreground", "empty"), "set_tile_clear")
  t.eq(t.world.material({ bx + 1, by + 1 }, "foreground"), false, "server_tile_cleared")

  -- ...and the client world sees the change after replication
  local seen = t.waitUntil(function()
    return world.material({ bx, by }, "foreground") == "cobblestone"
  end, 120, "client_sees_server_tiles")
  t.check(seen, "tiles_replicated")

  -- time of day (arena instance worlds may have no day cycle: only check it does not error)
  local ok, err = pcall(t.world.setTimeOfDay, 0.5)
  t.check(ok, "set_time_of_day_callable", err)

  -- status / damage path through the shared callbacks
  local id = t.world.spawnMonster("poptop", { p[1] - 8, p[2] + 2 }, { level = 1, aggressive = false })
  t.require(id ~= nil, "monster_spawned")
  t.wait(10)
  local hp0 = t.world.health(id)
  t.require(hp0 ~= nil, "monster_health")
  t.check(t.world.stat(id, "maxHealth") ~= nil, "stat_readable")
  local r = t.world.damage(id, 5)
  t.check(r and r.applied, "damage_applied")
  t.wait(5)
  local hp1 = t.world.health(id)
  t.check(hp1 ~= nil and hp1[1] < hp0[1], "damage_lowered_health", { before = hp0, after = hp1 })

  t.world.fillRect({ bx, by, bx + 3, by + 3 }, "foreground", "empty")
end
