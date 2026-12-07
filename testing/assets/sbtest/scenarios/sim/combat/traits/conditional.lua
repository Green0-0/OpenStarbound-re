--! tier: sim
--! tags: combat, item, reweapon, traits
--! description: Conditional damage traits: creatures +40%, hostile NPCs +40%, anti-element +50% per element, enemies at max HP +100%, vulnerability 3% x10 stacks expiring after 5 s, holder at full HP +40%, holder below 15% HP +50%
--! timeout: 4200
--! player: true

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local B = RT.SWORD_BASIC

-- Health a hostile NPC loses to one basic swing of the equipped weapon. The NPC is
-- paralysed (vanilla "stunned" resource: no behaviour, no attacks) so the player keeps
-- full health for the later checks.
local function npcSwingLoss(t, home, label)
  RT.home(t)
  local npc = t.world.spawnNpc("human", "hostile", { home[1] + 3, home[2] }, 1)
  t.require(npc ~= nil, label .. "_npc_spawned")
  t.world.applyStatusEffect(npc, "paralysis", 600)
  t.wait(25)
  local hp0 = t.world.health(npc)[1]
  RT.tap(t, t.world.position(npc), 30)
  local lost = hp0 - t.world.health(npc)[1]
  t.world.remove(npc)
  t.wait(40)
  t.gt(lost, 0, label .. "_swing_hit_npc")
  return lost
end

function scenario.run(t)
  local home = RT.home(t)
  local pid = t.world.playerId()

  -- ---------------------------------------------------------------- NPC baseline
  RT.equip(t, "re_ref_sword", {})
  local npcBase = npcSwingLoss(t, home, "baseline")

  -- ---------------------------------------------------------------- creatures / NPCs / anti-element
  RT.equip(t, "re_ref_sword", { "creature_damage", "npc_damage", "anti_fire", "anti_ice" })
  local plain = RT.target(t, home, 3)
  local r = RT.hit(t, plain)
  t.require(r ~= nil, "creature_hit")
  t.near(r.damage, B * 1.4, 0.001, "creatures_plus_40_percent")
  RT.remove(t, plain)

  local fiery = RT.target(t, home, 3, { stats = { fireResistance = 0.5 } })
  r = RT.hit(t, fiery)
  t.near(r and r.damage, B * 1.4 * 1.5, 0.001, "anti_fire_plus_50_percent_vs_fire_attuned")
  RT.remove(t, fiery)

  local icy = RT.target(t, home, 3, { stats = { iceResistance = 0.5 } })
  r = RT.hit(t, icy)
  t.near(r and r.damage, B * 1.4 * 1.5, 0.001, "anti_ice_plus_50_percent_vs_ice_attuned")
  RT.remove(t, icy)

  -- weak to fire is not "of the fire element"; other elements do not count either
  local other = RT.target(t, home, 3, { stats = { fireResistance = -0.5, electricResistance = 0.5, poisonResistance = 0.5 } })
  r = RT.hit(t, other)
  t.near(r and r.damage, B * 1.4, 0.001, "anti_fire_ice_ignore_other_attunements")
  RT.remove(t, other)

  local npcBonus = npcSwingLoss(t, home, "npc_damage")
  t.metric("npc_damage_ratio", npcBonus / npcBase)
  t.near(npcBonus / npcBase, 1.4, 0.01, "hostile_npcs_plus_40_percent")

  RT.equip(t, "re_ref_sword", { "anti_electric", "anti_poison" })
  local both = RT.target(t, home, 3, { stats = { electricResistance = 0.5, poisonResistance = 0.5 } })
  r = RT.hit(t, both)
  t.near(r and r.damage, B * 1.5 * 1.5, 0.001, "anti_electric_and_anti_poison_plus_50_percent_each")
  RT.remove(t, both)
  local shocky = RT.target(t, home, 3, { stats = { electricResistance = 0.5, fireResistance = 0.5 } })
  r = RT.hit(t, shocky)
  t.near(r and r.damage, B * 1.5, 0.001, "anti_electric_alone")
  RT.remove(t, shocky)

  -- ---------------------------------------------------------------- max HP strike + vulnerability
  RT.equip(t, "re_ref_sword", { "max_hp_strike", "vulnerability" })
  local tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 2, 0.001, "enemy_at_max_hp_plus_100_percent")
  t.near(t.world.stat(tank, "reDamageTaken"), 0.03, 0.0001, "vulnerability_first_stack")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.03, 0.001, "second_hit_no_max_hp_bonus_but_3_percent_more")
  t.near(t.world.stat(tank, "reDamageTaken"), 0.06, 0.0001, "vulnerability_second_stack")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.06, 0.001, "third_hit_6_percent_more")
  -- 9 more swings, one every second: the stacks stop at 10
  for _ = 1, 9 do RT.tap(t, t.world.position(tank), 60) end
  t.near(t.world.stat(tank, "reDamageTaken"), 0.30, 0.0001, "vulnerability_caps_at_10_stacks")
  t.eq(#RT.direct(tank), 12, "all_twelve_swings_hit")
  r = RT.last(RT.direct(tank))
  t.near(r.damage, B * 1.30, 0.001, "hit_at_10_stacks_takes_30_percent_more")
  -- the last hit landed ~50 ticks ago: still there after 4 s without hits, gone after 5 s
  t.wait(190)
  t.near(t.world.stat(tank, "reDamageTaken"), 0.30, 0.0001, "vulnerability_holds_for_4s")
  t.wait(90)
  t.near(t.world.stat(tank, "reDamageTaken"), 0, 0.0001, "vulnerability_all_stacks_gone_after_5s")
  RT.remove(t, tank)

  -- ---------------------------------------------------------------- holder health
  RT.equip(t, "re_ref_sword", { "full_hp_damage", "low_hp_damage" })
  tank = RT.target(t, home, 3)
  local info = t.world.playerInfo()
  t.near(info.health, info.maxHealth, 0.001, "player_starts_at_full_health")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.4, 0.001, "full_hp_plus_40_percent")

  t.world.damage(pid, info.maxHealth * 0.5)
  t.wait(5)
  t.near(t.world.playerInfo().health, info.maxHealth * 0.5, 0.01, "player_at_half_health")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B, 0.001, "half_hp_no_bonus")

  t.wait(120)   -- player hit invulnerability
  t.world.damage(pid, info.maxHealth * 0.36)
  t.wait(5)
  local frac = t.world.playerInfo().health / info.maxHealth
  t.between(frac, 0.13, 0.145, "player_below_15_percent")
  r = RT.hit(t, tank)
  t.near(r and r.damage, B * 1.5, 0.001, "below_15_percent_hp_plus_50_percent")
end
