--! tier: sim
--! tags: combat, item, monster, reweapon, traits
--! description: Rare traits: fear on the first hit only (walker and flyer run away for 2 s), slow 20% per stack (1 per second, max 3, gone 2 s after the last hit), freeze 0.5 s (once per 2 s); bosses immune to all three
--! timeout: 4800
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local FREE = { pinned = false }
local BOSS = { pinned = false, stats = { reBoss = 1 }, label = "boss" }

-- Hits a free-standing poptop once and returns it, its x before the hit and its speed 1 s later.
local function fleeSpeed(t, home, label)
  RT.home(t)
  local m = RT.target(t, home, 3, { pinned = false, label = label })
  local x0 = t.world.position(m)[1]
  RT.tap(t, t.world.position(m), 12)
  t.eq(#RT.direct(m), 1, label .. "_hit")
  t.check(RT.hasEffect(t, m, "re_trait_fear"), label .. "_feared_by_the_first_hit")
  t.gt(t.world.resource(m, "stunned") or 0, 0, label .. "_behaviour_suspended")
  t.wait(48)   -- 1 s after the hit
  local v = t.world.velocity(m)[1]
  return m, x0, v
end

function scenario.run(t)
  local home = RT.home(t)

  -- ---------------------------------------------------------------- fear
  RT.equip(t, "re_ref_sword", { "fear" })
  local m, x0, v1 = fleeSpeed(t, home, "fear")
  t.metric("flee_speed", v1)
  -- away from the player (to the right) at its own run speed (poptop: 5)
  t.near(v1, 5, 0.4, "feared_monster_runs_away_at_run_speed")
  t.wait(40)   -- 1.7 s after the hit
  t.check(RT.hasEffect(t, m, "re_trait_fear"), "fear_lasts")
  t.gt(t.world.position(m)[1] - x0, 5, "feared_monster_moved_away")
  t.wait(35)   -- 2.3 s after the hit
  t.check(not RT.hasEffect(t, m, "re_trait_fear"), "fear_ends_after_2s")
  t.metric("flee_distance", t.world.position(m)[1] - x0)
  -- only the first hit: walk up to it and hit it again
  local mp = t.world.position(m)
  t.world.playerSetPosition({ mp[1] - 3, home[2] })
  t.wait(6)
  RT.tap(t, t.world.position(m), 12)
  t.eq(#RT.direct(m), 2, "second_hit_landed")
  t.check(not RT.hasEffect(t, m, "re_trait_fear"), "fear_only_on_the_first_hit")
  RT.remove(t, m)
  RT.home(t)

  local boss = RT.target(t, home, 3, BOSS)
  RT.tap(t, t.world.position(boss), 12)
  t.eq(#RT.direct(boss), 1, "boss_hit")
  t.check(not RT.hasEffect(t, boss, "re_trait_fear"), "bosses_immune_to_fear")
  RT.remove(t, boss)

  -- a flyer flees through the air (shot with the gun; it moves, so allow a few tries)
  RT.equip(t, "re_ref_gun", { "fear" })
  local bat = RT.target(t, home, 7, { type = "batong", dy = 5, pinned = false, label = "flyer" })
  local hit = false
  for _ = 1, 5 do
    local aim = t.world.position(bat)
    t.world.playerAim(aim)
    t.wait(2)
    t.world.playerFire("primary", 2, aim)
    t.wait(8)
    if #RT.direct(bat) > 0 then
      hit = true
      break
    end
    t.wait(25)
  end
  t.check(hit, "flyer_hit")
  if hit then
    t.check(RT.hasEffect(t, bat, "re_trait_fear"), "flyer_feared")
    local pp = t.world.playerInfo().position
    local p0 = t.world.position(bat)
    local d0 = world.magnitude(p0, pp)
    t.wait(60)
    local d1 = world.magnitude(t.world.position(bat), pp)
    t.metric("flyer_flee_distance", d1 - d0)
    t.gt(d1 - d0, 4, "feared_flyer_flies_away")
  end
  RT.remove(t, bat)

  -- ---------------------------------------------------------------- slow
  RT.equip(t, "re_ref_sword", { "fear", "slow" })
  local m2, _, v2 = fleeSpeed(t, home, "slowed")
  t.near(t.world.stat(m2, "reSlow"), 0.2, 0.0001, "one_slow_stack_is_20_percent")
  t.metric("slowed_flee_speed", v2)
  t.near(v2 / v1, 0.8, 0.05, "slowed_monster_moves_20_percent_slower")
  RT.remove(t, m2)
  RT.home(t)

  RT.equip(t, "re_ref_sword", { "slow" })
  local tank = RT.target(t, home, 3)
  RT.tap(t, t.world.position(tank), 53)
  t.near(t.world.stat(tank, "reSlow"), 0.2, 0.0001, "slow_first_stack")
  t.check(RT.hasEffect(t, tank, "re_slow"), "re_slow_effect_active")
  -- second swing lands 0.93 s after the first: no new stack yet
  RT.tap(t, t.world.position(tank), 72)
  t.eq(#RT.direct(tank), 2, "second_swing_hit")
  t.near(t.world.stat(tank, "reSlow"), 0.2, 0.0001, "slow_at_most_one_stack_per_second")
  RT.tap(t, t.world.position(tank), 72)
  t.near(t.world.stat(tank, "reSlow"), 0.4, 0.0001, "slow_second_stack")
  RT.tap(t, t.world.position(tank), 72)
  t.near(t.world.stat(tank, "reSlow"), 0.6, 0.0001, "slow_third_stack")
  RT.tap(t, t.world.position(tank), 72)
  t.eq(#RT.direct(tank), 5, "five_swings_hit")
  t.near(t.world.stat(tank, "reSlow"), 0.6, 0.0001, "slow_caps_at_3_stacks")
  -- the last hit was ~66 ticks ago
  t.wait(30)   -- 1.6 s
  t.near(t.world.stat(tank, "reSlow"), 0.6, 0.0001, "slow_holds_within_2s")
  t.wait(50)   -- 2.4 s
  t.near(t.world.stat(tank, "reSlow"), 0, 0.0001, "slow_all_stacks_gone_2s_after_the_last_hit")
  t.check(not RT.hasEffect(t, tank, "re_slow"), "re_slow_effect_gone")
  RT.remove(t, tank)

  boss = RT.target(t, home, 3, BOSS)
  RT.tap(t, t.world.position(boss), 12)
  t.eq(#RT.direct(boss), 1, "boss_hit_slow")
  t.near(t.world.stat(boss, "reSlow"), 0, 0.0001, "bosses_immune_to_slow")
  t.check(not RT.hasEffect(t, boss, "re_slow"), "boss_has_no_slow_effect")
  RT.remove(t, boss)
  t.wait(50)

  -- ---------------------------------------------------------------- freeze
  RT.equip(t, "re_ref_sword", { "freeze" })
  local free = RT.target(t, home, 3, FREE)
  RT.tap(t, t.world.position(free), 12)
  t.eq(#RT.direct(free), 1, "freeze_swing_hit")
  t.check(RT.hasEffect(t, free, "re_trait_freeze"), "hit_enemy_is_frozen")
  t.gt(t.world.resource(free, "stunned") or 0, 0, "frozen_enemy_cannot_act")
  t.near(t.world.velocity(free)[1], 0, 0.05, "frozen_enemy_does_not_move")
  t.wait(15)   -- 0.35 s after the hit
  t.check(RT.hasEffect(t, free, "re_trait_freeze"), "freeze_lasts")
  t.wait(20)   -- 0.68 s
  t.check(not RT.hasEffect(t, free, "re_trait_freeze"), "freeze_ends_after_half_a_second")
  RT.remove(t, free)
  t.wait(20)

  tank = RT.target(t, home, 3)
  RT.tap(t, t.world.position(tank), 12)
  t.check(RT.hasEffect(t, tank, "re_trait_freeze"), "tank_frozen")
  t.wait(41)
  -- 0.93 s later: inside the 2 s internal cooldown
  RT.tap(t, t.world.position(tank), 12)
  t.eq(#RT.direct(tank), 2, "second_freeze_swing_hit")
  t.check(not RT.hasEffect(t, tank, "re_trait_freeze"), "freeze_at_most_once_per_2s")
  t.wait(60)
  -- 2.18 s after the first freeze
  RT.tap(t, t.world.position(tank), 12)
  t.eq(#RT.direct(tank), 3, "third_freeze_swing_hit")
  t.check(RT.hasEffect(t, tank, "re_trait_freeze"), "freezes_again_after_2s")
  RT.remove(t, tank)

  boss = RT.target(t, home, 3, BOSS)
  RT.tap(t, t.world.position(boss), 12)
  t.eq(#RT.direct(boss), 1, "boss_hit_freeze")
  t.check(not RT.hasEffect(t, boss, "re_trait_freeze"), "bosses_immune_to_freeze")
end
