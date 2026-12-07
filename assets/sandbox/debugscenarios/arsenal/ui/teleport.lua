-- Teleport menu of the arsenal sandbox: every station of the generated layout.
-- The move itself is done by the lab status effect (it owns the player's mcontroller).
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local stations = {}

function init()
  ui.init("canvas")
  arsenal.paneInit("teleport", false)
  arsenal.ensureLab()
  stations = arsenal.layout().stations or {}
end

function uninit()
  arsenal.paneUninit("teleport")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

function update(dt)
  if arsenal.paneUpdate("teleport") then return end
  ui.begin()
  local w, h = ui.size()
  if #stations == 0 then
    ui.text(8, 10, "No stations: the layout file is missing.", { color = ui.colors.warn, wrap = w - 16 })
    ui.finish()
    return
  end
  ui.text(6, 5, "Click a station to go there.", { color = ui.colors.dim })
  local rowH = 13
  local first, visible = ui.list("stations", 4, 17, w - 8, h - 22, rowH, #stations)
  for i = first, math.min(#stations, first + visible - 1) do
    local s = stations[i]
    local y = 17 + (i - first) * rowH
    if ui.row(5, y, w - 15, rowH, i, false) and type(s.position) == "table" then
      arsenal.teleport(s.position)
      pane.dismiss()
    end
    ui.text(9, y + 3, tostring(s.name or s.id))
  end
  ui.finish()
end
