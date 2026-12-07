--! tier: sim
--! tags: combat, item, reweapon, traits, cards
--! description: Trait card / extractor rules through /scripts/re/traitcards.lua (the code path of the Trait Bench): add, full-replace, bound vs random vs inherent, legendary limit, duplicate and category refusal, extractor returns the card, uid / energy / ammo preserved, card items build
--! timeout: 600

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 }
}

require "/scripts/re/traitcards.lua"

local C = reTraitCards

local function card(id, n) return { name = "re_traitcard", count = n or 1, parameters = { traitId = id } } end
local RANDOM = { name = "re_traitcard_random", count = 2, parameters = {} }
local EXTRACTOR = { name = "re_traitextractor", count = 1, parameters = {} }

local function weapon(name, traits)
  return { name = name, count = 1, parameters = { reUid = "cards-test-uid", reEnergy = 37, reAmmo = 3, reTraits = traits } }
end

local function ids(w)
  local out = {}
  for _, e in ipairs(w.parameters.reTraits or {}) do out[#out + 1] = e.id .. ":" .. e.source end
  return table.concat(out, ",")
end

function scenario.run(t)
  -- ------------------------------------------------------------ items exist and build
  for _, name in ipairs({ "re_traitcard_random", "re_traitcard", "re_traitextractor" }) do
    local ok, cfg = pcall(root.itemConfig, name)
    t.require(ok and cfg ~= nil, "item_" .. name .. "_exists", tostring(cfg))
  end
  local built = root.itemConfig(card("re_ref_power"))
  t.eq(built.config.shortdescription, "Reference: Power Card", "named_card_name")
  t.eq(built.config.rarity, "Common", "named_card_rarity_common")
  t.eq(root.itemConfig(card("re_ref_wisp")).config.rarity, "Rare", "named_card_rarity_rare")
  t.check(built.parameters.traitId == "re_ref_power" and built.parameters.shortdescription == nil, "card_parameters_only_trait_id")
  t.check(root.itemConfig(card("re_ref_power")).config.description:find("Primary damage", 1, true) ~= nil, "named_card_description")
  local a, b = root.createItem(card("re_ref_power")), root.createItem(card("re_ref_mark"))
  t.check(a.name == "re_traitcard" and a.parameters.traitId == "re_ref_power" and b.parameters.traitId == "re_ref_mark", "cards_keep_distinct_parameters")
  t.eq(root.itemConfig("re_traitcard").config.shortdescription, "Blank Trait Card", "card_without_trait")

  t.check(C.isWeapon("re_ref_sword") and C.isWeapon("re_ref_gun") and not C.isWeapon("re_traitcard") and not C.isWeapon("perfectlygenericitem"), "is_weapon")
  t.eq(C.toolKind(RANDOM), "random", "kind_random")
  t.eq(C.toolKind(EXTRACTOR), "extractor", "kind_extractor")
  t.eq(C.toolKind(card("re_ref_power")), "named", "kind_named")

  -- ------------------------------------------------------------ add
  local sword = weapon("re_ref_sword", jarray())
  local r = C.apply(sword, card("re_ref_power", 3))
  t.require(r.ok, "add_ok", r.reason)
  t.eq(r.action, "add", "add_action")
  t.eq(ids(r.weapon), "re_ref_power:bound", "named_card_adds_bound_trait")
  t.eq(r.weapon.parameters.reUid, "cards-test-uid", "uid_preserved")
  t.eq(r.weapon.parameters.reEnergy, 37, "energy_preserved")
  t.eq(r.weapon.parameters.reAmmo, 3, "ammo_preserved")
  t.eq(r.tool.count, 2, "card_stack_decremented")
  t.check(C.apply(sword, card("re_ref_power", 1)).tool == nil, "last_card_consumed")
  t.eq(#(sword.parameters.reTraits), 0, "input_descriptor_not_mutated")
  -- the modified weapon is a valid item whose tooltip lists the trait
  local wcfg = root.itemConfig(r.weapon)
  t.check(wcfg.config.tooltipFields.trait1Label:find("Reference: Power", 1, true) ~= nil, "tooltip_lists_new_trait", wcfg.config.tooltipFields.trait1Label)
  t.eq(wcfg.config.tooltipFields.traitCountLabel, "1 / 4", "tooltip_trait_count")

  -- ------------------------------------------------------------ duplicate / unknown / not a weapon
  t.eq(C.plan(r.weapon, card("re_ref_power")).reason, "duplicate", "duplicate_refused")
  t.eq(C.plan(r.weapon, card("re_ref_power"), 1).reason, "duplicate", "duplicate_refused_on_own_row")
  t.check(not C.apply(r.weapon, card("re_ref_power")).ok, "duplicate_apply_changes_nothing")
  t.eq(C.plan(sword, card("re_no_such_trait")).reason, "unknownTrait", "unknown_trait_refused")
  t.eq(C.plan({ name = "perfectlygenericitem", count = 1, parameters = {} }, RANDOM).reason, "notWeapon", "non_weapon_refused")
  t.eq(C.plan(sword, { name = "perfectlygenericitem", count = 1, parameters = {} }).reason, "notTool", "non_card_refused")

  -- ------------------------------------------------------------ full / replace / sources
  local three = { { id = "re_ref_power", source = "inherent" }, { id = "re_ref_mark", source = "bound" }, { id = "re_ref_wisp", source = "random" } }
  local visible = {}          -- some 4th trait for a full weapon and one more to add: from the registry
  for _, def in ipairs(reTraits.list("melee")) do
    if def.rarity ~= "legendary" and not def.id:find("^re_ref_") then visible[#visible + 1] = def.id end
  end
  if #visible >= 2 then
    local fullList = { three[1], three[2], three[3], { id = visible[1], source = "bound" } }
    local full = weapon("re_ref_sword", fullList)
    local p = C.plan(full, card(visible[2]))
    t.eq(p.reason, "fullSelect", "full_weapon_needs_a_row")
    t.check(p.needsSelection == true, "full_weapon_asks_for_selection")
    t.eq(C.plan(full, card(visible[2]), 1).reason, "inherent", "inherent_cannot_be_replaced")
    p = C.plan(full, card(visible[2]), 2)
    t.check(p.ok and p.action == "replace" and p.destroysCard == true, "replacing_bound_warns_card_destroyed", p.message)
    p = C.plan(full, card(visible[2]), 3)
    t.check(p.ok and p.destroysCard == false, "replacing_random_no_card_warning")
    r = C.apply(full, card(visible[2]), 2)
    t.require(r.ok, "replace_ok", r.reason)
    t.eq(ids(r.weapon), "re_ref_power:inherent," .. visible[2] .. ":bound,re_ref_wisp:random," .. visible[1] .. ":bound", "replace_result")
    t.eq(#r.returned, 0, "replaced_card_not_returned")
    t.eq(C.plan(full, RANDOM).reason, "fullSelect", "random_card_on_full_weapon_needs_a_row")
    t.eq(C.plan(full, RANDOM, 1).reason, "inherent", "random_card_cannot_replace_inherent")
  else
    t.log("fewer than 2 non-reference melee traits registered: full-weapon checks skipped")
  end

  -- ------------------------------------------------------------ random card
  local base = weapon("re_ref_sword", { three[1] })
  local candidates = C.candidates("melee", base.parameters.reTraits)
  for _, id in ipairs(candidates) do
    local def = reTraits.get(id)
    t.check(not def.hidden and id ~= "re_ref_power", "candidate_valid_" .. id)
  end
  if #candidates > 0 then
    for _ = 1, 20 do
      r = C.apply(base, RANDOM)
      t.require(r.ok, "random_ok", r.reason)
      if not (r.added.source == "random" and #r.weapon.parameters.reTraits == 2) then t.fail("random result wrong") end
      local found = false
      for _, id in ipairs(candidates) do found = found or id == r.added.id end
      if not found then t.fail("random rolled a trait that is not a candidate: " .. tostring(r.added.id)) end
    end
    t.check(true, "random_card_rolls_only_valid_traits")
    t.eq(r.tool.count, 1, "random_card_consumed")
    r = C.apply(weapon("re_ref_sword", { { id = candidates[1], source = "random" } }), RANDOM, 1)
    t.check((not r.ok and r.reason == "noCandidates") or (r.ok and r.added.id ~= candidates[1] and r.index == 1), "random_replace_never_rerolls_the_same_trait")
    t.check(not C.apply(base, RANDOM, nil, { roll = "re_ref_mark" }).ok, "hidden_trait_cannot_be_forced_as_roll")
  else
    t.eq(C.plan(base, RANDOM).reason, "noCandidates", "random_card_without_candidates_refused")
  end

  -- ------------------------------------------------------------ category
  local gunOnly, meleeLegendary = nil, {}
  for _, def in ipairs(reTraits.list()) do
    local melee = false
    for _, c in ipairs(def.categories) do melee = melee or c == "melee" end
    if not melee and not gunOnly then gunOnly = def.id end
    if melee and def.rarity == "legendary" then meleeLegendary[#meleeLegendary + 1] = def.id end
  end
  if gunOnly then
    local p = C.plan(sword, card(gunOnly))
    t.eq(p.reason, "category", "wrong_category_refused")
    t.check(p.message:find("melee weapons", 1, true) ~= nil, "wrong_category_message_names_the_weapon_kind", p.message)
    t.check(not C.apply(sword, card(gunOnly)).ok, "wrong_category_apply_changes_nothing")
  else
    t.log("no trait excludes melee yet: category refusal not exercised")
  end

  -- ------------------------------------------------------------ legendary limit
  if #meleeLegendary >= 1 then
    local l1 = meleeLegendary[1]
    r = C.apply(weapon("re_ref_sword", { three[2] }), card(l1))
    t.require(r.ok, "first_legendary_ok", r.reason)
    local other = meleeLegendary[2]
    if other then
      local p = C.plan(r.weapon, card(other))
      t.eq(p.reason, "legendarySelect", "second_legendary_refused")
      t.eq(p.suggest, 2, "legendary_row_suggested")
      t.eq(C.plan(r.weapon, card(other), 1).reason, "legendarySelect", "legendary_cannot_replace_a_normal_trait")
      t.check(C.plan(r.weapon, card(other), 2).ok, "legendary_replaces_the_legendary")
    end
    for _ = 1, 30 do
      local rr = C.apply(r.weapon, RANDOM)
      if rr.ok and reTraits.get(rr.added.id).rarity == "legendary" then t.fail("random card rolled a second legendary") end
    end
    t.check(true, "random_card_never_adds_a_second_legendary")
  else
    t.log("no melee legendary registered yet: legendary limit not exercised")
  end

  -- ------------------------------------------------------------ extractor
  local mixed = weapon("re_ref_gun", three)
  t.eq(C.plan(mixed, EXTRACTOR).suggest, 2, "extractor_suggests_the_only_bound_trait")
  t.eq(C.plan(mixed, EXTRACTOR, 1).reason, "extractInherent", "extractor_refuses_inherent")
  t.eq(C.plan(mixed, EXTRACTOR, 3).reason, "extractRandom", "extractor_refuses_random")
  r = C.apply(mixed, EXTRACTOR, 2)
  t.require(r.ok, "extract_ok", r.reason)
  t.eq(ids(r.weapon), "re_ref_power:inherent,re_ref_wisp:random", "extract_removes_the_bound_trait")
  t.check(#r.returned == 1 and r.returned[1].name == "re_traitcard" and r.returned[1].parameters.traitId == "re_ref_mark" and r.returned[1].count == 1, "extract_returns_the_matching_card")
  t.eq(root.itemConfig(r.returned[1]).config.shortdescription, "Reference: Opening Mark Card", "returned_card_builds")
  t.check(r.tool == nil, "extractor_consumed")
  t.check(r.weapon.parameters.reUid == "cards-test-uid" and r.weapon.parameters.reEnergy == 37 and r.weapon.parameters.reAmmo == 3, "extract_preserves_uid_energy_ammo")
  t.eq(C.plan(weapon("re_ref_gun", { three[1], three[3] }), EXTRACTOR).reason, "extractNone", "extractor_without_bound_trait_refused")
  -- extracting the last trait leaves an explicit empty list and a buildable item
  r = C.apply(weapon("re_ref_staff", { three[2] }), EXTRACTOR, 1)
  t.check(r.ok and r.weapon.parameters.reTraits ~= nil and #r.weapon.parameters.reTraits == 0, "extract_last_trait")
  t.eq(root.itemConfig(r.weapon).config.tooltipFields.traitCountLabel, "0 / 4", "empty_weapon_builds")
  -- the card can go straight back on
  r = C.apply(r.weapon, r.returned[1])
  t.check(r.ok and ids(r.weapon) == "re_ref_mark:bound", "extracted_card_can_be_reapplied")
end
