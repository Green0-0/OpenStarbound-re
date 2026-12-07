--! tier: client
--! tags: cooking, ui, e2e
--! description: Real foods end to end on the client: three cookgen-rolled foods (different planets) are eaten by using the items; the queue, the segmented gauge with icons and its hover tooltip (foods + summed buffs) are captured; a force eat at full gauge is screenshotted too
--! timeout: 2400

-- Complements client/ui/cook_gauge.lua (E3, fake queue written into the status property): here the
-- queue comes from the real path cookgen.cook -> cook_food item -> ConsumableItem -> cook.eat -> queue.lua.
-- Shots:
--   eat_gauge_three      team bar food gauge with 3 coloured chunks (oldest left), each with its food icon
--   eat_gauge_tooltip    + tooltip: "Food NN%", the 3 food names with swatches and shares, "Buffs" rows
--   eat_gauge_forced     after force eating a 4th food at full gauge: the oldest chunk shrank / vanished,
--                        the new food is the rightmost chunk
--   eat_inventory        the inventory with a stack of cook_food (recoloured food icon)

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = { world = { type = "arena" } }

local FOODS = { { "forest", 3, 31 }, { "desert", 5, 52 }, { "volcanic", 7, 73 }, { "ocean", 6, 64 } }

local function queue() return status.statusProperty("cookQueue") or {} end

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  CK.gen(t)
  t.require(status.isResource("food"), "player_has_food_resource")
  local maxFood = status.resourceMax("food")
  -- hold the gauge still while shooting
  status.setPersistentEffects("sbtest_cook_e2e", { { stat = "foodDelta", effectiveMultiplier = 0 } })
  world.sendEntityMessage(player.id(), "cook.clearQueue")
  t.wait(10)

  local foods = {}
  -- foods whose icon loads in this profile (vanilla lacks the FU icons); fills well under the gauge
  for i, f in ipairs(FOODS) do foods[i] = CK.usableFood(t, f[1], f[2], f[3], maxFood * 0.3) end

  -- eat three by using the items (fills permitting)
  -- equip, let the item settle in hand, then use; a press in the same tick as the equip can be lost
  -- (same effect as in the sim harness), so retry while the item is still held
  local function eatHeld(desc)
    c.equip(desc, 0)
    t.wait(6)
    for attempt = 1, 3 do
      c.useItem("primary", 10)
      t.wait(70)
      local held = player.primaryHandItem and player.primaryHandItem()
      if not (held and held.name == desc.name) then return true end
      t.log("eat attempt", attempt, "did not consume", desc.name)
    end
    return false
  end
  for i = 1, 3 do
    t.check(eatHeld(CK.foodItem(foods[i], 1)), "ate_food_" .. i)
  end
  t.wait(40)
  local q = queue()
  t.check(#q >= 2, "queue_has_the_eaten_foods", tostring(#q))
  t.eq(q[#q] and q[#q].name, foods[3].name, "newest_entry_is_the_last_food")
  t.near(status.resource("food"), CK.queueSum(q), 0.05, "food_equals_queue_sum")
  local totals = CK.totalsMap(status.statusProperty("cookTotals"))
  t.check(next(totals) ~= nil, "cookTotals_not_empty")

  local shot = c.screenshot("eat_gauge_three")
  c.checkNotBlank(shot, "eat_gauge_three_not_blank")
  local scale = (interface and interface.scale and interface.scale()) or 2
  c.mouseMove({ screen = { 50 * scale, 32 * scale } })
  t.wait(30)
  c.screenshot("eat_gauge_tooltip")
  c.mouseMove({ screen = { 640, 500 } })
  t.wait(10)

  -- fill to the top, then force eat the 4th food
  status.setResource("food", maxFood)  -- the rise becomes a plain entry
  t.wait(40)
  t.check(eatHeld(CK.foodItem(foods[4], 1)), "ate_food_4_at_full_gauge")
  t.wait(10)
  q = queue()
  t.eq(q[#q] and q[#q].name, foods[4].name, "force_eaten_food_is_newest")
  t.near(CK.queueSum(q), maxFood, 0.5, "gauge_still_full_after_force_eat")
  c.screenshot("eat_gauge_forced")

  -- the food item tooltip
  player.giveItem(CK.foodItem(foods[2], 3))
  c.open("inventory")
  t.wait(20)
  c.screenshot("eat_inventory")
  c.close("inventory")

  status.clearPersistentEffects("sbtest_cook_e2e")
end
