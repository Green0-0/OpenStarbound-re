--! tier: sim
--! tags: combat, item, projectile, reweapon, staff
--! description: re_test_tentaclestaff: Tendril Shot fires 5 pellets in a 0.36 rad fan, 2.52 each, no pierce, range 18; Tentacle Unleash snaps to the ground within 14 blocks, stab 12 + ticks of 3 for 3 s, refused without ground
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
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "paralysis", 120) end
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
  local pp = equip(t, "re_test_tentaclestaff")
  local px, floor = pp[1], t.world.floor()

  -- ------------------------------------------------------------ Tendril Shot into the open: count, fan, range
  local seen, count, angles, maxDist = {}, 0, {}, 0
  cast(t, {px + 12, pp[2] + 7}, 50, 50 + 40, function()
    local origin = t.world.playerInfo().position
    for _, id in ipairs(projectiles(t, pp, "re_tendril")) do
      local p, v = t.world.position(id), t.world.velocity(id)
      if not seen[id] then
        seen[id] = true
        count = count + 1
        angles[#angles + 1] = math.atan(v[2], v[1])
      end
      maxDist = math.max(maxDist, math.sqrt((p[1] - origin[1]) ^ 2 + (p[2] - origin[2]) ^ 2))
    end
  end)
  local s = weaponState(t)
  t.eq(s.attackCount, 1, "one_cast")
  t.eq(count, 5, "five_pellets")
  table.sort(angles)
  if #angles == 5 then
    t.near(angles[5] - angles[1], 0.36, 0.02, "fan_is_0_36_rad_wide")
    t.near(angles[2] - angles[1], 0.09, 0.02, "pellets_evenly_spread")
  end
  t.metric("tendril_max_distance", maxDist)
  -- speed 75 * 0.24 s = 18 blocks from the orb
  t.between(maxDist, 15, 18 + 3.5, "pellet_range_18_blocks")
  t.eq(s.lastAttack.hits, 0, "open_cast_hit_nothing")

  -- ------------------------------------------------------------ pellets into two enemies in a line: damage, no pierce
  -- level 6 poptops are 2.6 blocks wide and shove each other apart: keep a clear gap
  local ids = dummies(t, { {px + 4.5, floor + 1.5}, {px + 9.5, floor + 1.5}, {px + 27, floor + 1.5} })
  local front, back, far = ids[1], ids[2], ids[3]
  local hpFront, hpBack, hpFar = hp(t, front), hp(t, back), hp(t, far)
  local fp = t.world.position(front)
  cast(t, {fp[1], fp[2] + 0.4}, 50, 50 + 40)
  s = weaponState(t)
  local pellet = 10 * (0.7 + 0.35) * 1.2 / 5                   -- 2.52
  local dFront, dBack = hpFront - hp(t, front), hpBack - hp(t, back)
  local hits = s.lastAttack.hits
  t.metric("tendril_hits", hits)
  t.between(hits, 3, 5, "most_pellets_hit_up_close")           -- with pierce the same pellets would also hit the one behind: > 5
  t.near(dFront + dBack, hits * pellet, 0.03, "every_pellet_hit_deals_2_52")
  t.gt(dFront, pellet * 2.5, "front_enemy_takes_most_pellets")
  t.near(s.energy, 1.75 * math.min(3, hits), 0.01, "three_hit_slots_pay_1_75_each")
  t.near(hp(t, far), hpFar, 0.001, "enemy_beyond_range_untouched")
  t.world.remove(front)
  t.world.remove(back)
  t.world.remove(far)

  -- ------------------------------------------------------------ Tentacle Unleash on a caged enemy
  -- a 4 wide, 3 deep pen 10 blocks away keeps the dummy in the tentacle while it gets knocked around
  local cx = math.floor(px) + 10
  t.world.fillRect({cx - 3, floor, cx - 2, floor + 3}, "foreground", "dirt")
  t.world.fillRect({cx + 2, floor, cx + 3, floor + 3}, "foreground", "dirt")
  ids = dummies(t, { {cx, floor + 1.5} })
  local caged = ids[1]
  t.gt(hp(t, caged), 31, "dummy_has_enough_health")

  s = weaponState(t, "re.refill", 120)
  t.near(s.secondaryCost, 50, 0.001, "unleash_cost_50")
  local attacks = s.attackCount

  -- no ground under the target area (straight up, 14 blocks: more than maxDrop 10 above the floor)
  secondary(t, {px, pp[2] + 40}, 30)
  s = weaponState(t)
  t.eq(s.attackCount, attacks, "refused_without_ground")
  t.near(s.energy, 120, 0.01, "nothing_spent_when_refused")

  -- aim above the pen (the line of sight passes over its wall); the tentacle snaps to the floor
  local sample, events = damageLog(t, caged)
  local alive, tx, ty = 0, nil, nil
  secondary(t, {cx, floor + 6}, 270, function(tick)
    sample(tick)
    for _, id in ipairs(projectiles(t, pp, "re_tentacle")) do
      alive = alive + 1
      local p = t.world.position(id)
      tx, ty = p[1], p[2]
    end
  end)
  s = weaponState(t)
  t.eq(s.attackCount, attacks + 1, "unleash_used")
  t.near(s.energy, 70, 0.01, "unleash_spent_50_and_gained_nothing")
  t.require(tx ~= nil, "tentacle_spawned")
  t.near(tx, cx, 0.6, "tentacle_at_the_aimed_column")
  t.near(ty, floor, 0.6, "tentacle_snapped_to_the_ground")
  t.metric("tentacle_life_ticks", alive)
  -- 0.2 s eruption + 3 s + 0.2 s retract
  t.between(alive, 198, 212, "tentacle_lasts_3_4_s")
  -- stab 12, then a tick of 3 every 0.55 s for 3 s (the first tick may land with the stab)
  local amountsOk, stab = true, 0
  for _, e in ipairs(events) do
    local a = e.amount
    if math.abs(a - 12) < 0.03 or math.abs(a - 15) < 0.03 then stab = stab + 1
    elseif math.abs(a - 3) > 0.03 then amountsOk = false end
  end
  t.eq(stab, 1, "one_initial_stab_of_12")
  t.check(amountsOk, "every_other_hit_is_a_tick_of_3")
  local ticks = (total(events) - 12) / 3
  t.metric("tentacle_ticks", ticks)
  t.between(ticks, 4.99, 6.01, "five_or_six_ticks_in_3_s")
  t.require(#events >= 2, "tentacle_hit_more_than_once")
  t.lt(events[1].tick, 30, "stab_lands_within_0_5_s")
  t.between(events[#events].tick - events[1].tick, 120, 190, "ticks_spread_over_the_3_s")

  -- range: aiming 40 blocks away puts it at most 14 blocks from the caster
  tx = nil
  secondary(t, {px + 40, pp[2] + 9.5}, 20, function()
    for _, id in ipairs(projectiles(t, pp, "re_tentacle")) do tx = t.world.position(id)[1] end
  end)
  t.require(tx ~= nil, "second_tentacle_spawned")
  t.between(tx - px, 12, 14.05, "tentacle_range_limit_14")
end
