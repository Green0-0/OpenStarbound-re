-- Stored Charge: when a charge ends without the charged attack (interrupted by damage,
-- released early, weapon put away) its progress is kept; the next charge resumes from it.
-- No decay. Using the charged attack spends it. The stored fraction is written to the item
-- instance (parameter "reStoredCharge", only when it changes), so it also survives
-- swapping weapons. The charge bar starts at the stored progress (the core syncs the bar
-- after the chargeStart hook) and a ghost bar shows it while not charging
-- (re_charge_store.draw.lua). Weapon script context.

reTraits.define("re_charge_store", {
  init = function(self, w)
    local v = config.getParameter("reStoredCharge", 0)
    self.state.stored = type(v) == "number" and re.clamp(v, 0, 1) or 0
    self:publish(w)
  end,

  publish = function(self, w)
    local v = self.state.stored
    w:setDrawData(self.id, v > 0 and { stored = v } or nil)
  end,

  set = function(self, w, v)
    v = re.round(re.clamp(v, 0, 1), 3)
    if v == self.state.stored then return end
    self.state.stored = v
    activeItem.setInstanceValue("reStoredCharge", v)
    self:publish(w)
  end,

  chargeStart = function(self, w, c)
    local stored = self.state.stored or 0
    if stored > 0 then
      c.time = math.max(c.time or 0, stored * c.duration)
      c.resumed = stored
    end
  end,

  chargeEnd = function(self, w, c, reason)
    if reason == "release" then
      self:set(w, 0)
    else
      self:set(w, (c.time or 0) / math.max(0.01, c.duration or 1))
    end
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
  end
})
