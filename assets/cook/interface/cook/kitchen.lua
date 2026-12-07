-- kitchen.lua: the cooking station pane (owner K1, DESIGN.md 8.3, doc/cooking-overhaul/kitchen.md).
-- All cooking logic is in /scripts/cook/kitchencore.lua; this file is widgets and the player adapter.

require "/scripts/cook/kitchencore.lua"
-- I1's display module: the pane shows buffs and recipes with the same lines as the item tooltips.
local hasItems = pcall(require, "/scripts/cook/cookitems.lua") and type(cookitems) == "table"

local K = cookKitchen
local RECIPE_LIST = "recipeScroll.list"
local PREVIEW_LIST = "previewScroll.list"

-- the player's inventory (bags + cursor), see kitchencore.lua
-- created in init(): root/player callbacks are not available while the script chunk loads
local playerInventory

-- ------------------------------------------------------------------ small helpers

local function trunc(s, n)
  s = tostring(s or "")
  if #s <= n then return s end
  return s:sub(1, n - 1) .. "."
end

local function itemName(desc)
  local p = desc.parameters or {}
  if type(p.shortdescription) == "string" then return p.shortdescription end
  local ok, cfg = pcall(root.itemConfig, { name = desc.name, count = 1, parameters = p })
  if ok and cfg and cfg.config then
    return (cfg.parameters and cfg.parameters.shortdescription) or cfg.config.shortdescription or desc.name
  end
  return desc.name
end

-- strip ^color; codes (for width estimates and search)
local function plain(s)
  return (tostring(s or ""):gsub("%^[^;]*;", ""))
end

local function iconScale(path)
  local base = tostring(path or ""):gsub("%?.*$", "")
  local ok, size = pcall(root.imageSize, base)
  if ok and size and size[1] and size[2] then
    local m = math.max(size[1], size[2])
    if m > 18 then return 18 / m end
  end
  return 1
end

local function setIcon(name, path)
  if not (path and path ~= "" and K.assetExists(path)) then
    -- missing sprite (e.g. an FU dish icon in the vanilla-only profile): keep the directives on a fallback
    local d = path and path:match("%?.*$") or ""
    path = (K.assetExists(K.FALLBACK_ICON) and K.FALLBACK_ICON or self.cfg.defaultIcon) .. d
  end
  widget.setImage(name, path)
  widget.setImageScale(name, iconScale(path))
end

local function tierColor(tier)
  if hasItems and cookitems.tierColor then
    local ok, c = pcall(cookitems.tierColor, tier)
    if ok and type(c) == "string" then return c end
  end
  local colors = self.cfg.tierColors or {}
  return colors[math.max(1, math.min(#colors, tier or 1))] or "#ffffff"
end

local function status(text, isError)
  widget.setText("lblStatus", (isError and "^#ff6a5a;" or "^#b9b5b2;") .. (text or ""))
  self.statusTimer = 4
end

local function sound(which)
  local s = self.cfg[which]
  if s then pcall(pane.playSound, s) end
end

-- ------------------------------------------------------------------ init / update

function init()
  playerInventory = playerInventory or K.playerInventory()
  self.cfg = {
    stations = config.getParameter("stations", {}),
    defaultIcon = config.getParameter("defaultIcon"),
    types = config.getParameter("types", {}),
    ghostDirectives = config.getParameter("ghostDirectives", ""),
    tierColors = config.getParameter("tierColors", {}),
    slotPositions = config.getParameter("slotPositions", {}),
    maxSlots = config.getParameter("maxSlots", 8),
    refreshInterval = config.getParameter("refreshInterval", 0.5),
    cookSound = config.getParameter("cookSound"),
    errorSound = config.getParameter("errorSound"),
    clickSound = config.getParameter("clickSound"),
  }
  self.station = config.getParameter("station", "kitchen")
  self.search = ""
  self.count = 1
  self.keep, self.blank = {}, {}
  self.sel = {}
  self.timer = 0
  self.statusTimer = 0
  self.lineTips = {}
  self.rowEntry = {}

  setupTitle()
  buildSlotWidgets()
  widget.setText("tbCount", "1")
  if K.cookgenError then
    sb.logWarn("[cook] kitchen: cookgen failed to load: %s", K.cookgenError)
  end
  refresh(true)
end

function update(dt)
  self.timer = self.timer - dt
  if self.statusTimer > 0 then
    self.statusTimer = self.statusTimer - dt
    if self.statusTimer <= 0 then widget.setText("lblStatus", "") end
  end
  if self.timer <= 0 then
    self.timer = self.cfg.refreshInterval
    refresh(false)
  end
end

function setupTitle()
  local st = self.cfg.stations[self.station] or self.cfg.stations.kitchen or {}
  local title = config.getParameter("title") or st.title or "Kitchen"
  local subtitle = config.getParameter("subtitle") or st.subtitle or ""
  pane.setTitle(" " .. title, " ^#b9b5b2;" .. subtitle)
  -- title icon: the station's own inventory icon when it is a plain image
  local icon
  local src = pane.sourceEntity and pane.sourceEntity()
  if src and world and world.entityName then
    local okName, objName = pcall(world.entityName, src)
    if okName and objName then
      local ok, cfg = pcall(root.itemConfig, { name = objName, count = 1 })
      if ok and cfg and type(cfg.config.inventoryIcon) == "string" then
        icon = cfg.config.inventoryIcon
        if icon:sub(1, 1) ~= "/" then icon = cfg.directory .. icon end
      end
    end
  end
  if icon then
    local okSize, size = pcall(root.imageSize, (icon:gsub("[:?].*$", "")))
    if not (okSize and size and size[1] <= 24 and size[2] <= 24) then icon = nil end
  end
  pane.setTitleIcon(icon or self.cfg.defaultIcon)
end

function buildSlotWidgets()
  for i = 1, self.cfg.maxSlots do
    local p = self.cfg.slotPositions[i]
    local x, y = p[1], p[2]
    pane.addWidget({ type = "image", file = "/interface/inventory/empty.png", position = { x, y }, zlevel = -2, mouseTransparent = true, visible = false }, "slotFrame" .. i)
    pane.addWidget({ type = "image", file = "", position = { x + 9, y + 9 }, centered = true, zlevel = -1, mouseTransparent = true, visible = false }, "slotGhost" .. i)
    pane.addWidget({ type = "itemslot", position = { x, y }, callback = "slotClick", rightClickCallback = "slotRightClick", showRarity = true, data = { index = i }, visible = false }, "slot" .. i)
    pane.addWidget({ type = "image", file = "/interface/cook/planetmatch.png", position = { x + 12, y + 12 }, zlevel = 3, mouseTransparent = true, visible = false }, "slotPlanet" .. i)
    pane.addWidget({ type = "label", position = { x + 21, y + 10 }, hAnchor = "left", value = "", visible = false }, "slotLine1_" .. i)
    pane.addWidget({ type = "label", position = { x + 21, y + 1 }, hAnchor = "left", value = "", visible = false }, "slotLine2_" .. i)
  end
end

-- ------------------------------------------------------------------ state

local function currentEntry()
  if not self.selectedKey then return nil end
  for _, e in ipairs(self.entries or {}) do
    if e.key == self.selectedKey then return e end
  end
  return nil
end

local function inventorySignature(pool)
  local parts = {}
  for _, e in ipairs(pool) do parts[#parts + 1] = e.key .. "=" .. e.count end
  return table.concat(parts, ";")
end

local function learnedSignature(learned)
  local keys = {}
  for k in pairs(learned or {}) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  return table.concat(keys, ";")
end

-- Rebuild everything that depends on inventory / learned recipes when they changed.
function refresh(force)
  local pool, byKey = K.pool(playerInventory)
  local invSig = inventorySignature(pool)
  local learned = player.getProperty("cookRecipes", {}) or {}
  local learnSig = learnedSignature(learned)
  if not force and invSig == self.invSig and learnSig == self.learnSig then return end
  self.pool, self.poolByKey = pool, byKey
  self.invSig = invSig
  if force or learnSig ~= self.learnSig then
    self.learnSig = learnSig
    self.entries = K.entries(self.station, learned)
  end
  for _, e in ipairs(self.entries) do
    e.max = K.maxCount(e, K.autofill(e, pool))
  end
  renderRecipeList()
  reselect()
end

-- ------------------------------------------------------------------ recipe list

local function matchesSearch(e)
  if self.search == "" then return true end
  local hay = string.lower(plain(e.name) .. " " .. (e.planet or "") .. " " .. (e.recipeId or ""))
  return string.find(hay, self.search, 1, true) ~= nil
end

function renderRecipeList()
  local list = {}
  for _, e in ipairs(self.entries) do
    if matchesSearch(e) then list[#list + 1] = e end
  end
  table.sort(list, function(a, b)
    local ca, cb = (a.max or 0) > 0, (b.max or 0) > 0
    if ca ~= cb then return ca end
    if a.generic ~= b.generic then return not a.generic end
    if (a.tier or 0) ~= (b.tier or 0) then return (a.tier or 0) > (b.tier or 0) end
    if a.name ~= b.name then return plain(a.name) < plain(b.name) end
    return a.key < b.key
  end)

  local sigParts = {}
  for _, e in ipairs(list) do sigParts[#sigParts + 1] = e.key .. ((e.max or 0) > 0 and "+" or "-") end
  local sig = table.concat(sigParts, ";")
  local known = 0
  for _, e in ipairs(self.entries) do if not e.generic then known = known + 1 end end
  widget.setText("lblRecipeCount", string.format("^#7f7f7f;%d known", known))
  widget.setVisible("lblEmpty", #list == 0)
  if #list == 0 then
    widget.setText("lblEmpty", (#self.entries == 0)
      and "No recipes known for this station.\nFind recipe blueprints in chests and quest rewards."
      or "No recipe matches the search.")
  end
  if sig == self.listSig then return end
  self.listSig = sig

  local okOffset, offset = pcall(widget.getScrollOffset, "recipeScroll")
  self.suppressSelect = true
  widget.clearListItems(RECIPE_LIST)
  self.rowEntry = {}
  local selectName
  for _, e in ipairs(list) do
    local item = widget.addListItem(RECIPE_LIST)
    local path = RECIPE_LIST .. "." .. item
    self.rowEntry[item] = e.key
    widget.setData(path, { key = e.key })
    setIcon(path .. ".icon", (e.def.icon or "") .. K.directives(e))
    widget.setText(path .. ".name", trunc(e.name, 22))
    if e.generic then
      widget.setText(path .. ".sub", "^#8a8a8a;Basic ingredient")
      widget.setText(path .. ".tier", "")
    else
      widget.setText(path .. ".sub", "^#9a9a9a;" .. trunc(e.planet or "Unknown world", 19))
      widget.setText(path .. ".tier", string.format("^%s;T%d", tierColor(e.tier), e.tier or 1))
    end
    widget.setImage(path .. ".swatch", "/interface/cook/swatch.png?multiply=" .. K.recipeColor(e))
    widget.setVisible(path .. ".unavailable", (e.max or 0) <= 0)
    if e.key == self.selectedKey then selectName = item end
  end
  if selectName then widget.setListSelected(RECIPE_LIST, selectName) end
  if okOffset and offset then pcall(widget.setScrollOffset, "recipeScroll", offset) end
  self.suppressSelect = false
end

function recipeSelected()
  if self.suppressSelect then return end
  local item = widget.getListSelected(RECIPE_LIST)
  local key = item and self.rowEntry[item]
  if not key or key == self.selectedKey then return end
  self.selectedKey = key
  self.keep, self.blank = {}, {}
  self.count = 1
  widget.setText("tbCount", "1")
  sound("clickSound")
  reselect()
end

function searchChanged()
  self.search = string.lower(widget.getText("search") or "")
  self.listSig = nil
  renderRecipeList()
end

-- ------------------------------------------------------------------ selection + slots

-- Recompute the slot selection from the kept choices and auto-fill, then redraw the right side.
function reselect()
  local e = currentEntry()
  if not e then
    self.selectedKey = nil
    self.sel = {}
    renderRecipe(nil)
    return
  end
  local keep = {}
  for i, key in pairs(self.keep) do
    local pe = self.poolByKey[key]
    if pe then keep[i] = key else self.keep[i] = nil end
  end
  self.sel = K.autofill(e, self.pool, keep, self.blank)
  renderRecipe(e)
end

local function slotTypeLabel(slot)
  if slot.item then return itemName({ name = slot.item }) end
  local t = self.cfg.types[slot.type]
  return t and t.label or tostring(slot.type)
end

local function ingredientLabel(pe)
  local ing = pe.ing or {}
  local name
  if type(ing.display) == "string" then name = ing.display
  elseif type(ing.display) == "table" then name = ing.display.name or ing.display.shortdescription end
  name = name or ing.name or itemName(pe.desc)
  local rarity = ing.rarity or (type(ing.display) == "table" and ing.display.rarity) or nil
  return plain(name), rarity
end

function renderSlots(e)
  local slots = e and K.slots(e.def) or {}
  -- what the current count would take: main stack + "+N more" per slot
  local parts, _, short = {}, true, {}
  if e then parts, _, short = K.alloc(e, self.sel, math.max(1, self.count or 1)) end
  for i = 1, self.cfg.maxSlots do
    local slot = slots[i]
    local vis = slot ~= nil
    for _, w in ipairs({ "slotFrame", "slotGhost", "slot", "slotPlanet" }) do widget.setVisible(w .. i, vis) end
    widget.setVisible("slotLine1_" .. i, vis)
    widget.setVisible("slotLine2_" .. i, vis)
    if vis then
      local list = parts[i] or {}
      local main = list[1]
      local pe = main and main.entry or (self.sel[i] or {})[1]
      local typeLabel = slotTypeLabel(slot)
      widget.setText("slotLine1_" .. i, trunc(typeLabel, 14) .. (slot.count > 1 and (" ^#b9b5b2;x" .. slot.count) or ""))
      if pe then
        widget.setItemSlotItem("slot" .. i, K.single(pe.desc, slot.count))
        widget.setVisible("slotGhost" .. i, false)
        local name, rarity = ingredientLabel(pe)
        local color = K.rarityColor(rarity)
        local held = 0
        for _, c in ipairs(self.sel[i] or {}) do held = held + c.count end
        local more = #list > 1 and string.format(" ^#b9b5b2;+%d more", #list - 1) or ""
        local line2
        if short[i] then
          line2 = string.format("^%s;%s%s ^#e05a4a;(%d short)", color, trunc(name, #list > 1 and 6 or 10), more, short[i])
        else
          line2 = string.format("^%s;%s%s ^#7f7f7f;(%d)", color, trunc(name, #list > 1 and 6 or 12), more, held)
        end
        widget.setText("slotLine2_" .. i, line2)
        -- planet marker: the slot counts as from the recipe's planet (majority of its items by count)
        local need = slot.count * math.max(1, self.count or 1)
        local _, planetItems = K.slotPlanet(e, slot, list)
        widget.setVisible("slotPlanet" .. i, slot.matchable and planetItems * 2 > need or false)
      else
        widget.setItemSlotItem("slot" .. i, nil)
        local ghost
        if slot.type then
          local t = self.cfg.types[slot.type]
          ghost = t and t.icon
        else
          local ok, cfg = pcall(root.itemConfig, { name = slot.item, count = 1 })
          if ok and cfg and type(cfg.config.inventoryIcon) == "string" then
            ghost = cfg.config.inventoryIcon
            if ghost:sub(1, 1) ~= "/" then ghost = cfg.directory .. ghost end
          end
        end
        widget.setVisible("slotGhost" .. i, ghost ~= nil)
        if ghost then
          widget.setImage("slotGhost" .. i, ghost .. self.cfg.ghostDirectives)
          widget.setImageScale("slotGhost" .. i, iconScale(ghost))
        end
        local have = #K.candidates(e, slot, self.pool) > 0
        widget.setText("slotLine2_" .. i, have and "^#d9b45a;click to choose" or "^#e05a4a;none in inventory")
        widget.setVisible("slotPlanet" .. i, false)
      end
    end
  end
  widget.setVisible("lblSlotsHint", e ~= nil and #slots <= 6)
end

function slotClick(_, data)
  local e = currentEntry()
  local i = data and data.index
  if not e or not i then return end
  local slot = K.slots(e.def)[i]
  if not slot then return end
  local swap = player.swapSlotItem()
  if swap then
    -- An item dropped on the slot chooses that exact item (it stays on the cursor; cooking takes
    -- from the cursor too, and the inventory takes it back when the inventory closes).
    local key = K.itemKey(swap)
    local pe = self.poolByKey[key]
    if not pe then
      refresh(true)
      pe = self.poolByKey[key]
    end
    if pe and K.accepts(slot, pe) then
      self.keep[i], self.blank[i] = key, nil
      sound("clickSound")
    else
      status(string.format("%s does not fit: needs %s", trunc(itemName(swap), 16), slotTypeLabel(slot)), true)
      sound("errorSound")
      return
    end
  else
    local cands = K.candidates(e, slot, self.pool)
    if #cands == 0 then
      status("None in your inventory: " .. slotTypeLabel(slot), true)
      sound("errorSound")
      return
    end
    local cur = self.keep[i] or ((self.sel[i] or {})[1] or {}).key
    local nextIdx = 1
    for n, c in ipairs(cands) do
      if c.key == cur then nextIdx = n % #cands + 1 break end
    end
    self.keep[i], self.blank[i] = cands[nextIdx].key, nil
    sound("clickSound")
  end
  reselect()
end

function slotRightClick(_, data)
  local i = data and data.index
  if not i then return end
  self.keep[i], self.blank[i] = nil, true
  reselect()
end

function autoFill()
  self.keep, self.blank = {}, {}
  reselect()
  local e = currentEntry()
  if e and not K.complete(e, self.sel) then status("Missing ingredients", true) end
end

function clearSlots()
  local e = currentEntry()
  if not e then return end
  self.keep, self.blank = {}, {}
  for i = 1, #K.slots(e.def) do self.blank[i] = true end
  reselect()
end

-- ------------------------------------------------------------------ count

local function clampCount()
  local max = math.max(1, self.max or 1)
  self.count = math.max(1, math.min(self.count or 1, max))
end

function countChanged()
  local n = tonumber(widget.getText("tbCount"))
  if n then
    self.count = n
    clampCount()
    renderRecipe(currentEntry())
  end
end

function countMax()
  self.count = math.max(1, self.max or 1)
  widget.setText("tbCount", tostring(self.count))
  renderRecipe(currentEntry())
end

spinCount = {}
function spinCount.up()
  self.count = (self.count or 1) + 1
  if self.count > math.max(1, self.max or 1) then self.count = 1 end
  widget.setText("tbCount", tostring(self.count))
  renderRecipe(currentEntry())
end
function spinCount.down()
  self.count = (self.count or 1) - 1
  if self.count < 1 then self.count = math.max(1, self.max or 1) end
  widget.setText("tbCount", tostring(self.count))
  renderRecipe(currentEntry())
end

-- ------------------------------------------------------------------ right side

function renderRecipe(e)
  self.max = e and K.maxCount(e, self.sel) or 0
  clampCount()
  widget.setVisible("dishHint", e == nil)
  for _, w in ipairs({ "btnAutoFill", "btnClear", "lblIngredients" }) do widget.setVisible(w, e ~= nil) end
  renderSlots(e)
  renderPreview(e)
end

local function addLine(text, tip)
  local item = widget.addListItem(PREVIEW_LIST)
  widget.setText(PREVIEW_LIST .. "." .. item .. ".text", text)
  self.lineTips[item] = tip
end

local function effColor(eff)
  if not eff then return "#b9b5b2" end
  if eff >= 0.999 then return "#8fd16a" elseif eff >= 0.85 then return "#e8d36a" end
  return "#e8a05a"
end

function renderPreview(e)
  widget.clearListItems(PREVIEW_LIST)
  self.lineTips = {}
  self.max = e and K.maxCount(e, self.sel) or 0
  clampCount()
  if tostring(self.count) ~= widget.getText("tbCount") and not widget.hasFocus("tbCount") then
    widget.setText("tbCount", tostring(self.count))
  end

  if not e then
    for _, w in ipairs({ "dishName", "dishSub", "dishFill", "dishCategory", "lblEffectiveness" }) do widget.setText(w, "") end
    widget.setImage("dishIcon", "")
    widget.setButtonEnabled("btnCook", false)
    widget.setButtonEnabled("btnAutoFill", false)
    widget.setButtonEnabled("btnClear", false)
    return
  end
  widget.setButtonEnabled("btnAutoFill", true)
  widget.setButtonEnabled("btnClear", true)

  local pv = K.preview(e, self.sel, self.count)
  self.preview = pv
  local def, cr = e.def, e.cookRecipe or {}
  local food = pv.food

  -- header
  local icon = food and food.icon and (food.icon .. (food.directives or "")) or ((def.icon or "") .. K.directives(e))
  setIcon("dishIcon", icon)
  widget.setText("dishName", trunc((food and food.name) or e.name, 30))
  if e.generic then
    widget.setText("dishSub", "^#8a8a8a;Basic ingredient, always known")
  else
    widget.setText("dishSub", string.format("^%s;Tier %d ^#7f7f7f;- ^#b9b5b2;%s", tierColor(e.tier), e.tier or 1,
      trunc(e.planet or "Unknown world", 22)))
  end
  local fill = (food and food.fill) or def.fill
  widget.setText("dishFill", fill and string.format("^#b9b5b2;Fill ^#ffffff;%s", K.fmt(fill)) or "")
  local cat = def.category == "drink" and "Drink" or (e.generic and "Ingredient" or "Food")
  widget.setText("dishCategory", "^#7f7f7f;" .. cat .. ((def.outputCount or 1) > 1 and (" x" .. def.outputCount) or ""))

  -- effectiveness
  if e.generic then
    widget.setText("lblEffectiveness", "")
  else
    local eff = pv.effectiveness or K.effectivenessConfig().base
    widget.setText("lblEffectiveness", string.format("^#b9b5b2;Effectiveness ^%s;%d%%", effColor(eff), math.floor(eff * 100 + 0.5)))
  end

  -- body
  if e.generic then
    local outName = pv.output and itemName({ name = pv.output.name }) or "?"
    addLine(string.format("^#b9b5b2;Makes ^#ffffff;%d x %s", pv.output and pv.output.count or 0, outName))
    addLine("^#7f7f7f;Plain ingredient: no buffs, no planet bonus.")
  else
    if pv.reason then addLine("^#b9b5b2;" .. pv.reason, "Effectiveness scales the recipe's buffs (not latent buffs).") end
    if pv.error then addLine("^#ff6a5a;" .. pv.error) end
    local shown = false
    if food and hasItems then
      -- exactly the lines of the cook_food tooltip (buffs, latents incl. dropped ones, on-eat)
      local ok, disp = pcall(cookitems.foodDisplay, food)
      if ok and type(disp) == "table" and type(disp.lines) == "table" then
        for n, line in ipairs(disp.lines) do
          if not (n == 1 and food.world) then addLine(line) end
        end
        shown = true
      end
    end
    if shown then
      -- done: foodDisplay covered buffs, latents and on-eat
    elseif food then
      addLine("^#b9b5b2;Buffs ^#7f7f7f;(at a full gauge)", "The strength of each buff when this food fills the whole gauge.")
      for _, b in ipairs(food.buffs or {}) do
        local v = tonumber(b.value or b[2]) or 0
        addLine((v >= 0 and "^#8fd16a;" or "^#ff7a6a;") .. K.describeBuff(b.id or b[1], v))
      end
    else
      addLine("^#b9b5b2;Recipe buffs ^#7f7f7f;(100%, before effectiveness)",
        "Fill every ingredient slot to see the final values.")
      for _, b in ipairs(cr.buffs or {}) do
        local ok, line = false, nil
        if hasItems then ok, line = pcall(cookitems.buffLine, b, "") end
        if not (ok and type(line) == "string") then
          local v = tonumber(b.value) or 0
          line = (v >= 0 and "^#6f9f55;" or "^#c06055;") .. K.describeBuff(b.id, v) .. (b.tradeoff and " ^#7f7f7f;(trade-off)" or "")
        end
        addLine(line)
      end
    end
    local latents = shown and {} or (pv.latents or {})
    local dropped = shown and {} or (pv.dropped or {})
    if #latents > 0 or #dropped > 0 then
      addLine("^#b9b5b2;Latent buffs ^#7f7f7f;(up to 5 sources)", "Latent buffs of the ingredients' varieties, added once per variety.")
      for _, l in ipairs(latents) do
        addLine("^#7fd0ff;" .. K.describeBuff(l.id, l.value) .. (l.source and (" ^#7f7f7f;" .. trunc(plain(l.source), 22)) or ""))
      end
      for _, l in ipairs(dropped) do
        addLine("^#5a5a5a;" .. plain(K.describeBuff(l.id, l.value)) .. " (over the limit)" ,
          "Only 5 latent sources count; this one is ignored.")
      end
    elseif food and not shown then
      addLine("^#7f7f7f;No latent buffs from these ingredients")
    end
    for _, o in ipairs(shown and {} or ((food and food.onEat) or def.onEat or {})) do
      addLine("^#e8d36a;On eat: " .. K.describeBuff(o.id, o.value))
    end
  end

  -- footer
  local canCook = K.complete(e, self.sel) and self.max >= 1 and not pv.error
  widget.setButtonEnabled("btnCook", canCook)
  if self.statusTimer <= 0 then
    if not K.complete(e, self.sel) then
      widget.setText("lblStatus", "^#7f7f7f;Missing ingredients")
    else
      widget.setText("lblStatus", string.format("^#7f7f7f;Can cook ^#ffffff;%d", self.max))
    end
  end
end

-- ------------------------------------------------------------------ cook

function cook()
  local e = currentEntry()
  if not e then return end
  -- re-read the inventory first: the cook must match what the player holds right now
  refresh(true)
  e = currentEntry()
  if not e then return end
  local ok, msg, out, cooked = K.cook(e, self.sel, self.count, playerInventory)
  if ok then
    sound("cookSound")
    local name = (out.parameters and out.parameters.cookFood and out.parameters.cookFood.name) or itemName(out)
    status(string.format("Cooked %d x %s", out.count, trunc(plain(name), 18)))
    if cooked < self.count then self.count = cooked end
  else
    sound("errorSound")
    status(msg, true)
  end
  refresh(true)
end

-- ------------------------------------------------------------------ tooltips

local function recipeTooltip(e)
  if not e.generic and hasItems then
    local ok, disp = pcall(cookitems.recipeDisplay, e.cookRecipe)
    if ok and type(disp) == "table" and type(disp.lines) == "table" then
      local lines = { plain(disp.name or e.name), plain(disp.fields and disp.fields.headLine1Label or "") }
      for _, l in ipairs(disp.lines) do lines[#lines + 1] = l end
      lines[#lines + 1] = (e.max or 0) > 0 and string.format("You can cook %d", e.max) or "Missing ingredients"
      return table.concat(lines, "\n")
    end
  end
  local lines = { e.name }
  if e.generic then
    lines[#lines + 1] = "Basic ingredient, always known"
  else
    lines[#lines + 1] = string.format("Tier %d recipe from %s", e.tier or 1, e.planet or "an unknown world")
  end
  local inputs = {}
  for _, s in ipairs(K.slots(e.def)) do
    inputs[#inputs + 1] = string.format("%dx %s", s.count, slotTypeLabel(s))
  end
  lines[#lines + 1] = "Needs: " .. table.concat(inputs, ", ")
  for _, b in ipairs((e.cookRecipe or {}).buffs or {}) do
    lines[#lines + 1] = "  " .. plain(K.describeBuff(b.id, b.value))
  end
  lines[#lines + 1] = (e.max or 0) > 0 and string.format("You can cook %d", e.max) or "Missing ingredients"
  return table.concat(lines, "\n")
end

function createTooltip(screenPosition)
  local child = widget.getChildAt(screenPosition)
  if not child then return nil end
  local item = child:match("recipeScroll%.list%.([^%.]+)")
  if item and self.rowEntry[item] then
    for _, e in ipairs(self.entries or {}) do
      if e.key == self.rowEntry[item] then return recipeTooltip(e) end
    end
  end
  item = child:match("previewScroll%.list%.([^%.]+)")
  if item and self.lineTips[item] then return self.lineTips[item] end
  if child:find("lblEffectiveness", 1, true) and self.preview and self.preview.reason then
    return self.preview.reason
  end
  return nil
end
