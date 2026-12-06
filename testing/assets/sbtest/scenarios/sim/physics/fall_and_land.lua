--! tier: sim
--! tags: physics, smoke
--! description: An item drop falls under world gravity, lands on the floor and does not pass through it
--! timeout: 900

scenario = {
  world = { type = "arena", size = {200, 200}, floor = 40 }
}

function scenario.run(t)
  local info = t.world.info()
  local g = info.gravity
  local height = t.param("height", 30)
  local x = info.spawnPoint[1]
  local id = t.world.spawnItem("dirtmaterial", {x, 40 + height}, 1)
  t.require(id ~= nil, "item_spawned")
  t.wait(1)
  local y0 = t.world.position(id)[2]

  local landedTick
  local start = t.tick()
  local minY = y0
  local lastY
  t.waitUntil(function()
    local p = t.world.position(id)
    if not p then return false end
    minY = math.min(minY, p[2])
    -- resting = no vertical movement since the previous tick
    if lastY and math.abs(p[2] - lastY) < 0.001 and p[2] < 42 then
      landedTick = t.tick() - 1
      return true
    end
    lastY = p[2]
    return false
  end, 600, "item_landed")
  t.require(landedTick ~= nil, "landed")
  local fallSeconds = (landedTick - start) / 60
  t.metric("fall_seconds", fallSeconds)
  t.metric("gravity", g)
  -- the item must rest on top of the floor, never below it
  t.gt(minY, 39.9, "never_below_floor")
  t.between(t.world.position(id)[2], 40, 41.5, "rests_on_floor")
  -- Free fall bound: can not land faster than an unhindered fall under g.
  local ideal = math.sqrt(2 * (y0 - 40.5) / g)
  t.log("ideal free fall seconds", ideal, "measured", fallSeconds)
  t.gt(fallSeconds, ideal * 0.9, "not_faster_than_free_fall")
  t.lt(fallSeconds, ideal * 3, "falls_at_plausible_speed")

  -- Gravity scaling: same drop under half gravity takes longer.
  t.world.setGravity(g / 2)
  local id2 = t.world.spawnItem("dirtmaterial", {x + 20, 40 + height}, 1)
  local start2 = t.tick()
  local lastY2
  t.waitUntil(function()
    local p = t.world.position(id2)
    if p and lastY2 and math.abs(p[2] - lastY2) < 0.001 and p[2] < 42 then return true end
    lastY2 = p and p[2]
    return false
  end, 900, "item2_landed")
  local fall2 = (t.tick() - start2) / 60
  t.metric("fall_seconds_half_gravity", fall2)
  t.gt(fall2, fallSeconds * 1.15, "half_gravity_falls_slower")
end
