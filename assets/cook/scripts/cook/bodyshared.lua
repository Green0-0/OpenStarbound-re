-- cook: helpers shared by the body-side food hooks (bodyhooks.lua, hazardscale.lua, techcost.lua).
-- Pure apart from `status` / `root` reads; safe in any status-controller, status-effect or tech
-- context. Reference: doc/cooking-overhaul/runtime.md, section "Body hooks".

cookBodyShared = cookBodyShared or {}
local S = cookBodyShared

S.BUFFS_PATH = "/cook/buffs.config"
S.CONFIG_PATH = "/cook/bodyhooks.config"

local function num(v, d)
  if type(v) == "number" and v == v then return v end
  return d
end
S.num = num

-- The buff catalogue's "buffs" table ({} when /cook/buffs.config is missing or broken).
function S.defs()
  if S._defs then return S._defs end
  local ok, cfg = pcall(root.assetJson, S.BUFFS_PATH)
  S._defs = (ok and type(cfg) == "table" and type(cfg.buffs) == "table") and cfg.buffs or {}
  return S._defs
end

-- /cook/bodyhooks.config merged over `defaults` (shallow).
function S.config(defaults)
  local out = {}
  for k, v in pairs(defaults or {}) do out[k] = v end
  local ok, cfg = pcall(root.assetJson, S.CONFIG_PATH)
  if ok and type(cfg) == "table" then
    for k, v in pairs(cfg) do out[k] = v end
  end
  return out
end

-- Does buffs.config apply this id (at least partly) through a kind other than "stat"?
-- Ids that are missing from the catalogue count as "hook" (the body script owns them).
function S.runsHook(id, defs)
  local def = (defs or S.defs())[id]
  if type(def) ~= "table" or type(def.apply) ~= "table" or #def.apply == 0 then return true end
  for _, a in ipairs(def.apply) do
    if type(a) == "table" and a.kind ~= "stat" then return true end
  end
  return false
end

-- Does buffs.config apply this id through a stat modifier?
function S.hasStatApply(id, defs)
  local def = (defs or S.defs())[id]
  if type(def) ~= "table" or type(def.apply) ~= "table" then return false end
  for _, a in ipairs(def.apply) do
    if type(a) == "table" and a.kind == "stat" then return true end
  end
  return false
end

-- The player's cookTotals ({} when unset).
function S.totals()
  local ok, t = pcall(status.statusProperty, "cookTotals", nil)
  if ok and type(t) == "table" then return t end
  return {}
end

-- Strength of a % buff as a fraction (display value / 100).
-- statName (optional): a stat that carries the fraction directly (e.g. cookHazard_heat set by the
-- queue from a "stat" apply). It wins when non-zero; otherwise the cookTotals value is used, but
-- only when buffs.config does not already apply the id as a stat (that would count it twice).
function S.fraction(id, statName, totals)
  if statName then
    local ok, v = pcall(status.stat, statName)
    if ok and type(v) == "number" and v ~= 0 then return v end
  end
  if S.hasStatApply(id) then return 0 end
  return num((totals or S.totals())[id], 0) / 100
end

function S.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
