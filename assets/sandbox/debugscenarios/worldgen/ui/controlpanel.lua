-- World Generation Testing: docked control panel.
--
-- Everything shown comes from the loaded assets through the `worldgen`
-- binding (worldgen.options(category)); the parameter editor browses the
-- engine's stored VisitableWorldParameters JSON generically, so any field can
-- be edited without the panel knowing the parameter structure.

local LIST = "listArea.items"

-- ---------------------------------------------------------------------------
-- helpers

local function now() return sb.millisecondsSinceEpoch() end

local function status(text, color)
  self.statusText = text or ""
  widget.setText("status", (color and ("^" .. color .. ";") or "") .. self.statusText)
end

local function isArray(t)
  local mt = getmetatable(t)
  if mt and mt.__typehint then return mt.__typehint == 1 end
  return #t > 0
end

local function nullKeys(t)
  local mt = getmetatable(t)
  local keys = {}
  if mt and type(mt.__nils) == "table" then
    for k, _ in pairs(mt.__nils) do keys[#keys + 1] = k end
  end
  return keys
end

local function copyPath(path, extra)
  local p = {}
  for i, k in ipairs(path) do p[i] = k end
  if extra ~= nil then p[#p + 1] = extra end
  return p
end

local function getAt(root, path)
  local node = root
  for _, k in ipairs(path) do
    if type(node) ~= "table" then return nil end
    node = node[k]
  end
  return node
end

local function pathText(path)
  if #path == 0 then return "/" end
  local parts = {}
  for _, k in ipairs(path) do parts[#parts + 1] = tostring(k) end
  return "/" .. table.concat(parts, "/")
end

local function truncate(s, n)
  if #s > n then return s:sub(1, n - 3) .. "..." end
  return s
end

local function preview(value)
  local t = type(value)
  if t == "nil" then return "null" end
  if t == "string" then return '"' .. value .. '"' end
  if t == "table" then
    if isArray(value) then return "[" .. #value .. " items]" end
    local n = 0
    for _ in pairs(value) do n = n + 1 end
    return "{" .. n .. " keys}"
  end
  return tostring(value)
end

local function firstExisting(options, preferred)
  local set = {}
  for _, o in ipairs(options) do set[o] = true end
  if type(preferred) == "string" then preferred = {preferred} end
  for _, p in ipairs(preferred or {}) do
    if set[p] then return p end
  end
  return options[1]
end

local function indexOf(list, value)
  for i, v in ipairs(list) do
    if v == value then return i end
  end
  return nil
end

-- Bare words are taken as strings so typing a biome name needs no quotes.
local function parseValue(text)
  local ok, value = pcall(sb.parseJson, text)
  if ok then return value, true end
  return text, false
end

-- Options of the whole-world map (worldgen.renderMap), from the scenario's "map" config.
local function mapOptions()
  local mapCfg = self.cfg.map or {}
  return {
    mode = self.mapMode,
    maxWidth = mapCfg.maxWidth or 1024,
    maxHeight = mapCfg.maxHeight or 512,
    samples = mapCfg.samples or 1,
    threads = mapCfg.threads or 0
  }
end

local function saveSelection()
  scenario.setData("worldgen.control.selection", {
    kind = self.kind, planetType = self.planetType, planetSize = self.planetSize,
    dungeonWorld = self.dungeonWorld, seedText = self.seedText, overridesText = self.overridesText,
    params = self.params, paramsSeed = self.paramsSeed, path = self.path, mapMode = self.mapMode
  })
end

-- ---------------------------------------------------------------------------
-- option selection rows

local function typeCategory()
  return self.kind == "floatingdungeon" and "dungeonWorlds" or "planetTypes"
end

local function refreshSelectionButtons()
  widget.setText("kindBtn", self.kind or "?")
  if self.kind == "terrestrial" then
    widget.setText("typeBtn", self.planetType or "?")
    widget.setText("sizeBtn", self.planetSize or "?")
  elseif self.kind == "floatingdungeon" then
    widget.setText("typeBtn", self.dungeonWorld or "?")
    widget.setText("sizeBtn", "-")
  else
    widget.setText("typeBtn", "-")
    widget.setText("sizeBtn", "-")
  end
  local typeEnabled = self.kind ~= "asteroids"
  local sizeEnabled = self.kind == "terrestrial"
  for _, w in ipairs({"typePrev", "typeBtn", "typeNext"}) do widget.setButtonEnabled(w, typeEnabled) end
  for _, w in ipairs({"sizePrev", "sizeBtn", "sizeNext"}) do widget.setButtonEnabled(w, sizeEnabled) end
  widget.setText("mapModeBtn", self.mapMode)
  widget.setText("liveBtn", scenario.getData("worldgen.live") and "Live: on" or "Live: off")
end

local function currentTypeValue()
  return self.kind == "floatingdungeon" and self.dungeonWorld or self.planetType
end

local function setTypeValue(v)
  if self.kind == "floatingdungeon" then self.dungeonWorld = v else self.planetType = v end
end

local function cycle(category, current, delta)
  local options = worldgen.options(category)
  if #options == 0 then return current end
  local i = indexOf(options, current) or 0
  i = ((i - 1 + delta) % #options) + 1
  return options[i]
end

-- ---------------------------------------------------------------------------
-- the list: parameter tree, option picker or category browser

local function addRow(text, data)
  local item = widget.addListItem(LIST)
  widget.setText(LIST .. "." .. item .. ".label", text)
  widget.setData(LIST .. "." .. item, data)
end

local function showParams()
  self.listMode = "params"
  widget.clearListItems(LIST)
  widget.setText("pathLabel", truncate("params " .. pathText(self.path), 48))
  local node = getAt(self.params, self.path)
  if type(node) ~= "table" then
    if not self.params then addRow("^gray;(no parameters: press Defaults)", {}) end
    return
  end
  local rows = {}
  if isArray(node) then
    for i = 1, #node do rows[#rows + 1] = {key = i, value = node[i]} end
  else
    local keys = {}
    for k, _ in pairs(node) do keys[#keys + 1] = k end
    for _, k in ipairs(nullKeys(node)) do if node[k] == nil then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do rows[#rows + 1] = {key = k, value = node[k]} end
  end
  for _, row in ipairs(rows) do
    local container = type(row.value) == "table"
    local text = (container and "^#9fd0ff;" or "^#ffffff;") .. tostring(row.key) .. "^#808a9a;: " .. truncate(preview(row.value), 46)
    addRow(text, {kind = "param", key = row.key})
  end
end

local function showOptions(category, purpose)
  self.listMode = "options"
  self.optionPurpose = purpose
  widget.clearListItems(LIST)
  local options = worldgen.options(category)
  widget.setText("pathLabel", truncate(category .. " (" .. #options .. ")  [Up] = back", 48))
  for _, o in ipairs(options) do
    addRow(o, {kind = "option", value = o, category = category})
  end
end

local function showCategories()
  self.listMode = "categories"
  widget.clearListItems(LIST)
  widget.setText("pathLabel", "option sources  [Up] = back")
  for _, c in ipairs(worldgen.optionCategories()) do
    addRow("^#9fd0ff;" .. c, {kind = "category", category = c})
  end
end

local function hintCategory(path)
  local hints = self.cfg.fieldOptions or {}
  for i = #path, 1, -1 do
    local k = path[i]
    if type(k) == "string" and hints[k] then return hints[k] end
  end
  return nil
end

local function selectField(path)
  self.selectedPath = path
  local value = getAt(self.params, path)
  local text = sb.printJson(value)
  if #text > 4000 then text = "" end
  self.valueText = text
  widget.setText("valueBox", text)
  local hint = hintCategory(path)
  widget.setText("fieldLabel", truncate(pathText(path), 34) .. (hint and ("  ^#9fd0ff;[" .. hint .. "]") or ""))
end

-- ---------------------------------------------------------------------------
-- parameters

local function buildDefaults(keepPath)
  local seedText = self.seedText or ""
  local spec = {kind = self.kind, planetType = self.planetType, planetSize = self.planetSize,
    dungeonWorld = self.dungeonWorld}
  if seedText ~= "" then spec.seed = seedText end
  local result = worldgen.defaultParameters(spec)
  if not result.ok then
    status("Defaults failed: " .. tostring(result.error), "red")
    return false
  end
  self.params = result.parameters
  self.paramsSeed = result.seed
  if seedText == "" then
    self.seedText = tostring(result.seed)
    widget.setText("seedBox", self.seedText)
  end
  if not keepPath or type(getAt(self.params, self.path)) ~= "table" then self.path = {} end
  self.selectedPath = nil
  widget.setText("fieldLabel", "select a field")
  showParams()
  saveSelection()
  status(string.format("Default parameters for %s %s (seed %s). Edit, then GENERATE.",
    self.kind, self.kind == "terrestrial" and (self.planetType .. "/" .. self.planetSize) or (currentTypeValue() or ""),
    tostring(self.paramsSeed)))
  return true
end

local function overrides()
  local text = self.overridesText or ""
  if text:match("^%s*$") then return nil, true end
  local ok, value = pcall(sb.parseJson, text)
  if not ok or type(value) ~= "table" then return nil, false end
  return value, true
end

local function seedValue()
  local text = self.seedText or ""
  if text:match("^%s*$") then return self.paramsSeed end
  return text
end

local function summaryText(summary)
  if not summary then return "" end
  local s = string.format("%s, %dx%d, threat %.1f, gravity %.0f",
    tostring(summary.typeName), summary.worldSize[1], summary.worldSize[2], summary.threatLevel or 0, summary.gravity or 0)
  if summary.primaryBiome then s = s .. ", " .. summary.primaryBiome end
  return s
end

-- ---------------------------------------------------------------------------
-- lifecycle

function init()
  if scenario then scenario.setData("worldgen.control.open", true) end
  self.cfg = scenario and scenario.config() or {}
  if not worldgen then
    status("The worldgen binding is missing (scenario 'bindings').", "red")
    return
  end

  self.mapMode = "terrain"
  local sel = scenario.getData("worldgen.control.selection")
  local defaults = self.cfg.defaults or {}
  if sel then
    for k, v in pairs(sel) do self[k] = v end
  else
    self.kind = firstExisting(worldgen.options("worldKinds"), defaults.kind)
    self.planetType = firstExisting(worldgen.options("planetTypes"), defaults.planetType)
    self.planetSize = firstExisting(worldgen.options("planetSizes"), defaults.planetSize)
    self.dungeonWorld = firstExisting(worldgen.options("dungeonWorlds"), defaults.dungeonWorld)
    self.seedText = ""
    self.overridesText = ""
    self.path = {}
  end
  self.path = self.path or {}
  widget.setText("seedBox", self.seedText or "")
  widget.setText("overridesBox", self.overridesText or "")
  refreshSelectionButtons()

  if not self.params then
    buildDefaults(false)
  else
    showParams()
    status("Ready.")
  end

  if self.cfg.autoGenerate and not scenario.getData("worldgen.autoGenerated") and not worldgen.currentWorld() then
    scenario.setData("worldgen.autoGenerated", true)
    generateWorld()
  end
end

function update(dt)

  -- Generation / warp progress.
  local current = worldgen.currentWorld()
  if current and self.pendingGeneration == current.generation then
    if current.inGeneratedWorld then
      self.pendingGeneration = nil
      status("Arrived in " .. current.worldId .. ". " .. summaryText(current.summary) ..
        "\nMap: template only (no dungeons / microdungeons); use Live for generated sectors.")
    elseif now() - (self.generateStarted or now()) > 60000 then
      self.pendingGeneration = nil
      status("Warp did not complete after 60 s; check the log (world creation may have failed).", "red")
    end
  end
end

function uninit()
  if scenario then scenario.setData("worldgen.control.open", false) end
end

-- ---------------------------------------------------------------------------
-- widget callbacks

function blurTextbox(name)
  widget.blur(name)
end

function kindNext()
  self.kind = cycle("worldKinds", self.kind, 1)
  refreshSelectionButtons()
  buildDefaults(false)
end

function typePrev()
  setTypeValue(cycle(typeCategory(), currentTypeValue(), -1))
  refreshSelectionButtons()
  buildDefaults(true)
end

function typeNext()
  setTypeValue(cycle(typeCategory(), currentTypeValue(), 1))
  refreshSelectionButtons()
  buildDefaults(true)
end

function typeBrowse()
  showOptions(typeCategory(), "type")
end

function sizePrev()
  self.planetSize = cycle("planetSizes", self.planetSize, -1)
  refreshSelectionButtons()
  buildDefaults(true)
end

function sizeNext()
  self.planetSize = cycle("planetSizes", self.planetSize, 1)
  refreshSelectionButtons()
  buildDefaults(true)
end

function sizeBrowse()
  showOptions("planetSizes", "size")
end

function seedChanged()
  self.seedText = widget.getText("seedBox")
end

function seedEntered()
  self.seedText = widget.getText("seedBox")
  widget.blur("seedBox")
  buildDefaults(true)
end

function seedRandom()
  self.seedText = tostring(worldgen.randomSeed())
  widget.setText("seedBox", self.seedText)
  buildDefaults(true)
end

function rebuildDefaults()
  buildDefaults(true)
end

function validateParams()
  if not self.params then return status("No parameters.", "red") end
  local ov, ok = overrides()
  if not ok then return status("Overrides are not a JSON object.", "red") end
  local result = worldgen.validate(self.params, ov, seedValue())
  if result.ok then
    status("Valid: " .. summaryText(result.summary), "green")
  else
    status("Invalid: " .. tostring(result.error), "red")
  end
end

function generateWorld()
  if not self.params then
    if not buildDefaults(false) then return end
  end
  local ov, ok = overrides()
  if not ok then return status("Overrides are not a JSON object; fix or Clear them.", "red") end
  local result = worldgen.generate({
    parameters = self.params,
    overrides = ov,
    seed = seedValue(),
    spawningEnabled = self.cfg.spawningEnabled or false
  })
  if not result.ok then
    return status("Generate failed: " .. tostring(result.error), "red")
  end
  self.pendingGeneration = result.generation
  self.generateStarted = now()
  status("Generating " .. result.worldId .. " ... " .. summaryText(result.summary))
  worldgen.renderMap(mapOptions())
  saveSelection()
end

function pathUp()
  if self.listMode ~= "params" then
    showParams()
    return
  end
  if #self.path > 0 then
    table.remove(self.path)
    showParams()
    selectField(copyPath(self.path))
    saveSelection()
  end
end

function browseCategories()
  showCategories()
end

function onListSelect()
  local selected = widget.getListSelected(LIST)
  if not selected then return end
  local data = widget.getData(LIST .. "." .. selected)
  if type(data) ~= "table" then return end

  if data.kind == "param" then
    local path = copyPath(self.path, data.key)
    local value = getAt(self.params, path)
    if type(value) == "table" then
      self.path = path
      showParams()
      saveSelection()
    end
    selectField(path)

  elseif data.kind == "category" then
    showOptions(data.category, "browse")

  elseif data.kind == "option" then
    local purpose = self.optionPurpose
    if purpose == "type" then
      setTypeValue(data.value)
      refreshSelectionButtons()
      buildDefaults(true)
    elseif purpose == "size" then
      self.planetSize = data.value
      refreshSelectionButtons()
      buildDefaults(true)
    elseif purpose == "field" and self.selectedPath then
      local current = getAt(self.params, self.selectedPath)
      local value = data.value
      -- Liquids are stored as numeric ids.
      if data.category == "liquids" and type(current) == "number" then
        value = worldgen.liquidId(data.value) or current
      end
      if type(current) == "table" and isArray(current) then
        -- Picking for a list (e.g. dungeons): append.
        current[#current + 1] = value
        status("Appended " .. tostring(data.value) .. " to " .. pathText(self.selectedPath))
      else
        setValueAt(self.selectedPath, value)
        status("Set " .. pathText(self.selectedPath) .. " = " .. preview(value))
      end
      selectField(self.selectedPath)
      saveSelection()
    else
      status(data.category .. ": " .. data.value)
    end
  end
end

function setValueAt(path, value)
  if #path == 0 then
    if type(value) == "table" then self.params = value end
    return
  end
  local parentPath = {}
  for i = 1, #path - 1 do parentPath[i] = path[i] end
  local parent = getAt(self.params, parentPath)
  if type(parent) ~= "table" then return end
  parent[path[#path]] = value
end

function valueChanged()
  self.valueText = widget.getText("valueBox")
end

function setValue()
  if not self.selectedPath then return status("Select a field in the list first.", "red") end
  local text = widget.getText("valueBox")
  local value, wasJson = parseValue(text)
  setValueAt(self.selectedPath, value)
  widget.blur("valueBox")
  if type(getAt(self.params, self.path)) ~= "table" then self.path = {} end
  showParams()
  saveSelection()
  status("Set " .. pathText(self.selectedPath) .. " = " .. truncate(preview(value), 60) ..
    (wasJson and "" or " (as string)"))
end

function showFieldOptions()
  if not self.selectedPath then return status("Select a field first.", "red") end
  local category = hintCategory(self.selectedPath)
  if not category then
    showCategories()
    status("No option source configured for this field (config.fieldOptions); browse all sources.")
    return
  end
  showOptions(category, "field")
end

function overridesChanged()
  self.overridesText = widget.getText("overridesBox")
  saveSelection()
end

function clearOverrides()
  self.overridesText = ""
  widget.setText("overridesBox", "")
  saveSelection()
end

function mapModeNext()
  self.mapMode = cycle("mapModes", self.mapMode, 1)
  refreshSelectionButtons()
  saveSelection()
  renderMap()
end

function renderMap()
  local result = worldgen.renderMap(mapOptions())
  if not result.ok then status("Map: " .. tostring(result.error), "red") end
end

function toggleMinimap()
  scenario.setData("worldgen.minimap.wanted", not (scenario.getData("worldgen.minimap.wanted") ~= false))
end

function toggleLive()
  scenario.setData("worldgen.live", not scenario.getData("worldgen.live"))
  refreshSelectionButtons()
end

function exitScenario()
  scenario.exit()
end

function restartScenario()
  scenario.restart()
end
