-- Tiny immediate-mode UI on a ScriptPane canvas, shared by every pane of the arsenal sandbox.
--
-- Pane config: one canvas widget ("canvas", captureMouseEvents) covering the body and
--   "canvasClickCallbacks": { "canvas": "canvasClickEvent" }
-- Pane script:
--   require "/debugscenarios/arsenal/lib/ui.lua"
--   function init() ui.init("canvas") end
--   function canvasClickEvent(position, button, isDown) ui.click(position, button, isDown) end
--   function update(dt)
--     ui.begin()
--     if ui.button("id", x, y, w, h, "Label") then ... end
--     ui.finish()
--   end
--
-- Coordinates: x from the left, y from the TOP of the canvas (so layouts read top-down),
-- sizes in interface pixels. Widgets react on mouse-down (no dropped clicks at 60 Hz).
-- Every widget takes an id that must be unique within the pane (used for sliders / lists).

ui = {}

local S = {
  canvas = nil, size = { 0, 0 }, mouse = { -1, -1 },
  press = nil, queuedPress = nil, queuedRelease = false, released = false,
  active = nil, wheel = 0, scroll = {}, time = 0
}

ui.colors = {
  text = { 225, 230, 240, 255 }, dim = { 150, 160, 185, 255 }, title = { 255, 214, 110, 255 },
  button = { 44, 52, 74, 255 }, buttonHover = { 62, 74, 104, 255 }, buttonActive = { 96, 132, 84, 255 },
  buttonDisabled = { 30, 34, 44, 255 }, border = { 86, 98, 124, 255 },
  panel = { 12, 14, 22, 255 }, row = { 26, 30, 42, 255 }, rowAlt = { 22, 26, 36, 255 },
  rowHover = { 48, 58, 84, 255 }, rowSelected = { 70, 92, 60, 255 },
  track = { 30, 34, 46, 255 }, fill = { 96, 160, 220, 255 }, knob = { 235, 240, 250, 255 },
  good = { 130, 235, 140, 255 }, warn = { 255, 120, 110, 255 }, accent = { 90, 220, 255, 255 }
}

function ui.init(canvasName)
  S.canvas = widget.bindCanvas(canvasName or "canvas")
  S.size = S.canvas:size()
  S.active, S.queuedPress, S.queuedRelease = nil, nil, false
end

function ui.size() return S.size[1], S.size[2] end

-- to be called from the pane's canvasClickCallbacks handler
function ui.click(position, button, isDown)
  if button ~= 0 then return end
  if isDown then
    S.queuedPress = { position[1], position[2] }
  else
    S.queuedRelease = true
  end
end

local function events()
  if type(input) ~= "table" or not input.events then return {} end
  local ok, list = pcall(input.events)
  return ok and type(list) == "table" and list or {}
end

function ui.begin()
  local c = S.canvas
  c:clear()
  S.size = c:size()
  local m = c:mousePosition()
  S.mouse = { m[1], S.size[2] - m[2] }
  S.press = nil
  if S.queuedPress then
    S.press = { S.queuedPress[1], S.size[2] - S.queuedPress[2] }
    S.queuedPress = nil
  end
  S.released = S.queuedRelease
  S.queuedRelease = false
  S.wheel = 0
  for _, event in ipairs(events()) do
    if event.type == "MouseWheel" and event.data then
      S.wheel = S.wheel + ((event.data.mouseWheel or 0) > 0 and 1 or -1)
    elseif event.type == "MouseButtonUp" and event.data and event.data.mouseButton == "MouseLeft" then
      S.released = true     -- also catches a release outside the canvas
    end
  end
  S.time = S.time + 1
end

function ui.finish()
  if S.released then S.active = nil end
end

-- ------------------------------------------------------------------ primitives

local function inside(p, x, y, w, h)
  return p and p[1] >= x and p[1] < x + w and p[2] >= y and p[2] < y + h
end

function ui.hover(x, y, w, h) return inside(S.mouse, x, y, w, h) end
function ui.pressed(x, y, w, h) return inside(S.press, x, y, w, h) end
function ui.mouse() return S.mouse[1], S.mouse[2] end
function ui.wheel() return S.wheel end

function ui.rect(x, y, w, h, color)
  local H = S.size[2]
  S.canvas:drawRect({ x, H - y - h, x + w, H - y }, color)
end

function ui.frame(x, y, w, h, color)
  ui.rect(x, y, w, 1, color)
  ui.rect(x, y + h - 1, w, 1, color)
  ui.rect(x, y, 1, h, color)
  ui.rect(x + w - 1, y, 1, h, color)
end

-- opts: size (7), color, align "left" | "mid" | "right", wrap (px)
function ui.text(x, y, text, opts)
  opts = opts or {}
  S.canvas:drawText(tostring(text), {
    position = { x, S.size[2] - y },
    horizontalAnchor = opts.align or "left", verticalAnchor = "top",
    wrapWidth = opts.wrap
  }, opts.size or 7, opts.color or ui.colors.text)
end

function ui.image(path, x, y, scale)
  -- x, y = centre of the image
  pcall(S.canvas.drawImage, S.canvas, path, { x, S.size[2] - y }, scale or 1, { 255, 255, 255, 255 }, true)
end

-- ------------------------------------------------------------------ widgets

-- opts: enabled (true), active (false: highlighted), color, textColor, size
function ui.button(id, x, y, w, h, label, opts)
  opts = opts or {}
  local enabled = opts.enabled ~= false
  local hover = enabled and ui.hover(x, y, w, h)
  local color = opts.color or ui.colors.button
  if not enabled then color = ui.colors.buttonDisabled
  elseif opts.active then color = opts.activeColor or ui.colors.buttonActive
  elseif hover then color = ui.colors.buttonHover end
  ui.rect(x, y, w, h, color)
  ui.frame(x, y, w, h, hover and ui.colors.title or ui.colors.border)
  local size = opts.size or 7
  ui.text(x + w / 2, y + math.floor((h - size) / 2), label, {
    align = "mid", size = size,
    color = enabled and (opts.textColor or ui.colors.text) or ui.colors.dim
  })
  return enabled and ui.pressed(x, y, w, h) or false
end

-- label left, [ ON ] / [ OFF ] box right. Returns true when toggled this frame.
function ui.toggle(id, x, y, w, h, label, value, opts)
  opts = opts or {}
  local bw = opts.boxWidth or 28
  ui.text(x, y + math.floor((h - 7) / 2), label, { color = opts.textColor })
  return ui.button(id, x + w - bw, y, bw, h, value and "ON" or "OFF", {
    active = value, enabled = opts.enabled, textColor = value and ui.colors.good or ui.colors.dim
  })
end

-- Horizontal slider. Returns value, changed. opts: step, enabled
function ui.slider(id, x, y, w, h, value, min, max, opts)
  opts = opts or {}
  local enabled = opts.enabled ~= false
  if enabled and ui.pressed(x - 2, y, w + 4, h) then S.active = id end
  local changed = false
  if S.active == id then
    local t = math.max(0, math.min(1, (S.mouse[1] - x) / w))
    local v = min + t * (max - min)
    if opts.step and opts.step > 0 then v = math.floor(v / opts.step + 0.5) * opts.step end
    v = math.max(min, math.min(max, v))
    if v ~= value then value, changed = v, true end
  end
  local t = (max > min) and math.max(0, math.min(1, (value - min) / (max - min))) or 0
  local cy = y + math.floor(h / 2)
  ui.rect(x, cy - 1, w, 3, ui.colors.track)
  ui.rect(x, cy - 1, math.floor(w * t), 3, enabled and ui.colors.fill or ui.colors.border)
  if opts.mark then
    local mt = math.max(0, math.min(1, (opts.mark - min) / (max - min)))
    ui.rect(x + math.floor(w * mt), cy - 3, 1, 7, ui.colors.title)
  end
  local kx = x + math.floor(w * t) - 2
  ui.rect(kx, y + 1, 4, h - 2, (S.active == id or ui.hover(x - 2, y, w + 4, h)) and ui.colors.title or ui.colors.knob)
  return value, changed
end

-- Scrolling list frame. Draws the background and the scrollbar, handles wheel + drag.
-- Returns first (1-based index of the first visible row), visible (rows that fit).
-- The caller draws rows first .. first + visible - 1 at y + (i - first) * rowHeight,
-- width = w - 6 (scrollbar).
function ui.list(id, x, y, w, h, rowHeight, count)
  local visible = math.max(1, math.floor(h / rowHeight))
  local maxFirst = math.max(1, count - visible + 1)
  local first = math.max(1, math.min(maxFirst, S.scroll[id] or 1))
  ui.rect(x, y, w, h, ui.colors.panel)
  if ui.hover(x, y, w, h) and S.wheel ~= 0 then
    first = math.max(1, math.min(maxFirst, first - S.wheel * 3))
  end
  local bx = x + w - 5
  ui.rect(bx, y, 5, h, ui.colors.track)
  if count > visible then
    if ui.pressed(bx - 1, y, 7, h) then S.active = id end
    if S.active == id then
      local t = math.max(0, math.min(1, (S.mouse[2] - y) / h))
      first = math.max(1, math.min(maxFirst, math.floor(t * (count - visible) + 1.5)))
    end
    local kh = math.max(8, math.floor(h * visible / count))
    local ky = y + math.floor((h - kh) * (first - 1) / math.max(1, maxFirst - 1))
    ui.rect(bx, ky, 5, kh, S.active == id and ui.colors.title or ui.colors.border)
  end
  S.scroll[id] = first
  ui.frame(x, y, w, h, ui.colors.border)
  return first, visible
end

function ui.scrollTo(id, first) S.scroll[id] = first end

-- A list row: background + hover / selected state. Returns true when pressed.
function ui.row(x, y, w, h, index, selected)
  local hover = ui.hover(x, y, w, h)
  local color = selected and ui.colors.rowSelected or (hover and ui.colors.rowHover)
    or (index % 2 == 0 and ui.colors.rowAlt or ui.colors.row)
  ui.rect(x, y, w, h, color)
  return ui.pressed(x, y, w, h)
end

-- [-] value [+] stepper. Returns delta (-1, 0, 1).
function ui.stepper(id, x, y, w, h, text)
  local delta = 0
  if ui.button(id .. "-", x, y, h, h, "-") then delta = -1 end
  if ui.button(id .. "+", x + w - h, y, h, h, "+") then delta = 1 end
  ui.text(x + w / 2, y + math.floor((h - 7) / 2), text, { align = "mid" })
  return delta
end

function ui.separator(x, y, w)
  ui.rect(x, y, w, 1, ui.colors.border)
end
