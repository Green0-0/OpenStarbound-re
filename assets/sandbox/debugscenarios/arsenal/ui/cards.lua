-- Trait card dispenser of the arsenal sandbox.
-- Lists every registered trait (core registry reTraits: /re/traits/*.retrait), grouped by
-- rarity, searchable, filterable by weapon category, and gives:
--   the named card   re_traitcard { traitId = id }
--   random cards     re_traitcard_random
--   extractors       re_traitextractor
-- Item names come from /re/traitcards.config:items when that file exists. With the trait
-- content missing the list is simply empty.
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local ITEMS = { named = "re_traitcard", random = "re_traitcard_random", extractor = "re_traitextractor" }
local itemOk = {}
local all = {}          -- every trait def
local rows = {}         -- { header = rarity } | { def = def }
local search = ""
local category = "all"
local selected
local note, noteTimer = "", 0

local function say(text) note, noteTimer = text, 3 end

local function rebuild()
  rows = {}
  local last
  for _, def in ipairs(all) do
    if arsenal.traitHasCategory(def, category) and arsenal.traitMatches(def, search) then
      if def.rarity ~= last then
        last = def.rarity
        rows[#rows + 1] = { header = def.rarity }
      end
      rows[#rows + 1] = { def = def }
    end
  end
  ui.scrollTo("traits", 1)
end

function init()
  ui.init("canvas")
  arsenal.paneInit("cards", false)
  local cfg = arsenal.try(root.assetJson, "/re/traitcards.config")
  if type(cfg) == "table" and type(cfg.items) == "table" then
    for k in pairs(ITEMS) do
      if type(cfg.items[k]) == "string" then ITEMS[k] = cfg.items[k] end
    end
  end
  for k, name in pairs(ITEMS) do
    itemOk[k] = type(arsenal.try(root.itemConfig, name)) == "table"
  end
  all = arsenal.traitList()
  rebuild()
end

function onSearchChanged()
  search = widget.getText("searchBox") or ""
  rebuild()
end

function uninit()
  arsenal.paneUninit("cards")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

local function give(kind, count, id)
  if not itemOk[kind] then
    say("item " .. ITEMS[kind] .. " is not installed")
    return
  end
  local params = jobject()
  if id then params.traitId = id end
  local ok, err = pcall(player.giveItem, { name = ITEMS[kind], count = count, parameters = params })
  say(ok and string.format("gave %d x %s%s", count, ITEMS[kind], id and (" (" .. id .. ")") or "") or tostring(err))
end

local function categoryLetters(def)
  local out = ""
  for _, c in ipairs(arsenal.CATEGORIES) do
    out = out .. (arsenal.traitHasCategory(def, c) and c:sub(1, 1):upper() or "-")
  end
  return out
end

function update(dt)
  if arsenal.paneUpdate("cards") then return end
  noteTimer = math.max(0, noteTimer - dt)
  ui.begin()
  local w, h = ui.size()

  -- category filter (the search box is a real widget at 6, 5)
  local x = 162
  for _, c in ipairs({ "all", "melee", "staff", "gun" }) do
    if ui.button("cat" .. c, x, 5, 26, 12, c, { active = category == c, size = 6 }) then
      category = c
      rebuild()
    end
    x = x + 28
  end

  -- list
  local listX, listY, listW, listH, rowH = 6, 22, 268, h - 28, 12
  local first, visible = ui.list("traits", listX, listY, listW, listH, rowH, #rows)
  if #all == 0 then
    ui.text(listX + 6, listY + 8, "No traits are registered.\n(reTraits / *.retrait content is missing)", { color = ui.colors.warn })
  elseif #rows == 0 then
    ui.text(listX + 6, listY + 8, "No trait matches the filter.", { color = ui.colors.dim })
  end
  for i = first, math.min(#rows, first + visible - 1) do
    local row = rows[i]
    local y = listY + (i - first) * rowH
    if row.header then
      ui.rect(listX + 1, y, listW - 7, rowH, { 34, 40, 58, 255 })
      ui.text(listX + 5, y + 3, "^" .. arsenal.rarityColor(row.header) .. ";" .. row.header:upper(), { size = 7 })
    else
      local def = row.def
      if ui.row(listX + 1, y, listW - 7, rowH, i, selected == def.id) then selected = def.id end
      ui.text(listX + 5, y + 3, "^" .. arsenal.rarityColor(def.rarity) .. ";" .. tostring(def.name) .. (def.hidden and " ^#9aa4b8;(hidden)" or ""))
      ui.text(listX + listW - 10, y + 3, categoryLetters(def), { align = "right", color = ui.colors.dim, size = 6 })
    end
  end

  -- details + buttons
  local px, pw = 280, w - 286
  local def = selected and arsenal.traitDef(selected)
  local y = 22
  if def then
    ui.text(px, y, "^" .. arsenal.rarityColor(def.rarity) .. ";" .. tostring(def.name), { size = 8, wrap = pw })
    y = y + 12
    ui.text(px, y, tostring(def.rarity) .. "  |  " .. table.concat(def.categories or arsenal.CATEGORIES, ", "), { color = ui.colors.dim, size = 6 })
    y = y + 9
    ui.text(px, y, def.id, { color = ui.colors.dim, size = 6 })
    y = y + 11
    ui.text(px, y, tostring(def.description or ""), { wrap = pw })
    y = y + 50
    local stats = arsenal.statsText(def)
    if stats ~= "" then ui.text(px, y, "stats: " .. stats, { wrap = pw, color = ui.colors.accent, size = 6 }) end
    y = y + 20
    local extras = {}
    if def.script then extras[#extras + 1] = "script" end
    if def.targetScript then extras[#extras + 1] = "target script" end
    if def.animationScript then extras[#extras + 1] = "draw" end
    if type(def.target) == "table" and #def.target > 0 then extras[#extras + 1] = #def.target .. " target mod" end
    if type(def.onHit) == "table" and #def.onHit > 0 then extras[#extras + 1] = #def.onHit .. " on-hit" end
    if #extras > 0 then ui.text(px, y, table.concat(extras, " | "), { color = ui.colors.dim, size = 6, wrap = pw }) end
  else
    ui.text(px, y, "Select a trait to see it and get its card.", { color = ui.colors.dim, wrap = pw })
  end

  local by = h - 96
  ui.separator(px, by - 4, pw)
  ui.text(px, by, "Named card (bound)", { color = ui.colors.title })
  if ui.button("give1", px, by + 10, 62, 12, "Give card", { enabled = def ~= nil and itemOk.named }) then give("named", 1, def.id) end
  if ui.button("give5", px + 66, by + 10, 28, 12, "x5", { enabled = def ~= nil and itemOk.named }) then give("named", 5, def.id) end
  ui.text(px, by + 28, "Random trait card", { color = ui.colors.title })
  if ui.button("rnd1", px, by + 38, 62, 12, "Give", { enabled = itemOk.random }) then give("random", 1) end
  if ui.button("rnd10", px + 66, by + 38, 28, 12, "x10", { enabled = itemOk.random }) then give("random", 10) end
  ui.text(px, by + 56, "Trait extractor", { color = ui.colors.title })
  if ui.button("ext1", px, by + 66, 62, 12, "Give", { enabled = itemOk.extractor }) then give("extractor", 1) end
  if ui.button("ext5", px + 66, by + 66, 28, 12, "x5", { enabled = itemOk.extractor }) then give("extractor", 5) end

  local missing = {}
  for k, name in pairs(ITEMS) do if not itemOk[k] then missing[#missing + 1] = name end end
  if noteTimer > 0 then
    ui.text(px, h - 12, note, { color = ui.colors.good, size = 6, wrap = pw })
  elseif #missing > 0 then
    ui.text(px, h - 12, "missing items: " .. table.concat(missing, ", "), { color = ui.colors.warn, size = 6, wrap = pw })
  else
    ui.text(px, h - 12, #rows .. " rows, " .. #all .. " traits registered", { color = ui.colors.dim, size = 6 })
  end
  ui.finish()
end
