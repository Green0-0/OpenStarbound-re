--! tier: sim
--! tags: cooking, e2e
--! description: Eating a cook_food (real consumption) and cook.eat messages push queue entries oldest first with amount = fill, the food resource equals the queue sum, cookTotals = sum(value x amount / maxFood), stat-kind buffs reach the player's stats, a falling food resource drains the oldest entry first (then the next), a rise from a non-cook source appends a plain buff-less entry
--! timeout: 3600
--! player: true

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 },
  player = { species = "human", mode = "casual" }
}

-- natural hunger drain between two reads (casual has hunger in this overhaul)
local DRAIN_EPS = 0.35
-- the queue reconciles with the food resource on its own (throttled, <= 0.5 s) schedule: up to ~0.03 of drain apart
local SUM_EPS = 0.06

local function statKinds(t, totals)
  -- buff id -> stat name for buffs with exactly one "value" stat apply whose stat no other
  -- active buff touches (so the stat delta is attributable)
  local defs = CK.buffsConfig(t).buffs
  local owners, single = {}, {}
  for id in pairs(totals) do
    for _, a in ipairs(defs[id] and defs[id].apply or {}) do
      if a.kind == "stat" then owners[a.stat] = (owners[a.stat] or 0) + 1 end
    end
  end
  for id in pairs(totals) do
    local def = defs[id]
    if def and (def.mode == nil or def.mode == "L") and def.hardCap == nil then
      for _, a in ipairs(def.apply or {}) do
        if a.kind == "stat" and a.op == "value" and owners[a.stat] == 1 then single[id] = a end
      end
    end
  end
  return single
end

function scenario.run(t)
  CK.gen(t)
  CK.attachProbe(t)
  local s0 = CK.state(t)
  local maxFood = s0.maxFood
  t.require(type(maxFood) == "number" and maxFood > 0, "player_has_a_food_resource")

  -- three usable test foods (icons loadable in this profile) from different planets whose fills fit
  -- the gauge together (vanilla maxFood 70, FU larger)
  local foods = CK.foodsFitting(t, 3, maxFood * 0.95, 100)
  t.require(#foods >= 2, "two_or_more_foods_fit_the_gauge", "maxFood " .. maxFood)
  for i, f in ipairs(foods) do t.log("food", i, f.name, "fill", f.fill, CK.json(f.buffs)) end

  -- baseline stats: half gauge of plain food (no buffs, not hungry)
  CK.setFood(t, maxFood * 0.5)
  t.wait(40)
  local statsOf = {}
  for _, def in pairs(CK.buffsConfig(t).buffs) do
    for _, a in ipairs(def.apply or {}) do if a.kind == "stat" then statsOf[#statsOf + 1] = a.stat end end
  end
  local base = CK.state(t, statsOf)
  local plain = base.queue or {}
  t.eq(#plain, 1, "rise_from_non_cook_source_is_one_plain_entry")
  if plain[1] then t.eq(#(plain[1].buffs or {}), 0, "plain_entry_has_no_buffs") end

  -- empty gauge, then eat
  t.eq(CK.message(t, "cook.clearQueue"), true, "queue_cleared")
  CK.setFood(t, 0)
  t.wait(5)

  -- food 1: real consumption of an item stack
  CK.eatItem(t, CK.foodItem(foods[1], 2))
  t.eq(player.hasCountOfItem("cook_food"), 1, "eating_consumed_exactly_one_food")
  local st = CK.state(t)
  t.require(type(st.queue) == "table" and #st.queue == 1, "real_consumption_queued_one_entry", CK.json(st.queue))
  t.eq(st.queue[1].name, foods[1].name, "entry_has_the_food_name")
  t.near(st.queue[1].amount, foods[1].fill, DRAIN_EPS, "entry_amount_is_fill")
  t.near(st.food, CK.queueSum(st.queue), SUM_EPS, "food_resource_equals_queue_sum")
  t.check(type(st.queue[1].color) == "string", "entry_has_a_colour")
  t.check(type(st.queue[1].icon) == "string", "entry_has_an_icon")

  -- foods 2..n: the engine's message
  for i = 2, #foods do
    CK.eatMessage(t, foods[i])
    t.wait(5)
  end
  t.wait(40)
  st = CK.state(t, statsOf)
  t.eq(#st.queue, #foods, "one_entry_per_food")
  for i, f in ipairs(foods) do
    t.eq(st.queue[i] and st.queue[i].name, f.name, "queue_order_oldest_first_" .. i)
  end
  t.near(st.food, CK.queueSum(st.queue), SUM_EPS, "food_equals_sum_after_several")

  -- totals and stats
  local totals = CK.totalsMap(st.totals)
  local expected = CK.expectedTotals(t, st.queue, st.maxFood)
  local hardCapped = {}
  for id, def in pairs(CK.buffsConfig(t).buffs) do if def.hardCap ~= nil then hardCapped[id] = true end end
  local compared = 0
  for id, v in pairs(expected) do
    if not hardCapped[id] then
      compared = compared + 1
      t.near(totals[id] or 0, v, math.max(0.05, math.abs(v) * 0.02), "cookTotals_" .. id)
    end
  end
  t.gt(compared, 0, "some_linear_totals_compared")
  local statChecks = 0
  for id, a in pairs(statKinds(t, totals)) do
    local delta = (st.stats[a.stat] or 0) - (base.stats[a.stat] or 0)
    t.near(delta, totals[id] * (a.scale or 1), math.max(0.002, math.abs(totals[id] * (a.scale or 1)) * 0.03), "stat_" .. a.stat .. "_from_" .. id)
    statChecks = statChecks + 1
  end
  t.log("stat deltas checked:", statChecks)

  -- drain: half of the oldest entry
  local q = st.queue
  local a1 = q[1].amount
  local cut = a1 * 0.5
  CK.setFood(t, st.food - cut)
  t.wait(40)
  local d = CK.state(t)
  t.eq(#d.queue, #q, "partial_drain_keeps_all_entries")
  t.near(d.queue[1].amount, a1 - cut, DRAIN_EPS, "drain_takes_from_the_oldest")
  t.near(d.queue[2].amount, q[2].amount, 0.01, "second_entry_untouched_by_partial_drain")

  -- drain past the oldest: it disappears, the next one shrinks
  local a2 = d.queue[2].amount
  local cut2 = d.queue[1].amount + a2 * 0.25
  CK.setFood(t, d.food - cut2)
  t.wait(40)
  local e = CK.state(t)
  t.eq(#e.queue, #q - 1, "oldest_entry_removed_when_drained")
  -- removal is structural: the networked property (HUD) follows within 0.5 s, not after the 5 s drift write
  t.eq(#(e.propertyQueue or {}), #e.queue, "networked_queue_follows_entry_removal")
  t.eq(e.queue[1].name, foods[2].name, "next_food_is_now_the_oldest")
  t.near(e.queue[1].amount, a2 * 0.75, DRAIN_EPS, "remainder_drains_from_the_next_entry")
  t.near(e.food, CK.queueSum(e.queue), SUM_EPS, "food_equals_sum_after_drain")
  -- buffs shrink with the gauge share
  local before, after = CK.totalsMap(st.totals), CK.totalsMap(e.totals)
  local shrunk = false
  for id, v in pairs(CK.expectedTotals(t, e.queue, e.maxFood)) do
    if not hardCapped[id] then
      t.near(after[id] or 0, v, math.max(0.05, math.abs(v) * 0.02), "totals_after_drain_" .. id)
      if math.abs(after[id] or 0) < math.abs(before[id] or 0) - 1e-3 then shrunk = true end
    end
  end
  t.check(shrunk, "drain_reduces_buff_totals")

  -- natural hunger drain (casual mode has hunger) also eats the oldest entry
  local n0 = CK.state(t)
  t.waitSeconds(20)
  local n1 = CK.state(t)
  t.lt(n1.food, n0.food, "food_drains_over_time")
  t.lt(n1.queue[1].amount, n0.queue[1].amount, "natural_drain_from_the_oldest")
  if #n0.queue > 1 and #n1.queue == #n0.queue then
    t.near(n1.queue[#n1.queue].amount, n0.queue[#n0.queue].amount, 0.01, "newest_untouched_by_natural_drain")
  else
    t.log("newest_untouched_by_natural_drain skipped: only", #n0.queue, "entry left (oldest == newest)")
  end

  -- rise from a non-cook source appends a plain entry
  CK.setFood(t, n1.food + 5)
  t.wait(40)
  local r = CK.state(t)
  local last = r.queue[#r.queue]
  t.eq(#r.queue, #n1.queue + 1, "rise_appends_an_entry")
  t.eq(#(last.buffs or {}), 0, "appended_entry_is_plain")
  t.near(last.amount, 5, DRAIN_EPS, "plain_entry_amount_is_the_rise")
end
