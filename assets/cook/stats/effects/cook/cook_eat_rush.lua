-- cook: eat_rush run speed part (the strength is the stat cookEatRushSpeed, set by queue.lua)
function init() end

function update(dt)
  local bonus = status.stat("cookEatRushSpeed")
  if bonus ~= 0 then
    mcontroller.controlModifiers({ speedModifier = math.max(0.1, 1 + bonus) })
  end
end

function uninit() end
