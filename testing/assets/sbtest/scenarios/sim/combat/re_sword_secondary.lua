--! tier: sim
--! tags: combat, item, reweapon
--! description: re_ref_sword secondary refuses without energy, consumes its cost with energy, grants none; energy persists in the item instance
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
  local target, pp = setup(t, "re_ref_sword", 4)
  local aim = t.world.position(target)

  t.world.playerFire("alt", 3, aim)
  t.wait(30)
  local s = weaponState(t)
  t.eq(s.attackCount, 0, "secondary_refused_without_energy")
  t.near(s.energy, 0, 0.001, "energy_still_zero")

  s = weaponState(t, "re.refill", 50)
  t.near(s.energy, 50, 0.001, "refill_message_sets_energy")
  t.near(s.secondaryCost, 30, 0.001, "secondary_cost")

  local hp0 = t.world.health(target)[1]
  local x0 = t.world.playerInfo().position[1]
  t.world.playerFire("alt", 3, aim)
  t.wait(45)
  s = weaponState(t)
  t.eq(s.attackCount, 1, "secondary_used")
  t.eq(s.lastAttack.kind, "secondary", "attack_kind_secondary")
  t.near(s.energy, 20, 0.01, "secondary_consumed_cost_and_gained_nothing")
  t.gt(t.world.playerInfo().position[1] - x0, 3, "dash_moved_player")
  t.gt(hp0 - t.world.health(target)[1], 0, "dash_slash_damaged_monster")

  -- energy and uid live in the item instance (throttled write, at most 1 s later)
  t.wait(90)
  local item = player.primaryHandItem()
  t.check(item ~= nil and item.parameters ~= nil, "item_descriptor")
  t.near(item.parameters.reEnergy or -1, 20, 0.01, "energy_persisted_in_item")
  t.eq(item.parameters.reUid, s.uid, "uid_persisted_in_item")
end
