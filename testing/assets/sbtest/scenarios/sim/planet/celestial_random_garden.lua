--! tier: sim
--! tags: planet, worldgen
--! description: A garden world picked from the generated universe (celestial database) builds and has day/night
--! timeout: 600

scenario = {
  -- coordinate = "CelestialWorld:x:y:z:planet" for an exact world; without it a
  -- world of planetType is picked deterministically from the run seed
  world = { type = "celestial", planetType = "garden", noMonsters = true }
}

function scenario.run(t)
  local info = t.world.info()
  t.log("coordinate", info.coordinate, "spawn", info.spawnPoint[1], info.spawnPoint[2])
  t.metric("world_build_s", info.buildSeconds)
  t.check(type(info.coordinate) == "string" and info.coordinate:find("^CelestialWorld:") ~= nil, "has_coordinate", tostring(info.coordinate))
  t.eq(world.type(), "garden", "world_is_garden")
  t.check(not world.pointTileCollision(info.spawnPoint), "spawn_not_in_terrain")
  t.gt(info.dayLength, 0, "has_day_cycle")
  -- time of day control
  t.world.setTimeOfDay(0.5)
  t.wait(1)
  local tod = t.world.info().timeOfDay / info.dayLength
  t.near(tod, 0.5, 0.01, "setTimeOfDay_noon")
  t.wait(60)
end
