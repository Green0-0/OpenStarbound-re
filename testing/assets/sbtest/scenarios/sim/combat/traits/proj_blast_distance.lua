--! tier: sim
--! tags: combat, item, projectile, reweapon, traits
--! description: re_blast_hit (a hit bursts and hits the neighbour for 100%, never the original target again, no recursion) and the distance traits re_close_range (+50% -5%/block) and re_long_range (+2%/block beyond 20, max +40%), measured as hp lost
--! timeout: 3000
--! player: true

scenario = {
  world = { type = "arena", size = {400, 120}, floor = 40 },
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

-- Shoots at `target` until one bullet hits (the gun has 0.02 rad of spread, far targets can
-- be missed); returns the hp lost to that single hit.
local function shotDamage(t, target)
  message(t, "re.refill")
  for _ = 1, 7 do
    t.world.applyStatusEffect(target, "stun", 120)
    local before = hp(t, target)
    fire(t, t.world.position(target), 2)
    t.wait(45)
    local lost = before - hp(t, target)
    if lost > 0.001 then return lost end
  end
  t.fail("no bullet hit the target in 7 shots")
  return 0
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 60, sp[2] })
  equip(t, "re_ref_gun")
  local pp = t.world.playerInfo().position

  -- ------------------------------------------------------------ re_blast_hit
  -- B stands 1.5 blocks behind A (inside the 2.5 block burst), C 6 blocks further (outside)
  local a = spawnTarget(t, { pp[1] + 6, pp[2] + 1 })
  local b = spawnTarget(t, { pp[1] + 7.5, pp[2] + 1 })
  local c = spawnTarget(t, { pp[1] + 13.5, pp[2] + 1 })
  settle(t, { a, b, c })
  local ha, hb, hc = hp(t, a), hp(t, b), hp(t, c)
  local lost = shotDamage(t, a)
  t.near(lost, BASE, 0.01, "plain_shot_damage")
  t.near(hb - hp(t, b), 0, 0.001, "plain_shot_does_not_touch_the_neighbour")

  equip(t, "re_ref_gun", { "re_blast_hit" })
  ha, hb, hc = hp(t, a), hp(t, b), hp(t, c)
  t.world.applyStatusEffect(a, "stun", 120)
  t.world.applyStatusEffect(b, "stun", 120)
  local pa, pb = t.world.position(a), t.world.position(b)
  t.metric("blast_neighbour_distance", math.sqrt((pa[1] - pb[1]) ^ 2 + (pa[2] - pb[2]) ^ 2))
  t.lt(math.abs(pa[1] - pb[1]), 2.4, "neighbour_stands_inside_the_burst_radius")
  fire(t, pa, 2)
  t.wait(45)
  local burst = message(t, "re.blastHit")
  t.eq(burst.count, 1, "one_burst_for_one_hit_no_recursion")
  t.near(burst.damage, BASE, 0.01, "burst_damage_is_100_percent_of_the_hit")
  t.eq(burst.exclude, a, "burst_excludes_the_original_target")
  if burst.position then
    pb = t.world.position(b)
    t.metric("burst_to_neighbour_distance", math.sqrt((burst.position[1] - pb[1]) ^ 2 + (burst.position[2] - pb[2]) ^ 2))
  end
  t.near(ha - hp(t, a), BASE, 0.01, "blast_original_target_hit_once_only")
  t.near(hb - hp(t, b), BASE, 0.01, "blast_neighbour_takes_100_percent")
  t.near(hc - hp(t, c), 0, 0.001, "blast_radius_2_5_blocks_does_not_reach_6")
  local s = weaponState(t)
  -- the burst is noProc: it pays no energy (one slot of 5/s * 0.4 s only)
  t.near(s.energy, 5 * 0.4, 0.01, "blast_grants_no_extra_energy")
  t.world.kill(a) t.world.kill(b) t.world.kill(c)
  t.wait(10)

  -- ------------------------------------------------------------ distance traits
  -- the distance is measured from the firing point (the muzzle, ~2 blocks in front of the
  -- player) to the target at hit time; expectations leave +-1 block of slack where the
  -- bonus is not saturated
  local near4 = spawnTarget(t, { pp[1] + 5, pp[2] + 1 })
  settle(t, { near4 })
  equip(t, "re_ref_gun", { "re_close_range" })
  lost = shotDamage(t, near4)
  local d = t.world.position(near4)[1] - pp[1] - 1.9
  t.between(lost / BASE, 1 + 0.5 - 0.05 * (d + 1.2), 1 + 0.5 - 0.05 * (d - 1.2), "close_range_bonus_minus_5_percent_per_block")
  t.gt(lost / BASE, 1.2, "close_range_bonus_present_at_point_blank")
  t.metric("close_range_multiplier_near", lost / BASE)
  t.world.kill(near4)

  local mid = spawnTarget(t, { pp[1] + 14, pp[2] + 1 })     -- beyond 10 blocks: bonus 0
  settle(t, { mid })
  lost = shotDamage(t, mid)
  t.near(lost / BASE, 1.0, 0.003, "close_range_no_bonus_beyond_10_blocks")

  equip(t, "re_ref_gun", { "re_long_range" })
  lost = shotDamage(t, mid)                                  -- under 20 blocks: bonus 0
  t.near(lost / BASE, 1.0, 0.003, "long_range_no_bonus_under_20_blocks")
  t.world.kill(mid)

  local far30 = spawnTarget(t, { pp[1] + 32, pp[2] + 1 })    -- ~30 blocks from the muzzle: +20%
  local far50 = spawnTarget(t, { pp[1] + 52, pp[2] + 1 })    -- beyond 40: capped at +40%
  settle(t, { far30, far50 })
  lost = shotDamage(t, far30)
  d = t.world.position(far30)[1] - pp[1] - 1.9
  t.between(lost / BASE, 1 + 0.02 * (d - 20 - 1.2), 1 + 0.02 * (d - 20 + 1.2), "long_range_plus_2_percent_per_block_from_20")
  t.metric("long_range_multiplier_30", lost / BASE)
  t.world.kill(far30)
  t.wait(5)
  lost = shotDamage(t, far50)
  t.near(lost / BASE, 1.4, 0.003, "long_range_capped_at_plus_40_percent")
end
