-- Flying Weapon: the weapon leaves the hand and flies up to config.maxDistance blocks
-- toward the aim point; every shot starts at the weapon instead of at the holder. The
-- firing DIRECTION stays the core's (angle from the holder to the aim point). The weapon
-- always stops config.stopShort blocks before the aim point and never passes terrain
-- (see re_flying_weapon.common.lua). Flying out is eased; being pushed back by the cursor
-- or a wall is immediate on this side (the firing point must obey both limits on every
-- tick) and eased in the draw handler. Weapon script context.
--
-- The aim point is w.input.aimPosition, so it follows the Auto Aim trait when both are on
-- the weapon (the weapon then flies toward the auto target).

require "/re/traits/re_flying_weapon.common.lua"

reTraits.define("re_flying_weapon", {
  init = function(self, w)
    local st = self.state
    st.r = 0
    st.dx, st.dy = 1, 0
    st.pos = { 0, 0 }
    st.anchor = { 0, 0 }
    st.seq = 0
    st.sentSeq = -1
    st.mode = "idle"
    st.sentMode = nil
    st.ready = false
    w:setHeld(false)
    self:step(w, 0)
    self:publish(w)
    -- tests / sandbox: where the weapon is right now (send to the holder)
    message.setHandler("re.flyingWeapon", function()
      return { position = { st.pos[1], st.pos[2] }, anchor = { st.anchor[1], st.anchor[2] },
               distance = st.r, limit = st.limit, direction = { st.dx, st.dy } }
    end)
  end,

  step = function(self, w, dt)
    local st, c = self.state, self.config
    local p = mcontroller.position()
    local off = c.anchorOffset or { 0, 0.25 }
    st.anchor[1], st.anchor[2] = p[1] + off[1], p[2] + off[2]
    local dx, dy, limit = reFly.limits(c, st.anchor, w.input.aimPosition, st.dx, st.dy)
    st.dx, st.dy, st.limit = dx, dy, limit
    if st.r >= limit then
      st.r = limit
    else
      st.r = reFly.approach(st.r, limit, c.flyRate or 12, c.minSpeed or 6, dt)
    end
    st.pos[1] = st.anchor[1] + dx * st.r
    st.pos[2] = st.anchor[2] + dy * st.r
    st.ready = true
  end,

  publish = function(self, w)
    local st = self.state
    if st.seq == st.sentSeq and st.mode == st.sentMode then return end
    st.sentSeq, st.sentMode = st.seq, st.mode
    w:setDrawData(self.id, { seq = st.seq, mode = st.mode })
  end,

  -- runs after the input hook (aim is this tick's) and before the state machine / abilities
  update = function(self, w, dt)
    -- another trait owns the weapon's body (legendary halo / living staff): stand down
    if w.bodyOwner and w.bodyOwner ~= self.id then
      if not self.stoodDown then
        self.stoodDown = true
        self.state.ready = false
        self.state.sentMode = nil
        w:setDrawData(self.id, nil)
      end
      return
    end
    self.stoodDown = false
    self:step(w, dt)
    local st = self.state
    local mode = "idle"
    if w.state == "charging" then
      mode = (w.charge and w.charge.full) and "full" or "charging"
    end
    st.mode = mode
    self:publish(w)
  end,

  fireOrigin = function(self, w, o)
    local st = self.state
    if not st.ready or (w.bodyOwner and w.bodyOwner ~= self.id) then return end
    o.position = { st.pos[1], st.pos[2] }
    o.flying = true
    -- every point of the flight ray has a clear line to the holder
    o.blocked = false
  end,

  projectileSpawned = function(self, w, id, spec, atk)
    -- recoil / flash cue for the draw handler (published once per tick by update)
    self.state.seq = self.state.seq + 1
  end,

  uninit = function(self, w)
    w:setHeld(true)
    w:setDrawData(self.id, nil)
  end
})
