--! tier: sim
--! tags: combat, item, reweapon, traits, cards
--! description: A held re_ref_sword keeps its uid and stored energy through a trait card and an extraction (traitcards.lua apply on the real item descriptor), and the weapon script picks the new trait list up
--! timeout: 1500
--! player: true

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 40 },
  player = { species = "human" }
}

require "/scripts/re/traitcards.lua"

local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

local function has(list, id)
  for _, v in ipairs(list or {}) do
    if v == id then return true end
  end
  return false
end

function scenario.run(t)
  t.require(t.world.playerEquip("primary", "re_ref_sword"), "weapon_equipped")
  t.wait(20)
  local s = weaponState(t, "re.refill", 50)
  t.near(s.energy, 50, 0.001, "energy_set")
  t.wait(90)                                  -- throttled persist (1 s)
  local item = player.primaryHandItem()
  t.require(item ~= nil and item.parameters ~= nil and item.parameters.reUid ~= nil, "descriptor_has_uid")
  t.near(item.parameters.reEnergy or -1, 50, 0.01, "energy_in_descriptor")
  local uid = item.parameters.reUid
  t.check(not has(s.traits, "re_ref_power"), "starts_without_the_trait")

  -- card on the real descriptor, exactly as the bench does it
  local r = reTraitCards.apply(item, { name = "re_traitcard", count = 1, parameters = { traitId = "re_ref_power" } })
  t.require(r.ok, "card_applied", r.reason)
  t.eq(r.weapon.parameters.reUid, uid, "uid_survives_card")
  t.near(r.weapon.parameters.reEnergy, 50, 0.01, "energy_survives_card")
  t.require(t.world.playerEquip("primary", r.weapon), "modified_weapon_equipped")
  t.wait(20)
  s = weaponState(t)
  t.eq(s.uid, uid, "weapon_script_same_uid")
  t.near(s.energy, 50, 0.01, "weapon_script_same_energy")
  t.check(has(s.traits, "re_ref_power"), "weapon_script_has_new_trait", sb.printJson(s.traits))

  -- extractor on the held descriptor
  item = player.primaryHandItem()
  local index
  for i, e in ipairs(item.parameters.reTraits) do
    if e.id == "re_ref_power" then index = i end
  end
  t.require(index ~= nil and item.parameters.reTraits[index].source == "bound", "trait_is_bound_in_item")
  r = reTraitCards.apply(item, { name = "re_traitextractor", count = 1, parameters = {} }, index)
  t.require(r.ok, "extracted", r.reason)
  t.check(r.returned[1].name == "re_traitcard" and r.returned[1].parameters.traitId == "re_ref_power", "card_returned")
  t.require(t.world.playerEquip("primary", r.weapon), "extracted_weapon_equipped")
  t.wait(20)
  s = weaponState(t)
  t.eq(s.uid, uid, "uid_survives_extraction")
  t.near(s.energy, 50, 0.01, "energy_survives_extraction")
  t.check(not has(s.traits, "re_ref_power"), "trait_gone_after_extraction", sb.printJson(s.traits))

  -- the returned card is a real, givable item
  player.giveItem(r.returned[1])
  t.wait(2)
  t.check(player.hasItem({ name = "re_traitcard", count = 1, parameters = { traitId = "re_ref_power" } }, true), "returned_card_in_inventory")
  t.check(not player.hasItem({ name = "re_traitcard", count = 1, parameters = { traitId = "re_ref_mark" } }, true), "other_cards_do_not_match")
end
