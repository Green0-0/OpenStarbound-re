-- cook: shared helper for plant tags on Lua harvest paths (owner: C3, doc/cooking-overhaul/content.md "C3").
-- Plant tag (DESIGN.md section 2): { kind = "plant", crop, world, seed, variety? }.
-- Engine paths (FarmableObject::harvest, tree drops, wild farmable init) are tagged in C++ by E2; this file
-- covers the Lua paths: FU growing trays / hydroponics / community garden (traywrap.lua), the harvester beam
-- replant (hbeamscriptbug.lua) and the plant object script (farmableplant.lua).
--
-- Rules
--   * an item gets the source's tag only when its config `cookCrop` equals the tag's crop (produce and the
--     re-dropped seed of the same crop); plant fibre, ores, petals ... stay generic;
--   * an item that already carries a `cook` parameter is left alone;
--   * every function is a no-op without a tag, so untagged seeds behave exactly like vanilla/FU.
--
-- Usage: require "/scripts/cook/planttag.lua"  (defines the global `cookPlant`; safe to require twice)

cookPlant = cookPlant or {}

local cropCache = {}

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end
cookPlant.copy = copy

-- cookgen (G1) when it is available, else nil (vanilla-only profile, broken asset, offline tools).
function cookPlant.cookgen()
  if cookPlant._cookgen == nil then
    local ok = pcall(require, "/scripts/cook/cookgen.lua")
    cookPlant._cookgen = (ok and type(cookgen) == "table") and cookgen or false
  end
  return cookPlant._cookgen or nil
end

-- The item config's `cookCrop` for an item name, or nil.
function cookPlant.cropOf(name)
  if type(name) ~= "string" or name == "" then return nil end
  local c = cropCache[name]
  if c == nil then
    c = false
    local ok, cfg = pcall(root.itemConfig, name)
    if ok and type(cfg) == "table" and type(cfg.config) == "table" and type(cfg.config.cookCrop) == "string" then
      c = cfg.config.cookCrop
    end
    cropCache[name] = c
  end
  return c or nil
end

-- The plant tag carried by an item descriptor (parameters.cook), or nil.
function cookPlant.tagOf(item)
  if type(item) ~= "table" then return nil end
  local p = item.parameters or item.data
  local tag = type(p) == "table" and p.cook or nil
  if type(tag) == "table" and tag.kind == "plant" and type(tag.crop) == "string" then return tag end
  return nil
end

-- Resolved copy of a tag (variety filled in through cookgen.resolvePlant), or the tag itself without cookgen.
function cookPlant.resolve(tag)
  if type(tag) ~= "table" then return nil end
  local cg = cookPlant.cookgen()
  if cg and tag.variety == nil then
    local ok, r = pcall(cg.resolvePlant, tag)
    if ok and type(r) == "table" then return r end
  end
  return tag
end

-- cookgen.variety(tag) or nil.
function cookPlant.variety(tag)
  local cg = cookPlant.cookgen()
  if not cg or type(tag) ~= "table" then return nil end
  local ok, v = pcall(cg.variety, tag)
  if ok and type(v) == "table" then return v end
  return nil
end

-- Fruiting slowdown of a tagged plant (1 when unknown). buffs.md 12.1: rarer varieties fruit more slowly.
function cookPlant.growthMult(tag)
  local v = cookPlant.variety(tag)
  local m = v and tonumber(v.growthMult) or 1
  if not m or m <= 0 then m = 1 end
  return m
end

-- Returns a (new) descriptor with `cook` = tag when the item's cookCrop matches the tag's crop; otherwise the
-- item unchanged. Accepts {name, count, parameters} tables (the form createTreasure returns).
function cookPlant.tagItem(item, tag)
  if type(tag) ~= "table" or type(item) ~= "table" then return item end
  local name = item.name or item.item
  if cookPlant.cropOf(name) ~= tag.crop then return item end
  local params = item.parameters or item.data
  if type(params) == "table" and params.cook ~= nil then return item end
  local d = copy(item)
  d.parameters = copy(params) or {}
  d.data = nil
  d.parameters.cook = copy(tag)
  return d
end

-- The world tag of the current world (world.cookWorld, E1), or nil without the binding / before the world is known.
function cookPlant.world()
  if type(world) ~= "table" or type(world.cookWorld) ~= "function" then return nil end
  local ok, w = pcall(world.cookWorld)
  if not ok or type(w) ~= "table" or w.type == nil or w.type == "unknown" then return nil end
  return w
end

-- Deterministic seed from the world id and a tile position (stable for a placed object).
function cookPlant.positionSeed(worldTag, position)
  local id = type(worldTag) == "table" and tostring(worldTag.id or "") or ""
  local x = math.floor((position and position[1]) or 0)
  local y = math.floor((position and position[2]) or 0)
  return sb.staticRandomI32Range(0, 2147483646, id, x, y, "cookplant")
end

-- Multiplies the duration ranges of a farmable "stages" array in place (used by trays).
function cookPlant.scaleStages(stages, mult)
  if type(stages) ~= "table" or not mult or mult == 1 then return stages end
  for _, st in ipairs(stages) do
    if type(st) == "table" and type(st.duration) == "table" then
      local d = {}
      for i, v in ipairs(st.duration) do d[i] = (tonumber(v) or 0) * mult end
      st.duration = d
    end
  end
  return stages
end
