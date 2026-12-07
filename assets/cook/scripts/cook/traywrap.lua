-- cook: plant tags through FU's container growers (owner: C3). Appended (last) to the "scripts" of
--   fu_growingtray, irongrowingtray, isn_hydroponicstray  (/objects/isn_unifiedgrowingtray.lua)
--   communitygarden                                      (/objects/colonysystem2/addons/communitygarden/communitygarden.lua)
-- Both scripts keep the planted seed in storage.currentseed and push every harvested item through the global
-- fu_sendOrStoreItems(slot, item, avoidSlots). They already copy the seed's parameters onto re-output seeds of the
-- same name; this wrapper adds the seed's plant tag to produce whose `cookCrop` matches (wheat from a tagged
-- wheatseed), and slows growth by the variety's growthMult (rarer varieties fruit more slowly, buffs.md 12.1)
-- by scaling the stage durations the grower reads in readSeedData().
-- Untagged seeds, or no cookgen: exact FU behaviour.

require "/scripts/cook/planttag.lua"

local function seedTag()
  local seed = storage and storage.currentseed
  return cookPlant.tagOf(seed)
end

if type(fu_sendOrStoreItems) == "function" and not cookTrayWrappedSend then
  cookTrayWrappedSend = fu_sendOrStoreItems
  function fu_sendOrStoreItems(slot, item, ...)
    local tag = seedTag()
    if tag and type(item) == "table" then item = cookPlant.tagItem(item, tag) end
    return cookTrayWrappedSend(slot, item, ...)
  end
end

if type(readSeedData) == "function" and not cookTrayWrappedRead then
  cookTrayWrappedRead = readSeedData
  function readSeedData(...)
    local ok = cookTrayWrappedRead(...)
    if ok and type(storage.stage) == "table" then
      local tag = seedTag()
      if tag then
        local resolved = cookPlant.resolve(tag)
        -- write the resolved variety back so the produce and returned seeds carry it
        if resolved ~= tag and type(storage.currentseed.parameters) == "table" then
          storage.currentseed.parameters.cook = resolved
        end
        local mult = cookPlant.growthMult(resolved)
        if mult ~= 1 then
          -- storage.stage may alias the seed's own parameters.stages table: scale a copy.
          storage.stage = cookPlant.scaleStages(cookPlant.copy(storage.stage), mult)
        end
      end
    end
    return ok
  end
end
