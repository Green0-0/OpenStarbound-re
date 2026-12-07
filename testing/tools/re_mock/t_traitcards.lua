-- offline test of /scripts/re/traitcards.lua (rules of trait cards / extractor)
dofile("mock.lua")
local function T(id, rarity, cats, hidden) ASSETS["/re/traits/" .. id .. ".retrait"] = { id = id, name = "N " .. id, description = "D " .. id, rarity = rarity, categories = cats, hidden = hidden } end
T("t_c1", "common") T("t_c2", "common") T("t_c3", "common") T("t_u1", "uncommon") T("t_r1", "rare")
T("t_l1", "legendary", {"melee"}) T("t_l2", "legendary", {"melee"}) T("t_gun", "common", {"gun"}) T("t_hidden", "common", nil, true)
local items = {}
for path, a in pairs(ASSETS) do if type(a) == "table" and a.itemName then items[a.itemName] = a end end
root.itemConfig = function(d)
  local name = type(d) == "string" and d or d.name
  local a = items[name]
  if not a then error("no item " .. tostring(name)) end
  local params = DEEPCOPY(type(d) == "table" and d.parameters or {})
  if params.reTraits == nil and a.reTraits then params.reTraits = DEEPCOPY(a.reTraits) for _, e in ipairs(params.reTraits) do e.source = e.source or "inherent" end end
  return { config = DEEPCOPY(a), parameters = params }
end
root.assetOrigin = function(p) return ASSETS[p] and "x" or nil end
require "/scripts/re/traitcards.lua"
local C = reTraitCards
local fails = 0
local function check(c, name, extra) if c then print("ok   " .. name) else fails = fails + 1 print("FAIL " .. name .. " " .. tostring(extra)) end end
local function card(id, n) return { name = "re_traitcard", count = n or 1, parameters = { traitId = id } } end
local RANDOM, EXTRACT = { name = "re_traitcard_random", count = 2, parameters = {} }, { name = "re_traitextractor", count = 1, parameters = {} }
local function sword(traits) return { name = "re_ref_sword", count = 1, parameters = { reUid = "uid-1", reEnergy = 42, reTraits = traits } } end
local function ids(w) local o = {} for _, e in ipairs(w.parameters.reTraits) do o[#o + 1] = e.id .. ":" .. e.source end return table.concat(o, ",") end

check(C.isWeapon("re_ref_sword") and not C.isWeapon("re_traitcard"), "isWeapon")
check(C.toolKind(card("t_c1")) == "named" and C.toolKind(RANDOM) == "random" and C.toolKind(EXTRACT) == "extractor" and C.toolKind("re_ref_sword") == nil, "toolKind")
check(C.plan(nil, card("t_c1")).reason == "noWeapon" and C.plan(sword({}), nil).reason == "noTool" and C.plan(card("t_c1"), RANDOM).reason == "notWeapon", "missing things")

-- add
local r = C.apply(sword({}), card("t_c1", 3))
check(r.ok and r.action == "add" and ids(r.weapon) == "t_c1:bound", "named add", r.reason)
check(r.weapon.parameters.reUid == "uid-1" and r.weapon.parameters.reEnergy == 42, "uid/energy kept")
check(r.tool and r.tool.count == 2 and r.tool.parameters.traitId == "t_c1", "stack decremented")
check(C.apply(sword({}), card("t_c1", 1)).tool == nil, "last card consumed")
-- duplicate / category / unknown
check(C.plan(r.weapon, card("t_c1")).reason == "duplicate", "duplicate refused")
check(C.plan(r.weapon, card("t_c1"), 1).reason == "duplicate", "duplicate refused even replacing itself")
check(C.plan(sword({}), card("t_gun")).reason == "category", "category refused")
check(C.plan(sword({}), card("t_gun")).message:find("melee weapons", 1, true) ~= nil, "category message", C.plan(sword({}), card("t_gun")).message)
check(C.plan(sword({}), card("nope")).reason == "unknownTrait" and C.plan(sword({}), { name = "re_traitcard", count = 1, parameters = {} }).reason == "unknownTrait", "unknown trait")
-- full
local full = sword({ { id = "t_c1", source = "inherent" }, { id = "t_c2", source = "bound" }, { id = "t_c3", source = "random" }, { id = "t_u1", source = "bound" } })
local p = C.plan(full, card("t_r1"))
check(p.reason == "fullSelect" and p.needsSelection, "full needs selection")
check(C.plan(full, card("t_r1"), 1).reason == "inherent", "inherent cannot be replaced")
p = C.plan(full, card("t_r1"), 2)
check(p.ok and p.action == "replace" and p.destroysCard and p.message:find("destroyed"), "replace bound warns", p.message)
p = C.plan(full, card("t_r1"), 3)
check(p.ok and not p.destroysCard, "replace random no warning")
r = C.apply(full, card("t_r1"), 2)
check(r.ok and ids(r.weapon) == "t_c1:inherent,t_r1:bound,t_c3:random,t_u1:bound" and #r.returned == 0, "replace result", r.ok and ids(r.weapon))
check(ids(full) == "t_c1:inherent,t_c2:bound,t_c3:random,t_u1:bound", "input not mutated")
local allInh = sword({ { id = "t_c1" }, { id = "t_c2" }, { id = "t_c3" }, { id = "t_u1" } })
check(C.plan(allInh, RANDOM).reason == "fullInherent", "all inherent")
-- legendary
local leg = sword({ { id = "t_l1", source = "bound" }, { id = "t_c1", source = "bound" } })
p = C.plan(leg, card("t_l2"))
check(p.reason == "legendarySelect" and p.suggest == 1, "second legendary refused, suggests row")
check(C.plan(leg, card("t_l2"), 2).reason == "legendarySelect", "legendary cannot replace a non-legendary")
check(C.plan(leg, card("t_l2"), 1).ok, "legendary replaces the legendary")
check(C.plan(sword({ { id = "t_l1", source = "inherent" } }), card("t_l2")).reason == "legendaryInherent", "inherent legendary")
check(C.apply(sword({}), card("t_l1")).ok, "first legendary ok")
-- random
local seen = {}
for i = 1, 400 do
  r = C.apply(leg, RANDOM)
  assert(r.ok, r.reason)
  seen[r.added.id] = (seen[r.added.id] or 0) + 1
  assert(r.added.source == "random")
end
check(not seen.t_hidden and not seen.t_gun and not seen.t_l1 and not seen.t_l2 and not seen.t_c1 and not seen.re_ref_power, "random honours hidden/category/legendary/duplicate")
check(seen.t_c2 and seen.t_c3 and seen.t_u1 and seen.t_r1, "random reaches every valid trait")
check((seen.t_c2 + seen.t_c3) > seen.t_u1 and seen.t_u1 > seen.t_r1, "rarity weighting", (seen.t_c2 + seen.t_c3) .. "/" .. seen.t_u1 .. "/" .. seen.t_r1)
local n = 0
for i = 1, 300 do if C.apply(sword({}), RANDOM).added.id:match("^t_l") then n = n + 1 end end
check(n < 25, "legendary is rare (2%)", n)
for i = 1, 50 do r = C.apply(full, RANDOM, 3) assert(r.ok and r.added.id ~= "t_c3" and r.index == 3 and r.weapon.parameters.reTraits[3].source == "random") end
check(true, "random replace never rerolls the same trait")
check(C.plan(full, RANDOM).reason == "fullSelect" and C.plan(full, RANDOM, 1).reason == "inherent", "random full / inherent")
check(C.apply(sword({}), RANDOM, nil, { roll = "t_u1" }).added.id == "t_u1" and not C.apply(sword({}), RANDOM, nil, { roll = "t_gun" }).ok and not C.apply(sword({}), RANDOM, nil, { roll = "t_hidden" }).ok, "forced roll validated")
check(C.apply(sword({}), RANDOM).tool.count == 1, "random card consumed")
-- extractor
p = C.plan(full, EXTRACT)
check(p.reason == "extractSelect" and p.suggest == nil, "extract needs selection (two bound)")
check(C.plan(leg and sword({ { id = "t_c1", source = "random" }, { id = "t_c2", source = "bound" } }), EXTRACT).suggest == 2, "extract suggests the only bound")
check(C.plan(full, EXTRACT, 1).reason == "extractInherent" and C.plan(full, EXTRACT, 3).reason == "extractRandom", "extract refuses inherent / random")
check(C.plan(sword({ { id = "t_c1", source = "random" } }), EXTRACT).reason == "extractNone", "extract none")
r = C.apply(full, EXTRACT, 4)
check(r.ok and ids(r.weapon) == "t_c1:inherent,t_c2:bound,t_c3:random" and r.tool == nil, "extract result", r.ok and ids(r.weapon))
check(#r.returned == 1 and r.returned[1].name == "re_traitcard" and r.returned[1].parameters.traitId == "t_u1" and r.returned[1].count == 1, "extract returns the card")
check(r.weapon.parameters.reUid == "uid-1" and r.weapon.parameters.reEnergy == 42, "extract keeps uid/energy")
r = C.apply(sword({ { id = "t_c2", source = "bound" } }), EXTRACT, 1)
check(r.ok and #r.weapon.parameters.reTraits == 0 and r.weapon.parameters.reTraits ~= nil, "extract last trait leaves an empty list (not nil)")
-- inherent traits from the item config (descriptor without parameters)
ASSETS["/x/inh.activeitem"] = { itemName = "t_inh", reWeapon = { category = "staff" }, reTraits = { { id = "t_c1" } } }
items.t_inh = ASSETS["/x/inh.activeitem"]
r = C.apply({ name = "t_inh", count = 1, parameters = {} }, card("t_c2"))
check(r.ok and ids(r.weapon) == "t_c1:inherent,t_c2:bound", "inherent list kept when first card is applied", r.ok and ids(r.weapon))
check(C.plan({ name = "t_inh" }, card("t_l1")).reason == "category", "melee legendary refused on staff")
check(C.traitInfo("nope").known == false and C.traitInfo("t_c1").icon == "/interface/re/traitbench/trait_common.png", "traitInfo fallback icon")
print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
