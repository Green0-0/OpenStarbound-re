-- cook: eat_novelty colour cycle
function init()
  self.cycle = config.getParameter("cycleTime", 4)
  self.t = 0
end

function update(dt)
  self.t = (self.t + dt) % self.cycle
  effect.setParentDirectives(string.format("hueshift=%d", math.floor(360 * self.t / self.cycle)))
end

function uninit() end
