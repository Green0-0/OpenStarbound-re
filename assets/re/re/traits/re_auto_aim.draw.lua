-- Draw handler of the Auto Aim trait (animation script context): a reticle of four corner
-- brackets on the enemy the weapon is aiming at, so the holder can see what the weapon
-- chose. Only drawn for the local player. data = { entity = id } | { dir, dist, height }.

local function rect(env, x0, y0, x1, y1, color)
  if x1 < x0 then x0, x1 = x1, x0 end
  if y1 < y0 then y0, y1 = y1, y0 end
  env.addDrawable({ poly = { {x0, y0}, {x1, y0}, {x1, y1}, {x0, y1} }, position = {0, 0}, color = color, fullbright = true }, "Overlay")
end

-- an L shaped corner at (x, y) opening toward (sx, sy)
local function bracket(env, x, y, sx, sy, len, thick, color)
  rect(env, x, y, x + sx * len, y + sy * thick, color)
  rect(env, x, y, x + sx * thick, y + sy * len, color)
end

reDraw.define("re_auto_aim", {
  init = function(self, env)
    self.entity = nil
    self.lock = 0
    self.pos = nil
  end,

  update = function(self, env, data, dt)
    if not env.isLocal or type(data) ~= "table" or not data.entity then
      self.entity = nil
      return
    end
    if not world.entityExists(data.entity) then return end
    local p = world.entityPosition(data.entity)
    if not p then return end
    if data.entity ~= self.entity then
      -- new target: the reticle closes in on it
      self.entity = data.entity
      self.lock = 0
    end
    self.lock = math.min(1, self.lock + dt / 0.18)
    local c = self.config
    local k = re.ease.outCubic(self.lock)
    local half = (c.reticleSize or 1.25) * (1.8 - 0.8 * k) + 0.06 * math.sin(env.time * 6)
    local rc = c.reticleColor or { 255, 96, 80 }
    local color = { rc[1], rc[2], rc[3], math.floor(230 * k) }
    local px = 0.125
    -- snap to world pixels so the brackets stay crisp
    local x = math.floor(p[1] / px + 0.5) * px
    local y = math.floor(p[2] / px + 0.5) * px
    half = math.floor(half / px + 0.5) * px
    local len, thick = 3 * px, px
    bracket(env, x - half, y - half, 1, 1, len, thick, color)
    bracket(env, x + half, y - half, -1, 1, len, thick, color)
    bracket(env, x - half, y + half, 1, -1, len, thick, color)
    bracket(env, x + half, y + half, -1, -1, len, thick, color)
  end
})
