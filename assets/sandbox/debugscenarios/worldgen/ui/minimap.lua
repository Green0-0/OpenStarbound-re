-- World Generation Testing: minimap pane.
--
-- Shows the whole world from its generation template (worldgen.renderMap,
-- rendered off-thread by the engine into the "runtime:" canvas image named by
-- worldgen.mapStatus().image; partial images appear while it renders),
-- optionally overlaid with the actually generated tiles of loaded sectors
-- (worldgen.renderLiveMap). Draws the camera rect; left click / drag moves the
-- camera (via scenario data "worldgen.cameraJump", applied by the host
-- script). Docked small at the top right; "+" or [M] enlarges it next to the
-- control panel.
--
-- Enlarged view: mouse wheel (or = / - / Keypad +- / PageUp / PageDown while
-- the cursor is over the map, or the + / - buttons) zooms around the cursor,
-- right or middle drag pans (X wraps around the world), "fit" shows the whole
-- world again. A zoomed view is re-rendered finer (down to 1 tile per pixel)
-- as a detail render of the visible region (status.detail), drawn over the
-- stretched overview once it arrives. While the cursor is over the enlarged
-- map, scenario data "worldgen.minimap.hover" holds a timestamp; the host
-- script then leaves wheel / key zoom to the map instead of the camera.

local function now() return sb.millisecondsSinceEpoch() end

local function cfg(name, default)
  local v = config.getParameter(name)
  if v == nil then return default end
  return v
end

local function color(name, default)
  local colors = config.getParameter("colors") or {}
  return colors[name] or default
end

local function uiScale()
  if pane and pane.scale then
    local ok, s = pcall(pane.scale)
    if ok and type(s) == "number" and s > 0 then return s end
  end
  if interface and interface.scale then
    local ok, s = pcall(interface.scale)
    if ok and type(s) == "number" and s > 0 then return s end
  end
  return 1
end

local function interfaceSize()
  local screen = camera.screenSize()
  local scale = uiScale()
  return {math.floor(screen[1] / scale), math.floor(screen[2] / scale)}
end

local function copyView(v)
  if not v then return nil end
  return {cx = v.cx, cy = v.cy, s = v.s}
end

-- ---------------------------------------------------------------------------
-- layout

local function legendHeight()
  if not self.large then return 0 end
  local legend = self.status and self.status.legend or {}
  local cols = math.max(1, math.floor((self.size[1] - 8) / cfg("legendColumnWidth", 112)))
  local rows = math.min(cfg("legendMaxRows", 5), math.ceil(#legend / cols))
  -- + one line of help text
  return (rows + 1) * 9 + 4
end

-- Map area inside the canvas: {x0, y0, x1, y1}
local function mapArea()
  local bar = cfg("barHeight", 13)
  local bottom = legendHeight()
  return {2, bottom + 2, self.size[1] - 2, self.size[2] - bar - 1}
end

local function layout(large)
  local size
  if large then
    local isz = interfaceSize()
    local left = 4
    if scenario.getData("worldgen.control.open") == true then
      left = cfg("controlPanelRight", 258)
    end
    if isz[1] - left - 4 < cfg("minLargeWidth", 300) then left = 4 end
    local maxSize = cfg("largeMaxSize", {1600, 1000})
    size = {math.min(maxSize[1], isz[1] - left - 4), math.min(maxSize[2], isz[2] - 8)}
  else
    size = cfg("smallSize", {220, 130})
  end
  pane.setAnchor("topRight")
  pane.setAnchorOffset({-4, -4})
  self.size = size
  pane.setSize(size)
  widget.setSize("map", size)

  local by = size[2] - 12
  widget.setPosition("closeBtn", {size[1] - 16, by})
  widget.setPosition("enlargeBtn", {size[1] - 32, by})
  widget.setPosition("shrinkBtn", {size[1] - 48, by})
  widget.setPosition("fitBtn", {size[1] - 80, by})
  widget.setPosition("zoomOutBtn", {size[1] - 96, by})
  widget.setPosition("zoomInBtn", {size[1] - 112, by})
  widget.setVisible("enlargeBtn", not large)
  for _, w in ipairs({"shrinkBtn", "fitBtn", "zoomOutBtn", "zoomInBtn"}) do
    widget.setVisible(w, large)
  end
  widget.setPosition("info", {3, size[2] - 10})
  self.large = large
  if not large then
    self.view = nil
    self.panning = nil
  end
end

-- ---------------------------------------------------------------------------
-- view: centre (world tiles) and scale (canvas px per tile); nil = fit

local function worldSize()
  local s = self.status
  if s and s.worldSize then return s.worldSize[1], s.worldSize[2] end
  return nil
end

local function fitScale()
  local W, H = worldSize()
  local a = mapArea()
  return math.min((a[3] - a[1]) / W, (a[4] - a[2]) / H)
end

local function maxScale()
  return math.max(fitScale(), cfg("maxScreenPixelsPerTile", 8) / uiScale())
end

-- The effective view, clamped.
local function currentView()
  local W, H = worldSize()
  if not W then return nil end
  local a = mapArea()
  local aw, ah = a[3] - a[1], a[4] - a[2]
  if aw <= 4 or ah <= 4 then return nil end
  local fit = fitScale()
  local v = self.view
  if not self.large or not v or v.s <= fit * 1.0001 then
    return {cx = W / 2, cy = H / 2, s = fit, fit = true}
  end
  local r = {cx = v.cx, cy = v.cy, s = math.min(v.s, maxScale())}
  if W * r.s <= aw then r.cx = W / 2 else r.cx = r.cx % W end
  local halfH = ah / (2 * r.s)
  if H <= 2 * halfH then
    r.cy = H / 2
  else
    r.cy = math.max(halfH, math.min(H - halfH, r.cy))
  end
  return r
end

local function wraps(v)
  local W = worldSize()
  local a = mapArea()
  return W * v.s > (a[3] - a[1]) + 0.5
end

local function worldToCanvas(v, p)
  local a = mapArea()
  return {(a[1] + a[3]) / 2 + (p[1] - v.cx) * v.s, (a[2] + a[4]) / 2 + (p[2] - v.cy) * v.s}
end

local function canvasToWorld(v, p)
  local a = mapArea()
  return {v.cx + (p[1] - (a[1] + a[3]) / 2) / v.s, v.cy + (p[2] - (a[2] + a[4]) / 2) / v.s}
end

-- Visible world rect {x0, y0, x1, y1} (x unwrapped around v.cx, y clipped).
local function visibleWorld(v)
  local W, H = worldSize()
  local a = mapArea()
  local hw, hh = (a[3] - a[1]) / (2 * v.s), (a[4] - a[2]) / (2 * v.s)
  local r = {v.cx - hw, math.max(0, v.cy - hh), v.cx + hw, math.min(H, v.cy + hh)}
  if not wraps(v) then
    r[1] = math.max(0, r[1])
    r[3] = math.min(W, r[3])
  end
  return r
end

local function clipRect(a, b)
  local r = {math.max(a[1], b[1]), math.max(a[2], b[2]), math.min(a[3], b[3]), math.min(a[4], b[4])}
  if r[3] <= r[1] or r[4] <= r[2] then return nil end
  return r
end

local function inside(p, r)
  return p[1] >= r[1] and p[1] <= r[3] and p[2] >= r[2] and p[2] <= r[4]
end

local function setView(v)
  local old = self.view
  self.view = v
  local cur = currentView()
  if cur and cur.fit then self.view = nil end
  if (old == nil) ~= (self.view == nil) or (old and self.view and (old.cx ~= self.view.cx or old.cy ~= self.view.cy or old.s ~= self.view.s)) then
    self.viewChangedAt = now()
  end
end

-- Zooms by 'factor' keeping the world point under canvas point 'p' fixed.
local function zoomAt(p, factor)
  if not self.large then return end
  local v = currentView()
  if not v then return end
  local w = canvasToWorld(v, p)
  local s = math.max(fitScale(), math.min(maxScale(), v.s * factor))
  local a = mapArea()
  setView({
    cx = w[1] - (p[1] - (a[1] + a[3]) / 2) / s,
    cy = w[2] - (p[2] - (a[2] + a[4]) / 2) / s,
    s = s
  })
  -- store the clamped values
  local c = currentView()
  if c and not c.fit then self.view = {cx = c.cx, cy = c.cy, s = c.s} end
end

local function areaCentre()
  local a = mapArea()
  return {(a[1] + a[3]) / 2, (a[2] + a[4]) / 2}
end

-- ---------------------------------------------------------------------------
-- drawing

local function drawRectOutline(r, c, width)
  self.canvas:drawLine({r[1], r[2]}, {r[3], r[2]}, c, width)
  self.canvas:drawLine({r[3], r[2]}, {r[3], r[4]}, c, width)
  self.canvas:drawLine({r[3], r[4]}, {r[1], r[4]}, c, width)
  self.canvas:drawLine({r[1], r[4]}, {r[1], r[2]}, c, width)
end

-- Draws a runtime image covering the world tile rect 'region' (one pixel per
-- 'step' tiles) wherever it is visible, repeating it every world width.
local function drawLayer(v, image, region, imageSize, step)
  if not image or not region or not imageSize or not step or step <= 0 then return end
  local W, H = worldSize()
  local vis = visibleWorld(v)
  local x0 = region[1]
  local x1 = math.min(region[3], region[1] + W)
  local y0 = math.max(0, region[2])
  local y1 = math.min(H, region[4])
  local shifts = {0}
  if wraps(v) then shifts = {-2 * W, -W, 0, W, 2 * W} end
  for _, k in ipairs(shifts) do
    local r = clipRect({x0 + k, y0, x1 + k, y1}, vis)
    if r then
      local tex = {(r[1] - k - region[1]) / step, (r[2] - region[2]) / step, (r[3] - k - region[1]) / step, (r[4] - region[2]) / step}
      local a = worldToCanvas(v, {r[1], r[2]})
      local b = worldToCanvas(v, {r[3], r[4]})
      self.canvas:drawImageRect(image, tex, {a[1], a[2], b[1], b[2]}, {255, 255, 255, 255})
    end
  end
end

local function drawCameraRect(v)
  local W = worldSize()
  local area = mapArea()
  local clip = area
  if not wraps(v) then
    local a = worldToCanvas(v, {0, 0})
    local b = worldToCanvas(v, {worldSize()})
    clip = clipRect(area, {a[1], a[2], b[1], b[2]}) or area
  end
  local screen = camera.worldScreenRect()
  local width = screen[3] - screen[1]
  local minX = screen[1] % W
  for _, k in ipairs({-2 * W, -W, 0, W}) do
    local x = minX + k
    -- bring the rect near the view centre
    local a = worldToCanvas(v, {x, screen[2]})
    local b = worldToCanvas(v, {x + width, screen[4]})
    local r = clipRect({a[1], a[2], b[1], b[2]}, clip)
    if r then drawRectOutline(r, color("camera", {255, 255, 80, 255}), 1) end
  end
end

local function drawLayerLines(v)
  if not self.large or not self.layers then return end
  local area = mapArea()
  for _, layer in ipairs(self.layers) do
    local y = worldToCanvas(v, {0, layer.minHeight or 0})[2]
    if (layer.minHeight or 0) > 0 and y > area[2] + 1 and y < area[4] - 1 then
      self.canvas:drawLine({area[1], y}, {area[3], y}, color("layerLine", {140, 160, 200, 70}), 1)
      self.canvas:drawText(tostring(layer.name),
        {position = {area[1] + 2, y + 1}, horizontalAnchor = "left", verticalAnchor = "bottom"}, 6,
        color("layerText", {150, 165, 200, 255}))
    end
  end
end

local function drawLegend()
  if not self.large then return end
  local h = legendHeight()
  local w = self.size[1]
  local c = self.canvas
  c:drawRect({1, 1, w - 1, h}, color("legend", {12, 14, 22, 255}))
  c:drawLine({1, h}, {w - 1, h}, color("border", {90, 110, 150, 230}), 1)
  local legend = self.status and self.status.legend or {}
  local colW = cfg("legendColumnWidth", 112)
  local cols = math.max(1, math.floor((w - 8) / colW))
  local rows = math.min(cfg("legendMaxRows", 5), math.ceil(#legend / cols))
  local maxChars = math.max(4, math.floor((colW - 12) / 4))
  for i, entry in ipairs(legend) do
    local col = (i - 1) % cols
    local row = math.floor((i - 1) / cols)
    if row >= rows then break end
    local x = 5 + col * colW
    local y = h - 10 - row * 9
    c:drawRect({x, y, x + 6, y + 6}, entry.color)
    c:drawText(tostring(entry.name),
      {position = {x + 9, y - 1}, horizontalAnchor = "left", verticalAnchor = "bottom", charLimit = maxChars},
      7, {235, 235, 235, 255})
  end
  local help = "wheel / = - : zoom   right/middle drag: pan   left: move camera"
  if w >= 600 then
    help = help .. "      map = generation template (no dungeons); Live adds loaded sectors"
  end
  c:drawText(help, {position = {5, 2}, horizontalAnchor = "left", verticalAnchor = "bottom"}, 7, {150, 160, 185, 255})
end

-- Whether the detail image can be drawn for the current overview.
local function detailUsable()
  local d = self.status and self.status.detail
  if not d or not d.hasImage or not d.region or not d.step then return false end
  if d.mode ~= self.status.mode then return false end
  if not d.worldSize or not self.status.worldSize then return false end
  return d.worldSize[1] == self.status.worldSize[1] and d.worldSize[2] == self.status.worldSize[2]
    and d.step < (self.status.step or 1)
end

local function render()
  local c = self.canvas
  c:clear()
  local size = self.size
  c:drawRect({0, 0, size[1], size[2]}, self.large and color("backdropLarge", {8, 10, 18, 250}) or color("backdropSmall", {8, 10, 18, 225}))
  local bar = cfg("barHeight", 13)
  c:drawRect({1, size[2] - bar, size[1] - 1, size[2] - 1}, color("bar", {26, 34, 56, 255}))

  local status = self.status
  local v = currentView()
  if v and status and status.hasImage then
    local area = mapArea()
    -- sky
    local wa = worldToCanvas(v, {0, 0})
    local wb = worldToCanvas(v, {worldSize()})
    local sky = wraps(v) and clipRect({area[1], wa[2], area[3], wb[2]}, area) or clipRect({wa[1], wa[2], wb[1], wb[2]}, area)
    if sky then c:drawRect(sky, color("sky", {18, 24, 40, 255})) end

    drawLayer(v, status.image, status.region or {0, 0, status.imageSize[1] * status.step, status.imageSize[2] * status.step},
      status.imageSize, status.step)
    if self.large and not v.fit and detailUsable() then
      local d = status.detail
      drawLayer(v, d.image, d.region, d.imageSize, d.step)
    end
    if scenario.getData("worldgen.live") and self.live then
      drawLayer(v, self.live.image, self.live.region, self.live.imageSize, self.live.step)
    end
    drawLayerLines(v)
    drawCameraRect(v)
    drawRectOutline(area, {60, 70, 90, 255}, 1)
  end
  drawLegend()
  drawRectOutline({0, 0, size[1], size[2]}, color("border", {90, 110, 150, 230}), 1)
end

local function infoText()
  local s = self.status
  if not s or (s.state == "none" and not s.hasImage) then return "no map yet (Generate)" end
  local text
  if s.state == "rendering" then
    text = string.format("rendering %s map %d%%", tostring(s.mode or ""), math.floor((s.progress or 0) * 100))
  elseif s.state == "error" then
    return "^red;map failed: " .. tostring(s.error)
  else
    text = string.format("%s, %d tiles/px", tostring(s.mode), s.step or 0)
    if self.large and s.milliseconds then
      text = text .. string.format(" (%.1fs)", s.milliseconds / 1000)
    end
  end
  if self.large then
    local v = currentView()
    if v and not v.fit then
      text = text .. string.format("  zoom %.1fx", v.s / fitScale())
      local d = s.detail
      if d and d.state == "rendering" then
        text = text .. string.format("  detail %d%%", math.floor((d.progress or 0) * 100))
      elseif d and d.state == "error" then
        text = text .. "  ^red;detail failed: " .. tostring(d.error) .. "^reset;"
      elseif detailUsable() then
        text = text .. string.format("  detail %d tiles/px", d.step)
      end
    end
  end
  return text
end

-- ---------------------------------------------------------------------------
-- detail renders of the zoomed view

local function desiredDetail(v)
  local status = self.status
  local W, H = worldSize()
  local vis = visibleWorld(v)
  local vw, vh = vis[3] - vis[1], vis[4] - vis[2]
  local m = cfg("detailMargin", 0.15)
  local region = {vis[1] - vw * m, math.max(0, vis[2] - vh * m), vis[3] + vw * m, math.min(H, vis[4] + vh * m)}
  if region[3] - region[1] > W then region[3] = region[1] + W end
  region = {math.floor(region[1]), math.floor(region[2]), math.ceil(region[3]), math.ceil(region[4])}
  local step = math.max(1, math.floor(1 / (v.s * uiScale())))
  local tiles = (region[3] - region[1]) * (region[4] - region[2])
  local maxSamples = cfg("detailMaxSamples", 1200000)
  step = math.max(step, math.ceil(math.sqrt(tiles / maxSamples)))
  if step >= (status.step or 1) then return nil end
  return {region = region, step = step}
end

-- Does the request 'req' cover the visible world rect at the wanted step?
local function covers(req, want, v)
  if not req or req.step ~= want.step or req.mode ~= self.status.mode or req.overviewId ~= self.status.id then return false end
  local W = worldSize()
  local vis = visibleWorld(v)
  for _, k in ipairs({-W, 0, W}) do
    local r = req.region
    if r[1] + k <= vis[1] + 0.5 and r[3] + k >= vis[3] - 0.5 and r[2] <= vis[2] + 0.5 and r[4] >= vis[4] - 0.5 then
      return true
    end
  end
  return false
end

local function updateDetail()
  if not self.large or not self.status or not self.status.hasImage then return end
  if self.status.state == "rendering" then return end
  local v = currentView()
  if not v or v.fit then return end
  if now() - (self.viewChangedAt or 0) < cfg("detailDelay", 0.25) * 1000 then return end
  local want = desiredDetail(v)
  if not want then return end
  if covers(self.detailRequest, want, v) then return end
  local result = worldgen.renderMap({
    region = want.region,
    step = want.step,
    mode = self.status.mode,
    samples = 1,
    background = color("sky", {18, 24, 40, 255})
  })
  -- Remember failures too, so a failing request is not repeated every frame.
  self.detailRequest = {region = want.region, step = want.step, mode = self.status.mode, overviewId = self.status.id}
  if not result.ok then sb.logWarn("worldgen minimap: detail render failed: %s", tostring(result.error)) end
  self.liveTimer = 0
end

-- ---------------------------------------------------------------------------
-- live overlay

local function updateLive(dt)
  if not scenario.getData("worldgen.live") or not self.status or not self.status.step then
    self.live = nil
    return
  end
  self.liveTimer = (self.liveTimer or 0) - dt
  if self.liveTimer > 0 then return end
  self.liveTimer = (scenario.config().map or {}).liveInterval or 2.0
  local current = worldgen.currentWorld()
  if not (current and current.inGeneratedWorld) then
    self.live = nil
    return
  end
  local opts = {step = self.status.step, mode = self.status.mode}
  local v = currentView()
  if self.large and v and not v.fit and detailUsable() then
    -- live tiles of the visible area at the detail resolution
    local vis = visibleWorld(v)
    opts.step = self.status.detail.step
    opts.region = {math.floor(vis[1]), math.floor(vis[2]), math.ceil(vis[3]), math.ceil(vis[4])}
  end
  local result = worldgen.renderLiveMap(opts)
  if result.ok then self.live = result else self.live = nil end
end

-- ---------------------------------------------------------------------------
-- input

local function jumpTo(canvasPos)
  local v = currentView()
  if not v then return end
  local area = mapArea()
  if not inside(canvasPos, area) then return end
  local W, H = worldSize()
  local pos = canvasToWorld(v, canvasPos)
  if not wraps(v) and (pos[1] < 0 or pos[1] > W) then return end
  if pos[2] < 0 or pos[2] > H then return end
  pos[1] = pos[1] % W
  self.jumpId = (self.jumpId or 0) + 1
  scenario.setData("worldgen.cameraJump", {id = string.format("%d-%d", now(), self.jumpId), pos = pos})
end

local function hovering()
  if not self.large then return false end
  local mouse = input.mousePosition()
  local scale = uiScale()
  local p = {math.floor(mouse[1] / scale), math.floor(mouse[2] / scale)}
  return widget.inMember("map", p) == true
end

local function mouseButtonReleased(name)
  for _, event in ipairs(input.events()) do
    if event.type == "MouseButtonUp" and event.data and event.data.mouseButton == name then
      return true
    end
  end
  return false
end

local function pressed(...)
  for _, key in ipairs({...}) do
    if input.keyDown(key) then return true end
  end
  return false
end

local function handleInput()
  local mouse = self.canvas:mousePosition()

  -- Wheel and keys zoom the map while the cursor is over the enlarged map.
  self.hover = hovering()
  if self.hover then
    scenario.setData("worldgen.minimap.hover", now())
    local factor = cfg("zoomFactor", 1.5)
    for _, event in ipairs(input.events()) do
      if event.type == "MouseWheel" and event.data then
        zoomAt(mouse, (event.data.mouseWheel or 0) > 0 and factor or 1 / factor)
      end
    end
    if not scenario.inputFocus() then
      if pressed("=", "Keypad +", "PageUp") then zoomAt(mouse, factor) end
      if pressed("-", "Keypad -", "PageDown") then zoomAt(mouse, 1 / factor) end
    end
  end

  -- Left drag moves the camera.
  if self.dragging then
    if mouseButtonReleased("MouseLeft") then
      self.dragging = false
    else
      jumpTo(mouse)
    end
  end

  -- Right / middle drag pans the enlarged map.
  local p = self.panning
  if p then
    if mouseButtonReleased(p.buttonName) then
      self.panning = nil
    else
      local dx, dy = mouse[1] - p.start[1], mouse[2] - p.start[2]
      if dx ~= 0 or dy ~= 0 then
        setView({cx = p.view.cx - dx / p.view.s, cy = p.view.cy - dy / p.view.s, s = p.view.s})
        local c = currentView()
        if c and not c.fit then self.view = {cx = c.cx, cy = c.cy, s = c.s} end
      end
    end
  end
end

-- ---------------------------------------------------------------------------

function init()
  if scenario then scenario.setData("worldgen.minimap.open", true) end
  self.canvas = widget.bindCanvas("map")
  self.status = nil
  self.dragging = false
  self.liveTimer = 0
  self.size = cfg("smallSize", {220, 130})
  if not worldgen or not scenario then
    layout(false)
    widget.setText("info", "^red;worldgen binding missing")
    return
  end
  layout(scenario.getData("worldgen.minimap.large") == true)
end

function update(dt)
  if not worldgen or not scenario then return end

  if scenario.getData("worldgen.minimap.wanted") == false then
    pane.dismiss()
    return
  end

  -- Re-layout on toggle, screen / interface scale change or control panel open / close.
  local large = scenario.getData("worldgen.minimap.large") == true
  local isz = interfaceSize()
  local key = string.format("%s %d %d %s", tostring(large), isz[1], isz[2], tostring(scenario.getData("worldgen.control.open") == true))
  if key ~= self.layoutKeyFull then
    layout(large)
    self.layoutKeyFull = key
  end

  local previous = self.status
  self.status = worldgen.mapStatus()
  local s = self.status
  -- Another world (or its first map): back to the whole-world view.
  if previous and s.worldSize and previous.worldSize
      and (previous.worldSize[1] ~= s.worldSize[1] or previous.worldSize[2] ~= s.worldSize[2]) then
    self.view = nil
    self.detailRequest = nil
  end
  if s.id ~= self.layersFor then
    self.layersFor = s.id
    local current = worldgen.currentWorld()
    self.layers = current and current.summary and current.summary.layers or nil
  end

  if s.worldSize then
    handleInput()
    updateDetail()
    updateLive(dt)
  end

  widget.setText("info", infoText())
  render()
end

function uninit()
  if scenario then
    scenario.setData("worldgen.minimap.open", false)
    scenario.setData("worldgen.minimap.hover", nil)
  end
end

function mapClick(position, button, isButtonDown)
  if not self.status or not self.status.worldSize then return end
  if button == 0 then
    if isButtonDown then
      self.dragging = true
      jumpTo(position)
    else
      self.dragging = false
    end
  elseif button == 1 or button == 2 then
    local name = button == 1 and "MouseMiddle" or "MouseRight"
    if not self.large then
      -- small map: right click enlarges
      if button == 2 and isButtonDown then toggleLarge() end
      return
    end
    if isButtonDown then
      local v = currentView()
      if v and not v.fit then
        self.panning = {buttonName = name, start = position, view = copyView(v)}
      end
    elseif self.panning and self.panning.buttonName == name then
      self.panning = nil
    end
  end
end

function toggleLarge()
  scenario.setData("worldgen.minimap.large", not (scenario.getData("worldgen.minimap.large") == true))
end

function closeMinimap()
  scenario.setData("worldgen.minimap.large", false)
  scenario.setData("worldgen.minimap.wanted", false)
end

function zoomIn()
  zoomAt(areaCentre(), cfg("zoomFactor", 1.5))
end

function zoomOut()
  zoomAt(areaCentre(), 1 / cfg("zoomFactor", 1.5))
end

function zoomFit()
  setView(nil)
  self.panning = nil
end
