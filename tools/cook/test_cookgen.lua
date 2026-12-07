#!/usr/bin/env lua
-- Offline tests for /scripts/cook/cookgen.lua (no game needed).
-- Run from anywhere:  lua5.4 tools/cook/test_cookgen.lua [--sample doc/cooking-overhaul/cookgen.sample.txt]
-- Data: assets/cook/cook/<name>.config when present, else tools/cook/fixtures/<name>.config
-- (regenerate fixtures with tools/cook/fixtures/make_fixtures.py). Monster configs come from the unpacked
-- vanilla / FU caches next to the repo when present.

local scriptDir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local ASSETS = scriptDir .. "/../../assets/cook"

local sampleOut = nil
for i = 1, #arg do
  if arg[i] == "--sample" then sampleOut = arg[i + 1] end
end

local F = dofile(scriptDir .. "/fakeroot.lua")(scriptDir)
local encode = F.J.encode
local sources = F.sources
local extraRecipes = {}
F.extra["recipes.config"] = extraRecipes

-- Recipes used only by these tests.
extraRecipes.__t_single = { name = "Test Single", icon = "/x.png", station = "kitchen", category = "food",
  inputs = { { type = "fruit", count = 1 }, { item = "milk", count = 1 } }, fill = 20, flavours = { "fresh" },
  tierWindow = { 1, 7 }, preferredTier = 1, universal = true, blueprint = false }
extraRecipes.__t_triple = { name = "Test Triple", variantName = "{variety} Stew", icon = "/x.png", station = "kitchen",
  category = "food", inputs = { { type = "fruit", count = 1 }, { type = "starch", count = 2 }, { type = "meat", count = 1 } },
  fill = 30, outputCount = 2, flavours = { "hearty" }, tierWindow = { 1, 7 }, preferredTier = 1, blueprint = false }
extraRecipes.__t_many = { name = "Test Many", icon = "/x.png", station = "kitchen", category = "food",
  inputs = { { type = "fruit", count = 8 } }, fill = 30, flavours = { "fresh" }, tierWindow = { 1, 7 },
  preferredTier = 1, blueprint = false }

-- The test-only recipes must also be in the index key set (cookgen skips keys the index does not list).
do
  local idx = F.loadFile("/cook/cookindex.config")
  if type(idx) == "table" and type(idx.keys) == "table" then
    local keys = F.J.decode(F.J.encode(idx.keys))
    keys.recipes = keys.recipes or {}
    for id in pairs(extraRecipes) do keys.recipes[id] = true end
    F.extra["cookindex.config"] = { keys = keys }
    F.reset() -- loadFile caches: reload with the extras applied
  end
end

dofile(ASSETS .. "/scripts/cook/cookgen.lua")
local CG = cookgen

---------------------------------------------------------------------------------------------------
-- Tiny test framework

local passed, failed = 0, 0
local function check(cond, msg)
  if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. msg) end
end
local function spairs(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  local i = 0
  return function() i = i + 1; if keys[i] ~= nil then return keys[i], t[keys[i]] end end
end
local function section(name) print("== " .. name) end

local function world(id, ptype, tier, extra)
  local w = { id = "CelestialWorld:" .. id, type = ptype, biome = ptype, threat = tier, tier = tier,
              name = "Planet " .. id, celestial = true }
  for k, v in pairs(extra or {}) do w[k] = v end
  return w
end

local PLANET_TYPES = { "forest", "jungle", "desert", "snow", "volcanic", "ocean", "toxic", "savannah", "tundra",
  "magma", "arboreal", "garden", "midnight", "fungus", "slimeworld", "bloodstone", "chromatic", "alien",
  "protoworld", "irradiated" }

-- First crop of a type in the loaded data.
local cropsByType = {}
do
  local d = root.assetJson("/cook/crops.config")
  local src = type(d.crops) == "table" and d.crops or d
  local names = {}
  for k, v in pairs(src) do if type(v) == "table" and v.type then names[#names + 1] = k end end
  table.sort(names)
  for _, k in ipairs(names) do
    local t = src[k].type
    cropsByType[t] = cropsByType[t] or {}
    table.insert(cropsByType[t], k)
  end
end
local meatItem = "rawpoultry"

print("data sources:")
for _, n in ipairs({ "buffs.config", "themes.config", "crops.config", "meats.config", "recipes.config" }) do
  pcall(root.assetJson, "/cook/" .. n)
  print(string.format("  %-15s %s", n, sources[n] or "MISSING"))
end

local bt = root.assetJson("/cook/buffs.config").buffs

---------------------------------------------------------------------------------------------------
section("builder cost (keyed reads only)")
do
  local idxFile = F.loadFile("/cook/cookindex.config")
  if idxFile and sources["buffs.config"] == "assets" and sources["crops.config"] == "assets" then
    local fresh = CG.buildIndex(F.loadFile("/cook/buffs.config"), F.loadFile("/cook/crops.config"), nil,
      { wildcrops = F.loadFile("/cook/wildcrops.config") })
    -- names come from item files in the generator; compare everything else
    for _, c in pairs(fresh.crops) do c.name = nil end
    local stored = F.J.decode(F.J.encode(idxFile))
    for _, c in pairs(stored.crops or {}) do c.name = nil end
    -- key sets come from recipes/meats too (and the test adds its own recipes): gen_cookindex --check covers them
    fresh.keys, stored.keys = nil, nil
    check(encode(fresh) == encode(stored), "cookindex.config is up to date (else run tools/cook/gen_cookindex.lua)")
  else
    print("  (index or real data missing: cookgen uses its full-file fallback)")
  end
  CG.reset()
  F.calls = {}
  local w = world("cost:1", "jungle", 3)
  for i = 1, 20 do
    for crop, ids in spairs(CG.planetCrops(world("cost" .. i, "jungle", 3))) do
      for _, v in ipairs(ids) do CG.variety({ crop = crop, world = world("cost" .. i, "jungle", 3), variety = v }) end
    end
  end
  CG.meat({ kind = "meat", monster = "poptop", world = w })
  CG.resolvePlant({ kind = "plant", crop = "wheat", world = w, seed = 3 })
  CG.describeBuff("core_damage", 10)
  CG.ingredient({ name = "wheat", parameters = { cook = { kind = "plant", crop = "wheat", world = w, seed = 3 } } })
  local whole = {}
  for _, p in ipairs(F.calls) do
    if p:match("^/cook/") and not p:find(":", 1, true) then whole[#whole + 1] = p end
  end
  if idxFile then
    check(#whole == 0, "builder paths never load a whole data file (" .. table.concat(whole, ", ") .. ")")
  end
  print(string.format("  %d keyed asset reads for 20 planets of varieties + meat + describe", #F.calls))
  CG.reset()
end

---------------------------------------------------------------------------------------------------
section("hash / rng")
do
  check(CG.hash("a", 1) == CG.hash("a", 1.0), "hash treats 1 and 1.0 alike")
  check(CG.hash("a", 1) ~= CG.hash("a", 2), "hash differs for different input")
  local r1, r2 = CG.rng("x", 5), CG.rng("x", 5)
  local same = true
  for _ = 1, 100 do if r1:float() ~= r2:float() then same = false end end
  check(same, "rng sequences are reproducible")
  local r = CG.rng("dist")
  local sum, lo, hi = 0, 1, 0
  for _ = 1, 10000 do local f = r:float(); sum = sum + f; lo = math.min(lo, f); hi = math.max(hi, f) end
  check(math.abs(sum / 10000 - 0.5) < 0.02 and lo >= 0 and hi < 1, "rng float roughly uniform in [0,1)")
  -- Golden values: these must never change, or every tag in every save rerolls.
  print("  golden hash('cookgen',1) = " .. CG.hash("cookgen", 1))
end

---------------------------------------------------------------------------------------------------
section("worldInfo / planetCrops")
do
  local w = world("1:2:3:4", "forest", 3)
  local info = CG.worldInfo(w)
  check(info.hasPlants and info.tier == 3 and info.primaryTheme ~= nil, "forest world has plants, tier 3")
  check(not CG.worldInfo(world("1:2:3:5", "moon", 3)).hasPlants, "moon has no plants")
  check(not CG.worldInfo(world("1:2:3:6", "barren", 3)).hasPlants, "barren has no plants")
  check(not CG.worldInfo({ id = "ClientShipWorld:abc", type = "ship", tier = 1, celestial = false }).hasPlants,
    "ship has no plants")
  check(CG.worldInfo(world("1:2:3:7", "forest", 12)).tier == 7, "tier caps at 7")
  check(CG.worldInfo({ id = "CelestialWorld:x", type = "forest", threat = 4.6, celestial = true }).tier == 5,
    "tier from threat")
  check(next(CG.planetCrops(world("1:2:3:5", "moon", 3))) == nil, "no crops on moons")

  local okTypes, okCounts, planets = true, true, 0
  local rarity = { common = 0, uncommon = 0, rare = 0, legendary = 0 }
  local total = 0
  for i = 1, 400 do
    local wt = world("p" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], (i % 7) + 1)
    local pc = CG.planetCrops(wt)
    local types = {}
    for crop, ids in pairs(pc) do
      types[CG.cropDef(crop).type] = true
      if #ids < 1 or #ids > 3 then okCounts = false end
      for _, v in ipairs(ids) do
        local var = CG.variety({ kind = "plant", crop = crop, world = wt, variety = v })
        rarity[var.rarity] = rarity[var.rarity] + 1
        total = total + 1
      end
    end
    local n = 0
    for _ in pairs(types) do n = n + 1 end
    if n < 3 then okTypes = false end
    planets = planets + 1
  end
  check(okTypes, "every plant planet has >= 3 crop types")
  check(okCounts, "1-3 varieties per crop")
  print(string.format("  %d planets, %d varieties: common %.1f%% uncommon %.1f%% rare %.1f%% legendary %.1f%%",
    planets, total, 100 * rarity.common / total, 100 * rarity.uncommon / total, 100 * rarity.rare / total,
    100 * rarity.legendary / total))
  check(math.abs(rarity.common / total - 0.75) < 0.04, "about 75% common")
  check(rarity.legendary > 0, "some legendaries exist")
end

---------------------------------------------------------------------------------------------------
section("planet crop type coverage (500 planets)")
do
  local wild = F.loadFile("/cook/wildcrops.config")
  local placeable = wild and wild.crops or nil
  local cropsData = F.loadFile("/cook/crops.config")
  local cropsTbl = cropsData.crops or cropsData
  local allTypes = {}
  for _, t in ipairs({ "starch", "fruit", "vegetable", "legume", "spice", "sweetener", "brewing", "fungus" }) do
    allTypes[t] = false
  end
  for _, def in pairs(cropsTbl) do
    if type(def) == "table" and def.type then
      check(allTypes[def.type] ~= nil, "crop type " .. def.type .. " is one of the 8 plant types")
    end
  end
  if placeable then
    for crop in pairs(placeable) do
      local d = cropsTbl[crop]
      if d then allTypes[d.type] = true end
    end
  end
  local count, n, okPlace, okMin, cropsSum = {}, 0, true, true, 0
  for i = 1, 500 do
    local wt = world("cov" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], (i % 7) + 1)
    local seen, nt = {}, 0
    for crop in spairs(CG.planetCrops(wt)) do
      cropsSum = cropsSum + 1
      if placeable and not placeable[crop] then okPlace = false end
      local t = CG.cropDef(crop).type
      if not seen[t] then seen[t] = true; nt = nt + 1; count[t] = (count[t] or 0) + 1 end
    end
    if nt < 3 then okMin = false end
    n = n + 1
  end
  check(okPlace, "planetCrops lists only crops the wild spawner can place")
  check(okMin, "every planet has >= 3 placeable types")
  print(string.format("  %.1f crops per planet", cropsSum / n))
  print("  type        planets")
  for t, isPlaceable in spairs(allTypes) do
    local share = (count[t] or 0) / n
    print(string.format("  %-10s  %5.1f%%%s", t, 100 * share, isPlaceable == false and "  (no placeable crop)" or ""))
    if isPlaceable ~= false then check(share >= 0.4, "type " .. t .. " on >= 40% of planets") end
  end
end

---------------------------------------------------------------------------------------------------
section("planted seeds resolve to the common variety")
do
  local okCommon, okListed, made = true, true, 0
  for i = 1, 200 do
    local wt = world("pl" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], 3)
    local pc = CG.planetCrops(wt)
    for _, crop in ipairs({ "wheat", "carrot", "banana", "redapple", "shroom" }) do
      if CG.cropDef(crop) then
        local r = CG.resolvePlant({ kind = "plant", crop = crop, world = wt, seed = i, planted = true })
        local v = CG.variety(r)
        if v.rarity ~= "common" then okCommon = false end
        local listed = pc[crop] or {}
        local isListed = false
        for _, x in ipairs(listed) do if x == r.variety then isListed = true end end
        local anyCommon = false
        for _, x in ipairs(listed) do
          if CG.variety({ crop = crop, world = wt, variety = x }).rarity == "common" then anyCommon = true end
        end
        if anyCommon and not isListed then okListed = false end
        if not isListed then made = made + 1 end
        -- same crop, same planet, any seed -> same variety
        local r2 = CG.resolvePlant({ kind = "plant", crop = crop, world = wt, seed = i + 999, planted = true })
        if r2.variety ~= r.variety then okCommon = false end
      end
    end
  end
  check(okCommon, "planted=true always gives one common variety per crop and planet")
  check(okListed, "planted=true prefers the planet's listed common variety")
  print("  common varieties created for non-native crops: " .. made)
end

---------------------------------------------------------------------------------------------------
section("varieties")
do
  local budgets = { uncommon = 10, rare = 15, legendary = 20 }
  local okBudget, okRes, sig, leg, okName = true, true, 0, 0, true
  local seenNames = {}
  for i = 1, 300 do
    local wt = world("v" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], 2)
    for crop, ids in spairs(CG.planetCrops(wt)) do
      local names = {}
      for _, v in ipairs(ids) do
        local var = CG.variety({ kind = "plant", crop = crop, world = wt, variety = v })
        if names[var.name] then okName = false end
        names[var.name] = true
        seenNames[#seenNames + 1] = var.name
        if var.rarity == "common" then
          if #var.latents ~= 0 then okBudget = false end
        else
          local pts, flat = 0, false
          for _, l in ipairs(var.latents) do
            local b = bt[l.id]
            if l.signature then sig = sig + 1 end
            if b.mode == "S" or b.mode == "T" then flat = true end
            pts = pts + b.cost * l.value
          end
          if var.rarity == "legendary" then leg = leg + 1 end
          local bud = budgets[var.rarity]
          local okPts = (#var.latents >= 1) and (var.latents[1].signature or (flat and pts <= bud + 0.5)
            or (pts <= bud * 1.06 + 0.5 and pts >= bud * 0.45))
          if not okPts then
            okBudget = false
            print("  budget off: " .. var.name .. " " .. var.rarity .. " " .. encode(var.latents))
          end
        end
      end
      local r = CG.resolvePlant({ kind = "plant", crop = crop, world = wt, seed = 77 })
      if not r.variety then okRes = false end
      local found = false
      for _, v in ipairs(ids) do if v == r.variety then found = true end end
      if not found then okRes = false end
    end
  end
  check(okBudget, "latent budgets match rarity (10/15/20 pt, signatures flat)")
  do
    local core, total = 0, 0
    for i = 1, 400 do
      local wt = world("lc" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], 2)
      for crop, ids in spairs(CG.planetCrops(wt)) do
        for _, v in ipairs(ids) do
          for _, l in ipairs(CG.variety({ crop = crop, world = wt, variety = v }).latents) do
            if not l.signature then
              total = total + 1
              if l.id == "core_damage" or l.id == "core_defense" or l.id == "core_health" then core = core + 1 end
            end
          end
        end
      end
    end
    local mc, mt = 0, 0
    for i = 1, 600 do
      local m = CG.meat({ kind = "meat", monster = ({ "poptop", "fennix", "pteropod", "gleap" })[i % 4 + 1], world = world("lm" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], 2) })
      for _, l in ipairs(m.latents) do
        mt = mt + 1
        if l.id == "core_damage" or l.id == "core_defense" or l.id == "core_health" then mc = mc + 1 end
      end
    end
    print(string.format("  latent core share: plants %.1f%% of %d stats, meat %.1f%% of %d", 100 * core / total, total, 100 * mc / mt, mt))
    check(core / total > 0.45 and core / total < 0.65, "plant latent core share ~55%")
    check(mc / mt > 0.45 and mc / mt < 0.65, "meat latent core share ~55%")
  end
  check(okRes, "resolvePlant picks one of the planet's varieties")
  check(okName, "variety names are distinct per crop and planet")
  print(string.format("  legendaries %d, of which signature %d", leg, sig))
  print("  names: " .. table.concat({ seenNames[1], seenNames[2], seenNames[7], seenNames[13], seenNames[29] }, ", "))
  -- growth multipliers
  local g = {}
  for i = 1, 200 do
    local wt = world("g" .. i, "forest", 1)
    for crop, ids in spairs(CG.planetCrops(wt)) do
      for _, v in ipairs(ids) do
        local var = CG.variety({ crop = crop, world = wt, variety = v })
        g[var.rarity] = var.growthMult
      end
    end
  end
  check(g.common == 1 and g.uncommon == 1.25 and g.rare == 1.6 and (g.legendary == nil or g.legendary == 2.2),
    "growthMult per rarity")
end

---------------------------------------------------------------------------------------------------
section("meat")
do
  local w = world("m1", "volcanic", 4)
  local okBudget, okElite = true, true
  local monsters = { "poptop", "fennix", "pteropod", "smoglin", "gleap", "nutmidge", "quagmutt", "snaggler" }
  for i, m in ipairs(monsters) do
    for j = 1, 30 do
      local wt = world("m" .. j, PLANET_TYPES[(j % #PLANET_TYPES) + 1], 3)
      local r = CG.meat({ kind = "meat", monster = m, world = wt })
      local pts = 0
      for _, l in ipairs(r.latents) do pts = pts + bt[l.id].cost * l.value end
      if #r.latents ~= 1 or pts < 4.5 or pts > 10.5 then
        -- flat-cost buffs cost what they cost; skip those
        local b = r.latents[1] and bt[r.latents[1].id]
        if not (b and (b.mode == "S" or b.mode == "T")) then okBudget = false; print("  meat off: " .. encode(r.latents)) end
      end
      local e = CG.meat({ kind = "meat", monster = m, world = wt, elite = true })
      local ep = 0
      for _, l in ipairs(e.latents) do ep = ep + bt[l.id].cost * l.value end
      if #e.latents < 1 or #e.latents > 2 or ep > 16.5 or ep < 7 then
        local b = e.latents[1] and bt[e.latents[1].id]
        if not (b and (b.mode == "S" or b.mode == "T")) then okElite = false; print("  elite off: " .. encode(e.latents)) end
      end
    end
  end
  check(okBudget, "meat latent budget 5-10 pt, one stat")
  check(okElite, "elite meat 15 pt, 1-2 stats")
  local a = CG.meat({ kind = "meat", monster = "poptop", world = w })
  CG.reset()
  local b = CG.meat({ kind = "meat", monster = "poptop", world = w })
  check(encode(a.latents) == encode(b.latents), "meat is deterministic across cache resets")
  local tr = CG.monsterTraits("pteropod")
  local trs = {}
  for k in pairs(tr) do trs[#trs + 1] = k end
  table.sort(trs)
  print("  pteropod traits: " .. table.concat(trs, ","))
  print("  sample: " .. a.name .. " -> " .. encode(a.latents))
  local f = CG.meat({ kind = "fish", catch = "lava", world = w })
  print("  fish (lava): " .. f.name .. " -> " .. encode(f.latents))
  check(f.traits.aquatic and f.traits.element_fire, "fish traits from catch")
end

---------------------------------------------------------------------------------------------------
section("pickRecipe (R3 tier gates)")
do
  local rec = root.assetJson("/cook/recipes.config")
  rec = type(rec.recipes) == "table" and rec.recipes or rec
  check(CG.pickRecipe(world("moon1", "moon", 3), 1) == nil, "no recipes on moons")
  check(CG.pickRecipe({ id = "ship", type = "ship", celestial = false, tier = 1 }, 1) == nil, "no recipes on ships")
  local okWindow, okTest = true, true
  print("  tier  mean pT  universal  distinct  (2000 picks each)")
  for t = 1, 7 do
    local sumPT, uni, n, distinct, dset = 0, 0, 0, 0, {}
    for i = 1, 2000 do
      local wt = world("t" .. t .. "_" .. (i % 50), PLANET_TYPES[(i % #PLANET_TYPES) + 1], t)
      local id = CG.pickRecipe(wt, i)
      if id then
        local d = rec[id]
        local win = d.tierWindow or { 1, 7 }
        if t < win[1] or t > win[2] then okWindow = false end
        if id:sub(1, 4) == "__t_" then okTest = false end
        n = n + 1
        sumPT = sumPT + (d.preferredTier or 1)
        if d.universal then uni = uni + 1 end
        if not dset[id] then dset[id] = true; distinct = distinct + 1 end
      end
    end
    print(string.format("  T%d    %.2f     %4.1f%%      %d", t, n > 0 and sumPT / n or 0, n > 0 and 100 * uni / n or 0, distinct))
  end
  check(okWindow, "picked recipes always fit the tier window")
  check(okTest, "blueprint=false recipes never drop")
  local w = world("det", "forest", 4)
  check(CG.pickRecipe(w, 42) == CG.pickRecipe(w, 42), "pickRecipe deterministic")
end

---------------------------------------------------------------------------------------------------
section("rollRecipe budgets, caps, duplicates")
local recIds = {}
do
  local rec = root.assetJson("/cook/recipes.config")
  rec = type(rec.recipes) == "table" and rec.recipes or rec
  for k, v in pairs(rec) do if type(v) == "table" and v.inputs and k:sub(1, 4) ~= "__t_" then recIds[#recIds + 1] = k end end
  table.sort(recIds)
  local budget = root.assetJson("/cook/buffs.config").budget or {}
  local tiers = budget.tiers or { 100, 120, 140, 160, 180, 190, 200 }
  local refund = budget.tradeoffRefund or 0.75
  local okCap, okDup, okSig, okOver, okSlots = true, true, true, true, true
  local okCore, okEven, okTradeCore, okRandCount = true, true, true, true
  local CORE = { core_damage = true, core_defense = true, core_health = true }
  local coreAvg = {}
  local tradeoffSlots, randomSlots = 0, 0
  print("  tier  budget  mean pts(+)  mean -pts  buffs/food  core dmg/def/hp (mean)  mean s")
  for t = 1, 7 do
    local sumPos, sumNeg, sumN, n = 0, 0, 0, 0
    local coreSum = { core_damage = 0, core_defense = 0, core_health = 0 }
    local sc = CG.slotCounts(t)
    local shareSum = 0
    for i = 1, 300 do
      local id = recIds[(i * 7 + t) % #recIds + 1]
      local wt = world("r" .. t .. "_" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], t)
      local r = CG.rollRecipe(id, wt, i)
      local pos, neg, ids, sigs, fixed = 0, 0, {}, 0, 0
      for _, b in ipairs(r.buffs) do
        local d = bt[b.id]
        if ids[b.id] then okDup = false end
        ids[b.id] = true
        if d.signature then sigs = sigs + 1 end
        if b.fixed then fixed = fixed + 1 end
        if type(d.cap) == "number" and math.abs(b.value) > d.cap + 1e-9 then
          okCap = false
          print("  cap exceeded: " .. b.id .. " " .. b.value .. " > " .. d.cap)
        end
        if b.value > 0 then pos = pos + b.value * d.cost else neg = neg - b.value * d.cost end
        if b.tradeoff then tradeoffSlots = tradeoffSlots + 1 end
        if b.tradeoff and CORE[b.id] then okTradeCore = false end
      end
      randomSlots = randomSlots + sc.random
      if fixed > sc.core + sc.flavour then okSlots = false end
      -- core block: all three present, fixed, near-equal (+-5%, plus rounding) unless an FU effect shifted it
      local cv = {}
      for _, b in ipairs(r.buffs) do if CORE[b.id] then cv[b.id] = b end end
      local vals = {}
      for id in pairs(CORE) do
        if not cv[id] or not cv[id].fixed or cv[id].value <= 0 then okCore = false else vals[#vals + 1] = cv[id].value; coreSum[id] = coreSum[id] + cv[id].value end
      end
      for _, b in ipairs(r.buffs) do if b.value == 0 then okEven = false end end
      shareSum = shareSum + (r.coreShare or 0)
      local nonCoreFixed, randomN = 0, 0
      for _, b in ipairs(r.buffs) do
        if b.fixed and not CORE[b.id] then nonCoreFixed = nonCoreFixed + 1 end
        if not b.fixed and not b.tradeoff then randomN = randomN + 1 end
      end
      if randomN > sc.random then okRandCount = false end
      if sigs > 1 then okSig = false end
      local allowed = tiers[t] + refund * neg
      if pos > allowed + 3 then okOver = false; print("  over budget: " .. id .. " " .. pos .. " > " .. allowed) end
      sumPos, sumNeg, sumN, n = sumPos + pos, sumNeg + neg, sumN + #r.buffs, n + 1
    end
    coreAvg[t] = { coreSum.core_damage / n, coreSum.core_defense / n, coreSum.core_health / n, shareSum / n }
    print(string.format("  T%d    %3d     %6.1f       %5.1f      %.2f        %.1f / %.1f / %.1f      %.3f", t, tiers[t], sumPos / n, sumNeg / n,
      sumN / n, coreAvg[t][1], coreAvg[t][2], coreAvg[t][3], coreAvg[t][4]))
    check(sumPos / n >= tiers[t] * 0.9, "T" .. t .. " mean positive points near the budget")
  end
  check(okCap, "no buff exceeds its food cap")
  check(okDup, "no duplicate ids on one food")
  check(okSig, "at most one signature per food")
  check(okOver, "no food over budget (+refund)")
  check(okSlots, "fixed buff count = 3 core + flavour slots at most")
  check(okCore, "core block (damage, defense, health) present and fixed on every roll")
  check(okEven, "no zero-value buffs")
  check(okTradeCore, "trade-offs never target core stats")
  check(okRandCount, "random buffs within the tier's random slots")
  for _, t in ipairs({ 1, 4, 7 }) do
    local m = (coreAvg[t][1] + coreAvg[t][2] + coreAvg[t][3]) / 3
    -- core points = s x B plus small spill-overs; E[s] ~ 0.687
    check(m >= coreAvg[t][4] * tiers[t] / 3 - 0.5 and m <= (coreAvg[t][4] + 0.06) * tiers[t] / 3,
      "T" .. t .. " mean core value ~ mean(s) x B / 3")
    check(math.abs(coreAvg[t][4] - 0.687) < 0.04, "T" .. t .. " mean core share ~0.69")
  end
  local rate = tradeoffSlots / randomSlots
  print(string.format("  trade-off rate %.1f%% of random slots", 100 * rate))
  check(rate > 0.08 and rate < 0.3, "trade-off rate near 15%")

  local w = world("det2", "snow", 5)
  local a = encode(CG.rollRecipe(recIds[1], w, 9))
  CG.reset()
  local b = encode(CG.rollRecipe(recIds[1], w, 9))
  check(a == b, "rollRecipe deterministic across cache resets")
  check(a ~= encode(CG.rollRecipe(recIds[1], w, 10)), "different seed, different roll")
end

---------------------------------------------------------------------------------------------------
section("core share and split distribution")
do
  -- the sampler itself (100k draws) against the analytic truncated asymmetric Laplace (mode 0.8, decay 6 / 20)
  local r = CG.rng("coreShareTest")
  local xs = {}
  for i = 1, 100000 do xs[i] = CG.sampleCoreShare(r) end
  table.sort(xs)
  local function q(p) return xs[math.max(1, math.floor(p * #xs))] end
  local below = function(x) local n = 0; for _, v in ipairs(xs) do if v < x then n = n + 1 else break end end; return n / #xs end
  print("  sampler quantiles (analytic): 1% " .. string.format("%.3f (0.157)  5%% %.3f (0.363)  25%% %.3f (0.615)  50%% %.3f (0.729)  75%% %.3f (0.795)  95%% %.3f (0.873)  99%% %.3f (0.940)",
    q(0.01), q(0.05), q(0.25), q(0.5), q(0.75), q(0.95), q(0.99)))
  check(math.abs(q(0.5) - 0.729) < 0.01 and math.abs(q(0.05) - 0.363) < 0.02, "sampler matches the analytic quantiles")
  check(xs[1] >= 0 and xs[#xs] <= 1, "core share stays in [0, 1]")

  -- 2000 real rolls
  local shares, split, n = {}, { 0, 0, 0 }, 0
  local sq = { 0, 0, 0 }
  local ids = { "core_damage", "core_defense", "core_health" }
  for i = 1, 2000 do
    local t = (i % 7) + 1
    local wt = world("cs" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], t)
    local id = recIds[(i * 13) % #recIds + 1]
    local rr = CG.rollRecipe(id, wt, i)
    shares[#shares + 1] = rr.coreShare
    if not rr.coreShift then
      local v, tot = {}, 0
      for _, b in ipairs(rr.buffs) do
        for k, cid in ipairs(ids) do if b.id == cid then v[k] = b.value; tot = tot + b.value end end
      end
      if tot > 5 and v[1] and v[2] and v[3] then
        n = n + 1
        for k = 1, 3 do split[k] = split[k] + v[k] / tot; sq[k] = sq[k] + (v[k] / tot) ^ 2 end
      end
    end
  end
  table.sort(shares)
  local function sqv(p) return shares[math.max(1, math.floor(p * #shares))] end
  local lt3, lt1 = 0, 0
  for _, v in ipairs(shares) do if v < 0.3 then lt3 = lt3 + 1 end; if v < 0.1 then lt1 = lt1 + 1 end end
  print(string.format("  2000 rolls: s quantiles 5%% %.2f  25%% %.2f  50%% %.2f  75%% %.2f  95%% %.2f;  P(s<0.3) %.1f%%  P(s<0.1) %.2f%%",
    sqv(0.05), sqv(0.25), sqv(0.5), sqv(0.75), sqv(0.95), 100 * lt3 / #shares, 100 * lt1 / #shares))
  check(sqv(0.5) > 0.69 and sqv(0.5) < 0.77, "median core share ~0.73")
  check(lt3 / #shares < 0.05, "P(s < 0.3) < 5%")
  check(lt1 / #shares < 0.012, "P(s < 0.1) ~ 0.5%")
  local okMean, okSd = true, true
  local parts = {}
  for k = 1, 3 do
    local mean = split[k] / n
    local sd = math.sqrt(sq[k] / n - mean * mean)
    parts[#parts + 1] = string.format("%s %.3f (sd %.3f)", ids[k], mean, sd)
    if math.abs(mean - 1 / 3) > 0.012 then okMean = false end
    if math.abs(sd - 0.094) > 0.02 then okSd = false end
  end
  print("  core split over " .. n .. " unshifted rolls: " .. table.concat(parts, ", ") .. "  (Dirichlet(8): 0.333, sd 0.094)")
  check(okMean, "mean core split ~1/3 each")
  check(okSd, "core split spread ~ Dirichlet(8,8,8)")
end

---------------------------------------------------------------------------------------------------
section("match / cook effectiveness")
local function plantDesc(crop, wt, variety, count)
  return { name = crop, count = count or 1,
           parameters = { cook = { kind = "plant", crop = crop, world = wt, seed = 1, variety = variety or 1 } } }
end
do
  local A = world("eff:A", "forest", 4)
  local B = world("eff:B", "desert", 4)
  local fruit = cropsByType.fruit[1]
  local fruit2 = cropsByType.fruit[2] or fruit
  local starch = cropsByType.starch[1]
  local single = CG.rollRecipe("__t_single", A, 1)
  local triple = CG.rollRecipe("__t_triple", A, 1)
  local milk = { name = "milk", count = 5 }

  local res = CG.cook(single, { plantDesc(fruit, B), milk }, 1)
  check(res and res.effectiveness == 0.75, "single slot, no planet match -> 0.75")
  res = CG.cook(single, { plantDesc(fruit, A), milk }, 1)
  check(res and res.effectiveness == 1.0, "single slot, planet match -> 1.0")
  res = CG.cook(single, { { name = fruit, count = 1 }, milk }, 1)
  check(res and res.effectiveness == 0.75, "untagged fruit -> 0.75")
  local bad, m = CG.cook(single, { plantDesc(fruit, A) }, 1)
  check(bad == nil and m and not m.ok and #m.missing == 1, "missing milk is reported")

  local meatB = { name = meatItem, count = 3, parameters = { cook = { kind = "meat", monster = "poptop", world = B } } }
  local meatA = { name = meatItem, count = 3, parameters = { cook = { kind = "meat", monster = "poptop", world = A } } }
  res = CG.cook(triple, { plantDesc(fruit, B), plantDesc(starch, B, 1, 2), meatB }, 1)
  check(res and res.effectiveness == 0.75, "3 slots, 0 matches -> 0.75")
  res = CG.cook(triple, { plantDesc(fruit, A), plantDesc(starch, B, 1, 2), meatB }, 1)
  check(res and res.effectiveness == 0.9, "3 slots, 1 match -> 0.9")
  res = CG.cook(triple, { plantDesc(fruit, A), plantDesc(starch, B, 1, 2), meatA }, 1)
  check(res and res.effectiveness == 1.0, "3 slots, 2 matches (incl. meat) -> 1.0")
  check(res and res.count == 2, "outputCount x count")

  -- planet preference: both A and B fruit available, A must be chosen
  res = CG.cook(triple, { plantDesc(fruit, B, 1, 5), plantDesc(fruit, A, 1, 5), plantDesc(starch, A, 1, 4), meatB }, 2)
  check(res and res.effectiveness == 1.0, "matcher prefers planet stacks")
  local m2 = CG.match(triple, { plantDesc(fruit, A, 1, 5), plantDesc(starch, A, 1, 7), meatA }, 1)
  check(m2.maxCount == 3, "maxCount = most affordable crafts (got " .. tostring(m2.maxCount) .. ")")

  -- effectiveness scales recipe buffs only
  local r1 = CG.cook(single, { { name = fruit, count = 1 }, milk }, 1)
  local okScale = true
  for i, b in ipairs(single.buffs) do
    local d = bt[b.id]
    if (d.mode == "L" or d.mode == "C") and r1.food.buffs[i] and r1.food.buffs[i].id == b.id then
      if math.abs(r1.food.buffs[i].value - CG.round(b.value * 0.75)) > 1e-9 then okScale = false end
    end
  end
  check(okScale, "recipe buffs x effectiveness")
  -- name with variety
  res = CG.cook(triple, { plantDesc(fruit, A), plantDesc(starch, A, 1, 2), meatA }, 1)
  local v = CG.variety({ crop = fruit, world = A, variety = 1 })
  check(res.food.name == v.name .. " Stew", "variantName uses the variety name (" .. res.food.name .. ")")
  check(type(res.food.color) == "string" and res.food.color:match("^#%x%x%x%x%x%x$"), "food colour is #rrggbb")
  check(res.food.directives == CG.directives(triple.hueShift, triple.saturation), "food directives from recipe")
end

---------------------------------------------------------------------------------------------------
section("latents: de-dup and cap 5")
do
  -- collect fruit varieties with latents from many planets
  local found = {}
  for i = 1, 3000 do
    if #found >= 8 then break end
    local wt = world("lat" .. i, PLANET_TYPES[(i % #PLANET_TYPES) + 1], 3)
    for crop, ids in spairs(CG.planetCrops(wt)) do
      if CG.cropDef(crop).type == "fruit" then
        for _, vi in ipairs(ids) do
          local var = CG.variety({ crop = crop, world = wt, variety = vi })
          if #var.latents == 1 and #found < 8 then found[#found + 1] = { crop = crop, world = wt, variety = vi, var = var } end
        end
      end
    end
  end
  check(#found >= 7, "found latent fruit varieties for the test")
  local A = world("latA", "forest", 3)
  local many = CG.rollRecipe("__t_many", A, 1)
  -- same variety twice: counted once
  local f1 = found[1]
  local res = CG.cook(many, { plantDesc(f1.crop, f1.world, f1.variety, 4), plantDesc(f1.crop, f1.world, f1.variety, 4) }, 1)
  check(res and #res.latents == 1, "same variety in two stacks contributes once")
  -- 7 distinct varieties, 1 latent each (8 items): 5 kept, 2 dropped
  local ings = {}
  for i = 1, 7 do ings[i] = plantDesc(found[i].crop, found[i].world, found[i].variety, i == 1 and 2 or 1) end
  res = CG.cook(many, ings, 1)
  check(res and #res.latents == 5 and #res.dropped == 2, "latent contributions capped at 5, rest dropped")
  if res then
    -- slot order: first five stacks in ingredient order
    local okOrder = true
    for i = 1, 5 do if res.latents[i].id ~= found[i].var.latents[1].id then okOrder = false end end
    check(okOrder, "latents taken in ingredient order")
    -- same ids sum into the food's buffs; latents are not scaled by effectiveness
    local sum = {}
    for _, l in ipairs(res.latents) do sum[l.id] = (sum[l.id] or 0) + l.value end
    for _, b in ipairs(many.buffs) do
      -- effectiveness scales L/C buffs only; S/T (on/off, tier-sized) keep their value
      local d = bt[b.id]
      local scaled = d and (d.mode == "L" or d.mode == "C")
      sum[b.id] = (sum[b.id] or 0) + b.value * (scaled and res.effectiveness or 1)
    end
    local okSum = true
    for _, b in ipairs(res.food.buffs) do
      if math.abs(b.value - CG.round(sum[b.id])) > 1e-9 then okSum = false; print("  sum mismatch " .. b.id) end
    end
    check(okSum, "food buffs = recipe x eff + latents (merged ids)")
  end
end

---------------------------------------------------------------------------------------------------
section("describeBuff")
do
  local d1 = CG.describeBuff("core_damage", 12)
  local d2 = CG.describeBuff("core_damage", -10)
  print("  " .. d1 .. " | " .. d2 .. " | " .. CG.describeBuff("def_res_fire", 21.5) .. " | " .. CG.describeBuff("mob_doublejump", 1))
  check(d1:find("12", 1, true) and d1:sub(1, 1) == "+", "positive description")
  check(d2:sub(1, 1) == "-", "negative description flips the sign")
end

---------------------------------------------------------------------------------------------------
-- Sample output
local sample = {}
local function out(s) sample[#sample + 1] = s end
do
  local ptypes = { "forest", "snow", "volcanic", "jungle", "toxic", "midnight", "alien" }
  for t = 1, 7 do
    local wt = world("sample" .. t, ptypes[t], t)
    local info = CG.worldInfo(wt)
    out(string.format("T%d %s (themes: %s)", t, wt.type, table.concat(info.themes, ", ")))
    for s = 1, 3 do
      local id = CG.pickRecipe(wt, s)
      local r = id and CG.rollRecipe(id, wt, s)
      if r then
        local parts = {}
        for _, b in ipairs(r.buffs) do
          parts[#parts + 1] = CG.describeBuff(b.id, b.value) .. (b.fixed and " [fixed]" or (b.tradeoff and " [trade-off]" or ""))
        end
        out(string.format("  %-22s hue %4d  %s", r.name or id, r.hueShift, table.concat(parts, "; ")))
      end
    end
  end
  out("")
  out("Varieties on a T3 jungle planet:")
  local wt = world("sampleV", "jungle", 3)
  local crops = {}
  for crop in pairs(CG.planetCrops(wt)) do crops[#crops + 1] = crop end
  table.sort(crops)
  for _, crop in ipairs(crops) do
    for _, v in ipairs(CG.planetCrops(wt)[crop]) do
      local var = CG.variety({ crop = crop, world = wt, variety = v })
      local ls = {}
      for _, l in ipairs(var.latents) do ls[#ls + 1] = CG.describeBuff(l.id, l.value) end
      out(string.format("  %-24s %-10s %-9s %-28s %s", var.name, var.type or "?", var.rarity, var.directives, table.concat(ls, "; ")))
    end
  end
end
print("== sample")
for _, l in ipairs(sample) do print(l) end
if sampleOut then
  local f = assert(io.open(sampleOut, "w"))
  f:write(table.concat(sample, "\n") .. "\n")
  f:close()
end

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
