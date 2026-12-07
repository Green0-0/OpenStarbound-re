-- Gunslinger's Halo (gun legendary), draw handler: runs on every client that sees the
-- holder. data = { seq, phase, n, muzzle, shotSeq, shot = {0|1, ...}, aim? } from
-- /re/traits/legend_gun_halo.lua. Each copy points at the cursor from where it is, kicks
-- back and flashes when it fires.

local TWO_PI = 2 * math.pi

reDraw.define("legend_gun_halo", {
  init = function(self, env)
    self.angle = 0
    self.err = 0
    self.seq = nil
    self.shotSeq = nil
    self.kick = {}
    self.flash = {}
    self.variant = {}
    self.ringOk = true
  end,

  update = function(self, env, data, dt)
    if not data then
      self.seq = nil
      return
    end
    local c = self.config
    local ring = c.ring or {}
    local fx = c.fx or "/re/traits/legend_fx/"
    local n = data.n or c.copies or 5

    self.angle = self.angle + (ring.speed or 1.9) * dt
    if data.seq ~= self.seq then
      if self.seq == nil then
        self.angle = data.phase or 0
        self.err = 0
        self.shotSeq = data.shotSeq
      else
        self.err = re.angleDiff(self.angle, data.phase or self.angle)
      end
      self.seq = data.seq
      if data.shotSeq ~= self.shotSeq then
        self.shotSeq = data.shotSeq
        for i = 1, n do
          if data.shot and data.shot[i] == 1 then
            self.kick[i] = 1
            self.flash[i] = c.flashTime or 0.07
            self.variant[i] = math.random(1, c.flashVariants or 3)
          end
        end
      end
    end
    if self.err ~= 0 then
      local step = self.err * math.min(1, dt * 12)
      self.angle = self.angle + step
      self.err = self.err - step
      if math.abs(self.err) < 0.002 then self.err = 0 end
    end

    local sprite = env.sprite
    if type(sprite) ~= "string" or sprite == "" then sprite = c.fallbackSprite end
    local center = ring.center or { 0, 4.0 }
    local cx, cy = env.ownerPosition[1] + center[1], env.ownerPosition[2] + center[2]
    local rx, ry = ring.radiusX or 3.2, ring.radiusY or 0.7
    local aim = data.aim or env.aimPosition
    local back = ring.backTint or { 170, 170, 195 }
    local muzzle = data.muzzle or 1.5
    local kickTime = math.max(0.02, c.kickTime or 0.14)

    -- the halo itself: a faint flattened ring behind the copies
    if self.ringOk then
      local hc = ring.haloColor or { 255, 222, 120, 110 }
      local pulse = 0.85 + 0.15 * math.sin(env.time * 2.4)
      local sx, sy = rx * 2 * 8 / 28, ry * 2 * 8 / 28          -- ring.png is 28 px across
      local ok = pcall(env.addDrawable, {
        image = fx .. "ring.png", position = { cx, cy }, centered = true, fullbright = true,
        transformation = { { sx, 0, 0 }, { 0, sy, 0 }, { 0, 0, 1 } },
        color = { hc[1], hc[2], hc[3], math.floor((hc[4] or 110) * pulse) }
      }, "Player-1")
      if not ok then self.ringOk = false end
    end

    for i = 1, n do
      local a = self.angle + (i - 1) * TWO_PI / n
      local x = cx + math.cos(a) * rx
      local y = cy + math.sin(a) * ry + math.sin(env.time * (ring.bobSpeed or 3.1) + i * 1.3) * (ring.bobAmplitude or 0.08)
      local depth = math.sin(a)
      local behind = depth > 0
      local layer = behind and "Player-1" or "Player+1"
      local shade = behind and (0.5 + 0.5 * (1 - depth)) or 1

      local to = world.distance(aim, { x, y })
      local theta = math.atan(to[2], to[1])
      local dx, dy = math.cos(theta), math.sin(theta)

      local kick = self.kick[i] or 0
      if kick > 0 then
        kick = math.max(0, kick - dt / kickTime)
        self.kick[i] = kick
        local k = kick * kick * (c.kickDistance or 0.45)
        x, y = x - dx * k, y - dy * k
      end

      local left = dx < 0
      env.addDrawable({
        image = sprite, position = { x, y }, centered = true,
        mirrored = left,
        rotation = left and (math.pi - theta) or theta,
        color = {
          math.floor(re.lerp(shade, back[1], 255)), math.floor(re.lerp(shade, back[2], 255)),
          math.floor(re.lerp(shade, back[3], 255)), 255
        }
      }, layer)

      local flash = self.flash[i] or 0
      if flash > 0 then
        local total = c.flashTime or 0.07
        local frame = flash > total * 0.5 and 1 or 2
        self.flash[i] = flash - dt
        local mx, my = x + dx * (muzzle + 0.55), y + dy * (muzzle + 0.55)
        env.addDrawable({
          image = (c.flashImage or "/items/active/weapons/ranged/muzzleflash.png") .. ":" .. (self.variant[i] or 1) .. "." .. frame,
          position = { mx, my }, centered = true, fullbright = true,
          mirrored = left, rotation = left and (math.pi - theta) or theta
        }, "Player+1")
        local fl = c.flashLight or { 200, 170, 90 }
        env.addLight({ position = { mx, my }, color = { fl[1], fl[2], fl[3] } })
      end
    end

    local lc = ring.lightColor or { 26, 22, 10 }
    env.addLight({ position = { cx, cy }, color = { lc[1], lc[2], lc[3] } })
  end
})
