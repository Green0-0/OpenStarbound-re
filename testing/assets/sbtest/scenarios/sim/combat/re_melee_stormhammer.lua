--! tier: sim
--! tags: combat, item, reweapon, melee
--! description: re_test_stormhammer: smash damage, Thunder Slam (slam + ground wave, x1.2), Lightning Field costs 60, adds exactly one lightning hit per hit for 7 s with +25% attack and movement speed, then expires
--! timeout: 3600
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local ITEM = "re_test_stormhammer"
local DPS = 12
local STRIKE = 7

local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

local function spawnTarget(t, origin, dx)
  local id = t.world.spawnMonster("poptop", {origin[1] + dx, origin[2] + 1}, {level = 1, aggressive = false})
  t.require(id ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(id, "stun", 120)
  t.wait(5)
  return id
end

local function hasEffect(t, id, name)
  for _, effect in ipairs(t.world.statusEffects(id) or {}) do
    if effect == name then return true end
  end
  return false
end

-- Taps a basic attack at `target` and watches it for `ticks`: returns the number of
-- distinct projectiles seen (the smash itself spawns none, so every projectile is a
-- lightning strike; world.entityTypeName does not know projectiles), the ticks until the weapon was idle again,
-- and the health the target lost.
local function swingAndWatch(t, origin, target, ticks)
  local hp0 = t.world.health(target)[1]
  local strikes, count, idleAt, pending = {}, 0, nil, nil
  t.world.playerFire("primary", 3, t.world.position(target))
  for tick = 1, ticks do
    t.wait(1)
    for _, id in ipairs(t.world.entitiesNear(origin, 30, {"projectile"}) or {}) do
      if not strikes[id] then
        strikes[id] = true
        count = count + 1
      end
    end
    -- poll the weapon state without waiting (the answer of last tick's question)
    if not idleAt then
      if pending and pending:finished() and pending:succeeded() and tick > 6 and pending:result().state == "idle" then
        idleAt = tick
      end
      pending = world.sendEntityMessage(t.world.playerId(), "re.weaponState")
    end
  end
  return count, idleAt or ticks, hp0 - t.world.health(target)[1]
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 10, sp[2]})
  t.require(t.world.playerEquip("primary", ITEM), "weapon_equipped")
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, ITEM, "weapon_in_hand")
  local pp = t.world.playerInfo().position
  local playerId = t.world.playerId()

  local s = weaponState(t)
  t.near(s.energyMax, 120, 0.001, "energy_limit")
  t.near(s.secondaryCost, 60, 0.001, "lightning_field_cost")

  -- ---------------------------------------------------------------- basic: smash (no field)
  local target = spawnTarget(t, pp, 3)
  local strikes, basicTicks, basicLoss = swingAndWatch(t, pp, target, 100)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "basic", "basic_attack_kind")
  t.near(s.lastAttack.lastDamage, DPS * 0.9, 0.01, "basic_damage_is_dps_times_cycle")
  t.gt(basicLoss, 0, "smash_damaged_monster")
  t.eq(strikes, 0, "no_lightning_without_the_field")
  t.near(s.energy, 4.5, 0.01, "basic_hit_grants_budget")
  t.metric("smash_ticks_without_field", basicTicks)
  -- what the monster actually loses per point of electric damage (resistance, rounding)
  local ratio = basicLoss / (DPS * 0.9)
  t.world.remove(target)

  -- ---------------------------------------------------------------- charged: Thunder Slam
  target = spawnTarget(t, pp, 3)
  local far = spawnTarget(t, pp, 9)
  local hp0, farHp = t.world.health(target)[1], t.world.health(far)[1]
  local attacks0 = weaponState(t).attackCount
  -- charge 1.1 s (66 ticks), release after 74
  t.world.playerFire("primary", 74, t.world.position(target))
  t.wait(76)
  s = weaponState(t)
  t.eq(s.state, "charged", "release_starts_thunder_slam")
  t.world.playerFire("alt", 3, t.world.position(target))
  t.wait(20)
  s = weaponState(t)
  t.eq(s.state, "charged", "thunder_slam_cannot_be_cancelled")
  t.eq(s.attackCount, attacks0 + 1, "no_other_attack_started_during_slam")
  t.wait(60)
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "charged", "attack_kind_charged")
  t.near(s.lastAttack.damageMultiplier, 1.2, 0.001, "charged_bonus")
  -- (charge 1.1 + sequence 0.7) * dps * 1.2, half in the slam and half in the wave
  t.near(s.lastAttack.lastDamage, DPS * (1.8 + 0.25) * 1.2 * 0.5, 0.01, "slam_and_wave_damage")
  -- (the slam and wave together may kill the level 1 poptop outright)
  t.gt(hp0 - (t.world.exists(target) and t.world.health(target)[1] or 0), 0, "slam_damaged_near_monster")
  t.gt(farHp - t.world.health(far)[1], 0, "ground_wave_reached_far_monster")
  -- near monster: slam + wave, far monster: the wave once (one repeat group for all pillars)
  -- (the slam's knockback may carry the near monster ahead of the wave)
  t.between(s.lastAttack.hits, 2, 3, "wave_hits_each_monster_at_most_once")
  t.near(farHp - t.world.health(far)[1], ratio * DPS * (1.8 + 0.25) * 1.2 * 0.5, 0.35, "far_monster_took_exactly_one_wave_hit")
  if t.world.exists(target) then t.world.remove(target) end
  t.world.remove(far)
  t.wait(20)

  -- ---------------------------------------------------------------- secondary: Lightning Field
  target = spawnTarget(t, pp, 3)
  s = weaponState(t, "re.refill", 120)
  t.check(not hasEffect(t, playerId, "re_lightningfield"), "no_field_yet")
  t.world.playerFire("alt", 3, {pp[1] + 3, pp[2] + 8})
  t.wait(24)
  local fieldStart = t.world.info().ticks
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "secondary", "attack_kind_secondary")
  t.near(s.energy, 60, 0.01, "lightning_field_spent_60")
  t.check(hasEffect(t, playerId, "re_lightningfield"), "field_status_effect_on_player")
  t.wait(40)

  -- one hit = one lightning strike, and the attack is 25% faster
  local fieldStrikes, fieldTicks, fieldLoss = swingAndWatch(t, pp, target, 100)
  s = weaponState(t)
  t.eq(fieldStrikes, 1, "exactly_one_strike_per_hit")
  -- the swing plus one strike of 7: nothing more (a strike never calls another strike)
  t.near(fieldLoss, ratio * (DPS * 0.9 + STRIKE), 0.35, "one_extra_hit_of_strike_damage")
  t.metric("smash_ticks_with_field", fieldTicks)
  -- (0.9 s swing + 0.35 s combo window): 75 ticks without the field, 64 with it
  t.lt(fieldTicks, basicTicks - 6, "attack_speed_bonus")
  -- energy: the swing grants its budget, the strike nothing
  t.near(s.energy, 64.5, 0.01, "strike_grants_no_energy")

  -- movement speed +25% (run speed 14)
  t.world.playerControl({ left = true, aim = {pp[1] - 20, pp[2]} }, 40)
  t.wait(30)
  local speed = math.abs(t.world.playerInfo().velocity[1])
  t.metric("run_speed_with_field", speed)
  t.near(speed, 14 * 1.25, 0.9, "movement_speed_bonus")
  t.wait(30)

  -- expires after 7 s
  local elapsed = t.world.info().ticks - fieldStart
  t.lt(elapsed, 380, "still_inside_the_field_time", elapsed)
  t.check(hasEffect(t, playerId, "re_lightningfield"), "field_still_up_before_7s")
  t.wait(math.max(0, 440 - elapsed))
  t.check(not hasEffect(t, playerId, "re_lightningfield"), "field_gone_after_7s")

  local here = t.world.playerInfo().position
  t.world.remove(target)
  target = spawnTarget(t, here, 3)
  local lateStrikes, lateTicks, lateLoss = swingAndWatch(t, here, target, 100)
  t.eq(lateStrikes, 0, "no_lightning_after_the_field_expired")
  t.near(lateLoss, basicLoss, 0.35, "plain_smash_damage_again")
  t.gt(lateTicks, fieldTicks + 6, "attack_speed_back_to_normal")
  t.world.playerControl({ right = true, aim = {here[1] + 20, here[2]} }, 40)
  t.wait(30)
  t.near(math.abs(t.world.playerInfo().velocity[1]), 14, 0.7, "movement_speed_back_to_normal")
end
