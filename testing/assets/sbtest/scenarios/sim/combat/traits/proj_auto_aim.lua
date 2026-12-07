--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: re_auto_aim: the weapon hits an enemy while the cursor points the other way, primary damage +30%, aims straight ahead without a target; with re_flying_weapon the weapon flies toward the auto target
--! timeout: 2400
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

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  equip(t, "re_ref_gun", { "re_auto_aim" })
  local pp = t.world.playerInfo().position

  -- no enemy: aims straight ahead (10 blocks, level), whatever the cursor does
  local elsewhere = { pp[1] + 12, pp[2] + 25 }
  t.world.playerAim(elsewhere)
  t.wait(10)
  local a = message(t, "re.autoAim")
  t.check(a.entity == nil, "no_target_without_enemies", a.entity)
  t.near(math.abs(a.aimPosition[1] - pp[1]), 10, 0.2, "fallback_aims_10_blocks_ahead")
  t.near(a.aimPosition[2], pp[2], 0.2, "fallback_aims_level")

  -- enemy BEHIND the fallback direction, cursor up and to the right
  local behind = -(a.direction or 1)
  local target = spawnTarget(t, { pp[1] + behind * 9, pp[2] + 1 })
  t.wait(2)
  t.world.applyStatusEffect(target, "stun", 120)
  t.world.playerAim(elsewhere)
  -- no snap: from the moment it is picked, the aim swings from straight ahead over to the
  -- enemy behind at most turnRate 4.5 rad/s (~40 ticks for half a turn)
  local firstOff, prevAngle, maxStep, picked = nil, nil, 0, 0
  for _ = 1, 60 do
    t.wait(1)
    a = message(t, "re.autoAim")
    if a.entity == target then
      picked = picked + 1
      local tp = t.world.position(target)
      local want = math.atan(tp[2] - pp[2], tp[1] - pp[1])
      if not firstOff then firstOff = math.abs((a.aimAngle - want + math.pi) % (2 * math.pi) - math.pi) end
    end
    if prevAngle then
      maxStep = math.max(maxStep, math.abs((a.aimAngle - prevAngle + math.pi) % (2 * math.pi) - math.pi))
    end
    prevAngle = a.aimAngle
  end
  t.gt(picked, 0, "auto_aim_picks_the_enemy")
  t.metric("auto_aim_first_offset", firstOff or -1)
  t.metric("auto_aim_max_turn_per_sample", maxStep)
  t.gt(firstOff or 0, 1.5, "auto_aim_turns_instead_of_snapping")
  -- a sample spans two or three ticks (wait + message): at most 3 * 4.5 / 60 = 0.225 rad
  -- (a snap would be the whole ~3 rad at once)
  t.lt(maxStep, 0.24, "auto_aim_turn_rate_bounded")
  settle(t, { target })
  t.wait(15)
  a = message(t, "re.autoAim")
  t.eq(a.entity, target, "auto_aim_keeps_the_enemy")
  t.near(a.aimPosition[1], t.world.position(target)[1], 0.3, "auto_aim_position_is_the_enemy")
  t.metric("facing_with_target_behind", t.world.playerInfo().facing)

  local before = hp(t, target)
  t.world.playerFire("primary", 2, elsewhere)
  t.wait(45)
  local s = weaponState(t)
  t.eq(s.lastAttack.hits, 1, "shot_hits_while_the_cursor_points_elsewhere")
  t.near(before - hp(t, target), 9 * 0.4 * 1.3, 0.01, "auto_aim_primary_damage_plus_30_percent")

  -- an enemy behind a wall is not a valid target (line of sight)
  t.world.kill(target)
  t.wait(10)
  local floor = t.world.floor()
  local wallX = math.floor(pp[1]) + 6
  t.world.fillRect({ wallX, floor, wallX + 2, floor + 12 }, "foreground", "dirt")
  local hidden = spawnTarget(t, { pp[1] + 12, pp[2] + 1 })
  settle(t, { hidden })
  a = message(t, "re.autoAim")
  t.check(a.entity == nil, "enemy_behind_a_wall_is_not_targeted", a.entity)
  t.world.fillRect({ wallX, floor, wallX + 2, floor + 12 }, "foreground", "empty")
  t.wait(15)
  a = message(t, "re.autoAim")
  t.eq(a.entity, hidden, "enemy_in_line_of_sight_is_targeted")

  -- with the flying weapon: it flies toward the auto target, not the cursor
  equip(t, "re_ref_gun", { "re_auto_aim", "re_flying_weapon" })
  t.world.applyStatusEffect(hidden, "stun", 120)
  t.world.playerAim({ pp[1] - 20, pp[2] + 20 })
  t.wait(60)
  local f = message(t, "re.flyingWeapon")
  t.gt(f.position[1], pp[1] + 5, "flying_weapon_flies_toward_the_auto_target")
  t.lt(f.position[1], t.world.position(hidden)[1] - 0.99, "flying_weapon_stops_before_the_auto_target")
  before = hp(t, hidden)
  t.world.playerFire("primary", 2, { pp[1] - 20, pp[2] + 20 })
  t.wait(45)
  t.gt(before - hp(t, hidden), 0, "flying_auto_aimed_shot_hits")
end
