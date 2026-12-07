--! tier: sim
--! tags: cooking, combat, reweapon
--! description: Eaten food reaches a held re-weapon end to end (cook.eat -> queue -> cookTotals / reFood_* -> cook_food trait): off_primary, sit_creatures, proc_bleed, core_damage through powerMultiplier only
--! timeout: 2400
--! player: true

-- Expected (doc/cooking-overhaul/runtime.md "Weapon hooks"; needs /cook/buffs.config):
-- B = re_ref_sword basic swing 5.75. One food filling the whole gauge (share 1, effectiveness 1):
--   off_primary 20  -> reFood_primaryDamage 0.2    -> x1.2
--   sit_creatures 40 -> cookTotals.sit_creatures 40 -> x1.4 vs monsters
--   core_damage 50  -> powerMultiplier x1.5 only (the weapon must NOT also add reFood_damage)
--   => direct hit on a poptop = B * 1.2 * 1.4 * 1.5 = 14.49 (damage request after the pipeline,
--      before armour), not 21.7 (that would be core_damage counted twice).
--   proc_bleed 25 at share 1 -> 25% of the hits leave 10 cook_bleed ticks of 5% each.
-- After cook.clearQueue the same swing is B again.

require "/sbtest/fixtures/combat/re_traits.lua"

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local B = RT.SWORD_BASIC

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do
    if p:finished() then break end
    t.wait(1)
  end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function food(fill, buffs, name)
  return { name = "cook_food", count = 1, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/" .. name, name = name, tier = 4, fill = fill, effectiveness = 1,
    color = "#40a0ff", buffs = buffs } } }
end

function scenario.run(t)
  local home = RT.home(t)
  local info = ask(t, "cook.queueInfo")
  t.require(info.active == true, "queue_script_active")
  ask(t, "cook.clearQueue")
  RT.equip(t, "re_ref_sword", {})

  ask(t, "cook.eat", food(info.maxFood, {
    { id = "off_primary", value = 20 }, { id = "sit_creatures", value = 40 },
    { id = "core_damage", value = 50 }, { id = "proc_bleed", value = 25 } }, "Feast"))
  t.wait(40)
  info = ask(t, "cook.queueInfo")
  t.near(info.totals.sit_creatures or 0, 40, 0.5, "totals_sit_creatures")
  t.near(t.world.stat(t.world.playerId(), "reFood_primaryDamage"), 0.2, 0.005, "bridge_stat_reFood_primaryDamage")

  local tank = RT.target(t, home, 3)
  local r = RT.hit(t, tank)
  t.require(r ~= nil, "fed_hit")
  t.near(r.damage, B * 1.2 * 1.4 * 1.5, 0.01, "food_damage_x2_52_and_core_damage_once")
  -- bleed: 20 more swings, about 5 of them bleed (binomial, wide bounds)
  for _ = 1, 20 do RT.tap(t, t.world.position(tank), 40) end
  t.wait(320)
  local bleeds = #RT.tagged(tank, "cook_bleed")
  t.metric("bleed_ticks", bleeds)
  t.between(bleeds, 10, 140, "bleed_procs_about_a_quarter")
  t.eq(bleeds % 10, 0, "bleed_ten_ticks_each")
  RT.remove(t, tank)

  ask(t, "cook.clearQueue")
  t.wait(40)
  tank = RT.target(t, home, 3)
  r = RT.hit(t, tank)
  t.near(r and r.damage, B, 0.001, "no_food_plain_damage")
  RT.remove(t, tank)
end
