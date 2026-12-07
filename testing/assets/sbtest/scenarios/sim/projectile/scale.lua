--! tier: sim
--! tags: projectile, combat
--! description: Projectile scale 2 doubles the reach of the damage poly, and child projectiles inherit the scale
--! profiles: vanilla
--! timeout: 1800

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 }
}

-- sbtest_area: stationary, damagePoly is a square reaching 3 tiles from its centre.
-- A poptop is 1.3125 tiles wide from its centre. At DISTANCE tiles the unscaled poly
-- ends 1.7 tiles short of the monster, the scale 2 poly (6 tiles) overlaps it.
local DISTANCE = 6
local POWER = 10

local function shot(t, x, projectileType, params, label)
  local sp = t.world.spawnPoint()
  local target = t.world.spawnMonster("poptop", {x, sp[2] + 1}, {level = 1, aggressive = false})
  t.require(target ~= nil, label .. "_target_spawned")
  t.wait(60)
  local hp0 = t.world.health(target)[1]
  local tp = t.world.position(target)
  params.power = POWER
  local id = t.world.spawnProjectile(projectileType, {tp[1] - DISTANCE, tp[2] + 1}, {1, 0}, params)
  t.require(id ~= nil, label .. "_projectile_spawned")
  t.wait(40)
  local lost = hp0 - t.world.health(target)[1]
  t.world.remove(target)
  t.wait(2)
  return lost
end

function scenario.run(t)
  local sp = t.world.spawnPoint()

  local lost = shot(t, sp[1] - 60, "sbtest_area", {}, "scale1")
  t.near(lost, 0, 0.01, "unscaled_poly_does_not_reach")

  lost = shot(t, sp[1] - 30, "sbtest_area", {scale = 2}, "scale2")
  t.near(lost, POWER, 0.01, "scale_2_poly_reaches_and_hits_once")

  lost = shot(t, sp[1], "sbtest_area", {scale = 1.2}, "scale1_2")
  t.near(lost, 0, 0.01, "scale_1_2_poly_still_short")

  -- sbtest_spawner deals no damage itself and spawns one sbtest_area when it dies
  lost = shot(t, sp[1] + 30, "sbtest_spawner", {}, "child1")
  t.near(lost, 0, 0.01, "unscaled_child_does_not_reach")

  lost = shot(t, sp[1] + 60, "sbtest_spawner", {scale = 2}, "child2")
  t.near(lost, POWER, 0.01, "child_inherits_scale_2")

  lost = shot(t, sp[1] + 90, "sbtest_spawner", {scale = 2, actionOnReap = {
      {action = "projectile", type = "sbtest_area", inheritDamageFactor = 1.0, inheritScale = false}
    }}, "child_optout")
  t.near(lost, 0, 0.01, "inheritScale_false_child_not_scaled")
end
