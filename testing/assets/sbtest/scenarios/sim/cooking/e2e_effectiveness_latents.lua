--! tier: sim
--! tags: cooking, e2e
--! description: cookgen.cook effectiveness 0.75 / 0.90 / 1.00 with 0 / 1 / 2 slots from the recipe's planet, single-matchable-slot recipes reach 1.00 with one, recipe buffs scale by effectiveness and latents do not, at most 5 latent contributions (rest in dropped), one variety counts once however many of it are used
--! timeout: 600

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = { world = { type = "arena", size = {128, 64}, floor = 20 } }

local EPS = 1e-4

-- expected display value of each buff: recipe value x effectiveness (linear / chance modes;
-- step and tiered effects are on/off) + applied latents (summed; on/off effects take the max)
local function scaled(id)
  local def = cookgen.buffDef(id)
  return def == nil or def.mode == nil or def.mode == "L" or def.mode == "C"
end

local function checkBuffScaling(t, rec, res, label)
  local expected = {}
  for _, b in ipairs(rec.buffs) do
    expected[b.id] = (expected[b.id] or 0) + b.value * (scaled(b.id) and res.effectiveness or 1)
  end
  for _, l in ipairs(res.food.latents or {}) do
    if scaled(l.id) then expected[l.id] = (expected[l.id] or 0) + l.value
    else expected[l.id] = math.max(expected[l.id] or 0, l.value) end
  end
  local actual = CK.buffMap(res.food.buffs)
  for id, v in pairs(expected) do
    -- display values are rounded (buffs.md 13.6): whole numbers or one decimal; zeros are dropped
    t.near(actual[id] or 0, v, 0.51, label .. "_" .. id)
  end
end

function scenario.run(t)
  CK.gen(t)

  -- ------------------------------------------------------------ 0 / 1 / 2 matching slots
  local multiId, multiDef = CK.findRecipe(t, function(def) return CK.matchableCount(def) >= 2 end)
  t.require(multiId ~= nil, "a_recipe_with_two_matchable_slots_exists")
  local home = CK.world("forest", 5, 1)
  local rec = CK.roll(t, home, 11, multiId)
  t.log("multi-slot recipe:", multiId, "inputs", CK.json(multiDef.inputs))
  local expected = { [0] = 0.75, [1] = 0.90, [2] = 1.00 }
  for matching = 0, 2 do
    local res = CK.cook(t, rec, CK.ingredientsFor(t, rec, matching), 1)
    t.near(res.effectiveness, expected[matching], EPS, "effectiveness_with_" .. matching .. "_matching_slots")
    t.near(res.food.effectiveness or -1, expected[matching], EPS, "food_records_effectiveness_" .. matching)
    checkBuffScaling(t, rec, res, "buff_scaled_" .. matching .. "_matching")
  end
  if CK.matchableCount(multiDef) >= 3 then
    local res = CK.cook(t, rec, CK.ingredientsFor(t, rec, 3), 1)
    t.near(res.effectiveness, 1.0, EPS, "effectiveness_caps_at_1_with_three_matching")
  end

  -- untagged ingredients never match
  local untagged = CK.ingredientsFor(t, rec, 0)
  for _, it in ipairs(untagged) do it.parameters = nil end
  local resU = CK.cook(t, rec, untagged, 1)
  t.near(resU.effectiveness, 0.75, EPS, "untagged_ingredients_count_as_no_planet")
  t.eq(#(resU.food.latents or {}), 0, "untagged_ingredients_have_no_latents")

  -- ------------------------------------------------------------ single matchable slot rule
  local singleId = CK.findRecipe(t, function(def) return CK.matchableCount(def) == 1 end)
  if singleId then
    local srec = CK.roll(t, home, 12, singleId)
    t.near(CK.cook(t, srec, CK.ingredientsFor(t, srec, 0), 1).effectiveness, 0.75, EPS, "single_slot_recipe_unmatched_075")
    t.near(CK.cook(t, srec, CK.ingredientsFor(t, srec, 1), 1).effectiveness, 1.00, EPS, "single_slot_recipe_one_match_is_100")
  else
    t.log("no recipe with exactly one matchable slot: single-slot rule not exercised")
    t.check(false, "a_recipe_with_one_matchable_slot_exists")
  end

  -- ------------------------------------------------------------ latent cap and de-dup
  -- the recipe with the most matchable plant slots, every slot a different legendary/rare variety
  local bestId, bestN = nil, 0
  for _, id in ipairs(CK.sortedKeys(CK.recipes(t))) do
    local def = CK.recipes(t)[id]
    local n = 0
    for _, input in ipairs(type(def) == "table" and def.inputs or {}) do
      if CK.isMatchable(input) and input.type ~= "meat" and input.type ~= "fish" and #CK.cropsOfType(input.type) > 0 then n = n + 1 end
    end
    if n > bestN and CK.findRecipe(t, function(_, rid) return rid == id end) then bestId, bestN = id, n end
  end
  t.require(bestId ~= nil, "a_recipe_with_plant_slots_exists")
  local lrec = CK.roll(t, home, 13, bestId)
  local ldef = CK.recipes(t)[bestId]
  local ings = CK.ingredientsFor(t, lrec, 0)
  local contributions, k = 0, 0
  for i, input in ipairs(ldef.inputs) do
    if input.type and input.type ~= "meat" and input.type ~= "fish" then
      k = k + 1
      local crops = CK.cropsOfType(input.type)
      local crop = crops[(k - 1) % #crops + 1]
      local tag, vinfo = CK.findVariety(crop, "legendary", "volcanic", 6, 400, 1)
      if not tag then tag, vinfo = CK.findVariety(crop, "rare", "volcanic", 6, 400, 1) end
      if tag then
        ings[i] = CK.plantItem(tag, input.count or 1)
        contributions = contributions + #(vinfo.latents or {})
      end
    elseif input.type == "meat" or input.type == "fish" then
      local m = CK.ingredient(input.type, CK.world("ocean", 6, 50 + i), input.count or 1, i)
      ings[i] = m
      local ok, mi = pcall(cookgen.ingredient, m)
      if ok and mi then contributions = contributions + #(mi.latents or {}) end
    end
  end
  local lres = CK.cook(t, lrec, ings, 1)
  local applied, dropped = #(lres.food.latents or {}), #(lres.food.dropped or lres.dropped or {})
  t.log(string.format("latent test %s: %d contributions offered, %d applied, %d dropped", bestId, contributions, applied, dropped))
  t.check(applied <= 5, "at_most_5_latent_contributions", tostring(applied))
  if contributions > 5 then
    t.eq(applied, 5, "latents_fill_up_to_the_cap")
    t.eq(dropped, contributions - 5, "the_rest_are_listed_as_dropped")
  else
    t.log("only", contributions, "contributions available: the cap itself is not exercised (data limited)")
    t.eq(applied, contributions, "all_latents_applied_below_the_cap")
  end
  checkBuffScaling(t, lrec, lres, "latents_not_scaled_by_effectiveness")

  -- one variety counts once: the same rare variety in every plant slot of one type, and a stack of 3
  local tag, vinfo = nil, nil
  local dupType
  for _, input in ipairs(ldef.inputs) do
    if input.type and input.type ~= "meat" and input.type ~= "fish" then
      dupType = input.type
      tag, vinfo = CK.findVariety(CK.cropsOfType(input.type)[1], "rare", "jungle", 5, 400, 1)
      break
    end
  end
  if tag then
    local single = CK.ingredientsFor(t, lrec, 0)
    local dup = CK.ingredientsFor(t, lrec, 0)
    local placed = 0
    for i, input in ipairs(ldef.inputs) do
      if input.type == dupType then
        placed = placed + 1
        if placed == 1 then single[i] = CK.plantItem(tag, input.count or 1) end
        dup[i] = CK.plantItem(tag, math.max(3, input.count or 1))
      end
    end
    local r1 = CK.cook(t, lrec, single, 1)
    local r2 = CK.cook(t, lrec, dup, 1)
    t.eq(CK.json(CK.buffMap(r2.food.latents)), CK.json(CK.buffMap(r1.food.latents)), "same_variety_contributes_once")
    t.eq(#(r2.food.latents or {}), #(r1.food.latents or {}), "variety_latent_count_unchanged_by_repeats")
    t.log(placed, "slot(s) of", dupType, "filled with", vinfo.name or tag.crop)
  else
    t.check(false, "a_rare_variety_with_latents_exists", dupType)
  end

  -- cookgen.cook is deterministic
  t.eq(CK.json(CK.cook(t, lrec, ings, 1).food), CK.json(lres.food), "cook_is_deterministic")
end
