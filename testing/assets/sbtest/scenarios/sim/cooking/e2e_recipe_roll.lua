--! tier: sim
--! tags: cooking, e2e
--! description: Recipe rolls in a world context: world.cookWorld() tag is well formed and stable, same tag + seed gives the same recipe (pickRecipe and rollRecipe), seeds vary the result, tier = planet tier capped at 7, tier windows respected, tier budget (buffs.config) and slot counts, caps, no duplicate ids, plantless worlds roll nothing
--! timeout: 1200
--! profiles: vanilla, fu

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "planet", planetType = "garden", size = "small", seed = 1234, noMonsters = true }
}

local PLANETS = { "garden", "forest", "desert", "snow", "volcanic", "ocean" }
local SEEDS = 12

local function points(t, rec)
  local defs = CK.buffsConfig(t).buffs
  local pos, neg = 0, 0
  for _, b in ipairs(rec.buffs) do
    local def = defs[b.id]
    local cost = def and tonumber(def.cost) or 0
    local p = math.abs(b.value) * cost
    if b.value < 0 then neg = neg + p else pos = pos + p end
  end
  return pos, neg
end

function scenario.run(t)
  CK.gen(t)
  local cfg = CK.buffsConfig(t)
  local recipes = CK.recipes(t)
  local budget = cfg.budget

  -- ------------------------------------------------------------ the world's own tag
  t.require(type(world.cookWorld) == "function", "world_cookWorld_binding_exists")
  local here = world.cookWorld()
  t.require(type(here) == "table", "cookWorld_returns_a_table")
  t.check(type(here.id) == "string" and here.id ~= "", "cookWorld_has_id", CK.json(here))
  t.check(type(here.type) == "string", "cookWorld_has_type", CK.json(here))
  t.check(type(here.tier) == "number", "cookWorld_has_tier", CK.json(here))
  if type(here.threat) == "number" and type(here.tier) == "number" then
    t.eq(here.tier, math.max(1, math.min(7, math.floor(here.threat + 0.5))), "cookWorld_tier_is_clamped_rounded_threat")
  end
  t.eq(CK.json(world.cookWorld()), CK.json(here), "cookWorld_is_stable_between_calls")
  t.wait(30)
  t.eq(CK.json(world.cookWorld()), CK.json(here), "cookWorld_is_stable_over_time")
  local info = cookgen.worldInfo(here)
  t.check(type(info) == "table" and info.hasPlants == true, "garden_world_has_plants", CK.json(info))
  local r1 = CK.roll(t, here, 42)
  local r2 = CK.roll(t, here, 42)
  t.eq(CK.json(r2), CK.json(r1), "real_world_roll_is_deterministic")
  t.eq(r1.world and r1.world.id, here.id, "recipe_carries_the_world_tag")
  t.log("this world's recipe 42:", r1.name or r1.recipe, CK.json(r1.buffs))

  -- ------------------------------------------------------------ determinism and budgets
  local rolls, distinct, failures = 0, {}, {}
  local function bad(name, msg)
    failures[name] = (failures[name] or 0) + 1
    if failures[name] <= 3 then t.check(false, name, msg) end
  end
  for _, ptype in ipairs(PLANETS) do
    for tier = 1, 7 do
      local w = CK.world(ptype, tier, 1)
      if cookgen.worldInfo(w).hasPlants then
        t.wait(1) -- spread rolls over ticks: each pick+roll is ~60k Lua instructions
      for seed = 1, SEEDS do
          local id = cookgen.pickRecipe(w, seed)
          if id == nil then bad("pick_recipe_returns_an_id", ptype .. " T" .. tier .. " seed " .. seed)
          else
            if cookgen.pickRecipe(w, seed) ~= id then bad("pick_recipe_deterministic", ptype .. " T" .. tier) end
            distinct[ptype .. tier] = distinct[ptype .. tier] or {}
            distinct[ptype .. tier][id] = true
            local def = recipes[id]
            if not def then bad("picked_recipe_exists", id)
            elseif type(def.tierWindow) == "table" and (tier < def.tierWindow[1] or tier > def.tierWindow[2]) then
              bad("picked_recipe_inside_tier_window", string.format("%s window %s at T%d", id, CK.json(def.tierWindow), tier))
            end
            local a = cookgen.rollRecipe(id, w, seed)
            local b = cookgen.rollRecipe(id, w, seed)
            rolls = rolls + 1
            if CK.json(a) ~= CK.json(b) then bad("roll_recipe_deterministic", id .. " " .. ptype .. " T" .. tier) end
            if a.tier ~= tier then bad("recipe_tier_is_planet_tier", string.format("%s: %s vs %d", id, tostring(a.tier), tier)) end
            if a.uid ~= string.format("%s/%s/%s", w.id, id, tostring(seed)) and a.uid ~= nil then
              -- uid format of DESIGN.md section 6: "<world id>/<recipe>/<seed>"
              bad("recipe_uid_format", tostring(a.uid))
            end
            -- buffs: unique ids, caps, counts, budget
            local seen, fixed, total = {}, 0, 0
            for _, buff in ipairs(a.buffs) do
              total = total + 1
              if seen[buff.id] then bad("no_duplicate_buff_ids", id .. ": " .. buff.id) end
              seen[buff.id] = true
              local bdef = cfg.buffs[buff.id]
              if not bdef then bad("buff_id_in_catalogue", buff.id)
              elseif buff.value > 0 and type(bdef.cap) == "number" and buff.value > bdef.cap + 1e-6 then
                bad("buff_within_food_cap", string.format("%s %s > %s", buff.id, buff.value, bdef.cap))
              end
              if buff.fixed then fixed = fixed + 1 end
              if buff.tradeoff and buff.value >= 0 then bad("tradeoffs_are_negative", buff.id) end
            end
            -- cookgen core block (buffs.md 13): 3 core + flavour fixed buffs, its own random slot counts
            local sc = cookgen.slotCounts and cookgen.slotCounts(tier)
            local fixedSlots = sc and (sc.core + sc.flavour) or budget.slots.fixed[tier]
            local randomSlots = sc and sc.random or budget.slots.random[tier]
            if fixed < 1 or fixed > fixedSlots then bad("fixed_buff_count_matches_tier", string.format("%s T%d: %d fixed, %d slots", id, tier, fixed, fixedSlots)) end
            -- a trade-off slot keeps its refund as a positive buff in the same slot (buffs.md 0.2): one extra per trade-off
            local tradeoffs = 0
            for _, buff in ipairs(a.buffs) do if buff.tradeoff then tradeoffs = tradeoffs + 1 end end
            -- plus at most one spill-over buff bought with points that food caps left unused (buffs.md 13.7)
            if total > fixedSlots + randomSlots + tradeoffs + 1 then bad("buff_count_within_slots", string.format("%s T%d: %d buffs", id, tier, total)) end
            local pos, neg = points(t, a)
            local B = budget.tiers[tier]
            local hi = B * 1.1 + neg * (budget.tradeoffRefund or 0.75) + 2
            if pos > hi then bad("recipe_points_within_budget", string.format("%s T%d: %.1f pt > %.1f", id, tier, pos, hi)) end
            if pos < B * 0.4 then bad("recipe_points_use_the_budget", string.format("%s T%d: %.1f pt < 40%% of %d", id, tier, pos, B)) end
          end
        end
      end
    end
  end
  t.gt(rolls, 0, "some_recipes_rolled")
  for name, n in pairs(failures) do t.log(name, "failed", n, "times") end
  t.metric("cook_rolls_checked", rolls)

  -- different seeds give different recipes: every planet/tier sees at least 2 ids in 12 seeds
  local narrow = 0
  for key, ids in pairs(distinct) do
    local n = 0
    for _ in pairs(ids) do n = n + 1 end
    if n < 2 then narrow = narrow + 1; t.log("only one recipe id for", key) end
  end
  t.eq(narrow, 0, "seeds_vary_the_picked_recipe")

  -- different planets with the same seed roll differently (planet is part of the key)
  local a = CK.roll(t, CK.world("forest", 4, 1), 7)
  local b = CK.roll(t, CK.world("forest", 4, 2), 7)
  t.check(CK.json(a.buffs) ~= CK.json(b.buffs) or a.recipe ~= b.recipe, "planet_id_changes_the_roll")

  -- ------------------------------------------------------------ tier cap and plantless worlds
  local high = CK.world("volcanic", 7, 3)
  high.threat, high.tier = 9, 7
  local hr = CK.roll(t, high, 5)
  t.eq(hr.tier, 7, "t7_plus_planets_give_t7_recipes")

  for _, moonType in ipairs({ "moon", "asteroids" }) do
    local moon = CK.world(moonType, 3, 1)
    local mi = cookgen.worldInfo(moon)
    t.check(mi and mi.hasPlants == false, moonType .. "_has_no_plants", CK.json(mi))
    local ok, id = pcall(cookgen.pickRecipe, moon, 1)
    t.check(not ok or id == nil, moonType .. "_rolls_no_recipe", tostring(id))
  end
end
