-- Starbound-flavoured JSON for offline cook tools: decode (// and /* */ comments allowed, null -> nil)
-- and a deterministic encoder (sorted keys). Usage: local J = dofile("tools/cook/sbjson.lua")
local J = {}

function J.decode(s)
  local pos = 1
  local function skip()
    while true do
      local c = s:sub(pos, pos)
      if c == "" then return end
      if c:match("%s") then
        pos = pos + 1
      elseif s:sub(pos, pos + 1) == "//" then
        local e = s:find("\n", pos, true)
        pos = e and e + 1 or #s + 1
      elseif s:sub(pos, pos + 1) == "/*" then
        local e = s:find("*/", pos + 2, true)
        pos = e and e + 2 or #s + 1
      else
        return
      end
    end
  end
  local value
  local esc = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
  local function str()
    pos = pos + 1
    local buf = {}
    while true do
      local c = s:sub(pos, pos)
      if c == "" then error("unterminated string") end
      if c == '"' then pos = pos + 1; break end
      if c == "\\" then
        local n = s:sub(pos + 1, pos + 1)
        if n == "u" then
          buf[#buf + 1] = utf8.char(tonumber(s:sub(pos + 2, pos + 5), 16))
          pos = pos + 6
        else
          buf[#buf + 1] = esc[n] or n
          pos = pos + 2
        end
      else
        local e = s:find('["\\]', pos)
        if not e then error("unterminated string") end
        buf[#buf + 1] = s:sub(pos, e - 1)
        pos = e
      end
    end
    return table.concat(buf)
  end
  function value()
    skip()
    local c = s:sub(pos, pos)
    if c == "{" then
      pos = pos + 1
      local t = {}
      while true do
        skip()
        if s:sub(pos, pos) == "}" then pos = pos + 1; return t end
        local k = str()
        skip()
        assert(s:sub(pos, pos) == ":", "expected : at " .. pos)
        pos = pos + 1
        t[k] = value()
        skip()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "}" then return t end
        assert(d == ",", "expected , at " .. pos)
      end
    elseif c == "[" then
      pos = pos + 1
      local t, n = {}, 0
      while true do
        skip()
        if s:sub(pos, pos) == "]" then pos = pos + 1; return t end
        n = n + 1
        t[n] = value()
        skip()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "]" then return t end
        assert(d == ",", "expected , in array at " .. pos)
      end
    elseif c == '"' then
      return str()
    elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      assert(num and #num > 0, "bad json at " .. pos .. ": " .. s:sub(pos, pos + 20))
      pos = pos + #num
      return math.tointeger(tonumber(num)) or tonumber(num)
    end
  end
  return value()
end

local function quote(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    local m = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t", ["\r"] = "\\r" }
    return m[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

-- encode(v, pretty): sorted keys; pretty puts one top-level / second-level entry per line.
function J.encode(v, indent, depth)
  depth = depth or 0
  local t = type(v)
  if t == "table" then
    local nl = (indent and depth < 2) and ("\n" .. string.rep("  ", depth + 1)) or ""
    local close = (indent and depth < 2) and ("\n" .. string.rep("  ", depth)) or ""
    if v[1] ~= nil or next(v) == nil then
      local parts = {}
      for i = 1, #v do parts[i] = J.encode(v[i], indent, depth + 2) end
      return "[" .. table.concat(parts, ", ") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = nl .. quote(k) .. ": " .. J.encode(v[k], indent, depth + 1) end
    return "{" .. table.concat(parts, ",") .. close .. "}"
  elseif t == "string" then
    return quote(v)
  elseif t == "number" then
    if math.type(v) == "integer" or (v == math.floor(v) and math.abs(v) < 2 ^ 53) then return string.format("%d", v) end
    return string.format("%.6g", v)
  elseif t == "boolean" then
    return tostring(v)
  end
  return "null"
end

function J.read(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return J.decode(s)
end

return J
