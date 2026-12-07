-- Lightning Field ("secondary", built from scratch): the holder swings at the sky, storm
-- clouds gather overhead and for `duration` seconds
--
--   * every enemy hit by this weapon is also struck by lightning: one extra hit of
--     strikeDamage on that enemy (basic, charged and secondary hits all call it)
--   * attack speed +25% (buffStats, a weapon stat modifier)
--   * movement speed +25% (status effect re_lightningfield, which also shows the field:
--     the cloud that follows the holder, sparks, the status icon with the time left, the
--     cloud blinking before it ends)
--
-- No recursion: a strike is a projectile fired with noProc (so this hook, every trait hook
-- and the energy bookkeeping ignore its hit) and sourceData.only = the enemy that was hit
-- (so a strike never splashes onto neighbours and one hit is always exactly one strike).
-- Strikes are attributed to the attack instance of the use that raised the field.
--
-- The field belongs to the drawn weapon: putting the weapon away ends it.
--
-- config:
--   energyCost
--   duration = 7 (scaled by secondaryPower), buffStats = { attackSpeed = 0.25 }
--   statusEffect = "re_lightningfield"
--   strikeDamage : flat level-1 damage of a strike, strikeDelay = 0.06 (seconds after the hit)
--   strikeProjectile = "re_lightningstrike"
--   baseDamage : flat level-1 damage of the sky swing itself, knockback
--   swoosh = "fire", sound = "skyslash"
--   stances : { windup, fire, recover }

require "/items/active/reweapons/reability.lua"

local Field = ReAbility.define("lightningfield", {})

local KEY = "lightningfield"

function Field:init()
  self.fieldActive = false
  self.strikes = 0
  self.strikeData = {}
end

function Field:activate(atk)
  local w = self.weapon
  local c = self.config
  local duration = (c.duration or 7) * self:stat("secondaryPower")
  self.fieldAttack = atk
  self.strikeDamage = w:attackDamage(atk, { base = c.strikeDamage or 7 })
  self.strikeData = {}
  self.fieldActive = true
  w:addStatModifier(KEY, c.buffStats or { attackSpeed = 0.25 }, duration)
  status.addEphemeralEffect(c.statusEffect or "re_lightningfield", duration)
end

function Field:update(dt)
  -- the stat modifier is the field's clock (the core expires it)
  if self.fieldActive and not self.weapon:hasStatModifier(KEY) then
    self.fieldActive = false
    self.strikeData = {}
  end
end

-- hook: every confirmed hit of this weapon
function Field:hitDealt(w, hit, atk)
  if hit.noProc or not self.fieldActive or not w:hasStatModifier(KEY) then return end
  if (hit.damage or 0) <= 0 and not hit.killed then return end
  if not hit.position or not hit.targetId then return end
  local c = self.config
  -- one sourceData table per target: the core caches sourceData by this table
  local sd = self.strikeData[hit.targetId]
  if not sd then
    sd = { noProc = true, tag = "lightning", only = hit.targetId }
    self.strikeData[hit.targetId] = sd
  end
  self.strikes = self.strikes + 1
  reProjectiles.fire(w, {
    type = c.strikeProjectile or "re_lightningstrike",
    position = { hit.position[1], hit.position[2] },
    aimVector = { 1, 0 },
    damage = self.strikeDamage,
    atk = self.fieldAttack,
    delay = c.strikeDelay or 0.06,
    applyStats = false,
    noHooks = true,
    sourceData = sd
  })
end

function Field:run(atk)
  local w = self.weapon
  local c = self.config

  local windup = self:setStance("windup", 0.05) or {}
  self:waitReal(windup.duration or 0.12)

  local fire = self:setStance("fire") or {}
  w:updateAim()
  self:setAnimationState("swoosh", c.swoosh or "fire", true)
  self:playSound(c.sound or "skyslash")
  self:burstParticles(atk.element .. "swoosh")

  -- the field is up before the swing connects, so the swing itself already calls lightning
  self:activate(atk)

  local opts = {
    damage = self:flatDamage(c.baseDamage or 8),
    knockback = c.knockback or 20,
    knockbackMode = "up",
    kind = c.damageKind
  }
  self:waitReal(fire.duration or 0.22, function()
    self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
  end)

  local recover = self:setStance("recover", 0.1) or {}
  self:setCancelable(true)
  self:waitReal(recover.duration or 0.25)
end

function Field:uninit()
  if self.fieldActive then
    self.fieldActive = false
    status.removeEphemeralEffect(self.config.statusEffect or "re_lightningfield")
  end
end
