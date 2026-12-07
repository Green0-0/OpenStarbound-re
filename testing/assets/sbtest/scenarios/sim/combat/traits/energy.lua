--! tier: sim
--! tags: combat, item, reweapon, traits
--! description: Energy traits: +20 energy on damage taken (once per second), +5 per second standing still, +5 per second not attacking, primary attacks pay 50% of their energy budget up front for +50% damage
--! timeout: 3600
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local function energy(t) return RT.weaponState(t).energy end

-- Waits for the next energy grant (the per-second traits pay on their own clock) so that
-- what follows starts right at the beginning of a second. Returns the energy after it.
local function nextGrant(t, label)
  local e0 = energy(t)
  local got = t.waitUntil(function()
    local s = RT.peek(t)
    return s and s.energy > e0 + 0.001
  end, 90, label .. "_grant_within_1.5s")
  return energy(t)
end

function scenario.run(t)
  local home = RT.home(t)
  local pid = t.world.playerId()

  -- ---------------------------------------------------------------- energy on damage taken
  RT.equip(t, "re_ref_sword", { "hurt_energy" })
  t.near(energy(t), 0, 0.001, "hurt_energy_starts_empty")
  t.world.damage(pid, 1)
  t.wait(4)
  t.near(energy(t), 20, 0.001, "damage_taken_grants_20_energy")
  t.wait(20)
  t.world.damage(pid, 1)
  t.wait(4)
  t.near(energy(t), 20, 0.001, "at_most_once_per_second")
  t.wait(50)   -- 78 ticks after the first grant
  t.world.damage(pid, 1)
  t.wait(4)
  t.near(energy(t), 40, 0.001, "grants_again_after_a_second")
  t.wait(70)

  -- ---------------------------------------------------------------- standing still
  RT.equip(t, "re_ref_sword", { "still_energy" })
  local e = nextGrant(t, "still")
  t.wait(170)
  t.near(energy(t), e + 10, 0.001, "still_two_grants_in_under_3s")
  t.wait(20)
  t.near(energy(t), e + 15, 0.001, "still_5_energy_per_second")
  e = nextGrant(t, "still_sync")
  -- walking: nothing, and the running second is lost
  t.world.playerControl({ right = true, aim = { home[1] + 30, home[2] } }, 90)
  t.wait(100)
  t.near(energy(t), e, 0.001, "no_energy_while_moving")
  t.wait(45)
  t.near(energy(t), e, 0.001, "moving_reset_the_second")
  t.wait(30)
  t.near(energy(t), e + 5, 0.001, "still_again_pays_after_a_full_second")
  RT.home(t)

  -- ---------------------------------------------------------------- not attacking
  RT.equip(t, "re_ref_sword", { "calm_energy" })
  e = nextGrant(t, "calm")
  t.wait(170)
  t.near(energy(t), e + 10, 0.001, "calm_two_grants_in_under_3s")
  t.wait(20)
  t.near(energy(t), e + 15, 0.001, "calm_5_energy_per_second")
  e = nextGrant(t, "calm_sync")
  -- charging counts as attacking (the player stands still the whole time)
  t.world.playerControl({ primary = true, aim = { home[1] + 10, home[2] } }, 400)
  t.wait(150)
  t.near(energy(t), e, 0.001, "no_energy_while_charging")
  -- the release is a charged attack into the air; the second starts when the weapon is idle again
  t.world.playerRelease()
  t.require(t.waitUntil(function()
    local s = RT.peek(t)
    return s and s.state == "idle"
  end, 200, "idle_after_charged_attack"), "weapon_idle_again")
  t.eq(RT.weaponState(t).lastAttack.kind, "charged", "charge_was_released_as_charged_attack")
  t.wait(50)
  t.near(energy(t), e, 0.001, "attacking_reset_the_second")
  t.wait(20)
  t.near(energy(t), e + 5, 0.001, "idle_again_pays_after_a_full_second")
  RT.home(t)

  -- ---------------------------------------------------------------- energy burn
  RT.equip(t, "re_ref_sword", { "energy_burn" })
  local tank = RT.target(t, home, 3)
  -- no energy: a normal attack
  local r = RT.hit(t, tank)
  t.require(r ~= nil, "burn_swing_hit")
  t.near(r.damage, RT.SWORD_BASIC, 0.001, "no_energy_no_boost")
  t.near(energy(t), RT.SWORD_ENERGY, 0.001, "normal_energy_gain")
  -- 1.2 energy is less than half of the 2.5 the swing would gain: still nothing
  RT.setEnergy(t, 1.2)
  r = RT.hit(t, tank)
  t.near(r and r.damage, RT.SWORD_BASIC, 0.001, "not_enough_energy_no_boost")
  t.near(energy(t), 1.2 + RT.SWORD_ENERGY, 0.001, "nothing_spent_without_boost")
  -- enough: 1.25 is paid up front, the hit deals +50% and still grants its 2.5
  RT.setEnergy(t, 10)
  r = RT.hit(t, tank)
  t.near(r and r.damage, RT.SWORD_BASIC * 1.5, 0.001, "energy_burn_plus_50_percent_damage")
  local s = RT.weaponState(t)
  t.near(s.energy, 10 - 1.25 + 2.5, 0.001, "burn_costs_half_the_gain_and_hit_still_gains")
  t.near(s.lastAttack.damageMultiplier, 1.5, 0.001, "attack_multiplier_1.5")
  -- a boosted miss loses the cost
  t.world.playerSetPosition({ home[1] - 30, home[2] })
  t.wait(6)
  RT.setEnergy(t, 10)
  RT.tap(t, { home[1] - 24, home[2] }, 60)
  s = RT.weaponState(t)
  t.eq(s.lastAttack.hits, 0, "swing_far_away_missed")
  t.near(s.energy, 10 - 1.25, 0.001, "boosted_miss_loses_the_cost")
  RT.home(t)
  -- charged: budget 5 * (0.8 + 0.5) = 6.5, cost 3.25, damage x1.2 x1.5
  RT.setEnergy(t, 10)
  local n = #RT.direct(tank)
  t.world.playerControl({ primary = true, aim = t.world.position(tank) }, 60)
  t.wait(60 + 60)
  local list = RT.direct(tank)
  t.require(#list > n, "charged_burn_hit")
  t.near(list[#list].damage, 11.5 * (1.3 + 0.25) * 1.2 * 1.5, 0.001, "charged_energy_burn_damage")
  t.near(energy(t), 10 - 3.25 + 6.5, 0.001, "charged_burn_cost_and_gain")
  -- the secondary is never boosted
  RT.home(t)
  RT.setEnergy(t, 100)
  n = #RT.direct(tank)
  -- the dash goes where the weapon faced on the tick before the press: aim first
  t.world.playerAim(t.world.position(tank))
  t.wait(4)
  t.world.playerFire("alt", 3, t.world.position(tank))
  t.wait(60)
  list = RT.direct(tank)
  s = RT.weaponState(t)
  t.require(#list > n, "secondary_hit", string.format("lastAttack %s hits %s", s.lastAttack.kind, s.lastAttack.hits))
  t.near(list[#list].damage, 14, 0.001, "secondary_not_boosted")
  t.near(energy(t), 70, 0.001, "secondary_only_pays_its_cost")
end
