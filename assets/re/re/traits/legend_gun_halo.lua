-- Gunslinger's Halo (gun legendary), weapon side. See the .retrait for the rules.
--
-- Works on the projectile pipeline only, so it fits any gun ability: every spec that
-- would leave from the weapon's fire origin (reProjectiles.fire default position) is
-- re-issued from the copies. Specs with an explicit position are left alone.

require "/scripts/vec2.lua"
require "/scripts/re/util.lua"

local TWO_PI = 2 * math.pi

local function mag(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

reTraits.define("legend_gun_halo", {
  init = function(self, w)
    local c = self.config
    self.n = math.max(1, c.copies or 5)
    self.angle = 0
    self.seq = 0
    self.shotSeq = 0
    self.shotTime = -1
    self.shotMask = {}
    self.aimSent = nil
    self.aimTimer = 0
    -- half the sprite length: where a copy's muzzle is
    local half = 1.0
    local ok, size = pcall(root.imageSize, w.sprite)
    if ok and type(size) == "table" and size[1] and size[1] > 0 then half = size[1] / 16 end
    self.muzzleDistance = half + (c.muzzleMargin or 0.25)

    self.owns = w:claimBody(self.id, c.bodyPriority or 100)
    w:setHeld(false)
    self:publish(w)
  end,

  publish = function(self, w)
    self.seq = self.seq + 1
    w:setDrawData(self.id, {
      seq = self.seq, phase = self.angle, n = self.n, muzzle = self.muzzleDistance,
      shotSeq = self.shotSeq, shot = self.shotMask, aim = self.aimSent
    })
  end,

  center = function(self, owner)
    local ring = self.config.ring or {}
    local c = ring.center or { 0, 4.0 }
    return { owner[1] + c[1], owner[2] + c[2] }
  end,

  copyPosition = function(self, i, owner)
    local ring = self.config.ring or {}
    local c = ring.center or { 0, 4.0 }
    local a = self.angle + (i - 1) * TWO_PI / self.n
    return { owner[1] + c[1] + math.cos(a) * (ring.radiusX or 3.2),
             owner[2] + c[2] + math.sin(a) * (ring.radiusY or 0.7) }
  end,

  -- A point that is guaranteed to be in open air: `point` itself when the holder has a
  -- clear line to it, else the last free spot on that line.
  freePoint = function(self, owner, point)
    local hit = world.lineTileCollisionPoint(owner, point)
    if not hit then return point end
    local at = hit[1] or hit
    local back = world.distance(owner, at)
    local d = mag(back)
    local margin = self.config.wallMargin or 0.5
    if d <= margin then return { owner[1], owner[2] } end
    return { at[1] + back[1] / d * margin, at[2] + back[2] / d * margin }
  end,

  -- Muzzle position and aim direction of copy i.
  muzzle = function(self, i, owner, aim)
    local p = self:copyPosition(i, owner)
    local to = world.distance(aim, p)
    local d = mag(to)
    local dir = d > 0.01 and { to[1] / d, to[2] / d } or { 1, 0 }
    local m = self:freePoint(owner, { p[1] + dir[1] * self.muzzleDistance, p[2] + dir[2] * self.muzzleDistance })
    local from = world.distance(aim, m)
    local fd = mag(from)
    if fd > 1.5 then dir = { from[1] / fd, from[2] / fd } end
    return m, dir
  end,

  -- ---------------------------------------------------------------- hooks

  update = function(self, w, dt)
    local ring = self.config.ring or {}
    self.angle = (self.angle + (ring.speed or 1.9) * dt) % TWO_PI

    -- when another trait moves the aim (auto-aim) the clients must point the copies there
    -- too: send the aim while it differs from the real cursor (10 Hz at most)
    self.aimTimer = self.aimTimer - dt
    if self.aimTimer <= 0 then
      local aim, real = w.input.aimPosition, activeItem.ownerAimPosition()
      local want = nil
      if mag(world.distance(aim, real)) > 0.5 then want = { aim[1], aim[2] } end
      local sent = self.aimSent
      if (want == nil) ~= (sent == nil) or (want and mag(world.distance(want, sent)) > 0.25) then
        self.aimSent = want
        self.aimTimer = 0.1
        self:publish(w)
      end
    end
  end,

  attackStart = function(self, w, atk)
    if atk.kind == "basic" or atk.kind == "charged" then
      -- same energy per trigger pull, shared by the copies
      atk.data.haloSlots = atk.hitSlots
      atk.hitSlots = atk.hitSlots * self.n
    else
      atk.data.haloCopy = math.random(1, self.n)
    end
  end,

  -- ammo pickups per trigger pull stay what the weapon drops without the halo
  ammoDrop = function(self, w, info)
    local data = info.atk and info.atk.data
    if not data or not data.haloSlots then return end
    data.haloDrops = (data.haloDrops or 0) + 1
    if data.haloDrops > data.haloSlots then info.amount = 0 end
  end,

  fireOrigin = function(self, w, o)
    local owner = o.ownerPosition
    local center = self:freePoint(owner, self:center(owner))
    local to = world.distance(o.aimPosition, center)
    local d = mag(to)
    o.position = center
    if d > 0.01 then
      o.aimVector = { to[1] / d, to[2] / d }
      o.aimAngle = math.atan(to[2], math.abs(to[1]))
      o.facing = to[1] < 0 and -1 or 1
    end
    o.blocked = false
    o.halo = true
  end,

  expandProjectiles = function(self, w, specs, atk)
    local o = w:fireOrigin()
    local owner, aim = o.ownerPosition, o.aimPosition
    local primary = atk.kind == "basic" or atk.kind == "charged"
    local fraction = self.config.damageFraction or 0.25
    local baseAngle = re.vangle(o.aimVector)
    local out, fired = {}, false

    if w.time ~= self.shotTime then
      self.shotTime = w.time
      self.shotMask = {}
      for i = 1, self.n do self.shotMask[i] = 0 end
    end

    for s = 1, #specs do
      local spec = specs[s]
      if spec.position ~= o.position then
        out[#out + 1] = spec                      -- explicit origin: not a muzzle shot
      elseif primary then
        local deviation = re.angleDiff(baseAngle, re.vangle(spec.aimVector))
        local damage = (spec.damage or 0) * fraction
        for i = 1, self.n do
          local copy = reProjectiles.copySpec(spec)
          local m, dir = self:muzzle(i, owner, aim)
          copy.position = m
          copy.aimVector = deviation ~= 0 and re.vrotate(dir, deviation) or dir
          copy.damage = damage
          copy.haloCopy = i
          out[#out + 1] = copy
          self.shotMask[i] = 1
        end
        fired = true
      else
        local i = atk.data.haloCopy
        if not i then
          i = math.random(1, self.n)
          atk.data.haloCopy = i
        end
        local deviation = re.angleDiff(baseAngle, re.vangle(spec.aimVector))
        local m, dir = self:muzzle(i, owner, aim)
        spec.position = m
        spec.aimVector = deviation ~= 0 and re.vrotate(dir, deviation) or dir
        spec.haloCopy = i
        out[#out + 1] = spec
        self.shotMask[i] = 1
        fired = true
      end
    end

    for i = #specs, 1, -1 do specs[i] = nil end
    for i = 1, #out do specs[i] = out[i] end

    if fired then
      self.shotSeq = self.shotSeq + 1
      self:publish(w)
    end
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
    w:releaseBody(self.id)
    w:setHeld(true)
  end
})
