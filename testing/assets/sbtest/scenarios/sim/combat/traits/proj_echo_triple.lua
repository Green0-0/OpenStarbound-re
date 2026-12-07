--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: re_echo_shot (second projectile 0.2 s later from the SAME point after the player teleported away, both at 60% damage, energy split, one ammo pickup) and re_triple_shot (3 projectiles at 50% each, one round per pull); both together fire 6
--! timeout: 3000
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- ---------------------------------------------------------------- helpers (copied into every proj_* / charge_* scenario)

-- Entity message to the held re-weapon ("re.weaponState", "re.refill", trait debug messages).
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

-- Equips `item` with the given bound traits (replaces the weapon in hand).
local function equip(t, item, traits)
  local descriptor = item
  if traits and #traits > 0 then
    local list = {}
    for _, id in ipairs(traits) do list[#list + 1] = { id = id, source = "bound" } end
    descriptor = { name = item, count = 1, parameters = { reTraits = list } }
  end
  local label = item .. (traits and #traits > 0 and ("+" .. table.concat(traits, "+")) or "")
  t.require(t.world.playerEquip("primary", descriptor), "equipped_" .. label)
  t.wait(20)
  local s = weaponState(t)
  t.eq(#(s.traits or {}), traits and #traits or 0, "traits_active_" .. label)
  return s
end

-- A stunned, passive poptop (60 hp, no protection) at `pos`.
local function spawnTarget(t, pos)
  local id = t.world.spawnMonster("poptop", pos, { level = 1, aggressive = false })
  t.require(id ~= nil, "target_spawned")
  return id
end

-- Stunned as soon as they exist (a free poptop wanders off within half a second), then
-- given time to drop to the ground.
local function settle(t, ids)
  t.wait(2)
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "stun", 120) end
  t.wait(33)
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "stun", 120) end
  -- landed by now: paralysis pins them (stun alone only slows a poptop, and it wanders)
  for _, id in ipairs(ids) do t.world.applyStatusEffect(id, "paralysis", 120) end
  t.wait(2)
end

local function hp(t, id) return t.world.health(id)[1] end

-- Aims, waits for the arm, then holds primary for `ticks` ticks.
local function fire(t, aim, ticks)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire("primary", ticks or 2, aim)
end

local function projectilesIn(t, rect) return t.world.entities(rect, { "projectile" }) end

local BASE = 9 * 0.4     -- re_ref_gun: baseDps * cycleTime
local ENERGY = 5 * 0.4   -- energy budget of one shot

-- Fires one shot at `aim` and records every projectile that shows up in `rect` during
-- `ticks` ticks: returns a list of { id, tick, position } in order of appearance.
-- onFirst (optional) is called once, on the tick the first projectile is seen.
local function watchShot(t, aim, rect, ticks, onFirst)
  fire(t, aim, 2)
  local seen, order = {}, {}
  for i = 1, ticks do
    t.wait(1)
    for _, id in ipairs(projectilesIn(t, rect)) do
      if not seen[id] then
        seen[id] = true
        order[#order + 1] = { id = id, tick = i, position = t.world.position(id) }
        if #order == 1 and onFirst then onFirst() end
      end
    end
  end
  return order
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  local floor = t.world.floor()
  local home = t.world.playerInfo().position
  local sky = { home[1] - 80, home[2] + 4, home[1] + 80, home[2] + 78 }
  local up = { home[1] + 30, home[2] + 30 }

  -- ------------------------------------------------------------ echo: same origin after the player moved
  equip(t, "re_ref_gun", { "re_echo_shot" })
  local away = { home[1] - 40, home[2] }
  local shots = watchShot(t, up, sky, 30, function() t.world.playerSetPosition(away) end)
  t.eq(#shots, 2, "echo_fires_a_second_projectile")
  if #shots == 2 then
    t.between(shots[2].tick - shots[1].tick, 11, 13, "echo_delay_0_2_seconds")
    local dx, dy = shots[2].position[1] - shots[1].position[1], shots[2].position[2] - shots[1].position[2]
    -- both are first seen at the same point of the same path: the echo started where the
    -- first shot started, not at the player (who is 40 blocks away by then)
    t.lt(math.sqrt(dx * dx + dy * dy), 0.5, "echo_fires_from_the_original_position_and_direction")
    t.gt(math.abs(shots[2].position[1] - t.world.playerInfo().position[1]), 30, "player_was_far_away_when_the_echo_fired")
  end
  t.eq(weaponState(t).ammo, 7, "echo_costs_one_round_per_trigger_pull")
  t.world.playerSetPosition(home)
  t.wait(30)

  -- ------------------------------------------------------------ damage, energy, pickups
  local target = spawnTarget(t, { home[1] + 10, home[2] + 1 })
  settle(t, { target })
  local ground = { home[1] - 4, floor, home[1] + 20, floor + 10 }

  equip(t, "re_ref_gun")
  local before = hp(t, target)
  fire(t, t.world.position(target), 2)
  t.wait(50)
  t.near(before - hp(t, target), BASE, 0.01, "plain_shot_damage")
  local pickups0 = #projectilesIn(t, ground)

  equip(t, "re_ref_gun", { "re_echo_shot" })
  t.world.applyStatusEffect(target, "stun", 120)
  before = hp(t, target)
  fire(t, t.world.position(target), 2)
  t.wait(50)
  local s = weaponState(t)
  t.eq(s.lastAttack.hits, 2, "echo_both_projectiles_hit")
  t.near(before - hp(t, target), 2 * 0.6 * BASE, 0.01, "echo_each_projectile_deals_60_percent")
  t.near(s.energy, ENERGY, 0.01, "echo_energy_budget_split_not_doubled")
  t.eq(#projectilesIn(t, ground) - pickups0, 1, "echo_drops_one_ammo_pickup_not_two")

  -- ------------------------------------------------------------ triple
  equip(t, "re_ref_gun", { "re_triple_shot" })
  shots = watchShot(t, up, sky, 20)
  t.eq(#shots, 3, "triple_fires_three_projectiles")
  t.eq(weaponState(t).ammo, 7, "triple_costs_one_round_per_trigger_pull")

  -- point blank so the whole arc lands
  local close = spawnTarget(t, { home[1] + 4, home[2] + 1 })
  settle(t, { close })
  -- (a projectile of the arc that passes the close target may still hit the one behind it)
  local function both() return hp(t, close) + hp(t, target) end
  t.world.applyStatusEffect(target, "stun", 120)
  before = both()
  fire(t, t.world.position(close), 2)
  t.wait(40)
  s = weaponState(t)
  local hits = s.lastAttack.hits
  t.gt(hits, 0, "triple_hit_the_close_target")
  t.near((before - both()) / math.max(1, hits), 0.5 * BASE, 0.01, "triple_each_projectile_deals_half_damage")
  t.near(s.energy, ENERGY * hits / 3, 0.01, "triple_energy_budget_split_over_three")
  t.metric("triple_hits_point_blank", hits)

  -- ------------------------------------------------------------ both: 3 x 2 projectiles at 0.5 x 0.6
  equip(t, "re_ref_gun", { "re_triple_shot", "re_echo_shot" })
  shots = watchShot(t, up, sky, 30)
  t.eq(#shots, 6, "triple_and_echo_multiply_to_six_projectiles")
  t.eq(weaponState(t).ammo, 7, "triple_and_echo_still_one_round")
  t.world.applyStatusEffect(close, "stun", 120)
  t.world.applyStatusEffect(target, "stun", 120)
  before = both()
  fire(t, t.world.position(close), 2)
  t.wait(50)
  s = weaponState(t)
  hits = s.lastAttack.hits
  t.gt(hits, 0, "triple_echo_hit_the_close_target")
  t.near((before - both()) / math.max(1, hits), 0.3 * BASE, 0.01, "triple_and_echo_penalties_multiply_to_30_percent")
  t.near(s.energy, ENERGY * hits / 6, 0.01, "triple_echo_energy_never_exceeds_the_budget")
end
