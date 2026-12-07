--! tier: sim
--! tags: combat, item, reweapon, traits, charge
--! description: Charge traits on re_ref_staff: re_quick_release (partial release deals damage proportional to the charge, minimum 20%, +30% primary damage) and re_overcharge (+50% at 1.5x charge time, capped at +100% from 2x)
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

-- re_ref_staff: charge 1.0 s + cast 0.4 s, 3 bolts; one bolt of a full charge:
local FULL_BOLT = 10 * (1.0 + 0.4) * 1.2 / 3

-- Holds primary for `ticks` ticks aiming into the sky, waits for the cast; returns the weapon state.
local function charge(t, aim, ticks)
  t.world.playerFire("primary", ticks, aim)
  t.wait(ticks + 50)
  return weaponState(t)
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  local pp = t.world.playerInfo().position
  local aim = { pp[1] + 20, pp[2] + 20 }

  -- baseline: an early release does nothing
  equip(t, "re_ref_staff")
  local s = charge(t, aim, 30)
  t.eq(s.attackCount, 0, "plain_staff_partial_release_does_nothing")

  -- ------------------------------------------------------------ re_quick_release
  equip(t, "re_ref_staff", { "re_quick_release" })
  s = charge(t, aim, 30)                           -- half of the 1.0 s charge
  t.eq(s.attackCount, 1, "partial_release_fires_the_charged_attack")
  t.eq(s.lastAttack.kind, "charged", "partial_release_is_a_charged_attack")
  local fraction = s.lastAttack.damageMultiplier / 1.2
  t.between(fraction, 0.46, 0.56, "partial_damage_proportional_to_charge_time")
  t.near(s.lastAttack.lastDamage, FULL_BOLT * 1.3 * fraction, 0.01, "partial_bolt_damage_with_30_percent_primary_bonus")
  t.metric("partial_fraction_at_30_ticks", fraction)

  s = charge(t, aim, 2)                            -- a tap: the minimum
  t.eq(s.attackCount, 2, "tap_releases_at_the_minimum")
  t.near(s.lastAttack.damageMultiplier, 1.2 * 0.2, 0.001, "partial_minimum_20_percent")

  s = charge(t, aim, 66)                           -- full
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "full_charge_unchanged")
  t.near(s.lastAttack.lastDamage, FULL_BOLT * 1.3, 0.01, "full_charge_damage_plus_30_percent")

  -- energy follows the time actually spent: a half charge against a target pays less than a full one
  local target = spawnTarget(t, { pp[1] + 5, pp[2] + 1 })
  settle(t, { target })
  equip(t, "re_ref_staff", { "re_quick_release" })
  s = charge(t, t.world.position(target), 30)
  t.gt(s.lastAttack.hits, 0, "partial_cast_hit_the_target")
  -- budget 5/s * 1.4 s = 7 over 2 slots; partial: scaled by (0.4 + f * 1.0) / 1.4
  local hits = math.min(2, s.lastAttack.hits)
  local f = s.lastAttack.damageMultiplier / 1.2
  t.near(s.energy, 7 / 2 * hits * (0.4 + f) / 1.4, 0.05, "partial_energy_scaled_to_time_spent")
  t.world.kill(target)

  -- ------------------------------------------------------------ re_overcharge
  equip(t, "re_ref_staff", { "re_overcharge" })
  s = charge(t, aim, 66)                           -- released right at full
  t.between(s.lastAttack.damageMultiplier / 1.2, 1.0, 1.12, "overcharge_nothing_right_at_full")

  s = charge(t, aim, 90)                           -- 1.5 s: half of the window
  local bonus = s.lastAttack.damageMultiplier / 1.2 - 1
  t.between(bonus, 0.45, 0.56, "overcharge_plus_50_percent_at_1_5x_charge_time")
  t.near(s.lastAttack.lastDamage, FULL_BOLT * 1.3 * (1 + bonus), 0.01, "overcharge_bolt_damage")
  t.metric("overcharge_bonus_at_90_ticks", bonus)

  s = charge(t, aim, 150)                          -- 2.5 s: beyond the cap
  t.near(s.lastAttack.damageMultiplier, 1.2 * 2, 0.001, "overcharge_capped_at_plus_100_percent")
  t.near(s.lastAttack.lastDamage, FULL_BOLT * 1.3 * 2, 0.01, "overcharge_max_bolt_damage")
end
