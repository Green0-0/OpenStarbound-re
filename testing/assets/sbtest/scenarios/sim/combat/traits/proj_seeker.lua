--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: re_seeker: penetration +1 and after the first hit the projectile redirects to the closest next enemy (one standing on a pillar off the firing line, one behind the player); a plain shot only hits the first enemy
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

-- Fires one shot at `aim` and follows the bullet. Returns the largest heading change in
-- one tick (a redirect shows up as one sharp turn) and how close it got to `toward`.
local function followShot(t, aim, toward, region)
  -- ammo pickups of earlier hits are projectiles too: only follow one that is new
  local old = {}
  for _, pid in ipairs(projectilesIn(t, region)) do old[pid] = true end
  fire(t, aim, 2)
  local id, last, heading, sharpest, closest = nil, nil, nil, 0, 1e9
  for _ = 1, 45 do
    t.wait(1)
    if not id then
      for _, pid in ipairs(projectilesIn(t, region)) do
        if not old[pid] then id = pid break end
      end
    end
    local p = id and t.world.exists(id) and t.world.position(id)
    if p then
      closest = math.min(closest, math.sqrt((p[1] - toward[1]) ^ 2 + (p[2] - toward[2]) ^ 2))
      if last then
        local dx, dy = p[1] - last[1], p[2] - last[2]
        if dx * dx + dy * dy > 0.04 then
          local h = math.atan(dy, dx)
          if heading then
            local d = math.abs(h - heading)
            if d > math.pi then d = 2 * math.pi - d end
            sharpest = math.max(sharpest, d)
          end
          heading = h
        end
      end
      last = p
    end
  end
  return sharpest, closest
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  equip(t, "re_ref_gun")
  local pp = t.world.playerInfo().position
  local floor = t.world.floor()
  local px = math.floor(pp[1])
  local region = { px - 30, floor, px + 40, floor + 30 }

  -- A on the firing line; B on the near edge of a 3 block pillar further right, well off
  -- the line A is shot along (standing on the edge, the pillar does not cover it from A)
  t.world.fillRect({ px + 12, floor, px + 15, floor + 3 }, "foreground", "dirt")
  local a = spawnTarget(t, { px + 6, floor + 2 })
  local b = spawnTarget(t, { px + 12.4, floor + 5 })
  settle(t, { a, b })
  local pa, pb = t.world.position(a), t.world.position(b)
  t.gt(pb[2] - pa[2], 2.5, "second_enemy_is_off_axis")
  t.metric("first_enemy_height_above_floor", pa[2] - floor)

  local ha, hb = hp(t, a), hp(t, b)
  local sharpest, closest = followShot(t, pa, pb, region)
  t.gt(ha - hp(t, a), 0, "plain_shot_hits_first_enemy")
  t.near(hb - hp(t, b), 0, 0.001, "plain_shot_never_reaches_the_off_axis_enemy")
  t.lt(sharpest, 0.1, "plain_shot_flies_straight")

  equip(t, "re_ref_gun", { "re_seeker" })
  t.world.applyStatusEffect(a, "stun", 120)
  t.world.applyStatusEffect(b, "stun", 120)
  pa, pb = t.world.position(a), t.world.position(b)
  ha, hb = hp(t, a), hp(t, b)
  sharpest, closest = followShot(t, pa, pb, region)
  local s = weaponState(t)
  t.metric("seeker_sharpest_turn", sharpest)
  t.metric("seeker_closest_to_second_enemy", closest)
  t.near(ha - hp(t, a), 9 * 0.4, 0.01, "seeker_hits_first_enemy")
  t.gt(sharpest, 0.2, "seeker_changes_direction_after_the_first_hit")
  t.near(hb - hp(t, b), 9 * 0.4, 0.01, "seeker_redirects_into_the_off_axis_enemy")
  t.eq(s.lastAttack.hits, 2, "seeker_penetration_plus_one_two_hits")
  t.world.kill(a)
  t.world.kill(b)
  t.wait(10)

  -- fresh pair: one in front, one BEHIND the player: only a redirect can reach that one
  local front = spawnTarget(t, { px + 6, floor + 2 })
  local back = spawnTarget(t, { px - 7, floor + 2 })
  settle(t, { front, back })
  equip(t, "re_ref_gun", { "re_seeker" })
  local pf, pk = t.world.position(front), t.world.position(back)
  local hf, hk = hp(t, front), hp(t, back)
  sharpest, closest = followShot(t, pf, pk, region)
  s = weaponState(t)
  t.metric("seeker_back_sharpest_turn", sharpest)
  t.metric("seeker_back_closest", closest)
  t.metric("seeker_back_attack_hits", s.lastAttack.hits)
  -- one round spent; a hit may already have returned it through an ammo pickup
  t.check(s.attackCount and s.attackCount > 0, "seeker_second_shot_was_fired")
  t.gt(hf - hp(t, front), 0, "seeker_hits_the_enemy_in_front")
  t.gt(hk - hp(t, back), 0, "seeker_turns_around_to_the_enemy_behind_the_player")
end
