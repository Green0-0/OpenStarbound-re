-- offline run of the Trait Bench pane script and the card build script against mocked
-- widget / player / pane tables: item conservation through every path, no script errors.
dofile("mock.lua")
local RE = "/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/re"
local function T(id, rarity, cats) ASSETS["/re/traits/" .. id .. ".retrait"] = { id = id, name = "N " .. id, description = "A fairly long description of " .. id .. " that needs wrapping in the tooltip.", rarity = rarity, categories = cats } end
T("t_c1", "common") T("t_c2", "common") T("t_u1", "uncommon") T("t_l1", "legendary", {"melee"})
local items = {}
for path, a in pairs(ASSETS) do if type(a) == "table" and a.itemName then items[a.itemName] = a end end
root.itemConfig = function(d)
  local a = items[type(d) == "string" and d or d.name]
  if not a then error("no item") end
  return { config = DEEPCOPY(a), parameters = DEEPCOPY(type(d) == "table" and d.parameters or {}) }
end
root.assetOrigin = function(p) return (ASSETS[p] or io.open(RE .. p)) and "x" or nil end
root.imageSize = function() return {16, 16} end
local fails = 0
local function check(c, name, extra) if c then print("ok   " .. name) else fails = fails + 1 print("FAIL " .. name .. " " .. tostring(extra)) end end

-- build script
dofile(RE .. "/items/buildscripts/re_buildtraitcard.lua")
local cfg, params = build("/items/re/traits/", DEEPCOPY(items.re_traitcard), { traitId = "t_l1" }, 1, 0)
check(cfg.shortdescription == "N t_l1 Card" and cfg.rarity == "Legendary" and cfg.inventoryIcon == "/items/re/traits/card_legendary.png", "card build", cfg.shortdescription)
check(next(params) == "traitId" and next(params, "traitId") == nil, "card parameters untouched (stacking)")
cfg = build("/items/re/traits/", DEEPCOPY(items.re_traitcard), {}, 1, 0)
check(cfg.shortdescription == "Blank Trait Card", "blank card")
ASSETS["/re/traits/t_c1.retrait"].icon = "/interface/re/traitbench/trait_rare.png"
resetRequire() reTraits, reTraitCards, re = nil, nil, nil
dofile(RE .. "/items/buildscripts/re_buildtraitcard.lua")
cfg = build("/items/re/traits/", DEEPCOPY(items.re_traitcard), { traitId = "t_c1" }, 1, 0)
check(type(cfg.inventoryIcon) == "table" and cfg.inventoryIcon[2].scale == 0.5, "card with trait icon")

-- pane
local W = { text = {}, visible = {}, image = {}, slot = {}, enabled = {}, buttons = {} }
widget = {
  setText = function(n, v) assert(type(v) == "string", n) W.text[n] = v end,
  setVisible = function(n, v) W.visible[n] = v end,
  setImage = function(n, v) assert(type(v) == "string", n) W.image[n] = v end,
  setItemSlotItem = function(n, v) W.slot[n] = v end,
  setButtonEnabled = function(n, v) W.enabled[n] = v end,
  setButtonImages = function(n, v) assert(type(v) == "table" and v.base, n) W.buttons[n] = v end,
  inMember = function(n, pos) return n == pos end,
}
local P = { inv = {}, swap = nil, props = {}, hand = nil }
local function count(name) local n = 0 for _, i in ipairs(P.inv) do if i.name == name then n = n + (i.count or 1) end end return n end
player = {
  getProperty = function(k) return DEEPCOPY(P.props[k]) end,
  setProperty = function(k, v) P.props[k] = DEEPCOPY(v) end,
  giveItem = function(i) assert(i and i.name) P.inv[#P.inv + 1] = DEEPCOPY(i) end,
  swapSlotItem = function() return DEEPCOPY(P.swap) end,
  setSwapSlotItem = function(i) P.swap = DEEPCOPY(i) end,
  primaryHandItem = function() return DEEPCOPY(P.hand) end,
  altHandItem = function() return nil end,
  consumeItem = function(d) if P.hand and P.hand.name == d.name and P.hand.count >= 1 then P.hand.count = P.hand.count - 1 return { name = d.name, count = 1, parameters = DEEPCOPY(d.parameters) } end return nil end,
}
pane = { playSound = function() end, dismiss = function() end }
local paneCfg = ASSETS["/interface/re/traitbench/traitbench.config"]
config = { getParameter = function(k, d) local v = paneCfg[k] if v == nil then return d end return DEEPCOPY(v) end }
-- every image / sound the pane config names exists
local missing = {}
local function walk(v) if type(v) == "table" then for _, x in pairs(v) do walk(x) end elseif type(v) == "string" and v:match("^/.*%.%a%a%a$") and not v:find("<") then
  local f = io.open(RE .. v) or io.open("/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla" .. v) if f then f:close() else missing[#missing + 1] = v end end end
walk(paneCfg) walk(ASSETS["/re/traitcards.config"])
check(#missing == 0, "all referenced assets exist", table.concat(missing, " "))
for i = 1, 10 do local f = io.open(RE .. "/interface/re/traitbench/tooltip_" .. i .. ".png") check(f ~= nil, "tooltip_" .. i) if f then f:close() end end

self = {}
resetRequire() reTraits, reTraitCards, re = nil, nil, nil
dofile(RE .. "/interface/re/traitbench/traitbench.lua")
local function tick(n) for _ = 1, n or 1 do update(1 / 60) end end
local SWORD = { name = "re_ref_sword", count = 1, parameters = { reUid = "U", reEnergy = 33, reTraits = { { id = "t_c1", source = "inherent" } } } }

P.hand = { name = "re_traitcard", count = 2, parameters = { traitId = "t_u1" } }
paneCfg.reAutoLoad = true
init() tick(3)
check(W.slot.toolSlot and W.slot.toolSlot.name == "re_traitcard" and P.hand.count == 1, "auto-load takes one card from the hand")
check(W.enabled.btnApply == false and W.text.lblPreview:find("Place a weapon"), "no weapon: apply disabled", W.text.lblPreview)
P.swap = { name = "re_traitcard_random", count = 1, parameters = {} }
slotLeft("weaponSlot") tick()
check(P.swap ~= nil and W.slot.weaponSlot == nil, "weapon slot refuses a card")
P.swap = DEEPCOPY(SWORD)
slotLeft("toolSlot") tick()
check(P.swap ~= nil and W.slot.toolSlot.name == "re_traitcard", "card slot refuses a weapon")
slotLeft("weaponSlot") tick()
check(P.swap == nil and W.slot.weaponSlot.name == "re_ref_sword", "weapon placed")
check(W.enabled.btnApply == true and W.text.lblPreview:find("Adds"), "preview adds", W.text.lblPreview)
check(W.text.rowName1:find("N t_c1") and W.text.rowSource1:find("INHERENT") and W.text.rowName2:find("N t_u1"), "rows: inherent + ghost", W.text.rowName2)
check(type(createTooltip("row1")) == "table" and createTooltip("row3") == nil and createTooltip("row2") ~= nil, "tooltips")
check(P.props.reTraitBench ~= nil and next(P.props.reTraitBench) ~= nil, "mirror written")
apply() tick()
check(#W.slot.weaponSlot.parameters.reTraits == 2 and W.slot.weaponSlot.parameters.reTraits[2].source == "bound" and W.slot.toolSlot == nil, "applied, card used up")
check(W.slot.weaponSlot.parameters.reUid == "U" and W.slot.weaponSlot.parameters.reEnergy == 33, "uid / energy kept")
check(W.visible.rowFlash2 == true and W.enabled.btnApply == false, "flash + cooldown")
apply() tick(60)
check(W.visible.rowFlash2 == false, "flash ends")
-- extractor
P.swap = { name = "re_traitextractor", count = 1, parameters = {} }
slotLeft("toolSlot") tick()
check(W.enabled.btnApply == true and W.buttons.row2.base:find("rowselected"), "extractor auto-selects the only bound trait", W.text.lblPreview)
selectRow("row1", { index = 1 }) tick()
check(W.enabled.btnApply == false and W.text.lblPreview:find("inherent"), "inherent refused", W.text.lblPreview)
selectRow("row2", { index = 2 }) tick()
apply() tick()
check(#W.slot.weaponSlot.parameters.reTraits == 1 and W.slot.toolSlot == nil and count("re_traitcard") == 1 and P.inv[1].parameters.traitId == "t_u1", "extract returns the card to the inventory")
-- random with reveal
P.swap = { name = "re_traitcard_random", count = 3, parameters = {} }
slotLeft("toolSlot") tick(80)
apply() tick(5)
check(W.slot.toolSlot.count == 2 and #W.slot.weaponSlot.parameters.reTraits == 2, "random applied")
tick(120)
check(W.text.rowSource2:find("RANDOM"), "random row shown after reveal", W.text.rowSource2)
-- take the weapon out with the cursor, put it back, close
slotLeft("weaponSlot")
check(P.swap and P.swap.name == "re_ref_sword" and W.slot.weaponSlot == nil, "weapon to cursor")
slotLeft("weaponSlot")
slotRight("toolSlot")
check(count("re_traitcard_random") == 2 and W.slot.toolSlot == nil, "right click returns the stack")
dismissed() uninit()
check(count("re_ref_sword") == 1 and P.props.reTraitBench == nil, "close returns the weapon once, mirror cleared", count("re_ref_sword"))
-- orphan recovery and takeover
P.inv = {}
P.props.reTraitBench = { dead = { weapon = DEEPCOPY(SWORD), stamp = os.time() - 60 }, live = { tool = { name = "re_traitextractor", count = 1, parameters = {} }, stamp = os.time() } }
paneCfg.reAutoLoad = false
init() tick()
check(count("re_ref_sword") == 1 and P.props.reTraitBench.dead == nil and P.props.reTraitBench.live ~= nil and count("re_traitextractor") == 0, "orphan recovered, live entry untouched")
P.swap = DEEPCOPY(SWORD) slotLeft("weaponSlot") tick()
P.props.reTraitBench[self.id] = nil      -- someone adopted our entry
tick(30)
check(W.slot.weaponSlot == nil, "taken-over pane forgets its items")
P.inv = {}
dismissed()
check(#P.inv == 0, "and does not return them again")
print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
