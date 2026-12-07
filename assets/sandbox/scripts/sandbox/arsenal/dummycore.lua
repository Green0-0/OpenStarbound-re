-- Shared brain of the arsenal sandbox training dummies (monster and NPC flavour).
-- A dummy never moves, never attacks, has a huge health pool that refills when it is left
-- alone, and reports every hit to the stand object that spawned it (the stand keeps the
-- statistics, see /objects/sandbox/arsenal/dummystand/sandboxdummystand.lua).
--
-- Config (monster parameter / npc scriptConfig "sandboxDummy"):
--   standId   entity id of the stand            id, label   names
--   boss      true: flagged as a boss for the re-combat pipeline (stat + status property reBoss)
--   fragile   true: 1 HP, dies from any hit (the stand respawns it): for on-kill traits
--   weakness  element name: <element>Resistance -0.5
--   healDelay seconds without a hit before the health refills (default 3)
--
-- Used as: sandboxDummy.init(cfg), .update(dt), .poll(), .shouldDie(), .die()

sandboxDummy = {}
local D = sandboxDummy

local TINT = {
  boss = "?multiply=ff8a8a",
  fragile = "?multiply=b0b0b0",
  fire = "?multiply=ffb070",
  ice = "?multiply=9adfff",
  electric = "?multiply=fff07a",
  poison = "?multiply=a6f08a"
}

function D.init(cfg)
  D.cfg = type(cfg) == "table" and cfg or {}
  D.time = 0
  D.lastHit = -1000
  D.settle = 0.5
  D.home = nil
  D.healDelay = tonumber(D.cfg.healDelay) or 3
  local _, step = status.damageTakenSince()
  D.step = step

  local effects = { { stat = "grit", amount = 1.0 } }
  if not D.cfg.fragile then
    effects[#effects + 1] = { stat = "maxHealth", amount = 1000000 }
  end
  if D.cfg.boss then
    effects[#effects + 1] = { stat = "reBoss", amount = 1 }
    status.setStatusProperty("reBoss", true)
  end
  if type(D.cfg.weakness) == "string" then
    effects[#effects + 1] = { stat = D.cfg.weakness .. "Resistance", amount = -0.5 }
  end
  status.setPersistentEffects("sandboxdummy", effects)
  if D.cfg.fragile then
    status.setResource("health", 1)
  else
    status.setResourcePercentage("health", 1)
  end
  local tint = (D.cfg.boss and TINT.boss) or (D.cfg.fragile and TINT.fragile) or TINT[D.cfg.weakness or ""]
  if tint then pcall(status.setPrimaryDirectives, tint) end
end

local function toStand(fn, arg)
  local stand = D.cfg.standId
  if stand and world.entityExists(stand) then
    pcall(world.callScriptedEntity, stand, fn, arg)
  end
end

-- Reads new damage notifications and forwards them. Called from update and from the
-- engine's damage() callback (so a hit that kills a fragile dummy is still reported).
function D.poll()
  local notes, step = status.damageTakenSince(D.step)
  D.step = step
  for _, n in ipairs(notes or {}) do
    local dealt = tonumber(n.damageDealt) or 0
    if dealt > 0 and not n.negated then
      D.lastHit = D.time
      local sd = type(n.sourceData) == "table" and n.sourceData or {}
      toStand("sandboxDummyHit", {
        damage = dealt,
        healthLost = tonumber(n.healthLost) or 0,
        killed = n.killed == true or not status.resourcePositive("health"),
        sourceId = n.sourceEntityId,
        damageKind = n.damageSourceKind,
        hitType = n.hitType,
        re = sd.re == true,
        kind = sd.kind, ability = sd.ability, element = sd.element,
        dot = sd.dot == true, noProc = sd.noProc == true, tag = sd.tag,
        multiplier = n.targetMultiplier
      })
    end
  end
end

function D.update(dt)
  D.time = D.time + dt
  D.poll()

  -- stay exactly where we were put (knockback is refused through grit, this catches the rest)
  if D.settle > 0 then
    D.settle = D.settle - dt
    if D.settle <= 0 or mcontroller.onGround() then
      D.settle = 0
      D.home = mcontroller.position()
    end
  elseif D.home then
    local p = mcontroller.position()
    if math.abs(p[1] - D.home[1]) > 0.05 or math.abs(p[2] - D.home[2]) > 0.3 then
      mcontroller.setPosition(D.home)
    end
    mcontroller.setVelocity({ 0, 0 })
  end

  if not D.cfg.fragile then
    local pct = status.resourcePercentage("health")
    if pct < 0.3 or (pct < 1 and D.time - D.lastHit > D.healDelay) then
      status.setResourcePercentage("health", 1)
    end
  end
end

function D.shouldDie()
  if D.cfg.fragile then
    return not status.resourcePositive("health")
  end
  return false
end

function D.die()
  toStand("sandboxDummyDied", { fragile = D.cfg.fragile == true })
end
