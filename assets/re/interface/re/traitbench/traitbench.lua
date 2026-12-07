-- Trait Bench pane. All rules are in /scripts/re/traitcards.lua (reTraitCards.plan / apply);
-- this file only moves items between the player and the two slots and draws the state.
--
-- Item safety (nothing duplicated, nothing lost):
--  * An item is either in the player's inventory / swap slot or in exactly one bench slot;
--    every transfer is one engine call followed by one assignment, in the same tick.
--  * Apply swaps the slot contents for the descriptors reTraitCards.apply returns (same
--    weapon uid / energy / ammo, new trait list; one card or extractor less).
--  * Closing the pane by any means (X, Esc, walking away from a bench object, closing the
--    inventory) returns both slots through player.giveItem (overflow drops at the feet).
--  * While a slot is filled its content is also mirrored in the player property
--    "reTraitBench" (saved with the character). If the game dies with the pane open, the
--    next bench that opens hands the orphaned items back. A live pane whose entry was taken
--    over that way (it stopped ticking for staleSeconds) forgets its items instead of
--    returning them a second time.

require "/scripts/re/traitcards.lua"

local PROPERTY = "reTraitBench"
local C = reTraitCards

-- ------------------------------------------------------------------ small helpers

local function ui(key, default)
  local v = self.ui[key]
  if v == nil then return default end
  return v
end

local function text(key)
  return (self.ui.texts or {})[key] or ""
end

local function playSound(key)
  local sound = (self.ui.sounds or {})[key]
  if sound then pcall(pane.playSound, sound) end
end

local function truncate(s, max)
  s = tostring(s or "")
  if #s <= max then return s end
  return s:sub(1, math.max(1, max - 3)):gsub("%s+$", "") .. "..."
end

local function hex(color)
  return (tostring(color or "#ffffff"):gsub("^#", ""))
end

local function itemName(item)
  local ok, cfg = pcall(root.itemConfig, item)
  if ok and cfg and cfg.config then return cfg.config.shortdescription or item.name end
  return item.name
end

-- Lines a wrapped label will need (over-estimates slightly on purpose).
local function wrapLines(s, perLine)
  local lines = 0
  for paragraph in (s .. "\n"):gmatch("(.-)\n") do
    local plain = paragraph:gsub("%^.-;", "")
    local col, count = 0, 1
    for word in plain:gmatch("%S+") do
      local need = #word + (col > 0 and 1 or 0)
      if col + need > perLine and col > 0 then
        count, col = count + 1, #word
      else
        col = col + need
      end
    end
    lines = lines + count
  end
  return lines
end

-- ------------------------------------------------------------------ persistence mirror

local function readMirror()
  local all = player.getProperty(PROPERTY)
  if type(all) ~= "table" then return {} end
  return all
end

local function writeMirror(all)
  if next(all) == nil then
    player.setProperty(PROPERTY, nil)
  else
    player.setProperty(PROPERTY, all)
  end
end

-- Writes this pane's slots to the player property (or removes the entry when empty).
local function persist()
  local all = readMirror()
  if self.weapon or self.tool then
    all[self.id] = { weapon = self.weapon, tool = self.tool, stamp = os.time() }
    self.mirrored = true
  else
    all[self.id] = nil
    self.mirrored = false
  end
  writeMirror(all)
  self.heartbeat = 1.0
end

-- True while this pane still owns what its slots show. If another bench adopted our entry
-- (we looked dead), the items are already back with the player: forget them.
local function stillOwner()
  if not self.mirrored then return true end
  if readMirror()[self.id] ~= nil then return true end
  self.weapon, self.tool, self.mirrored = nil, nil, false
  widget.setItemSlotItem("weaponSlot", nil)
  widget.setItemSlotItem("toolSlot", nil)
  self.selected, self.userPicked = nil, false
  self.notice = { text = text("taken"), timer = ui("noticeTime", 3) }
  return false
end

-- Entries of benches that no longer exist (crash / quit with the pane open): give back.
local function recoverOrphans()
  local all = readMirror()
  local now, stale, recovered = os.time(), ui("staleSeconds", 5), false
  for id, entry in pairs(all) do
    if type(entry) ~= "table" or math.abs(now - (entry.stamp or 0)) >= stale then
      -- remove the entry first: a failure below can then never hand the items out twice
      all[id] = nil
      writeMirror(all)
      if type(entry) == "table" then
        for _, key in ipairs({ "weapon", "tool" }) do
          if entry[key] then
            local ok, err = pcall(player.giveItem, entry[key])
            if not ok then sb.logWarn("[re] trait bench: could not return %s: %s", tostring(entry[key].name), tostring(err)) end
            recovered = true
          end
        end
      end
    end
  end
  return recovered
end

-- ------------------------------------------------------------------ slots

local SLOT_OF = { weaponSlot = "weapon", toolSlot = "tool" }
local WIDGET_OF = { weapon = "weaponSlot", tool = "toolSlot" }

local function setSlot(which, item)
  self[which] = item
  widget.setItemSlotItem(WIDGET_OF[which], item)
  if which == "weapon" then self.selected, self.userPicked = nil, false end
  if which == "tool" and (not item or C.toolKind(item) == "extractor") then self.selected, self.userPicked = nil, false end
  self.reveal, self.flash = nil, nil
end

local function accepts(which, item)
  if which == "weapon" then return C.isWeapon(item) end
  return C.isTool(item)
end

local function deny(message)
  playSound("error")
  if message and message ~= "" then self.notice = { text = message, timer = ui("noticeTime", 3) } end
end

-- Returns both slots to the player. Used on close.
local function returnAll()
  if self.returned then return end
  self.returned = true
  if not stillOwner() then return end
  for _, which in ipairs({ "weapon", "tool" }) do
    local item = self[which]
    if item then
      local ok, err = pcall(player.giveItem, item)
      if ok then
        self[which] = nil
      else
        sb.logWarn("[re] trait bench: could not return %s: %s (kept for recovery)", tostring(item.name), tostring(err))
      end
    end
  end
  -- anything that could not be returned stays mirrored and is recovered by the next bench
  local all = readMirror()
  if self.weapon or self.tool then
    all[self.id] = { weapon = self.weapon, tool = self.tool, stamp = 0 }
  else
    all[self.id] = nil
  end
  writeMirror(all)
  self.mirrored = false
end

-- Using a card / extractor from the hotbar opens the bench with one of them already in
-- the slot (taken from the inventory through the normal consume call).
local function autoLoad()
  for _, getter in ipairs({ player.primaryHandItem, player.altHandItem }) do
    local held = getter and getter()
    if held and C.isTool(held) then
      held.count = 1
      local taken = player.consumeItem(held, false, true)
      if type(taken) == "table" and taken.name == held.name and (taken.count or 1) >= 1 then
        setSlot("tool", { name = taken.name, count = taken.count or 1, parameters = taken.parameters or {} })
        persist()
      end
      return
    end
  end
end

-- Pane config "reLoad" : { "weapon" : <descriptor>, "tool" : <descriptor> }: open the bench
-- with these items already slotted. They are TAKEN from the player's inventory (exact
-- match, so pass descriptors read from the inventory); what the player does not have is
-- skipped. Used by the sandbox and by tests.
local function loadRequested(request)
  if type(request) ~= "table" then return end
  for _, which in ipairs({ "weapon", "tool" }) do
    local item = request[which]
    if type(item) == "table" and type(item.name) == "string" and not self[which] and accepts(which, item) then
      if which == "weapon" then item.count = 1 end
      item.count = item.count or 1
      item.parameters = item.parameters or {}
      local taken = player.consumeItem(item, false, true)
      if type(taken) == "table" and taken.name == item.name and (taken.count or 1) == item.count then
        setSlot(which, { name = item.name, count = item.count, parameters = item.parameters })
        persist()
      end
    end
  end
end

-- ------------------------------------------------------------------ drawing

local function setRowImages(i, set)
  if self.rowImages[i] == set then return end
  self.rowImages[i] = set
  widget.setButtonImages("row" .. i, self.ui.images[set])
end

local function showTrait(i, info, source, nameOverride, dim)
  local cfg = C.config()
  widget.setVisible("rowIcon" .. i, true)
  widget.setImage("rowIcon" .. i, info.icon)
  widget.setVisible("rowFrame" .. i, true)
  widget.setImage("rowFrame" .. i, self.ui.images.frame .. "?multiply=" .. hex(info.color) .. (dim and "80" or "ff"))
  widget.setVisible("rowStripe" .. i, not dim)
  widget.setImage("rowStripe" .. i, self.ui.images.stripe .. "?multiply=" .. hex(info.color) .. "ff")
  local name = nameOverride or string.format("^%s;%s^reset;", info.color, truncate(info.name, ui("nameChars", 30)))
  widget.setText("rowName" .. i, name)
  widget.setText("rowDesc" .. i, truncate(info.description, ui("descChars", 40)))
  if source then
    widget.setText("rowSource" .. i, string.format("^%s;%s^reset;", (cfg.sourceColors or {})[source] or "#9a9a9a",
      (cfg.sourceLabels or {})[source] or source:upper()))
  else
    widget.setText("rowSource" .. i, "")
  end
end

local function showEmpty(i, label)
  widget.setVisible("rowIcon" .. i, false)
  widget.setVisible("rowFrame" .. i, false)
  widget.setVisible("rowStripe" .. i, false)
  widget.setText("rowName" .. i, "")
  widget.setText("rowSource" .. i, "")
  widget.setText("rowDesc" .. i, label or "")
end

-- Recomputes the plan and redraws everything that depends on state.
local function refresh()
  local traits, category = {}, nil
  if self.weapon then category, traits = C.weaponTraits(self.weapon) end
  self.traits, self.category = traits, category
  if self.selected and self.selected > #traits then self.selected = nil end

  local plan = C.plan(self.weapon, self.tool, self.selected)
  if not plan.ok and plan.suggest and not self.selected and not self.userPicked then
    self.selected = plan.suggest
    plan = C.plan(self.weapon, self.tool, self.selected)
  end
  self.plan = plan

  -- slot captions
  local maxTraits = re.config().maxTraits or 4
  if self.weapon then
    widget.setText("lblWeaponName", truncate(itemName(self.weapon), ui("slotNameChars", 17)))
    local info = text("weaponInfo")
    info = info:gsub("<category>", ((self.ui.texts or {}).categories or {})[category or ""] or tostring(category or "?"))
    info = info:gsub("<count>", tostring(#traits)):gsub("<max>", tostring(maxTraits))
    widget.setText("lblWeaponInfo", info)
  else
    widget.setText("lblWeaponName", "^#5a5a5a;Weapon^reset;")
    widget.setText("lblWeaponInfo", "")
  end
  if self.tool then
    local kind = C.toolKind(self.tool)
    widget.setText("lblToolName", truncate(itemName(self.tool), ui("slotNameChars", 17)))
    widget.setText("lblToolInfo", ((self.ui.texts or {}).toolInfo or {})[kind or ""] or "")
  else
    widget.setText("lblToolName", "^#5a5a5a;Card^reset;")
    widget.setText("lblToolInfo", "")
  end

  -- rows
  for i = 1, self.rows do
    local entry = traits[i]
    local reveal = self.reveal and self.reveal.index == i and self.reveal
    if entry and reveal then
      local shown = C.traitInfo(reveal.names[reveal.step] or entry.id)
      showTrait(i, { icon = C.config().unknownIcon, color = "#c9a6ff", name = shown.name, description = "..." }, nil,
        "^#c9a6ff;" .. truncate(shown.name, ui("nameChars", 30)) .. "^reset;", true)
      setRowImages(i, "target")
    elseif entry then
      showTrait(i, C.traitInfo(entry.id), entry.source)
      setRowImages(i, self.selected == i and "selected" or "row")
    elseif plan.ok and plan.action == "add" and plan.index == i then
      -- ghost of what Apply will put here
      if plan.kind == "named" then
        local info = C.traitInfo(plan.traitId)
        showTrait(i, info, nil, string.format("^#8a8a8a;+ ^%s;%s^reset;", info.color, truncate(info.name, ui("nameChars", 30) - 2)), true)
      else
        showEmpty(i, "")
        widget.setText("rowName" .. i, text("pendingRandom"))
      end
      setRowImages(i, "target")
    else
      showEmpty(i, self.weapon and text("emptyRow") or "")
      setRowImages(i, "empty")
    end
  end

  -- preview + Apply
  local preview = plan.message or ""
  if self.notice then preview = self.notice.text end
  widget.setText("lblPreview", preview)
  widget.setButtonEnabled("btnApply", plan.ok and self.cooldown <= 0)
end

-- ------------------------------------------------------------------ pane callbacks

function init()
  self.ui = config.getParameter("bench", {})
  self.ui.images = self.ui.images or {}
  self.rows = ui("rows", 4)
  self.id = sb.makeUuid()
  self.weapon, self.tool = nil, nil
  self.selected, self.userPicked = nil, false
  self.cooldown, self.heartbeat, self.ownerCheck = 0, 1.0, 0.25
  self.notice, self.flash, self.reveal = nil, nil, nil
  self.rowImages = {}
  self.mirrored, self.returned = false, false

  if recoverOrphans() then
    self.notice = { text = text("recovered"), timer = ui("noticeTime", 3) }
  end
  loadRequested(config.getParameter("reLoad"))
  if not self.tool and config.getParameter("reAutoLoad", false) then autoLoad() end
  -- "reDebugLayout" : true publishes the pane's screen position (interface units) in the
  -- player property "reTraitBenchLayout" so UI tests can click widgets
  self.reportLayout = config.getParameter("reDebugLayout", false)
  self.reportedPosition = nil
  refresh()
end

function update(dt)
  dt = dt or script.updateDt()
  local dirty = false

  if self.reportLayout then
    local pos = pane.screenPosition and pane.screenPosition() or pane.getPosition()
    if pos and (not self.reportedPosition or pos[1] ~= self.reportedPosition[1] or pos[2] ~= self.reportedPosition[2]) then
      self.reportedPosition = pos
      player.setProperty("reTraitBenchLayout", { position = pos, scale = pane.scale and pane.scale() or 2, id = self.id })
    end
  end

  -- keep the mirror entry fresh; notice a takeover
  self.ownerCheck = self.ownerCheck - dt
  if self.ownerCheck <= 0 then
    self.ownerCheck = 0.25
    if not stillOwner() then dirty = true end
  end
  if self.mirrored then
    self.heartbeat = self.heartbeat - dt
    if self.heartbeat <= 0 then persist() end
  end

  if self.cooldown > 0 then
    self.cooldown = self.cooldown - dt
    if self.cooldown <= 0 then dirty = true end
  end
  if self.notice then
    self.notice.timer = self.notice.timer - dt
    if self.notice.timer <= 0 then
      self.notice = nil
      dirty = true
    end
  end

  -- random card: shuffle names, then land on the result
  if self.reveal then
    local r = self.reveal
    r.timer = r.timer - dt
    r.tick = r.tick - dt
    if r.timer <= 0 then
      self.reveal = nil
      self.flash = { index = r.index, color = r.color, timer = ui("flashTime", 0.45) }
      playSound(r.sound)
      dirty = true
    elseif r.tick <= 0 then
      r.tick = 0.06
      r.step = r.step % #r.names + 1
      playSound("reveal")
      dirty = true
    end
  end

  -- flash on the changed row: bright, eases out
  for i = 1, self.rows do
    local f = self.flash and self.flash.index == i and self.flash
    if f then
      local t = math.max(0, f.timer / ui("flashTime", 0.45))
      local alpha = math.floor(230 * t * t + 0.5)
      widget.setImage("rowFlash" .. i, string.format("%s?multiply=%s%02x", self.ui.images.flash, hex(f.color), alpha))
      widget.setVisible("rowFlash" .. i, alpha > 0)
    elseif self.flashShown and self.flashShown[i] then
      widget.setVisible("rowFlash" .. i, false)
    end
    self.flashShown = self.flashShown or {}
    self.flashShown[i] = f ~= nil and f ~= false
  end
  if self.flash then
    self.flash.timer = self.flash.timer - dt
    if self.flash.timer <= 0 then
      self.flash = nil
    end
  end

  if dirty then refresh() end
end

-- Left click on a slot: exchange its content with the cursor (swap slot) item.
function slotLeft(widgetName)
  local which = SLOT_OF[widgetName]
  if not which or self.returned then return end
  stillOwner()
  local swap = player.swapSlotItem()
  local held = self[which]
  if swap then
    if not accepts(which, swap) then
      deny(text(which == "weapon" and "weaponOnly" or "toolOnly"))
      refresh()
      return
    end
    player.setSwapSlotItem(held)
    setSlot(which, { name = swap.name, count = swap.count or 1, parameters = swap.parameters or {} })
  elseif held then
    player.setSwapSlotItem(held)
    setSlot(which, nil)
  else
    return
  end
  self.notice = nil
  persist()
  refresh()
end

-- Right click on a slot: straight back to the inventory.
function slotRight(widgetName)
  local which = SLOT_OF[widgetName]
  if not which or self.returned then return end
  if not stillOwner() then refresh() return end
  local held = self[which]
  if not held then return end
  player.giveItem(held)
  setSlot(which, nil)
  self.notice = nil
  persist()
  refresh()
end

function selectRow(widgetName, data)
  if self.returned or not self.weapon then return end
  local index = type(data) == "table" and data.index or tonumber((widgetName or ""):match("(%d+)$"))
  if not index then return end
  if index > #(self.traits or {}) or self.selected == index then
    self.selected = nil
  else
    self.selected = index
  end
  self.userPicked = true
  self.notice = nil
  playSound("select")
  refresh()
end

function apply()
  if self.returned or self.cooldown > 0 then return end
  if not stillOwner() then refresh() return end

  -- names the random card shuffles through while it "rolls" (visual only)
  local shuffle = {}
  if self.plan and self.plan.ok and self.plan.kind == "random" then
    shuffle = C.candidates(self.plan.category, self.plan.traits, self.plan.removed and self.plan.index or nil)
  end

  local result = C.apply(self.weapon, self.tool, self.selected)
  if not result.ok then
    deny(result.message)
    refresh()
    return
  end

  -- commit: the slots now hold the new weapon and what is left of the stack
  self.weapon, self.tool = result.weapon, result.tool
  widget.setItemSlotItem("weaponSlot", self.weapon)
  widget.setItemSlotItem("toolSlot", self.tool)
  persist()
  for _, item in ipairs(result.returned or {}) do
    local ok, err = pcall(player.giveItem, item)
    if not ok then sb.logWarn("[re] trait bench: could not return %s: %s", tostring(item.name), tostring(err)) end
  end

  self.cooldown = ui("applyCooldown", 0.55)
  self.notice = { text = result.message, timer = ui("noticeTime", 3) }
  if result.action == "extract" then
    self.selected, self.userPicked = nil, false
    self.flash = { index = result.index, color = "#ffffff", timer = ui("flashTime", 0.45) }
    playSound("extract")
  else
    local info = C.traitInfo(result.added.id)
    local sound = info.rarity == "legendary" and "applyLegendary" or "apply"
    if result.action == "add" then self.selected, self.userPicked = nil, false end
    if result.kind == "random" and #shuffle > 1 then
      self.reveal = { index = result.index, names = shuffle, step = math.random(#shuffle), tick = 0, timer = ui("revealTime", 0.4), color = info.color, sound = sound }
      self.cooldown = self.cooldown + ui("revealTime", 0.4)
    else
      self.flash = { index = result.index, color = info.color, timer = ui("flashTime", 0.45) }
      playSound(sound)
    end
  end
  refresh()
end

-- Full trait description on hover. Item slots fall through to the engine's item tooltip.
function createTooltip(screenPosition)
  if not self.traits then return nil end
  for i = 1, self.rows do
    local entry = self.traits[i]
    local info, source = nil, nil
    if entry and not (self.reveal and self.reveal.index == i) then
      info, source = C.traitInfo(entry.id), entry.source
    elseif not entry and self.plan and self.plan.ok and self.plan.action == "add" and self.plan.index == i and self.plan.kind == "named" then
      info = C.traitInfo(self.plan.traitId)
    end
    if info and widget.inMember("row" .. i, screenPosition) then
      local cfg = C.config()
      local body = info.description or ""
      local sub = string.format("^%s;%s^reset;", info.color, (cfg.rarityLabels or {})[info.rarity] or info.rarity)
      if source then
        sub = sub .. string.format("  ^%s;%s^reset;", (cfg.sourceColors or {})[source] or "#9a9a9a", (cfg.sourceLabels or {})[source] or source)
        local hint = (cfg.sourceHints or {})[source]
        if hint then body = body .. "\n^#8a8a8a;" .. hint .. "^reset;" end
      end
      local lines = math.min(ui("tooltipMaxLines", 10), math.max(1, wrapLines(body, ui("tooltipCharsPerLine", 31))))
      local height = 33 + 9 * lines
      return {
        background = {
          type = "background", fileHeader = "", fileFooter = "",
          fileBody = (self.ui.images.tooltip or ""):gsub("<lines>", tostring(lines))
        },
        name = { type = "label", position = { 7, height - 6 }, hAnchor = "left", vAnchor = "top",
                 value = string.format("^%s;%s^reset;", info.color, info.name) },
        sub = { type = "label", position = { 7, height - 15 }, hAnchor = "left", vAnchor = "top", value = sub },
        text = { type = "label", position = { 7, height - 28 }, hAnchor = "left", vAnchor = "top",
                 wrapWidth = ui("tooltipWrapWidth", 162), value = body }
      }
    end
  end
  return nil
end

function dismissed()
  returnAll()
end

function uninit()
  returnAll()
end
