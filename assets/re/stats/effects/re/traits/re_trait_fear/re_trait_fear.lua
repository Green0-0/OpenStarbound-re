-- See re_trait_fear.statuseffect. Runs every tick.

local function hold()
  if status.isResource("stunned") then
    status.setResource("stunned", math.max(status.resource("stunned"), effect.duration()))
  end
end

-- Vector from the feared-of entity to us (nil when it is gone).
local function awayVector()
  local source = self.source
  if not source or not world.entityExists(source) then return nil end
  local from = world.entityPosition(source)
  if not from then return nil end
  return world.distance(mcontroller.position(), from)
end

function init()
  script.setUpdateDelta(1)
  self.source = effect.sourceEntity()
  if self.source == entity.id() then self.source = nil end
  self.floating = mcontroller.baseParameters().gravityEnabled == false
  self.stuckTime = config.getParameter("stuckTime", 0.15)
  self.stuck = 0
  local away = awayVector()
  if away and math.abs(away[1]) > 0.01 then
    self.dir = away[1] > 0 and 1 or -1
  else
    self.dir = -mcontroller.facingDirection()
  end
  -- sweat drops from the upper half of the body
  local box = mcontroller.boundBox()
  animator.setParticleEmitterOffsetRegion("sweat", { box[1], (box[2] + box[4]) * 0.5, box[3], box[4] })
  animator.setParticleEmitterActive("sweat", true)
  effect.setParentDirectives(config.getParameter("directives", "fade=8a5cff=0.3"))
  hold()
end

function update(dt)
  hold()
  local away = awayVector()
  -- keep the direction while the threat is (almost) straight above or below
  if away and math.abs(away[1]) > 0.75 then self.dir = away[1] > 0 and 1 or -1 end

  mcontroller.controlFace(self.dir)
  if self.floating then
    local x, y = self.dir, 0.25
    if away then
      local m = math.sqrt(away[1] * away[1] + away[2] * away[2])
      if m > 0.5 then x, y = away[1] / m, away[2] / m end
    end
    mcontroller.controlFly({ x, y })
    return
  end

  mcontroller.controlMove(self.dir, true)
  if mcontroller.onGround() and math.abs(mcontroller.xVelocity()) < 0.5 then
    self.stuck = self.stuck + dt
    if self.stuck >= self.stuckTime then
      self.stuck = 0
      mcontroller.controlJump()
    end
  else
    self.stuck = 0
  end
end

function uninit()
end
