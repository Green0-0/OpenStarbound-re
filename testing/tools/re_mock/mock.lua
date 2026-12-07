-- offline mocks of the Starbound Lua environment (enough to execute re-combat scripts)
local RE = "/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/re"
local VAN = "/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla"
ASSETS = dofile("assets.lua")
local loaded = {}
function require(path)
  if loaded[path] then return end
  loaded[path] = true
  local COOK = RE:gsub("/re$", "/cook")
  local f = io.open(RE .. path) and (RE .. path) or (io.open(COOK .. path) and (COOK .. path)) or (VAN .. path)
  local chunk, err = loadfile(f)
  if not chunk then error(err) end
  chunk()
end
function resetRequire() loaded = {} end
local function deepcopy(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = deepcopy(x) end return c end
DEEPCOPY = deepcopy
LOG = {}
sb = {
  logWarn = function(fmt, ...) local m = string.format(fmt:gsub("%%s", "%%s"), ...) LOG[#LOG+1] = m print("WARN " .. m) end,
  logInfo = function(fmt, ...) print("INFO " .. string.format(fmt, ...)) end,
  makeUuid = function() return "uuid-" .. math.random(1, 1e9) end,
  nrand = function(dev, mean) return mean or 0 end,
  printJson = function(v) return tostring(v) end,
}
root = {
  assetJson = function(p) local a = ASSETS[p] if a == nil then error("no asset " .. p) end return deepcopy(a) end,
  assetsByExtension = function(ext) local out = {} for k in pairs(ASSETS) do if k:match("%." .. ext .. "$") then out[#out+1] = k end end return out end,
  evalFunction = function(name, v) return 1 end,
  evalFunction2 = function(name, a, b) return a end,
  projectileConfig = function(t) for k, v in pairs(ASSETS) do if k:match("%.projectile$") and v.projectileName == t then return deepcopy(v) end end error("no projectile " .. t) end,
  monsterParameters = function() return { monsterClass = "standard" } end,
  itemConfig = function(i) return nil end,
  elementalResistance = function() return "physicalResistance" end,
}
script = { updateDt = function() return 1/60 end }
self = {}
