-- Living Staff (staff legendary), weapon side. See the .retrait for the rules.
--
-- The staff is a point simulated here (legend_living_staff.sim.lua) and re-simulated by the
-- draw handler on every client. Its brain runs in the `input` hook: it picks a target,
-- flies, and drives the weapon's own primary state machine by synthesising input.primary
-- (hold = charge, release at full = cast), so the cast is the weapon's real charged
-- ability with all its traits. Shots leave from the staff's tip (fireOrigin hook).
--
-- While the secondary runs the staff is back in the holder's hand (mode "held") and
-- nothing here interferes.

require "/scripts/re/util.lua"
require "/re/traits/legend_living_staff.sim.lua"

local S = reLivingStaff

local function mag(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end
local function r2(v) return math.floor(v * 100 + 0.5) / 100 end

reTraits.define("legend_living_staff", {
  init = function(self, w)
    local c = self.config
    self.s = { pos = self:handPosition(), vel = { 0, 0 }, rot = 0, blocked = false }
    self.mode = "idle"
    self.seq, self.cseq, self.focusSeq, self.snapSeq = 0, 0, 0, 0
    self.targetId, self.focusId = nil, nil
    self.focusTimer, self.retarget, self.unseen, self.noTarget, self.stuck, self.sync = 0, 0, 0, 0, 0, 0
    self.realPrimary = false
    self.wantPrimary = false
    self.origin = nil

    -- how far above the sprite's centre the head of the staff is
    self.tipOffset = c.tipOffset or 2.0
    local ok, size = pcall(root.imageSize, w.sprite)
    local ok2, region = pcall(root.nonEmptyRegion, w.sprite)
    if ok and ok2 and type(size) == "table" and type(region) == "table" and region[4] and size[2] and size[2] > 0 then
      self.tipOffset = math.max(0.5, (region[4] - size[2] / 2) / 8 - 0.4)
    end

    self.casts = 0
    -- tests / sandbox: send "re.livingStaff" to the holder
    message.setHandler("re.livingStaff", function()
      return { mode = self.mode, position = { self.s.pos[1], self.s.pos[2] }, target = self.targetId, focus = self.focusId, held = w.held }
    end)

    self.owns = w:claimBody(self.id, c.bodyPriority or 100)
    self:detach(w)
    self:publish(w)
  end,

  detach = function(self, w)
    w:setHeld(false)
    w:setDetached(true)
  end,

  attach = function(self, w)
    w:setHeld(true)
    w:setDetached(false)
  end,

  handPosition = function(self)
    local p = mcontroller.position()
    return { p[1] + mcontroller.facingDirection() * 0.6, p[2] + 0.2 }
  end,

  publish = function(self, w)
    local s, ch = self.s, w.charge
    self.seq = self.seq + 1
    self.sync = self.config.syncInterval or 0.35
    w:setDrawData(self.id, {
      seq = self.seq, mode = self.mode, target = self.targetId,
      pos = { r2(s.pos[1]), r2(s.pos[2]) }, vel = { r2(s.vel[1]), r2(s.vel[2]) }, rot = r2(s.rot or 0),
      tip = r2(self.tipOffset), element = w.element,
      cseq = self.cseq, cd = ch and r2(ch.duration) or nil, cp = ch and r2(ch.progress) or nil,
      focusSeq = self.focusSeq, focus = self.focusId, snapSeq = self.snapSeq
    })
  end,

  valid = function(self, w, id, owner)
    if not id or not world.entityExists(id) or not re.isEnemy(w.ownerId, id) then return false end
    local p = world.entityPosition(id)
    return p ~= nil and mag(world.distance(p, owner)) <= (self.config.leash or 22)
  end,

  -- nearest (to the staff) enemy inside the leash that the staff or the holder can see
  pick = function(self, w, owner)
    local ids = re.findEnemies(w.ownerId, owner, self.config.leash or 22, { max = 12 })
    local best, bestD
    local pos = self.s.pos
    for i = 1, #ids do
      local tp = world.entityPosition(ids[i])
      if tp and (not world.lineTileCollision(pos, tp) or not world.lineTileCollision(owner, tp)) then
        local d = mag(world.distance(tp, pos))
        if not best or d < bestD then best, bestD = ids[i], d end
      end
    end
    return best, bestD
  end,

  snapHome = function(self, owner)
    local s = self.s
    local home = S.hoverPoint(owner, mcontroller.facingDirection(), self.config)
    if world.lineTileCollision(owner, home) then home = { owner[1], owner[2] + 0.5 } end
    s.pos[1], s.pos[2] = home[1], home[2]
    s.vel[1], s.vel[2] = 0, 0
    self.stuck = 0
    self.snapSeq = self.snapSeq + 1
  end,

  -- ---------------------------------------------------------------- the brain

  input = function(self, w, input)
    local c = self.config
    local dt = w.dt
    local pressed = input.primary and not self.realPrimary
    self.realPrimary = input.primary
    if self.mode == "held" then
      input.primary = false            -- left click never drives the staff
      return
    end

    local s = self.s
    local owner = mcontroller.position()
    local dirty = false
    local st = w.state

    -- left click: focus the enemy nearest to the cursor
    if pressed then
      local id = re.nearestEnemy(w.ownerId, input.aimPosition, c.focusRadius or 5)
      if id and self:valid(w, id, owner) then
        self.focusId = id
        self.focusTimer = c.focusTime or 8
        self.focusSeq = self.focusSeq + 1
        dirty = true
      end
    end
    if self.focusId then
      self.focusTimer = self.focusTimer - dt
      if self.focusTimer <= 0 or not self:valid(w, self.focusId, owner) then self.focusId = nil end
    end

    -- target upkeep
    local target = self.targetId
    if target and not self:valid(w, target, owner) then target = nil end
    self.retarget = self.retarget - dt
    if self.focusId then
      target = self.focusId
    elseif not target or self.retarget <= 0 then
      self.retarget = c.retargetInterval or 0.15
      local pick, pickD = self:pick(w, owner)
      if not target then
        target = pick
      elseif pick and pick ~= target and st ~= "charging" and st ~= "charged" then
        -- only leave a target for one that is clearly closer, or when it is out of sight
        local tp = world.entityPosition(target)
        if self.unseen > 0.25 or (tp and pickD < mag(world.distance(tp, s.pos)) * 0.7) then target = pick end
      end
    end
    local tpos = target and world.entityPosition(target) or nil
    if not tpos then target = nil end

    -- line of sight from the tip
    local clear = false
    if target then
      local tip = S.tip(s, self.tipOffset)
      if world.lineTileCollision(s.pos, tip) then tip = s.pos end
      clear = not world.lineTileCollision(tip, tpos)
      if target ~= self.targetId or clear or not world.lineTileCollision(owner, tpos) then
        self.unseen = 0
      else
        self.unseen = self.unseen + dt
        if self.unseen > (c.loseSightTime or 1) and target ~= self.focusId then
          target, tpos, clear = nil, nil, false
        end
      end
    end
    if target ~= self.targetId then
      self.targetId = target
      self.unseen = 0
      dirty = true
    end

    -- fly
    local goal, speed
    if target then
      goal, speed = S.holdPoint(s.pos, tpos, owner, c), c.seekSpeed or 30
    else
      goal, speed = S.hoverPoint(owner, mcontroller.facingDirection(), c), c.returnSpeed or 22
    end
    S.step(s, goal, dt, c, speed)
    S.turn(s, (self.mode == "charge" or self.mode == "cast") and tpos or nil, dt, c)

    -- never out of reach, never stuck behind terrain on the way home
    local away = mag(world.distance(s.pos, owner))
    if away > (c.leash or 22) * 1.5 + 4 then
      self:snapHome(owner)
      dirty = true
    elseif not target and s.blocked and world.lineTileCollision(s.pos, owner) then
      self.stuck = self.stuck + dt
      if self.stuck > (c.stuckTime or 1.2) then
        self:snapHome(owner)
        dirty = true
      end
    else
      self.stuck = 0
    end

    -- drive the primary: hold = charge, release at full with a clear shot = cast
    local inRange = false
    if target then
      inRange = clear and mag(world.distance(tpos, s.pos)) <= (c.castRange or 8) * (c.rangeSlack or 1.2)
    end
    local want = false
    if st == "charging" then
      if target then
        self.noTarget = 0
        local ch = w.charge
        want = not (ch and ch.full and inRange)
      else
        self.noTarget = self.noTarget + dt
        want = self.noTarget < (c.chargeGrace or 0.5)
      end
    elseif st ~= "charged" and st ~= "secondary" then
      self.noTarget = 0
      want = inRange
    end
    input.primary = want
    self.wantPrimary = want
    -- abilities that read the aim position get the staff's target, except on a tick the
    -- player is asking for the secondary (that one is aimed with the cursor)
    if tpos and (want or st == "charging" or st == "charged") and not input.secondary and w.bufSecondary <= 0 then
      input.aimPosition = tpos
    end

    local mode = "idle"
    if st == "charging" then
      mode = "charge"
    elseif st == "charged" or st == "attack" then
      mode = "cast"
    elseif target then
      mode = "seek"
    end
    if mode ~= self.mode then
      if mode == "charge" then self.cseq = self.cseq + 1 end
      self.mode = mode
      dirty = true
    end
    self.sync = self.sync - dt
    if self.sync <= 0 and (math.abs(s.vel[1]) > 1 or math.abs(s.vel[2]) > 1) then dirty = true end
    if dirty then self:publish(w) end
  end,

  -- ---------------------------------------------------------------- charge rules

  chargeStart = function(self, w, c)
    c.lockMovement = false      -- the holder is not the one charging
    c.airFreeze = false
    c.interruptible = false
    c.allowSecondary = true     -- right click takes the staff back at once
  end,

  chargeRelease = function(self, w, c)
    if not self.targetId then c.allow = false end      -- nothing to shoot at: let the charge go
  end,

  modifyStats = function(self, w, stats)
    stats.chargeDamageTaken = 0
  end,

  -- ---------------------------------------------------------------- firing

  fireOrigin = function(self, w, o)
    if self.mode == "held" then
      self.origin = nil
      return
    end
    local s = self.s
    local tip = S.tip(s, self.tipOffset)
    if world.lineTileCollision(s.pos, tip) then tip = { s.pos[1], s.pos[2] } end
    local aimAt = self.targetId and world.entityPosition(self.targetId) or o.aimPosition
    local d = world.distance(aimAt, tip)
    local m = mag(d)
    o.position = tip
    if m > 0.01 then
      o.aimVector = { d[1] / m, d[2] / m }
      o.aimAngle = math.atan(d[2], math.abs(d[1]))
      o.facing = d[1] < 0 and -1 or 1
    end
    o.aimPosition = aimAt
    o.blocked = false
    o.detached = true
    self.origin = { position = tip, aimVector = { o.aimVector[1], o.aimVector[2] } }
  end,

  -- the staff has the last word on where its shots start, whatever ran after its hook
  modifyProjectile = function(self, w, spec, atk)
    local mine = self.origin
    if self.mode == "held" or not mine then return end
    local o = w:fireOrigin()
    if spec.position == o.position and o.position ~= mine.position then
      spec.position = mine.position
      spec.aimVector = { mine.aimVector[1], mine.aimVector[2] }
    end
  end,

  -- ---------------------------------------------------------------- secondary: back to the hand

  secondaryStart = function(self, w, atk)
    self.mode = "held"
    self.origin = nil
    self:attach(w)
    self:publish(w)
  end,

  attackEnd = function(self, w, atk)
    if atk.kind ~= "secondary" or self.mode ~= "held" then return end
    local s = self.s
    local hand = self:handPosition()
    s.pos[1], s.pos[2] = hand[1], hand[2]
    s.vel[1], s.vel[2] = -mcontroller.facingDirection() * 5, 9
    s.rot = 0
    self.mode = "idle"
    self.snapSeq = self.snapSeq + 1
    self:detach(w)
    self:publish(w)
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
    w:releaseBody(self.id)
    self:attach(w)
  end
})
