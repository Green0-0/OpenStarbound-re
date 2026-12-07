-- Training range readouts of the arsenal sandbox: one row per dummy with last hit, DPS over
-- the last 5 s, peak DPS, total and hit count, read from the world properties the dummy
-- stands publish ("sandboxArsenal.dummy.<id>"). Reset buttons message the stands.
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local dummies = {}
local rows = {}
local timer = 0

function init()
  ui.init("canvas")
  arsenal.paneInit("range", true)
  dummies = arsenal.layout().dummies or {}
  refresh()
end

function uninit()
  arsenal.paneUninit("range")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

function refresh()
  rows = {}
  for _, d in ipairs(dummies) do
    local s = arsenal.try(world.getProperty, "sandboxArsenal.dummy." .. tostring(d.dummyId))
    rows[#rows + 1] = { id = d.dummyId, label = d.dummyLabel or d.dummyId, group = d.dummyGroup, stats = type(s) == "table" and s or nil }
  end
end

local function reset(row)
  if row.stats and row.stats.standId then
    pcall(world.sendEntityMessage, row.stats.standId, "sandboxDummyReset")
  end
end

local function num(v, d)
  if type(v) ~= "number" or v == 0 then return "-" end
  if v >= 100000 then return string.format("%.0fk", v / 1000) end
  return string.format("%." .. (d or 1) .. "f", v)
end

local COLS = { { "Last", 150 }, { "DPS 5s", 192 }, { "Peak", 234 }, { "Total", 282 }, { "Hits", 310 } }

function update(dt)
  if arsenal.paneUpdate("range") then return end
  timer = timer - dt
  if timer <= 0 then
    timer = 0.15
    refresh()
  end

  ui.begin()
  local w, h = ui.size()
  if #dummies == 0 then
    ui.text(8, 10, "No dummies in the layout file.", { color = ui.colors.warn })
    ui.finish()
    return
  end
  ui.text(6, 6, "Dummy", { color = ui.colors.title })
  for _, c in ipairs(COLS) do ui.text(c[2], 6, c[1], { color = ui.colors.title, align = "right" }) end
  ui.text(318, 6, "last hit", { color = ui.colors.title })
  if ui.button("resetAll", w - 52, 3, 48, 11, "Reset all") then
    for _, row in ipairs(rows) do reset(row) end
  end

  local rowH = 11
  local top = 17
  local listH = h - top - 16
  local first, visible = ui.list("dummies", 4, top, w - 8, listH, rowH, #rows)
  local sumDps, sumTotal, sumHits, cluster = 0, 0, 0, { dps = 0, total = 0, hits = 0 }
  for _, row in ipairs(rows) do
    local s = row.stats
    if s then
      sumDps = sumDps + (s.dps or 0); sumTotal = sumTotal + (s.total or 0); sumHits = sumHits + (s.hits or 0)
      if row.group == "cluster" then
        cluster.dps = cluster.dps + (s.dps or 0); cluster.total = cluster.total + (s.total or 0); cluster.hits = cluster.hits + (s.hits or 0)
      end
    end
  end
  for i = first, math.min(#rows, first + visible - 1) do
    local row = rows[i]
    local y = top + (i - first) * rowH
    ui.row(5, y, w - 15, rowH, i, false)
    local s = row.stats
    local label = row.label
    if s and s.boss then label = "^#ff8a8a;" .. label end
    ui.text(8, y + 2, label)
    if not s then
      ui.text(150, y + 2, "not loaded (walk closer)", { color = ui.colors.dim })
    else
      ui.text(COLS[1][2], y + 2, num(s.last), { align = "right" })
      ui.text(COLS[2][2], y + 2, num(s.dps), { align = "right", color = ui.colors.title })
      ui.text(COLS[3][2], y + 2, num(s.peak), { align = "right", color = ui.colors.dim })
      ui.text(COLS[4][2], y + 2, num(s.total, 0), { align = "right" })
      ui.text(COLS[5][2], y + 2, s.hits and s.hits > 0 and tostring(s.hits) or "-", { align = "right" })
      local info = tostring(s.lastInfo or "")
      if s.fragile and (s.kills or 0) > 0 then info = "kills " .. s.kills .. "  " .. info end
      if #info > 16 then info = info:sub(1, 15) .. "~" end
      ui.text(318, y + 2, info, { color = ui.colors.dim })
      if ui.button("r" .. i, w - 24, y + 1, 12, rowH - 2, "R", { size = 6 }) then reset(row) end
    end
  end
  local fy = h - 13
  ui.text(8, fy, string.format("cluster x5: DPS ^#ffd66e;%s^reset;  total %s  hits %d      all: DPS ^#ffd66e;%s^reset;  total %s  hits %d",
    num(cluster.dps), num(cluster.total, 0), cluster.hits, num(sumDps), num(sumTotal, 0), sumHits))
  ui.finish()
end
