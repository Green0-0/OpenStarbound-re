--! tier: client
--! tags: combat, reweapon, traits, cards, ui, visual
--! description: Opens the Trait Bench with a re_ref_sword and trait cards, applies a card, selects a row, extracts; screenshots of every state (pane art, rows, preview, flash, tooltip)
--! timeout: 2400

scenario = {
  world = { type = "arena" }
}

local PANE = "/interface/re/traitbench/traitbench.config"

-- real descriptor of an inventory item (the bench takes items by exact match)
local function findItem(name, traitId)
  for _, item in ipairs(player.itemsWithTag(name == "re_ref_sword" and "reweapon" or "retraitcard")) do
    if item.name == name and (traitId == nil or (item.parameters or {}).traitId == traitId) then return item end
  end
  return nil
end

local function countCards(traitId)
  return player.hasCountOfItem({ name = "re_traitcard", count = 1, parameters = { traitId = traitId } }, true)
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  c.closeWindows()
  player.setProperty("reTraitBenchLayout", nil)

  player.giveItem({ name = "re_ref_sword", count = 1, parameters = { reTraits = {
    { id = "re_ref_power", source = "inherent" }, { id = "re_ref_mark", source = "bound" } } } })
  player.giveItem({ name = "re_traitcard", count = 2, parameters = { traitId = "re_ref_wisp" } })
  player.giveItem({ name = "re_traitextractor", count = 1, parameters = {} })
  player.giveItem({ name = "re_traitcard_random", count = 1, parameters = {} })
  t.wait(5)
  local sword, card = findItem("re_ref_sword"), findItem("re_traitcard", "re_ref_wisp")
  t.require(sword ~= nil and card ~= nil, "items_in_inventory")
  card.count = 1

  local cfg = root.assetJson(PANE)
  cfg.reLoad = { weapon = sword, tool = card }
  cfg.reDebugLayout = true
  player.interact("ScriptPane", cfg)
  t.require(t.waitUntil(function() return player.getProperty("reTraitBenchLayout") ~= nil end, 120, "bench_reports_layout"), "bench_opened")
  t.wait(20)                                   -- the pane is moved next to the inventory after it opens
  local layout = player.getProperty("reTraitBenchLayout")
  local scale = layout.scale or 2
  local height = c.camera().screenSize[2]
  -- widget coordinates (traitbench.config, pane units) -> screenshot pixels
  local function at(x, y)
    return { screen = { (layout.position[1] + x) * scale, height - (layout.position[2] + y) * scale } }
  end
  local APPLY, ROW = at(217, 34), function(i) return at(125, ({ 167, 142, 117, 92 })[i]) end

  t.check(not player.hasItem(sword, true), "weapon_moved_from_inventory_to_bench")
  t.eq(countCards("re_ref_wisp"), 1, "one_card_moved_to_bench")
  local shot = c.screenshot("bench_card_adds", { settle = 5 })
  c.checkNotBlank(shot, "bench_shot_not_blank")

  -- hover a trait row: full description tooltip
  c.mouseMove(ROW(2))
  t.wait(90)
  c.screenshot("bench_row_tooltip", { settle = 2 })

  -- Apply: the card binds as third trait (flash on row 3)
  c.click("left", APPLY)
  t.wait(6)
  c.screenshot("bench_apply_flash", { settle = 1 })
  t.wait(60)
  c.screenshot("bench_after_apply", { settle = 2 })

  -- extractor: put it in the card slot through the cursor, pick the first bound row
  local extractor = findItem("re_traitextractor")
  t.require(extractor ~= nil and player.consumeItem(extractor, false, true) ~= nil, "extractor_taken")
  player.setSwapSlotItem(extractor)
  t.wait(3)
  c.click("left", at(141, 198))
  t.wait(10)
  t.check(player.swapSlotItem() == nil, "extractor_placed_in_card_slot")
  c.screenshot("bench_extractor_needs_row", { settle = 2 })
  c.click("left", ROW(1))                      -- inherent: refused
  t.wait(10)
  c.screenshot("bench_extractor_inherent_refused", { settle = 2 })
  c.click("left", ROW(2))
  t.wait(10)
  c.screenshot("bench_extractor_row_selected", { settle = 2 })
  c.click("left", APPLY)
  t.wait(40)
  t.eq(player.hasCountOfItem({ name = "re_traitcard", count = 1, parameters = { traitId = "re_ref_mark" } }, true), 1, "extracted_card_returned_to_inventory")
  t.check(not player.hasItem({ name = "re_traitextractor", count = 1, parameters = {} }), "extractor_consumed")
  c.screenshot("bench_after_extract", { settle = 2 })

  -- close: the weapon comes back with its new trait list, exactly once
  c.closeWindows()
  t.wait(20)
  local back = findItem("re_ref_sword")
  t.require(back ~= nil, "weapon_returned_on_close")
  local ids = {}
  for _, e in ipairs(back.parameters.reTraits or {}) do ids[#ids + 1] = e.id .. ":" .. e.source end
  t.eq(table.concat(ids, ","), "re_ref_power:inherent,re_ref_wisp:bound", "weapon_traits_after_bench")
  t.eq(player.hasCountOfItem("re_ref_sword"), 1, "exactly_one_weapon")
  t.eq(countCards("re_ref_wisp"), 1, "one_wisp_card_left")
  t.check(player.getProperty("reTraitBench") == nil, "bench_mirror_cleared")
  c.screenshot("bench_closed", { settle = 5 })
end
