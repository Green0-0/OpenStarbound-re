--! tier: client
--! tags: tools
--! description: Lists celestial coordinates of planets near the universe origin with their type (to pick fixed worlds for scenarios)
--! timeout: 3600

-- Params: region {x0, y0, x1, y1} (default {-50,-50,50,50}), want "garden" (planet typeName), max (default 10)
scenario = { world = { type = "ship" } }

function scenario.run(t)
  local r = t.param("region", { -50, -50, 50, 50 })
  local want = t.param("want", nil)
  local maxFound = t.param("max", 10)
  local region = { r[1], r[2], r[3], r[4] }
  t.waitUntil(function() return celestial.scanRegionFullyLoaded(region) end, 1200, "region_loaded")
  local systems = celestial.scanSystems(region)
  t.log("systems in region", #systems)
  local found = 0
  for _, sys in ipairs(systems) do
    local planets = nil
    t.waitUntil(function() planets = celestial.children(sys) return planets ~= nil and celestial.hasChildren(sys) ~= nil end, 120, "children")
    for _, planet in ipairs(planets or {}) do
      local vp = nil
      t.waitUntil(function() vp = celestial.visitableParameters(planet) ; return celestial.planetParameters(planet) ~= nil end, 60, "params")
      vp = celestial.visitableParameters(planet)
      local typeName = vp and vp.typeName or "-"
      if (want == nil or typeName == want) then
        local coord = string.format("%d:%d:%d:%d", planet.location[1], planet.location[2], planet.location[3], planet.planet)
        t.log("planet", coord, typeName, celestial.planetName(planet), vp and vp.threatLevel)
        t.metric("found_" .. typeName, found)
        found = found + 1
        if found >= maxFound then return end
      end
    end
  end
end
