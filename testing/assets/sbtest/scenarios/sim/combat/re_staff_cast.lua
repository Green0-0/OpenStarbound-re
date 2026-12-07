--! tier: sim
--! tags: combat, item, projectile, reweapon
--! description: re_ref_staff has no basic attack: a tap does nothing, a full charge casts 3 bolts through the projectile pipeline, air charge freezes the player once per airtime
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
  local target, pp = setup(t, "re_ref_staff", 6)
  local aim = t.world.position(target)

  t.world.playerFire("primary", 5, aim)
  t.wait(40)
  t.eq(weaponState(t).attackCount, 0, "tap_does_nothing")

  local hp0 = t.world.health(target)[1]
  local maxProjectiles = 0
  t.world.playerFire("primary", 70, aim)
  for _ = 1, 100 do
    t.wait(1)
    local ps = t.world.entities({pp[1] - 5, pp[2] - 10, pp[1] + 30, pp[2] + 10}, {"projectile"})
    maxProjectiles = math.max(maxProjectiles, #ps)
  end
  local s = weaponState(t)
  t.eq(s.attackCount, 1, "one_cast")
  t.eq(s.lastAttack.kind, "charged", "cast_is_charged")
  t.eq(maxProjectiles, 3, "cast_spawned_three_bolts")
  t.gt(hp0 - t.world.health(target)[1], 0, "bolt_damaged_monster")
  t.gt(s.energy, 0, "cast_hit_granted_energy")

  -- air charge: jump, charge in the air -> hangs; position is held while charging
  t.world.playerControl({ jump = true }, 8)
  t.wait(14)
  t.check(not t.world.playerInfo().onGround, "airborne")
  t.world.playerFire("primary", 40, aim)
  t.wait(10)
  local y0 = t.world.playerInfo().position[2]
  t.wait(25)
  local y1 = t.world.playerInfo().position[2]
  t.near(y1, y0, 0.05, "air_charge_freezes_player")
  t.check(weaponState(t).airFrozen == true, "air_frozen_flag")
  t.wait(15)    -- released early: cancel, falls again
  -- second charge in the same airtime falls normally
  t.world.playerFire("primary", 20, aim)
  t.wait(6)
  local y2 = t.world.playerInfo().position[2]
  t.wait(10)
  local y3 = t.world.playerInfo().position[2]
  if not t.world.playerInfo().onGround then
    t.lt(y3, y2 - 0.2, "second_air_charge_falls")
  else
    t.log("landed before the second air charge could be measured")
  end
end
