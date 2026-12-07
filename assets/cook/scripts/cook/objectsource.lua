-- cook: appended to the "scripts" of objects that produce meat/fish from Lua (C4): lobster trap, pest trap,
-- elder altar, autopsy (embalming) table. In init it wraps this object's world.spawnItem / container puts so
-- every produced item with `cookMeat` gets a tag from the object's `cookSource` config:
--   "cookSource" : { "monster" : "lobster", "catch" : "@liquid" }   (catch only for fish; "@liquid" = liquid
--   at the object). The world is the world the object stands on.
-- Without world.cookWorld nothing is tagged (vanilla behaviour). Must be the last script of the object.

require "/scripts/cook/tagdrop.lua"

local cookObjPrevInit = init

function init(...)
  cookTag.wrapWorld(cookTag.objectSource)
  if cookObjPrevInit then return cookObjPrevInit(...) end
end
