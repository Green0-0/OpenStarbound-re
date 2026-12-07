--! tier: sim
--! tags: combat, item, projectile, status, reweapon, staff
--! description: re_test_icestaff Ice Field: costs 60, lasts 6 s, radius 7; enemies inside get reSlow 0.5 and +35% ice damage (wave 21.06 vs 15.6 outside), a walking monster moves at about half speed inside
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

local function has(list, name)
  for _, v in ipairs(list or {}) do if v == name then return true end end
  return false
end

function scenario.run(t)
  local pp = equip(t, "re_test_icestaff")
  local px, floor = pp[1], t.world.floor()
  local ids = dummies(t, { {px + 5, floor + 1.5}, {px + 13, floor + 1.5} })
  local inside, outside = ids[1], ids[2]
  local hpIn, hpOut = hp(t, inside), hp(t, outside)

  -- refused without energy
  secondary(t, {px + 5, pp[2]}, 20)
  local s = weaponState(t)
  t.eq(s.attackCount, 0, "field_refused_without_energy")
  s = weaponState(t, "re.refill", 100)
  t.near(s.secondaryCost, 60, 0.001, "field_cost_60")

  -- ------------------------------------------------------------ the field: stats inside / outside
  secondary(t, {px + 5, pp[2]}, 50)       -- swing 0.08 s + spread 0.45 s
  local fieldTick = 0
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "secondary", "field_is_the_secondary")
  t.near(s.energy, 40, 0.01, "field_spent_60")
  local fields = projectiles(t, pp, "re_icefield")
  t.eq(#fields, 1, "one_field_projectile")
  if fields[1] then
    local fp = t.world.position(fields[1])
    t.near(fp[1], px, 0.5, "field_centred_on_the_caster")
  end
  t.check(has(t.world.statusEffects(inside), "re_icefield"), "inside_has_re_icefield")
  t.near(t.world.stat(inside, "reSlow"), 0.5, 0.001, "inside_slowed_50_percent")
  t.near(t.world.stat(inside, "reDamageTaken_ice"), 0.35, 0.001, "inside_takes_35_percent_more_ice")
  t.check(not has(t.world.statusEffects(outside), "re_icefield"), "outside_radius_7_not_affected")
  t.near(t.world.stat(outside, "reSlow"), 0, 0.001, "outside_not_slowed")
  t.near(hp(t, inside), hpIn, 0.001, "field_itself_deals_no_damage")

  -- ------------------------------------------------------------ +35% ice damage: one wave through both
  -- an almost level cast (aimed at the top of the far dummy) passes through both
  cast(t, {t.world.position(outside)[1], floor + 1.5}, 62, 62 + 45)
  fieldTick = 50 + 5 + 62 + 45
  t.near(hpIn - hp(t, inside), 15.6 * 1.35, 0.06, "wave_inside_field_21_06")
  t.near(hpOut - hp(t, outside), 15.6, 0.05, "wave_outside_field_15_6")
  s = weaponState(t)
  t.near(s.energy, 46.5, 0.01, "wave_granted_6_5")

  -- ------------------------------------------------------------ duration 6 s, effect ends with it
  t.wait(math.max(0, 330 - fieldTick))                      -- ~5.5 s after the cast
  t.eq(#projectiles(t, pp, "re_icefield"), 1, "field_still_there_after_5_5_s")
  t.wait(60)                                                -- ~6.5 s
  t.eq(#projectiles(t, pp, "re_icefield"), 0, "field_gone_after_6_5_s")
  t.wait(50)
  t.near(t.world.stat(inside, "reSlow"), 0, 0.001, "slow_ends_with_the_field")
  t.near(t.world.stat(inside, "reDamageTaken_ice"), 0, 0.001, "vulnerability_ends_with_the_field")

  -- ------------------------------------------------------------ measured speed: a monster walking in
  t.world.remove(inside)
  t.world.remove(outside)
  weaponState(t, "re.refill", 100)
  local runner = t.world.spawnMonster("poptop", {px + 16, floor + 1.5}, {level = 1, aggressive = true})
  t.require(runner ~= nil, "runner_spawned")
  t.wait(20)
  secondary(t, {px + 5, pp[2]}, 1)
  local outSpeed, inSpeed = {}, {}
  for _ = 1, 420 do
    t.wait(1)
    if not t.world.exists(runner) then break end
    local d = t.world.position(runner)[1] - t.world.playerInfo().position[1]
    local v = math.abs(t.world.velocity(runner)[1])
    if v > 0.5 then
      if d > 8.5 and d < 15 then outSpeed[#outSpeed + 1] = v
      elseif d > 2.5 and d < 6 and t.world.stat(runner, "reSlow") > 0 then inSpeed[#inSpeed + 1] = v end
    end
    if d < 2.5 then break end
  end
  local function median(list)
    table.sort(list)
    return list[math.ceil(#list / 2)]
  end
  t.check(#outSpeed >= 8 and #inSpeed >= 8, "runner_walked_through_the_field", #outSpeed .. " samples outside, " .. #inSpeed .. " inside")
  if #outSpeed >= 8 and #inSpeed >= 8 then
    local vOut, vIn = median(outSpeed), median(inSpeed)
    t.metric("runner_speed_outside", vOut)
    t.metric("runner_speed_inside", vIn)
    t.between(vIn / vOut, 0.4, 0.6, "runner_half_speed_inside_field")
  end
end
