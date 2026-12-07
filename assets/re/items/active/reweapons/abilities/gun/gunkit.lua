-- Shared helpers of the gun abilities (gunfire, ricochetmark, overclock, blastjump,
-- steadyaim): muzzle flash, recoil pose, dry fire. Not an ability itself.
--
-- Animation contract (all optional, everything is guarded): state type "firing" (off /
-- fire) with a "muzzleFlash" part using the tag <variant>, light "muzzleFlash", particle
-- emitters "muzzleFlash", "muzzleSmoke", "casing", sounds "fire", "empty".
-- /items/active/reweapons/test/gun/re_testgun.animation provides all of them.

require "/scripts/re/util.lua"

reGun = reGun or {}

-- Flash, light, particles and sound of one shot. opts: variants (3), emitter, smoke
-- (false = none), casing (true = eject one), sound (name | false), pitch ({min, max}),
-- lightTime (0.06).
function reGun.muzzleFlash(ability, opts)
  opts = opts or {}
  local w = ability.weapon
  pcall(animator.setPartTag, "muzzleFlash", "variant", math.random(1, opts.variants or 3))
  ability:setAnimationState("firing", "fire", true)
  ability:burstParticles(opts.emitter or "muzzleFlash")
  if opts.smoke ~= false then ability:burstParticles("muzzleSmoke") end
  if opts.casing then ability:burstParticles("casing") end
  pcall(animator.setLightActive, "muzzleFlash", true)
  w.reGunFlashOff = w.time + (opts.lightTime or 0.06)
  local sound = opts.sound
  if sound ~= false then
    sound = sound or "fire"
    if opts.pitch and animator.hasSound(sound) then
      pcall(animator.setSoundPitch, sound, opts.pitch[1] + math.random() * (opts.pitch[2] - opts.pitch[1]))
    end
    ability:playSound(sound)
  end
end

-- Call from every gun ability's update(dt): switches the muzzle light off again.
function reGun.tick(w)
  local off = w.reGunFlashOff
  if off and w.time >= off then
    w.reGunFlashOff = nil
    pcall(animator.setLightActive, "muzzleFlash", false)
  end
end

-- Snaps into the ability's "fire" stance (plus `kick` degrees of extra muzzle climb) and
-- eases into its "cooldown" stance. Both stances are optional.
function reGun.recoil(ability, kick)
  local fire = ability:stance("fire")
  if fire then
    if kick and kick ~= 0 then
      local s = {}
      for k, v in pairs(fire) do s[k] = v end
      s.armRotation = (fire.armRotation or 0) + kick
      s.weaponRotation = (fire.weaponRotation or 0) + kick * 0.5
      fire = s
    end
    ability.weapon:setStance(fire)
  end
  local cooldown = ability:stance("cooldown")
  if cooldown then ability.weapon:setStance(cooldown, cooldown.duration or 0.1) end
end

-- The gun is locked (overclock vent, ...) until weapon time `w.reGunLock`.
function reGun.locked(w)
  return (w.reGunLock or 0) > w.time
end

-- Click, a small twitch of the gun and nothing else. Rate limited.
function reGun.dryFire(ability)
  local w = ability.weapon
  if (w.reGunDryUntil or 0) > w.time then return end
  w.reGunDryUntil = w.time + 0.22
  ability:playSound("empty")
  if w.state == "idle" and w.stances.idle then
    local dry = ability:stance("dry") or w.stances.dry
    if dry then
      w:setStance(dry)
      w:setStance(w.stances.idle, dry.duration or 0.14)
    end
  end
end
