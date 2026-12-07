-- Client draw handler of the reference trait re_ref_wisp (runs in the weapon's animation
-- script on every client that sees the holder). `data` is what the weapon-side script
-- passed to w:setDrawData("re_ref_wisp", ...).

reDraw.define("re_ref_wisp", {
  init = function(self, env)
    self.angle = 0
    self.flash = 0
    self.strikes = nil
  end,

  update = function(self, env, data, dt)
    if not data then return end
    local c = self.config
    self.angle = self.angle + (c.orbitSpeed or 2.6) * dt
    if self.strikes ~= nil and data.strikes ~= self.strikes then self.flash = 0.3 end
    self.strikes = data.strikes
    self.flash = math.max(0, self.flash - dt)

    -- the wisp grows as the strike gets closer
    local charge = (data.count or 0) / math.max(1, data.of or 1)
    local r = c.orbitRadius or 2.25
    local pos = {
      env.ownerPosition[1] + math.cos(self.angle) * r,
      env.ownerPosition[2] + math.sin(self.angle) * r * 0.45 + 0.5
    }
    local frame = math.floor(env.time * 12) % 4
    env.addDrawable({
      image = (c.image or "/projectiles/re/refbolt/refbolt.png") .. ":" .. frame,
      position = pos, centered = true, fullbright = true,
      scale = 0.55 + 0.35 * charge + 1.2 * (self.flash / 0.3)
    }, math.sin(self.angle) > 0 and "Player-1" or "Player+1")
    local lc = c.lightColor or {50, 110, 170}
    local k = 0.6 + 0.4 * charge
    env.addLight({ position = pos, color = { math.floor(lc[1] * k), math.floor(lc[2] * k), math.floor(lc[3] * k) } })
  end
})
