-- Shared helper of the shield traits (kill_shield, hit_shield). Weapon context.
--
-- The shield is the vanilla "damageAbsorption" resource: /stats/player_primary.lua takes
-- incoming damage from it before health. Only entities that have the resource can be
-- shielded (players; vanilla NPCs do not have it, so NPC holders get nothing).
-- All shield traits fill the same pool. Each grant is limited by its own cap: a grant never
-- raises the pool above cap * max health and never lowers it. So with both traits the
-- on-hit shield tops the pool up to 20% and kills push it on up to 50%.
-- The pool has no timer: it stays until damage uses it up. The status effect
-- re_trait_shield shows it (outline, light) and ends when the pool is empty.

reShield = reShield or {}

reShield.effect = "re_trait_shield"

-- Current pool and max health of the holder (0, max when the holder cannot be shielded).
function reShield.pool()
  local maxHealth = status.resourceMax("health") or 0
  if not status.isResource("damageAbsorption") then return 0, maxHealth, false end
  return status.resource("damageAbsorption"), maxHealth, true
end

-- Adds fraction * max health to the pool, up to cap * max health. Returns the amount added.
function reShield.grant(fraction, cap)
  local pool, maxHealth, ok = reShield.pool()
  if not ok or maxHealth <= 0 then return 0 end
  local add = math.min(fraction * maxHealth, cap * maxHealth - pool)
  if add <= 0 then return 0 end
  status.setResource("damageAbsorption", pool + add)
  status.addEphemeralEffect(reShield.effect, 5)
  return add
end
