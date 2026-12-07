-- Ammo pickup behaviour (projectile "re_ammopickup" and anything built on it).
-- Parameters set by ReWeapon:dropAmmo:  reOwner (entity id), reWeapon (weapon uid), reAmount.
-- Tuning: /re/combat.config:pickup. Protocol and rules: doc/combat/framework.md section 12.
--
-- Life of a pickup:
--   pop     bursts out of the hit position in a small arc (biased toward its owner), bounces
--           once or twice and settles; collides with blocks and platforms.
--   rest    lies still and pulses. Every needInterval it asks its owner's held re-weapon
--           "re.ammoNeed"; while the owner is inside magnetRadius and needs ammo it becomes
--   magnet  ghost flight (no gravity, no collision) homing on the owner with rising speed.
--           Inside pickupRadius it sends "re.ammoPickup"(weaponUid, amount); the weapon
--           answers with the rounds it took. All taken: flash and die. Some / none taken
--           (gun full, gun put away): it keeps the rest, drops back and waits.
--   expiry  after `lifetime` the engine plays the winddown (fade) frames and removes it.
--
-- Whose ammo: a pickup restores the re-gun its owner is HOLDING when it arrives, whichever
-- gun dropped it (the uid is passed along for hooks). No gun in hand, or a full one: the
-- pickup stays on the ground and waits (it never yo-yos around a player who cannot use it).
--
-- Cap: at most maxPerOwner pickups per owner are alive around a spot. A pickup born over
-- the cap is merged into the nearest one of the same owner ("re.pickupAbsorb"), so the
-- rounds are never lost; merged pickups grow a little and their lifetime restarts.
--
-- Messages a pickup answers (tests / other pickups):
--   "re.pickupInfo"   -> { owner, weapon, amount, age, state }
--   "re.pickupAbsorb"(amount) -> amount taken (0 when it is already dying)
--   "re.pickupRecall"(ownerId) -> true when it obeys: for recallTime seconds it flies to its
--       owner from any distance, whether or not the gun needs ammo (Magnetic Recall ability)

require "/scripts/re/util.lua"

local function num(v, default)
  if type(v) == "number" then return v end
  return default
end

local function rand(range, default)
  range = range or default
  if type(range) ~= "table" then return range end
  return range[1] + math.random() * (range[2] - range[1])
end

local function setGhost(ghost)
  mcontroller.applyParameters({ gravityEnabled = not ghost, collisionEnabled = not ghost })
end

local function refreshSize()
  local cfg = self.cfg
  local scale = 1 + num(cfg.stackScale, 0.12) * (self.amount - 1)
  projectile.setScale(math.min(num(cfg.stackScaleMax, 1.6), scale))
end

-- Moves the pickup out of terrain if it is inside it. Returns false when no free spot is near.
local function unstick(range)
  local pos = mcontroller.position()
  local poly = self.poly
  if not world.polyCollision(poly, pos) then return true end
  local free = world.resolvePolyCollision(poly, pos, range or 4)
  if free then
    mcontroller.setPosition(free)
    return true
  end
  return false
end

local function flash()
  local color = self.cfg.flashColor or {255, 236, 150, 255}
  projectile.processAction({ action = "particle", specification = {
    type = "ember", size = 3.0, color = {255, 255, 255, 255}, fullbright = true, light = {150, 120, 50},
    timeToLive = 0.08, destructionAction = "shrink", destructionTime = 0.12, layer = "front"
  } })
  projectile.processAction({ action = "loop", count = 6, body = { { action = "particle", specification = {
    type = "ember", size = 1.3, color = color, fullbright = true,
    initialVelocity = {0, 5}, finalVelocity = {0, 0}, approach = {18, 18},
    timeToLive = 0.22, destructionAction = "shrink", destructionTime = 0.18, layer = "front",
    variance = { initialVelocity = {7, 7}, timeToLive = 0.08 }
  } } } })
end

function init()
  self.cfg = re.config().pickup or {}
  local cfg = self.cfg
  self.owner = config.getParameter("reOwner") or projectile.sourceEntity()
  self.weaponUid = config.getParameter("reWeapon")
  self.amount = math.max(1, num(config.getParameter("reAmount"), 1))
  self.name = config.getParameter("projectileName", "re_ammopickup")
  self.poly = mcontroller.collisionPoly()
  self.age = 0
  self.state = "pop"
  self.wait = 0               -- no magnet while > 0 (after a refusal)
  self.needTimer = 0
  self.need = 0
  self.magnetTime = 0
  self.groundTime = 0
  self.recall = 0             -- > 0: recalled, flies to the owner from anywhere

  projectile.setTimeToLive(num(config.getParameter("reLifetime"), num(cfg.lifetime, 20)))
  refreshSize()

  message.setHandler("re.pickupInfo", function()
    return { owner = self.owner, weapon = self.weaponUid, amount = self.amount, age = self.age, state = self.state }
  end)
  message.setHandler("re.pickupAbsorb", function(_, _, amount)
    amount = num(amount, 0)
    if self.state == "dead" or amount <= 0 then return 0 end
    self.amount = self.amount + amount
    projectile.setTimeToLive(num(cfg.lifetime, 20))
    refreshSize()
    flash()
    return amount
  end)

  message.setHandler("re.pickupRecall", function(_, _, ownerId)
    if self.state == "dead" or (ownerId and ownerId ~= self.owner) then return false end
    self.recall = num(cfg.recallTime, 8)
    self.wait = 0
    projectile.setTimeToLive(math.max(projectile.timeToLive(), self.recall + 1))
    return true
  end)

  -- burst out of the hit position: up, a little toward the owner so pickups land between
  -- the enemy and the player. reNoPop: spawned at rest (tests, scripted drops).
  unstick(4)
  if config.getParameter("reNoPop") then
    mcontroller.setVelocity({0, 0})
  else
    local pop = cfg.pop or {}
    local toward = 0
    if self.owner and world.entityExists(self.owner) then
      local dx = world.distance(world.entityPosition(self.owner), mcontroller.position())[1]
      if math.abs(dx) > 1 then toward = dx > 0 and 1 or -1 end
    end
    local scatter = num(pop.scatter, 2.5)
    mcontroller.setVelocity({
      toward * rand(pop.towardOwner, {1.5, 4.5}) + (math.random() * 2 - 1) * scatter,
      rand(pop.up, {9, 14})
    })
  end
end

-- ------------------------------------------------------------------ cap (merge when too many)

local function startCapCheck()
  local cfg = self.cfg
  local max = num(cfg.maxPerOwner, 12)
  if max <= 0 then return end
  local ids = world.entityQuery(mcontroller.position(), num(cfg.capRadius, 60), { includedTypes = {"projectile"}, order = "nearest" })
  local me = entity.id()
  local asked = {}
  for i = 1, #(ids or {}) do
    local id = ids[i]
    if id ~= me and world.entityName(id) == self.name then
      asked[#asked + 1] = { id = id, promise = world.sendEntityMessage(id, "re.pickupInfo") }
    end
  end
  if #asked >= max then self.capCheck = { asked = asked, max = max, tries = 0 } end
end

local function updateCapCheck()
  local check = self.capCheck
  check.tries = check.tries + 1
  local same = {}
  for i = 1, #check.asked do
    local a = check.asked[i]
    if not a.promise:finished() then
      if check.tries < 10 then return end       -- wait for the stragglers a few ticks
    elseif a.promise:succeeded() then
      local info = a.promise:result()
      if type(info) == "table" and info.owner == self.owner and info.state ~= "dead" then same[#same + 1] = a.id end
    end
  end
  self.capCheck = nil
  if #same < check.max then return end
  -- over the cap: hand the rounds to the nearest sibling (the list is nearest first)
  self.absorb = world.sendEntityMessage(same[1], "re.pickupAbsorb", self.amount)
end

-- ------------------------------------------------------------------ update

local function release(wait)
  self.wait = wait or 0
  self.magnetTime = 0
  if unstick(6) then
    self.state = "pop"
    self.groundTime = 0
    setGhost(false)
    local v = mcontroller.velocity()
    mcontroller.setVelocity({ v[1] * 0.2, math.max(v[2] * 0.2, 2) })
  else
    -- inside solid ground with no free spot near: hover here until one opens up
    self.state = "stuck"
    mcontroller.setVelocity({0, 0})
  end
end

local function ownerOffset()
  if not self.owner or not world.entityExists(self.owner) then return nil end
  local to = world.distance(world.entityPosition(self.owner), mcontroller.position())
  return to, re.vmag(to)
end

function update(dt)
  if self.state == "dead" then return end
  local cfg = self.cfg
  self.age = self.age + dt
  self.wait = math.max(0, self.wait - dt)
  self.recall = math.max(0, self.recall - dt)
  local recalled = self.recall > 0

  -- per-owner cap, once, on the first tick (the siblings need to exist and be initialised)
  if not self.capDone then
    self.capDone = true
    re.try("pickup cap", startCapCheck)
  end
  if self.capCheck then re.try("pickup cap", updateCapCheck) end
  if self.absorb and self.absorb:finished() then
    local taken = self.absorb:succeeded() and self.absorb:result() or 0
    self.absorb = nil
    if num(taken, 0) > 0 then
      self.state = "dead"
      projectile.die()
      return
    end
  end

  -- answer of the weapon to a delivery
  if self.pending and self.pending:finished() then
    local accepted = self.pending:succeeded() and num(self.pending:result(), 0) or 0
    self.pending = nil
    if accepted >= self.amount then
      self.state = "dead"
      flash()
      projectile.die()
      return
    end
    if accepted > 0 then
      self.amount = self.amount - accepted
      refreshSize()
    end
    self.need = 0
    self.recall = 0
    release(num(cfg.refuseWait, 0.6))
  end

  local to, dist = ownerOffset()
  local magnetRadius = num(cfg.magnetRadius, 6)

  -- does the owner's held weapon want ammo? (asked only while the owner is close)
  if self.needQuery and self.needQuery:finished() then
    self.need = self.needQuery:succeeded() and num(self.needQuery:result(), 0) or 0
    self.needQuery = nil
  end
  self.needTimer = self.needTimer - dt
  if to and dist < magnetRadius * 1.5 then
    if self.needTimer <= 0 and not self.needQuery then
      self.needTimer = num(cfg.needInterval, 0.2)
      self.needQuery = world.sendEntityMessage(self.owner, "re.ammoNeed")
    end
  else
    self.need = 0
  end

  local state = self.state
  if state == "magnet" then
    if not to or (not recalled and (dist > magnetRadius * num(cfg.leashFactor, 3) or (self.need <= 0 and not self.pending))) then
      release(0.25)
      return
    end
    self.magnetTime = self.magnetTime + dt
    -- homing with rising speed: a soft start, then a tight pursuit that cannot orbit
    local speed = math.min(num(cfg.magnetSpeed, 45), num(cfg.magnetStartSpeed, 5) + num(cfg.magnetAcceleration, 110) * self.magnetTime)
    if recalled then speed = math.max(speed, math.min(num(cfg.recallSpeed, 70), dist * 3)) end
    local dir = re.vnorm(to)
    local v = mcontroller.velocity()
    local k = math.min(1, dt * num(cfg.magnetTurn, 16) * (1 + 2 * self.magnetTime))
    mcontroller.setVelocity({ v[1] + (dir[1] * speed - v[1]) * k, v[2] + (dir[2] * speed - v[2]) * k })
    if dist < num(cfg.pickupRadius, 1.1) and not self.pending then
      self.pending = world.sendEntityMessage(self.owner, "re.ammoPickup", self.weaponUid, self.amount)
    end
    return
  end

  if state == "stuck" then
    mcontroller.setVelocity({0, 0})
    if unstick(6) then
      self.state = "pop"
      setGhost(false)
    end
  elseif state == "pop" then
    -- settle: no rolling, no endless micro bounces
    if mcontroller.onGround() then
      self.groundTime = self.groundTime + dt
      local v = mcontroller.velocity()
      mcontroller.setVelocity({ v[1] * 0.8, v[2] })
      if self.groundTime > 0.12 or (math.abs(v[1]) < 1 and math.abs(v[2]) < 2) then
        self.state = "rest"
        mcontroller.applyParameters({ bounceFactor = 0 })
        mcontroller.setVelocity({0, 0})
      end
    else
      self.groundTime = 0
    end
  elseif state == "rest" then
    if mcontroller.onGround() then
      mcontroller.setXVelocity(0)
    end
  end

  if to and self.wait <= 0 and ((self.need > 0 and dist < magnetRadius) or recalled) and self.age >= num(cfg.armTime, 0.35)
      and not self.capCheck and not self.absorb then
    self.state = "magnet"
    self.magnetTime = 0
    setGhost(true)
    mcontroller.applyParameters({ bounceFactor = 0.3 })
    -- a small hop so it visibly lifts off before it homes in
    local v = mcontroller.velocity()
    mcontroller.setVelocity({ v[1], math.max(v[2], 3) })
  end
end
