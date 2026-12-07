-- Stagehand "sandboxcookingsetup": furnishes the cooking test kitchen once its area is active.
-- Works without the debug scenario host (e.g. /warp instanceworld:sandbox_cooking, sbtest).
require "/debugscenarios/cooking/lib/kitchen.lua"

local layout

function init()
  layout = root.assetJson(config.getParameter("layoutFile", "/dungeons/sandbox/cooking/sandbox_cooking_layout.json"))
  self.done = world.getProperty(kitchen.DONE_PROPERTY) == true
  self.waited = 0
end

function update(dt)
  if self.done then return end
  self.waited = self.waited + dt
  local r = layout.kitchenRect
  local active = world.regionActive({ r[1], r[2] - 4, r[3], r[4] })
  -- give the dungeon a moment to finish settling even when the region reports active
  if active and self.waited > 0.5 then
    local ok, err = pcall(kitchen.setup, layout, false)
    if not ok then sb.logError("[sandbox cooking] setup failed: %s", err) end
    self.done = true
  end
end
