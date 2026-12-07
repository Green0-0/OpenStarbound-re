-- Orbiting Blades (melee legendary), weapon side. See the .retrait for the rules.
--
-- The ring is animated by the draw handler on every client; this side only keeps the
-- authoritative slot list and the orbit phase (sent along with every change so all clients
-- turn in step and a launched blade leaves from the sword that is drawn there).

require "/scripts/re/util.lua"

local TWO_PI = 2 * math.pi

local function mag(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

reTraits.define("legend_orbiting_blades", {
  init = function(self, w)
    local c = self.config
    self.max = math.max(1, c.maxBlades or 5)
    local saved = config.getParameter("reLegendBlades")
    local n = type(saved) == "number" and saved or (c.initialBlades or 0)
    n = math.floor(re.clamp(n, 0, self.max))
    self.slots = {}
    for i = 1, self.max do self.slots[i] = i <= n end
    self.count = n
    self.saved = saved
    self.timer = 0
    self.angle = 0
    self.seq = 0
    self.launchSeq = 0
    self.launchSlot = nil
    self.watch = {}
    self.kinds = {}
    for _, k in ipairs(c.kinds or { "basic", "charged" }) do self.kinds[k] = true end
    self.processing = self:buildProcessing(w)
    self.launches = 0
    -- tests / sandbox: send "re.legendBlades" to the holder
    message.setHandler("re.legendBlades", function()
      return { count = self.count, max = self.max, launches = self.launches }
    end)
    self:publish(w)
  end,

  -- "processing" directives that put the weapon's sprite on the projectile's white canvas
  buildProcessing = function(self, w)
    local c = self.config
    local canvas = c.canvasSize or 128
    local function sizeOf(path)
      if type(path) ~= "string" or path == "" or path:find("?", 1, true) or path:find(":", 1, true) then return nil end
      local ok, size = pcall(root.imageSize, path)
      if not ok or type(size) ~= "table" or size[1] < 1 or size[2] < 1 or size[1] > canvas or size[2] > canvas then return nil end
      return size
    end
    local path = w.sprite
    local size = sizeOf(path)
    if not size then
      path = c.fallbackSprite
      size = sizeOf(path) or { 15, 45 }
    end
    return string.format("?crop=0;0;%d;%d?blendmult=%s;0;0", size[1], size[2], path)
  end,

  publish = function(self, w)
    self.seq = self.seq + 1
    local slots = {}
    for i = 1, self.max do slots[i] = self.slots[i] and 1 or 0 end
    w:setDrawData(self.id, {
      seq = self.seq, slots = slots, phase = self.angle,
      launchSeq = self.launchSeq, launchSlot = self.launchSlot
    })
  end,

  slotPosition = function(self, i, owner)
    local o = self.config.orbit or {}
    local center = o.center or { 0, 0 }
    local a = self.angle + (i - 1) * TWO_PI / self.max
    return { owner[1] + center[1] + math.cos(a) * (o.radiusX or 3.5),
             owner[2] + center[2] + math.sin(a) * (o.radiusY or 0.9) }
  end,

  -- ---------------------------------------------------------------- hooks

  attackStart = function(self, w, atk)
    if self.kinds[atk.kind] then self.watch[#self.watch + 1] = atk end
  end,

  -- called every tick a melee hitbox of the attack is live
  damageSource = function(self, w, ds, atk)
    if self.kinds[atk.kind] then atk.data.legendBladeLive = w.time end
  end,

  update = function(self, w, dt)
    local c = self.config
    self.angle = (self.angle + ((c.orbit or {}).speed or 2.3) * dt) % TWO_PI

    if self.count < self.max then
      self.timer = self.timer + dt
      if self.timer >= (c.respawnInterval or 2.5) then
        self.timer = 0
        for i = 1, self.max do
          if not self.slots[i] then
            self.slots[i] = true
            break
          end
        end
        self.count = self.count + 1
        self:publish(w)
      end
    else
      self.timer = 0
    end

    local watch = self.watch
    for i = #watch, 1, -1 do
      local atk = watch[i]
      local live = atk.data.legendBladeLive
      if atk.hits > 0 then
        table.remove(watch, i)
      elseif live then
        if w.time - live >= (c.missDelay or 0.12) then
          table.remove(watch, i)
          self:missed(w, atk)
        end
      elseif atk.resolved then
        -- never had a melee hitbox; with projectiles still in flight it is not a miss yet
        table.remove(watch, i)
        if atk.hits == 0 and (atk.projectiles or 0) == 0 then self:missed(w, atk) end
      end
    end
  end,

  -- ---------------------------------------------------------------- launching

  missed = function(self, w, atk)
    if self.count <= 0 then return end
    local c = self.config
    local owner = mcontroller.position()
    local aim = w.input.aimPosition
    local targetId = re.nearestEnemy(w.ownerId, aim, c.cursorRadius or 4)
    if not targetId then return end
    local tpos = world.entityPosition(targetId)
    if not tpos or mag(world.distance(tpos, owner)) > (c.maxRange or 30) then return end
    self:launch(w, atk, targetId, tpos, owner)
  end,

  launch = function(self, w, atk, targetId, tpos, owner)
    local c = self.config
    -- the drawn sword nearest to the target leaves; one that sits inside terrain cannot
    local slot, from, best
    for i = 1, self.max do
      if self.slots[i] then
        local p = self:slotPosition(i, owner)
        if not world.lineTileCollision(owner, p) then
          local d = mag(world.distance(tpos, p))
          if not best or d < best then slot, from, best = i, p, d end
        end
      end
    end
    if not slot then
      for i = 1, self.max do
        if self.slots[i] then slot = i break end
      end
      from = { owner[1], owner[2] + 0.5 }
    end

    self.slots[slot] = false
    self.count = self.count - 1
    self.launchSeq = self.launchSeq + 1
    self.launches = self.launches + 1
    self.launchSlot = slot

    local base = atk.lastDamage or (w.baseDps * (atk.cycleTime or 0.5) * w.levelMultiplier)
    local flight, swing = c.flight or {}, c.swing or {}
    local to = world.distance(tpos, from)
    local d = mag(to)
    local dir = d > 0.01 and { to[1] / d, to[2] / d } or { w.aimDirection, 0 }
    local free = w:newFreeAttack({
      name = self.def.name, kind = "trait", element = atk.element,
      energyBudget = (atk.energyBudget or 0) * (c.energyFraction or 0.5), hitSlots = 1
    })
    reProjectiles.fire(w, {
      type = c.projectile or "re_legendblade",
      atk = free,
      position = from,
      aimVector = dir,
      damage = base * (c.damageFraction or 0.5),
      speed = flight.speed or 70,
      sourceData = { tag = "orbitblade" },
      params = {
        processing = self.processing,
        reBlade = {
          target = { tpos[1], tpos[2] },
          targetId = targetId,
          trackRadius = flight.trackRadius or 6,
          spin = flight.spin or 26,
          angle = 0,
          swing = { type = swing.type, time = swing.time, turns = swing.turns, knockback = swing.knockback,
                    damageKind = w.cfg.damageSourceKind }
        }
      }
    })
    self:publish(w)
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
    if self.count ~= self.saved then activeItem.setInstanceValue("reLegendBlades", self.count) end
  end
})
