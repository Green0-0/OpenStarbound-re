--! tier: sim
--! tags: cooking, e2e
--! description: Force eat at a full gauge: eating a cook_food is never blocked (no wellfed), the new food enters whole at the newest end, the oldest entries are trimmed so the queue sum stays maxFood, totals follow
--! timeout: 3000
--! player: true

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 },
  player = { species = "human", mode = "casual" }
}

function scenario.run(t)
  CK.gen(t)
  CK.attachProbe(t)
  local maxFood = CK.state(t).maxFood
  t.eq(CK.message(t, "cook.clearQueue"), true, "queue_cleared")
  CK.setFood(t, 0)
  t.wait(5)

  -- fill the gauge with food A (by messages) until it is full
  -- usable in this profile (icon loads), and B smaller than the gauge so the trim is visible
  local a = CK.usableFood(t, "forest", 4, 11)
  local b = CK.usableFood(t, "volcanic", 6, 22, maxFood * 0.6)
  t.require(a.fill > 0 and b.fill > 0, "test_foods_have_fill")
  local n = 0
  repeat
    CK.eatMessage(t, a)
    t.wait(3)
    n = n + 1
  until CK.state(t).food >= maxFood - 0.01 or n > 20
  t.wait(40)
  local full = CK.state(t)
  -- 40 ticks of casual hunger drain (~0.04 at 0.0583/s) separate the last eat from this read
  t.near(full.food, maxFood, 0.35, "gauge_full")
  t.near(CK.queueSum(full.queue), maxFood, 0.35, "queue_sum_capped_at_maxFood")
  local effects = t.world.statusEffects(t.world.playerId()) or {}
  for _, e in ipairs(effects) do t.check(e ~= "wellfed", "no_wellfed_effect") end

  -- force eat B for real while full
  CK.eatItem(t, CK.foodItem(b, 1))
  t.eq(player.hasCountOfItem("cook_food"), 0, "food_eaten_at_full_gauge")
  t.wait(40)
  local after = CK.state(t)
  local last = after.queue[#after.queue]
  t.eq(last.name, b.name, "forced_food_is_the_newest_entry")
  t.near(last.amount, math.min(b.fill, maxFood), 0.35, "forced_food_enters_whole")
  t.near(CK.queueSum(after.queue), maxFood, 0.35, "sum_stays_maxFood")
  t.near(after.food, CK.queueSum(after.queue), 0.01, "food_equals_sum_after_force_eat")
  -- what was pushed out came from the oldest end: the A part shrank by B's fill
  local aLeft = 0
  for i = 1, #after.queue - 1 do
    t.eq(after.queue[i].name, a.name, "older_entries_are_food_a_" .. i)
    aLeft = aLeft + after.queue[i].amount
  end
  t.near(aLeft, maxFood - math.min(b.fill, maxFood), 0.35, "oldest_trimmed_by_the_new_fill")

  -- totals moved towards B
  local tb = CK.totalsMap(after.totals)
  for id, v in pairs(CK.expectedTotals(t, after.queue, maxFood)) do
    local def = CK.buffsConfig(t).buffs[id]
    if def and def.hardCap == nil then
      t.near(tb[id] or 0, v, math.max(0.05, math.abs(v) * 0.02), "totals_after_force_eat_" .. id)
    end
  end

  -- eating B twice more pushes A further out; queue never exceeds maxFood
  CK.eatMessage(t, b); t.wait(3)
  CK.eatMessage(t, b); t.wait(40)
  local again = CK.state(t)
  t.near(CK.queueSum(again.queue), maxFood, 0.35, "sum_still_maxFood")
  t.eq(again.queue[#again.queue].name, b.name, "newest_is_b")
end
