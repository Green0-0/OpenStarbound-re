-- Target-side handler of the reference trait re_ref_mark. Runs inside the status
-- controller of the entity that was hit (loaded on demand by /scripts/re/damagepipeline.lua
-- because the .retrait lists it as "targetScript"). Only register handlers here: never
-- define globals such as init / update / applyDamageRequest in a target script.

reTarget.effect("re_ref_mark", function(entry, ctx, result)
  if result.killed then return end
  -- re-apply at most twice a second however fast the weapon hits
  if not reTarget.cooldown("re_ref_mark", 0.5) then return end
  status.addEphemeralEffect(entry.effect or "glow", entry.duration or 5, ctx.sourceId)
end)
