-- Blast Impact: every enemy hit of the weapon bursts at the hit position and hits the
-- OTHER enemies within config.radius blocks for config.damageFraction of that hit's damage.
-- The burst is a w:strike (noProc): it never bursts again, grants no energy, drops no ammo,
-- carries no trait on-hit effects and excludes the enemy that triggered it.
-- The visible burst is the strike projectile itself (re_traitblast), scaled with the
-- radius, so the effect matches the hitbox. Weapon script context.

reTraits.define("re_blast_hit", {
  init = function(self, w)
    local st = self.state
    st.count = 0
    -- tests / sandbox: bursts so far and the last one (send to the holder)
    message.setHandler("re.blastHit", function()
      return { count = st.count, position = st.position, damage = st.damage, exclude = st.exclude }
    end)
  end,

  hitDealt = function(self, w, hit, atk)
    if hit.noProc or hit.negated or (hit.damage or 0) <= 0 or not hit.position then return end
    if hit.targetType == "other" then return end
    local c = self.config
    -- one bookkeeping attack per source attack (not one per burst)
    local data = atk.data
    local blastAtk = data.reBlastAtk
    if not blastAtk then
      -- bookkeeping only: the burst must not replace the real attack as the weapon's
      -- "last attack" (re.weaponState) nor count as an attack of its own
      local last, count = w.lastAttack, w.attackCount
      blastAtk = w:newFreeAttack({ name = "blast", element = atk.element })
      w.lastAttack, w.attackCount = last, count
      data.reBlastAtk = blastAtk
    end
    local power = activeItem.ownerPowerMultiplier()
    if power <= 0 then power = 1 end
    local st = self.state
    st.count = (st.count or 0) + 1
    st.position, st.damage, st.exclude = hit.position, hit.damage * (c.damageFraction or 1), hit.targetId
    w:strike({
      position = hit.position,
      damage = hit.damage * (c.damageFraction or 1) / power,
      -- the burst projectile is drawn for a radius of config.projectileRadius at scale 1
      radius = (c.radius or 2.5) / (c.projectileRadius or 2.5) * w:stat("size"),
      atk = blastAtk,
      exclude = hit.targetId,
      element = hit.element,
      kind = hit.damageSourceKind,
      tag = "blast",
      projectile = c.projectile or "re_traitblast"
    })
  end
})
