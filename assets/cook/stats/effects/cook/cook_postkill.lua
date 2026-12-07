-- cook: mob_postkill run speed after a kill (strength: status property cookPostKillSpeed)
function init()
  script.setUpdateDelta(1)
end

function update(dt)
  local bonus = status.statusProperty("cookPostKillSpeed", 0)
  if type(bonus) == "number" and bonus ~= 0 then
    mcontroller.controlModifiers({ speedModifier = math.max(0.1, 1 + bonus) })
  end
end

function uninit() end
