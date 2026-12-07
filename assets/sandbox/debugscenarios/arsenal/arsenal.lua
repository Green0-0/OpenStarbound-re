-- "Arsenal & Movement Lab" scenario host script (client side, run by the debug scenario
-- framework). Like the combat sandbox, everything interactive lives in world objects and
-- their panes (see /objects/sandbox/arsenal/ and /debugscenarios/arsenal/ui/), so the world
-- also works without this script. The host adds: the hint, the lab status effect, hotkeys
-- for the panes and the automatic movement HUD on the course.
-- Every framework / interface call is guarded so this keeps working while things evolve.

require "/debugscenarios/arsenal/lib/common.lua"

local HINT = "^yellow;Arsenal & Movement Lab^reset;: racks hold every re-weapon. "
  .. "^#be78ff;Purple^reset; = trait bench, ^orange;orange^reset; = trait cards, ^#ff5aa0;pink^reset; = trait editor, "
  .. "^#5adcff;cyan^reset; = weapon console, ^red;red^reset; = enemies (arena, right). Range: left. Course: hatch on the left."
local HINT_KEYS = "^#5adcff;%s^reset; weapon console  ^#5adcff;%s^reset; movement tuning  ^#5adcff;%s^reset; movement HUD  "
  .. "^#5adcff;%s^reset; teleport  ^#5adcff;%s^reset; range readouts. You can take damage here (god mode: weapon console)."

local cfg = {}
local keys = {}

local function message(text, cooldown)
  if type(interface) == "table" and interface.queueMessage then
    pcall(interface.queueMessage, text, cooldown)
  end
end

local function keyDown(name)
  if type(name) ~= "string" or name == "" or type(input) ~= "table" or not input.keyDown then return false end
  local ok, n = pcall(input.keyDown, name)
  return ok and n ~= nil and n ~= false
end

local function inputFocus()
  if type(scenario) ~= "table" or not scenario.inputFocus then return false end
  local ok, focus = pcall(scenario.inputFocus)
  return ok and focus == true
end

local function inRect(pos, r)
  return type(r) == "table" and pos[1] >= r[1] and pos[1] < r[3] and pos[2] >= r[2] and pos[2] < r[4]
end

-- config.starterItems, once per character, skipping items that do not exist (so the scenario
-- still launches when re-combat content is missing)
function giveStarterItems()
  if player.getProperty("sandboxArsenalStarter") then return end
  player.setProperty("sandboxArsenalStarter", true)
  for _, name in ipairs(type(cfg.starterItems) == "table" and cfg.starterItems or {}) do
    if type(name) == "string" and arsenal.try(root.itemConfig, name) then
      pcall(player.giveItem, { name = name, count = 1 })
    end
  end
end

function init()
  self.timer = 0
  self.hintStage = 0
  self.labTimer = 0
  self.wasOnCourse = false
  self.hudAuto = false
  local ok, c = pcall(function() return scenario.config() end)
  cfg = ok and type(c) == "table" and c or {}
  keys = type(cfg.keys) == "table" and cfg.keys or {}
  pcall(arsenal.ensureLab)
  pcall(giveStarterItems)
end

local function toggleHud()
  if arsenal.get("hud") == true then
    arsenal.set("hud", false)
  else
    arsenal.set("hud", true)
    arsenal.openPane("movehud")
  end
end

local function hotkeys()
  if inputFocus() then return end
  for _, name in ipairs({ "weaponconsole", "movement", "teleport", "range" }) do
    if keyDown(keys[name]) then arsenal.togglePane(name) end
  end
  if keyDown(keys.movehud) then toggleHud() end
end

-- the movement HUD opens by itself the first time the player reaches the course
local function autoHud()
  if cfg.autoHud == false or self.hudAuto then return end
  local pos = arsenal.try(world.entityPosition, player.id())
  if not pos then return end
  local rooms = arsenal.layout().rooms or {}
  local onCourse = inRect(pos, rooms.laneA) or inRect(pos, rooms.laneB) or inRect(pos, rooms.tower)
  if onCourse and not self.wasOnCourse then
    self.hudAuto = true
    if arsenal.get("hud") == nil then
      arsenal.set("hud", true)
      arsenal.openPane("movehud")
    end
  end
  self.wasOnCourse = onCourse
end

function update(dt)
  dt = dt or 0
  self.timer = self.timer + dt

  if self.hintStage == 0 and self.timer > 1.5 then
    self.hintStage = 1
    message(HINT, 12)
  elseif self.hintStage == 1 and self.timer > 9 then
    self.hintStage = 2
    message(string.format(HINT_KEYS, tostring(keys.weaponconsole or "-"), tostring(keys.movement or "-"),
      tostring(keys.movehud or "-"), tostring(keys.teleport or "-"), tostring(keys.range or "-")), 12)
  end

  -- keep the lab effect on (it is what applies tuning, teleports and infinite gauges)
  self.labTimer = self.labTimer - dt
  if self.labTimer <= 0 then
    self.labTimer = 2
    pcall(arsenal.ensureLab)
  end

  pcall(hotkeys)
  pcall(autoHud)
end

function uninit()
end
