--! tier: sim
--! tags: combat, item, projectile, reweapon, staff
--! description: re_test_icestaff Icicle Wave: one growing wave per cast, 15.6 damage to an enemy it passes, 6.5 energy, nothing beyond 15 blocks from the orb, dies on a wall and does not hit behind it
--! timeout: 1800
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
  local pp = equip(t, "re_test_icestaff")
  local px, floor = pp[1], t.world.floor()

  -- wall to the LEFT: 2 thick, 16 tall, 6 blocks from the player; a dummy right behind it
  local wx = math.floor(px) - 8
  t.world.fillRect({wx, floor, wx + 2, floor + 16}, "foreground", "dirt")
  local ids = dummies(t, { {px + 8, floor + 1.5}, {px + 25, floor + 1.5}, {wx - 2.5, floor + 1.5} })
  local near, far, behind = ids[1], ids[2], ids[3]
  local hpNear, hpFar, hpBehind = hp(t, near), hp(t, far), hp(t, behind)
  t.gt(hpNear, 16, "dummy_has_enough_health")

  -- ------------------------------------------------------------ open cast to the right
  -- aimed at the top of the enemy: an almost level cast (the wave leaves from the orb, ~2.5 blocks up)
  local maxX, maxCount = -1000, 0
  cast(t, {t.world.position(near)[1], floor + 1.5}, 62, 62 + 50, function()
    local ps = projectiles(t, pp, "re_iciclewave")
    maxCount = math.max(maxCount, #ps)
    for _, id in ipairs(ps) do maxX = math.max(maxX, t.world.position(id)[1] - px) end
  end)
  local s = weaponState(t)
  t.eq(s.attackCount, 1, "one_cast")
  t.eq(s.lastAttack.kind, "charged", "cast_is_charged")
  t.eq(maxCount, 1, "wave_is_one_projectile")
  -- 10 dps * (0.9 + 0.4) s * 1.2
  t.near(hpNear - hp(t, near), 15.6, 0.05, "wave_damage_15_6")
  t.eq(s.lastAttack.hits, 1, "wave_hit_the_enemy_once")
  t.near(s.energy, 6.5, 0.01, "cast_hit_granted_6_5_energy")
  -- range: 15 blocks of travel from the orb (which is at most ~3.5 blocks in front of the player)
  t.metric("iciclewave_max_x", maxX)
  t.gt(maxX, 8, "wave_passed_the_near_enemy")
  t.lt(maxX, 15 + 3.5, "wave_range_limit")
  t.near(hp(t, far), hpFar, 0.001, "enemy_beyond_range_untouched")

  -- ------------------------------------------------------------ cast into the wall on the left
  local minX, seen = 1000, 0
  cast(t, {wx - 2.5, floor + 2.5}, 62, 62 + 50, function()
    for _, id in ipairs(projectiles(t, pp, "re_iciclewave")) do
      seen = seen + 1
      minX = math.min(minX, t.world.position(id)[1])
    end
  end)
  s = weaponState(t)
  t.eq(s.attackCount, 2, "second_cast")
  t.gt(seen, 0, "second_wave_flew")
  t.gt(minX, wx + 2 - 1, "wave_stopped_at_the_wall")
  t.near(hp(t, behind), hpBehind, 0.001, "enemy_behind_wall_untouched")
  t.eq(s.lastAttack.hits, 0, "wall_cast_hit_nothing")
  t.near(s.energy, 6.5, 0.01, "no_energy_for_a_miss")
end
