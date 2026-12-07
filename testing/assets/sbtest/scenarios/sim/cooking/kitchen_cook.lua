--! tier: sim
--! tags: cooking, item, ui
--! description: Kitchen pane logic (/scripts/cook/kitchencore.lua) on a real player inventory: learned + generic recipes listed per station, auto-fill prefers the recipe's planet, effectiveness 100%/75%, Cook consumes exactly the chosen variety (same-name untagged stacks untouched, even when they sit in other bags), gives cook_food with cookFood, clamps to what is affordable, refuses and consumes nothing after the inventory changed; a slot can draw from several stacks (majority planet rule); outputs above maxStack (bottled water) are given in single stacks
--! timeout: 1200
--! player: true
--! profiles: vanilla, fu

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  player = { species = "human" }
}

-- Gives in stacks of at most the item's maxStack: a descriptor's count above maxStack is clamped by the
-- engine (milk and cheese have maxStack 1, so one giveItem of 2 milk hands out 1).
local function give(d)
  cookKitchen.giveStacks(cookKitchen.playerInventory(), { name = d.name, count = d.count or 1, parameters = d.parameters or {} })
end

local function giveAll(list, n)
  for _, d in ipairs(list) do
    give({ name = d.name, count = (d.count or 1) * n, parameters = d.parameters or {} })
  end
end

-- Counts by item name and planet, read from the real inventory. The fixture descriptors cannot be used
-- for exact counts: item builders may rewrite parameters (e.g. the resolved crop tag), so the stacks in
-- the bags do not carry the fixture's parameters verbatim.
local function planetCount(K, inv, name, planetId)
  local n = 0
  for _, e in ipairs(K.pool(inv)) do
    if e.desc.name == name and e.ing and e.ing.planetId == planetId then n = n + e.count end
  end
  return n
end

local function poolCounts(K, inv)
  local m = {}
  for _, e in ipairs(K.pool(inv)) do m[e.key] = e.count end
  return m
end

function scenario.run(t)
  CK.gen(t)
  require "/scripts/cook/kitchencore.lua"
  local K = cookKitchen
  t.require(type(K) == "table" and K.playerInventory, "kitchencore_loads")
  t.require(type(player) == "table" and player.consumeItem, "player_api")

  local home = CK.world("forest", 4, 1)
  local other = CK.world("desert", 4, 2)
  -- a kitchen recipe with at least two planet-matchable inputs, cookable with the loaded items
  local id, def = CK.findRecipe(t, function(d) return not d.generic and (d.station or "kitchen") == "kitchen" and CK.matchableCount(d) >= 2 end)
  t.require(id ~= nil, "found_kitchen_recipe")
  local rec = CK.roll(t, home, 11, id)
  t.log("recipe", id, rec.uid)

  -- learned recipes: one kitchen, one fermenter (if any)
  local learned = { [rec.uid] = rec }
  local fid = CK.findRecipe(t, function(d) return (d.station or "kitchen") == "fermenter" end)
  local frec = fid and CK.roll(t, home, 12, fid)
  if frec then learned[frec.uid] = frec end
  player.setProperty("cookRecipes", learned)

  local entries = K.entries("kitchen", player.getProperty("cookRecipes", {}))
  local entry, generics = nil, 0
  for _, e in ipairs(entries) do
    if e.key == rec.uid then entry = e end
    if e.generic then generics = generics + 1 end
    t.check(e.def.station == nil or e.def.station == "kitchen", "kitchen_lists_only_kitchen_recipes", e.recipeId)
  end
  t.require(entry ~= nil, "learned_recipe_listed_at_kitchen")
  t.check(generics > 0, "generic_recipes_listed_at_kitchen", generics)
  if frec then
    local fe = K.entries("fermenter", learned)
    local found = false
    for _, e in ipairs(fe) do if e.key == frec.uid then found = true end end
    t.check(found, "fermenter_recipe_listed_at_fermenter")
  end

  -- inventory: 3 cooks of home-planet ingredients, 2 of foreign ones, plus untagged copies of each
  -- typed crop placed directly into every bag (exact matching must never take them)
  local homeIngs = CK.ingredientsFor(t, rec, 99)
  local foreignIngs = CK.ingredientsFor(t, rec, 0, other)
  local inv = K.playerInventory()
  local decoys = {}
  for _, d in ipairs(homeIngs) do
    if d.parameters and d.parameters.cook then
      for _, bag in ipairs(inv.bags) do
        local size = player.itemBagSize(bag) or 0
        if size > 0 and not player.item({ bag, size - 1 }) then
          player.setItem({ bag, size - 1 }, { name = d.name, count = 7, parameters = {} })
          -- record what actually landed: the count is clamped to maxStack (vanilla produce: 1, FU: more)
          local placed = player.item({ bag, size - 1 })
          if placed then decoys[#decoys + 1] = { bag = bag, slot = size - 1, name = d.name, count = placed.count } end
        end
      end
    end
  end
  giveAll(homeIngs, 3)
  giveAll(foreignIngs, 2)
  t.wait(2)
  t.log("decoy stacks placed", #decoys)

  local pool = K.pool(inv)
  local sel = K.autofill(entry, pool)
  t.require(K.complete(entry, sel), "autofill_fills_every_slot")
  for i, s in ipairs(K.slots(entry.def)) do
    if s.matchable then t.check(sel[i][1] and K.fromPlanet(sel[i][1], home.id), "autofill_prefers_recipe_planet_slot_" .. i, sel[i][1] and sel[i][1].key) end
  end
  -- several stacks per slot: foreign stacks and untagged decoys are extra candidates after the home ones
  local maxAll = K.maxCount(entry, sel, inv.count)
  t.gt(maxAll, 3, "max_includes_other_stacks")
  t.metric("kitchen_max_with_all_stacks", maxAll)
  local eff = K.effectiveness(entry, sel, 3)
  t.near(eff, 1.0, 1e-6, "home_ingredients_effectiveness_100")
  local pv = K.preview(entry, sel, 3)
  t.require(pv.food ~= nil, "preview_cooks", pv.error)
  t.near(pv.effectiveness, 1.0, 1e-6, "cookgen_agrees_100")

  -- foreign selection: 75%
  local keep = {}
  local foreignPool = {}
  for _, pe in ipairs(pool) do
    if not (pe.ing and pe.ing.planetId == home.id) then foreignPool[#foreignPool + 1] = pe end
  end
  local fsel = K.autofill(entry, foreignPool, keep)
  if K.complete(entry, fsel) then
    t.near(K.effectiveness(entry, fsel, 1), 0.75, 1e-6, "foreign_ingredients_effectiveness_75")
    local fpv = K.preview(entry, fsel, 1)
    t.check(fpv.food and math.abs(fpv.effectiveness - 0.75) < 1e-6, "cookgen_agrees_75", fpv.effectiveness)
  end

  -- cook 3: the home stacks come first and suffice, so foreign stacks and decoys stay untouched
  local before = {}
  for i, d in ipairs(foreignIngs) do before[i] = planetCount(K, inv, d.name, other.id) end
  t.check(before[1] ~= nil, "foreign_counts_read")
  local foodBefore = player.hasCountOfItem({ name = "cook_food" }, false)
  local ok, msg, out, cooked = K.cook(entry, sel, 3, inv)
  t.require(ok, "cook_succeeds", msg)
  t.eq(cooked, 3, "cooked_3")
  t.wait(2)
  for i, s in ipairs(K.slots(entry.def)) do
    if s.matchable then
      t.eq(planetCount(K, inv, sel[i][1].desc.name, home.id), 0, "home_variety_used_up_slot_" .. i)
    end
  end
  for i, d in ipairs(foreignIngs) do
    if d.parameters and d.parameters.cook then
      t.eq(planetCount(K, inv, d.name, other.id), before[i], "foreign_variety_untouched_" .. d.name)
      t.gt(before[i], 0, "foreign_variety_present_" .. d.name)
    end
  end
  for _, dc in ipairs(decoys) do
    local it = player.item({ dc.bag, dc.slot })
    t.check(it and it.name == dc.name and it.count == dc.count, "untagged_decoy_untouched_" .. dc.bag, it and (it.count .. " vs " .. dc.count))
  end
  t.check(K.assetExists(out.parameters.cookFood.icon), "given_food_icon_exists", out.parameters.cookFood.icon)
  local gained = player.hasCountOfItem({ name = "cook_food" }, false) - foodBefore
  t.eq(gained, 3 * (entry.def.outputCount or 1), "cook_food_given")
  t.check(out.parameters and out.parameters.cookFood and out.parameters.cookFood.recipe == id, "food_has_cookFood_block")
  t.check(out.parameters.cookFood.uid == rec.uid, "food_carries_recipe_uid")

  -- inventory changed after the preview: nothing consumed, nothing given
  giveAll(homeIngs, 1)
  t.wait(2)
  local sel2 = K.autofill(entry, K.pool(inv))
  t.require(K.complete(entry, sel2), "refilled")
  -- take every stack the pane could use for the first planet slot (their real descriptors)
  local firstSlot
  for i, s in ipairs(K.slots(entry.def)) do if s.matchable then firstSlot = i break end end
  t.require(#sel2[firstSlot] > 0, "first_slot_has_stacks")
  for _, pe in ipairs(sel2[firstSlot]) do
    local held = inv.count(pe.desc)
    if held > 0 then
      t.check(player.consumeItem(K.single(pe.desc, held), false, true) ~= nil, "test_removed_stack")
    end
    t.eq(inv.count(pe.desc), 0, "stack_gone")
  end
  local counts = poolCounts(K, inv)
  local food2 = player.hasCountOfItem({ name = "cook_food" }, false)
  local ok2, msg2 = K.cook(entry, sel2, 1, inv)
  t.check(not ok2, "cook_refused_after_inventory_change", msg2)
  local after = poolCounts(K, inv)
  local changed = {}
  for k, v in pairs(counts) do if after[k] ~= v then changed[#changed + 1] = k end end
  for k in pairs(after) do if counts[k] == nil then changed[#changed + 1] = k end end
  t.eq(#changed, 0, "nothing_consumed_on_refusal")
  t.eq(player.hasCountOfItem({ name = "cook_food" }, false), food2, "nothing_given_on_refusal")

  -- one slot filled from two varieties: (count - 1) from the recipe's planet + 1 foreign; both
  -- stacks consumed exactly, the slot counts as a planet slot (majority), cookgen agrees
  local big
  for i, s in ipairs(K.slots(entry.def)) do
    if s.type and s.type ~= "meat" and s.type ~= "fish" and s.count >= 2 then big = i break end
  end
  if big then
    local slot = K.slots(entry.def)[big]
    local crop = homeIngs[big].name
    local tagH = cookgen.resolvePlant({ kind = "plant", crop = crop, world = home, seed = 7001 })
    local tagF = cookgen.resolvePlant({ kind = "plant", crop = crop, world = other, seed = 7002 })
    give({ name = crop, count = slot.count - 1, parameters = { cook = tagH } })
    give({ name = crop, count = 1, parameters = { cook = tagF } })
    for i, d in ipairs(homeIngs) do
      if i ~= big then give({ name = d.name, count = d.count or 1, parameters = d.parameters or {} }) end
    end
    t.wait(2)
    local poolM = K.pool(inv)
    local selM = K.autofill(entry, poolM)
    local eH, eF
    for _, pe in ipairs(poolM) do
      local tg = pe.ing and pe.ing.tag
      if pe.desc.name == crop and tg and tg.seed == 7001 then eH = pe end
      if pe.desc.name == crop and tg and tg.seed == 7002 then eF = pe end
    end
    t.require(eH and eF, "two_variety_stacks_found")
    selM[big] = { eH, eF }
    t.require(K.complete(entry, selM), "two_stacks_fill_the_slot")
    local parts = K.alloc(entry, selM, 1, inv.count)
    t.eq(#parts[big], 2, "slot_uses_two_stacks")
    local effM = K.effectiveness(entry, selM, 1, inv.count)
    local pvM = K.preview(entry, selM, 1, inv.count)
    t.check(pvM.food and math.abs(pvM.effectiveness - effM) < 1e-6, "multi_stack_pane_agrees_with_cookgen", tostring(effM) .. " vs " .. tostring(pvM and pvM.effectiveness))
    local hB, fB = inv.count(eH.desc), inv.count(eF.desc)
    local okM, msgM = K.cook(entry, selM, 1, inv)
    t.require(okM, "multi_stack_cook_succeeds", msgM)
    t.wait(2)
    t.eq(hB - inv.count(eH.desc), slot.count - 1, "home_stack_consumed_exactly")
    t.eq(fB - inv.count(eF.desc), 1, "foreign_stack_consumed_exactly")
  else
    t.log("no typed slot with count >= 2 in", id, "- multi-stack case skipped")
  end

  -- a generic recipe gives its plain item
  local gen
  for _, e in ipairs(entries) do if e.generic then gen = e break end end
  for _, e in ipairs(entries) do
    if e.generic then t.check(K.itemExists(K.genericOutput(e.def)), "listed_generic_output_exists_" .. e.recipeId) end
  end
  if gen then
    for _, input in ipairs(gen.def.inputs) do
      local name = input.item and CK.inputItem(input) or nil
      if name then give({ name = name, count = (input.count or 1) * 2 })
      elseif input.type then
        local d = CK.ingredient(input.type, home, (input.count or 1) * 2, 1)
        if d then give(d) end
      end
    end
    t.wait(2)
    local gsel = K.autofill(gen, K.pool(inv))
    if K.complete(gen, gsel) then
      local outName = K.genericOutput(gen.def)
      local had = player.hasCountOfItem({ name = outName }, false)
      local okg, mg = K.cook(gen, gsel, 2, inv)
      t.check(okg, "generic_cook_succeeds", mg)
      t.wait(2)
      t.eq(player.hasCountOfItem({ name = outName }, false) - had, 2 * (gen.def.outputCount or 1), "generic_gives_plain_item_" .. outName)
    else
      t.log("generic recipe not fillable with the loaded items:", gen.recipeId)
    end
  end
end
