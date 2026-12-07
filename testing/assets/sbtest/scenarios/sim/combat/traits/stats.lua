--! tier: sim
--! tags: combat, item, reweapon, traits
--! description: Stat traits on the reference weapons: primary +30%, secondary +50%, knockback +100%, energy gain +30%, energy limit +50%, size +75% (melee reach), attack / charging speed +40%, cheap secondary (-50% cost, -35% damage and effects)
--! timeout: 3600
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- One swing at a row of probed poptops every 0.5 blocks: the distance of the farthest one
-- that was hit is the reach of the swing (to the monster's centre).
local function reach(t, home, label)
  local row = {}
  for i = 0, 28 do
    row[#row + 1] = { id = RT.target(t, home, 2 + i * 0.5, { settle = 0, pinned = false, label = label }), dx = 2 + i * 0.5 }
  end
  t.wait(30)
  for _, m in ipairs(row) do t.world.applyStatusEffect(m.id, "paralysis", 600) end
  t.wait(5)
  RT.tap(t, { home[1] + 6, home[2] }, 45)
  local far, hits = 0, 0
  for _, m in ipairs(row) do
    if #RT.direct(m.id) > 0 then
      hits = hits + 1
      far = math.max(far, m.dx)
    end
    t.world.remove(m.id)
  end
  t.wait(20)
  t.metric(label .. "_reach", far)
  t.gt(hits, 0, label .. "_swing_hit_something")
  return far
end

-- Ticks between the first and the last of `shots` shots while primary is held (gun).
local function shotPeriod(t, home, shots, label)
  t.world.playerControl({ primary = true, aim = { home[1] + 10, home[2] + 6 } }, 400)
  local first, last, seen = nil, nil, 0
  for tick = 1, 300 do
    t.wait(1)
    local s = RT.peek(t)
    if s and s.attackCount > seen then
      seen = s.attackCount
      first = first or tick
      last = tick
      if seen >= shots then break end
    end
  end
  t.world.playerRelease()
  t.wait(40)
  t.eq(seen, shots, label .. "_shots_fired")
  return (last - first) / (shots - 1)
end

-- Ticks of holding primary until the charge bar is full; then releases (charged attack).
local function chargeTicks(t, aim, label)
  t.world.playerControl({ primary = true, aim = aim }, 400)
  local ticks = nil
  for tick = 1, 200 do
    t.wait(1)
    local s = RT.peek(t)
    if s and s.charge and s.charge >= 1 then
      ticks = tick
      break
    end
  end
  t.world.playerRelease()
  t.require(ticks ~= nil, label .. "_charge_completed")
  t.wait(90)
  return ticks
end

-- Secondary at `target` from the home spot with full energy. Returns request, energy left, dash distance.
local function secondary(t, home, target, label)
  RT.home(t)
  local full = RT.setEnergy(t)
  local x0 = t.world.playerInfo().position[1]
  local before = #RT.direct(target)
  -- the dash goes where the weapon faced on the tick before the press: aim first
  local aim = t.world.position(target)
  t.world.playerAim(aim)
  t.wait(4)
  local x0b = t.world.playerInfo().position[1]
  t.world.playerFire("alt", 3, aim)
  t.wait(12)   -- dash 0.16 s = 10 ticks
  local x1 = t.world.playerInfo().position[1]
  x0 = x0b
  t.wait(50)
  local list = RT.direct(target)
  local s = RT.weaponState(t)
  t.require(#list > before, label .. "_secondary_hit_target",
    string.format("lastAttack %s hits %s, moved %.2f", s.lastAttack and s.lastAttack.kind, s.lastAttack and s.lastAttack.hits, x1 - x0))
  t.eq(s.lastAttack.kind, "secondary", label .. "_was_secondary")
  return list[#list], full.energy - s.energy, x1 - x0
end

function scenario.run(t)
  local home = RT.home(t)

  -- ---------------------------------------------------------------- baseline
  RT.equip(t, "re_ref_sword", {})
  local tank = RT.target(t, home, 3)
  local r0 = RT.hit(t, tank)
  t.require(r0 ~= nil, "baseline_swing_hit")
  t.near(r0.damage, RT.SWORD_BASIC, 0.001, "baseline_basic_damage")
  local k0 = math.abs(r0.knockbackMomentum[1])
  t.near(k0, 12, 0.01, "baseline_knockback_is_step_config")
  local s = RT.weaponState(t)
  t.near(s.energy, RT.SWORD_ENERGY, 0.001, "baseline_energy_per_hit")
  t.near(s.energyMax, 100, 0.001, "baseline_energy_max")
  t.near(s.secondaryCost, 30, 0.001, "baseline_secondary_cost")
  local baseCharge = chargeTicks(t, t.world.position(tank), "baseline")
  t.between(baseCharge, 47, 50, "baseline_charge_takes_0.8s")
  local rb, costB, dashB = secondary(t, home, tank, "baseline")
  t.near(rb.damage, 14, 0.001, "baseline_secondary_damage")
  t.near(costB, 30, 0.001, "baseline_secondary_spends_30")
  t.gt(dashB, 3, "baseline_dash_moves")
  RT.home(t)

  -- ---------------------------------------------------------------- primary / energy / knockback
  s = RT.equip(t, "re_ref_sword", { "primary_damage", "knockback", "energy_gain", "energy_limit" })
  t.near(s.energyMax, 150, 0.001, "energy_limit_plus_50_percent")
  local r = RT.hit(t, tank)
  t.require(r ~= nil, "stat_swing_hit")
  t.near(r.damage, RT.SWORD_BASIC * 1.3, 0.001, "primary_damage_plus_30_percent")
  t.near(math.abs(r.knockbackMomentum[1]), 24, 0.01, "knockback_plus_100_percent")
  s = RT.weaponState(t)
  t.near(s.energy, RT.SWORD_ENERGY * 1.3, 0.001, "energy_gain_plus_30_percent")
  s = RT.setEnergy(t)
  t.near(s.energy, 150, 0.001, "energy_fills_to_the_raised_limit")
  -- primary damage also covers the charged attack: dps * (0.8 + 0.5) * 1.2 * 1.3
  local n = #RT.direct(tank)
  chargeTicks(t, t.world.position(tank), "primary_damage")
  local list = RT.direct(tank)
  t.require(#list > n, "charged_hit")
  t.near(list[#list].damage, 11.5 * (1.3 + 0.25) * 1.2 * 1.3, 0.001, "primary_damage_applies_to_charged")
  -- ... and not the secondary
  local rs = secondary(t, home, tank, "primary_damage")
  t.near(rs.damage, 14, 0.001, "primary_damage_does_not_touch_secondary")
  RT.home(t)

  -- ---------------------------------------------------------------- secondary damage
  RT.equip(t, "re_ref_sword", { "secondary_damage" })
  rs = secondary(t, home, tank, "secondary_damage")
  t.near(rs.damage, 14 * 1.5, 0.001, "secondary_damage_plus_50_percent")
  RT.home(t)
  r = RT.hit(t, tank)
  t.near(r and r.damage, RT.SWORD_BASIC, 0.001, "secondary_damage_does_not_touch_primary")

  -- ---------------------------------------------------------------- cheap secondary
  s = RT.equip(t, "re_ref_sword", { "cheap_secondary" })
  t.near(s.secondaryCost, 15, 0.001, "cheap_secondary_cost_minus_50_percent")
  local rc, costC, dashC = secondary(t, home, tank, "cheap_secondary")
  t.near(rc.damage, 14 * 0.65, 0.001, "cheap_secondary_damage_minus_35_percent")
  t.near(costC, 15, 0.001, "cheap_secondary_spends_15")
  -- the dash is this secondary's "effect": speed x0.65 for the same time
  t.metric("dash_ratio", dashC / dashB)
  t.between(dashC / dashB, 0.55, 0.75, "cheap_secondary_effects_minus_35_percent")
  RT.home(t)
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- speed
  RT.equip(t, "re_ref_sword", { "attack_speed" })
  local probe = RT.target(t, home, 3)
  local fastCharge = chargeTicks(t, t.world.position(probe), "attack_speed")
  -- 0.8 s / 1.4 = 34.3 ticks
  t.between(fastCharge, 33, 36, "charging_speed_plus_40_percent")
  t.metric("charge_ticks_base", baseCharge)
  t.metric("charge_ticks_fast", fastCharge)
  RT.remove(t, probe)

  RT.equip(t, "re_ref_gun", {})
  local basePeriod = shotPeriod(t, home, 4, "gun_baseline")
  RT.equip(t, "re_ref_gun", { "attack_speed" })
  local fastPeriod = shotPeriod(t, home, 4, "gun_attack_speed")
  t.metric("shot_period_base", basePeriod)
  t.metric("shot_period_fast", fastPeriod)
  -- cycle 0.4 s = 24 ticks (+1 idle tick between shots); / 1.4 = 17.1 ticks
  t.between(basePeriod, 24, 26, "gun_base_fire_period")
  t.between(fastPeriod, 17, 19.5, "gun_fire_rate_plus_40_percent")

  -- ---------------------------------------------------------------- size
  RT.equip(t, "re_ref_sword", {})
  local reach0 = reach(t, home, "base")
  RT.equip(t, "re_ref_sword", { "size" })
  local reach1 = reach(t, home, "sized")
  -- the swoosh area scales by 1.75 around the hand (within a block of the player's centre)
  -- the damage area scales about the weapon's grip (about 1.5 blocks in front of the body
  -- centre, like the sprite), not about the body: only the part beyond the grip grows x1.75
  local GRIP = 1.5
  local expected = 1.75 * (reach0 - RT.HALF_WIDTH - GRIP) + GRIP + RT.HALF_WIDTH
  t.gt(reach1, reach0 + 1.5, "size_extends_melee_reach")
  -- both reaches are sampled on a 0.5 block row of free-standing targets: +-2 blocks
  t.between(reach1, expected - 2, expected + 2, "size_plus_75_percent_reach")
end
