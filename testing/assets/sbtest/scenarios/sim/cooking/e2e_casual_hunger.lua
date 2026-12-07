--! tier: sim
--! tags: cooking, e2e
--! description: Casual mode has hunger (playermodes.config patch): the food resource is not reset to full every tick, it drains over time, and the buff queue drains with it
--! timeout: 2400
--! player: true

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 },
  player = { species = "human", mode = "casual" }
}

function scenario.run(t)
  local modes = root.assetJson("/playermodes.config")
  t.eq(modes.casual.hunger, true, "casual_mode_hunger_on_in_config")
  CK.attachProbe(t)
  local maxFood = CK.state(t).maxFood
  CK.setFood(t, maxFood * 0.5)
  t.wait(2)
  local s0 = CK.state(t)
  t.near(s0.food, maxFood * 0.5, 0.2, "food_stays_where_it_was_set")
  t.waitSeconds(30)
  local s1 = CK.state(t)
  t.lt(s1.food, s0.food, "food_drains_in_casual")
  t.gt(s1.food, 0, "not_starving_yet")
  t.lt(s1.food, maxFood - 0.5, "food_not_reset_to_full")
  t.near(CK.queueSum(s1.queue), s1.food, 0.05, "queue_follows_the_drain")
  t.metric("casual_food_drain_per_second", (s0.food - s1.food) / 30)
end
