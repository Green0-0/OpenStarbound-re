--! tier: sim
--! tags: combat, item, projectile, reweapon
--! description: re_ref_gun spends ammo per shot, an enemy hit grants energy and drops an ammo pickup that flies back and restores ammo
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
  local target, pp = setup(t, "re_ref_gun", 5)
  local aim = t.world.position(target)
  local s = weaponState(t)
  t.eq(s.ammo, 8, "ammo_starts_full")
  t.eq(s.ammoMax, 8, "ammo_max")
  local hp0 = t.world.health(target)[1]

  -- one shot (aim first: the arm pose needs a tick to follow the cursor)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire("primary", 2, aim)
  t.wait(6)
  s = weaponState(t)
  t.eq(s.ammo, 7, "shot_spent_one_ammo")
  t.wait(20)
  t.gt(hp0 - t.world.health(target)[1], 0, "bullet_damaged_monster")
  s = weaponState(t)
  t.near(s.energy, 5 * 0.4, 0.01, "gun_hit_grants_budget")

  -- the hit dropped a pickup which magnetizes to the player and restores the round
  local got = t.waitUntil(function() return weaponState(t).ammo == 8 end, 300, "pickup_returned")
  t.check(got, "pickup_restored_ammo", weaponState(t).ammo)

  -- shots into the air: ammo goes down and nothing comes back
  t.world.playerFire("primary", 70, {pp[1], pp[2] + 30})
  t.wait(120)
  s = weaponState(t)
  t.lt(s.ammo, 8, "missed_shots_cost_ammo")
  local after = s.ammo
  t.wait(120)
  t.eq(weaponState(t).ammo, after, "no_pickups_from_misses")

  -- empty gun does not fire
  weaponState(t, "re.refill", 0, 0)
  local count = weaponState(t).attackCount
  t.world.playerFire("primary", 10, aim)
  t.wait(30)
  t.eq(weaponState(t).attackCount, count, "empty_gun_does_not_fire")
end
