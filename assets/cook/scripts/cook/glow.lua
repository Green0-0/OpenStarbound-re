-- cook: env_glow light (status effect cook_env_glow). Brightness by food tier:
-- tier = stat cook_env_glow (queue "effect" apply) or cookTotals.env_glow.
function init()
  self.color = config.getParameter("color", { 200, 190, 150 })
  self.base = config.getParameter("brightnessBase", 0.35)
  self.perTier = config.getParameter("brightnessPerTier", 0.09)
  self.tier = -1
  script.setUpdateDelta(30)
  update(0)
end

function update(dt)
  local tier = status.stat("cook_env_glow")
  if tier <= 0 then
    local t = status.statusProperty("cookTotals", {})
    tier = type(t) == "table" and type(t.env_glow) == "number" and t.env_glow or 0
  end
  tier = math.max(1, math.min(7, math.floor(tier + 0.5)))
  if tier == self.tier then return end
  self.tier = tier
  local k = math.min(1, self.base + self.perTier * tier)
  animator.setLightColor("cookglow", { math.floor(self.color[1] * k), math.floor(self.color[2] * k), math.floor(self.color[3] * k) })
end

function uninit()
end
