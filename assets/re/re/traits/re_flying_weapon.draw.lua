-- Draw handler of the Flying Weapon trait (animation script context, every client).
-- The held weapon is hidden (w:setHeld(false)); this draws the weapon sprite at the same
-- place the weapon script fires from, computed locally from the holder position and the
-- aim point with the shared geometry, so nothing is sent per tick. Local polish only:
-- eased flight in both directions, hover bob, eased rotation, recoil kick and a light
-- flash per shot, a glow while charging.
-- data = { seq = shots fired so far, mode = "idle" | "charging" | "full" }

require "/re/traits/re_flying_weapon.common.lua"

local function aimPoint(env, c)
  -- with Auto Aim on the weapon the aim point is the auto target, not the cursor
  local auto = env.param("reDraw_re_auto_aim")
  if type(auto) == "table" then
    if auto.entity and world.entityExists(auto.entity) then
      local p = world.entityPosition(auto.entity)
      if p then return p end
    end
    if auto.dir then
      return { env.ownerPosition[1] + auto.dir * (auto.dist or 10), env.ownerPosition[2] + (auto.height or 0) }
    end
  end
  return env.aimPosition
end

reDraw.define("re_flying_weapon", {
  init = function(self, env)
    self.r = 0
    self.dx, self.dy = 1, 0
    self.angle = nil
    self.kick = 0
    self.seq = nil
    self.glow = 0
    self.anchor = { 0, 0 }
    self.pos = { 0, 0 }
    self.upright = false
    local ok, size = pcall(root.imageSize, env.sprite)
    if ok and type(size) == "table" and size[2] > size[1] * 1.3 then self.upright = true end
  end,

  update = function(self, env, data, dt)
    if not data or not env.sprite then return end
    local c = self.config
    local off = c.anchorOffset or { 0, 0.25 }
    local anchor = self.anchor
    anchor[1], anchor[2] = env.ownerPosition[1] + off[1], env.ownerPosition[2] + off[2]

    local dx, dy, limit, wallLimit = reFly.limits(c, anchor, aimPoint(env, c), self.dx, self.dy)
    self.dx, self.dy = dx, dy
    if self.r < limit then
      self.r = reFly.approach(self.r, limit, c.flyRate or 12, c.minSpeed or 6, dt)
    else
      self.r = reFly.approach(self.r, limit, c.returnRate or 16, c.minSpeed or 6, dt)
    end
    if self.r > wallLimit then self.r = wallLimit end

    -- one kick per shot
    if self.seq ~= nil and data.seq ~= self.seq then self.kick = 1 end
    self.seq = data.seq
    self.kick = math.max(0, self.kick - dt / (c.kickTime or 0.14))
    local kick = re.ease.outQuad(self.kick) * (c.kickDistance or 0.4)

    local charging = data.mode == "charging" or data.mode == "full"
    self.glow = re.approach(self.glow, charging and 1 or 0, dt / 0.15)

    local bob = math.sin(env.time * (c.bobSpeed or 3.2)) * (c.bobAmplitude or 0.09)
    local r = math.max(0, self.r - kick)
    local pos = self.pos
    pos[1] = anchor[1] + dx * r
    pos[2] = anchor[2] + dy * r + bob

    local facingLeft = dx < 0
    local rotation
    if self.upright then
      -- staves stay upright and lean into the aim direction
      rotation = -(c.uprightLean or 0.45) * math.abs(dx) - 0.5 * self.kick * (c.uprightLean or 0.45)
    else
      local aim = math.atan(dy, dx)
      local want = facingLeft and (math.pi - aim) or aim
      if not self.angle or self.wasLeft ~= facingLeft then self.angle = want end
      self.angle = self.angle + re.angleDiff(self.angle, want) * math.min(1, dt * (c.turnRate or 22))
      rotation = self.angle + 0.35 * self.kick
    end
    self.wasLeft = facingLeft

    env.addDrawable({
      image = env.sprite, position = pos, centered = true,
      rotation = rotation, mirrored = facingLeft
    }, "Player+1")

    if self.glow > 0.01 then
      local g = c.glowColor or { 70, 110, 150 }
      local k = self.glow * (data.mode == "full" and (0.85 + 0.15 * math.sin(env.time * 9)) or 0.6)
      env.addLight({ position = pos, color = { math.floor(g[1] * k), math.floor(g[2] * k), math.floor(g[3] * k) } })
    end
    if self.kick > 0.01 then
      local f = c.fireLightColor or { 190, 170, 120 }
      local k = self.kick
      env.addLight({ position = pos, color = { math.floor(f[1] * k), math.floor(f[2] * k), math.floor(f[3] * k) } })
    end
  end
})
