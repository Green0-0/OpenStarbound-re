-- Offline test of the kitchen pane logic (owner K1, doc/cooking-overhaul/kitchen.md).
-- Plain Lua 5.4, no engine: fake root/sb read the real assets (assets/cook, then the unpacked FU and vanilla
-- caches), the real cookgen rolls recipes, and /scripts/cook/kitchencore.lua runs against a fake inventory.
--   cd <repo> && lua5.4 testing/tools/cook_kitchen/t_kitchen.lua
-- Exit code 0 = all checks passed. (The in-engine version is sim/cooking/kitchen_core.lua.)

local REPO = (arg and arg[0] or ""):match("^(.*)/testing/tools/cook_kitchen/") or "."
local ROOTS = { REPO .. "/assets/cook", REPO .. "/assets/re", REPO .. "/../.cache/unpacked-fu",
  REPO .. "/../.cache/unpacked-vanilla" }

---------------------------------------------------------------------------------------------- JSON
local function decode(s)
  local i = 1
  local function skip()
    while true do
      local c = s:sub(i, i)
      if c == "" then return end
      if c:match("%s") then i = i + 1
      elseif s:sub(i, i + 1) == "//" then i = (s:find("\n", i, true) or #s) + 1
      elseif s:sub(i, i + 1) == "/*" then i = (select(2, s:find("*/", i + 2, true)) or #s) + 1
      else return end
    end
  end
  local value
  local function str()
    i = i + 1
    local out = {}
    while true do
      local c = s:sub(i, i)
      if c == '"' then i = i + 1; break end
      if c == "\\" then
        local n = s:sub(i + 1, i + 1)
        local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
        if n == "u" then
          local cp = tonumber(s:sub(i + 2, i + 5), 16); i = i + 6
          out[#out + 1] = utf8 and utf8.char(cp) or "?"
        else out[#out + 1] = map[n] or n; i = i + 2 end
      else out[#out + 1] = c; i = i + 1 end
    end
    return table.concat(out)
  end
  function value()
    skip()
    local c = s:sub(i, i)
    if c == "{" then
      i = i + 1; local t = {}
      skip()
      if s:sub(i, i) == "}" then i = i + 1; return t end
      while true do
        skip(); local k = str(); skip(); i = i + 1 -- ':'
        t[k] = value(); skip()
        local d = s:sub(i, i); i = i + 1
        if d == "}" then return t end
      end
    elseif c == "[" then
      i = i + 1; local t = {}
      skip()
      if s:sub(i, i) == "]" then i = i + 1; return t end
      while true do
        t[#t + 1] = value(); skip()
        local d = s:sub(i, i); i = i + 1
        if d == "]" then return t end
      end
    elseif c == '"' then return str()
    elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
    elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
    elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
    else
      local n = s:match("^-?[%d%.eE%+%-]+", i); i = i + #n
      return tonumber(n)
    end
  end
  return value()
end

local function readFile(path)
  local f = io.open(path, "rb"); if not f then return nil end
  local s = f:read("a"); f:close(); return s
end


local function deepcopy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = deepcopy(v) end
  return o
end

local cacheJ = {}
local function loadAsset(path)
  if cacheJ[path] ~= nil then return cacheJ[path] or nil end
  local v
  for _, r in ipairs(ROOTS) do
    local s = readFile(r .. path)
    if s then v = decode(s) break end
  end
  cacheJ[path] = v or false
  return v
end

root = {}
function root.assetJson(spec)
  local path, sel = spec:match("^([^:]+):?(.*)$")
  local v = loadAsset(path)
  if v == nil then error("no asset " .. path) end
  for key in sel:gmatch("[^%.]+") do v = v[tonumber(key) and tonumber(key) + 1 or key] end
  return deepcopy(v)
end
-- items: exist unless listed in MISSING_ITEMS (cookgen's own lookups are pcall-wrapped)
MISSING_ITEMS = {}
function root.itemConfig(d)
  local name = type(d) == "table" and d.name or d
  if MISSING_ITEMS[name] then error("no item " .. tostring(name)) end
  return { config = {}, directory = "/", parameters = {} }
end
-- assets: present when the file is in one of the roots, unless listed in MISSING_ASSETS
MISSING_ASSETS = {}
function root.assetOrigin(path)
  if MISSING_ASSETS[path] then return nil end
  for _, r in ipairs(ROOTS) do if readFile(r .. path) then return r end end
  return nil
end
sb = { logWarn = function(fmt, ...) io.stderr:write("[warn] " .. string.format(fmt, ...) .. "\n") end,
  logInfo = function() end, printJson = function(v) return tostring(v) end }
function jarray() return {} end
function jobject() return {} end
function require(path)
  for _, r in ipairs(ROOTS) do
    if readFile(r .. path) then return dofile(r .. path) end
  end
  error("no script " .. path)
end

require "/scripts/cook/kitchencore.lua"
local K = cookKitchen
local failures, checks = 0, 0
local function check(cond, name, msg)
  checks = checks + 1
  if not cond then failures = failures + 1 print("FAIL " .. name .. (msg and (": " .. tostring(msg)) or "")) end
end
check(type(cookgen) == "table", "cookgen_loaded", K.cookgenError)

-- inventory adapter over a list of stacks
local function inventory(stacks)
  local inv = { stacks = stacks, given = {} }
  function inv.items() local r = {} for _, s in ipairs(inv.stacks) do if s.count > 0 then r[#r + 1] = K.single(s, s.count) end end return r end
  function inv.count(d) local n = 0 for _, s in ipairs(inv.stacks) do if K.itemKey(s) == K.itemKey(d) then n = n + s.count end end return n end
  function inv.consume(d)
    local need = d.count
    if inv.count(d) < need then return false end
    for _, s in ipairs(inv.stacks) do
      if need > 0 and K.itemKey(s) == K.itemKey(d) then local t = math.min(s.count, need) s.count = s.count - t need = need - t end
    end
    return true
  end
  function inv.give(d) inv.given[#inv.given + 1] = d end
  return inv
end

local W = { id = "CelestialWorld:kt:1:2:3", type = "forest", biome = "forest", threat = 4, tier = 4, name = "Kitchen Test IV", celestial = true }
local OTHER = { id = "CelestialWorld:kt:9:9:9", type = "desert", biome = "desert", threat = 4, tier = 4, name = "Elsewhere", celestial = true }

local recipes = K.config().recipes
-- a kitchen recipe with >= 2 typed plant inputs and one specific item
local function firstRecipe(pred)
  local ids = {}
  for id in pairs(recipes) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do if pred(recipes[id]) then return id, recipes[id] end end
end
local jamId = firstRecipe(function(d)
  if d.generic or d.station ~= "kitchen" then return false end
  local typed, plant = 0, true
  for _, i in ipairs(d.inputs) do
    if i.type then typed = typed + 1 if i.type == "meat" or i.type == "fish" then plant = false end
    elseif type(i.item) ~= "string" then plant = false end
  end
  return typed >= 2 and plant and #d.inputs <= 4
end)
check(jamId ~= nil, "found_test_recipe")
print("test recipe:", jamId)
local cr = cookgen.rollRecipe(jamId, W, 7)
check(type(cr) == "table" and cr.uid, "rolled")

local function cropOf(t)
  local crops = root.assetJson("/cook/crops.config")
  crops = crops.crops or crops
  local names = {}
  for n, c in pairs(crops) do if type(c) == "table" and c.type == t then names[#names + 1] = n end end
  table.sort(names)
  return names[1]
end

local function stacksFor(def, world, n, extraUntagged)
  local stacks = {}
  for i, inp in ipairs(def.inputs) do
    if inp.type then
      local crop = cropOf(inp.type)
      local tag = cookgen.resolvePlant({ kind = "plant", crop = crop, world = world, seed = 100 + i })
      stacks[#stacks + 1] = { name = crop, count = (inp.count or 1) * n, parameters = { cook = tag } }
      if extraUntagged then stacks[#stacks + 1] = { name = crop, count = 50, parameters = {} } end
    else
      stacks[#stacks + 1] = { name = inp.item, count = (inp.count or 1) * n, parameters = {} }
    end
  end
  return stacks
end

local def = recipes[jamId]
local learned = { [cr.uid] = cr }
local entries = K.entries("kitchen", learned)
local entry
local generics = 0
for _, e in ipairs(entries) do
  if e.key == cr.uid then entry = e end
  if e.generic then generics = generics + 1 end
end
check(entry ~= nil, "learned_recipe_listed")
check(generics >= 1, "generic_recipes_listed_at_kitchen", generics)
check(#K.entries("fermenter", learned) >= 0, "fermenter_entries_ok")
for _, e in ipairs(K.entries("fermenter", learned)) do check(not e.generic or e.def.station == "fermenter", "no_kitchen_generics_at_fermenter") end

-- 1) home-planet ingredients (3 cooks' worth) plus a big untagged stack of the same crop
local inv = inventory(stacksFor(def, W, 3, true))
local pool = K.pool(inv)
local sel = K.autofill(entry, pool)
check(K.complete(entry, sel), "autofill_complete")
for i, s in ipairs(K.slots(def)) do
  if s.matchable and sel[i] and sel[i][1] then check(K.fromPlanet(sel[i][1], W.id), "autofill_prefers_recipe_planet_" .. i, sel[i][1].key) end
end
-- the untagged stacks are lower-priority extra candidates: they raise the max beyond the 3 home cooks
-- (only the specific items limit it here: 3 cooks' worth)
check(K.maxCount(entry, sel) == 3, "max_count_3_specifics_limit", K.maxCount(entry, sel))
local eff, why = K.effectiveness(entry, sel)
check(math.abs(eff - 1.0) < 1e-9, "effectiveness_100", tostring(eff) .. " " .. why)
local pv = K.preview(entry, sel, 2)
check(pv.food ~= nil and not pv.error, "preview_food", pv.error)
check(pv.food and math.abs(pv.effectiveness - 1.0) < 1e-9, "cookgen_effectiveness_matches", pv.effectiveness)
check(pv.output and pv.output.count == 2 * (def.outputCount or 1), "preview_output_count")

-- cook 5 -> clamped to 3; home items first, so the untagged stacks stay untouched
local ok, msg, out, cooked = K.cook(entry, sel, 5, inv)
check(ok, "cook_ok", msg)
check(cooked == 3, "cook_clamped_to_max", cooked)
check(out and out.name == "cook_food" and out.parameters.cookFood and out.parameters.cookFood.recipe == jamId, "gives_cook_food")
check(#inv.given == 1 and inv.given[1].count == 3 * (def.outputCount or 1), "gave_once")
for _, s in ipairs(inv.stacks) do
  if s.parameters.cook then check(s.count == 0, "tagged_used_up_" .. s.name, s.count)
  elseif s.count == 50 then check(true, "untagged_untouched")
  end
end
for _, s in ipairs(inv.stacks) do
  if next(s.parameters) == nil and s.count ~= 50 then check(s.count == 0, "specific_used_" .. s.name, s.count) end
end

-- 2) foreign ingredients -> base effectiveness
local inv2 = inventory(stacksFor(def, OTHER, 1))
local sel2 = K.autofill(entry, K.pool(inv2))
local eff2 = K.effectiveness(entry, sel2)
check(math.abs(eff2 - 0.75) < 1e-9, "effectiveness_75", eff2)
local pv2 = K.preview(entry, sel2, 1)
check(pv2.food and math.abs(pv2.effectiveness - 0.75) < 1e-9, "cookgen_effectiveness_75", pv2.effectiveness)

-- 3) inventory changes between preview and cook: nothing consumed, nothing given
local inv3 = inventory(stacksFor(def, W, 1))
local sel3 = K.autofill(entry, K.pool(inv3))
inv3.stacks[1].count = 0
local ok3, msg3 = K.cook(entry, sel3, 1, inv3)
check(not ok3, "cook_fails_after_inventory_change", msg3)
check(#inv3.given == 0, "nothing_given_on_failure")
for i = 2, #inv3.stacks do check(inv3.stacks[i].count > 0, "nothing_consumed_on_failure_" .. i) end

-- 4) consume failure mid-way rolls back
local inv4 = inventory(stacksFor(def, W, 1))
local sel4 = K.autofill(entry, K.pool(inv4))
local calls = 0
local realConsume = inv4.consume
inv4.consume = function(d) calls = calls + 1 if calls == 2 then return false end return realConsume(d) end
local ok4 = K.cook(entry, sel4, 1, inv4)
check(not ok4, "cook_fails_on_consume_error")
check(#inv4.given == 1 and inv4.given[1].name ~= "cook_food", "rollback_gives_back_first_ingredient")

-- 5) generic recipe gives the plain item
local gen
for _, e in ipairs(entries) do if e.generic then gen = e break end end
if gen then
  local inv5 = inventory(stacksFor(gen.def, W, 2))
  local sel5 = K.autofill(gen, K.pool(inv5))
  local ok5, m5, out5 = K.cook(gen, sel5, 2, inv5)
  check(ok5, "generic_cook_ok", m5)
  check(out5 and out5.name == K.genericOutput(gen.def) and out5.count == 2 * (gen.def.outputCount or 1), "generic_plain_output", out5 and out5.name)
end

-- 6) regression (sim kitchen_cook, 2026-12-07): outputs above the item's maxStack must be split, the
--    engine clamps a descriptor's count to maxStack (2 bottled water, maxStack 1, gave only 1)
local function totalGiven(inv, name)
  local n, maxSeen = 0, 0
  for _, d in ipairs(inv.given) do
    if d.name == name then n = n + d.count maxSeen = math.max(maxSeen, d.count) end
  end
  return n, maxSeen
end
if gen then
  local inv6 = inventory(stacksFor(gen.def, W, 3))
  inv6.maxStack = function() return 1 end
  local sel6 = K.autofill(gen, K.pool(inv6))
  local ok6, m6, out6 = K.cook(gen, sel6, 3, inv6)
  check(ok6, "maxstack_generic_cook_ok", m6)
  local n6, big6 = totalGiven(inv6, out6 and out6.name)
  check(n6 == 3 * (gen.def.outputCount or 1), "maxstack_generic_total", n6)
  check(big6 == 1, "maxstack_generic_split_into_single_stacks", big6)
end
local inv7 = inventory(stacksFor(def, W, 2))
inv7.maxStack = function(d) return d.name == "cook_food" and 1 or 1000 end
local ok7, m7 = K.cook(entry, K.autofill(entry, K.pool(inv7)), 2, inv7)
check(ok7, "maxstack_food_cook_ok", m7)
local n7, big7 = totalGiven(inv7, "cook_food")
check(n7 == 2 * (def.outputCount or 1) and big7 == 1, "maxstack_food_split", n7 .. "/" .. big7)
check(K.maxStack({ name = "x", parameters = { maxStack = 4 } }) == 4, "maxstack_from_parameters")

-- 8) several stacks per slot (orchestrator review): a typed slot needing 4 filled from different
--    varieties; majority rule for the planet match (more than half of the slot's items by count)
local function typedSlot(d, minCount)
  for i, inp in ipairs(d.inputs) do
    if inp.type and inp.type ~= "meat" and inp.type ~= "fish" and (inp.count or 1) >= minCount then return i, inp end
  end
end
local bigIdx, bigInp = typedSlot(def, 3)
if bigIdx then
  local need = bigInp.count
  local crop = cropOf(bigInp.type)
  local function mixed(homeN, otherN, seedBase)
    local stacks = {}
    for i, inp in ipairs(def.inputs) do
      if i == bigIdx then
        -- homeN items from the recipe's planet, the rest one per foreign variety
        if homeN > 0 then
          stacks[#stacks + 1] = { name = crop, count = homeN, parameters = { cook = cookgen.resolvePlant({ kind = "plant", crop = crop, world = W, seed = seedBase }) } }
        end
        for k = 1, otherN do
          local wk = { id = "CelestialWorld:kt:other:" .. k, type = "desert", biome = "desert", threat = 4, tier = 4, name = "Other " .. k, celestial = true }
          stacks[#stacks + 1] = { name = crop, count = 1, parameters = { cook = cookgen.resolvePlant({ kind = "plant", crop = crop, world = wk, seed = seedBase + k }) } }
        end
      elseif inp.type then
        local c = cropOf(inp.type)
        stacks[#stacks + 1] = { name = c, count = inp.count or 1, parameters = { cook = cookgen.resolvePlant({ kind = "plant", crop = c, world = W, seed = 500 + i }) } }
      else
        stacks[#stacks + 1] = { name = inp.item, count = inp.count or 1, parameters = {} }
      end
    end
    return inventory(stacks)
  end
  -- (a) 1 home + (need-1) foreign stacks: complete from several stacks, but not a planet slot
  local invA = mixed(1, need - 1, 900)
  local selA = K.autofill(entry, K.pool(invA))
  check(#selA[bigIdx] == need, "multi_stack_candidates", #selA[bigIdx])
  check(K.complete(entry, selA), "multi_stack_complete")
  check(K.maxCount(entry, selA) == 1, "multi_stack_max_1", K.maxCount(entry, selA))
  local partsA = K.alloc(entry, selA, 1)
  check(#partsA[bigIdx] == need and K.fromPlanet(partsA[bigIdx][1].entry, W.id), "alloc_planet_stack_first")
  local effA = K.effectiveness(entry, selA, 1)
  local pvA = K.preview(entry, selA, 1)
  check(pvA.food ~= nil, "multi_stack_preview", pvA.error)
  check(pvA.food and math.abs(pvA.effectiveness - effA) < 1e-9, "minority_planet_pane_agrees_with_cookgen", tostring(effA) .. " vs " .. tostring(pvA.effectiveness))
  local matchable = 0
  for _, s in ipairs(K.slots(def)) do if s.matchable then matchable = matchable + 1 end end
  if matchable >= 3 then
    check(math.abs(effA - 1.0) < 1e-9, "minority_slot_others_still_two", effA)
  else
    check(effA < 1.0 - 1e-9, "minority_planet_slot_not_counted", effA)
  end
  -- cook: every stack of the slot consumed exactly, nothing else
  local okA, mA = K.cook(entry, selA, 1, invA)
  check(okA, "multi_stack_cook_ok", mA)
  for _, st in ipairs(invA.stacks) do check(st.count == 0, "multi_stack_consumed_" .. st.name, st.count) end
  check(#invA.given == 1, "multi_stack_gave_food")

  -- (b) need-1 home + 1 foreign: majority from the planet -> the slot counts
  local invB = mixed(need - 1, 1, 950)
  local selB = K.autofill(entry, K.pool(invB))
  local effB = K.effectiveness(entry, selB, 1)
  local pvB = K.preview(entry, selB, 1)
  check(pvB.food and math.abs(pvB.effectiveness - effB) < 1e-9, "majority_planet_pane_agrees_with_cookgen", tostring(effB) .. " vs " .. tostring(pvB.effectiveness))
  check(effB > effA - 1e-9, "majority_counts_at_least_as_much", effA .. " -> " .. effB)
  check(math.abs(effB - 1.0) < 1e-9, "majority_planet_slot_counted", effB)

  -- (c) rollback with several stacks in one slot: second consume fails -> first given back
  local invC = mixed(1, need - 1, 990)
  local selC = K.autofill(entry, K.pool(invC))
  local callsC, realC = 0, invC.consume
  invC.consume = function(d) callsC = callsC + 1 if callsC == 2 then return false end return realC(d) end
  local okC = K.cook(entry, selC, 1, invC)
  check(not okC, "multi_stack_rollback_refused")
  local back = 0
  for _, g in ipairs(invC.given) do if g.name ~= "cook_food" then back = back + g.count end end
  check(back >= 1 and #invC.given >= 1, "multi_stack_rollback_gives_back", back)
  for _, g in ipairs(invC.given) do check(g.name ~= "cook_food", "multi_stack_rollback_no_food") end

  -- (d) pinned stack goes first; a blank slot stays empty
  local poolD = K.pool(mixed(1, need - 1, 990))
  local last
  for _, e in ipairs(poolD) do if e.desc.name == crop and not K.fromPlanet(e, W.id) then last = e.key end end
  local selD = K.autofill(entry, poolD, { [bigIdx] = last }, nil)
  check(selD[bigIdx][1].key == last, "pinned_stack_first")
  local selE = K.autofill(entry, poolD, nil, { [bigIdx] = true })
  check(#selE[bigIdx] == 0 and not K.complete(entry, selE), "blank_slot_stays_empty")
else
  print("no typed slot with count >= 3 in " .. jamId .. "; multi-stack cases skipped")
end

-- 9) regression (vanilla profile, 2026-12-07): FU-only outputs and FU dish sprites
--    (a) a generic recipe whose output item is missing is not listed (it would eat the inputs)
check(K.itemExists("sbtest_present") == true, "item_exists_default")
MISSING_ITEMS["sbtest_missing_item_y"] = true
check(K.itemExists("sbtest_missing_item_y") == false, "missing_item_detected")
local fakeRecipes = {
  okgen = { name = "Ok", station = "kitchen", generic = true, output = "sbtest_present", inputs = { { item = "milk", count = 1 } } },
  badgen = { name = "Bad", station = "kitchen", generic = true, output = "sbtest_missing_item_y", inputs = { { item = "milk", count = 1 } } },
}
local names = {}
for _, e in ipairs(K.entries("kitchen", {}, fakeRecipes)) do names[e.recipeId] = true end
check(names.okgen and not names.badgen, "generic_with_missing_output_not_listed")
--    (b) a cook whose output cannot be created consumes nothing
local badEntry = { key = "generic:badgen", recipeId = "badgen", def = fakeRecipes.badgen, generic = true, name = "Bad" }
local inv9 = inventory({ { name = "milk", count = 2, parameters = {} } })
local ok9, m9 = K.cook(badEntry, K.autofill(badEntry, K.pool(inv9)), 1, inv9)
check(not ok9 and inv9.stacks[1].count == 2 and #inv9.given == 0, "missing_output_refused_nothing_consumed", m9)
--    (c) a dish whose icon sprite is missing gets the vanilla fallback icon (directives kept)
local icon = def.icon
MISSING_ASSETS[icon] = true
local inv10 = inventory(stacksFor(def, W, 1))
local pv10 = K.preview(entry, K.autofill(entry, K.pool(inv10)), 1)
check(pv10.food and pv10.food.icon == K.FALLBACK_ICON, "missing_dish_icon_falls_back", pv10.food and pv10.food.icon)
check(K.assetExists(K.FALLBACK_ICON), "fallback_icon_exists_in_vanilla")
MISSING_ASSETS[icon] = nil
local pv11 = K.preview(entry, K.autofill(entry, K.pool(inventory(stacksFor(def, W, 1)))), 1)
check(pv11.food and pv11.food.icon == icon, "present_dish_icon_kept", pv11.food and pv11.food.icon)

print(string.format("%d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
