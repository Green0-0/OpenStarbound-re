--! tier: sim
--! tags: combat, item, projectile, reweapon, guns
--! description: Ammo pickups: a wall hit drops nothing, an enemy hit drops one that settles and stays outside the magnet radius, returns inside it, waits while the gun is full or no gun is held, merges over the per-owner cap, expires; Magnetic Recall (sniper) fetches far pickups
--! timeout: 4200
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- ---------------------------------------------------------------- helpers (copied into every guns/* scenario)

-- Entity message to the held re-weapon ("re.weaponState", "re.refill").
local function message(t, name, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), name, ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. name, promise:error())
  return promise:result()
end

local function weaponState(t) return message(t, "re.weaponState") end
local function refill(t, energy, ammo) return message(t, "re.refill", energy, ammo) end

local function equip(t, item)
  t.require(t.world.playerEquip("primary", item), "equipped_" .. item)
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, item, item .. "_in_hand")
  return weaponState(t)
end

-- A passive poptop (27 hp at level 1, no protection) at `pos` that cannot walk (knockback still moves
-- it). Call settle() once after spawning; aim at t.world.position(id) right before each shot.
local function spawnTarget(t, pos)
  local id = t.world.spawnMonster("poptop", pos, { level = 1, aggressive = false, movementSettings = { walkSpeed = 0, runSpeed = 0 } })
  t.require(id ~= nil, "target_spawned")
  return id
end

local function settle(t, ids, stun)
  t.wait(30)
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "stun", stun or 120) end
  t.wait(5)
end

local function hp(t, id)
  local h = t.world.exists(id) and t.world.health(id)
  return h and h[1] or 0
end

-- Polls fn every tick for up to `ticks` ticks WITHOUT recording a check (assert on the result).
local function eventually(t, fn, ticks)
  for _ = 1, ticks or 120 do
    local v = fn()
    if v then return v end
    t.wait(1)
  end
  return fn()
end

-- Aims, waits for the arm to follow, then holds `button` for `ticks` ticks (does not wait for the release).
local function fire(t, aim, ticks, button)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire(button or "primary", ticks or 2, aim)
end

-- Ids of the projectiles of `name` in the whole arena (name = projectile type).
local function projectiles(t, name)
  local out = {}
  for _, id in ipairs(t.world.entities({ 0, 0, 300, 120 }, { "projectile" })) do
    if world.entityName(id) == name then out[#out + 1] = id end
  end
  return out
end

local function pickups(t) return projectiles(t, "re_ammopickup") end

-- State of an ammo pickup ("re.pickupInfo": owner, amount, age, state) or nil when it is gone.
local function pickupInfo(t, id)
  if not t.world.exists(id) then return nil end
  local promise = world.sendEntityMessage(id, "re.pickupInfo")
  for _ = 1, 3 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

-- Spawns a resting ammo pickup owned by the player (as ReWeapon:dropAmmo does, without the pop).
local function spawnPickup(t, pos, amount, params)
  local p = { reOwner = t.world.playerId(), reWeapon = "test", reAmount = amount or 1, reNoPop = true }
  for k, v in pairs(params or {}) do p[k] = v end
  local id = t.world.spawnProjectile("re_ammopickup", pos, { 0, 1 }, p, t.world.playerId())
  t.require(id ~= nil, "pickup_spawned")
  return id
end

-- Removes every ammo pickup (between test sections).
local function clearPickups(t)
  for _, id in ipairs(pickups(t)) do t.world.remove(id) end
  t.wait(2)
end

-- Tuning under test (/re/combat.config:pickup): magnetRadius 6, maxPerOwner 12, lifetime 20.

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  local s = equip(t, "re_test_pistol")
  local pp = t.world.playerInfo().position
  local playerId = t.world.playerId()

  -- a wall hit costs the round and drops nothing
  local wall = { math.floor(pp[1]) + 6, 40, math.floor(pp[1]) + 8, 52 }
  t.world.fillRect(wall, "foreground", "dirt")
  t.wait(5)
  fire(t, { pp[1] + 6, pp[2] }, 2)
  t.wait(90)
  t.eq(weaponState(t).ammo, 7, "wall_shot_spent_a_round")
  t.eq(#pickups(t), 0, "wall_hit_drops_nothing")
  t.world.clearRect(wall, "foreground")
  t.wait(5)

  -- an enemy hit at 10 blocks drops exactly one pickup, which lands, lies still and stays there
  local target = spawnTarget(t, { pp[1] + 10, pp[2] + 1 })
  settle(t, { target })
  local hp0 = hp(t, target)
  local shots = 0
  for _ = 1, 3 do
    shots = shots + 1
    fire(t, t.world.position(target), 2)
    if eventually(t, function() return hp(t, target) < hp0 end, 60) then break end
  end
  t.metric("shots_until_hit", shots)
  t.check(hp(t, target) < hp0, "bullet_damaged_target")
  local dropped = eventually(t, function() return #pickups(t) >= 1 end, 60)
  t.check(dropped, "enemy_hit_drops_a_pickup")
  t.eq(#pickups(t), 1, "exactly_one_pickup_per_hit")
  local pid = pickups(t)[1]
  t.require(pid ~= nil, "pickup_exists")
  local info = pickupInfo(t, pid)
  t.eq(info.owner, playerId, "pickup_belongs_to_the_shooter")
  t.eq(info.amount, 1, "pickup_holds_one_round")
  t.world.remove(target)
  t.wait(120)
  info = pickupInfo(t, pid)
  t.require(info ~= nil, "pickup_outside_radius_still_there")
  t.eq(info.state, "rest", "pickup_settled")
  local p1 = t.world.position(pid)
  t.between(p1[2], 40, 41.2, "pickup_rests_on_the_floor")
  t.gt(math.abs(p1[1] - pp[1]), 6, "pickup_lies_outside_magnet_radius")
  t.wait(60)
  local p2 = t.world.position(pid)
  t.near(p2[1], p1[1], 0.01, "pickup_does_not_roll")
  t.near(p2[2], p1[2], 0.01, "pickup_does_not_sink")
  t.eq(weaponState(t).ammo, 8 - 1 - shots, "outside_radius_no_ammo_returned")

  -- walk to 4 blocks from it: it flies in and restores the round
  local ammoBefore = weaponState(t).ammo
  t.world.playerSetPosition({ p1[1] - 4, pp[2] })
  local got = eventually(t, function() return weaponState(t).ammo == ammoBefore + 1 end, 180)
  t.check(got, "inside_radius_pickup_returns", weaponState(t).ammo)
  t.check(eventually(t, function() return not t.world.exists(pid) end, 30), "collected_pickup_is_gone")
  pp = t.world.playerInfo().position

  -- full gun: a pickup right next to the player waits on the ground
  refill(t, 0, 8)
  local waiting = spawnPickup(t, { pp[1] + 3, pp[2] })
  t.wait(120)
  info = pickupInfo(t, waiting)
  t.check(info ~= nil and info.state ~= "magnet", "full_gun_leaves_pickup_alone", info and info.state)
  -- fire one round away: now it is wanted and comes
  fire(t, { pp[1] - 20, pp[2] + 30 }, 2)
  got = eventually(t, function() return not t.world.exists(waiting) end, 180)
  t.check(got, "pickup_comes_once_there_is_room")
  t.wait(5)
  t.eq(weaponState(t).ammo, 8, "round_restored")

  -- no gun in hand (a sword): pickups wait; they restore whichever gun is drawn next
  equip(t, "re_ref_sword")
  local a = spawnPickup(t, { pp[1] + 2, pp[2] }, 1)
  local b = spawnPickup(t, { pp[1] - 2, pp[2] }, 2)
  t.wait(120)
  t.check(t.world.exists(a) and t.world.exists(b), "no_gun_held_pickups_wait")
  equip(t, "re_test_pistol")
  refill(t, 0, 4)
  got = eventually(t, function() return weaponState(t).ammo == 7 end, 240)
  t.check(got, "held_gun_takes_waiting_pickups", weaponState(t).ammo)

  -- a 3-round stack into a gun with room for one: one round taken, the rest stays
  refill(t, 0, 7)
  local stack = spawnPickup(t, { pp[1] + 2, pp[2] }, 3)
  got = eventually(t, function() return weaponState(t).ammo == 8 end, 180)
  t.check(got, "stack_fills_the_gun")
  t.wait(30)
  info = pickupInfo(t, stack)
  t.check(info ~= nil and info.amount == 2, "stack_keeps_the_rest", info and info.amount)
  clearPickups(t)

  -- cap: 16 pickups far away merge down to 12, no round is lost
  for i = 1, 16 do
    spawnPickup(t, { pp[1] + 30 + i * 0.75, pp[2] })
    t.wait(1)
  end
  t.wait(20)
  local ids = pickups(t)
  local total = 0
  for _, id in ipairs(ids) do
    local pi = pickupInfo(t, id)
    total = total + (pi and pi.amount or 0)
  end
  t.eq(#ids, 12, "pickups_capped_per_owner")
  t.eq(total, 16, "merged_pickups_keep_every_round")
  clearPickups(t)

  -- expiry
  local short = spawnPickup(t, { pp[1] + 30, pp[2] }, 1, { reLifetime = 1.0 })
  t.wait(30)
  t.check(t.world.exists(short), "pickup_alive_before_lifetime")
  t.wait(60)
  t.check(not t.world.exists(short), "pickup_expires")

  -- Magnetic Recall (sniper): pickups 25 blocks away come back for 20 energy
  s = equip(t, "re_test_sniperrifle")
  t.eq(s.ammoMax, 4, "sniper_ammo_max")
  refill(t, 60, 1)
  spawnPickup(t, { pp[1] + 25, pp[2] }, 1)
  spawnPickup(t, { pp[1] - 22, pp[2] }, 1)
  t.wait(60)
  t.eq(weaponState(t).ammo, 1, "far_pickups_do_not_come_by_themselves")
  fire(t, { pp[1] + 10, pp[2] + 5 }, 2, "alt")
  got = eventually(t, function() return weaponState(t).ammo == 3 end, 240)
  t.check(got, "recall_brings_far_pickups", weaponState(t).ammo)
  t.near(weaponState(t).energy, 40, 0.01, "recall_costs_20")
  -- nothing to recall: refunded
  t.wait(30)
  fire(t, { pp[1] + 10, pp[2] + 5 }, 2, "alt")
  t.wait(30)
  t.near(weaponState(t).energy, 40, 0.01, "empty_recall_is_refunded")
end
