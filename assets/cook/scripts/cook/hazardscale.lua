-- cook: partial hazard resistance from food (buffs.md 7, env_*). Appended by .patch files of the
-- re_cooking source to the "scripts" list of FU / vanilla hazard status effects (biome weather,
-- tile and liquid hazards). Runs inside that effect's own Lua context, after the effect script was
-- loaded and before its init(), so the wrappers below only affect this one effect.
--
-- The effect's effectConfig names the hazard kind(s):
--   "cookHazard" : "heat"                                  one kind
--   "cookHazard" : [ "madness", { "kind" : "liquid_elder", "liquid" : 45 } ]
--                                                          several; a table entry only counts
--                                                          while the player stands in that liquid id
-- Strength of kind k = stat cookHazard_<k> (fraction, set by the queue for "stat" applies) or the
-- cookTotals value of env_<k> / 100. Clamped to [-1, 0.75] (rebalance R5: partial, hard cap 75%;
-- negative values from trade-offs make the hazard worse). The best kind that applies wins.
-- Multiplier m = 1 - strength.
--
--   FU weather effects (fuWeatherBase family): fuWeatherBase.resistModifier is scaled by m, which
--     scales health / hunger / energy drain, the movement penalties and the stacking stat debuffs.
--     Immunity checks (EPP / augments) are untouched: food never removes the need for them.
--   every other effect: status.applySelfDamageRequest damage, negative modifyResource /
--     modifyResourcePercentage / consumeResource on health, energy, food and breath, and the
--     slow part (< 1) of mcontroller.controlModifiers are scaled by m.
-- Players only; for any other entity nothing is wrapped.

require "/scripts/cook/bodyshared.lua"

cookHazard = cookHazard or {}
local H = cookHazard
local CS = cookBodyShared

H.RESOURCES = { health = true, energy = true, food = true, breath = true }
H.CAP = 0.75

-- kinds: string | { string | { kind, liquid } }. liquidId: current liquid id of the entity (or nil).
-- strengthOf(kind) -> fraction. Returns the multiplier m (pure).
function H.multiplier(kinds, liquidId, strengthOf)
  if type(kinds) == "string" then kinds = { kinds } end
  if type(kinds) ~= "table" then return 1 end
  local best
  for _, k in ipairs(kinds) do
    local kind, ok = k, true
    if type(k) == "table" then
      kind = k.kind
      if k.liquid ~= nil and k.liquid ~= liquidId then ok = false end
    end
    if ok and type(kind) == "string" then
      local s = strengthOf(kind) or 0
      if best == nil or s > best then best = s end
    end
  end
  if best == nil then return 1 end
  best = CS.clamp(best, -1, H.CAP)
  return 1 - best
end

local function currentMultiplier()
  if not H.kinds then return 1 end
  local t = CS.totals()
  local liquidId
  pcall(function()
    if mcontroller.liquidPercentage() > 0.05 then liquidId = mcontroller.liquidId() end
  end)
  return H.multiplier(H.kinds, liquidId, function(kind)
    return CS.fraction("env_" .. kind, "cookHazard_" .. kind, t)
  end)
end
H.current = currentMultiplier

-- Cached per tick-ish: the wrappers can be called several times per update.
local cacheTime, cacheValue = -1, 1
local clock = 0
local function m()
  if cacheTime ~= clock then
    local ok, v = pcall(currentMultiplier)
    cacheValue = ok and v or 1
    cacheTime = clock
  end
  return cacheValue
end

local function isPlayer()
  local ok, t = pcall(entity.entityType)
  return ok and t == "player"
end

local function wrapStatus()
  local origSelf = status.applySelfDamageRequest
  if origSelf then
    status.applySelfDamageRequest = function(dr, ...)
      if type(dr) == "table" and type(dr.damage) == "number" then
        dr.damage = dr.damage * m()
      end
      return origSelf(dr, ...)
    end
  end
  local origMod = status.modifyResource
  if origMod then
    status.modifyResource = function(name, amount, ...)
      if H.RESOURCES[name] and type(amount) == "number" and amount < 0 then amount = amount * m() end
      return origMod(name, amount, ...)
    end
  end
  local origPct = status.modifyResourcePercentage
  if origPct then
    status.modifyResourcePercentage = function(name, amount, ...)
      if H.RESOURCES[name] and type(amount) == "number" and amount < 0 then amount = amount * m() end
      return origPct(name, amount, ...)
    end
  end
  for _, fn in ipairs({ "consumeResource", "overConsumeResource" }) do
    local orig = status[fn]
    if orig then
      status[fn] = function(name, amount, ...)
        if H.RESOURCES[name] and type(amount) == "number" and amount > 0 then amount = amount * m() end
        return orig(name, amount, ...)
      end
    end
  end
  local origCtl = mcontroller and mcontroller.controlModifiers
  if origCtl then
    mcontroller.controlModifiers = function(mods, ...)
      if type(mods) == "table" then
        local k = m()
        local out = {}
        for key, v in pairs(mods) do
          if type(v) == "number" and v < 1 and key:find("Modifier$") then
            v = 1 - (1 - v) * math.min(k, 1 / math.max(1 - v, 1e-3))
          end
          out[key] = v
        end
        mods = out
      end
      return origCtl(mods, ...)
    end
  end
end

local function wrapWeatherBase()
  local orig = fuWeatherBase.resistModifier
  fuWeatherBase.resistModifier = function(self, ...)
    local r = orig(self, ...)
    if type(r) ~= "number" then return r end
    return r * m()
  end
end

local hazardOriginalInit = init
local hazardOriginalUpdate = update

function init(...)
  local ok, kinds = pcall(config.getParameter, "cookHazard")
  if ok and kinds ~= nil and isPlayer() then
    H.kinds = kinds
    if type(fuWeatherBase) == "table" and type(fuWeatherBase.resistModifier) == "function" then
      wrapWeatherBase()
    else
      wrapStatus()
    end
  end
  if hazardOriginalInit then return hazardOriginalInit(...) end
end

function update(dt, ...)
  clock = clock + 1
  if hazardOriginalUpdate then return hazardOriginalUpdate(dt, ...) end
end
