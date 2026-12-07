--! tier: sim
--! tags: combat, item, projectile, reweapon, staff
--! description: re_test_firestaff: Flare Bomb direct hit 7.68 + explosion 11.52, brakes and explodes where it stops (16.5 blocks), explosion radius 3.9; Ember Ring distance bonus, burn DOT, knockback, radius limit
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
  local pp = equip(t, "re_test_firestaff")
  local px, floor = pp[1], t.world.floor()

  -- ------------------------------------------------------------ direct hit: bomb + explosion
  -- two dummies side by side: the bomb hits one of them (whichever wandered in front), its
  -- explosion (radius 3.9) hits both
  local ids = dummies(t, { {px + 8, floor + 1.5}, {px + 9.5, floor + 1.5} })
  local a, b = ids[1], ids[2]
  local hpA, hpB = hp(t, a), hp(t, b)
  t.gt(math.min(hpA, hpB), 20, "dummy_has_enough_health")
  local ap, bp = t.world.position(a), t.world.position(b)
  local front = ap[1] < bp[1] and ap or bp
  cast(t, {front[1], floor + 1.2}, 80, 80 + 60)
  local s = weaponState(t)
  t.eq(s.attackCount, 1, "one_cast")
  -- 10 dps * (1.2 + 0.4) s * 1.2 = 19.2: 40% bomb (7.68), 60% explosion (11.52)
  local dA, dB = hpA - hp(t, a), hpB - hp(t, b)
  t.near(math.max(dA, dB), 19.2, 0.06, "direct_hit_bomb_plus_explosion_19_2")
  t.near(math.min(dA, dB), 11.52, 0.05, "neighbour_takes_the_explosion_11_52")
  t.eq(s.lastAttack.hits, 3, "three_hits_bomb_explosion_explosion")
  t.near(s.energy, 8, 0.01, "two_hit_slots_pay_8_energy")
  t.world.remove(a)
  t.world.remove(b)

  -- ------------------------------------------------------------ nothing in the way: brakes, stops, explodes
  -- cast up into the open air (about 25 degrees): the bomb touches nothing, so it can only
  -- explode because it stopped. A dummy on the ground far below the stop point stays untouched.
  ids = dummies(t, { {px + 17, floor + 1.5} })
  local far = ids[1]
  local hpF = hp(t, far)
  local maxDist, alive, firstSpeed, lastSpeed, explosions, lastPos, blastPos = 0, 0, nil, nil, 0, nil, nil
  cast(t, {px + 15, pp[2] + 7}, 80, 80 + 90, function()
    local origin = t.world.playerInfo().position
    for _, id in ipairs(projectiles(t, pp, "re_flarebomb")) do
      alive = alive + 1
      lastPos = t.world.position(id)
      maxDist = math.max(maxDist, math.sqrt((lastPos[1] - origin[1]) ^ 2 + (lastPos[2] - origin[2]) ^ 2))
      local v = t.world.velocity(id)
      lastSpeed = math.sqrt(v[1] * v[1] + v[2] * v[2])
      firstSpeed = firstSpeed or lastSpeed
    end
    local ex = projectiles(t, pp, "re_flareexplosion")
    explosions = math.max(explosions, #ex)
    if ex[1] then blastPos = t.world.position(ex[1]) end
  end)
  s = weaponState(t)
  t.eq(s.attackCount, 2, "second_cast")
  t.metric("flarebomb_stop_distance", maxDist)
  t.metric("flarebomb_flight_ticks", alive)
  t.between(alive, 48, 60, "bomb_flew_about_0_9_s")
  t.gt(firstSpeed or 0, 40, "bomb_starts_fast")
  t.lt(lastSpeed or 100, 8, "bomb_almost_stopped_before_exploding")
  -- 55 * 0.9 / 3 = 16.5 blocks from the orb, which is up to ~3.5 blocks from the player's centre
  t.between(maxDist, 15.5, 16.5 + 3.5, "bomb_stopped_16_5_blocks_from_the_orb")
  t.eq(explosions, 1, "exploded_when_it_stopped")
  if blastPos and lastPos then
    t.lt(math.sqrt((blastPos[1] - lastPos[1]) ^ 2 + (blastPos[2] - lastPos[2]) ^ 2), 1, "explosion_where_the_bomb_stopped")
  end
  t.eq(s.lastAttack.hits, 0, "air_burst_hit_nothing")
  t.near(hp(t, far), hpF, 0.001, "outside_blast_radius_untouched")
  t.world.remove(far)

  -- ------------------------------------------------------------ Ember Ring
  ids = dummies(t, { {px + 3, floor + 1.5}, {px + 9.5, floor + 1.5} })
  local close, out = ids[1], ids[2]
  local hpO = hp(t, out)
  s = weaponState(t, "re.refill", 100)
  t.near(s.secondaryCost, 35, 0.001, "ring_cost_35")
  local sample, events = damageLog(t, close)
  local cp, origin = t.world.position(close), t.world.playerInfo().position
  local dist = math.sqrt((cp[1] - origin[1]) ^ 2 + (cp[2] - origin[2]) ^ 2)
  local x0 = cp[1]
  local maxPush = 0
  secondary(t, cp, 300, function(tick)
    sample(tick)
    if tick < 60 and t.world.exists(close) then maxPush = math.max(maxPush, t.world.position(close)[1] - x0) end
  end)
  s = weaponState(t)
  t.near(s.energy, 65, 0.01, "ring_spent_35_and_gained_nothing")
  t.require(#events >= 1, "ring_hit_the_close_enemy")
  -- 9 flat * (1 + clamp(0.6 - 0.12 * distance, 0, 0.6))
  local expected = 9 * (1 + math.max(0, math.min(0.6, 0.6 - 0.12 * dist)))
  t.metric("ring_distance", dist)
  t.near(events[1].amount, expected, 0.35, "ring_hit_with_distance_bonus")
  t.lt(events[1].tick, 20, "ring_reaches_3_blocks_within_0_3_s")
  -- burn: 60% of the hit over 3 s in 6 ticks
  t.eq(#events, 7, "hit_plus_six_burn_ticks")
  t.near(total(events), events[1].amount * 1.6, 0.05, "burn_adds_60_percent_of_the_hit")
  t.gt(maxPush, 1.5, "ring_knocked_the_enemy_back")
  t.near(hp(t, out), hpO, 0.001, "enemy_outside_ring_radius_untouched")
end
