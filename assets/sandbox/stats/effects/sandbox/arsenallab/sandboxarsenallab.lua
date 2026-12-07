-- Lab effect of the arsenal sandbox (runs on the player's status controller, every tick).
--
-- Inputs: status properties written by the panes (/debugscenarios/arsenal/lib/common.lua):
--   sandboxArsenal.move       { enabled = bool, params = { <ActorMovementParameters> } }
--                             applied with mcontroller.controlParameters every tick
--   sandboxArsenal.flags      { infiniteEnergy, infiniteAmmo }: refills the held re-weapon
--                             through the core messages re.weaponState / re.refill
--   sandboxArsenal.teleport   { position = {x, y}, seq = n }: moves the player once per seq
--   sandboxArsenal.telemetryUntil   world time until which telemetry is wanted (HUD heartbeat)
-- Outputs:
--   sandboxArsenal.base       mcontroller.baseParameters() (once): the defaults for the tuner
--   sandboxArsenal.telemetry  see publish() below
--
-- Safety: the effect is persistent, so it does nothing when the world is not the sandbox
-- (the dummy stands set the world property "sandboxArsenal"; checked once per second).

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok then return v end
  return nil
end

function init()
  script.setUpdateDelta(1)
  self.time = 0
  self.tick = 0
  self.absent = 0
  self.leaveTimeout = config.getParameter("leaveWorldTimeout", 10)
  self.refillInterval = config.getParameter("refillInterval", 0.2)
  self.refillTimer = 0
  self.teleportSeq = nil
  self.move = nil
  self.flags = {}
  self.wanted = false

  -- telemetry state
  self.prev = nil
  self.run = { peak = 0 }
  self.jump = nil
  self.last = {}
  self.events = {}
  self.eventSeq = 0

  local tp = status.statusProperty("sandboxArsenal.teleport")
  if type(tp) == "table" then self.teleportSeq = tp.seq end
  local base = call(mcontroller.baseParameters)
  if type(base) == "table" then
    status.setStatusProperty("sandboxArsenal.base", base)
    self.base = base
  end
end

local function event(text)
  self.eventSeq = self.eventSeq + 1
  table.insert(self.events, 1, { seq = self.eventSeq, time = self.time, text = text })
  while #self.events > 6 do table.remove(self.events) end
end

-- ------------------------------------------------------------------ inputs

local function readInputs()
  local tp = status.statusProperty("sandboxArsenal.teleport")
  if type(tp) == "table" and tp.seq ~= self.teleportSeq and type(tp.position) == "table" then
    self.teleportSeq = tp.seq
    mcontroller.setPosition({ tp.position[1], tp.position[2] })
    mcontroller.setVelocity({ 0, 0 })
    self.prev = nil
    self.jump = nil
  end

  -- the rest changes rarely: every 3rd tick is plenty (sliders still feel live)
  if self.tick % 3 == 0 then
    local move = status.statusProperty("sandboxArsenal.move")
    self.move = (type(move) == "table" and move.enabled ~= false and type(move.params) == "table") and move.params or nil
    local flags = status.statusProperty("sandboxArsenal.flags")
    self.flags = type(flags) == "table" and flags or {}
    local untilTime = status.statusProperty("sandboxArsenal.telemetryUntil")
    self.wanted = type(untilTime) == "number" and world.time() < untilTime
  end
end

-- true while the player is in the sandbox world; elsewhere the effect is inert
local function checkWorld(dt)
  if self.tick % 60 == 1 then
    if world.getProperty("sandboxArsenal") == true then
      self.absent = 0
    else
      self.absent = self.absent + 1
    end
  end
  return self.absent <= self.leaveTimeout
end

-- ------------------------------------------------------------------ infinite energy / ammo

local function refill(dt)
  if not (self.flags.infiniteEnergy or self.flags.infiniteAmmo) then
    self.statePromise = nil
    return
  end
  local p = self.statePromise
  if p then
    if p:finished() then
      self.statePromise = nil
      local state = p:succeeded() and p:result() or nil
      if type(state) == "table" then
        local energy = self.flags.infiniteEnergy and state.energyMax or state.energy
        local ammo = self.flags.infiniteAmmo and state.ammoMax or state.ammo
        if energy ~= state.energy or ammo ~= state.ammo then
          pcall(world.sendEntityMessage, entity.id(), "re.refill", energy, ammo)
        end
      end
    end
    return
  end
  self.refillTimer = self.refillTimer - dt
  if self.refillTimer <= 0 then
    self.refillTimer = self.refillInterval
    local ok, promise = pcall(world.sendEntityMessage, entity.id(), "re.weaponState")
    if ok then self.statePromise = promise end
  end
end

-- ------------------------------------------------------------------ telemetry

local function effective(name, default)
  local v = self.move and self.move[name]
  if v == nil and self.base then v = self.base[name] end
  return tonumber(v) or default
end

local function track(dt)
  local pos, vel = mcontroller.position(), mcontroller.velocity()
  local onGround = mcontroller.onGround()
  local airTime = call(mcontroller.airTime)
  local groundTime = call(mcontroller.groundTime)
  local buffered = call(mcontroller.jumpBuffered)
  local prev = self.prev
  local runSpeed = effective("runSpeed", 14)
  local speed = math.abs(vel[1])
  local L = self.last

  if prev then
    -- horizontal: time 0 -> 95% run speed, and run speed -> stop with the slide distance
    local run = self.run
    if speed < 0.5 then
      if run.stopping then
        L.stopTicks = self.tick - run.stopping.tick
        L.stopSlide = math.abs(pos[1] - run.stopping.x)
        run.stopping = nil
      end
      run.restTick = self.tick
      run.restX = pos[1]
      run.accelerated = false
      run.peak = 0
    else
      if speed > run.peak then run.peak = speed end
      if not run.accelerated and run.restTick and speed >= 0.95 * runSpeed then
        run.accelerated = true
        L.accelTicks = self.tick - run.restTick
        L.accelDistance = math.abs(pos[1] - run.restX)
      end
      if speed >= 0.95 * runSpeed then
        run.fullTick = self.tick
        run.fullX = pos[1]
        run.stopping = nil
      elseif run.fullTick and not run.stopping and prev.speed >= 0.95 * runSpeed and onGround then
        run.stopping = { tick = run.fullTick, x = run.fullX }
      end
    end
    L.accel = (vel[1] - prev.vel[1]) / math.max(dt, 0.001)

    -- vertical: jumps, coyote and buffer usage, falls
    local jump = self.jump
    local impulse = vel[2] - prev.vel[2]
    if prev.onGround and not onGround then
      jump = { startTick = self.tick, x = pos[1], groundY = prev.pos[2], apex = pos[2], jumped = vel[2] > 5 }
      self.jump = jump
      if jump.jumped and self.landTick and self.tick - self.landTick <= 3 and self.bufferTick
          and self.landTick - self.bufferTick <= 30 then
        L.buffer = (self.landTick - self.bufferTick) / 60
        event(string.format("buffered jump: pressed %.0f ms before landing", L.buffer * 1000))
      end
    elseif jump and not onGround then
      if pos[2] > jump.apex then jump.apex = pos[2] end
      if impulse > 15 and not jump.jumped then
        -- upward kick in the air without a ground jump before it: coyote jump
        jump.jumped = true
        jump.coyote = (self.tick - jump.startTick) / 60
        jump.groundY = pos[2]
        jump.apex = pos[2]
        jump.x = pos[1]
        L.coyote = jump.coyote
        event(string.format("coyote jump: %.0f ms after the ledge", jump.coyote * 1000))
      elseif impulse > 15 and jump.jumped and self.tick - jump.startTick > 3 then
        jump.extra = (jump.extra or 0) + 1
      end
      if vel[2] < (jump.maxFall or 0) then jump.maxFall = vel[2] end
    end
    if jump and onGround and not prev.onGround then
      L.jumpHeight = jump.jumped and (jump.apex - jump.groundY) or 0
      L.jumpLength = math.abs(pos[1] - jump.x)
      L.airTime = (self.tick - jump.startTick) / 60
      L.fall = jump.apex - pos[2]
      L.landSpeed = -(jump.maxFall or 0)
      L.jumped = jump.jumped
      self.landTick = self.tick
      self.jump = nil
      if L.jumped then
        event(string.format("jump: height %.2f  length %.2f  air %.2fs", L.jumpHeight, L.jumpLength, L.airTime))
      elseif L.fall > 3 then
        event(string.format("fall: %.1f tiles, landed at %.1f t/s", L.fall, L.landSpeed))
      end
    end
    if buffered and not prev.buffered then self.bufferTick = self.tick end
  end

  self.prev = { pos = pos, vel = vel, onGround = onGround, speed = speed, buffered = buffered }
  return pos, vel, onGround, airTime, groundTime, buffered
end

local function publish(pos, vel, onGround, airTime, groundTime, buffered)
  local L = self.last
  status.setStatusProperty("sandboxArsenal.telemetry", {
    tick = self.tick,
    position = pos, velocity = vel, onGround = onGround,
    airTime = airTime, groundTime = groundTime, jumpBuffered = buffered,
    hasQueries = airTime ~= nil,
    jumping = call(mcontroller.jumping), canJump = call(mcontroller.canJump),
    liquid = call(mcontroller.liquidPercentage),
    peakSpeed = self.run.peak, accel = L.accel,
    accelTicks = L.accelTicks, accelDistance = L.accelDistance,
    stopTicks = L.stopTicks, stopSlide = L.stopSlide,
    apex = self.jump and (self.jump.apex - self.jump.groundY) or nil,
    jumpHeight = L.jumpHeight, jumpLength = L.jumpLength, jumpAirTime = L.airTime,
    fall = L.fall, landSpeed = L.landSpeed, coyote = L.coyote, buffer = L.buffer,
    overrides = self.move ~= nil,
    events = self.events
  })
end

-- ------------------------------------------------------------------

function update(dt)
  self.tick = self.tick + 1
  self.time = self.time + dt
  if not checkWorld(dt) then return end
  readInputs()
  if self.move then
    mcontroller.controlParameters(self.move)
  end
  refill(dt)
  local pos, vel, onGround, airTime, groundTime, buffered = track(dt)
  if self.wanted then
    publish(pos, vel, onGround, airTime, groundTime, buffered)
  end
end

function uninit()
end
