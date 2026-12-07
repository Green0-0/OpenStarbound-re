--! tier: sim
--! tags: cooking, meat, monster
--! description: Meat dropped by a killed monster carries the cook meat tag (engine, E2) and the Lua helper /scripts/cook/tagdrop.lua tags meat/fish the same way (C4); FU heck bushes drop tagged meat when smashed
--! timeout: 1800

-- Expectations (doc/cooking-overhaul/DESIGN.md section 2, content.md C4):
--  * killing hens (drop pool huntingflying: 50% rawpoultry each) yields rawpoultry whose parameter
--    cook = { kind = "meat", monster = "hen", world = world.cookWorld() } (no elite flag);
--  * cookTag.meat / cookTag.fish tag alienmeat / rawfish and leave milk (no cookMeat) untagged;
--  * with FU loaded, smashing heckbush1 drops alienmeat/rawtentacle tagged monster "heckbush".

scenario = { world = { type = "arena", size = {256, 128}, floor = 40 } }

local function dropsIn(t, rect)
  local out = {}
  for _, id in ipairs(t.world.entities(rect, {"itemDrop"})) do
    local d = world.itemDropItem(id)
    if d then out[#out + 1] = d end
  end
  return out
end

local function sameWorld(a, b)
  return type(a) == "table" and type(b) == "table" and a.id == b.id and a.type == b.type and a.tier == b.tier
end

function scenario.run(t)
  t.require(type(world.cookWorld) == "function", "engine_has_cookWorld")
  local worldTag = world.cookWorld()
  t.require(type(worldTag) == "table", "cookWorld_returns_tag")

  local meatCfg = root.itemConfig("rawpoultry")
  t.require(meatCfg and meatCfg.config.cookMeat == "meat", "rawpoultry_has_cookMeat")
  t.eq(root.itemConfig("rawfish").config.cookMeat, "fish", "rawfish_is_fish")
  t.check(root.itemConfig("milk").config.cookMeat == nil, "milk_stays_generic")

  -- 1. Engine monster drop tagging.
  local sp = t.world.spawnPoint()
  local monsterType = t.param("monster", "hen")
  local ids = {}
  for i = 1, t.param("count", 16) do
    local id = t.world.spawnMonster(monsterType, {sp[1] - 40 + i * 5, sp[2] + 2}, {level = 1, aggressive = false})
    if id then ids[#ids + 1] = id end
  end
  t.require(#ids > 0, "monsters_spawned")
  t.wait(20)
  for _, id in ipairs(ids) do
    if t.world.exists(id) then t.world.kill(id) end
  end
  t.waitSeconds(2)

  local rect = {sp[1] - 80, sp[2] - 30, sp[1] + 80, sp[2] + 60}
  local meat, tagged, bad = 0, 0, {}
  for _, d in ipairs(dropsIn(t, rect)) do
    if root.itemConfig(d.name).config.cookMeat then
      meat = meat + 1
      local tag = d.parameters and d.parameters.cook
      if type(tag) == "table" and tag.kind == "meat" and tag.monster == monsterType and sameWorld(tag.world, worldTag) then
        tagged = tagged + 1
      else
        bad[#bad + 1] = d.name .. "=" .. sb.printJson(tag or "untagged")
      end
    end
  end
  t.metric("monster_meat_drops", meat)
  t.gt(meat, 0, "monster_dropped_meat")
  t.check(#bad == 0 and tagged == meat, "monster_meat_tagged", table.concat(bad, "; "))

  -- 2. Lua helper.
  require "/scripts/cook/tagdrop.lua"
  local m = cookTag.meat("alienmeat", "poptop")
  t.check(m.parameters.cook and m.parameters.cook.kind == "meat" and m.parameters.cook.monster == "poptop"
    and sameWorld(m.parameters.cook.world, worldTag), "helper_meat_tag", sb.printJson(m))
  local f = cookTag.fish({name = "rawfish", count = 3}, "water", nil, "fishingeel")
  t.check(f.count == 3 and f.parameters.cook and f.parameters.cook.kind == "fish" and f.parameters.cook.catch == "water",
    "helper_fish_tag", sb.printJson(f))
  local milk = cookTag.meat("milk", "mooshi")
  t.check(milk.parameters.cook == nil, "helper_leaves_milk_untagged")
  local pre = cookTag.meat({name = "alienmeat", parameters = {cook = {kind = "meat", monster = "x"}}}, "poptop")
  t.eq(pre.parameters.cook.monster, "x", "helper_keeps_existing_tag")

  local spawnPos = {sp[1] + 60, sp[2] + 2}
  local dropId = cookTag.spawnTagged("alienmeat", spawnPos, {monster = "poptop"}, 2)
  t.require(dropId ~= nil, "spawnTagged_spawned")
  local d = world.itemDropItem(dropId)
  -- vanilla alienmeat has maxStack 1 (FU: 99), so the drop is clamped to the item's max stack.
  local maxStack = root.itemConfig("alienmeat").config.maxStack or 1000
  t.check(d and d.count == math.min(2, maxStack) and d.parameters.cook and d.parameters.cook.monster == "poptop", "spawnTagged_tags",
    sb.printJson(d))

  -- 3. FU heck bush smash (skipped without FU).
  if pcall(root.itemConfig, "heckbush1") and root.itemConfig("heckbush1") then
    local pos = {math.floor(sp[1]) + 20, math.floor(t.world.floor())}
    if t.world.placeObject("heckbush1", pos, 1) then
      t.wait(5)
      local objs = t.world.entitiesNear(pos, 3, {"object"})
      t.require(#objs > 0, "heckbush_placed")
      world.breakObject(objs[1], true)
      t.waitSeconds(1)
      local got, ok = 0, 0
      for _, dd in ipairs(dropsIn(t, {pos[1] - 6, pos[2] - 3, pos[1] + 6, pos[2] + 8})) do
        if dd.name == "alienmeat" or dd.name == "rawtentacle" then
          got = got + 1
          local tag = dd.parameters and dd.parameters.cook
          if tag and tag.monster == "heckbush" and tag.kind == "meat" then ok = ok + 1 end
        end
      end
      -- heckbush1 has one smash option: rawtentacle + alienmeat + fleshstrand, so both meats must drop.
      t.eq(got, 2, "heckbush_dropped_both_meats")
      t.metric("heckbush_meat", got)
      t.check(ok == got, "heckbush_meat_tagged", string.format("%d of %d tagged", ok, got))
    else
      t.log("heckbush1 could not be placed; smash part skipped")
    end
  else
    t.log("no FU heckbush1; smash part skipped")
  end
end
