--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: Homing traits on re_ref_gun: re_homing_enemy curves a shot fired past an enemy into it (bounded turn per tick, no snap), re_homing_mouse follows the cursor after the shot; a plain shot misses in both setups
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

-- Fires one shot at `aim`, optionally moves the cursor to `thenAim` right after, and
-- tracks the bullet. Returns the largest heading change in one tick (radians), the total
-- heading change, and the hp the target lost.
local function trackedShot(t, target, aim, thenAim, region)
  local before = hp(t, target)
  local tpos = t.world.position(target)
  -- ammo pickups of earlier hits are projectiles too: only follow one that is new
  local old = {}
  for _, pid in ipairs(projectilesIn(t, region)) do old[pid] = true end
  fire(t, aim, 2)
  local id, last, heading, maxTurn, total, closest = nil, nil, nil, 0, 0, 1e9
  for i = 1, 70 do
    t.wait(1)
    if thenAim and i == 1 then t.world.playerAim(thenAim) end
    if not id then
      for _, pid in ipairs(projectilesIn(t, region)) do
        if not old[pid] then id = pid break end
      end
    end
    local p = id and t.world.exists(id) and t.world.position(id)
    if p then closest = math.min(closest, math.sqrt((p[1] - tpos[1]) ^ 2 + (p[2] - tpos[2]) ^ 2)) end
    -- the last blocks before the enemy are left out: the final hit snaps the projectile to its target
    if p and (p[1] - tpos[1]) ^ 2 + (p[2] - tpos[2]) ^ 2 < 16 then p, last, heading = nil, nil, nil end
    if p then
      if last then
        local dx, dy = p[1] - last[1], p[2] - last[2]
        if dx * dx + dy * dy > 0.04 then
          local h = math.atan(dy, dx)
          if heading then
            local d = math.abs(h - heading)
            if d > math.pi then d = 2 * math.pi - d end
            maxTurn = math.max(maxTurn, d)
            total = total + d
          end
          heading = h
        end
      end
      last = p
    end
  end
  return maxTurn, total, before - hp(t, target), closest
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  equip(t, "re_ref_gun")
  local pp = t.world.playerInfo().position
  local target = spawnTarget(t, { pp[1] + 16, pp[2] + 1 })
  settle(t, { target })
  local tpos = t.world.position(target)
  local region = { pp[1] - 10, pp[2] - 3, pp[1] + 60, pp[2] + 50 }
  -- fired 30 degrees above the enemy: a straight shot passes about 8 blocks over it
  local past = { pp[1] + 26, pp[2] + 15 }

  local _, _, lost = trackedShot(t, target, past, nil, region)
  t.near(lost, 0, 0.001, "plain_shot_misses_off_axis_enemy")

  -- ------------------------------------------------------------ re_homing_enemy
  equip(t, "re_ref_gun", { "re_homing_enemy" })
  local maxTurn, total
  maxTurn, total, lost = trackedShot(t, target, past, nil, region)
  t.gt(lost, 0, "homing_enemy_shot_curves_into_the_enemy")
  t.near(lost, 9 * 0.4, 0.01, "homing_enemy_full_damage")
  -- config: maxTurnRate 10 rad/s = 0.17 rad per tick, closeTurnRate 14 rad/s = 0.23 inside
  -- the turning circle; a snap would be the whole ~0.5 rad at once
  t.lt(maxTurn, 0.234 + 0.02, "homing_enemy_turn_per_tick_bounded")
  t.gt(total, 0.3, "homing_enemy_actually_turned")
  t.metric("homing_enemy_max_turn_per_tick", maxTurn)
  t.metric("homing_enemy_total_turn", total)

  -- ------------------------------------------------------------ re_homing_mouse
  -- plain shot with the same cursor choreography misses
  equip(t, "re_ref_gun")
  _, _, lost = trackedShot(t, target, past, tpos, region)
  t.near(lost, 0, 0.001, "plain_shot_ignores_the_cursor_after_firing")

  equip(t, "re_ref_gun", { "re_homing_mouse" })
  t.world.applyStatusEffect(target, "stun", 120)
  tpos = t.world.position(target)
  local closest
  maxTurn, total, lost, closest = trackedShot(t, target, past, tpos, region)
  t.metric("homing_mouse_closest_approach_to_cursor", closest)
  t.metric("homing_mouse_total_turn", total)
  t.gt(lost, 0, "homing_mouse_shot_follows_the_cursor_to_the_enemy")
  -- 0.17 rad per tick normally; up to closeTurnRate (14 rad/s = 0.23) only when the cursor
  -- is inside the turning circle
  t.lt(maxTurn, 0.234 + 0.02, "homing_mouse_turn_per_tick_bounded")
  t.gt(total, 0.3, "homing_mouse_actually_turned")
  t.metric("homing_mouse_max_turn_per_tick", maxTurn)
end
