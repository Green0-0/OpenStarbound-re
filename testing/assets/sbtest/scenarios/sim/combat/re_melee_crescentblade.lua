--! tier: sim
--! tags: combat, item, reweapon, melee
--! description: re_test_crescentblade: combo damage, Spin Slash (forced 2-rotation sequence, x1.2 over 2 hits), Sword Energy crescent costs 25 and hits through a wall
--! timeout: 2400
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local ITEM = "re_test_crescentblade"
local DPS = 11.5

-- The held re-weapon's own view of itself: "re.weaponState" / "re.refill" entity messages
-- answered by /items/active/reweapons/reweapon.lua.
local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

-- A stunned level 1 poptop at `offset` from `origin`.
local function spawnTarget(t, origin, dx)
  local id = t.world.spawnMonster("poptop", {origin[1] + dx, origin[2] + 1}, {level = 1, aggressive = false})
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

  local s = weaponState(t)
  t.near(s.energyMax, 100, 0.001, "energy_limit")
  t.near(s.secondaryCost, 25, 0.001, "sword_energy_cost")

  -- ---------------------------------------------------------------- basic: combo step 1
  local target = spawnTarget(t, pp, 3)
  local hp0 = t.world.health(target)[1]
  t.world.playerFire("primary", 3, t.world.position(target))
  t.wait(60)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "basic", "basic_attack_kind")
  t.near(s.lastAttack.lastDamage, DPS * 0.5, 0.01, "basic_damage_is_dps_times_cycle")
  t.gt(hp0 - t.world.health(target)[1], 0, "basic_attack_damaged_monster")
  t.near(s.energy, 2.5, 0.01, "basic_hit_grants_budget")
  t.world.remove(target)

  -- ---------------------------------------------------------------- charged: Spin Slash
  target = spawnTarget(t, pp, 3)
  hp0 = t.world.health(target)[1]
  local energy0 = weaponState(t).energy
  local attacks0 = weaponState(t).attackCount
  -- charge 0.9 s (54 ticks), release after 62
  t.world.playerFire("primary", 62, t.world.position(target))
  t.wait(58)
  t.near(weaponState(t).charge or 0, 1.0, 0.001, "fully_charged")
  t.wait(10)
  s = weaponState(t)
  t.eq(s.state, "charged", "release_starts_spin_slash")
  -- the sequence is forced: a secondary press in the middle of it changes nothing
  t.world.playerFire("alt", 3, t.world.position(target))
  t.wait(12)
  s = weaponState(t)
  t.eq(s.state, "charged", "spin_slash_cannot_be_cancelled")
  t.eq(s.attackCount, attacks0 + 1, "no_other_attack_started_during_spin")
  t.wait(60)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "charged", "attack_kind_charged")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "charged_bonus")
  -- (charge 0.9 + sequence 0.8) * dps * 1.2, split over 2 rotations
  t.near(s.lastAttack.lastDamage, DPS * (1.7 + 0.25) * 1.2 / 2, 0.01, "spin_damage_per_rotation")
  t.eq(s.lastAttack.hits, 2, "each_rotation_hits_once")
  t.gt(hp0 - t.world.health(target)[1], 0, "spin_slash_damaged_monster")
  t.metric("spin_slash_damage", hp0 - t.world.health(target)[1])
  -- budget 5/s * 1.7 s over 2 hit slots. The buffered secondary press is refused (not
  -- enough energy) when the spin ends, so nothing is spent.
  t.near(s.energy, energy0 + 8.5, 0.01, "charged_energy_budget")
  t.world.remove(target)

  -- ---------------------------------------------------------------- secondary: Sword Energy
  -- a 2 block thick wall, one monster in front of it and one behind it
  local floor = t.world.floor() or 40
  t.world.fillRect({math.floor(pp[1]) + 8, floor, math.floor(pp[1]) + 10, floor + 14}, "foreground", "dirt")
  local near = spawnTarget(t, pp, 4)
  local far = spawnTarget(t, pp, 14)
  t.wait(5)
  local nearHp, farHp = t.world.health(near)[1], t.world.health(far)[1]
  local farPos = t.world.position(far)
  t.check(farPos[1] > pp[1] + 10, "far_monster_is_behind_the_wall", farPos[1] - pp[1])

  s = weaponState(t)
  t.lt(s.energy, 25, "not_enough_energy_yet")
  local attacks = s.attackCount
  t.world.playerFire("alt", 3, {pp[1] + 14, pp[2]})
  t.wait(30)
  s = weaponState(t)
  t.eq(s.attackCount, attacks, "sword_energy_refused_without_energy")

  s = weaponState(t, "re.refill", 100)
  t.world.playerFire("alt", 3, {pp[1] + 14, pp[2]})
  t.wait(50)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "secondary", "attack_kind_secondary")
  t.near(s.energy, 75, 0.01, "sword_energy_spent_25_and_gained_nothing")
  t.near(s.lastAttack.lastDamage, 18, 0.01, "crescent_damage_flat")
  t.gt(nearHp - t.world.health(near)[1], 0, "crescent_hit_monster_in_front_of_wall")
  t.gt(farHp - t.world.health(far)[1], 0, "crescent_passed_through_wall")
  t.eq(s.lastAttack.hits, 2, "crescent_pierced_and_hit_both_once")
  t.eq(t.world.material({math.floor(pp[1]) + 8, floor + 2}, "foreground"), "dirt", "wall_still_standing")
end
