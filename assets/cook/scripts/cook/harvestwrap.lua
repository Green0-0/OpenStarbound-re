-- cook: wraps the ranch "dropMonsterHarvest" global of the current monster context (C4).
-- Produce rolled from the animal's harvestPool is spawned with world.spawnItem; meat/fish items in it get a
-- meat tag { kind, monster = <this monster's type>, world = <the world it lives on> }. Milk, eggs, wool and
-- everything without `cookMeat` stay generic (DESIGN: animal products are untagged).
-- Called directly by the farmable behaviour tree and by kheAA's harvest turret (world.callScriptedEntity).
-- Without world.cookWorld nothing is tagged (vanilla behaviour). Safe to require more than once.

require "/scripts/cook/tagdrop.lua"

if type(dropMonsterHarvest) == "function" and not cookHarvestWrapped then
  cookHarvestWrapped = dropMonsterHarvest
  function dropMonsterHarvest(...)
    local source = function()
      local ok, t = pcall(monster.type)
      return { monster = ok and t or nil }
    end
    return cookTag.withSource(source, cookHarvestWrapped, ...)
  end
end
