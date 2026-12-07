--! tier: sim
--! tags: projectile, combat
--! description: pierceCount N damages exactly N+1 enemies in a line, each once; legacy piercing=true stays infinite
--! profiles: vanilla
--! timeout: 1800

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 }
}

local SPACING = 7
local TARGETS = 4
local POWER = 10

-- Spawns TARGETS poptops in a row starting at x, fires one sbtest_piercer along the
-- row and returns how much health each of them lost (in row order).
local function volley(t, x, params, label)
  local sp = t.world.spawnPoint()
  local targets = {}
  for i = 1, TARGETS do
    local id = t.world.spawnMonster("poptop", {x + (i - 1) * SPACING, sp[2] + 1}, {level = 1, aggressive = false})
    t.require(id ~= nil, label .. "_target_" .. i .. "_spawned")
    targets[i] = id
  end
  t.wait(60) -- land

  local hp0 = {}
  for i, id in ipairs(targets) do hp0[i] = t.world.health(id)[1] end
  local first = t.world.position(targets[1])

  params.power = POWER
  local bullet = t.world.spawnProjectile("sbtest_piercer", {first[1] - 6, first[2] + 0.3}, {1, 0}, params)
  t.require(bullet ~= nil, label .. "_bullet_spawned")
  t.waitUntil(function() return not t.world.exists(bullet) end, 240, label .. "_bullet_reaped")
  t.wait(3)

  local lost, hits = {}, 0
  for i, id in ipairs(targets) do
    lost[i] = hp0[i] - (t.world.exists(id) and t.world.health(id)[1] or 0)
    if lost[i] > 0.01 then hits = hits + 1 end
  end
  for _, id in ipairs(targets) do t.world.remove(id) end
  t.wait(2)
  return lost, hits
end

function scenario.run(t)
  local sp = t.world.spawnPoint()

  -- pierceCount = 0: counted mode, stops at the first enemy
  local lost, hits = volley(t, sp[1] - 150, {pierceCount = 0}, "pierce0")
  t.eq(hits, 1, "pierce0_hits_exactly_1")
  t.near(lost[1], POWER, 0.01, "pierce0_first_takes_power")

  -- pierceCount = 2: passes through two enemies, the third hit stops it
  lost, hits = volley(t, sp[1] - 100, {pierceCount = 2}, "pierce2")
  t.metric("pierce2_hits", hits)
  t.eq(hits, 3, "pierce2_hits_exactly_3")
  for i = 1, 3 do t.near(lost[i], POWER, 0.01, "pierce2_target_" .. i .. "_hit_once") end
  t.near(lost[4], 0, 0.01, "pierce2_fourth_untouched")

  -- pierceCount = -1: infinite
  lost, hits = volley(t, sp[1] - 50, {pierceCount = -1}, "pierceinf")
  t.eq(hits, TARGETS, "pierce_negative_hits_all")
  for i = 1, TARGETS do t.near(lost[i], POWER, 0.01, "pierceinf_target_" .. i .. "_hit_once") end

  -- legacy flag: piercing = true is still infinite
  lost, hits = volley(t, sp[1], {piercing = true}, "legacy")
  t.eq(hits, TARGETS, "legacy_piercing_hits_all")

  -- no key at all: vanilla non-piercing, the first enemy stops it
  lost, hits = volley(t, sp[1] + 50, {}, "vanilla")
  t.eq(hits, 1, "vanilla_default_hits_1")

  -- two enemies touched within one tick (speed 600 = 10 tiles/tick, 3 tiles apart):
  -- counted piercing still only hits pierceCount + 1, nearest first
  local a = t.world.spawnMonster("poptop", {sp[1] + 100, sp[2] + 1}, {level = 1, aggressive = false})
  local b = t.world.spawnMonster("poptop", {sp[1] + 103, sp[2] + 1}, {level = 1, aggressive = false})
  t.require(a ~= nil and b ~= nil, "sametick_targets_spawned")
  t.wait(60)
  local pa, pb = t.world.position(a), t.world.position(b)
  local near, far = a, b
  if pb[1] < pa[1] then near, far = b, a end
  local np = t.world.position(near)
  local hpNear, hpFar = t.world.health(near)[1], t.world.health(far)[1]
  local fast = t.world.spawnProjectile("sbtest_piercer", {np[1] - 4, np[2] + 0.3}, {1, 0}, {pierceCount = 0, power = POWER, speed = 600})
  t.require(fast ~= nil, "sametick_bullet_spawned")
  t.wait(20)
  t.near(hpNear - t.world.health(near)[1], POWER, 0.01, "sametick_nearest_hit")
  t.near(hpFar - t.world.health(far)[1], 0, 0.01, "sametick_second_not_hit")
end
