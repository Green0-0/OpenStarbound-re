# VFX overhaul: the user's request (verbatim, 2026-12-06)

> There is another serious problems: the visuals are very disappointing. This is partly not the fault of the new features; Starbound simply has very plain and lackluster visuals regarding combat. Completely overhaul the current VFX/particles/shaders/textures system in Starbound with a more modern, flexible, and extensible system (make sure it is well designed and easily modified in case it needs to be adjusted in the future). This system should be capable of producing extremely detailed and high quality graphics (though they should fit in with the graphics of the rest of the game), and a very wide diversity of them for various purposes.
> Then, use that system to comprehensively improve the vfx of all combat related features in the game, such as hit effects, damage effects, etc. Also use them to upgrade the visuals of the newly created weapons. To name a few things that must change, currently the charging animation is awkward and unimpressive (especially midair, where the player looks like they are flexing a weird pose). Also, the frost wave staff attack was misunderstood; it should be a single wave that grows outwards (ie: the ice should expand and grow forward like an actual ice wave attack, not shoot outwards); it should not be a set of projectiles. For instance, if this wave had bounce, the tip that is growing out should bounce (thus forming an angled line where the icicles redirect at the bouncing point). Also upgrade the visuals of the other weapons as needed.
> Spawn as many Opus 5.5 subagents (up to 20) across several waves as needed to ensure this visual system is perfected to the highest degree of quality.

Process: waves of subagents (architecture + audit, engine/runtime, content, polish/review).
Only the orchestrating session builds and runs testing/sbtest tiers; subagents may run
`sbtest static`, the Lua mock harnesses and single-file `-fsyntax-only` checks.
Documents: DESIGN.md (architecture, work packages), AUDIT.md (inventory of current visuals).

## Follow-up from the user (verbatim, 2026-12-06)

> The ice wave is not a ground wave; it is just a wave (it should not be stuck on the ground). The icicles will grow in thin air, that is okay. Also, avoid overly flashy effects that would distract from combat, have a good balance of things that look good and things that are distracting, think hollow knight
