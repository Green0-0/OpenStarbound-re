-- Living Staff (staff legendary), draw handler: runs on every client that sees the holder.
-- data (from /re/traits/legend_living_staff.lua, sent on state changes and as a position
-- sync while the staff moves):
--   { seq, mode = "idle" | "seek" | "charge" | "cast" | "held", target, pos, vel, rot, tip,
--     element, cseq, cd, cp, focusSeq, focus, snapSeq }
-- The staff is re-simulated here with the same steering as on the weapon side
-- (legend_living_staff.sim.lua) and eased onto every synced position.

require "/re/traits/legend_living_staff.sim.lua"

local S = reLivingStaff
local MOTES = 7

local function mag(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

reDraw.define("legend_living_staff", {
  init = function(self, env)
    self.s = nil
    self.seq = nil
    self.mode = nil
    self.err = nil
    self.chargeT, self.chargeD, self.fullT = 0, 1, nil
    self.castT = nil
    self.recallT, self.recall = nil, nil
    self.appearT = nil
    self.focusSeq, self.focusT = nil, nil
    self.snapSeq, self.cseq = nil, nil
    self.motes = {}
    self.trail = {}
    self.trailTimer = 0
  end,

  snap = function(self, data)
    self.s = { pos = { data.pos[1], data.pos[2] }, vel = { data.vel[1], data.vel[2] }, rot = data.rot or 0 }
    self.err = nil
    self.trail = {}
  end,

  receive = function(self, env, data)
    local first = self.seq == nil
    self.seq = data.seq
    if first or not self.s or data.snapSeq ~= self.snapSeq then
      if not first and self.s and data.mode ~= "held" then self.appearT = 0 end
      self:snap(data)
    elseif data.mode ~= "held" then
      local e = world.distance(data.pos, self.s.pos)
      if mag(e) > 6 then self:snap(data) else self.err = e end
    end
    self.snapSeq = data.snapSeq

    if data.mode == "charge" and (self.mode ~= "charge" or data.cseq ~= self.cseq) then
      self.chargeD = math.max(0.05, data.cd or 1)
      self.chargeT = (data.cp or 0) * self.chargeD
      self.fullT = nil
      self.motes = {}
    end
    self.cseq = data.cseq
    if data.mode == "cast" and self.mode ~= "cast" then self.castT = 0 end
    if data.mode == "held" and self.mode ~= "held" and self.s then
      self.recall = { pos = { self.s.pos[1], self.s.pos[2] }, rot = self.s.rot or 0 }
      self.recallT = 0
    end
    if not first and data.focusSeq ~= self.focusSeq then self.focusT = 0 end
    self.focusSeq = data.focusSeq
    self.mode = data.mode
  end,

  update = function(self, env, data, dt)
    if not data or not data.pos then
      self.seq, self.s = nil, nil
      return
    end
    local c = self.config
    local fx = c.fx or "/re/traits/legend_fx/"
    if data.seq ~= self.seq then self:receive(env, data) end

    local sprite = env.sprite
    if type(sprite) ~= "string" or sprite == "" then sprite = c.fallbackSprite end
    local colors = c.elementColors or {}
    local col = colors[data.element or "default"] or colors.default or { 255, 214, 130 }
    local s = self.s

    -- ------------------------------------------------ in the holder's hand (secondary)
    if self.mode == "held" then
      if self.recallT then
        -- the staff vanishes from where it was in a collapsing glow
        self.recallT = self.recallT + dt
        local k = self.recallT / 0.16
        if k >= 1 then
          self.recallT = nil
        else
          local r = self.recall
          env.addDrawable({
            image = sprite, position = r.pos, centered = true, rotation = r.rot, fullbright = true,
            scale = 1 - 0.5 * k, color = { 255, 255, 255, math.floor(200 * (1 - k)) }
          }, "Player+1")
          env.addDrawable({
            image = fx .. "glow.png", position = r.pos, centered = true, fullbright = true,
            scale = 1.6 * (1 - k) + 0.3, color = { col[1], col[2], col[3], math.floor(220 * (1 - k)) }
          }, "Player+1")
        end
      end
      return
    end

    -- ------------------------------------------------ flight (same model as the weapon side)
    local tpos = nil
    if data.target and world.entityExists(data.target) then tpos = world.entityPosition(data.target) end
    local goal, speed
    if tpos then
      goal, speed = S.holdPoint(s.pos, tpos, env.ownerPosition, c), c.seekSpeed or 30
    else
      goal, speed = S.hoverPoint(env.ownerPosition, env.facing, c), c.returnSpeed or 22
    end
    S.step(s, goal, dt, c, speed)
    if self.err then
      local k = math.min(1, dt * 9)
      s.pos[1], s.pos[2] = s.pos[1] + self.err[1] * k, s.pos[2] + self.err[2] * k
      self.err[1], self.err[2] = self.err[1] * (1 - k), self.err[2] * (1 - k)
      if math.abs(self.err[1]) + math.abs(self.err[2]) < 0.01 then self.err = nil end
    end
    local working = self.mode == "charge" or self.mode == "cast"
    S.turn(s, working and tpos or nil, dt, c)

    local rot = s.rot or 0
    local bobK = self.mode == "idle" and 1 or 0.3
    local bob = math.sin(env.time * (c.bobSpeed or 2.4)) * (c.bobAmplitude or 0.22) * bobK
    local x, y = s.pos[1], s.pos[2] + bob
    local ax, ay = -math.sin(rot), math.cos(rot)          -- the staff's axis (toward its head)

    -- cast recoil: kicks back along its axis, eases home
    if self.castT then
      self.castT = self.castT + dt
      if self.castT > 0.3 then
        self.castT = nil
      else
        local k = 1 - self.castT / 0.3
        x, y = x - ax * (c.castKick or 0.55) * k * k, y - ay * (c.castKick or 0.55) * k * k
      end
    end

    -- motion trail while it travels
    local sp = mag(s.vel)
    self.trailTimer = self.trailTimer - dt
    if self.trailTimer <= 0 then
      self.trailTimer = 0.03
      table.insert(self.trail, 1, { x, y, rot })
      self.trail[6] = nil
    end
    if sp > 9 then
      local strength = math.min(1, (sp - 9) / 14)
      for i = 2, #self.trail, 2 do
        local g = self.trail[i]
        env.addDrawable({
          image = sprite, position = { g[1], g[2] }, centered = true, rotation = g[3], fullbright = true,
          color = { col[1], col[2], col[3], math.floor(90 * strength * (1 - i / 7)) }
        }, "Player-1")
      end
    end

    -- aura + the staff itself
    local appear = 1
    if self.appearT then
      self.appearT = self.appearT + dt
      appear = math.min(1, self.appearT / 0.2)
      if appear >= 1 then self.appearT = nil end
    end
    local breathe = 0.8 + 0.2 * math.sin(env.time * 3.1)
    env.addDrawable({
      image = fx .. "glow.png", position = { x, y }, centered = true, fullbright = true,
      scale = 1.6 + 1.2 * (1 - appear), color = { col[1], col[2], col[3], math.floor(46 * breathe + 150 * (1 - appear)) }
    }, "Player-1")
    env.addDrawable({
      image = sprite, position = { x, y }, centered = true, rotation = rot,
      fullbright = appear < 1, color = { 255, 255, 255, math.floor(255 * appear) }
    }, "Player+1")

    local tipDistance = data.tip or c.tipOffset or 2
    local tx, ty = x + ax * tipDistance, y + ay * tipDistance
    local light = 0.25

    -- ------------------------------------------------ charge: an orb gathers at the head
    if self.mode == "charge" then
      self.chargeT = self.chargeT + dt
      local p = math.min(1, self.chargeT / self.chargeD)
      local pulse = 0
      if p >= 1 then
        self.fullT = (self.fullT or 0) + dt
        pulse = 0.5 + 0.5 * math.sin(self.fullT * 11)
        local k = self.fullT / 0.25
        if k < 1 then
          env.addDrawable({
            image = fx .. "ring.png", position = { tx, ty }, centered = true, fullbright = true,
            scale = 0.3 + 1.0 * re.ease.outCubic(k), color = { 255, 255, 255, math.floor(255 * (1 - k)) }
          }, "Player+1")
        end
      end
      local e = re.ease.outQuad(p)
      env.addDrawable({
        image = fx .. "glow.png", position = { tx, ty }, centered = true, fullbright = true,
        scale = 0.35 + 0.9 * e + 0.15 * pulse, color = { col[1], col[2], col[3], math.floor(110 + 110 * e) }
      }, "Player+1")
      env.addDrawable({
        image = fx .. "glow.png", position = { tx, ty }, centered = true, fullbright = true,
        scale = 0.15 + 0.4 * e + 0.08 * pulse, color = { 255, 255, 255, math.floor(150 + 105 * e) }
      }, "Player+1")
      -- motes drawn into the orb
      for i = 1, MOTES do
        local m = self.motes[i]
        if not m or m.r <= 0.12 then
          m = { a = math.random() * 2 * math.pi, r = 1.0 + math.random() * 0.9, v = 3.5 + math.random() * 3 }
          self.motes[i] = m
        end
        m.r = m.r - m.v * (0.6 + 0.8 * p) * dt
        m.a = m.a + 2.2 * dt
        if m.r > 0.12 then
          env.addDrawable({
            image = fx .. (i % 2 == 0 and "spark.png" or "mote.png"),
            position = { tx + math.cos(m.a) * m.r, ty + math.sin(m.a) * m.r }, centered = true, fullbright = true,
            color = { col[1], col[2], col[3], math.floor(255 * math.min(1, (1.9 - m.r) * 1.2)) }
          }, "Player+1")
        end
      end
      light = 0.35 + 0.65 * e
    end

    -- ------------------------------------------------ cast: flash and ring at the head
    if self.castT then
      local k = self.castT / 0.22
      if k < 1 then
        env.addDrawable({
          image = fx .. "glow.png", position = { tx, ty }, centered = true, fullbright = true,
          scale = 2.0 * (1 - k) + 0.3, color = { 255, 255, 255, math.floor(255 * (1 - k)) }
        }, "Player+1")
        env.addDrawable({
          image = fx .. "ring.png", position = { tx, ty }, centered = true, fullbright = true,
          scale = 0.4 + 1.3 * re.ease.outCubic(k), color = { col[1], col[2], col[3], math.floor(255 * (1 - k)) }
        }, "Player+1")
        light = math.max(light, 1.4 * (1 - k))
      end
    end

    env.addLight({
      position = { tx, ty },
      color = { math.floor(col[1] * 0.5 * light), math.floor(col[2] * 0.5 * light), math.floor(col[3] * 0.5 * light) }
    })

    -- ------------------------------------------------ focus ping on the marked enemy
    if self.focusT then
      self.focusT = self.focusT + dt
      local k = self.focusT / 0.35
      local fpos = data.focus and world.entityExists(data.focus) and world.entityPosition(data.focus)
      if k >= 1 or not fpos then
        self.focusT = nil
      else
        local fc = c.focusColor or { 255, 178, 60 }
        env.addDrawable({
          image = fx .. "ring.png", position = fpos, centered = true, fullbright = true,
          scale = 2.6 - 1.6 * re.ease.outCubic(k), color = { fc[1], fc[2], fc[3], math.floor(255 * (1 - k * k)) }
        }, "Overlay")
      end
    end
  end
})
