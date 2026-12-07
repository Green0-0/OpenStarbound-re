-- Trait still_energy: +5 energy at the end of every full second the holder stands still.
-- "Still" is measured on the holder's position (less than config.speedThreshold blocks/s
-- between two ticks): mcontroller.velocity() is not zero for an entity resting on the
-- ground (gravity is applied and cancelled every tick). Moving resets the running second.

reTraits.define("still_energy", {
  init = function(self, w)
    self.state.timer = 0
    self.state.last = mcontroller.position()
  end,

  update = function(self, w, dt)
    local pos = mcontroller.position()
    local last = self.state.last or pos
    self.state.last = pos
    local limit = (self.config.speedThreshold or 0.5) * dt
    if math.abs(pos[1] - last[1]) > limit or math.abs(pos[2] - last[2]) > limit then
      self.state.timer = 0
      return
    end
    local interval = self.config.interval or 1
    local t = self.state.timer + dt
    -- 1e-6: sixty 1/60 s ticks are one second, whatever the float sum says
    if t >= interval - 1e-6 then
      t = t - interval
      if t < 0 then t = 0 end
      w:addEnergy(self.config.energy or 5, "still_energy")
    end
    self.state.timer = t
  end
})
