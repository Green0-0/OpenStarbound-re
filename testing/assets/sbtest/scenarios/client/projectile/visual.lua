--! tier: client
--! tags: projectile
--! description: Spawns a projectile server-side and screenshots it mid-flight
--! timeout: 900

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  local p = c.position()
  -- Fixed camera so the projectile crosses a known frame.
  c.setCamera({ p[1], p[2] + 4 })
  t.wait(10)
  local name = t.param("projectile", "fireball")
  local id = t.world.spawnProjectile(name, { p[1] - 12, p[2] + 5 }, { 1, 0 }, { speed = 15, timeToLive = 5 })
  t.require(type(id) == "number" and id ~= 0, "projectile_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 60, "projectile_on_client"), "projectile_replicated")
  local pos0 = world.entityPosition(id)
  t.wait(t.param("delay", 30))
  t.check(world.entityExists(id), "projectile_still_alive")
  local pos1 = world.entityPosition(id)
  if pos0 and pos1 then
    t.metric("travel_tiles", pos1[1] - pos0[1])
    t.gt(pos1[1] - pos0[1], 2, "projectile_moved")
  end
  local shot = c.screenshot("projectile_midflight", { settle = 1, ui = false })
  c.checkNotBlank(shot, "projectile_shot_not_blank")
  c.setCamera(nil)
end
