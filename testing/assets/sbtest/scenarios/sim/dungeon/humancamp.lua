--! tier: sim
--! tags: dungeon, worldgen, smoke
--! description: A vanilla dungeon (humancamp) places into an arena and creates tiles and objects
--! timeout: 600

scenario = {
  world = { type = "dungeon", dungeon = "humancamp", size = {512, 256}, floor = 80 }
}

function scenario.run(t)
  local info = t.world.info()
  t.metric("world_build_s", info.buildSeconds)
  t.wait(10)
  local cx = info.size[1] / 2
  local objects = world.objectQuery({cx - 100, 40}, {cx + 100, 200})
  t.log("objects near dungeon", #objects)
  t.gt(#objects, 3, "dungeon_objects_placed")
  local names = {}
  for _, id in ipairs(objects) do names[world.entityName(id) or "?"] = true end
  local list = {}
  for k in pairs(names) do table.insert(list, k) end
  table.sort(list)
  t.log("object types:", table.concat(list, ","))
  t.metric("dungeon_objects", #objects)
  t.wait(60)
end
