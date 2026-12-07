-- cook: script for flesh objects whose smash drops are meat (heck bushes, heck lights, bloodbloom) (C4).
-- Their engine "smashDropOptions" are moved to "cookSmashDropOptions" by patches, and dropped here instead,
-- with meat tags { kind, monster = cookSource.monster, world }. Mirrors Object::destroy: one random option,
-- only when the object is smashed (health 0, or smashOnBreak). Without world.cookWorld the items drop untagged.

require "/scripts/cook/tagdrop.lua"

function die(smash)
  if not (smash or config.getParameter("smashOnBreak", false)) then return end
  local options = config.getParameter("cookSmashDropOptions")
  if type(options) ~= "table" or #options == 0 then return end
  local option = options[math.random(#options)]
  local source = cookTag.objectSource()
  local position = entity.position()
  for _, item in ipairs(option) do
    cookTag.spawnTagged(item, position, source)
  end
end
