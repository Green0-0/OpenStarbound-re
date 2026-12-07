-- cook: en_techcost (buffs.md 5, "Tech energy cost -%"). Appended by .patch files of the
-- re_cooking source to the "scripts" list of every vanilla / FU tech. Runs in the tech's own Lua
-- context and scales the energy the tech spends: status.consumeResource / overConsumeResource and
-- negative status.modifyResource / modifyResourcePercentage on "energy" are multiplied by
-- (1 - strength), strength = stat cookTechCost (fraction) or cookTotals.en_techcost / 100,
-- clamped to [-1, 0.6] (hard cap 60%; negative food values make techs dearer).
-- Only the tech's own calls are affected (the `status` table is per Lua context).

require "/scripts/cook/bodyshared.lua"

cookTechCost = cookTechCost or {}
local T = cookTechCost
local CS = cookBodyShared

T.CAP = 0.6
T.STAT = "cookTechCost"

function T.multiplier(strength)
  return 1 - CS.clamp(strength or 0, -1, T.CAP)
end

local clock, cacheClock, cacheValue = 0, -1, 1
local function m()
  if cacheClock ~= clock then
    local ok, v = pcall(CS.fraction, "en_techcost", T.STAT)
    cacheValue = T.multiplier(ok and v or 0)
    cacheClock = clock
  end
  return cacheValue
end
T.current = m

local function wrap()
  for _, fn in ipairs({ "consumeResource", "overConsumeResource" }) do
    local orig = status[fn]
    if orig then
      status[fn] = function(name, amount, ...)
        if name == "energy" and type(amount) == "number" and amount > 0 then amount = amount * m() end
        return orig(name, amount, ...)
      end
    end
  end
  for _, fn in ipairs({ "modifyResource", "modifyResourcePercentage" }) do
    local orig = status[fn]
    if orig then
      status[fn] = function(name, amount, ...)
        if name == "energy" and type(amount) == "number" and amount < 0 then amount = amount * m() end
        return orig(name, amount, ...)
      end
    end
  end
end

local techCostOriginalInit = init
local techCostOriginalUpdate = update

function init(...)
  if not T.wrapped and type(status) == "table" then
    T.wrapped = true
    pcall(wrap)
  end
  if techCostOriginalInit then return techCostOriginalInit(...) end
end

function update(...)
  clock = clock + 1
  if techCostOriginalUpdate then return techCostOriginalUpdate(...) end
end
