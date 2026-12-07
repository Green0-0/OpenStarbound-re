--! tier: sim
--! tags: cooking, e2e
--! description: Campfire standard food and raw crops are cookFood items with weakening (negative) buffs and no foodValue; eating one queues an entry whose negative buffs reach cookTotals and lower the stats
--! timeout: 2400
--! player: true

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 },
  player = { species = "human", mode = "casual" }
}

local CANDIDATES = { "cookedalienmeat", "cookedfish", "bakedpotato", "toast", "cookedribmeat", "boiledrice", "cookedbacon", "roastedcarrot" }

local function standardFood(name)
  local ok, cfg = pcall(root.itemConfig, name)
  if not ok or not cfg then return nil end
  local merged = cfg.config or {}
  return merged.cookFood, merged
end

function scenario.run(t)
  CK.gen(t)
  -- every campfire food that exists is converted
  local chosen, chosenFood
  local found = 0
  for _, name in ipairs(CANDIDATES) do
    local ok, cfg = pcall(root.itemConfig, name)
    if ok and cfg then
      found = found + 1
      local cf, merged = standardFood(name)
      t.check(type(cf) == "table", name .. "_has_static_cookFood")
      t.check(merged.foodValue == nil, name .. "_has_no_foodValue")
      if type(cf) == "table" then
        local negative = false
        for _, b in ipairs(cf.buffs or {}) do if b.value < 0 then negative = true end end
        t.check(negative, name .. "_weakens", CK.json(cf.buffs))
        if not chosen then chosen, chosenFood = name, cf end
      end
    end
  end
  t.require(found > 0 and chosen ~= nil, "a_campfire_food_exists")

  -- a raw crop is standard food too
  for _, ptype in ipairs(CK.PLANT_TYPES) do
    local crop = CK.cropsOfType(ptype)[1]
    if crop then
      local cf = standardFood(crop)
      t.check(type(cf) == "table", "raw_crop_" .. crop .. "_is_standard_food")
      if type(cf) == "table" then
        local negative = false
        for _, b in ipairs(cf.buffs or {}) do if b.value < 0 then negative = true end end
        t.check(negative, "raw_crop_" .. crop .. "_weakens")
        t.lt(cf.fill or 0, chosenFood.fill or 0, "raw_crop_fills_less_than_cooked")
      end
      break
    end
  end

  -- eat it for real
  CK.attachProbe(t)
  local statsOf = {}
  for _, b in ipairs(chosenFood.buffs) do
    for _, a in ipairs((CK.buffsConfig(t).buffs[b.id] or {}).apply or {}) do
      if a.kind == "stat" then statsOf[#statsOf + 1] = a.stat end
    end
  end
  local maxFood = CK.state(t).maxFood
  CK.setFood(t, maxFood * 0.5)          -- plain half gauge: baseline without hunger effects
  t.wait(40)
  local base = CK.state(t, statsOf)
  CK.eatItem(t, { name = chosen, count = 1 })
  t.eq(player.hasCountOfItem(chosen), 0, chosen .. "_was_eaten")
  t.wait(40)
  local st = CK.state(t, statsOf)
  local last = st.queue[#st.queue]
  t.require(last ~= nil and #(last.buffs or {}) > 0, "standard_food_queued_with_its_buffs", CK.json(st.queue))
  local totals = CK.totalsMap(st.totals)
  for _, b in ipairs(chosenFood.buffs) do
    if b.value < 0 then
      t.lt(totals[b.id] or 0, 0, "total_" .. b.id .. "_is_negative")
    end
  end
  -- stats go down (or up for "taken" style stats where negative values are written as such)
  local moved = 0
  for _, s in ipairs(statsOf) do
    if math.abs((st.stats[s] or 0) - (base.stats[s] or 0)) > 1e-4 then moved = moved + 1 end
  end
  t.gt(moved, 0, "standard_food_changes_stats")
  t.log("standard food", chosen, CK.json(chosenFood.buffs), "totals", CK.json(totals))
end
