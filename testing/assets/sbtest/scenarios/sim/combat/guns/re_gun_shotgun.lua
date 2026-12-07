--! tier: sim
--! tags: combat, item, projectile, reweapon, guns
--! description: re_test_shotgun: 8 pellets per shell, fire rate, close range beats long range, one shell back per good shot at most, Blast Jump launches the player opposite to the aim and blasts enemies away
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

-- Numbers under test (re_test_shotgun.activeitem): baseDps 11 * cycleTime 0.9 = 9.9 per shell over 8
-- pellets, x1.4 within 3 blocks, ammoMax 6, energyMax 70, Blast Jump 35 energy, launch 46 blocks/s,
-- blast 9 damage in a 5 block cone.
local SHELL = 11 * 0.9

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  local s = equip(t, "re_test_shotgun")
  local pp = t.world.playerInfo().position
  t.eq(s.ammo, 6, "ammo_starts_full")
  t.near(s.energyMax, 70, 0.01, "energy_max")
  t.near(s.secondaryCost, 35, 0.01, "blast_jump_cost")
  local sky = { pp[1] - 12, pp[2] + 30 }

  -- one shell = 8 pellets, one round of ammo
  fire(t, sky, 2)
  t.wait(3)
  t.eq(#projectiles(t, "re_gunpellet"), 8, "eight_pellets_per_shell")
  s = weaponState(t)
  t.eq(s.ammo, 5, "one_shell_per_shot")
  t.near(s.lastAttack.lastDamage, SHELL / 8, 0.01, "pellet_damage_is_shell_over_eight")
  t.wait(60)

  -- held: one shell every 0.9 s (shots at 0, 54, 108 ticks)
  local before = weaponState(t).attackCount
  fire(t, sky, 120)
  t.wait(135)
  t.between(weaponState(t).attackCount - before, 2, 3, "pump_fire_rate")
  t.eq(#pickups(t), 0, "misses_drop_no_pickups")

  -- point blank (3 blocks): most pellets hit, x1.4
  local near = spawnTarget(t, { pp[1] + 3, pp[2] + 1 })
  local far = spawnTarget(t, { pp[1] + 11, pp[2] + 1 })
  settle(t, { near, far })
  refill(t, 0, 5)
  local hpNear = hp(t, near)
  fire(t, t.world.position(near), 2)
  eventually(t, function() return hp(t, near) < hpNear end, 60)
  t.wait(10)
  local close = hpNear - hp(t, near)
  t.metric("shotgun_point_blank_damage", close)
  t.between(close, SHELL * 1.4 * 0.5, SHELL * 1.4 + 0.3, "point_blank_damage")
  s = weaponState(t)
  t.gt(s.energy, 1.0, "pellet_hits_grant_energy")
  t.lt(s.energy, 4.5 + 0.01, "energy_capped_at_four_pellet_slots")
  -- the shell comes back exactly once, however many pellets hit
  local got = eventually(t, function() return weaponState(t).ammo == 5 end, 240)
  t.check(got, "good_shot_returns_the_shell", weaponState(t).ammo)
  t.wait(90)
  t.eq(weaponState(t).ammo, 5, "one_pickup_per_shell_at_most")
  t.eq(#pickups(t), 0, "no_stray_pickups")

  -- long range (11 blocks). The near target is removed so the far one is first in the line.
  t.world.remove(near)
  t.wait(5)
  refill(t, 0, 6)
  local hpFar = hp(t, far)
  fire(t, t.world.position(far), 2)
  t.wait(60)
  local long = hpFar - hp(t, far)
  t.metric("shotgun_11_block_damage", long)
  t.lt(long, close * 0.6, "long_range_is_much_weaker")
  t.world.remove(far)
  clearPickups(t)

  -- Blast Jump straight down: a second jump (46 blocks/s up = about 8.8 blocks)
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  t.wait(30)
  pp = t.world.playerInfo().position
  refill(t, 70, 6)
  before = weaponState(t).attackCount
  fire(t, { pp[1] + 0.3, pp[2] - 10 }, 2, "alt")
  local top = pp[2]
  for _ = 1, 70 do
    t.wait(1)
    top = math.max(top, t.world.playerInfo().position[2])
  end
  t.metric("blast_jump_height", top - pp[2])
  t.between(top - pp[2], 6, 11, "blast_jump_down_launches_up")
  s = weaponState(t)
  t.near(s.energy, 35, 0.01, "blast_jump_spends_35")
  t.eq(s.ammo, 6, "blast_jump_uses_no_ammo")
  t.eq(s.attackCount, before + 1, "blast_jump_ran")
  eventually(t, function() return t.world.playerInfo().onGround end, 180)
  t.wait(10)

  -- Blast Jump forward on the ground: thrown backwards, the enemy in the cone is hurt and thrown away
  pp = t.world.playerInfo().position
  local victim = spawnTarget(t, { pp[1] + 3, pp[2] + 1 })
  settle(t, { victim })
  pp = t.world.playerInfo().position
  local vpos = t.world.position(victim)
  local hpV = hp(t, victim)
  -- aim AT the enemy: it is much shorter than the player, a level shot passes over it
  fire(t, vpos, 2, "alt")
  local minX, maxVX = pp[1], vpos[1]
  for _ = 1, 40 do
    t.wait(1)
    minX = math.min(minX, t.world.playerInfo().position[1])
    if t.world.exists(victim) then maxVX = math.max(maxVX, t.world.position(victim)[1]) end
  end
  t.metric("blast_jump_back_distance", pp[1] - minX)
  t.gt(pp[1] - minX, 3, "blast_forward_throws_player_back")
  t.near(hpV - hp(t, victim), 9, 1.0, "blast_damage")
  t.gt(maxVX - vpos[1], 1.0, "blast_knocks_enemy_away")
  t.near(weaponState(t).energy, 0, 0.01, "second_blast_spends_the_rest")

  -- no energy left: refused
  t.wait(40)
  before = weaponState(t).attackCount
  fire(t, { pp[1] + 10, pp[2] }, 2, "alt")
  t.wait(20)
  t.eq(weaponState(t).attackCount, before, "blast_refused_without_energy")
end
