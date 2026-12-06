--! tier: sim
--! tags: planet, worldgen
--! description: A small garden planet generates; spawn point is on the surface and terrain/biome look sane
--! profiles: vanilla
--! timeout: 600

scenario = {
  world = { type = "planet", planetType = "garden", size = "small", seed = 1234, noMonsters = true }
}

function scenario.run(t)
  local info = t.world.info()
  t.eq(info.type, "planet", "world_type")
  t.metric("world_build_s", info.buildSeconds)
  t.log("size", info.size[1], info.size[2], "spawn", info.spawnPoint[1], info.spawnPoint[2])
  t.gt(info.size[1], 1000, "world_width_plausible")
  local wp = info.worldParameters or {}
  t.eq(wp.typeName, "garden", "planet_type_is_garden")
  t.check(wp.primaryBiome ~= nil, "has_primary_biome", tostring(wp.primaryBiome))
  t.eq(world.type(), "garden", "world_type_api")

  local sp = info.spawnPoint
  -- spawn in open air, solid ground within a few tiles below
  t.check(not world.pointTileCollision(sp), "spawn_not_inside_terrain")
  local ground
  for dy = 0, 20 do
    if world.pointTileCollision({sp[1], sp[2] - dy}) then ground = sp[2] - dy break end
  end
  t.check(ground ~= nil, "ground_below_spawn")
  t.near(world.surfaceLevel(), sp[2], 200, "spawn_near_surface_level")

  -- Sample a band of columns around spawn. The engine's player-start search is not seeded,
  -- so spawn moves between runs of the same world; a single column can land in a cave.
  local solid, below, airAbove, above = 0, 0, 0, 0
  for dx = -48, 48, 8 do
    for y = math.floor(sp[2]) - 60, math.floor(sp[2]) - 10, 5 do
      below = below + 1
      if world.material({sp[1] + dx, y}, "foreground") then solid = solid + 1 end
    end
    for y = math.floor(sp[2]) + 20, math.floor(sp[2]) + 60, 5 do
      above = above + 1
      if not world.material({sp[1] + dx, y}, "foreground") then airAbove = airAbove + 1 end
    end
  end
  t.metric("underground_solid_fraction", solid / below)
  t.metric("sky_air_fraction", airAbove / above)
  -- caves are common on gardens (observed 0.5-0.76); a void/broken generator gives ~0
  t.gt(solid / below, 0.3, "underground_has_terrain")
  t.gt(airAbove / above, 0.6, "sky_is_mostly_air")
  t.gt(world.gravity(sp), 0, "planet_gravity")
  t.wait(120)
end
