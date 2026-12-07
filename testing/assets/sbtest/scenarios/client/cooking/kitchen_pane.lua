--! tier: client
--! tags: cooking, ui
--! description: Kitchen pane: a wooden cooking table placed in the arena, three learned recipes (two cookable) and planet-tagged ingredients; opens the pane with the real interact key (E), screenshots the list, a selected recipe with auto-filled slots and live preview, cooks with the Cook button, and a search with no hits
--! timeout: 2400
--! profiles: vanilla, fu

-- What the shots should show (doc/cooking-overhaul/kitchen.md):
--   kitchen_open      the kitchen window (not the vanilla crafting window): title "Kitchen", RECIPES list on the
--                     left with 3 learned recipes first (icon, name, planet "sbtest forest 1" / "sbtest desert 2",
--                     tier T4 / T7 at the right, a colour swatch) and the always-known generic ingredient recipes
--                     (Butter, Caramel, Cheese, ...) under them; rows without ingredients darkened. Right side:
--                     "Select a recipe". Search box at the bottom left.
--   kitchen_selected  first recipe selected: dish icon, name, "Tier 4 - sbtest forest 1", Fill; INGREDIENTS with
--                     one slot per input, every slot filled by auto-fill, a small gold planet marker on the
--                     planet-matchable slots, the variety name in its rarity colour and the stock count;
--                     PREVIEW: "N ingredients from sbtest forest 1", effectiveness 100% (green) at the right,
--                     buff lines (green / red), latents if the varieties have any; footer "Can cook 3", count 3
--                     after MAX, Cook enabled.
--   kitchen_cooked    status line "Cooked 3 x <dish>" in the footer; the row is now darkened (no more ingredients),
--                     slots show "none in inventory" / ghost type icons.
--   kitchen_search    "zzz" typed in the search box: empty list with "No recipe matches the search."
-- Clicks use pane coordinates converted with the interface scale (pane centred, 448x339 interface pixels):
-- if a click misses, the cook check below fails softly and the shots show where things went.

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena" }
}

local PANE_W, PANE_H = 448, 339

local function paneToScreen(px, py)
  local scale = (interface and interface.scale and interface.scale()) or 2
  local winW, winH = 1280 / scale, 720 / scale
  local x0, y0 = math.floor((winW - PANE_W) / 2), math.floor((winH - PANE_H) / 2)
  return { screen = { (x0 + px) * scale, (winH - (y0 + py)) * scale } }
end

local function give(list, n)
  for _, d in ipairs(list) do
    player.giveItem({ name = d.name, count = (d.count or 1) * n, parameters = d.parameters or {} })
  end
end

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  CK.gen(t)

  -- learned recipes: two from a T4 forest world, one from a T7 desert world
  local home = CK.world("forest", 4, 1)
  local far = CK.world("desert", 7, 2)
  local id1 = CK.findRecipe(t, function(d) return not d.generic and (d.station or "kitchen") == "kitchen" and CK.matchableCount(d) >= 2 and #d.inputs <= 6 end)
  local id2 = CK.findRecipe(t, function(d, id) return id ~= id1 and not d.generic and (d.station or "kitchen") == "kitchen" and CK.matchableCount(d) >= 1 end)
  t.require(id1 and id2, "found_recipes")
  local r1 = CK.roll(t, home, 5, id1)
  local r2 = CK.roll(t, home, 6, id2)
  local r3 = CK.roll(t, far, 7)
  player.setProperty("cookRecipes", { [r1.uid] = r1, [r2.uid] = r2, [r3.uid] = r3 })

  -- ingredients: recipe 1 three times from its planet, recipe 2 once from another planet
  give(CK.ingredientsFor(t, r1, 99), 3)
  give(CK.ingredientsFor(t, r2, 0, far), 1)
  t.wait(5)

  -- the station, right of the player (arena floor y = 500, player at x 120.5)
  local placed = t.world.placeObject("woodencookingtable", { 124, 500 }, 1)
  t.require(placed, "station_placed")
  local found = t.waitUntil(function()
    return #world.objectQuery({ 125, 501 }, 4, { name = "woodencookingtable" }) > 0
  end, 120, "station_visible_on_client")
  t.require(found, "station_on_client")

  -- open it the way a player does: aim at it, press E
  c.aimAt({ 125, 501 })
  t.wait(5)
  c.pressBind("PlayerInteract")
  t.wait(20)
  c.aimAt(nil)
  c.mouseMove({ screen = { 1270, 710 } })
  t.wait(5)
  local open = c.screenshot("kitchen_open")
  c.checkNotBlank(open, "kitchen_open_not_blank")

  -- select the first row (sorted: cookable first -> recipe 1), then MAX, then Cook
  c.click("left", paneToScreen(80, 272))
  t.wait(15)
  c.click("left", paneToScreen(345, 45))   -- MAX
  t.wait(5)
  c.mouseMove({ screen = { 1270, 710 } })
  t.wait(5)
  c.screenshot("kitchen_selected")

  local before = player.hasCountOfItem({ name = "cook_food" }, false)
  c.click("left", paneToScreen(386, 47))   -- Cook
  t.wait(20)
  local after = player.hasCountOfItem({ name = "cook_food" }, false)
  t.check(after > before, "cook_button_gives_cook_food", string.format("%d -> %d", before, after))
  t.log("cook_food", before, "->", after)
  c.mouseMove({ screen = { 1270, 710 } })
  t.wait(5)
  c.screenshot("kitchen_cooked")

  -- search with no hits
  c.click("left", paneToScreen(80, 47))
  t.wait(3)
  c.text("zzz")
  t.wait(10)
  c.screenshot("kitchen_search")

  c.pressBind("GuiClose")
  t.wait(5)
end
