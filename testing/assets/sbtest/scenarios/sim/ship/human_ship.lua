--! tier: sim
--! tags: ship, smoke
--! description: A tier 0 human ship world builds from its structure with the spawn point inside the ship
--! timeout: 600

scenario = {
  world = { type = "ship", species = "human", tier = 0 }
}

function scenario.run(t)
  local info = t.world.info()
  t.metric("world_build_s", info.buildSeconds)
  local sp = info.spawnPoint
  t.log("ship spawn", sp[1], sp[2], "size", info.size[1], info.size[2])
  t.eq(world.getProperty("invinciblePlayers"), true, "invincible_players")
  t.eq(world.getProperty("ship.species"), "human", "ship_species")
  t.check(not world.pointTileCollision(sp), "spawn_in_open_space")
  -- the ship floor is just below the spawn point
  local floorFound = false
  for dy = 0, 6 do
    if world.pointTileCollision({sp[1], sp[2] - dy}) then floorFound = true break end
  end
  t.check(floorFound, "ship_floor_below_spawn")
  local objects = world.objectQuery({sp[1] - 60, sp[2] - 30}, {sp[1] + 60, sp[2] + 30})
  t.gt(#objects, 2, "ship_objects_present")
  t.metric("ship_objects", #objects)
  t.wait(60)
end
