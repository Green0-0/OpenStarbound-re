--! tier: sim
--! tags: combat, item, projectile, movement, reweapon, staff
--! description: re_test_windstaff: Hurricane ticks 3.0 every 0.25 s on an enemy inside, brakes, travels 11.6 blocks, fades after 2.2 s; Updraft launches the player ~10 blocks, hits 4, restores the air charge
--! timeout: 2400
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- ---------------------------------------------------------------- helpers (same in every re_staff_* scenario)

-- The held re-weapon's own view of itself ("re.weaponState" / "re.refill" entity messages).
local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

-- Moves the player 20 blocks left of the spawn point and equips `item`. Returns the player position.
local function equip(t, item)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 20, sp[2]})
  t.require(t.world.playerEquip("primary", item), "weapon_equipped")
  -- level 6 poptops hit back even while stunned and would kill the test player
  t.world.applyStatusEffect(t.world.playerId(), "invulnerable", 600)
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, item, "weapon_in_hand")
  return t.world.playerInfo().position
end

-- Passive level 6 poptops (a level 1 one has only 27 hp; the level scales health, not armour:
-- protection and resistances stay 0), slowed. They still wander about a block per second.
local function dummies(t, positions)
  local ids = {}
  for i, pos in ipairs(positions) do
    ids[i] = t.world.spawnMonster("poptop", pos, {level = 6, aggressive = false})
    t.require(ids[i] ~= nil, "dummy_" .. i .. "_spawned")
  end
  t.wait(30)
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "stun", 120) end
  t.wait(5)
  return ids
end

local function hp(t, id)
  if not t.world.exists(id) then return 0 end
  return t.world.health(id)[1]
end

-- Returns sample(tick) and the list it fills with { tick, amount } for every health loss of `id`.
local function damageLog(t, id)
  local last, events = hp(t, id), {}
  return function(tick)
    local h = hp(t, id)
    if h < last - 1e-4 then events[#events + 1] = { tick = tick, amount = last - h } end
    last = h
  end, events
end

local function total(events)
  local sum = 0
  for _, e in ipairs(events) do sum = sum + e.amount end
  return sum
end

-- Ids of the projectiles of type `name` within 60 blocks of `pos` (world.entityName is the
-- projectile type; world.entityTypeName knows no projectiles).
local function projectiles(t, pos, name)
  local out = {}
  for _, id in ipairs(t.world.entities({pos[1] - 60, pos[2] - 30, pos[1] + 60, pos[2] + 50}, {"projectile"})) do
    if world.entityName(id) == name then out[#out + 1] = id end
  end
  return out
end

-- Holds primary for `hold` ticks aiming at `aim` (a full charge), then keeps running until
-- `ticks` ticks have passed in total; each(tick) is called after every tick.
local function cast(t, aim, hold, ticks, each)
  t.world.playerFire("primary", hold, aim)
  for tick = 1, ticks do
    t.wait(1)
    if each then each(tick) end
  end
end

-- Taps the secondary aiming at `aim`, then runs `ticks` ticks.
local function secondary(t, aim, ticks, each)
  t.world.playerFire("alt", 3, aim)
  for tick = 1, ticks do
    t.wait(1)
    if each then each(tick) end
  end
end

function scenario.run(t)
  local pp = equip(t, "re_test_windstaff")
  local px, floor = pp[1], t.world.floor()

  -- ------------------------------------------------------------ Hurricane
  local ids = dummies(t, { {px + 11, floor + 1.5}, {px + 22, floor + 1.5} })
  local target, far = ids[1], ids[2]
  local hpF = hp(t, far)
  local sample, events = damageLog(t, target)
  local maxX, alive, firstSpeed, lastSpeed = -1000, 0, nil, nil
  -- aimed at the top of the enemy: an almost level cast, so the ball ends its drift hovering over it
  cast(t, {t.world.position(target)[1], floor + 1.6}, 74, 74 + 160, function(tick)
    sample(tick)
    for _, id in ipairs(projectiles(t, pp, "re_hurricane")) do
      alive = alive + 1
      maxX = math.max(maxX, t.world.position(id)[1] - px)
      local v = t.world.velocity(id)
      lastSpeed = math.sqrt(v[1] * v[1] + v[2] * v[2])
      firstSpeed = firstSpeed or lastSpeed
    end
  end)
  local s = weaponState(t)
  t.eq(s.attackCount, 1, "one_cast")
  t.metric("hurricane_ticks", #events)
  t.metric("hurricane_max_x", maxX)
  t.metric("hurricane_life_ticks", alive)
  -- 10 dps * (1.1 + 0.4) s * 1.2 = 18 is six ticks: 3.0 each
  t.between(#events, 4, 8, "hurricane_tick_count")
  local amountsOk, gapsOk = true, true
  for i, e in ipairs(events) do
    if math.abs(e.amount - 3.0) > 0.02 then amountsOk = false end
    if i > 1 and e.tick - events[i - 1].tick < 14 then gapsOk = false end
  end
  t.check(amountsOk, "every_tick_deals_3_0", events[1] and events[1].amount)
  t.check(gapsOk, "ticks_at_least_0_25_s_apart")
  if #events >= 2 then t.between(events[2].tick - events[1].tick, 14, 17, "tick_interval_0_25_s") end
  t.eq(s.lastAttack.hits, #events, "weapon_saw_every_tick")
  t.near(s.energy, 1.25 * math.min(6, #events), 0.01, "first_six_ticks_pay_1_25_each")
  -- thrown fast, brakes to a crawl, fades: 11.6 blocks from the orb, 2.2 s
  t.gt(firstSpeed or 0, 12, "hurricane_starts_fast")
  t.between(lastSpeed or 0, 2, 4, "hurricane_ends_slow")
  t.between(maxX, 11.6, 11.6 + 3.5, "hurricane_travels_11_6_blocks")
  t.between(alive, 126, 138, "hurricane_lives_2_2_s")
  t.near(hp(t, far), hpF, 0.001, "enemy_beyond_range_untouched")
  t.world.remove(target)
  t.world.remove(far)

  -- ------------------------------------------------------------ Updraft
  ids = dummies(t, { {px + 2.5, floor + 1.5} })
  local bystander = ids[1]
  local hpB, yB = hp(t, bystander), t.world.position(bystander)[2]
  s = weaponState(t, "re.refill", 90)
  t.near(s.secondaryCost, 30, 0.001, "updraft_cost_30")
  local y0 = t.world.playerInfo().position[2]
  local maxY, maxYB = y0, yB
  secondary(t, {px + 5, pp[2]}, 70, function()
    maxY = math.max(maxY, t.world.playerInfo().position[2])
    if t.world.exists(bystander) then maxYB = math.max(maxYB, t.world.position(bystander)[2]) end
  end)
  s = weaponState(t)
  t.near(s.energy, 60, 0.01, "updraft_spent_30")
  t.metric("updraft_height", maxY - y0)
  -- launch speed 50 under 120 blocks/s^2: 10.4 blocks (a jump is 7.3)
  t.between(maxY - y0, 8.5, 12, "updraft_launches_the_player")
  t.near(hpB - hp(t, bystander), 4, 0.02, "gust_hits_for_4")
  t.gt(maxYB - yB, 1, "gust_throws_the_enemy_up")
  t.world.remove(bystander)
  t.require(t.waitUntil(function() return t.world.playerInfo().onGround end, 240, "landed"), "player_landed")
  t.wait(10)

  -- ------------------------------------------------------------ Updraft gives the air charge back
  local aim = {px + 10, pp[2] + 6}
  t.world.playerControl({ jump = true }, 8)
  t.wait(14)
  t.check(not t.world.playerInfo().onGround, "airborne")
  t.world.playerFire("primary", 12, aim)      -- uses the one air charge of this airtime, cancelled
  t.wait(22)
  secondary(t, aim, 8)                        -- updraft in the air
  t.world.playerFire("primary", 40, aim)
  t.wait(16)
  s = weaponState(t)
  t.eq(s.state, "charging", "charging_after_the_updraft")
  t.check(s.airFrozen == true, "air_charge_available_again")
  local ya = t.world.playerInfo().position[2]
  t.wait(15)
  t.near(t.world.playerInfo().position[2], ya, 0.05, "hangs_in_the_air_while_charging")
  t.gt(ya - y0, 3, "charging_above_the_ground")
end
