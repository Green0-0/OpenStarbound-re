--! tier: sim
--! tags: smoke
--! description: Arena world builds, has a solid floor and ticks for 2 seconds
--! timeout: 600

scenario = {
  world = { type = "arena", size = {256, 128}, floor = 40, material = "dirt" }
}

function scenario.run(t)
  local info = t.world.info()
  t.eq(info.type, "arena", "world_type")
  t.eq(info.size[1], 256, "world_width")
  t.eq(info.floor, 40, "floor_height")
  t.eq(world.material({128, 39}, "foreground"), "dirt", "floor_is_dirt")
  t.eq(world.material({128, 40}, "foreground"), false, "air_above_floor")
  t.check(world.pointTileCollision({128.5, 39.5}), "floor_collides")
  local start = t.tick()
  t.wait(120)
  t.eq(t.tick() - start, 120, "ticked_120")
  t.gt(info.gravity, 0, "gravity_positive")
  t.metric("gravity", info.gravity)
end
