--! tier: sim
--! tags: cooking, hunger, item
--! description: Eating a cook_food item (engine ConsumableItem -> cook.eat) adds it to the food queue, even at a full gauge
--! timeout: 1800
--! player: true

-- Expected: each primary-fire use consumes one cook_food, the queue grows by one entry named
-- "Test Stew" with amount = fill, the food resource rises by the fill; at a full gauge the item
-- is still eaten (force eat) and the queue stays at maxFood. On-eat eat_heal restores 25% health.

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  player = { species = "human", mode = "survival" }
}

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do
    if p:finished() then break end
    t.wait(1)
  end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function eatOnce(t)
  t.world.playerControl({primary = true}, 10)
  t.wait(60)
end

function scenario.run(t)
  t.require(root.itemConfig("cook_food") ~= nil, "cook_food_item_exists")
  t.wait(20)
  local pid = t.world.playerId()
  ask(t, "cook.clearQueue")
  local maxFood = ask(t, "cook.queueInfo").maxFood
  local fill = math.floor(maxFood * 0.4)
  local item = { name = "cook_food", count = 4, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/stew", name = "Test Stew", tier = 3, fill = fill, effectiveness = 1,
    color = "#c08040", buffs = {{id = "core_damage", value = 60}}, onEat = {{id = "eat_heal", value = 25}} } } }
  t.require(t.world.playerEquip("primary", item), "food_equipped")
  t.wait(10)

  t.world.damage(pid, t.world.playerInfo().maxHealth * 0.5)
  t.wait(5)
  local hp0 = t.world.playerInfo().health
  eatOnce(t)
  local info = ask(t, "cook.queueInfo")
  t.eq(#info.queue, 1, "first_food_queued")
  t.eq(info.queue[1].name, "Test Stew", "entry_name")
  t.near(t.world.resource(pid, "food"), fill, 0.2, "food_rose_by_fill")
  t.near(info.totals.core_damage or 0, 60 * fill / maxFood, 0.5, "damage_total_by_share")
  t.near(t.world.playerInfo().health - hp0, t.world.playerInfo().maxHealth * 0.25, 1, "eat_heal_25pct")

  eatOnce(t) eatOnce(t) eatOnce(t)   -- 4 x 40% > 100%: force eat trims the oldest
  info = ask(t, "cook.queueInfo")
  t.near(t.world.resource(pid, "food"), maxFood, 0.3, "gauge_full")
  t.check(#info.queue >= 3, "force_eat_kept_newest", #info.queue)
  t.near(info.totals.core_damage or 0, 60, 0.5, "full_gauge_of_one_food_gives_display_value")
  t.check(t.world.playerInfo().primaryItem == nil, "all_four_eaten")
end
