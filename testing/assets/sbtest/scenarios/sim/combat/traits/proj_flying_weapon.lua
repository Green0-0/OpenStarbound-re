--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: re_flying_weapon: the firing point flies out exactly 7 blocks toward a far cursor, stays 1 block before a near cursor, stops before a wall, shots start there and still fly in the player-to-cursor direction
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

local function dist(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  equip(t, "re_ref_gun", { "re_flying_weapon", "re_slow_shot" })
  local pp = t.world.playerInfo().position
  local floor = t.world.floor()

  -- far cursor: 7 blocks out, on the line from the player to the cursor
  -- (start with the cursor on the player so the weapon is home, then point far away)
  t.world.playerAim({ pp[1] + 1.1, pp[2] + 0.25 })
  t.wait(8)
  local f = message(t, "re.flyingWeapon")
  t.lt(f.distance, 0.3, "weapon_is_home_with_the_cursor_on_the_player")
  local far = { pp[1] + 20, pp[2] + 10 }
  t.world.playerAim(far)
  t.wait(4)
  f = message(t, "re.flyingWeapon")
  t.between(f.distance, 0.5, 6.2, "flight_out_is_eased_not_instant")
  t.wait(50)
  f = message(t, "re.flyingWeapon")
  t.near(f.distance, 7, 0.01, "flies_7_blocks_toward_a_far_cursor")
  t.near(dist(f.position, f.anchor), 7, 0.01, "firing_point_7_blocks_from_the_player")
  local toCursor = math.atan(far[2] - f.anchor[2], far[1] - f.anchor[1])
  t.near(math.atan(f.position[2] - f.anchor[2], f.position[1] - f.anchor[1]), toCursor, 0.01, "weapon_is_on_the_line_to_the_cursor")

  -- the shot starts at the weapon, not at the player, and flies in the player-to-cursor direction
  local region = { pp[1] - 5, pp[2] - 2, pp[1] + 60, pp[2] + 60 }
  t.world.playerFire("primary", 2, far)
  local id, first, second
  for _ = 1, 6 do
    t.wait(1)
    id = id or projectilesIn(t, region)[1]
    if id then
      if not first then first = t.world.position(id) else second = t.world.position(id) break end
    end
  end
  t.require(first ~= nil and second ~= nil, "bullet_seen")
  -- slow shot: 55 blocks/s = 0.92 per tick, seen at most 2 ticks after it was spawned
  t.between(dist(first, f.anchor), 6.9, 7 + 2.0, "bullet_spawns_at_the_flying_weapon")
  t.near(math.atan(second[2] - first[2], second[1] - first[1]), toCursor, 0.12, "firing_direction_is_player_to_cursor")
  t.wait(30)

  -- near cursor: always 1 block before it (and immediately, when the cursor comes closer)
  local near = { f.anchor[1] + 4, f.anchor[2] }
  t.world.playerAim(near)
  t.wait(3)
  f = message(t, "re.flyingWeapon")
  t.near(f.distance, 3, 0.01, "stops_1_block_before_the_cursor")
  t.lt(f.position[1], near[1] - 0.99, "firing_point_is_before_the_cursor")

  -- a wall 5 blocks to the right: the weapon stops in front of it
  local wallX = math.floor(pp[1]) + 5
  t.world.fillRect({ wallX, floor, wallX + 2, floor + 10 }, "foreground", "dirt")
  local beyond = { pp[1] + 20, f.anchor[2] }
  t.world.playerAim(beyond)
  t.wait(60)
  f = message(t, "re.flyingWeapon")
  t.lt(f.position[1], wallX - 0.7, "cannot_fly_through_a_wall")
  t.gt(f.position[1], wallX - 1.2, "flies_up_to_the_wall")
  t.lt(f.distance, 7, "wall_limits_the_flight")
  -- and the bullet fired there dies on the wall instead of appearing behind it
  local behind = { wallX - 2, floor, wallX + 60, floor + 12 }
  t.world.playerFire("primary", 2, beyond)
  local leaked = 0
  for _ = 1, 40 do
    t.wait(1)
    -- (entity queries match bounding boxes: count only projectiles whose position is past the wall)
    local n = 0
    for _, pid in ipairs(projectilesIn(t, behind)) do
      local p = t.world.position(pid)
      if p and p[1] > wallX + 2 then n = n + 1 end
    end
    leaked = math.max(leaked, n)
  end
  t.eq(leaked, 0, "no_shot_from_behind_the_wall")
  t.eq(weaponState(t).ammo, 6, "both_shots_were_fired")
end
