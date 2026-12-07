--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: Projectile traits re_ricochet (bounces off walls exactly 3 times, dies on the 4th wall; penetration +1) and re_long_flight (lifetime x1.5), measured in the world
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

-- Ticks during which at least one projectile exists in `rect` after a full staff charge.
local function castLifetime(t, aim, rect)
  t.world.playerFire("primary", 70, aim)
  local first, last
  for i = 1, 160 do
    t.wait(1)
    if #projectilesIn(t, rect) > 0 then
      first = first or i
      last = i
    end
  end
  t.require(first ~= nil, "bolts_seen")
  return last - first + 1
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  local floor = t.world.floor()

  -- ------------------------------------------------------------ lifetime (staff bolt: 0.55 s)
  equip(t, "re_ref_staff")
  local pp = t.world.playerInfo().position
  local aim = { pp[1] + 20, pp[2] + 6 }
  local region = { pp[1] - 5, pp[2] - 3, pp[1] + 60, pp[2] + 30 }
  local plain = castLifetime(t, aim, region)
  t.between(plain, 31, 35, "plain_bolt_lives_0_55_s")
  equip(t, "re_ref_staff", { "re_long_flight" })
  local long = castLifetime(t, aim, region)
  t.near(long / plain, 1.5, 0.08, "long_flight_lifetime_x1_5")
  t.between(long, 47, 52, "long_flight_bolt_lives_0_825_s")
  t.metric("lifetime_ticks_plain", plain)
  t.metric("lifetime_ticks_long", long)

  -- ------------------------------------------------------------ bounces (gun bullet between two walls)
  -- walls 24 blocks apart around the player; a level shot travels 110 blocks/s for up to
  -- 1.2 s (132 blocks): without a bounce limit it would cross more than five times
  local left, right = math.floor(pp[1]) - 10, math.floor(pp[1]) + 14
  t.world.fillRect({ left - 3, floor, left, floor + 12 }, "foreground", "dirt")
  t.world.fillRect({ right, floor, right + 3, floor + 12 }, "foreground", "dirt")
  local box = { left, floor, right, floor + 12 }

  local function bounceRun(label)
    -- a far aim point at about muzzle height: the shot is level, it never meets the floor
    -- (aim slightly above muzzle height: the arm angle is measured from the shoulder, and a
    -- shot that sinks even 0.02 blocks/tick grazes the floor-wall corner and bounces upward)
    local level = { pp[1] + 120, pp[2] + 2.0 }
    fire(t, level, 2)
    local id, lastX, dir, flips, alive = nil, nil, nil, 0, 0
    for _ = 1, 110 do
      t.wait(1)
      if not id then id = projectilesIn(t, box)[1] end
      if id then
        local p = t.world.exists(id) and t.world.position(id)
        if not p then break end
        alive = alive + 1
        if lastX then
          local d = p[1] - lastX
          if math.abs(d) > 0.3 then
            local s = d > 0 and 1 or -1
            if dir and s ~= dir then flips = flips + 1 end
            dir = s
          end
        end
        lastX = p[1]
      end
    end
    t.require(id ~= nil, label .. "_bullet_seen")
    t.metric(label .. "_bounces", flips)
    t.metric(label .. "_ticks_alive", alive)
    return flips, alive
  end

  equip(t, "re_ref_gun")
  local flips = bounceRun("plain")
  t.eq(flips, 0, "plain_bullet_does_not_bounce")

  equip(t, "re_ref_gun", { "re_ricochet" })
  local alive
  flips, alive = bounceRun("ricochet")
  t.eq(flips, 3, "ricochet_bounces_exactly_three_times")
  -- 4 wall contacts after at most 14 + 3 * 24 blocks = 0.78 s: it died on a wall, not of old age (72 ticks)
  t.lt(alive, 60, "ricochet_dies_on_the_fourth_wall")

  -- penetration +1 comes with it: two enemies in a row are both hit
  t.world.fillRect({ left - 3, floor, left, floor + 12 }, "foreground", "empty")
  t.world.fillRect({ right, floor, right + 3, floor + 12 }, "foreground", "empty")
  t.world.fillRect({ pp[1] + 6, floor, pp[1] + 24, floor + 1 }, "foreground", "dirt")
  local a = spawnTarget(t, { pp[1] + 10, floor + 3 })
  local b = spawnTarget(t, { pp[1] + 13, floor + 3 })
  settle(t, { a, b })
  local ha, hb = hp(t, a), hp(t, b)
  fire(t, t.world.position(a), 2)
  t.wait(40)
  t.gt(ha - hp(t, a), 0, "ricochet_hits_first_enemy")
  t.gt(hb - hp(t, b), 0, "ricochet_penetration_plus_one_hits_second_enemy")
end
