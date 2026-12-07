--! tier: sim
--! tags: combat, item, projectile, reweapon, guns
--! description: re_test_pistol: 8 rounds, semi-auto with buffered clicks, damage per shot, fire rate cap, pickup returns the round, dry fire, reserve trickle, Ricochet Mark (tag + ricochet to the next enemy)
--! timeout: 3000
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

-- Numbers under test (re_test_pistol.activeitem): baseDps 9.5 * cycleTime 0.34 = 3.23 per shot,
-- ammoMax 8, energyMax 60, Ricochet Mark 30 energy, ricochet = 75% of the shot.
local SHOT = 9.5 * 0.34

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  local s = equip(t, "re_test_pistol")
  local pp = t.world.playerInfo().position
  t.eq(s.ammo, 8, "ammo_starts_full")
  t.eq(s.ammoMax, 8, "ammo_max")
  t.near(s.energyMax, 60, 0.01, "energy_max")
  t.near(s.secondaryCost, 30, 0.01, "mark_cost")

  local sky = { pp[1] - 20, pp[2] + 30 }

  -- semi-auto: holding the trigger fires exactly one shot
  fire(t, sky, 40)
  t.wait(4)
  s = weaponState(t)
  t.eq(s.ammo, 7, "shot_spent_one_round")
  t.near(s.lastAttack.lastDamage, SHOT, 0.01, "damage_per_shot_is_dps_times_cycle")
  t.wait(45)
  t.eq(weaponState(t).attackCount, 1, "semi_auto_hold_fires_once")

  -- a click made during the cycle (20 ticks) is buffered, not dropped
  fire(t, sky, 2)
  t.wait(8)
  t.world.playerFire("primary", 2, sky)
  t.wait(40)
  t.eq(weaponState(t).attackCount, 3, "click_during_cycle_is_buffered")

  -- mashing faster than the cycle is capped by the cycle: 6 clicks in 60 ticks = 3 shots (+1 buffered)
  refill(t, 0, 8)
  local before = weaponState(t).attackCount
  t.world.playerAim(sky)
  t.wait(3)
  for _ = 1, 6 do
    t.world.playerFire("primary", 2, sky)
    t.wait(10)
  end
  local mashed = weaponState(t).attackCount - before
  t.metric("pistol_shots_from_6_clicks_in_60_ticks", mashed)
  t.between(mashed, 3, 4, "fire_rate_capped_by_cycle")
  t.wait(40)

  -- dry fire: nothing happens (no attack, no softlock), and the gun fires again once it has a round
  refill(t, 0, 0)
  before = weaponState(t).attackCount
  fire(t, sky, 2)
  t.wait(20)
  s = weaponState(t)
  t.eq(s.attackCount, before, "empty_gun_does_not_fire")
  t.eq(s.state, "idle", "empty_gun_stays_idle")
  refill(t, 0, 1)
  fire(t, sky, 2)
  t.wait(10)
  s = weaponState(t)
  t.eq(s.attackCount, before + 1, "fires_again_with_a_round")
  t.eq(s.ammo, 0, "last_round_spent")

  -- reserve: an empty gun gets a round back after 3 s + 1.2 s (never a dead weapon), up to 2
  t.wait(150)
  t.eq(weaponState(t).ammo, 0, "no_reserve_before_delay")
  local got = eventually(t, function() return weaponState(t).ammo >= 1 end, 150)
  t.check(got, "reserve_round_after_delay", weaponState(t).ammo)

  -- two targets in a row: A at 5 blocks, B behind it at 9
  local a = spawnTarget(t, { pp[1] + 5, pp[2] + 1 })
  local b = spawnTarget(t, { pp[1] + 9, pp[2] + 1 })
  settle(t, { a, b })
  refill(t, 0, 8)
  local hpA, hpB = hp(t, a), hp(t, b)

  -- a hit: damage, energy, and the round comes back as a pickup
  fire(t, t.world.position(a), 2)
  local hit = eventually(t, function() return hp(t, a) < hpA end, 90)
  t.check(hit, "bullet_damaged_target")
  t.metric("pistol_hit_damage", hpA - hp(t, a))
  t.near(hpA - hp(t, a), SHOT, 0.35, "hit_damage_matches_shot")
  -- the damage notification reaches the weapon a few ticks after the health drops
  eventually(t, function() return weaponState(t).energy > 0 end, 40)
  t.near(weaponState(t).energy, 5 * 0.34, 0.01, "hit_grants_energy_budget")
  got = eventually(t, function() return weaponState(t).ammo == 8 end, 300)
  t.check(got, "pickup_returned_the_round", weaponState(t).ammo)
  t.near(hp(t, b), hpB, 0.001, "unmarked_shot_stops_at_first_enemy")

  -- Ricochet Mark: the dart tags A (status effect, 30 energy, no energy back) ...
  refill(t, 60, 8)
  hpA = hp(t, a)
  fire(t, t.world.position(a), 2, "alt")
  local marked = eventually(t, function()
    for _, name in ipairs(t.world.statusEffects(a) or {}) do
      if name == "re_ricochetmark" then return true end
    end
    return false
  end, 90)
  t.check(marked, "dart_marks_target")
  t.near(weaponState(t).energy, 30, 0.01, "mark_costs_30_and_dart_grants_none")
  t.near(hpA - hp(t, a), 2, 0.3, "dart_token_damage")
  t.wait(25)

  -- ... and a primary shot into A now also damages B for 75%
  hpA, hpB = hp(t, a), hp(t, b)
  fire(t, t.world.position(a), 2)
  local ricochet = eventually(t, function() return hp(t, b) < hpB end, 120)
  t.check(ricochet, "ricochet_damaged_second_enemy")
  t.metric("ricochet_damage", hpB - hp(t, b))
  t.near(hpB - hp(t, b), SHOT * 0.75, 0.35, "ricochet_is_75_percent")
  t.near(hpA - hp(t, a), SHOT, 0.35, "marked_target_takes_the_normal_shot")
end
