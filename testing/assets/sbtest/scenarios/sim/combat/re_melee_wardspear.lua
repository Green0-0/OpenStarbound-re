--! tier: sim
--! tags: combat, item, reweapon, melee
--! description: re_test_wardspear: thrust damage, Flurry (forced 6-stab sequence, x1.2), Counter costs 50%, drains, locks movement, negates damage; a parry in the window strikes back and restores 30%
--! timeout: 3000
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local ITEM = "re_test_wardspear"
local DPS = 10.5

local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

local function spawnTarget(t, origin, dx, level)
  local id = t.world.spawnMonster("poptop", {origin[1] + dx, origin[2] + 1}, {level = level or 1, aggressive = false})
  t.require(id ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(id, "stun", 120)
  t.wait(5)
  return id
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 10, sp[2]})
  t.require(t.world.playerEquip("primary", ITEM), "weapon_equipped")
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, ITEM, "weapon_in_hand")
  local pp = t.world.playerInfo().position
  local playerId = t.world.playerId()

  local s = weaponState(t)
  t.near(s.energyMax, 80, 0.001, "energy_limit")
  t.near(s.secondaryCost, 40, 0.001, "counter_costs_half_the_limit")

  -- ---------------------------------------------------------------- basic: thrust
  local target = spawnTarget(t, pp, 4)
  local hp0 = t.world.health(target)[1]
  t.world.playerFire("primary", 3, t.world.position(target))
  t.wait(60)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "basic", "basic_attack_kind")
  t.near(s.lastAttack.lastDamage, DPS * 0.55, 0.01, "basic_damage_is_dps_times_cycle")
  t.gt(hp0 - t.world.health(target)[1], 0, "thrust_damaged_monster")
  t.near(s.energy, 2.75, 0.01, "basic_hit_grants_budget")
  t.world.remove(target)

  -- ---------------------------------------------------------------- charged: Flurry
  target = spawnTarget(t, pp, 4)
  hp0 = t.world.health(target)[1]
  local attacks0 = weaponState(t).attackCount
  -- charge 0.8 s (48 ticks), release after 56
  t.world.playerFire("primary", 56, t.world.position(target))
  t.wait(58)
  s = weaponState(t)
  t.eq(s.state, "charged", "release_starts_flurry")
  t.world.playerFire("alt", 3, t.world.position(target))
  t.wait(30)
  s = weaponState(t)
  t.eq(s.state, "charged", "flurry_cannot_be_cancelled")
  t.eq(s.attackCount, attacks0 + 1, "no_other_attack_started_during_flurry")
  t.wait(60)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "charged", "attack_kind_charged")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "charged_bonus")
  -- (charge 0.8 + sequence 1.0) * dps * 1.2 over 6 stabs
  t.near(s.lastAttack.lastDamage, DPS * (1.8 + 0.25) * 1.2 / 6, 0.01, "flurry_damage_per_stab")
  t.metric("flurry_hits", s.lastAttack.hits)
  t.between(s.lastAttack.hits, 3, 6, "flurry_lands_several_stabs")
  t.gt(hp0 - t.world.health(target)[1], 0, "flurry_damaged_monster")
  t.world.remove(target)
  t.wait(20)

  -- ---------------------------------------------------------------- secondary: Counter
  target = spawnTarget(t, pp, 3)
  local aim = t.world.position(target)

  -- below 50%: refused
  s = weaponState(t, "re.refill", 30)
  local attacks = s.attackCount
  t.world.playerFire("alt", 3, aim)
  t.wait(30)
  s = weaponState(t)
  t.eq(s.attackCount, attacks, "counter_refused_below_half_energy")
  t.near(s.energy, 30, 0.01, "nothing_spent_when_refused")

  -- held guard: cost up front, drain, no movement, no damage, no counter after the window
  s = weaponState(t, "re.refill", 80)
  local playerHp = t.world.playerInfo().health
  local x0 = t.world.playerInfo().position[1]
  t.world.playerControl({ alt = true, right = true, aim = aim }, 36)
  t.wait(6)
  s = weaponState(t)
  t.eq(s.state, "secondary", "guard_is_up")
  t.between(s.energy, 34, 39.5, "half_the_limit_spent_then_draining")
  t.gt(t.world.stat(playerId, "reNegateDamage"), 0, "damage_negation_active")
  t.wait(18)   -- 0.4 s in: the 0.2 s counter window is over
  local monsterHp = t.world.health(target)[1]
  t.world.damage(playerId, 15, "Damage", "", target)
  t.wait(3)
  t.near(t.world.playerInfo().health, playerHp, 0.001, "guard_negates_damage")
  s = weaponState(t)
  t.eq(s.state, "secondary", "late_hit_does_not_end_the_guard")
  t.lt(s.energy, 30, "energy_keeps_draining_while_held")
  t.lt(math.abs(t.world.playerInfo().position[1] - x0), 0.3, "cannot_move_while_guarding")
  t.wait(40)
  s = weaponState(t)
  t.eq(s.state, "idle", "guard_dropped_on_release")
  -- 80 - 40 - 40/s * 0.6 s held
  t.between(s.energy, 13, 18, "drain_rate_40_per_second")
  t.near(t.world.health(target)[1], monsterHp, 0.001, "no_counter_after_the_window")
  t.near(t.world.stat(playerId, "reNegateDamage"), 0, 0.001, "negation_off_after_guard")
  t.world.damage(playerId, 5, "IgnoresDef", "", target)
  t.wait(3)
  t.near(t.world.playerInfo().health, playerHp - 5, 0.01, "damage_applies_again_after_guard")

  -- parry: an enemy attack inside the window. A tougher attacker: the counter thrust (30)
  -- kills a level 1 poptop (27 health) outright and a dead monster takes no knockback.
  t.world.remove(target)
  target = spawnTarget(t, pp, 3, 6)
  aim = t.world.position(target)
  t.gt(t.world.health(target)[1], 40, "attacker_survives_the_counter", t.world.health(target)[1])
  s = weaponState(t, "re.refill", 80)
  playerHp = t.world.playerInfo().health
  monsterHp = t.world.health(target)[1]
  local monsterX = t.world.position(target)[1]
  attacks = s.attackCount
  t.world.playerFire("alt", 30, aim)
  t.wait(5)
  t.eq(weaponState(t).state, "secondary", "guard_is_up_again")
  t.world.damage(playerId, 15, "Damage", "", target)
  t.wait(4)
  t.near(t.world.playerInfo().health, playerHp, 0.001, "parried_hit_deals_no_damage")
  local peakX = monsterX
  for _ = 1, 30 do
    t.wait(1)
    if t.world.exists(target) then peakX = math.max(peakX, t.world.position(target)[1]) end
  end
  s = weaponState(t)
  t.eq(s.attackCount, attacks + 1, "counter_is_one_attack")
  t.near(s.lastAttack.lastDamage, 30, 0.01, "counter_thrust_damage")
  t.gt(s.lastAttack.hits, 0, "counter_thrust_hit_the_attacker")
  t.check(not t.world.exists(target) or monsterHp - t.world.health(target)[1] > 0, "counter_damaged_the_attacker")
  t.metric("counter_knockback_distance", peakX - monsterX)
  t.gt(peakX - monsterX, 1.0, "counter_knocks_the_attacker_back")
  -- 80 - 40 up front - about 0.1 s of drain (4) + 30% of 80 (24)
  t.between(s.energy, 57, 63.5, "parry_restores_30_percent")
  t.wait(30)
  t.eq(weaponState(t).state, "idle", "idle_after_counter")
  t.near(t.world.stat(playerId, "reNegateDamage"), 0, 0.001, "negation_off_after_counter")
end
