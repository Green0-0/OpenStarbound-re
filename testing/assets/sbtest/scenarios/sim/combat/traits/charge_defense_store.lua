--! tier: sim
--! tags: combat, item, reweapon, traits, charge
--! description: Charge traits: re_charge_guard halves damage taken while charging (and only then), re_charge_focus keeps charging through damage, re_charge_store resumes from the stored progress after a cancel and after an interrupt (staff and sword)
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

local function playerHp(t) return t.world.playerInfo().health end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 20, sp[2] })
  local pp = t.world.playerInfo().position
  local aim = { pp[1] + 20, pp[2] + 20 }
  local id = t.world.playerId()

  -- ------------------------------------------------------------ re_charge_guard
  equip(t, "re_ref_staff", { "re_charge_guard" })
  local h0 = playerHp(t)
  t.world.damage(id, 10)
  t.wait(3)
  local idle = h0 - playerHp(t)
  t.near(idle, 10, 0.01, "full_damage_while_not_charging")

  t.world.playerFire("primary", 40, aim)
  t.wait(20)
  t.eq(weaponState(t).state, "charging", "charging_before_the_hit")
  h0 = playerHp(t)
  t.world.damage(id, 10)
  t.wait(3)
  t.near(h0 - playerHp(t), 5, 0.01, "damage_taken_while_charging_minus_50_percent")
  local s = weaponState(t)
  t.check(s.state ~= "charging", "guard_alone_does_not_prevent_the_interrupt", s.state)
  t.wait(60)
  h0 = playerHp(t)
  t.world.damage(id, 10)
  t.wait(3)
  t.near(h0 - playerHp(t), 10, 0.01, "full_damage_again_after_the_charge")

  -- ------------------------------------------------------------ re_charge_focus
  equip(t, "re_ref_staff", { "re_charge_focus" })
  t.world.playerFire("primary", 70, aim)
  t.wait(20)
  h0 = playerHp(t)
  t.world.damage(id, 10)
  t.wait(3)
  s = weaponState(t)
  t.eq(s.state, "charging", "focus_damage_does_not_interrupt")
  t.gt(s.charge or 0, 0.3, "focus_charge_progress_kept")
  t.near(h0 - playerHp(t), 10, 0.01, "focus_does_not_reduce_damage")
  t.wait(100)
  s = weaponState(t)
  t.eq(s.attackCount, 1, "focus_charge_completes_and_fires")
  t.eq(s.lastAttack.kind, "charged", "focus_attack_is_charged")

  -- ------------------------------------------------------------ re_charge_store (staff, 1.0 s charge)
  equip(t, "re_ref_staff", { "re_charge_store" })
  t.world.playerFire("primary", 36, aim)           -- 0.6 s, released early: cancelled
  t.wait(60)
  s = weaponState(t)
  t.eq(s.attackCount, 0, "store_early_release_still_cancels")
  t.world.playerFire("primary", 40, aim)
  t.wait(3)
  s = weaponState(t)
  t.eq(s.state, "charging", "store_charging_again")
  t.between(s.charge or 0, 0.55, 0.72, "store_resumes_from_the_cancelled_charge")
  -- interrupted by damage a little later: still stored
  t.wait(6)
  t.world.damage(id, 5)
  t.wait(3)
  t.check(weaponState(t).state ~= "charging", "store_charge_interrupted_by_damage")
  t.world.playerRelease()
  t.wait(50)
  -- 0.75 stored: 0.25 s + margin to full instead of 1.0 s
  t.world.playerFire("primary", 24, aim)
  t.wait(3)
  s = weaponState(t)
  t.between(s.charge or 0, 0.7, 0.97, "store_resumes_from_the_interrupted_charge")
  t.wait(70)
  s = weaponState(t)
  t.eq(s.attackCount, 1, "store_short_hold_completes_the_stored_charge")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "stored_charge_releases_at_full_power")
  -- spent: the next charge starts from zero
  t.world.playerFire("primary", 20, aim)
  t.wait(4)
  s = weaponState(t)
  t.lt(s.charge or 1, 0.15, "store_spent_by_the_charged_attack")
  t.wait(60)

  -- ------------------------------------------------------------ re_charge_store (sword, 0.8 s charge)
  equip(t, "re_ref_sword", { "re_charge_store" })
  t.world.playerFire("primary", 36, aim)           -- 0.6 of 0.8 s
  t.wait(60)
  t.eq(weaponState(t).attackCount, 0, "sword_early_release_cancels")
  t.world.playerFire("primary", 40, aim)
  t.wait(12)                                       -- past the tap window (0.13 s)
  s = weaponState(t)
  t.eq(s.state, "charging", "sword_charging_again")
  t.gt(s.charge or 0, 0.7, "sword_resumes_from_the_stored_charge")
end
