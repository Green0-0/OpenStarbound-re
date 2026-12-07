-- cook: appended to every fishing monster (/monsters/fishing/**/*.monstertype, baseParameters.scripts) by C4.
-- A landed fish sets its drop pool (landedState.lua: monster.setDropPool(landedTreasurePool)); the engine would
-- tag rawfish from that pool only with the monster type. Here the landed pool is rolled in Lua instead, and fish
-- items get the full fish tag { kind, catch = <liquid it was hooked in>, monster, world } (DESIGN section 2).
-- Without world.cookWorld the engine drop is left alone (vanilla behaviour).
-- The file name must not end in "State.lua": fishingMonster.lua scans its scripts for "(%a+State)%.lua".

require "/scripts/cook/tagdrop.lua"

local cookFishPrevInit = init
local cookFishPrevDie = die

function init()
  if cookFishPrevInit then cookFishPrevInit() end
  if not storage.cookCatch then
    storage.cookCatch = cookTag.liquidAt(mcontroller.position())
  end
  if not self.cookFishWrapped then
    self.cookFishWrapped = true
    local setDropPool = monster.setDropPool
    monster.setDropPool = function(pool)
      self.cookDropPool = pool
      return setDropPool(pool)
    end
  end
end

function die(...)
  if cookFishPrevDie then cookFishPrevDie(...) end

  local pool = self.cookDropPool
  if type(pool) ~= "string" or pool == "" or pool == "empty" then return end
  local worldTag = cookTag.world()
  if not worldTag then return end

  local ok, treasure = pcall(root.createTreasure, pool, monster.level())
  if not ok or type(treasure) ~= "table" then return end

  -- Stop the engine drop of the same pool, then drop our (tagged) roll.
  monster.setDropPool(nil)
  local source = {
    monster = monster.type(),
    catch = storage.cookCatch or cookTag.catchAt(nil, worldTag),
    world = worldTag
  }
  local position = mcontroller.position()
  for _, item in ipairs(treasure) do
    cookTag.spawnTagged(item, position, source)
  end
end
