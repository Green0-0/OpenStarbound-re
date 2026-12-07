--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: Projectile traits re_pierce (+1 penetration: exactly two enemies), re_swift_shot (speed x2) and re_slow_shot (speed x0.5) on re_ref_gun, measured in the world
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

-- Speed of the next bullet fired into the sky (blocks / second, from two positions one tick apart).
local function bulletSpeed(t, pp)
  local aim = { pp[1] - 30, pp[2] + 40 }
  fire(t, aim, 2)
  local sky = { pp[1] - 120, pp[2] + 4, pp[1] + 20, pp[2] + 78 }
  local id
  for _ = 1, 6 do
    t.wait(1)
    id = projectilesIn(t, sky)[1]
    if id then break end
  end
  t.require(id ~= nil, "bullet_in_flight")
  local a = t.world.position(id)
  t.wait(1)
  local b = t.world.position(id)
  t.require(a ~= nil and b ~= nil, "bullet_still_flying")
  t.wait(50)
  return math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) * 60
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  equip(t, "re_ref_gun")
  local pp = t.world.playerInfo().position
  local floor = t.world.floor()

  -- three targets in a row on a one block step, so their centres are near muzzle height
  -- and the shot is almost level
  t.world.fillRect({ pp[1] + 6, floor, pp[1] + 24, floor + 1 }, "foreground", "dirt")
  local targets = {}
  for i, d in ipairs({ 10, 13, 16 }) do targets[i] = spawnTarget(t, { pp[1] + d, floor + 3 }) end
  settle(t, targets)

  local function volley(label)
    local before = {}
    for i, id in ipairs(targets) do before[i] = hp(t, id) end
    -- aim along the row (at the last target) so the line stays at body height past the first
    fire(t, t.world.position(targets[#targets]), 2)
    t.wait(40)
    local lost, damaged = {}, 0
    for i, id in ipairs(targets) do
      lost[i] = before[i] - hp(t, id)
      if lost[i] > 0.001 then damaged = damaged + 1 end
    end
    t.metric(label .. "_damaged", damaged)
    return damaged, lost
  end

  -- baseline: pierceCount 0 stops at the first enemy
  local damaged, lost = volley("plain")
  t.eq(damaged, 1, "plain_bullet_hits_one_enemy")
  local base = lost[1]
  t.near(base, 9 * 0.4, 0.01, "plain_bullet_damage")

  -- re_pierce: exactly one more
  equip(t, "re_ref_gun", { "re_pierce" })
  damaged, lost = volley("pierce")
  t.eq(damaged, 2, "pierce_plus_one_hits_exactly_two_enemies")
  t.near(lost[1], base, 0.01, "pierce_first_enemy_full_damage")
  t.near(lost[2], base, 0.01, "pierce_second_enemy_full_damage")
  t.near(lost[3], 0, 0.001, "pierce_third_enemy_untouched")

  -- speed: plain 110, swift x2, slow x0.5
  equip(t, "re_ref_gun")
  local plain = bulletSpeed(t, pp)
  t.near(plain, 110, 2, "plain_bullet_speed")
  equip(t, "re_ref_gun", { "re_swift_shot" })
  local swift = bulletSpeed(t, pp)
  t.near(swift / plain, 2.0, 0.03, "swift_shot_speed_x2")
  equip(t, "re_ref_gun", { "re_slow_shot" })
  local slow = bulletSpeed(t, pp)
  t.near(slow / plain, 0.5, 0.01, "slow_shot_speed_x0_5")
  t.metric("speed_plain", plain)
  t.metric("speed_swift", swift)
  t.metric("speed_slow", slow)
end
