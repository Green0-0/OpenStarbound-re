-- Draw handler of the Stored Charge trait (animation script context): while the holder is
-- not charging, a dimmed copy of the charge bar shows how much charge is stored. When a
-- charge starts the core's own bar takes over (it starts at the stored progress).
-- Local player only. data = { stored = 0..1 } or nil.

local PX = 0.125

reDraw.define("re_charge_store", {
  init = function(self, env)
    self.alpha = 0
    self.shown = 0
    self.hold = 0
  end,

  update = function(self, env, data, dt)
    if not env.isLocal then return end
    local stored = type(data) == "table" and data.stored or 0
    local charge = env.param("reCharge")
    local charging = type(charge) == "table" and charge.state == "charging"
    -- wait for the core bar's cancel / interrupt animation before the ghost fades in
    if charging then self.hold = 0.45 else self.hold = math.max(0, self.hold - dt) end
    local want = (stored > 0.005 and not charging and self.hold <= 0) and 1 or 0
    self.alpha = re.approach(self.alpha, want, dt / (want > 0 and 0.2 or 0.06))
    if stored > 0.005 then self.shown = stored end
    if self.alpha <= 0.01 then return end

    local hud = re.config().hud or {}
    local off = hud.chargeBarOffset or { 0, -3.25 }
    local x = math.floor(env.ownerPosition[1] / PX + 0.5) * PX + off[1]
    local y = math.floor(env.ownerPosition[2] / PX + 0.5) * PX + off[2]
    local layer = hud.layer or "Overlay"
    local images = hud.images or "/items/active/reweapons/hud/"
    local a = self.alpha
    local c = self.config.color or { 120, 200, 255 }
    local half, h = 18 * PX, 2 * PX
    local pulse = 0.5 + 0.5 * math.sin(env.time * 3)

    env.addDrawable({ image = images .. "chargeframe.png" .. string.format("?multiply=ffffff%02x", math.floor(140 * a)),
                      position = {x, y}, centered = true, fullbright = true }, layer)
    env.addDrawable({
      poly = { {-half, -h}, {-half + 2 * half * self.shown, -h}, {-half + 2 * half * self.shown, h}, {-half, h} },
      position = {x, y}, fullbright = true,
      color = { c[1], c[2], c[3], math.floor((120 + 50 * pulse) * a) }
    }, layer)
    env.addDrawable({ image = images .. "chargegloss.png" .. string.format("?multiply=ffffff%02x", math.floor(140 * a)),
                      position = {x, y}, centered = true, fullbright = true }, layer)
  end
})
