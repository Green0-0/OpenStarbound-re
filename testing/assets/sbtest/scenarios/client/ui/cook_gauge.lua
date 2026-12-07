--! tier: client
--! tags: cooking, ui
--! description: Cook hunger gauge: fake 3-entry cookQueue + cookTotals on the player, screenshots the segmented food bar, its hover tooltip, the low-food flash and the plain-bar fallback
--! timeout: 1800

-- What the shots should show (doc/cooking-overhaul/hud.md):
--   gauge_full     food bar (team bar, top left, under the energy bar) split into 3 chunks, oldest at the left:
--                  orange (bread, 25%), blue (stew, 35%), green (salad, 20%), 1 px black separators, the last 20%
--                  dark; a food icon centred on each chunk.
--   gauge_tooltip  same, plus a tooltip at the cursor: "Food 80%", the 3 foods with colour swatches and shares,
--                  a rule, "Buffs" and one line per cookTotals entry (names from /cook/buffs.config, else ids;
--                  the negative one in red).
--   gauge_low      one thin chunk (5%) without icon; on alternate frames the whole gauge is whitened (low food).
--   gauge_plain    cookQueue removed: the normal yellow food bar again.
-- The food bar only exists when the player mode has hunger (casual hunger is turned on by the cook assets).
-- The queue runtime (/scripts/cook/queue.lua) may rewrite cookQueue/cookTotals from the food resource; the food
-- resource is set to the queue sum so that it agrees.

scenario = {
  world = { type = "arena" }
}

local function entries(maxFood)
  return {
    { amount = 0.25 * maxFood, fill = 0.25 * maxFood, name = "Ember Bread", icon = "/items/generic/food/tier1/bread.png",
      directives = "?hueshift=-10", color = "#e8913a", tier = 2, eatenAt = 0,
      buffs = { { id = "core_damage", value = 40 }, { id = "mob_speed", value = -10 } } },
    { amount = 0.35 * maxFood, fill = 0.35 * maxFood, name = "Frostmelon Stew", icon = "/items/generic/food/tier3/automatostew.png",
      directives = "?hueshift=40", color = "#7fd0ff", tier = 4, eatenAt = 0,
      buffs = { { id = "core_defense", value = 60 }, { id = "core_health", value = 30 } } },
    { amount = 0.20 * maxFood, fill = 0.20 * maxFood, name = "Verdant Salad", icon = "/items/generic/food/tier5/eggshootsalad.png",
      directives = "", color = "#6fd46a", tier = 5, eatenAt = 0,
      buffs = { { id = "core_health", value = 50 } } }
  }
end

local totals = {
  core_damage = 10,
  core_defense = 21,
  core_health = 20.5,
  mob_speed = -2.5,
  cook_unknown_test_buff = 3
}

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)

  t.require(status.isResource("food"), "player_has_food_resource", "player mode without hunger: no food bar to test")
  local maxFood = status.resourceMax("food")
  t.require(maxFood and maxFood > 0, "food_max_positive", maxFood)
  t.check(root.assetJson("/interface/cook/gauge.config").enabled ~= false, "gauge_config_loads")

  -- keep the gauge still: no hunger drain while shooting
  status.setPersistentEffects("sbtest_cook_gauge", { { stat = "foodDelta", effectiveMultiplier = 0 } })

  local queue = entries(maxFood)
  status.setStatusProperty("cookQueue", queue)
  status.setStatusProperty("cookTotals", totals)
  status.setResource("food", 0.8 * maxFood)
  t.wait(10)
  t.check(type(status.statusProperty("cookQueue")) == "table", "cook_queue_set")

  local full = c.screenshot("gauge_full")
  c.checkNotBlank(full, "gauge_full_not_blank")

  -- hover the gauge: team bar food bar is at interface x 30..70 (vanilla) / 30..90 (FU), 30..35 below the top
  local scale = (interface and interface.scale and interface.scale()) or 2
  c.mouseMove({ screen = { 50 * scale, 32 * scale } })
  t.wait(30)
  c.screenshot("gauge_tooltip")
  c.mouseMove({ screen = { 640, 500 } })
  t.wait(10)

  -- low food: one 5% entry, under /player.config:foodLowThreshold
  local low = entries(maxFood)[2]
  low.amount = 0.05 * maxFood
  status.setStatusProperty("cookQueue", { low })
  status.setStatusProperty("cookTotals", { core_defense = 3 })
  status.setResource("food", 0.05 * maxFood)
  t.wait(10)
  c.screenshot("gauge_low")

  -- fallback: property removed -> plain bar
  status.setStatusProperty("cookQueue", nil)
  status.setStatusProperty("cookTotals", nil)
  status.setResource("food", 0.6 * maxFood)
  t.wait(10)
  c.screenshot("gauge_plain")

  status.clearPersistentEffects("sbtest_cook_gauge")
end
