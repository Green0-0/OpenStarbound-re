-- Draw handler of Ricochet Mark: a turning bracket reticle on every marked enemy (snaps in
-- when the mark lands, blinks during its last second) with one pip per ricochet left.
-- Data: { seq, marks = { { id, time (seconds left when sent), charges }, ... } }.

local RETICLE = "/items/active/reweapons/abilities/gun/art/markreticle.png"
local PIP = "/items/active/reweapons/abilities/gun/art/markpip.png"

reDraw.define("ricochetmark", {
  init = function(self, env)
    self.seq = nil
    self.marks = {}      -- id -> { expires (local clock), born, charges }
  end,

  update = function(self, env, data, dt)
    if not data then
      self.marks = {}
      self.seq = nil
      return
    end
    if data.seq ~= self.seq then
      self.seq = data.seq
      local old = self.marks
      self.marks = {}
      for _, m in ipairs(data.marks or {}) do
        local prev = old[m.id]
        self.marks[m.id] = { expires = env.time + (m.time or 0), born = prev and prev.born or env.time, charges = m.charges or 0,
                             hit = prev and prev.charges ~= m.charges and env.time or (prev and prev.hit) }
      end
    end
    for id, m in pairs(self.marks) do
      local left = m.expires - env.time
      local pos = left > 0 and world.entityExists(id) and world.entityPosition(id)
      if pos then
        local age = env.time - m.born
        local snap = 1 + 1.4 * math.max(0, 1 - age / 0.18)                 -- shrinks onto the target
        local kick = m.hit and math.max(0, 1 - (env.time - m.hit) / 0.15) or 0
        local visible = left > 1 or math.floor(left * 10) % 2 == 0          -- blink at the end
        if visible then
          env.addDrawable({ image = RETICLE .. (kick > 0 and "?brightness=60" or ""), position = pos, centered = true, fullbright = true,
                            rotation = env.time * 1.6, scale = snap + 0.25 * kick }, "Overlay")
          local n = math.min(m.charges, 8)
          for i = 1, n do
            env.addDrawable({ image = PIP, position = { pos[1] + (i - (n + 1) / 2) * 0.375, pos[2] + 1.75 }, centered = true, fullbright = true }, "Overlay")
          end
        end
        env.addLight({ position = pos, color = {70, 52, 12} })
      end
    end
  end
})
