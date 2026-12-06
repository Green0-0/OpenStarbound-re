--! tier: sim
--! tags: instance, worldgen
--! description: The outpost instance world builds from instance_worlds.config with objects and npcs
--! timeout: 1200

scenario = {
  world = { type = "instance", name = "outpost" }
}

function scenario.run(t)
  local info = t.world.info()
  t.metric("world_build_s", info.buildSeconds)
  local sp = info.spawnPoint
  t.log("outpost spawn", sp[1], sp[2])
  t.check(not world.pointTileCollision(sp), "spawn_in_open_space")
  t.wait(300)
  local objects = world.objectQuery({sp[1] - 300, sp[2] - 100}, {sp[1] + 300, sp[2] + 100})
  t.gt(#objects, 20, "outpost_objects_present")
  local npcs = world.npcQuery({sp[1] - 200, sp[2] - 100}, {sp[1] + 200, sp[2] + 100})
  t.metric("outpost_objects", #objects)
  t.metric("outpost_npcs", #npcs)
  t.gt(#npcs, 0, "outpost_has_npcs")
end
