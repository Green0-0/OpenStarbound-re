-- Target-side handler of the trait "fear". Runs inside the status controller of the entity
-- that was hit. Only registers a handler (never define globals in a target script).
--
-- entry: { type = "trait_fear", effect = "re_trait_fear", duration = 2, bossImmune = true,
--          targetTypes = { "creature", "npc" } }
-- The first DIRECT hit of a weapon on this entity applies the effect; that hit is used up
-- even when the entity turns out to be immune. Chain hits and damage-over-time ticks carry
-- no on-hit entries, so they neither trigger nor use up the fear.

reTarget.effect("trait_fear", function(entry, ctx, result)
  local weapon = ctx.sourceData.weapon
  if weapon == nil then return end
  local seen = ctx.state.traitFearSeen
  if not seen then
    seen = {}
    ctx.state.traitFearSeen = seen
  end
  if seen[weapon] then return end
  seen[weapon] = true
  if result.killed then return end
  if entry.bossImmune and ctx.boss then return end
  if entry.targetTypes and not re.contains(entry.targetTypes, ctx.targetType) then return end
  status.addEphemeralEffect(entry.effect or "re_trait_fear", entry.duration or 2, ctx.sourceId)
end)
