-- Cooking Lab debug pane (ScriptPane; `scenario` exists while the debug scenario runs, but
-- everything except Rebuild / Reset / Exit / monsters also works without it).
-- Talks to the cooking runtime only through its contract (doc/cooking-overhaul/DESIGN.md):
-- cookgen for rolls, the `cook.eat` status message, status properties cookQueue / cookTotals,
-- the `food` resource and the player property cookRecipes.

require "/debugscenarios/cooking/lib/cooklab.lua"

local MAX_LINES = 13
local STANDARD_FOODS = { "cookedalienmeat", "cookedfish", "bakedpotato", "toast", "cookedribmeat", "boiledrice" }

-- ---------------------------------------------------------------- helpers
local function out(text, color)
  text = tostring(text or "")
  for line in text:gmatch("[^\n]+") do sb.logInfo("[cooking lab] %s", line) end
  local lines = {}
  for line in text:gmatch("[^\n]+") do
    if #lines >= MAX_LINES then lines[#lines + 1] = "^gray;... (full text in starbound.log)"; break end
    lines[#lines + 1] = line
  end
  widget.setText("output", (color and ("^" .. color .. ";") or "") .. table.concat(lines, "\n"))
end

local function fail(text) out(text, "red") end

local function cycle(list, idx, d)
  return (idx - 1 + d) % #list + 1
end

local function planet() return self.planets[self.planetIdx] end
local function itype() return cooklab.INGREDIENT_TYPES[self.itypeIdx] end
local function rarity() return cooklab.RARITIES[self.rarityIdx] end
local function home() return cooklab.fakeWorld(planet(), self.tier, 1) end

local function numberBox(name, default)
  local v = tonumber(widget.getText(name))
  if v == nil then return default end
  return v
end

local function seed()
  local s = tonumber(widget.getText("seedBox"))
  if s then return math.floor(s) end
  return math.random(1, 1000000000)
end

local function refresh()
  widget.setText("planet", planet())
  widget.setText("tier", "T" .. self.tier)
  widget.setText("itype", itype())
  widget.setText("rarity", rarity())
  widget.setText("match", tostring(self.match))
end

local function give(item)
  if item then player.giveItem(item) end
  return item ~= nil
end

local function eat(cookFood)
  -- exactly what the engine sends when a cook_food is consumed (count-1 descriptor)
  world.sendEntityMessage(player.id(), "cook.eat", cooklab.foodItem(cookFood, 1))
end

local function requireGen()
  local gen, err = cooklab.gen()
  if not gen then fail(err) end
  return gen
end

-- ---------------------------------------------------------------- lifecycle
function init()
  if scenario and scenario.setData then pcall(scenario.setData, "cooking.paneOpen", true) end
  math.randomseed(math.floor((os and os.time and os.time() or 0) + (sb.nrand and sb.nrand() * 1000 or 0)))
  self.planets = cooklab.planetTypes()
  self.planetIdx = 1
  for i, p in ipairs(self.planets) do if p == "forest" then self.planetIdx = i end end
  self.tier = 3
  self.itypeIdx = 1
  self.rarityIdx = 1
  self.match = 2
  refresh()
  local gen, err = cooklab.gen()
  out(gen and "Ready. Kitchen stations left, chests middle, crops right, monster pen far right. F5 or the x button hides / shows this pane (Escape does not close it)."
    or ("^red;" .. tostring(err) .. "^reset;\nThe kitchen and recipe tools need the cook assets."))
end

-- open/close bookkeeping for the host's F5 toggle (Hud panes with no source entity can be opened
-- more than once, so the host only opens one when none is up, and asks it to close otherwise)
local function setData(k, v) if scenario and scenario.setData then pcall(scenario.setData, k, v) end end
local function getData(k) if scenario and scenario.getData then local ok, v = pcall(scenario.getData, k); return ok and v or nil end end

function update(dt)
  if getData("cooking.closePane") then
    setData("cooking.closePane", nil)
    pane.dismiss()
  end
end

function uninit()
  setData("cooking.paneOpen", nil)
end

function closePane()
  if interface and interface.queueMessage then pcall(interface.queueMessage, "Cooking Lab hidden: press ^#5adcff;F5^reset; to show it again", 5) end
  pane.dismiss()
end

function blurTextbox(name) widget.blur(name) end

-- ---------------------------------------------------------------- selectors
function planetPrev() self.planetIdx = cycle(self.planets, self.planetIdx, -1); refresh() end
function planetNext() self.planetIdx = cycle(self.planets, self.planetIdx, 1); refresh() end
function tierPrev() self.tier = (self.tier - 2) % 7 + 1; refresh() end
function tierNext() self.tier = self.tier % 7 + 1; refresh() end
function itypePrev() self.itypeIdx = cycle(cooklab.INGREDIENT_TYPES, self.itypeIdx, -1); refresh() end
function itypeNext() self.itypeIdx = cycle(cooklab.INGREDIENT_TYPES, self.itypeIdx, 1); refresh() end
function rarityPrev() self.rarityIdx = cycle(cooklab.RARITIES, self.rarityIdx, -1); refresh() end
function rarityNext() self.rarityIdx = cycle(cooklab.RARITIES, self.rarityIdx, 1); refresh() end
function matchPrev() self.match = (self.match + 2) % 3; refresh() end
function matchNext() self.match = (self.match + 1) % 3; refresh() end

-- ---------------------------------------------------------------- scenario
function exitScenario() if scenario then scenario.exit() end end
function restartScenario() if scenario then scenario.restart() end end

function rebuildKitchen()
  if not scenario then return fail("needs the debug scenario (serverCall)") end
  local ok, report = pcall(scenario.serverCall, "setupKitchen", true)
  if not ok then return fail(report) end
  out("Kitchen rebuilt:\n" .. table.concat(report or {}, "\n"))
end

-- ---------------------------------------------------------------- recipes
local function rollN()
  if not requireGen() then return nil end
  local n = math.max(1, math.min(40, math.floor(numberBox("countBox", 3))))
  local s0 = seed()
  local w = home()
  local list, lines = {}, {}
  for i = 0, n - 1 do
    local rec, err = cooklab.rollRecipe(w, s0 + i)
    if not rec then
      lines[#lines + 1] = "^red;seed " .. (s0 + i) .. ": " .. tostring(err)
    else
      list[#list + 1] = rec
      lines[#lines + 1] = string.format("%s (%s) T%s seed %d: %s", tostring(rec.name or rec.recipe), tostring(rec.recipe),
        tostring(rec.tier), s0 + i, cooklab.describeList(rec.buffs))
    end
  end
  return list, lines, w
end

function giveRecipes()
  local list, lines, w = rollN()
  if not list then return end
  for _, rec in ipairs(list) do give(cooklab.recipeItem(rec)) end
  out(string.format("Gave %d recipes rolled on %s:\n%s", #list, w.name, table.concat(lines, "\n")))
end

function learnRecipes()
  local list, lines, w = rollN()
  if not list then return end
  local known = player.getProperty("cookRecipes") or {}
  for _, rec in ipairs(list) do known[rec.uid or (rec.recipe .. "/" .. tostring(rec.seed))] = rec end
  player.setProperty("cookRecipes", known)
  out(string.format("Learned %d recipes rolled on %s:\n%s", #list, w.name, table.concat(lines, "\n")))
end

-- ---------------------------------------------------------------- ingredients
function giveIngredients()
  if not requireGen() then return end
  local r = rarity()
  local item
  if itype() == "meat" or itype() == "fish" then
    item = cooklab.ingredient(itype(), home(), 20)
  elseif r == "common" then
    item = cooklab.ingredient(itype(), home(), 20)
  else
    item = cooklab.ingredient(itype(), home(), 20, r)
  end
  if not give(item) then return fail("no " .. r .. " " .. itype() .. " found (crops.config / meats.config?)") end
  local info = cooklab.try(cookgen.ingredient, item) or {}
  local world = item.parameters.cook.world
  out(string.format("Gave 20 %s (%s %s) from %s\nlatents: %s", item.name, itype(), tostring(info.display or r),
    tostring(world and world.name), cooklab.describeList(info.latents)))
end

-- the same type from the selected planet and two others (effectiveness tests)
function giveMixed()
  if not requireGen() then return end
  local lines = {}
  for n = 1, 3 do
    local w = cooklab.fakeWorld(planet(), self.tier, n)
    local item = cooklab.ingredient(itype(), w, 5)
    if give(item) then lines[#lines + 1] = string.format("5 %s from %s%s", item.name, w.name, n == 1 and " (matches recipes rolled here)" or "") end
  end
  out(table.concat(lines, "\n"))
end

function giveSeeds()
  if not requireGen() then return end
  local crop = cooklab.cropsOfType(itype())[1]
  local entry = crop and cooklab.crops()[crop]
  if not entry or type(entry.seeds) ~= "table" or not entry.seeds[1] then return fail("no seed for type " .. itype()) end
  local tag = rarity() == "common" and cooklab.try(cookgen.resolvePlant, { kind = "plant", crop = crop, world = home(), seed = 4242 })
    or cooklab.findVariety(crop, rarity(), planet(), self.tier)
  if not tag then return fail("no " .. rarity() .. " variety of " .. crop) end
  give({ name = entry.seeds[1], count = 10, parameters = { cook = tag } })
  local info = cooklab.try(cookgen.variety, tag) or {}
  out(string.format("Gave 10 %s (%s, %s) - plant them on the tilled strip.", entry.seeds[1], tostring(info.name), tostring(info.rarity)))
end

-- one stack of everything a rolled recipe needs, half from the recipe's planet
function giveFullSet()
  local list = rollN()
  if not list or not list[1] then return end
  local rec = list[1]
  local ings, err = cooklab.ingredientsFor(rec, self.match)
  if not ings then return fail(err) end
  give(cooklab.recipeItem(rec))
  local names = {}
  for _, it in ipairs(ings) do
    it.count = (it.count or 1) * 5
    give(it)
    names[#names + 1] = it.count .. " " .. it.name
  end
  out(string.format("Recipe %s + ingredients for 5 (%d matching slots):\n%s", tostring(rec.name or rec.recipe), self.match, table.concat(names, ", ")))
end

-- ---------------------------------------------------------------- foods
local function makeFood(offset)
  local food, res = cooklab.testFood(planet(), self.tier, seed() + (offset or 0), self.match)
  if not food then fail(res) end
  return food, res
end

local function foodLine(food)
  return string.format("%s T%s fill %s eff %.2f: %s | latents: %s", tostring(food.name), tostring(food.tier), tostring(food.fill),
    tonumber(food.effectiveness) or 0, cooklab.describeList(food.buffs), cooklab.describeList(food.latents))
end

function eatOne()
  local food = makeFood(0)
  if not food then return end
  eat(food)
  out("Ate " .. foodLine(food))
end

function eatThree()
  local lines = {}
  for i = 0, 2 do
    local food = makeFood(i * 17)
    if not food then return end
    eat(food)
    lines[#lines + 1] = "Ate " .. foodLine(food)
  end
  out(table.concat(lines, "\n"))
end

function giveFoods()
  local food = makeFood(0)
  if not food then return end
  give(cooklab.foodItem(food, 5))
  out("Gave 5x " .. foodLine(food))
end

function giveStandard()
  local names = {}
  for _, name in ipairs(STANDARD_FOODS) do
    if give(cooklab.itemExists(name) and { name = name, count = 3 } or nil) then names[#names + 1] = name end
  end
  local crop = cooklab.cropsOfType("vegetable")[1] or cooklab.cropsOfType("fruit")[1]
  if give(crop and { name = crop, count = 3 } or nil) then names[#names + 1] = crop .. " (raw)" end
  out("Gave campfire standard foods (weakening): " .. table.concat(names, ", "))
end

-- ---------------------------------------------------------------- queue / gauge
function showQueue()
  out(cooklab.queueText(status.statusProperty("cookQueue"), status.resourceMax("food")))
end

function printTotals()
  out(cooklab.totalsText(status.statusProperty("cookTotals")))
end

function clearQueue()
  -- the queue runtime keeps its own copy: ask it (local message), the property is only a fallback
  world.sendEntityMessage(player.id(), "cook.clearQueue")
  status.setResource("food", 0)
  out("Queue cleared, food 0.")
end

function die()
  status.setResource("health", 0)
  out("Killed the player: after respawn the queue holds only a plain entry, no totals, food full.")
end

local function setFoodPercent(p)
  local max = status.resourceMax("food") or 100
  status.setResource("food", max * math.max(0, math.min(100, p)) / 100)
  out(string.format("food set to %.0f%% (%.1f / %.1f)", p, max * p / 100, max))
end
function setFood() setFoodPercent(numberBox("foodBox", 50)) end
function setFood0() setFoodPercent(0) end
function setFood50() setFoodPercent(50) end
function setFood100() setFoodPercent(100) end

function showStats()
  local lines = { string.format("food %.1f / %.1f", status.resource("food") or 0, status.resourceMax("food") or 0) }
  for _, s in ipairs({ "maxHealth", "maxEnergy", "powerMultiplier", "protection", "reFood_damage", "reFood_attackSpeed",
      "fireResistance", "iceResistance", "electricResistance", "poisonResistance" }) do
    lines[#lines + 1] = string.format("%s = %.3f", s, status.stat(s) or 0)
  end
  out(table.concat(lines, "\n"))
end

-- ---------------------------------------------------------------- monsters
function spawnMonster()
  if not scenario then return fail("needs the debug scenario (serverCall)") end
  local name = widget.getText("monsterBox")
  if name == nil or name == "" then name = "poptop" end
  local ok, ids = pcall(scenario.serverCall, "spawnMonsters", name, self.tier, 1)
  if not ok then return fail(ids) end
  out(string.format("Spawned %d %s (level %d) in the pen. Kill it (or press Kill): its meat is tagged with this world.", #(ids or {}), name, self.tier))
end

function killPen()
  if not scenario then return fail("needs the debug scenario (serverCall)") end
  local ok, n = pcall(scenario.serverCall, "killPen")
  if not ok then return fail(n) end
  out(string.format("Killed %d monsters in the pen; pick up the meat and hover it for its latents.", n or 0))
end
