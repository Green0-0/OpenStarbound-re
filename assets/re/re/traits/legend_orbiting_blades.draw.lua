-- Orbiting Blades (melee legendary), draw handler: runs on every client that sees the
-- holder. data = { seq, slots = {0|1, ...}, phase, launchSeq, launchSlot } from
-- /re/traits/legend_orbiting_blades.lua. The ring turns on the local clock; `phase` only
-- corrects it (eased) whenever the weapon side reports a change.

local TWO_PI = 2 * math.pi

reDraw.define("legend_orbiting_blades", {
  init = function(self, env)
    self.angle = 0
    self.err = 0
    self.seq = nil
    self.launchSeq = nil
    self.vis = {}
    self.bursts = {}
  end,

  slotPosition = function(self, env, i, n)
    local o = self.config.orbit or {}
    local center = o.center or { 0, 0 }
    local a = self.angle + (i - 1) * TWO_PI / n
    return env.ownerPosition[1] + center[1] + math.cos(a) * (o.radiusX or 3.5),
           env.ownerPosition[2] + center[2] + math.sin(a) * (o.radiusY or 0.9), a
  end,

  update = function(self, env, data, dt)
    if not data or not data.slots then
      self.seq = nil
      return
    end
    local c = self.config
    local o = c.orbit or {}
    local fx = c.fx or "/re/traits/legend_fx/"
    local n = #data.slots

    self.angle = self.angle + (o.speed or 2.3) * dt
    if data.seq ~= self.seq then
      if self.seq == nil then
        self.angle = data.phase or 0
        self.err = 0
        self.launchSeq = data.launchSeq
      else
        self.err = re.angleDiff(self.angle, data.phase or self.angle)
      end
      self.seq = data.seq
      if data.launchSeq ~= self.launchSeq then
        self.launchSeq = data.launchSeq
        local slot = data.launchSlot
        if slot then
          local x, y = self:slotPosition(env, slot, n)
          self.bursts[#self.bursts + 1] = { x = x, y = y, t = 0 }
          self.vis[slot] = 0
        end
      end
    end
    if self.err ~= 0 then
      local step = self.err * math.min(1, dt * 10)
      self.angle = self.angle + step
      self.err = self.err - step
      if math.abs(self.err) < 0.002 then self.err = 0 end
    end

    local sprite = env.sprite
    if type(sprite) ~= "string" or sprite == "" then sprite = c.fallbackSprite end
    local back = o.backTint or { 165, 165, 190 }
    local fadeIn = math.max(0.05, o.fadeIn or 0.45)
    local count = 0

    for i = 1, n do
      local vis = self.vis[i] or 0
      if data.slots[i] == 1 then
        vis = math.min(1, vis + dt / fadeIn)
        count = count + 1
      else
        vis = 0
      end
      self.vis[i] = vis
      if vis > 0 then
        local x, y, a = self:slotPosition(env, i, n)
        y = y + math.sin(env.time * (o.bobSpeed or 2.6) + i * 1.7) * (o.bobAmplitude or 0.12)
        local depth = math.sin(a)                       -- > 0: far side of the ring
        local k = re.ease.outCubic(vis)
        local behind = depth > 0
        local shade = behind and (0.5 + 0.5 * (1 - depth)) or 1
        local layer = behind and "Player-1" or "Player+1"
        local alpha = math.floor(255 * k)
        if vis < 1 then
          -- forming: a warm glow that collapses into the blade
          env.addDrawable({
            image = fx .. "glow.png", position = { x, y }, centered = true, fullbright = true,
            scale = 1.8 - 1.0 * k, color = { 255, 190, 90, math.floor(200 * (1 - k)) }
          }, layer)
        end
        env.addDrawable({
          image = sprite, position = { x, y }, centered = true,
          rotation = -math.cos(a) * (o.lean or 0.2),
          scale = 1 + 0.45 * (1 - k),
          fullbright = vis < 1,
          color = {
            math.floor(re.lerp(shade, back[1], 255)), math.floor(re.lerp(shade, back[2], 255)),
            math.floor(re.lerp(shade, back[3], 255)), alpha
          }
        }, layer)
      end
    end

    -- a blade just left: quick ring where it was
    for i = #self.bursts, 1, -1 do
      local b = self.bursts[i]
      b.t = b.t + dt
      local k = b.t / 0.18
      if k >= 1 then
        table.remove(self.bursts, i)
      else
        env.addDrawable({
          image = fx .. "ring.png", position = { b.x, b.y }, centered = true, fullbright = true,
          scale = 0.3 + 0.9 * re.ease.outCubic(k), color = { 255, 214, 130, math.floor(230 * (1 - k)) }
        }, "Player+1")
      end
    end

    if count > 0 then
      local lc = o.lightColor or { 9, 6, 2 }
      local center = o.center or { 0, 0 }
      env.addLight({
        position = { env.ownerPosition[1] + center[1], env.ownerPosition[2] + center[2] },
        color = { lc[1] * count, lc[2] * count, lc[3] * count }
      })
    end
  end
})
