--! tier: sim
--! tags: combat, item, reweapon, melee, movement
--! description: re_test_galeblade: quick combo damage, Plunge (forced leap-dive-impact, x1.2), Spin Jump costs 20 and gains height from the ground and in mid-air
--! timeout: 2400
--! player: true

scenario = {
  world = { type = "arena", size = {300, 160}, floor = 40 },
  player = { species = "human" }
}

local ITEM = "re_test_galeblade"
local DPS = 10

local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

local function spawnTarget(t, origin, dx)
  local id = t.world.spawnMonster("poptop", {origin[1] + dx, origin[2] + 1}, {level = 1, aggressive = false})
  t.require(id ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(id, "stun", 120)
  t.wait(5)
  return id
end

-- Highest player y over the next `ticks` ticks.
local function peakHeight(t, ticks)
  local peak = t.world.playerInfo().position[2]
  for _ = 1, ticks do
    t.wait(1)
    peak = math.max(peak, t.world.playerInfo().position[2])
  end
  return peak
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 10, sp[2]})
  t.require(t.world.playerEquip("primary", ITEM), "weapon_equipped")
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, ITEM, "weapon_in_hand")
  local pp = t.world.playerInfo().position

  local s = weaponState(t)
  t.near(s.energyMax, 60, 0.001, "energy_limit")
  t.near(s.secondaryCost, 20, 0.001, "spin_jump_cost")

  -- ---------------------------------------------------------------- basic: combo step 1
  local target = spawnTarget(t, pp, 2.5)
  local hp0 = t.world.health(target)[1]
  t.world.playerFire("primary", 3, t.world.position(target))
  t.wait(50)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "basic", "basic_attack_kind")
  t.near(s.lastAttack.lastDamage, DPS * 0.32, 0.01, "basic_damage_is_dps_times_cycle")
  t.gt(hp0 - t.world.health(target)[1], 0, "basic_attack_damaged_monster")
  t.near(s.energy, 1.6, 0.01, "basic_hit_grants_budget")
  t.world.remove(target)

  -- ---------------------------------------------------------------- charged: Plunge
  target = spawnTarget(t, pp, 2.5)
  hp0 = t.world.health(target)[1]
  local attacks0 = weaponState(t).attackCount
  local playerHp = t.world.playerInfo().health
  -- charge 0.6 s (36 ticks), release after 44
  t.world.playerFire("primary", 44, t.world.position(target))
  t.wait(46)
  s = weaponState(t)
  t.eq(s.state, "charged", "release_starts_plunge")
  -- forced: a secondary press during the leap changes nothing
  t.world.playerFire("alt", 2, t.world.position(target))
  local peak = peakHeight(t, 14)
  t.gt(peak - pp[2], 1.5, "plunge_leaps_first")
  t.metric("plunge_leap_height", peak - pp[2])
  s = weaponState(t)
  t.eq(s.attackCount, attacks0 + 1, "plunge_cannot_be_cancelled")
  t.wait(50)
  s = weaponState(t)
  t.check(t.world.playerInfo().onGround, "plunge_ends_on_the_ground")
  t.eq(s.lastAttack.kind, "charged", "attack_kind_charged")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "charged_bonus")
  -- (charge 0.6 + sequence 0.6 + release allowance 0.25) * dps * 1.2: half in the dive and
  -- half in the impact, or all of it in the impact when the dive hit nothing (beside it)
  local impactShare = s.lastAttack.hits >= 2 and 0.5 or 1.0
  t.near(s.lastAttack.lastDamage, DPS * (1.2 + 0.25) * 1.2 * impactShare, 0.01, "plunge_impact_damage")
  t.gt(s.lastAttack.hits, 0, "impact_ring_hit_the_monster_beside_the_landing")
  t.gt(hp0 - t.world.health(target)[1], 0, "plunge_damaged_monster")
  t.near(t.world.playerInfo().health, playerHp, 0.001, "plunge_causes_no_fall_damage")
  t.world.remove(target)
  t.wait(30)

  -- ---------------------------------------------------------------- secondary: Spin Jump
  s = weaponState(t, "re.refill", 60)
  local ground = t.world.playerInfo().position[2]
  t.world.playerFire("alt", 3, {pp[1] + 10, pp[2]})
  peak = peakHeight(t, 50)
  t.metric("spin_jump_height_from_ground", peak - ground)
  -- launch 40 blocks/s against gravity 120: about 6.5 blocks
  t.between(peak - ground, 5.0, 8.0, "spin_jump_height_from_ground")
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "secondary", "attack_kind_secondary")
  t.near(s.energy, 40, 0.01, "spin_jump_spent_20")
  t.waitUntil(function() return t.world.playerInfo().onGround end, 120, "landed_after_spin_jump")
  t.wait(10)

  -- in mid-air, while falling: the launch height is the same and it works twice in a row
  local x = t.world.playerInfo().position[1]
  t.world.playerSetPosition({x, ground + 40})
  t.wait(12)
  local info = t.world.playerInfo()
  t.check(not info.onGround and info.velocity[2] < -5, "falling_before_air_jump", info.velocity[2])
  local y0 = info.position[2]
  t.world.playerFire("alt", 3, {pp[1] + 10, pp[2]})
  peak = peakHeight(t, 40)
  t.metric("spin_jump_height_in_air", peak - y0)
  t.between(peak - y0, 4.5, 8.0, "spin_jump_gains_height_in_mid_air")
  s = weaponState(t)
  t.near(s.energy, 20, 0.01, "air_spin_jump_spent_20")

  t.waitUntil(function() return weaponState(t).state == "idle" end, 60, "spin_jump_over")
  info = t.world.playerInfo()
  t.check(not info.onGround, "still_in_the_air")
  y0 = info.position[2]
  t.world.playerFire("alt", 3, {pp[1] + 10, pp[2]})
  peak = peakHeight(t, 40)
  t.gt(peak - y0, 3.0, "second_air_spin_jump_gains_height_again")
  s = weaponState(t)
  t.near(s.energy, 0, 0.01, "three_jumps_empty_the_gauge")

  -- no energy left: refused, the fall continues
  local attacks = s.attackCount
  t.world.playerFire("alt", 3, {pp[1] + 10, pp[2]})
  t.wait(20)
  t.eq(weaponState(t).attackCount, attacks, "spin_jump_refused_without_energy")
end
