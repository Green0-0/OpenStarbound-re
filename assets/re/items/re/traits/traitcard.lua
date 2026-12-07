-- Trait cards and the Trait Extractor in hand: using one opens the Trait Bench
-- (/interface/re/traitbench/traitbench.config) with one of them already in the card slot.
-- The same pane is opened by bench objects; all rules live in /scripts/re/traitcards.lua.

local PANE = "/interface/re/traitbench/traitbench.config"

function init()
  self.cooldown = 0
  self.wasFiring = false
end

-- A bench that holds items keeps a time-stamped entry in the player property
-- "reTraitBench" (see traitbench.lua); while one is alive, do not stack another pane on it.
local function benchOpen()
  if not player then return false end
  local all = player.getProperty("reTraitBench")
  if type(all) ~= "table" then return false end
  local now = os.time()
  for _, entry in pairs(all) do
    if type(entry) == "table" and math.abs(now - (entry.stamp or 0)) < 3 then return true end
  end
  return false
end

local function open()
  if benchOpen() then return end
  local ok, pane = pcall(root.assetJson, PANE)
  if not ok or type(pane) ~= "table" then
    sb.logWarn("[re] trait card: cannot read %s: %s", PANE, tostring(pane))
    return
  end
  pane.reAutoLoad = true
  activeItem.interact("ScriptPane", pane)
end

function update(dt, fireMode)
  self.cooldown = math.max(0, self.cooldown - dt)
  local firing = fireMode == "primary" or fireMode == "alt"
  if firing and not self.wasFiring and self.cooldown == 0 then
    self.cooldown = 0.5
    open()
  end
  self.wasFiring = firing
end
