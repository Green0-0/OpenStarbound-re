--! tier: sim
--! tags: cooking, combat, reweapon, traits
--! description: Food buffs on re-weapons (system trait cook_food): reFood_* bridge stats, crits (x2, stronghit), elemental and situational damage, anti-element, burn / freeze / chill / shock procs, leech, heal and energy on kill
--! timeout: 4800
--! player: true

-- Expected numbers (doc/cooking-overhaul/runtime.md "Weapon hooks"); B = one basic swing of
-- re_ref_sword = 11.5 * 0.5 = 5.75 (player powerMultiplier 1, no food in the queue). The food
-- state is set directly (cookTotals + reFood_* stats through sbtest_cookweaponprobe), so this
-- scenario checks the weapon side alone, not the queue or buffs.config.
--  1. bridge: reFood_primaryDamage 0.2 -> B * 1.2; reFood_damage 0.5 is ignored (core_damage
--     reaches re-weapons through powerMultiplier); reFood_energyMax 0.5 -> weapon energyMax 150;
--     the system trait never shows up in re.weaponState.traits.
--  2. off_critchance 100 + off_critdmg 50 -> every swing B * 2.0, request hitType "stronghit".
--  3. off_el_physical 20 -> B * 1.2 (the sword is physical); off_el_fire 50 changes nothing.
--  4. sit_creatures 40 + sit_firsthit 25: first swing B * 1.65, second B * 1.4 (one additive layer).
--  5. off_anti_fire 50: B * 1.5 against a fireResistance 0.5 poptop, B against a plain one (FU's
--     poptop has 0.1 to every element: armour, not a fire affinity).
--  D = damage the swing DEALT = B * (1 - target physicalResistance); with FU poptops (0.1) 5.175.
--  6. proc_burn 100: 6 DOT ticks tagged cook_burn, total D * 0.3 over 3 s, fire kind.
--  7. proc_freeze 100: re_trait_freeze on the first hit, not again on a hit 1 s later (2 s cooldown).
--     proc_chill 100: target stat reSlow 0.2 for 2 s.
--  8. proc_shock 100: a second poptop 6 blocks behind the first (out of sword reach) takes D * 0.4
--     (tag cook_shock); the first one gets no shock.
--  9. proc_lifeleech 3: +3% of D as health; sus_onkill 10 + en_onkill 20: killing a
--     weak poptop heals 10% max HP and adds 20 weapon energy.

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local B = RT.SWORD_BASIC

local function food(t, totals, stats)
  local p = world.sendEntityMessage(t.world.playerId(), "sbtestCookWeapon.set", totals or {}, stats or {})
  for _ = 1, 5 do
    if p:finished() then break end
    t.wait(1)
  end
  t.require(p:finished() and p:succeeded(), "probe_set", p:error())
  t.wait(20)   -- the weapon polls the food every 0.25 s
end

local function tagged(id, tag)
  return RT.tagged(id, tag)
end

-- Taps at `target` and watches it for up to `ticks` ticks. Returns whether `effect` was ever
-- active, the highest value of `stat`, and the number of new direct hits. (The effects of a
-- hit start when the swing lands, ~10-20 ticks after the press; a fixed short wait misses them.)
local function tapWatch(t, target, ticks, effect, stat)
  local before = #RT.direct(target)
  t.world.playerFire("primary", 3, t.world.position(target))
  local seen, peak = false, 0
  for _ = 1, ticks do
    t.wait(1)
    if effect and RT.hasEffect(t, target, effect) then seen = true end
    if stat then peak = math.max(peak, t.world.stat(target, stat) or 0) end
  end
  return seen, peak, #RT.direct(target) - before
end

-- What one plain swing really took off `id` (FU gives poptops physicalResistance 0.1): DOT,
-- shock, leech are fractions of the damage DEALT, after the target's resistance.
local function dealt(t, id, damage)
  return damage * (1 - (t.world.stat(id, "physicalResistance") or 0))
end

function scenario.run(t)
  local home = RT.home(t)
  local pid = t.world.playerId()
  local maxHealth = t.world.playerInfo().maxHealth
  t.world.applyStatusEffect(pid, "sbtest_cookweaponprobe", 100000)
  t.wait(5)

  -- ---------------------------------------------------------------- 1. bridge
  RT.equip(t, "re_ref_sword", {})
  food(t, {}, { reFood_primaryDamage = 0.2, reFood_damage = 0.5, reFood_energyMax = 0.5 })
  local s = RT.weaponState(t)
  t.near(s.energyMax, 150, 0.001, "bridge_energy_max_plus_50_percent")
  t.eq(#(s.traits or {}), 0, "system_trait_not_listed")
  local tank = RT.target(t, home, 3)
  local r = RT.hit(t, tank)
  t.require(r ~= nil, "bridge_hit")
  t.near(r.damage, B * 1.2, 0.001, "bridge_primary_damage_plus_20_percent_and_damage_stat_skipped")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 2. crit
  food(t, { off_critchance = 100, off_critdmg = 50 })
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 2.0, 0.001, "crit_x2")
  t.eq(r and r.hitType, "stronghit", "crit_is_a_stronghit")
  food(t, { off_critchance = 0, off_critdmg = 50 })
  r = RT.hit(t, tank)
  t.near(r and r.damage, B, 0.001, "no_crit_at_0_percent")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 3. element
  food(t, { off_el_physical = 20, off_el_fire = 50 })
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.2, 0.001, "physical_damage_plus_20_percent")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 4. situational (target side)
  food(t, { sit_creatures = 40, sit_firsthit = 25 })
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.65, 0.001, "creatures_plus_first_hit")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.4, 0.001, "creatures_only_on_the_second_hit")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 5. anti element
  food(t, { off_anti_fire = 50 })
  local fiery = RT.target(t, home, 3, { stats = { fireResistance = 0.5 } })
  r = RT.hit(t, fiery)
  t.near(r and r.damage, B * 1.5, 0.001, "anti_fire_vs_fire_attuned")
  RT.remove(t, fiery)
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B, 0.001, "anti_fire_vs_plain")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 6. burn
  food(t, { proc_burn = 100 })
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank, 20)
  t.require(r ~= nil, "burn_hit")
  t.wait(200)
  local ticks = tagged(tank, "cook_burn")
  t.eq(#ticks, 6, "burn_six_ticks")
  local total = 0
  for _, tick in ipairs(ticks) do total = total + tick.damage end
  t.near(total, dealt(t, tank, B) * 0.3, 0.001, "burn_total_30_percent_of_dealt_over_3s")
  t.eq(ticks[1] and ticks[1].damageSourceKind, "fire", "burn_is_fire_damage")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 7. freeze + chill
  food(t, { proc_freeze = 100, proc_chill = 100 })
  tank = RT.target(t, home, 3)
  local frozen, slow, hits = tapWatch(t, tank, 40, "re_trait_freeze", "reSlow")
  t.eq(hits, 1, "freeze_swing_hit")
  t.check(frozen, "frozen_on_hit")
  t.near(slow, 0.2, 0.0001, "chilled_20_percent")
  t.wait(20)    -- second swing lands ~1 s after the first: inside the 2 s cooldown
  frozen, slow, hits = tapWatch(t, tank, 40, "re_trait_freeze", nil)
  t.eq(hits, 1, "second_swing_hit")
  t.check(not frozen, "freeze_cooldown_2s")
  t.wait(160)
  t.near(t.world.stat(tank, "reSlow"), 0, 0.0001, "chill_gone_after_2s")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- 8. shock
  food(t, { proc_shock = 100 })
  local a = RT.target(t, home, 3, { label = "first" })
  -- 6 blocks behind the first: inside the 8-block shock range, outside the sword's reach
  local b = RT.target(t, home, 9, { label = "second" })
  r = RT.hit(t, a, 30)
  t.require(r ~= nil, "shock_hit")
  t.eq(#RT.direct(b), 0, "second_target_not_hit_by_the_swing")
  local arcs = tagged(b, "cook_shock")
  t.eq(#arcs, 1, "shock_arcs_to_the_other_enemy")
  t.near(arcs[1] and arcs[1].damage, dealt(t, a, B) * 0.4, 0.001, "shock_40_percent_of_dealt")
  t.eq(#tagged(a, "cook_shock"), 0, "shock_never_hits_the_original_target")
  RT.remove(t, a, b)

  -- ---------------------------------------------------------------- 9. sustain
  food(t, { proc_lifeleech = 3, sus_onkill = 10, en_onkill = 20 })
  t.world.damage(pid, maxHealth * 0.5)
  t.wait(5)
  RT.setEnergy(t, 0)
  local h0 = t.world.playerInfo().health
  tank = RT.target(t, home, 3)
  RT.hit(t, tank)
  t.near(t.world.playerInfo().health - h0, dealt(t, tank, B) * 0.03, 0.01, "leech_3_percent_of_dealt")
  RT.remove(t, tank)
  h0 = t.world.playerInfo().health
  local e0 = RT.weaponState(t).energy
  local prey = RT.target(t, home, 3, { health = 5, label = "prey" })
  RT.hit(t, prey)
  t.check(not t.world.exists(prey) or t.world.health(prey)[1] <= 0, "prey_killed")
  t.between(t.world.playerInfo().health - h0, maxHealth * 0.1, maxHealth * 0.1 + B * 0.05, "kill_heals_10_percent")
  t.between(RT.weaponState(t).energy - e0, 20, 20 + 2.6, "kill_gives_20_energy")
  RT.remove(t, prey)

  food(t, {}, {})
end
