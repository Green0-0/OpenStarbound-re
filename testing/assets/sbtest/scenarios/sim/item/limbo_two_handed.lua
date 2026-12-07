--! tier: sim
--! tags: item, limbo, combat
--! description: Legacy one-handed weapons are forced two-handed by /items/re_limbo.config and occupy both hands; flashlights and tools stay one-handed, torches are untouched
--! timeout: 900
--! player: true

-- doc/combat/limbo.md. All of these have "twoHanded" : false in their vanilla item file.
scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  player = { species = "human" }
}

-- name -> builder kind, for the log only
local ONE_HANDED_WEAPONS = {
  "ironshortsword",      -- fixed melee, buildunrandweapon.lua
  "ironrevolver",        -- fixed pistol
  "commonshortsword",    -- randomly generated melee, buildweapon.lua
  "commonpistol",        -- randomly generated gun
  "commonmachinepistol",
  "commondagger",
  "commonaxe",
  "boomerang",
  "chakram",
  "ropewhip",
  "brassknuckles",       -- fist weapons are designed for dual wielding; the spec still says two-handed
  "rarewand"
}

-- Not weapons: the rules must leave their config alone. (A torch is an object item; the engine
-- makes object, material and liquid items two-handed unless their config says otherwise, in
-- vanilla too, so "untouched" for a torch means: no twoHanded key was injected.)
local STAY_ONE_HANDED = {"torch", "flashlight", "greenflashlight", "grapplinghook", "wateringcan", "parasol"}

function scenario.run(t)
  t.wait(5)

  for _, name in ipairs(ONE_HANDED_WEAPONS) do
    local file = root.itemFile(name)
    t.require(file ~= nil, name .. "_exists")
    -- informational: a mod may have patched the file; the vanilla files all say false
    if root.assetJson(file).twoHanded ~= false then t.log(name .. ": asset file is not one-handed in this profile") end
    -- config built by the item database (after the build script ran)
    local ic = root.itemConfig({name = name, count = 1, parameters = {}}, 2, 1234)
    t.require(ic ~= nil, name .. "_itemConfig")
    t.eq(ic.config.twoHanded, true, name .. "_built_config_two_handed")
    t.check(ic.parameters.twoHanded == nil or ic.parameters.twoHanded == true, name .. "_parameters_do_not_say_one_handed")
  end

  -- an explicit per-instance override must not win either
  local forced = root.createItem({name = "ironshortsword", count = 1, parameters = {twoHanded = false}})
  t.require(forced ~= nil, "shortsword_with_override_created")
  t.eq(forced.parameters.twoHanded, true, "instance_parameter_twoHanded_false_is_overridden")

  for _, name in ipairs(STAY_ONE_HANDED) do
    local ic = root.itemConfig(name)
    t.require(ic ~= nil, name .. "_itemConfig")
    t.check(ic.config.twoHanded ~= true, name .. "_stays_one_handed", tostring(ic.config.twoHanded))
  end

  -- an already two-handed weapon is unchanged
  t.eq(root.itemConfig("commonbroadsword").config.twoHanded, true, "broadsword_still_two_handed")

  t.eq(root.itemConfig("torch").config.twoHanded, nil, "torch_config_has_no_injected_twoHanded")

  -- hands: two one-handed non-weapons are held together
  t.require(t.world.playerEquip("primary", "greenflashlight"), "greenflashlight_equipped_primary")
  t.require(t.world.playerEquip("alt", "flashlight"), "flashlight_equipped_alt")
  t.wait(10)
  local info = t.world.playerInfo()
  t.eq(info.primaryItem, "greenflashlight", "one_handed_item_in_primary_hand")
  t.eq(info.altItem, "flashlight", "one_handed_item_in_alt_hand_next_to_it")

  -- a legacy one-handed weapon in the primary hand takes both hands
  for _, name in ipairs({"ironshortsword", "ironrevolver", "commondagger"}) do
    t.require(t.world.playerEquip("primary", name), name .. "_equipped_primary")
    t.wait(10)
    info = t.world.playerInfo()
    t.eq(info.primaryItem, name, name .. "_in_primary_hand")
    t.eq(info.altItem, nil, name .. "_leaves_no_alt_hand_item")
    t.eq(world.entityHandItem(info.id, "primary"), name, name .. "_entityHandItem_primary")
    t.eq(world.entityHandItem(info.id, "alt"), nil, name .. "_entityHandItem_alt_empty")
  end

  -- and it still works as a weapon: swing the shortsword, fire the revolver (no Lua errors,
  -- which the host would report through engineLog)
  t.require(t.world.playerEquip("primary", "ironrevolver"), "revolver_reequipped")
  t.wait(10)
  local sp = t.world.spawnPoint()
  local energy0 = t.world.playerInfo().energy
  t.world.playerControl({primary = true, aim = {sp[1] + 10, sp[2] + 1}}, 60)
  t.wait(60)
  t.gt(energy0 - t.world.playerInfo().energy, 0, "two_handed_revolver_fires_and_uses_energy")
  t.wait(10)
  t.eq(t.world.playerInfo().primaryItem, "ironrevolver", "revolver_still_held_after_firing")

  -- PlayerInventory::cleanup drops the action bar's alt link while a two-handed item is the
  -- primary (vanilla behaviour), so after a one-handed primary returns the alt hand is usable
  -- again but has to be linked again.
  t.require(t.world.playerEquip("primary", "redflashlight"), "one_handed_primary_reequipped")
  t.wait(10)
  info = t.world.playerInfo()
  t.eq(info.primaryItem, "redflashlight", "one_handed_primary_back_in_hand")
  t.log("alt hand after two-handed primary: " .. tostring(info.altItem))
  t.require(t.world.playerEquip("alt", "mininglantern"), "alt_relinked")
  t.wait(10)
  info = t.world.playerInfo()
  t.eq(info.primaryItem, "redflashlight", "primary_kept_when_alt_linked")
  t.eq(info.altItem, "mininglantern", "alt_hand_usable_again_with_one_handed_primary")
end
