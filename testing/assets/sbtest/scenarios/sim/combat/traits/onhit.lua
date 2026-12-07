--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: On-hit traits: DOT 30% of the hit over 5 s (stacks, attributed to the attacker, kills count, no recursion), chain to nearby enemies for 50% (targeted, no recursion, never the original target), mark for 5 s, light trait weapon works
--! timeout: 3600
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local B = RT.SWORD_BASIC

function scenario.run(t)
  local home = RT.home(t)
  local pid = t.world.playerId()
  local maxHealth = t.world.playerInfo().maxHealth

  -- ---------------------------------------------------------------- DOT + mark
  RT.equip(t, "re_ref_sword", { "dot", "mark" })
  local tank = RT.target(t, home, 3)
  local hp0 = t.world.health(tank)[1]
  local r = RT.hit(t, tank, 20)
  t.require(r ~= nil, "dot_swing_hit")
  t.near(r.damage, B, 0.001, "direct_hit_damage")
  t.check(RT.hasEffect(t, tank, "re_trait_mark"), "hit_enemy_is_marked")
  t.wait(220)   -- 4 s after the hit
  t.check(RT.hasEffect(t, tank, "re_trait_mark"), "mark_still_there_after_4s")
  t.wait(100)   -- 5.7 s after the hit
  t.check(not RT.hasEffect(t, tank, "re_trait_mark"), "mark_gone_after_5s")
  local ticks = RT.tagged(tank, "dot")
  t.eq(#ticks, 10, "dot_ten_ticks_over_5s")
  local total = 0
  for _, tick in ipairs(ticks) do total = total + tick.damage end
  t.near(total, B * 0.3, 0.001, "dot_total_30_percent_of_the_hit")
  t.near(ticks[1].damage, B * 0.03, 0.0001, "dot_tick_is_3_percent_of_the_hit")
  t.eq(ticks[1].sourceEntityId, pid, "dot_attributed_to_the_attacker")
  t.eq(ticks[1].damageType, "IgnoresDef", "dot_ignores_armour")
  t.check(ticks[1].sourceData.noProc == true and ticks[1].sourceData.onHit == nil, "dot_ticks_carry_no_on_hit_effects")
  t.near(hp0 - t.world.health(tank)[1], B * 1.3, 0.001, "target_lost_hit_plus_dot")

  -- stacks: two hits one second apart run two independent DOTs
  RT.tap(t, t.world.position(tank), 60)
  RT.tap(t, t.world.position(tank), 60)
  t.eq(#RT.direct(tank), 3, "two_more_swings_hit")
  t.wait(330)
  t.eq(#RT.tagged(tank, "dot"), 30, "dot_stacks_each_hit_has_its_own_10_ticks")
  t.near(hp0 - t.world.health(tank)[1], 3 * B * 1.3, 0.002, "target_lost_three_hits_plus_three_dots")
  RT.remove(t, tank)

  -- a DOT kill counts as the attacker's kill: heal-on-kill triggers
  RT.equip(t, "re_ref_sword", { "dot", "kill_heal" })
  t.world.damage(pid, maxHealth * 0.5)
  t.wait(5)
  local h0 = t.world.playerInfo().health
  -- 6.75 health: survives the 5.75 hit with 1.0, the DOT (0.1725 per tick) finishes it at the 6th tick
  local prey = RT.target(t, home, 3, { health = 15, label = "prey" })
  t.near(t.world.health(prey)[1], 6.75, 0.001, "prey_health")
  r = RT.hit(t, prey, 30)
  t.require(r ~= nil, "prey_hit")
  t.check(t.world.exists(prey) and t.world.health(prey)[1] > 0, "prey_survives_the_hit")
  t.near(t.world.playerInfo().health, h0, 0.001, "no_heal_before_the_kill")
  t.wait(240)
  t.check(not t.world.exists(prey) or t.world.health(prey)[1] <= 0, "dot_killed_the_prey")
  t.near(t.world.playerInfo().health - h0, maxHealth * 0.2, 0.001, "dot_kill_counts_for_the_attacker")
  t.wait(30)

  -- ---------------------------------------------------------------- chain
  RT.equip(t, "re_ref_gun", { "chain" })
  -- A is shot; B and C are 4 and 7 blocks behind it (range 8), D is 12 behind (out of range)
  local a = RT.target(t, home, 6, { settle = 0, label = "chain_a" })
  local b = RT.target(t, home, 10, { settle = 0, label = "chain_b" })
  local c = RT.target(t, home, 13, { settle = 0, label = "chain_c" })
  local d = RT.target(t, home, 18, { settle = 30, label = "chain_d" })
  local aim = t.world.position(a)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire("primary", 2, aim)
  t.wait(40)
  local ra = RT.requests(a)
  t.eq(#ra, 1, "original_target_hit_exactly_once")
  t.near(ra[1].damage, RT.GUN_SHOT, 0.001, "shot_damage")
  for label, id in pairs({ b = b, c = c }) do
    local list = RT.requests(id)
    t.eq(#list, 1, "chain_" .. label .. "_hit_exactly_once")
    if list[1] then
      t.near(list[1].damage, RT.GUN_SHOT * 0.5, 0.001, "chain_" .. label .. "_takes_50_percent")
      t.check(list[1].sourceData.noProc == true and list[1].sourceData.tag == "chain" and list[1].sourceData.only == id,
        "chain_" .. label .. "_is_a_targeted_no_proc_hit")
      t.eq(list[1].sourceEntityId, pid, "chain_" .. label .. "_attributed_to_the_attacker")
    end
  end
  t.eq(#RT.requests(d), 0, "enemy_out_of_range_not_chained")
  local s = RT.weaponState(t)
  t.near(s.energy, 5 * 0.4, 0.001, "chain_hits_grant_no_energy")
  -- a second shot chains again, still one hit each (chain hits never chain on)
  t.world.playerFire("primary", 2, aim)
  t.wait(40)
  t.eq(#RT.requests(a), 2, "second_shot_hit_a")
  t.eq(#RT.requests(b), 2, "second_shot_chained_to_b_once")
  t.eq(#RT.requests(c), 2, "second_shot_chained_to_c_once")
  RT.remove(t, a, b, c, d)

  -- ---------------------------------------------------------------- light (visuals: client scenario)
  s = RT.equip(t, "re_ref_gun", { "light" })
  local lit = RT.target(t, home, 6, { label = "lit" })
  aim = t.world.position(lit)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire("primary", 2, aim)
  t.wait(30)
  local list = RT.requests(lit)
  t.eq(#list, 1, "lit_projectile_still_hits")
  t.near(list[1] and list[1].damage, RT.GUN_SHOT, 0.001, "light_trait_changes_no_damage")
end
