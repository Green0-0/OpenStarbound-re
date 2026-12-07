-- Magnetic Recall (sniper rifle "secondary"): a sniper's hits drop their ammo far away,
-- well outside the pickup magnet radius. Recall spends a little energy to call EVERY ammo
-- pickup the holder owns within `range` blocks: they fly to the holder through terrain,
-- whatever the distance (message "re.pickupRecall" to the pickups, see
-- /projectiles/re/reammopickup.lua). Nothing to recall: the energy is refunded.
--
-- config: energyCost, range (blocks, scaled by secondaryPower), recover, stances { recall }
-- Animation (optional): emitter "recall", sounds "recall", "deny".
-- Draw data "magrecall": { seq, range, count } (expanding ring).

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/gun/gunkit.lua"

local Recall = ReAbility.define("magrecall", {})

function Recall:init()
  self.seq = 0
  self.lastCount = 0
end

function Recall:update(dt)
  reGun.tick(self.weapon)
end

function Recall:attackInfo()
  return { cycleTime = self.config.recover or 0.3, hitSlots = 1 }
end

-- Sends the recall to every pickup of the holder in range. Returns how many obeyed.
function Recall:callPickups(range)
  local w = self.weapon
  local name = w.cfg.ammoPickup or (w.combat.pickup or {}).projectile or "re_ammopickup"
  local ids = world.entityQuery(mcontroller.position(), range, { includedTypes = {"projectile"} }) or {}
  local count = 0
  for i = 1, #ids do
    if world.entityName(ids[i]) == name then
      local promise = world.sendEntityMessage(ids[i], "re.pickupRecall", w.ownerId)
      -- pickups are mastered where the weapon runs, so the answer is immediate; an
      -- unfinished promise (should not happen) is counted as obeyed
      if not promise:finished() or (promise:succeeded() and promise:result() == true) then count = count + 1 end
    end
  end
  return count
end

function Recall:run(atk)
  local w = self.weapon
  local c = self.config
  local range = (c.range or 60) * self:stat("secondaryPower")
  local count = self:callPickups(range)
  self.lastCount = count
  if count == 0 then
    -- nothing out there: give the energy back and say so
    if atk.cost and atk.cost > 0 then w:addEnergy(atk.cost, "refund") end
    self:playSound("deny")
    self:waitReal(0.12)
    return
  end
  self.seq = self.seq + 1
  w:setDrawData("magrecall", { seq = self.seq, range = math.min(range, c.ringRange or 14), count = count })
  self:playSound("recall")
  self:burstParticles("recall")
  self:setStance("recall", 0.08)
  self:waitReal(0.1)
  self:setCancelable(true)
  self:waitReal((c.recover or 0.3) - 0.1)
end

function Recall:uninit()
  self.weapon:setDrawData("magrecall", nil)
end
