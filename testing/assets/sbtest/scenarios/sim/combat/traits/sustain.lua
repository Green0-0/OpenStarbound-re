--! tier: sim
--! tags: combat, item, reweapon, traits
--! description: Sustain traits: leech 1% of damage dealt, heal 20% max HP on kill, shield 10% max HP on kill (cap 50%), shield 2% max HP on hit (cap 20%, once per second), shields absorb damage and share one pool
--! timeout: 3600
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local function health(t) return t.world.playerInfo().health end
local function shield(t) return t.world.resource(t.world.playerId(), "damageAbsorption") end

-- A poptop that dies to any hit (0.9 health).
local function weak(t, home, dx)
  return RT.target(t, home, dx or 3, { health = 2, settle = 15, label = "weak" })
end

function scenario.run(t)
  local home = RT.home(t)
  local pid = t.world.playerId()
  local maxHealth = t.world.playerInfo().maxHealth

  -- ---------------------------------------------------------------- leech + heal on kill
  RT.equip(t, "re_ref_sword", { "leech_life", "kill_heal" })
  t.world.damage(pid, maxHealth * 0.5)
  t.wait(5)
  local h0 = health(t)
  t.near(h0, maxHealth * 0.5, 0.01, "player_at_half_health")

  local tank = RT.target(t, home, 3)
  local r = RT.hit(t, tank)
  t.require(r ~= nil, "leech_swing_hit")
  t.near(health(t) - h0, RT.SWORD_BASIC * 0.01, 0.0005, "leech_1_percent_of_damage_dealt")
  RT.remove(t, tank)

  local prey = weak(t, home)
  local preyHealth = t.world.health(prey)[1]
  h0 = health(t)
  RT.tap(t, t.world.position(prey), 40)
  t.check(not t.world.exists(prey) or t.world.health(prey)[1] <= 0, "weak_target_killed")
  -- 20% of max health, plus the leech on the health the target actually had
  t.near(health(t) - h0, maxHealth * 0.2 + preyHealth * 0.01, 0.0005, "kill_heals_20_percent_of_max_health")
  t.wait(30)

  -- ---------------------------------------------------------------- shields
  RT.equip(t, "re_ref_sword", { "kill_shield", "hit_shield" })
  t.near(shield(t), 0, 0.0001, "no_shield_at_start")
  tank = RT.target(t, home, 3)
  -- two full swings 56 ticks (0.93 s) apart: the on-hit shield triggers once
  RT.tap(t, t.world.position(tank), 53)
  t.near(shield(t), maxHealth * 0.02, 0.0005, "hit_shield_2_percent_of_max_health")
  t.check(RT.hasEffect(t, pid, "re_trait_shield"), "shield_visual_effect_active")
  RT.tap(t, t.world.position(tank), 30)
  t.eq(#RT.direct(tank), 2, "two_swings_hit")
  t.near(shield(t), maxHealth * 0.02, 0.0005, "hit_shield_at_most_once_per_second")
  t.wait(60)
  RT.tap(t, t.world.position(tank), 60)
  t.near(shield(t), maxHealth * 0.04, 0.0005, "hit_shield_again_after_a_second")

  -- the shield takes damage before health does
  h0 = health(t)
  t.world.damage(pid, 3)
  t.wait(3)
  t.near(shield(t), maxHealth * 0.04 - 3, 0.0005, "shield_absorbs_damage")
  t.near(health(t), h0, 0.0005, "health_untouched_while_shielded")
  RT.remove(t, tank)
  t.wait(70)

  -- a kill: +10% (and the kill is a hit too: +2%)
  local s0 = shield(t)
  prey = weak(t, home)
  RT.tap(t, t.world.position(prey), 40)
  t.near(shield(t) - s0, maxHealth * 0.12, 0.0005, "kill_shield_10_percent_plus_hit_shield_2_percent")
  t.wait(40)

  -- six kills with one swing: the pool stops at 50% of max health
  local pack = {}
  for i = 1, 6 do pack[i] = RT.target(t, home, 2.5 + i * 0.25, { health = 2, settle = 0, pinned = false, label = "pack" }) end
  t.wait(30)
  RT.tap(t, { home[1] + 3, home[2] }, 45)
  local dead = 0
  for i = 1, 6 do
    if not t.world.exists(pack[i]) or t.world.health(pack[i])[1] <= 0 then dead = dead + 1 end
  end
  t.eq(dead, 6, "one_swing_killed_the_pack")
  t.near(shield(t), maxHealth * 0.5, 0.0005, "kill_shield_caps_at_50_percent_of_max_health")
  t.wait(60)

  -- above 20% the on-hit shield adds nothing
  tank = RT.target(t, home, 3)
  RT.tap(t, t.world.position(tank), 60)
  t.eq(#RT.direct(tank), 1, "swing_above_cap_hit")
  t.near(shield(t), maxHealth * 0.5, 0.0005, "hit_shield_adds_nothing_above_its_cap")

  -- bring the pool to 19%: the next hit fills it to exactly 20%, the one after adds nothing
  t.world.damage(pid, maxHealth * 0.31)
  t.wait(40)
  t.near(shield(t), maxHealth * 0.19, 0.0005, "pool_at_19_percent")
  t.near(health(t), h0, 0.0005, "health_still_untouched")
  RT.tap(t, t.world.position(tank), 70)
  t.near(shield(t), maxHealth * 0.20, 0.0005, "hit_shield_caps_at_20_percent_of_max_health")
  RT.tap(t, t.world.position(tank), 70)
  t.near(shield(t), maxHealth * 0.20, 0.0005, "hit_shield_stays_at_its_cap")

  -- break it: the overflow reaches health, the visual ends
  t.world.damage(pid, maxHealth * 0.25)
  t.wait(40)
  t.near(shield(t), 0, 0.0005, "shield_used_up")
  t.near(health(t), h0 - maxHealth * 0.05, 0.0005, "overflow_damage_reaches_health")
  t.check(not RT.hasEffect(t, pid, "re_trait_shield"), "shield_visual_effect_gone")
end
