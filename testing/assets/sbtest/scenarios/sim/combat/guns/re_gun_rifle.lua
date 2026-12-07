--! tier: sim
--! tags: combat, item, projectile, reweapon, guns
--! description: re_test_assaultrifle: 30 rounds, automatic fire rate and ammo use, misses return nothing, every third hit drops a 3-round pickup, Overclock (+60% fire rate, no energy from hits, vent lockout)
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

-- Numbers under test (re_test_assaultrifle.activeitem): baseDps 10.5 * cycleTime 0.11 = 1.155 per
-- round, 9.1 rounds/s, ammoMax 30, energy 0.55 per hit, Overclock 50 energy: 4 s at +60%, 1 s vent.
local ROUND = 10.5 * 0.11

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  local s = equip(t, "re_test_assaultrifle")
  local pp = t.world.playerInfo().position
  t.eq(s.ammo, 30, "ammo_starts_full")
  t.near(s.energyMax, 100, 0.01, "energy_max")
  t.near(s.secondaryCost, 50, 0.01, "overclock_cost")
  local sky = { pp[1] - 20, pp[2] + 30 }

  -- hold for one second into the sky: 9.1 rounds/s, one round of ammo each, nothing comes back
  fire(t, sky, 60)
  t.wait(70)
  s = weaponState(t)
  t.metric("rifle_rounds_per_second", s.attackCount)
  t.between(s.attackCount, 9, 10, "auto_fire_rate")
  t.eq(s.ammo, 30 - s.attackCount, "one_round_per_shot")
  t.near(s.lastAttack.lastDamage, ROUND, 0.01, "damage_per_round_is_dps_times_cycle")
  local after = s.ammo
  t.wait(120)
  t.eq(#pickups(t), 0, "misses_drop_no_pickups")
  t.eq(weaponState(t).ammo, after, "misses_return_no_ammo")

  -- hits: the target stands 9 blocks away, outside the 6 block magnet radius, so the
  -- pickups stay where they fall and can be counted. Three short bursts (bloom recovers between).
  local target = spawnTarget(t, { pp[1] + 9, pp[2] + 1 })
  settle(t, { target })
  equip(t, "re_test_assaultrifle")        -- a fresh rifle: attackCount restarts at 0
  local hp0 = hp(t, target)
  for _ = 1, 3 do
    fire(t, t.world.position(target), 26)
    t.wait(50)
  end
  t.wait(60)
  s = weaponState(t)
  local hits = math.floor(s.energy / 0.55 + 0.5)
  t.metric("rifle_hits", hits)
  t.gt(hits, 2, "rifle_hits_landed")
  t.near(s.energy, hits * 0.55, 0.01, "energy_per_hit")
  t.near(hp0 - hp(t, target), hits * ROUND, 0.5 + hits * 0.05, "hit_damage_matches_rounds")
  local total, count = 0, 0
  for _, id in ipairs(pickups(t)) do
    local info = pickupInfo(t, id)
    if info then
      count = count + 1
      total = total + info.amount
      t.eq(info.amount, 3, "pickup_is_a_bundle_of_three")
    end
  end
  t.metric("rifle_pickups", count)
  -- rounds that were already collected (a pickup that popped into the magnet radius) count too
  local collected = s.ammo - (30 - s.attackCount)
  t.eq(total + collected, 3 * math.floor(hits / 3), "every_third_hit_drops_three_rounds")
  clearPickups(t)

  -- Overclock: 50 energy, +60% fire rate
  refill(t, 100, 30)
  local before = weaponState(t).attackCount
  fire(t, sky, 2, "alt")
  t.wait(16)
  s = weaponState(t)
  t.near(s.energy, 50, 0.01, "overclock_spends_50")
  local started = t.tick()
  before = s.attackCount
  fire(t, sky, 60)
  t.wait(70)
  s = weaponState(t)
  local hot = s.attackCount - before
  t.metric("rifle_overclocked_rounds_per_second", hot)
  t.between(hot, 14, 16, "overclocked_fire_rate")

  -- hits pay no energy while it runs
  fire(t, t.world.position(target), 20)
  t.wait(30)
  t.near(weaponState(t).energy, 50, 0.01, "no_energy_from_hits_while_overclocked")

  -- 4 s after the start it vents for 1 s: the trigger does nothing
  t.wait(math.max(1, 4 * 60 + 25 - (t.tick() - started)))
  before = weaponState(t).attackCount
  fire(t, sky, 15)
  t.wait(20)
  t.eq(weaponState(t).attackCount, before, "vent_blocks_fire")
  t.wait(50)
  fire(t, sky, 15)
  t.wait(20)
  t.gt(weaponState(t).attackCount, before, "fires_again_after_vent")
end
