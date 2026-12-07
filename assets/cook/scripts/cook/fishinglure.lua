-- cook: uti_fishing (buffs.md 8, "Faster bites, rarer catches"). Appended by .patch files of the re_cooking
-- source to the fishing lure projectiles (fishinglure.lua runs first). The lure's owner (the angler)
-- is read through world.entity(ownerId):statusProperty("cookTotals"); f = uti_fishing / 100 (0..1):
--  * bite time: spawnTimeRange / (1 + f)
--  * rarity: while the spawner picks a fish, its rarity roll (math.random() + bias, lower = rarer, see
--    /scripts/fishing/fishingspawner.config "rarities") is divided by (1 + f).
local cookFishingPrevInit = init

local function anglerBonus(ownerId)
  if type(world.entity) ~= "function" or not ownerId then return 0 end
  local ok, v = pcall(function()
    local t = world.entity(ownerId):statusProperty("cookTotals")
    return type(t) == "table" and t.uti_fishing or 0
  end)
  if not ok or type(v) ~= "number" or v <= 0 then return 0 end
  return math.min(v, 100) / 100
end

function init(...)
  if cookFishingPrevInit then cookFishingPrevInit(...) end
  local f = anglerBonus(self.ownerId)
  if f <= 0 then return end
  if type(self.spawnTimeRange) == "table" then
    self.spawnTimeRange = { self.spawnTimeRange[1] / (1 + f), self.spawnTimeRange[2] / (1 + f) }
  end
  local spawner = self.fishingSpawner
  if type(spawner) == "table" and type(spawner.getSpawn) == "function" then
    local getSpawn = spawner.getSpawn
    spawner.getSpawn = function(...)
      local random = math.random
      math.random = function(a, b)
        if a == nil then return random() / (1 + f) end
        return random(a, b)
      end
      local ok, spawnType, spawnPosition = pcall(getSpawn, ...)
      math.random = random
      if ok then return spawnType, spawnPosition end
      sb.logWarn("cook: fishing lure spawn failed: %s", tostring(spawnType))
    end
  end
end
