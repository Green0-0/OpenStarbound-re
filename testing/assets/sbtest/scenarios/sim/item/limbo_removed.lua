--! tier: sim
--! tags: item, limbo, combat
--! description: Items removed by /items/re_limbo.config (shields, bows) cannot be created, spawned, given or rolled as treasure, without Lua errors
--! timeout: 900
--! player: true

-- doc/combat/limbo.md. Vanilla names: startershield / commonsmallshield (category shield),
-- bow / tungstenbow / npcbow (category bow), pollenpump (uniqueWeapon built by buildbow.lua).
scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  -- a removed starting item must not break player creation
  player = { species = "human", items = { "startershield", {name = "torch", count = 2} } }
}

local REMOVED = {"startershield", "commonsmallshield", "bow", "tungstenbow", "npcbow", "harpoongun", "pollenpump"}

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local area = {sp[1] - 15, sp[2] - 10, sp[1] + 15, sp[2] + 15}
  t.wait(5)

  local function drops()
    return #t.world.entities(area, {"itemDrop"})
  end

  for _, name in ipairs(REMOVED) do
    -- the database does not know the item any more...
    t.eq(root.itemConfig(name), nil, name .. "_itemConfig_is_nil")
    t.eq(root.itemFile(name), nil, name .. "_itemFile_is_nil")
    -- ...but its metadata stays queryable (npc scripts ask for tags of configured items)
    local okType, itemType = pcall(root.itemType, name)
    t.check(okType and itemType == "activeitem", name .. "_itemType_still_answers", tostring(itemType))
    local okTag = pcall(root.itemHasTag, name, "weapon")
    t.check(okTag, name .. "_itemHasTag_does_not_throw")

    -- creation yields nothing and does not throw
    local ok, created = pcall(root.createItem, name)
    t.check(ok, name .. "_createItem_no_error", tostring(created))
    t.check(ok and created == nil, name .. "_createItem_is_nil", tostring(created))
    local ok2, created2 = pcall(root.createItem, {name = name, count = 1, parameters = {level = 3}}, 3, 42)
    t.check(ok2 and created2 == nil, name .. "_createItem_descriptor_is_nil", tostring(created2))
  end

  -- world.spawnItem: no entity, no error
  local before = drops()
  for _, name in ipairs(REMOVED) do
    local ok, id = pcall(world.spawnItem, name, {sp[1] + 3, sp[2] + 3}, 1)
    t.check(ok and id == nil, name .. "_spawnItem_returns_nil", tostring(id))
  end
  t.wait(5)
  t.eq(drops(), before, "spawnItem_created_no_item_drops")

  -- player.giveItem / the sim host's playerGive / starting items: nothing arrives
  t.check(not player.hasItem("startershield"), "starting_shield_not_in_inventory")
  t.check(player.hasCountOfItem("torch") >= 2, "starting_torches_arrived", tostring(player.hasCountOfItem("torch")))
  for _, name in ipairs(REMOVED) do
    local ok, err = pcall(player.giveItem, name)
    t.check(ok, name .. "_giveItem_no_error", tostring(err))
    t.check(not t.world.playerGive(name), name .. "_playerGive_returns_false")
    t.check(not t.world.playerEquip("primary", name), name .. "_playerEquip_returns_false")
  end
  t.wait(5)
  for _, name in ipairs(REMOVED) do
    t.eq(player.hasCountOfItem(name), 0, name .. "_not_in_inventory")
  end
  t.eq(drops(), before, "giveItem_spilled_no_item_drops")

  -- treasure: a pool of removed items rolls empty; removed entries of a mixed pool are skipped
  for seed = 1, 8 do
    local ok, rolled = pcall(root.createTreasure, "sbtestLimboShieldOnly", 1, seed)
    t.check(ok and type(rolled) == "table" and #rolled == 0, "shield_only_pool_rolls_empty_seed_" .. seed,
      ok and ("items: " .. #rolled) or tostring(rolled))
  end
  local okMixed, mixed = pcall(root.createTreasure, "sbtestLimboMixed", 1, 7)
  t.require(okMixed, "mixed_pool_rolls", tostring(mixed))
  t.eq(#mixed, 1, "mixed_pool_rolls_only_the_live_item")
  t.eq(mixed[1] and mixed[1].name, "torch", "mixed_pool_item_is_torch")
  t.eq(mixed[1] and mixed[1].count, 3, "mixed_pool_torch_count")

  local okSpawn, spawned = pcall(world.spawnTreasure, {sp[1] + 3, sp[2] + 3}, "sbtestLimboShieldOnly", 1, 5)
  t.check(okSpawn and type(spawned) == "table" and #spawned == 0, "spawnTreasure_shield_only_spawns_nothing", tostring(spawned))
  t.wait(5)
  t.eq(drops(), before, "spawnTreasure_created_no_item_drops")

  -- recipes that make a removed item are not loaded, and no blueprint item exists for them
  for _, name in ipairs({"startershield", "bow", "tungstenbow"}) do
    t.eq(#root.recipesForItem(name), 0, name .. "_has_no_recipe")
    t.eq(root.itemConfig(name .. "-recipe"), nil, name .. "_has_no_blueprint_item")
  end

  -- control: live content is untouched
  t.check(root.itemConfig("ironshortsword") ~= nil, "control_shortsword_exists")
  t.check(#root.recipesForItem("ironshortsword") > 0, "control_shortsword_has_recipe")
  local okCtl, idCtl = pcall(world.spawnItem, "torch", {sp[1] + 3, sp[2] + 3}, 1)
  t.check(okCtl and idCtl ~= nil, "control_torch_spawns")
end
