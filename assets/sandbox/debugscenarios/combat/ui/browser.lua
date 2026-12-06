-- Generic searchable browser pane (combat sandbox).
--
-- The pane (browser.config) is opened by an object with
--   "interactAction" : "ScriptPane",
--   "interactData" : { "baseConfig" : "/debugscenarios/combat/ui/browser.config",
--                      "title" : "...", "provider" : "<lua path>", "providerConfig" : <json or path> }
-- Everything content-specific lives in the provider script, which must define a global table
-- `provider` with:
--   provider.init(providerConfig, api)
--   provider.sources()                 -> array of opaque work units, indexed a few per tick
--   provider.indexOne(unit)            -> entry or nil. entry fields used here:
--        id, title (display, may contain ^color; codes), sub, category, search (extra text),
--        iconItem (item descriptor or nil), sortKey (optional string)
--   provider.filters()                 -> array of {label = "...", test = function(entry) -> bool}
--   provider.newState(entry)           -> per-selection configuration table
--   provider.options(entry, state)     -> array of option specs (see changeOption below)
--   provider.describe(entry, state, raw) -> {title, sub, item, drawables, lines}
--   provider.spawn(entry, state, raw)  -> message string
--   provider.actions                   -> optional array (max 3) of {label, run = function()}
--   provider.update(dt)                -> optional; provider.status() -> optional header string
-- A new browser (e.g. "any item", "projectiles") = a new provider script (or just a new
-- providerConfig for the item provider) plus an object whose interactData points at it.

local LIST = "resultScroll.results"
local DETAILS = "detailScroll.details"
local OPTIONS = "optScroll.options"
local WRAP = 44

local S = {}
local api = {}

-- ------------------------------------------------------------------ small helpers

local function lower(s) return string.lower(tostring(s or "")) end

local function safe(f, ...)
  local ok, res = pcall(f, ...)
  if not ok then
    sb.logWarn("[sandbox browser] %s", tostring(res))
    return nil, res
  end
  return res
end

function api.wrap(text, width)
  width = width or WRAP
  local out = {}
  for rawLine in (tostring(text) .. "\n"):gmatch("(.-)\n") do
    local line = rawLine
    while #line > width do
      local cut = line:sub(1, width):match(".*()[ ,]") or width
      if cut < width / 2 then cut = width end
      table.insert(out, line:sub(1, cut))
      line = "  " .. line:sub(cut + 1)
    end
    table.insert(out, line)
  end
  return out
end

function api.message(text)
  widget.setText("indexLabel", text or "")
  S.messageTimer = 6
end

function api.track(promise, callback)
  if promise then table.insert(S.promises, {promise = promise, callback = callback}) end
end

function api.refresh()
  refreshSelection()
end

function api.json(value)
  local ok, s = pcall(sb.printJson, value, 1)
  return ok and s or tostring(value)
end

-- fits a list of JSON drawables (pixel units) into the preview canvas
function api.drawPortrait(drawables)
  local canvas = S.canvas
  if not canvas then return end
  canvas:clear()
  if not drawables or #drawables == 0 then return end
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  for _, d in ipairs(drawables) do
    local m, pos = d.transformation, d.position or {0, 0}
    if d.image and m then
      local size = safe(root.imageSize, d.image) or {0, 0}
      for _, c in ipairs({{0, 0}, {size[1], 0}, {0, size[2]}, {size[1], size[2]}}) do
        local x = m[1][1] * c[1] + m[1][2] * c[2] + m[1][3] + pos[1]
        local y = m[2][1] * c[1] + m[2][2] * c[2] + m[2][3] + pos[2]
        minX, minY = math.min(minX, x), math.min(minY, y)
        maxX, maxY = math.max(maxX, x), math.max(maxY, y)
      end
    end
  end
  if minX == math.huge then minX, minY, maxX, maxY = -16, -16, 16, 16 end
  local w, h = math.max(1, maxX - minX), math.max(1, maxY - minY)
  local s = math.min(66 / w, 66 / h, 2)
  local cx, cy = (minX + maxX) / 2, (minY + maxY) / 2
  local origin = {35 - cx * s, 35 - cy * s}
  for _, d in ipairs(drawables) do
    if d.transformation then
      for row = 1, 2 do
        for col = 1, 3 do d.transformation[row][col] = d.transformation[row][col] * s end
      end
    end
    local pos = d.position or {0, 0}
    d.position = {pos[1] * s, pos[2] * s}
    safe(function() canvas:drawJsonDrawable(d, origin) end)
  end
end

-- ------------------------------------------------------------------ lifecycle

function init()
  S.pageSize = config.getParameter("pageSize", 40)
  S.perTick = config.getParameter("indexPerTick", 60)
  S.entries, S.filtered, S.rowMap, S.promises = {}, {}, {}, {}
  S.page, S.catIndex, S.filterIndex = 1, 0, 1
  S.search, S.rawText, S.raw = "", "", nil
  S.messageTimer = 0
  S.canvas = widget.bindCanvas("previewCanvas")

  widget.setText("titleLabel", config.getParameter("title", "Browser"))

  require(config.getParameter("provider"))
  local pc = config.getParameter("providerConfig", {})
  if type(pc) == "string" then pc = root.assetJson(pc) end
  provider.init(pc, api)

  S.filters = provider.filters and provider.filters() or {}
  if #S.filters == 0 then S.filters = {{label = "", test = function() return true end}} end
  widget.setText("f2Label", S.filters[1].label)

  for i, a in ipairs(provider.actions or {}) do
    if i <= 3 then
      widget.setText("action" .. i, a.label)
      widget.setVisible("action" .. i, true)
    end
  end

  widget.registerMemberCallback(OPTIONS, "optDec", function(_, data) changeOption(data, -1) end)
  widget.registerMemberCallback(OPTIONS, "optInc", function(_, data) changeOption(data, 1) end)

  S.sources = provider.sources() or {}
  S.srcIndex = 1
  S.lastShown = -1
  clearSelection()
end

function update(dt)
  -- incremental indexing (FU has thousands of assets: never index in one frame)
  if S.srcIndex <= #S.sources then
    local last = math.min(#S.sources, S.srcIndex + S.perTick - 1)
    for i = S.srcIndex, last do
      local e = safe(provider.indexOne, S.sources[i])
      if e then
        e.searchText = lower(table.concat({e.id or "", sb.stripEscapeCodes and sb.stripEscapeCodes(e.title or "") or (e.title or ""),
          e.category or "", e.search or ""}, " "))
        table.insert(S.entries, e)
      end
    end
    S.srcIndex = last + 1
    local done = S.srcIndex > #S.sources
    widget.setText("indexLabel", done and string.format("%d entries", #S.entries)
      or string.format("indexing %d/%d", S.srcIndex - 1, #S.sources))
    -- refresh the visible page while it is still filling up, and once at the end
    if done or #S.filtered < S.pageSize * S.page then
      S.indexTick = (S.indexTick or 0) + 1
      if done or S.indexTick % 15 == 0 then applyFilter(true) end
    end
  end

  for i = #S.promises, 1, -1 do
    local p = S.promises[i]
    if p.promise:finished() then
      table.remove(S.promises, i)
      safe(p.callback, p.promise:succeeded() and p.promise:result() or nil, p.promise:error())
    end
  end

  if provider.update then safe(provider.update, dt) end
  if provider.status then widget.setText("headerStatus", safe(provider.status) or "") end

  if S.messageTimer > 0 then
    S.messageTimer = S.messageTimer - dt
  end
end

-- ------------------------------------------------------------------ filtering and the list

function categories()
  local set, list = {}, {}
  for _, e in ipairs(S.entries) do
    local c = e.category or "?"
    if not set[c] then set[c] = true; table.insert(list, c) end
  end
  table.sort(list)
  return list
end

function applyFilter(keepPage)
  local cats = categories()
  if S.catIndex > #cats then S.catIndex = 0 end
  local cat = S.catIndex > 0 and cats[S.catIndex] or nil
  widget.setText("catLabel", cat and ("Category: " .. cat) or string.format("All categories (%d)", #cats))
  local words = {}
  for w in lower(S.search):gmatch("%S+") do table.insert(words, w) end
  local test = S.filters[S.filterIndex].test

  local out = {}
  for _, e in ipairs(S.entries) do
    local ok = (not cat or e.category == cat) and test(e)
    if ok then
      for _, w in ipairs(words) do
        if not e.searchText:find(w, 1, true) then ok = false; break end
      end
    end
    if ok then table.insert(out, e) end
  end
  table.sort(out, function(a, b)
    local ka = a.sortKey or ((a.category or "") .. "\1" .. lower(a.title))
    local kb = b.sortKey or ((b.category or "") .. "\1" .. lower(b.title))
    return ka < kb
  end)
  S.filtered = out
  if not keepPage then S.page = 1 end
  local pages = math.max(1, math.ceil(#out / S.pageSize))
  S.page = math.max(1, math.min(S.page, pages))
  showPage()
end

function showPage()
  local first = (S.page - 1) * S.pageSize + 1
  local last = math.min(#S.filtered, first + S.pageSize - 1)
  local pages = math.max(1, math.ceil(#S.filtered / S.pageSize))
  widget.setText("pageLabel", string.format("%d/%d  (%d)", S.page, pages, #S.filtered))
  -- avoid rebuilding an identical page while indexing
  local signature = string.format("%d:%d:%d", S.page, last - first, #S.filtered > 0 and #S.filtered or 0)
  if signature == S.lastSignature and S.srcIndex <= #S.sources and last - first + 1 >= S.pageSize then return end
  S.lastSignature = signature

  widget.clearListItems(LIST)
  S.rowMap = {}
  for i = first, last do
    local e = S.filtered[i]
    local row = widget.addListItem(LIST)
    local path = LIST .. "." .. row
    S.rowMap[row] = e
    widget.setText(path .. ".title", e.title or e.id)
    widget.setText(path .. ".sub", e.sub or e.category or "")
    if e.iconItem then
      safe(widget.setItemSlotItem, path .. ".slot", e.iconItem)
    else
      widget.setVisible(path .. ".slot", false)
    end
  end
  local maxScroll = widget.getMaxScrollPosition and safe(widget.getMaxScrollPosition, "resultScroll")
  if maxScroll then safe(widget.setScrollOffset, "resultScroll", {0, maxScroll[2]}) end
end

-- ------------------------------------------------------------------ selection / details / options

function clearSelection()
  S.sel, S.state = nil, nil
  widget.setText("nameLabel", "Select an entry")
  widget.setText("subLabel", "Search on the left; hover a result for its tooltip.")
  safe(widget.setItemSlotItem, "previewSlot", nil)
  if S.canvas then S.canvas:clear() end
  widget.clearListItems(DETAILS)
  widget.clearListItems(OPTIONS)
  widget.setButtonEnabled("spawnButton", false)
end

function refreshSelection()
  if not S.sel then return clearSelection() end
  local d, err = safe(provider.describe, S.sel, S.state, S.raw)
  d = d or {lines = {"^red;error describing entry: " .. tostring(err)}}
  widget.setText("nameLabel", d.title or S.sel.title or S.sel.id)
  widget.setText("subLabel", d.sub or "")
  if d.item then
    safe(widget.setItemSlotItem, "previewSlot", d.item)
    if S.canvas then S.canvas:clear() end
  else
    safe(widget.setItemSlotItem, "previewSlot", nil)
    api.drawPortrait(d.drawables)
  end

  widget.clearListItems(DETAILS)
  for _, line in ipairs(d.lines or {}) do
    for _, l in ipairs(api.wrap(line)) do
      local row = widget.addListItem(DETAILS)
      widget.setText(DETAILS .. "." .. row .. ".line", l)
    end
  end
  local maxD = widget.getMaxScrollPosition and safe(widget.getMaxScrollPosition, "detailScroll")
  if maxD then safe(widget.setScrollOffset, "detailScroll", {0, maxD[2]}) end

  local oldOffset = widget.getScrollOffset and safe(widget.getScrollOffset, "optScroll")
  widget.clearListItems(OPTIONS)
  S.optionSpecs = safe(provider.options, S.sel, S.state) or {}
  for i, spec in ipairs(S.optionSpecs) do
    local row = widget.addListItem(OPTIONS)
    local path = OPTIONS .. "." .. row
    widget.setText(path .. ".name", spec.label or spec.id)
    widget.setText(path .. ".value", optionDisplay(spec))
    widget.setData(path .. ".dec", i)
    widget.setData(path .. ".inc", i)
  end
  if oldOffset then safe(widget.setScrollOffset, "optScroll", oldOffset) end
  widget.setButtonEnabled("spawnButton", true)
end

function optionDisplay(spec)
  if spec.display then return tostring(spec.display) end
  local v = S.state[spec.id]
  if spec.kind == "enum" and spec.labels then
    for i, val in ipairs(spec.values) do
      if val == v then return tostring(spec.labels[i]) end
    end
  end
  if type(v) == "boolean" then return v and "yes" or "no" end
  return tostring(v)
end

-- spec.kind: "enum" (values[, labels]), "int" (min, max[, step]), "bool", or "custom" (change(state, dir))
function changeOption(index, dir)
  local spec = S.optionSpecs and S.optionSpecs[index]
  if not spec or not S.state then return end
  local st = S.state
  if spec.kind == "enum" then
    local n, cur = #spec.values, 1
    for i, v in ipairs(spec.values) do if v == st[spec.id] then cur = i end end
    if n > 0 then st[spec.id] = spec.values[(cur - 1 + dir) % n + 1] end
  elseif spec.kind == "int" then
    local step = spec.step or 1
    local v = (tonumber(st[spec.id]) or spec.min or 0) + dir * step
    if spec.min then v = math.max(spec.min, v) end
    if spec.max then v = math.min(spec.max, v) end
    st[spec.id] = v
  elseif spec.kind == "bool" then
    st[spec.id] = not st[spec.id]
  elseif spec.change then
    spec.change(st, dir)
  end
  if spec.onChanged then spec.onChanged(st) end
  refreshSelection()
end

-- ------------------------------------------------------------------ widget callbacks

function onSearchChanged()
  S.search = widget.getText("searchBox") or ""
  applyFilter(false)
end

function onClearSearch()
  widget.setText("searchBox", "")
  S.search = ""
  applyFilter(false)
end

function onCatPrev() S.catIndex = S.catIndex - 1; if S.catIndex < 0 then S.catIndex = #categories() end; applyFilter(false) end
function onCatNext() S.catIndex = S.catIndex + 1; if S.catIndex > #categories() then S.catIndex = 0 end; applyFilter(false) end

function onFilterPrev() S.filterIndex = (S.filterIndex - 2) % #S.filters + 1; widget.setText("f2Label", S.filters[S.filterIndex].label); applyFilter(false) end
function onFilterNext() S.filterIndex = S.filterIndex % #S.filters + 1; widget.setText("f2Label", S.filters[S.filterIndex].label); applyFilter(false) end

function onPagePrev() if S.page > 1 then S.page = S.page - 1; S.lastSignature = nil; showPage() end end
function onPageNext()
  if S.page * S.pageSize < #S.filtered then S.page = S.page + 1; S.lastSignature = nil; showPage() end
end

function onSelect()
  local row = widget.getListSelected(LIST)
  local e = row and S.rowMap[row]
  if not e or e == S.sel then return end
  S.sel = e
  S.state = safe(provider.newState, e) or {}
  refreshSelection()
end

function parseRaw()
  local text = widget.getText("jsonBox") or ""
  if text:match("^%s*$") then S.raw = nil; return true end
  local ok, parsed = pcall(sb.parseJson, text)
  if not ok or type(parsed) ~= "table" then
    api.message("^red;invalid JSON object")
    return false
  end
  S.raw = parsed
  return true
end

function onJsonChanged() S.rawText = widget.getText("jsonBox") or "" end

function onJsonApply()
  if parseRaw() then
    api.message(S.raw and "JSON overrides applied" or "JSON overrides cleared")
    refreshSelection()
  end
end

function onSpawn()
  if not S.sel then return end
  if not parseRaw() then return end
  local msg, err = safe(provider.spawn, S.sel, S.state, S.raw)
  if err then
    api.message("^red;spawn failed: " .. tostring(err))
  elseif msg then
    api.message(msg)
  end
end

local function runAction(i)
  local a = (provider.actions or {})[i]
  if a then
    local msg = safe(a.run)
    if type(msg) == "string" then api.message(msg) end
  end
end
function onAction1() runAction(1) end
function onAction2() runAction(2) end
function onAction3() runAction(3) end
