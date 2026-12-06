-- Server-side half of t.world for the client tier.
--
-- The client test mode (C++) creates one Lua context with this script inside
-- the player's current WorldServer (singleplayer: the server runs in-process)
-- and calls sbtestBridgeCall synchronously under that world's lock, so
-- `t.world.<name>(...)` on the client runs `sbtestWorld[name](...)` on the
-- server exactly like the sim tier does. sbtestWorld comes from
-- /sbtest/lua/sbtest_world.lua (owned by the sim tier).

require "/sbtest/lua/sbtest_world.lua"

local bridgeWorldId = nil

function sbtestBridgeSetWorldId(id) bridgeWorldId = id end
function sbtestBridgeWorldId() return bridgeWorldId end

local function traceback(err)
  if debug and debug.traceback then return debug.traceback(tostring(err), 2) end
  return tostring(err)
end

function sbtestBridgeCall(name, payload)
  if type(sbtestWorld) ~= "table" then
    return { ok = false, error = "sbtestWorld is not defined (is /sbtest/lua/sbtest_world.lua loaded?)" }
  end
  local f = sbtestWorld[name]
  if type(f) ~= "function" then
    return { ok = false, error = "sbtestWorld has no function '" .. tostring(name) .. "'" }
  end
  local args = (type(payload) == "table" and payload.args) or {}
  local n = (type(payload) == "table" and payload.n) or #args
  local res = table.pack(xpcall(function() return f(table.unpack(args, 1, n)) end, traceback))
  if not res[1] then
    return { ok = false, error = tostring(res[2]) }
  end
  local out = jarray()
  for i = 2, res.n do out[i - 1] = res[i] end
  return { ok = true, results = out, n = res.n - 1 }
end
