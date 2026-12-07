-- "Cooking Lab" debug scenario host script (client side).
-- The world furnishes itself (setup stagehand in the sandbox_cooking dungeon); this script
-- makes sure the setup ran, opens the Cooking Lab pane, shows a hint and binds F5.

require "/debugscenarios/lib/freecam.lua"

local PANE = "/debugscenarios/cooking/ui/console.config"
local cfg = {}
local keyWasDown = false

local function message(text)
  if interface and interface.queueMessage then pcall(interface.queueMessage, text, 8) end
end

local function openPane()
  pcall(player.interact, "ScriptPane", PANE)
end

function init()
  local ok, c = pcall(scenario.config)
  cfg = ok and type(c) == "table" and c or {}
  self.timer = 0
  self.setupDone = false
  freecam.init()
  openPane()
  message("^yellow;Cooking Lab^reset;: stations (left), ingredient chests from 4 test planets + this world + untagged basics (middle), "
    .. "crops of every rarity (right, first of each pair is ripe), monster pen (far right). ^#5adcff;" .. (cfg.paneKey or "F5") .. "^reset; hides / shows the Cooking Lab pane (Escape does not close it).")
end

function update(dt)
  freecam.update(dt)
  self.timer = self.timer + dt
  -- the stagehand normally furnished the kitchen already; this only fills in if it did not
  if not self.setupDone and self.timer > 2 then
    self.setupDone = true
    local ok, report = pcall(scenario.serverCall, "setupKitchen", false)
    if not ok then scenario.reportError("kitchen setup: " .. tostring(report)) end
  end
  local down = input and input.keyDown and input.keyDown(cfg.paneKey or "F5")
  if down and not keyWasDown and not scenario.inputFocus() then
    if scenario.getData("cooking.paneOpen") then
      scenario.setData("cooking.closePane", true)
    else
      openPane()
    end
  end
  keyWasDown = down and true or false
end

function uninit() end
