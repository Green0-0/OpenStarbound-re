--! tier: sim
--! tags: combat, item, reweapon
--! description: re_ref_sword basic attack damages a monster once and grants energyGainRate * cycleTime energy
--! timeout: 1800
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- The held re-weapon's own view of itself (energy, ammo, state, last attack): the
-- "re.weaponState" entity message answered by /items/active/reweapons/reweapon.lua.
local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

-- Equips `item`, puts a stunned poptop `distance` blocks to the right. Returns target id, player position.
local function setup(t, item, distance)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 10, sp[2]})
  t.require(t.world.playerEquip("primary", item), "weapon_equipped")
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, item, "weapon_in_hand")
  local pp = t.world.playerInfo().position
  local target = t.world.spawnMonster("poptop", {pp[1] + distance, pp[2] + 1}, {level = 1, aggressive = false})
  t.require(target ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(target, "stun", 120)
  -- stun alone only slows a poptop; paralysis keeps it where it was placed
  t.world.applyStatusEffect(target, "paralysis", 120)
  t.wait(5)
  return target, pp
end

function scenario.run(t)
  local target, pp = setup(t, "re_ref_sword", 3)
  local hp0 = t.world.health(target)[1]
  local s0 = weaponState(t)
  t.eq(s0.category, "melee", "category")
  t.near(s0.energy, 0, 0.001, "energy_starts_empty")
  t.eq(s0.state, "idle", "starts_idle")

  -- a tap: press for 3 ticks (shorter than input.tapTime) and release
  t.world.playerFire("primary", 3, t.world.position(target))
  t.wait(60)

  local s1 = weaponState(t)
  local hp1 = t.world.health(target)[1]
  t.metric("basic_damage", hp0 - hp1)
  t.gt(hp0 - hp1, 0, "basic_attack_damaged_monster")
  t.eq(s1.attackCount, 1, "exactly_one_attack")
  t.eq(s1.lastAttack.kind, "basic", "attack_kind_basic")
  t.near(s1.lastAttack.damageMultiplier, 1.0, 0.001, "basic_has_no_charge_bonus")
  -- step 1 of the combo: cycleTime 0.5 s * energyGainRate 5/s
  t.near(s1.energy, 2.5, 0.01, "basic_hit_grants_budget")
  t.near(s1.lastAttack.lastDamage, 11.5 * 0.5, 0.01, "basic_damage_is_dps_times_cycle")

  -- a second hit of the same swing never grants energy twice; a new swing does
  t.world.playerFire("primary", 3, t.world.position(target))
  t.wait(60)
  local s2 = weaponState(t)
  t.eq(s2.attackCount, 2, "second_attack")
  t.near(s2.energy, 5.0, 0.01, "second_swing_grants_again")
end
