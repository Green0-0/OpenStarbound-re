-- Fake `root` / `sb` for running /scripts/cook/*.lua offline (tools/cook/*).
-- root.assetJson supports "<path>:<a.b.c>" queries like the engine. /cook/<name> reads
-- assets/cook/cook/<name>, falling back to tools/cook/fixtures/<name> when the asset is missing.
-- Usage: local F = dofile(toolsDir .. "/fakeroot.lua")(toolsDir)
return function(toolsDir)
  local J = dofile(toolsDir .. "/sbjson.lua")
  local REPO = toolsDir .. "/../.."
  local F = {
    J = J, REPO = REPO, ASSETS = REPO .. "/assets/cook", FIXTURES = toolsDir .. "/fixtures",
    CACHES = { REPO .. "/../.cache/unpacked-vanilla", REPO .. "/../.cache/unpacked-fu" },
    sources = {}, extra = {}, noFixtures = false, calls = {}
  }
  local files = {}

  local function loadFile(path)
    if files[path] ~= nil then return files[path] or nil end
    local v
    local name = path:match("^/cook/(.+)$")
    if name then
      local ok, r = pcall(J.read, F.ASSETS .. "/cook/" .. name)
      if ok and r ~= nil then
        v = r; F.sources[name] = "assets"
      elseif not F.noFixtures then
        local ok2, r2 = pcall(J.read, F.FIXTURES .. "/" .. name)
        if ok2 and r2 ~= nil then v = r2; F.sources[name] = ok and "fixture" or "fixture (asset unparsable)" end
      end
      if v and F.extra[name] then
        local tbl = (type(v.recipes) == "table" and v.recipes.inputs == nil) and v.recipes or v
        for k, x in pairs(F.extra[name]) do tbl[k] = x end
      end
    else
      v = J.read(F.ASSETS .. path)
      for _, dir in ipairs(F.CACHES) do
        if v == nil then v = J.read(dir .. path) end
      end
    end
    files[path] = v or false
    return v
  end
  F.loadFile = loadFile
  function F.reset() files = {}; F.calls = {} end

  local monsterIndex
  local function findMonster(typeName)
    if not monsterIndex then
      monsterIndex = {}
      for _, dir in ipairs(F.CACHES) do
        local p = io.popen('find "' .. dir .. '/monsters" -name "*.monstertype" 2>/dev/null')
        if p then
          for line in p:lines() do
            local base = line:match("([^/]+)%.monstertype$")
            if base and not monsterIndex[base] then monsterIndex[base] = line end
          end
          p:close()
        end
      end
    end
    return monsterIndex[typeName]
  end

  root = {
    assetJson = function(path)
      local file, query = path:match("^([^:]+):(.+)$")
      file = file or path
      F.calls[#F.calls + 1] = path
      local v = loadFile(file)
      if v == nil then error("asset not found: " .. file) end
      if query then
        for part in query:gmatch("[^%.]+") do
          if type(v) ~= "table" then error("bad query " .. path) end
          local idx = part:match("^%[(%d+)%]$")
          v = idx and v[tonumber(idx) + 1] or v[part]
          if v == nil then error("query not found " .. path) end
        end
      end
      return v
    end,
    monsterConfig = function(typeName)
      local p = findMonster(typeName)
      if not p then error("no monster " .. typeName) end
      local v = J.read(p)
      return { type = typeName, shortdescription = v.shortdescription, categories = v.categories,
               baseParameters = v.baseParameters or {} }
    end
  }
  sb = { logInfo = function() end, logWarn = function() end, logError = function() end }
  return F
end
