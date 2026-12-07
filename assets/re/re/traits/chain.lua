-- Trait chain: every direct hit arcs to nearby enemies for 50% of the damage it dealt.
--
-- Weapon context. For each direct, damaging hit on an enemy: the nearest `maxTargets`
-- other enemies within `range` blocks of the hit target (in line of sight of it) each take
-- fraction * hit.damage. A chain hit is a one-tick re_strike projectile on the chained
-- target whose sourceData carries `only = <that entity>`, so it hits exactly that entity:
-- never the original target, never a bystander. Chain hits are noProc: they do not chain
-- again, carry no on-hit trait entries and grant no energy; kills by them still count.
-- The arcs are drawn by chain.draw.lua from the data published here.

reTraits.define("chain", {
  init = function(self, w)
    self.state.seq = 0
    self.state.pending = {}
  end,

  hitDealt = function(self, w, hit, atk)
    if hit.noProc or hit.damage <= 0 or hit.targetType == "other" then return end
    local c = self.config
    local from = hit.targetId and world.entityExists(hit.targetId) and world.entityPosition(hit.targetId) or hit.position
    if not from then return end
    local targets = re.findEnemies(w.ownerId, from, c.range or 8, {
      exclude = hit.targetId, lineOfSight = c.lineOfSight ~= false, max = c.maxTargets or 3
    })
    if #targets == 0 then return end

    -- hit.damage includes the owner's power multiplier; the pipeline applies it again
    local damage = hit.damage * (c.fraction or 0.5) / math.max(0.0001, activeItem.ownerPowerMultiplier())
    -- one trait attack per triggering attack keeps the bookkeeping small
    local chainAtk = atk.data.chainAttack
    if not chainAtk then
      chainAtk = w:newFreeAttack({ name = "Chain", element = atk.element })
      atk.data.chainAttack = chainAtk
    end

    local pending = self.state.pending
    for i = 1, #targets do
      local id = targets[i]
      local pos = world.entityPosition(id)
      if pos then
        reProjectiles.fire(w, {
          type = c.projectile or "re_strike",
          position = pos,
          aimVector = {1, 0},
          damage = damage,
          atk = chainAtk,
          scale = c.strikeRadius or 1.5,
          applyStats = false,
          noHooks = true,
          sourceData = { noProc = true, only = id, tag = "chain" },
          params = { speed = 0 }
        })
        pending[#pending + 1] = { from[1], from[2], pos[1], pos[2] }
      end
    end
  end,

  -- all arcs of one tick travel in one scripted animation parameter
  update = function(self, w, dt)
    local pending = self.state.pending
    if #pending == 0 then return end
    self.state.seq = self.state.seq + 1
    w:setDrawData(self.id, { seq = self.state.seq, links = pending })
    self.state.pending = {}
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
  end
})
