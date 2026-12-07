-- Client draw handler of the Counter secondary (counter.lua), key "counter".
-- data = { state = "window" | "hold" | "parry" | "end", seq, blocks, window }
--   window : the parry window is open: bright shield arc in front of the holder and a ring
--            that closes onto it as the window runs out (the timing cue)
--   hold   : guarding after the window: dimmer, steady arc
--   parry  : successful parry: white burst, expanding ring, sparks, light
--   end    : the stance was dropped: quick fade
-- `blocks` counts negated hits that were not parries: each one pulses the arc.
-- Everything is drawn with fullbright lines, animated on the client's own clock.

local RADIUS = 2.6
local ARC = math.rad(75)
local SEGMENTS = 10

local function color(c, a)
  return { c[1], c[2], c[3], math.floor(255 * math.max(0, math.min(1, a))) }
end

local function arc(env, radius, from, to, segments, width, col)
  local o = env.ownerPosition
  local prev
  for i = 0, segments do
    local a = from + (to - from) * i / segments
    local p = { math.cos(a) * radius, math.sin(a) * radius }
    if prev then
      env.addDrawable({ line = { prev, p }, width = width, color = col, position = o, fullbright = true }, "Player+1")
    end
    prev = p
  end
end

reDraw.define("counter", {
  init = function(self, env)
    self.seq = nil
    self.state = nil
    self.t = 0
    self.blocks = 0
    self.blockT = 1
  end,

  update = function(self, env, data, dt)
    if not data then return end
    if data.seq ~= self.seq or data.state ~= self.state then
      if data.seq ~= self.seq then self.blocks = data.blocks or 0 end
      -- "hold" continues the clock of "window"
      if not (data.seq == self.seq and data.state == "hold") then self.t = 0 end
      if data.state == "parry" then
        for i = 1, 10 do
          local a = math.random() * 2 * math.pi
          env.spawnParticle({
            type = "ember", size = 1.5, color = {255, 255, 255, 255}, fullbright = true, light = {60, 80, 100},
            timeToLive = 0.3, destructionAction = "shrink", destructionTime = 0.25,
            velocity = { math.cos(a) * 16, math.sin(a) * 16 }, approach = { 30, 30 }, finalVelocity = { 0, 0 }
          }, { env.ownerPosition[1] + math.cos(a) * 1.2, env.ownerPosition[2] + math.sin(a) * 1.2 })
        end
      end
      self.seq, self.state = data.seq, data.state
    end
    if (data.blocks or 0) ~= self.blocks then
      self.blocks = data.blocks or 0
      self.blockT = 0
    end
    self.t = self.t + dt
    self.blockT = self.blockT + dt

    local c = self.config or {}
    local bright = c.windowColor or {255, 255, 255}
    local steady = c.holdColor or {120, 200, 255}
    local t = self.t
    local centre = env.facing >= 0 and 0 or math.pi
    local pulse = math.max(0, 1 - self.blockT / 0.15)

    if self.state == "window" then
      local window = math.max(0.05, data.window or 0.2)
      local k = math.min(1, t / window)
      arc(env, RADIUS, centre - ARC, centre + ARC, SEGMENTS, 2.5, color(bright, 1))
      arc(env, RADIUS - 0.3, centre - ARC * 0.8, centre + ARC * 0.8, SEGMENTS, 1, color(steady, 0.8))
      -- closing ring: reaches the arc exactly when the window ends
      arc(env, RADIUS + 1.6 * (1 - k), centre - ARC, centre + ARC, SEGMENTS, 1, color(bright, 0.35 + 0.5 * k))
      env.addLight({ position = env.ownerPosition, color = {70, 100, 130} })
    elseif self.state == "hold" then
      local flicker = 0.6 + 0.12 * math.sin(env.time * 18)
      arc(env, RADIUS + 0.25 * pulse, centre - ARC, centre + ARC, SEGMENTS, 1.5 + 2 * pulse, color(steady, flicker + 0.4 * pulse))
      arc(env, RADIUS - 0.3, centre - ARC * 0.8, centre + ARC * 0.8, SEGMENTS, 1, color(steady, 0.35))
      env.addLight({ position = env.ownerPosition, color = {25, 45, 70} })
    elseif self.state == "parry" then
      local d = 0.3
      if t < d then
        local k = t / d
        local e = 1 - (1 - k) * (1 - k)
        arc(env, RADIUS + 3.2 * e, 0, 2 * math.pi, 20, 3 * (1 - k) + 0.5, color(bright, 1 - k))
        arc(env, RADIUS * (1 - 0.5 * e), 0, 2 * math.pi, 14, 1.5, color(steady, 0.8 * (1 - k)))
        local o = env.ownerPosition
        for i = 0, 7 do
          local a = i * math.pi / 4 + 0.39
          local r0, r1 = RADIUS * 0.6 + 2.5 * e, RADIUS * 0.6 + 2.5 * e + 1.6 * (1 - k)
          env.addDrawable({ line = { { math.cos(a) * r0, math.sin(a) * r0 }, { math.cos(a) * r1, math.sin(a) * r1 } },
                            width = 1.5, color = color(bright, 1 - k), position = o, fullbright = true }, "Player+1")
        end
        local l = math.floor(230 * (1 - k))
        env.addLight({ position = o, color = { l, l, l } })
      end
    elseif self.state == "end" then
      local d = 0.12
      if t < d then
        arc(env, RADIUS, centre - ARC, centre + ARC, SEGMENTS, 1, color(steady, 0.5 * (1 - t / d)))
      end
    end
  end
})
