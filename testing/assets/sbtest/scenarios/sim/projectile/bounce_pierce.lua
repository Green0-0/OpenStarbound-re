--! tier: sim
--! tags: projectile, combat
--! description: bounces and pierceCount work together: a projectile bounces off a wall, keeps its pierces and never damages an enemy twice
--! profiles: vanilla
--! timeout: 1800

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 }
}

local POWER = 10

local function spawnRow(t, xs, label)
  local sp = t.world.spawnPoint()
  local ids = {}
  for i, x in ipairs(xs) do
    ids[i] = t.world.spawnMonster("poptop", {x, sp[2] + 1}, {level = 1, aggressive = false})
    t.require(ids[i] ~= nil, label .. "_target_" .. i .. "_spawned")
  end
  t.wait(60)
  local hp = {}
  for i, id in ipairs(ids) do hp[i] = t.world.health(id)[1] end
  return ids, hp
end

local function losses(t, ids, hp0)
  local lost = {}
  for i, id in ipairs(ids) do
    lost[i] = hp0[i] - (t.world.exists(id) and t.world.health(id)[1] or 0)
  end
  return lost
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local floor = t.world.floor()

  -- Case 1: wall on the left, three enemies on the right. Fired LEFT at the wall
  -- with bounces = 1 and pierceCount = 1: bounces, comes back, hits exactly 2.
  local wallX = sp[1] - 120
  t.world.fillRect({wallX - 3, floor, wallX, floor + 12}, "foreground", "dirt")
  local ids, hp0 = spawnRow(t, {wallX + 20, wallX + 27, wallX + 34}, "case1")
  local p1 = t.world.position(ids[1])
  local start = {wallX + 10, p1[2] + 0.3}
  local bullet = t.world.spawnProjectile("sbtest_bouncer", start, {-1, 0}, {pierceCount = 1, bounces = 1, power = POWER})
  t.require(bullet ~= nil, "case1_bullet_spawned")
  local turned = false
  t.waitUntil(function()
    if not t.world.exists(bullet) then return true end
    local v = t.world.velocity(bullet)
    if v and v[1] > 1 then turned = true end
    return false
  end, 300, "case1_bullet_reaped")
  t.wait(3)
  t.check(turned, "case1_bullet_bounced_off_wall")
  local lost = losses(t, ids, hp0)
  t.near(lost[1], POWER, 0.01, "case1_first_hit_after_bounce")
  t.near(lost[2], POWER, 0.01, "case1_second_hit_pierced")
  t.near(lost[3], 0, 0.01, "case1_third_untouched")
  for _, id in ipairs(ids) do t.world.remove(id) end

  -- Case 2: two enemies, then a wall. Fired RIGHT with plenty of pierces and one
  -- bounce: passes both, bounces, passes both again on the way back. Each enemy is
  -- damaged exactly once (no repeat damage from the same projectile).
  local wall2 = sp[1] + 60
  t.world.fillRect({wall2, floor, wall2 + 3, floor + 12}, "foreground", "dirt")
  ids, hp0 = spawnRow(t, {wall2 - 22, wall2 - 14}, "case2")
  p1 = t.world.position(ids[1])
  start = {p1[1] - 8, p1[2] + 0.3}
  bullet = t.world.spawnProjectile("sbtest_bouncer", start, {1, 0}, {pierceCount = 5, bounces = 1, power = POWER, timeToLive = 2})
  t.require(bullet ~= nil, "case2_bullet_spawned")
  local returned = false
  t.waitUntil(function()
    if not t.world.exists(bullet) then return true end
    local p = t.world.position(bullet)
    local v = t.world.velocity(bullet)
    if p and v and v[1] < -1 and p[1] < start[1] then returned = true end
    return false
  end, 300, "case2_bullet_reaped")
  t.wait(3)
  t.check(returned, "case2_bullet_came_back_past_both_enemies")
  lost = losses(t, ids, hp0)
  t.near(lost[1], POWER, 0.01, "case2_first_damaged_exactly_once")
  t.near(lost[2], POWER, 0.01, "case2_second_damaged_exactly_once")

  -- Case 3: bounces = 0 with pierces left: the wall still kills the projectile.
  local probe = t.world.spawnProjectile("sbtest_bouncer", {wall2 - 6, floor + 6}, {1, 0}, {pierceCount = 5, bounces = 0, power = POWER})
  t.require(probe ~= nil, "case3_bullet_spawned")
  t.wait(30)
  t.check(not t.world.exists(probe), "case3_no_bounces_dies_on_wall")
end
