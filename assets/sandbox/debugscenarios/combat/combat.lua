-- Combat Testing scenario host script (client side, run by the debug scenario framework).
-- Deliberately minimal: everything interactive lives in world objects (see /objects/sandbox/).
-- Every framework/interface call is guarded so this keeps working while the framework evolves.

local HINT = "^yellow;Combat Testing^reset;: the lockers hold a broad armory (they refill when emptied). "
  .. "^orange;Orange^reset; machine = weapons, ^red;red^reset; = enemies (spawned into the arena), "
  .. "^#3cb4ff;blue^reset; = armor & augments. The arena is behind the airlock on the right."

function init()
  self.timer = 0
  self.hintShown = false
end

function update(dt)
  self.timer = self.timer + (dt or 0)
  if not self.hintShown and self.timer > 1.5 then
    self.hintShown = true
    if type(interface) == "table" and interface.queueMessage then
      pcall(interface.queueMessage, HINT, 12)
    end
  end
end

function uninit()
end
