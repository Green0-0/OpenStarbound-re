-- cook: added to the "scripts" of the farmable behaviours (farmable, farmable2, farmablebaby) by C4.
-- Behaviour scripts are an unordered set, so this loads FU's farmable actions itself first (require is
-- de-duplicated per context through _SBLOADED) and then wraps dropMonsterHarvest (harvestwrap.lua).
require "/scripts/actions/monsters/farmable.lua"
require "/scripts/cook/harvestwrap.lua"
