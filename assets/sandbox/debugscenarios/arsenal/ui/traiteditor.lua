-- Debug trait editor of the arsenal sandbox: edits the trait list (parameters.reTraits) of the
-- re-weapon in the player's primary hand directly, without cards: any trait, any source tag
-- (inherent / random / bound), any order, remove anything. Every change is applied at once
-- (the item is rewritten in its slot, so the build script refreshes the tooltip and the weapon
-- script restarts with the new list).
--
-- Not bypassed: the core itself validates the list when the weapon is built and when it is
-- drawn (reTraits.validate: max traits, one legendary, category, duplicates) and drops what
-- does not fit. The editor shows what the core will drop instead of hiding it.
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local held
local traits = {}       -- working copy of the held weapon's list
local heldKey
local all, rows = {}, {}
local search = ""
local showAll = false
local addSource = "bound"
local problems = {}
local note, noteTimer = "", 0
local timer = 0

local function say(text) note, noteTimer = text, 3 end

local function keyOf(h)
  if not h then return "" end
  local parts = { h.item.name }
  for _, t in ipairs(arsenal.itemTraits(h)) do parts[#parts + 1] = t.id .. ":" .. t.source end
  return table.concat(parts, "|")
end

local function validate()
  problems = {}
  local T = arsenal.reTraits()
  if not T or not held then return end
  local list = {}
  for i, t in ipairs(traits) do list[i] = { id = t.id, source = t.source } end
  local ok, _, found = pcall(T.validate, held.category, list)
  if ok and type(found) == "table" then problems = found end
end

local function rebuildRows()
  rows = {}
  local have = {}
  for _, t in ipairs(traits) do have[t.id] = true end
  local cat = (not showAll and held and held.category) or "all"
  for _, def in ipairs(all) do
    if arsenal.traitHasCategory(def, cat) and arsenal.traitMatches(def, search) then
      rows[#rows + 1] = { def = def, have = have[def.id] == true }
    end
  end
end

local function reload()
  held = arsenal.heldWeapon()
  heldKey = keyOf(held)
  traits = (held and held.reWeapon) and arsenal.itemTraits(held) or {}
  validate()
  rebuildRows()
end

local function apply(what)
  if not held or not held.reWeapon then return end
  local ok, err = arsenal.replaceHeld(held, arsenal.rebuiltDescriptor(held, traits, nil))
  if ok then
    say(what)
    held = arsenal.heldWeapon() or held
    heldKey = keyOf(held)
  else
    say("not applied: " .. tostring(err))
  end
  validate()
  rebuildRows()
end

function init()
  ui.init("canvas")
  arsenal.paneInit("traiteditor", false)
  all = arsenal.traitList()
  reload()
end

function onSearchChanged()
  search = widget.getText("searchBox") or ""
  rebuildRows()
  ui.scrollTo("all", 1)
end

function uninit()
  arsenal.paneUninit("traiteditor")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

local function nextSource(s)
  for i, v in ipairs(arsenal.SOURCES) do
    if v == s then return arsenal.SOURCES[i % #arsenal.SOURCES + 1] end
  end
  return arsenal.SOURCES[1]
end

local SOURCE_COLOR = { inherent = { 154, 154, 154, 255 }, random = { 201, 166, 255, 255 }, bound = { 255, 214, 110, 255 } }

function update(dt)
  if arsenal.paneUpdate("traiteditor") then return end
  noteTimer = math.max(0, noteTimer - dt)
  timer = timer - dt
  if timer <= 0 then
    timer = 0.3
    -- follow weapon swaps and changes made elsewhere (cards, the bench)
    local now = arsenal.heldWeapon()
    if keyOf(now) ~= heldKey then reload() end
  end

  ui.begin()
  local w, h = ui.size()

  -- ---------------- left: the held weapon
  local lx, lw = 6, 200
  local y = 5
  if not held then
    ui.text(lx, y, "Hold a re-weapon in the primary hand\n(on the action bar).", { color = ui.colors.warn, wrap = lw })
  elseif not held.reWeapon then
    ui.text(lx, y, tostring(held.item.name) .. "\nis not a re-weapon.", { color = ui.colors.warn, wrap = lw })
  else
    ui.text(lx, y, tostring(held.config and held.config.shortdescription or held.item.name), { size = 8 })
    y = y + 11
    ui.text(lx, y, tostring(held.item.name) .. "  |  " .. tostring(held.category), { color = ui.colors.dim, size = 6 })
    y = y + 12
    ui.text(lx, y, "Traits on the weapon (" .. #traits .. ")", { color = ui.colors.title })
    y = y + 10
    local rowH = 14
    local removeAt, moveAt
    for i, t in ipairs(traits) do
      if i > 9 then break end
      local def = arsenal.traitDef(t.id)
      ui.rect(lx, y, lw, rowH - 1, i % 2 == 0 and ui.colors.rowAlt or ui.colors.row)
      ui.text(lx + 3, y + 3, "^" .. arsenal.rarityColor(def and def.rarity or "common") .. ";" .. tostring(def and def.name or (t.id .. " ?")))
      if ui.button("src" .. i, lx + lw - 76, y + 1, 40, rowH - 3, t.source, { size = 6, textColor = SOURCE_COLOR[t.source] }) then
        t.source = nextSource(t.source)
        apply(t.id .. " is now " .. t.source)
      end
      if ui.button("up" .. i, lx + lw - 34, y + 1, 10, rowH - 3, "^", { size = 6, enabled = i > 1 }) then moveAt = i end
      if ui.button("del" .. i, lx + lw - 22, y + 1, 20, rowH - 3, "x", { size = 6, textColor = ui.colors.warn }) then removeAt = i end
      y = y + rowH
    end
    if #traits == 0 then
      ui.text(lx + 3, y + 2, "none: click a trait on the right to add it", { color = ui.colors.dim })
      y = y + rowH
    end
    if moveAt then
      traits[moveAt], traits[moveAt - 1] = traits[moveAt - 1], traits[moveAt]
      apply("order changed")
    end
    if removeAt then
      local id = traits[removeAt].id
      table.remove(traits, removeAt)
      apply("removed " .. id)
    end
    y = y + 4
    if ui.button("clear", lx, y, 60, 12, "Clear all", { enabled = #traits > 0 }) then
      traits = {}
      apply("all traits removed")
    end
    if ui.button("inherent", lx + 64, y, 84, 12, "Back to inherent") then
      traits = {}
      for _, entry in ipairs(held.config and held.config.reTraits or {}) do
        local id = type(entry) == "table" and entry.id or entry
        if type(id) == "string" then traits[#traits + 1] = { id = id, source = "inherent" } end
      end
      apply("back to the item's inherent traits")
    end
    y = y + 18
    if #problems > 0 then
      ui.text(lx, y, "The core will drop:", { color = ui.colors.warn })
      y = y + 9
      for i = 1, math.min(#problems, 4) do
        ui.text(lx + 3, y, "- " .. tostring(problems[i]), { color = ui.colors.warn, size = 6, wrap = lw - 6 })
        y = y + 8
      end
    else
      ui.text(lx, y, "The list passes the core's validation.", { color = ui.colors.good, size = 6 })
    end
  end
  if noteTimer > 0 then ui.text(lx, h - 11, note, { color = ui.colors.good, size = 6, wrap = lw }) end

  -- ---------------- right: every trait
  local rx = 214
  local rw = w - rx - 6
  -- (search box widget at 214, 5)
  if ui.button("showAll", rx + 154, 5, 46, 12, showAll and "all types" or "fitting", { size = 6, active = showAll }) then
    showAll = not showAll
    rebuildRows()
  end
  ui.text(rx, 22, "Add as", { color = ui.colors.dim })
  local sx = rx + 30
  for _, s in ipairs(arsenal.SOURCES) do
    if ui.button("as" .. s, sx, 20, 44, 11, s, { size = 6, active = addSource == s, textColor = SOURCE_COLOR[s] }) then addSource = s end
    sx = sx + 46
  end
  local listY, rowH = 34, 12
  local first, visible = ui.list("all", rx, listY, rw, h - listY - 6, rowH, #rows)
  if #all == 0 then
    ui.text(rx + 6, listY + 8, "No traits are registered.", { color = ui.colors.warn })
  end
  local canEdit = held ~= nil and held.reWeapon ~= nil
  for i = first, math.min(#rows, first + visible - 1) do
    local row = rows[i]
    local y2 = listY + (i - first) * rowH
    local def = row.def
    if ui.row(rx + 1, y2, rw - 7, rowH, i, row.have) and canEdit and not row.have then
      traits[#traits + 1] = { id = def.id, source = addSource }
      apply("added " .. def.id .. " (" .. addSource .. ")")
    end
    ui.text(rx + 5, y2 + 3, "^" .. arsenal.rarityColor(def.rarity) .. ";" .. tostring(def.name))
    ui.text(rx + rw - 10, y2 + 3, row.have and "on weapon" or tostring(def.rarity), { align = "right", color = ui.colors.dim, size = 6 })
  end
  ui.finish()
end
