--! tier: sim
--! tags: combat, item, reweapon
--! description: re_ref_sword charge rules: early release does nothing, damage interrupts, full charge releases the charged attack with x1.2, movement is locked while charging
--! timeout: 2400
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
  local aim = t.world.position(target)

  -- 1. release early: nothing happens
  t.world.playerFire("primary", 25, aim)
  t.wait(15)
  local s = weaponState(t)
  t.eq(s.state, "charging", "hold_starts_charging")
  t.check(s.charge ~= nil and s.charge > 0.1 and s.charge < 1, "charge_progress_partial", s.charge)
  t.wait(40)
  s = weaponState(t)
  t.eq(s.attackCount, 0, "early_release_no_attack")
  t.eq(s.state, "idle", "idle_after_cancel")

  -- 2. movement is locked while charging
  -- (the first input.tapTime seconds of a press are the tap/hold decision window, still mobile)
  t.world.playerControl({ primary = true, right = true, aim = aim }, 40)
  t.wait(14)
  t.eq(weaponState(t).state, "charging", "charging_while_holding_right")
  local x0 = t.world.playerInfo().position[1]
  t.wait(20)
  local x1 = t.world.playerInfo().position[1]
  t.lt(math.abs(x1 - x0), 0.3, "cannot_move_while_charging")
  t.wait(40)

  -- 3. damage taken interrupts the charge
  local hp0 = t.world.health(target)[1]
  t.world.playerFire("primary", 90, aim)
  t.wait(30)
  t.eq(weaponState(t).state, "charging", "charging_before_hit")
  t.world.damage(t.world.playerId(), 5)
  t.wait(3)
  s = weaponState(t)
  t.check(s.state ~= "charging" and s.charge == nil, "damage_interrupts_charge", s.state)
  t.world.playerRelease()
  t.wait(60)
  s = weaponState(t)
  t.eq(s.attackCount, 0, "interrupted_charge_no_attack")
  t.near(t.world.health(target)[1], hp0, 0.001, "monster_untouched_so_far")

  -- 4. full charge (0.8 s) then release: the charged attack, x1.2
  t.world.playerFire("primary", 65, aim)
  t.wait(60)
  s = weaponState(t)
  t.near(s.charge or 0, 1.0, 0.001, "fully_charged")
  t.wait(8)
  s = weaponState(t)
  t.eq(s.state, "charged", "release_at_full_starts_charged_attack")
  t.wait(70)
  s = weaponState(t)
  local hp1 = t.world.health(target)[1]
  t.metric("charged_damage", hp0 - hp1)
  t.gt(hp0 - hp1, 0, "charged_attack_damaged_monster")
  t.eq(s.lastAttack.kind, "charged", "attack_kind_charged")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "charged_bonus")
  -- (charge 0.8 + sequence 0.5) * baseDps 11.5 * 1.2
  t.near(s.lastAttack.lastDamage, 11.5 * (1.3 + 0.25) * 1.2, 0.01, "charged_damage_value")
  t.near(s.energy, 6.5, 0.01, "charged_energy_budget_includes_charge_time")
end
