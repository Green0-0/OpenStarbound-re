# Combat VFX audit (read-only survey, 2026-12-06)

Input for the VFX overhaul. Lists every combat-related visual in the game today, where it
lives, what it looks like now and what is weak about it. The engine-side VFX system is
designed separately in `doc/vfx/DESIGN.md`; this file is about content.

Conventions: paths without a prefix are relative to the repo root. `vanilla:/x` means the
file `/x` inside `assets/packed.pak` (extracted for this audit into
`/tmp/claude-1000/s/274589126276/scratchpad/vanilla`, never modified). 8 px = 1 block;
the player is ~3 blocks (24 px) tall.

Sections:
1. Vanilla / global combat visuals
2. The re combat overhaul (`assets/re`)
3. Sandbox (`assets/sandbox`)
4. Client screenshot scenarios and latest PNGs
5. Top 30 visual problems (ranked)
6. Remake checklist (by family)

## 1. Vanilla / global combat visuals

Extracted vanilla copies: `/tmp/claude-1000/s/274589126276/scratchpad/vanilla`; contact
sheets `/tmp/claude-1000/s/274589126276/scratchpad/sheet{1,2,3,4}.png` (hit sparks,
death/status, explosions, swooshes).

**Already overridden by the repo: nothing in this area.** None of the 29 `.patch` files in
`assets/opensb`, `assets/re`, `assets/sandbox` touches `/damage/*`,
`elementaltypes.config`, `/particles/*`, `/stats/*`, `/animations/*` or
`/projectiles/explosions/*`. `assets/re/player.config.patch` only changes movement and
energy regen. The only re combat-feel code is the weapon-local hitstop
(`reweapon.lua:1201`) and the charge-bar shake (`reweaponanimation.lua:224`).

### 1.1 Damage kinds: hit particles and sounds
- `vanilla:/damage/*.damage` (95 kinds) + `vanilla:/damage/elementaltypes.config`.
  `effects[material][hitType] = {sounds, particles}`; materials organic (405 monsters),
  robotic (31), stone (23), wooden (4); `metal` (2 monsters) has **no** effects defined.
  Hit types hit/stronghit/weakhit/kill/shieldhit; the client falls back to `hit`
  (`source/game/StarWorldClient.cpp:1848-1868`).
- Building blocks (`vanilla:/animations/<name>/`):
  - `defaulthitspark` 4x16x16, 0.15 s, white ring -> yellow blob -> ring; not FB. Generic "pop".
  - `largehitspark` 5x43x43, pale-blue 4-point star collapsing to a line; same on every
    element/material, not FB.
  - `hammerhitspark`, `spearhitspark`, `1hswordhitspark`, `2hswordhitspark`,
    `axehitspark`: five pixel-identical copies of one 16x16 star.
  - Material embers: 1 px squares, 2 per bullet / 6 per melee hit (24 on robotic/stone
    kill); organic red, robotic/stone yellow, wooden brown; no directional bias, not FB,
    read as dust.
  - Elemental stronghit extras (x3): fire `flamepuff` (FB), ice `icecloudpuff` (dull
    grey-blue smoke), poison `poisondust` (8x8 olive, near invisible), electric
    `lightningsparks` (FB + violet light).
- **Main weakness:** a normal hit with an elemental weapon looks identical to a physical
  hit; element shows only on stronghit (negative resistance). No impact flash/light, sparks
  not oriented along the hit, kills look like hits.
- Families: physical melee (broadsword, shortsword, slash, dagger, spear, axe, hammer, fist,
  lash, impact, novelty items, gnomesmack, sawblade, brain) = largehitspark + embers;
  fire/ice/poison/electric families (13-15 kinds each: barrier, every melee class, bow,
  plasma, bullets) = class spark + element extra on stronghit; physical projectiles
  (default, standardbullet, shotgunbullet, plasma*, bow, gnomebeam) = defaulthitspark + 2
  embers; snowball/tarball/bugnet/capture/fishing = spark only; no visuals: applystatus,
  bite, breath, direct, falling, heat, hidden, hunger, nodamage. `shield` = text particle
  "^shadow;BLOCK" size 0.5 cyan, ttl 0.3 (tiny).

### 1.2 Damage numbers
- `vanilla:/particles/damagenumbers/*.particle` (5 elements x normal/strong/weak):
  `type:text` "^shadow;$dmg$", FB, up 15 then down, ttl 0.7, shrink 0.5 s; size 1.0 /
  1.2 / 0.8. Colours: default red `[255,0,0,180]` (semi-transparent), fire orange, ice
  blue, poison green, electric dull violet. Kill/shieldhit reuse normal. Also
  `shieldnumber.particle` ("BLOCKED"), `energynumber.particle`, `guardbroken.particle`.
- Engine: `StarWorldClient.cpp:1790-1846` batches per (kind, source, target) for 0.2 s
  (`vanilla:/client.config:97`), shows `ceil(amount-0.1)`, suppresses <= 0. Drawn in
  `source/rendering/StarWorldPainter.cpp:226-235` (font size 12 x pixelRatio x size, cap
  128; rotation/directives/fade ignored for text).
- Weaknesses: dark translucent red on dark/red/brown backgrounds; crits only 20% bigger, no
  pop/outline; no kill or heal numbers; all numbers follow the same arc and overlap; no
  per-hitter offset. re damage-over-time ticks use kind `default` (plain red).

### 1.3 Hit flash, hurt, invulnerability blink (Lua only, no engine support)
- Monster (`vanilla:/stats/monster_primary.lua:49-61,101-112`): 0.07 s `fade=ff0000=0.85`
  (red); stronghit white; **weakhit `000000=0.0` = no flash**.
- Monster stun (`vanilla:/monsters/monster.lua:102-114`): hurt frame only; the stars
  sprite `vanilla:/animations/stunned/stunned.png` exists but is unused.
- NPC (`vanilla:/stats/npc_primary.lua:39,94-112`): same red flash; crew blink.
- Player (`vanilla:/stats/player_primary.lua:58,104-116,202-212`,
  `vanilla:/player.config:460-470`): **no hit flash**; hits > 10% max health give 1 s
  invulnerability blinking 85% transparent every 0.15 s + species `ouch`. Small hits give
  no visual at all; no vignette/shake.
- `vanilla:/stats/effects/redflash/` one-shot red flash + white embers.
- Engine: no hit-flash primitive; the only shake is `Object::damageShake()`
  (`source/game/StarObject.cpp:1411`, tiles/objects).

### 1.4 Death effects
- Monsters: `deathParticles` -> burst `deathPoof` defined in each of 333 monster
  `.animation` files: `monstersplosion` (6x40x40 red blob splatter, 0.35 s, not FB; green
  variant), 8 `deathfizz` (3x3 glints), 1-2 red 1 px `deathember`. Bosses use the same.
  Per-monster gibs in `vanilla:/particles/monsterdeath/*`. Weak: one 0.35 s red puff for
  every species/element, no flash/light/smoke/dissolve, no elemental deaths (burn to ash,
  frozen shatter, electrocute).
- Player: `vanilla:/humanoid.config:56-77` -> `vanilla:/animations/playerdeath/` (14x43x43,
  0.8 s "beam out" white -> blue star -> droplets). Not FB, no light, no screen reaction.

### 1.5 Status effects (`vanilla:/stats/effects/<dir>/`)
Template everywhere: `setParentDirectives("fade=RRGGBB=a")` + one emitter over the bound
box + optional light.
- `burning`: `fade=BF3300=0.25`, 7/s `burningdust` (~3x4 px flames), light, loop sound.
  Reads "slightly orange", not on fire; no smoke, no FB flames.
- `electrified`: `fade=7733AA=0.25` violet, 5/s `electricswoosh` teslabolt sparks (FB);
  tint disagrees with the cyan bolt; chain jumps have no arc.
- `frostslow` / `frostsnare`: `fade=00BBFF=0.15` + sparkle5 + embers; no frozen read.
- `weakpoison` ("poisoned"): pulsing green fade + green 1.5 px drips; no bubbles/gas.
- `wet` (blue drips, fine), `tarslow` (`300030=0.8` blackens), `slimeslow`, `mudslow`,
  `glueslow` (same template), `staffslow` (invisible).
- `stun`: identical to electrified (violet + sparks). `paralysis`: electric swoosh, no
  tint. `techstun`: magenta tint only. `invulnerable`, `vulnerability`, `elitemonster`,
  element block statuses: no visual.
- Shields `shieldeffect/`: `staticshield` 3 px cyan border, `bubbleshield` animated bubble,
  `techshield` none.
- Healing: `regeneration*`, `heal` (bandage/medkit/salve...) = dim red 6x6 crosses +
  red embers (read as damage); `healingwater` orespark; `energyregen` green embers
  (same as poison drips); `shieldregen` cyan embers; `melting` orange + burning.
- **Bleeding: none in vanilla** (FU has one).
- Generic weaknesses: flat tint + 1 px specks; nothing FB except electric; tints of
  stacked statuses accumulate into mud; stun = electrified; heals look hostile.

### 1.6 Knockback, stun, healing, shields/energy, low health
- Knockback: no visual (no dust, skid, trail); `vanilla:/particles/skid1.particle`,
  `dash.particle` exist (movement only).
- Shield block (`vanilla:/items/active/shields/shield.lua:49-52,127-134`,
  `shield.animation:68-78`): perfect block = 2 px pale-blue border + burst of 5x5
  sparkles; normal block = sound + "BLOCK" text; guard break = text. Unused orphans:
  `perfectblock.particle`, `animations/perfectblock/` (45x78 shield silhouette),
  `shieldspark.particle`.
- Energy: out-of-energy burst (`vanilla:/player/stat_primary.animation` `outOfEnergy`:
  20 sub-pixel embers, back layer); bar `source/frontend/StarTeamBar.cpp:167-170` green ->
  blue when regen blocked -> grey locked. (re disables passive regen; the re weapon gauge
  is separate, see 2.2.)
- Low health: nothing (health bar never flashes; no vignette/heartbeat).
- Monster health bar (`interface.config:monsterHealth`, `StarMainInterface.cpp:1172`):
  10 chunks, no recent-damage trail.

### 1.7 Explosions (`vanilla:/projectiles/explosions/`)
- `regularexplosion2` (via `regularexplosionknockback.config`, 16+ users): 6x80x80 frames
  in 0.2 s (white disc -> yellow rim -> grey-blue rings), 7 grey `smoke`, `spark`, 7
  `mediumflame`, 7 `smallflame`, orange one-shot light, tile radius 4. Flat cartoon disc,
  ~12 frames, no volume/debris/shake.
- Elemental `fire/ice/electric/poisonexplosion.png` (same template recoloured) spawned via
  `elementalexplosions/<el>plasmaexplosion(status).projectile`. re's Flare Bomb uses the
  fire one.
- `elementimpact/*`: tiny 3-particle loops (on-hit puffs of staff/wand projectiles).
- `bulletexplosion` (47 users), `plasmabulletexplosion` (30): spark + sound; the engine
  `spark` action (`source/game/StarProjectile.cpp:840-857`) only fires on tile hits, so
  bullets hitting entities show only the damage-kind particle.
- ~80 other folders (smallregularexplosion, smokeexplosion, rocketexplosion, molotov, ...)
  are action lists over the same dozen particles: `smoke`, `whitepoof`, `sparks`,
  `fireswoosh1-4`, `electricswoosh1/2`, `iceswoosh1-4`, `poisonswoosh1-4`, `burningdust`,
  `fireember`, `shockwave*`, `sparkle1-6`, `cartoonstars`.

### 1.8 Swooshes and staff/gun projectiles
- `vanilla:/items/active/weapons/melee/<class>/swoosh*/<element>swoosh.png`: 3 frames,
  0.1 s transition (~33 ms per frame), not FB, zLevel -1. Broadsword 81x49 crescent
  (physical = pale cyan-white), swoosh2/3 thrust streaks, hammer 57x49, axe 44x38, dagger
  32x20; elemental variants with flame tongues. Elemental broadsword PNGs are 4 cells wide
  vs 3 declared.
- Swing particles (`combobroadsword.animation:104-155`): fire/electric/ice swoosh
  particles; **poison swing also emits `fireswoosh2` (copy-paste bug)**; physical none.
- Weak: one-frame flash, no trail/afterimage, no FB on elemental arcs, same arc for every
  tier.
- Staff: `staff.animation` FB `chargeEffect` + element charge emitters; projectiles
  `vanilla:/projectiles/activeitems/staff/elementorb/<el>orb.png` (4x18x18), plasmaball...
- Guns: `standardbullet` 17x3 no light; `plasmabullet` 4x15x8 FB; `rocketshell` + smoke.

### 1.9 Engine capabilities and gaps (summary; the design is `doc/vfx/DESIGN.md`)
- Particles (`source/game/StarParticle.hpp`): ember / textured / animated / streak
  ("looks awful", `StarWorldPainter.cpp:194`) / text; size, color, light, fade,
  fullbright, directives (textured only), velocity/finalVelocity/approach, rotation,
  angularVelocity, destructionAction (fade/shrink/image), ttl, layer back/middle/front,
  collision flags, `trail` (crude 0-ttl copy per tick), variance.
- No additive/screen blend (no glow/bloom), no curves over life, no scale-over-life except
  shrink-on-destroy, text ignores rotation/directives.
- Lights: static point lights on particles/projectiles, one-shot `light` action, no decay.
- Post-process layers exist (`StarClientApplication.cpp:510-590`,
  `StarRenderingLuaBindings.cpp`, shaders `assets/opensb/rendering/effects/*`): the only
  hook for full-screen flashes/vignettes.
- No camera shake (`StarClientApplication.cpp:1513-1535` is aim pan only), no per-hit
  global hitstop (`GlobalTimescale` is server-wide), no hit direction in client hit
  effects, one directives slot shared by hit flash, blink and statuses, no outline
  primitive besides `border=`.

### 1.10 Frackin' Universe
- Referenced by `testing/profiles.json:20-23` (profile `fu`, `{workspace}/Mods/`) ->
  `/home/user/Documents/Games/OpenStarbound-Re/Mods/fu.pak` (741 MB; extracted for the audit
  to `/tmp/claude-1000/s/274589126276/scratchpad/fu`).
- FU **replaces outright**: `stats/monster_primary.lua`, `npc_primary.lua`,
  `player_primary.lua` (hit flash logic), the Lua/animations of `burning`, `electrified`,
  `weakpoison`, `wet`, `tarslow`, `slimeslow`, `melting`, `paralysis`, `heal`,
  `regeneration*`, `energyregen`, `elementalaura`, `vulnerability`, `rage`,
  `damage/poisonlash.damage`, `particles/frozenslow*.particle`,
  `physicalexplosionknockback.projectile`. Editing those vanilla files would be lost (or
  would break FU) depending on load order: do hit flash engine-side or as an additive
  `primaryScriptSources` entry (FU appends there too).
- FU **adds**: 12 elements via `damage/elementalTypes.config.patch` (corrosive, aether,
  hoarfrost, bioweapon, cosmic, freedom, fu, hellfire, meow, radioactive, shadow,
  silverweapon) with their own damage-number particles -> a new damage-number system must
  keep the `damageNumberParticles` schema / unknown element keys; 140 extra `.damage` files
  that reuse vanilla hitspark animations (re-skinning `/animations/*hitspark*` propagates
  to FU, rewriting `.damage` files does not); 1552 status effects (incl.
  `fu_weaponeffects/bleeding`) on the same tint+emitter template; 164 particles.
- Safest overhaul route: replace shared sprites/particles by path
  (`defaulthitspark`, `largehitspark`, `flamepuff`, `monstersplosion`,
  `/particles/damagenumbers/*`) and do flash/numbers/shake in the engine.

### 1.11 Vanilla data bugs found
- `monster_primary.lua:106` weak hits flash `000000=0.0` (no flash).
- `combobroadsword.animation:142` poison swing emits `fireswoosh2`.
- Orphans: `animations/stunned`, `perfectblock.particle` + `animations/perfectblock`,
  `shieldspark.particle`. Five identical hitspark sheets. `metal` material undefined.


## 2. The re combat overhaul (`assets/re`)

### 2.0 Cross-cutting facts that shape every re visual

- **Stances are the only animation.** Every pose is an `armRotation` / `weaponRotation`
  (+ optional `weaponOffset`) pair in the `.activeitem`, applied by
  `ReWeapon:setStance` (`assets/re/items/active/reweapons/reweapon.lua:1362`) with an
  optional outCubic blend. There is no body pose, no per-ground/per-air variant, no arm
  frame choice (`frontArmFrame`/`backArmFrame` are supported but no weapon sets them), no
  squash/lean, no anticipation curve beyond a straight lerp.
- **Charge = same stance on the ground and in the air.** `ReWeapon:chargeStance`
  (`reweapon.lua:701`) picks `charge`/`charged` from the ability or weapon; there is no
  `airCharge` stance. In the air the core "air-freezes" the holder
  (`freezeInAir`, `reweapon.lua:1315`: velocity zeroed every tick, gravity left on so the
  player keeps the *jump/fall body frame*). Result: a body frozen in the jump/fall pose
  (legs tucked/spread) with both arms raised 20-30 degrees above horizontal holding the
  weapon up = the "flexing a weird pose in midair" the user reported. On the ground the same
  arms-up stance over the idle body reads as "presenting" the weapon rather than charging.
  Charge stances in use:
  | weapon | charge (arm / weapon deg) | charged | notes |
  |---|---|---|---|
  | all 4 test staves + ref staff | 20 / -20 | 30 / -15 | staff held up-and-forward, rigid, `aimAngle 0` (ignores cursor) |
  | re_test_crescentblade (Spin Slash) | 20 / -85 | 30 / -95 | blade held level in front at shoulder height |
  | re_test_galeblade (Plunge) | 60 / 100, offset [0, 2.25] | 70 / 110 | blade raised overhead pointing up/back, weapon lifted 2.25 blocks |
  | re_test_stormhammer (Thunder Slam) | 70 / -5, offset [0, 1.75] | 95 / -12 | hammer straight overhead |
  | re_test_wardspear (Flurry) | -115 / 25 | -125 / 35 | arm pulled back low, follows aim (`allowRotate`) |
  | re_ref_sword | 100 / -15 | 112 / -5 | overhead |
  The `charge -> charged` delta is only 10 degrees, so the moment of "fully charged" has
  almost no pose read; the only full-charge cues are the HUD bar flash, a sound, and (swords)
  `bladeDirectives fade=FFFFFF=0.35` (whole blade tinted white).
- **Melee charge has no build-up VFX at all**: no particles, no glow, no light, no
  converging energy. Staves reuse the vanilla generated-staff `chargeEffect` glow (13-frame
  orb) plus the vanilla `<element>charge` particle emitter and a light whose colour is
  stepped in 8 networked steps (`spellcast.lua:setGlow`).
- **Swooshes are vanilla.** Every melee weapon uses the vanilla animation
  (`combobroadsword.animation`, `comboshortsword.animation`, `hammer.animation`,
  `spear.animation`) and its swoosh sheets; Spin Slash / Spin Jump reuse vanilla
  `spinswoosh.png`. Elemental flavour is only `burstParticles(atk.element .. "swoosh")`
  (vanilla `physicalswoosh` / `electricswoosh` emitters). No trail, no smear frames, no
  per-weapon colour, no weight difference between a shortsword flick and a hammer smash.
- **Hit stop exists but only freezes the weapon** (`ReWeapon:hitStop`, animation rate 0,
  max 0.08 s); no camera shake, no target flash, no impact frame, no hit spark of our own.
  Hit visuals on the target are therefore whatever the vanilla damage kind gives (section 1).
- **Damage-over-time ticks** (trait `dot`, ember ring burn) use `damageKind "default"`
  (`assets/re/scripts/re/damagepipeline.lua:252-315`): they show as plain white numbers with
  the generic hit puff, no burn/poison visual on the target.
- **Parent directives stack blindly.** re_slow, re_icefield, re_trait_freeze, re_trait_mark,
  re_ricochetmark, re_trait_shield and re_trait_fear each call `effect.setParentDirectives`
  with fade/border directives; several at once give muddy double borders and colour mixes,
  with no priority or combined "status look".
- **Sprite pipeline**: all re art is drawn by Python/PIL generators (polygons, lines,
  ellipses, supersample + threshold). Consistent but flat: almost no shading ramps, outlines
  are 1 px dark, no hand-drawn smears, and most effects are 3-6 frames.

### 2.1 Weapons, ability by ability

Files: `assets/re/items/active/reweapons/{ref,test/*}/*.activeitem`, ability scripts in
`assets/re/items/active/reweapons/abilities/{melee,staff,gun}/`, projectiles in
`assets/re/projectiles/re/**`.

#### Reference weapons (`ref/`) - framework fixtures, low priority but still visible
- **re_ref_sword**: vanilla broadsword animation; combo + heavy slash (`heavyslash.lua`) +
  dash slash (`dashslash.lua`, vanilla `fire2` swoosh while dashing; no afterimage/dust).
  Charge stance overhead (100/-15).
- **re_ref_staff**: vanilla staff animation; charged = `boltcast.lua` fan of `re_refbolt`
  (4-frame 12x12 blue disc with dark outline, `projectiles/re/refbolt/refbolt.png`, ember
  trail, `plasma3` reap sound); secondary Nova = ring of the same bolts. Bolts read like
  UI buttons, not magic.
- **re_ref_gun**: vanilla gun animation, `re_refbullet` = vanilla `standardbullet.png`;
  Overdrive secondary = 3 piercing vanilla bullets, no distinct look.

#### re_test_crescentblade (broadsword, physical)
- Basic "Combo Slash": 3 steps, vanilla broadsword swooshes `fire`/`fire2`/`fire3`; poses
  windup1 90/-10 -> fire1 -45/-55; windup2 -15/-60 -> fire2 -150/55 (upswing); fire3 0/-90
  (thrust). The third hit (knockback 25) looks no heavier than the first.
- Charged "Spin Slash" (`spinslash.lua`): 2 rotations = 4 vanilla `spinswoosh` frames
  (3-frame, 0.09 s) alternating sides, holder flips facing. Charge pose 20/-85 (blade level
  at chest). Full charge = blade whitened. The spin has no radial blur/ring, no ground dust.
- Secondary "Sword Energy" (`swordenergy.lua` -> `re_swordenergy`): 4-frame 20x48 thin blue
  crescent (`projectiles/re/melee/swordenergy/swordenergy.png`) + ember particles, 75
  blocks/s, flies 90 blocks through walls. Physical sword fires an electric-blue crescent;
  crescent is a 2-3 px line, tiny vs. its 1.5-block spawn swoosh; no wall-pass effect.

#### re_test_galeblade (shortsword)
- Basic "Quick Combo": vanilla shortsword swooshes `fire`,`fire2`,`fire` (3rd step reuses
  the 1st swoosh).
- Charged "Plunge" (`plunge.lua`): charge pose 60/100 with weaponOffset [0, 2.25] (blade
  lifted 2.25 blocks above the hand: the sword floats detached above the head); leap,
  dive with the blade down (no speed lines / afterimage), impact `re_plungeimpact`
  (`projectiles/re/melee/plungeimpact/plungeimpact.png`, 4 frames of 64x16 grey dust
  puffs spreading sideways) + vanilla `hammer_hit_ground3`. Dust is grey-on-grey, low
  contrast, no shock ring or debris, reads as a fart puff rather than a slam.
- Secondary "Spin Jump" (`spinjump.lua`): vanilla `spinswoosh` state "fire" repeated while
  launched; no upward gust/trail, hang frame has no anticipation cue.

#### re_test_stormhammer (hammer, electric)
- Basic "Smash": 2 vanilla hammer swooshes (`fire` both times).
- Charged "Thunder Slam" (`shockwave.lua`): charge overhead 70/-5 -> 95/-12 (offset 1.75);
  slam + `groundImpact` burst + a row of `re_meleeshockwave` pillars that reuse the
  **vanilla** `electricshockwave.png` (5 frames of 10x22) with delays. Pillars are thin and
  tall, read as a picket fence; no ground crack, no light sweep along the floor.
- Secondary "Lightning Field" (`lightningfield.lua`, status `re_lightningfield`): holder
  swings at the sky; a storm cloud (`stats/effects/re/re_lightningfield/clouds.png`,
  generated, 12 frames 72x18 form/loop/fade, slate grey with a dithered white flash) follows
  the holder; vanilla `electricswoosh1/2` sparks; every hit calls a `re_lightningstrike`
  (`projectiles/re/melee/lightningstrike/lightningstrike.png`, 4 frames 32x144, 18 blocks
  tall, jagged 2-3 px bolt with a white star at the foot). Cloud is dull grey (almost
  invisible at night / underground), dithered checker flash looks like a rendering bug; the
  strike lacks a screen flash / ground scorch and the bolt is a thin line.

#### re_test_wardspear (spear)
- Basic "Thrust": vanilla spear swoosh `fire` twice, aimed at cursor; no lunge trail.
- Charged "Flurry" (`flurry.lua`): 6 stabs, each `swoosh fire` + `physicalswoosh` burst;
  charge pose -115/25 (spear pulled back low) is the one charge pose that reads correctly,
  but in the air it hangs with the spear pointing into the ground.
- Secondary "Counter" (`counter.lua` + `counter.draw.lua`): fullbright **line drawables**
  (shield arc in front, closing timing ring, parry burst of radial lines, spawned sparks,
  lights). Readable but vector-thin (1-2 px lines), the arc is a polyline, no shield
  surface; parry has no hit-stop flash on the attacker.

#### Staves (all share `spellcast.lua` charge/cast, `staffswing.lua` secondary swing)
- Vanilla `generatedstaff.animation`: handle/crown/stone parts + `chargeEffect` glow (13
  frames, stretched to the charge time). Wind and tentacle staves have custom generated
  stones/glows (`items/active/reweapons/test/staff/art/{stone,glow}_{wind,tentacle}.png`):
  flat discs with a 4-point sparkle at full.
- Cast stance: snap (no blend) to -5/-80 (staff thrust along the aim, 0.18 s), recover
  -45/-30. Cast burst `castburst` emitter (vanilla `iceswoosh1-3` etc.).
- **re_test_icestaff - Icicle Wave (exact current implementation)**: on release
  `spellcast.lua:run` fires ONE projectile `re_iciclewave`
  (`projectiles/re/staff/iciclewave/re_iciclewave.projectile`) from the orb along the aim.
  It is a free-flying sprite: speed 30, timeToLive 0.5 s (15 blocks), `physics default`,
  dies on terrain, pierces all enemies once (`pierceCount -1`), `rayCheckToSource`. Behaviour
  `grow` scales sprite+hitbox 0.4 -> 1.3 linearly over its life. The sprite
  (`iciclewave.png`, 3 frames of 28x48 from `generate_sprites.py:iciclewave`) is a vertical
  "D"-shaped column of 7 small horizontal icicles all pointing forward (+x) with faint haze
  lines behind: at scale 0.4 it is 1.4 x 2.4 blocks, at 1.3 about 4.5 x 7.8 blocks. Periodic
  particles: white `ember` specks every 0.03 s and vanilla `iceshard` chips every 0.08 s
  falling behind; on reap 7 ice shards + `ice_break` sound. It flies in the air at any
  angle (aimed up it goes up), ignores the ground, plants nothing, leaves nothing behind.
  **This is the misunderstanding**: the intended spell is ONE ground wave that travels
  forward along the terrain, growing as it goes, and *plants icicles* (spikes erupting from
  the ground, lingering briefly then shattering) along its path, like the stormhammer's
  pillar wave but ice and continuous. Visually it currently reads as "a stack of blue
  plus-signs flying horizontally" (see contact sheet: icicles are 2-4 px tall diamonds).
- Ice staff secondary "Ice Field" (`icefield.lua` -> `re_icefield`): 112x112 translucent
  blue disc (radius 7 blocks) with 12 frost spokes, 2 rims and sparkles, 4 loop + 4 fade
  frames, drawn at `Projectile-10`, grows 0.06 -> 1 in 0.45 s; ember motes; status
  `re_icefield` = `fade=9fdcff=0.18` tint. A floating **circle in mid-air** (it is a disc,
  not a ground sheet): it overlaps the terrain and sky equally, does not hug floors, no
  frost on tiles, no ice crust; flat alpha-40 fill is nearly invisible on bright biomes.
- **re_test_firestaff** - "Flare Bomb": vanilla `fireorb.png` decelerating (55 -> 0 in
  0.9 s), `flamepuff` animated particles + embers, explodes into `re_flareexplosion` =
  vanilla `regularexplosion2/fireexplosion.png` scaled 0.85 + `grenadeblast_fire1`.
  Recognisably vanilla; orb is small for a charged spell; no heat-shimmer/ scorch.
  Secondary "Ember Ring" (`re_emberring`): 96x96 generated ring (5 frames: 2 hot, 3 fading;
  `emberring.png`), orange/yellow 4-6 px band with spiky outer edge, grows 0.15 -> 1 in
  0.22 s, flamepuff particles; the inside is an alpha-tinted brownish disc. Looks like a
  rubber ring / cog, not a fire burst; no flames rising, no lingering embers on the ground.
  Burn DOT on targets has no visual (default kind ticks).
- **re_test_windstaff** - "Hurricane": 44x44 generated swirl (`hurricane.png`, 6 loop + 6
  fade frames, 3 pale-mint arms on a translucent disc), `dust2` particles. Too small (5.5
  blocks), pale mint on light skies is invisible, no debris pulled in, no visible suction.
  Secondary "Updraft" (`re_updraft`): 128x56 column sprite (base at frame centre) (`updraft.png`, 6 frames) of grey
  horizontal streak lines in a trapezoid, fired straight up; caster launch has no trail.
  Streaks look like a scanline glitch, the column is grey-on-grey.
- **re_test_tentaclestaff** - "Tendril Shot": 5 x `re_tendril` (96x11 purple wavy tentacle
  trailing behind the head, 2 wind-up + 4 loop frames, `tentacleshard` goo). Thin (3-5 px),
  fine. Secondary "Tentacle Unleash": `re_tentacle` (112x28, 4 erupt + 8 sway + 4 retract
  frames, fired straight up from the ground point; `dust2` + tentacleshard) + invisible
  `re_tentaclestab`. Tentacle is 2-3 blocks thick, no ground crack/portal at the base, no
  telegraph before the stab; suckers are 1 px pink dots.

#### Guns (`re_testgun.animation`: vanilla gun parts + generated extras)
- All four test guns use vanilla gun part sprites, vanilla `muzzleflash.png`, plus emitters
  `muzzleFlash` (3 sparks), `muzzleSmoke`, `casing` (`abilities/gun/art/casing.png` 3x2 /
  `shell.png` 4x2), `blast`/`blastSmoke` (Blast Jump), `overclock`/`heat`/`vent`,
  `recall`. Light `muzzleFlash`.
- Projectiles (`projectiles/re/gun/*`, `generate_gun_projectiles.py`): 1-frame tracers
  14-26 x 3 px: pistol `gunbullet` (pale yellow), rifle `gunrifleround` (orange line),
  `gunrifleroundhot` (overclock, orange-red), sniper `gunsniperround` (26 px blue), shotgun
  `gunpellet` (7 px), `gunricochet`, `gunmarkdart` (13x5 dart). Most have `lightColor
  [0,0,0]` (no light). No impact sparks of our own (vanilla kind puffs only), no wall
  impact decal, no bullet trail persistence; sniper round is as thin as a pistol round.
- Pistol secondary "Ricochet Mark": dart + `re_ricochetmark` status (pulsing gold 1 px
  border) + `ricochetmark.draw.lua` (17x17 bracket reticle `markreticle.png`, 3x3
  `markpip.png` charge pips, gold light). Ricochet hop has no arc line.
- Rifle secondary "Overclock": `overclock.draw.lua` heat bar (poly rect above gauges,
  orange/blue), `reDirectives` tint on the gun, heat/vent particles, hot tracer.
- Shotgun secondary "Blast Jump": `blast` + `blastSmoke` emitters (vanilla smoke), no cone
  shape shown, no launch trail.
- Sniper secondary "Magnetic Recall": `magrecall.draw.lua` ring of tiny square motes
  expanding; pickups fly home. Motes are 2x2 px squares.

### 2.2 HUD (`assets/re/items/active/reweapons/reweaponanimation.lua`, art `hud/*.png` from `hud/generate_hud.py`, layout/colours `assets/re/re/combat.config:hud`)
- **Charge bar** (all clients): 40x8 px frame (`chargeframe.png`) + 36x4 poly fill +
  `chargegloss.png`, 3.25 blocks *below* the holder's centre (i.e. at/under the feet).
  Partial = orange -> gold, full = white pop then breathing pulse + `chargeglow.png` (52x18
  soft glow); release = scale-up fade; interrupt = red tint + horizontal shake; cancel =
  drop and fade. Readable, but: sits on the floor where tiles/grass/liquids hide it, gold
  bar on yellow sand/desert vanishes, no tie to the weapon (no glow on the weapon itself
  that mirrors progress), quantised to 1 px steps of 36 px.
- **Energy gauge** (local only): 32x6 `energyframe.png`, 28x2 fill (cyan; ready = brighter
  cyan; gain trail white; spend trail red), cost notch, `ready_on/off.png` 7x7 diamond to
  the left, 4.375 blocks below centre. Fades when idle. 2 px tall fill is very thin.
- **Ammo** (local only): <= 16 rounds: `ammopip.png` 4x7 gold pips with pop-on-refill and
  red blink when empty; <= 60: 2 px ticks in 2-3 rows; > 60: bar. 5.25 blocks below centre:
  three stacked HUD rows under the feet, often inside the ground layer.
- Trait HUD add-ons: `re_overcharge.draw.lua` (hot second fill + end caps on the charge
  bar), `re_charge_store.draw.lua` (dimmed ghost bar of stored charge),
  `overclock.draw.lua` heat bar.

### 2.3 Traits (`assets/re/re/traits/`)
Visual traits:
- `chain.draw.lua`: lightning arcs as 2 line drawables (4 px glow, 1.5 px core) between
  targets + lights; straight-ish jagged polylines, no impact on the chained target.
- `light.draw.lua`: a light on the holder while attacking (no drawable).
- `re_auto_aim.draw.lua`: 4 corner brackets (poly rects) on the chosen enemy.
- `re_flying_weapon.draw.lua`: draws the weapon sprite where it flies (bob, kick, lights).
- `re_ref_wisp.draw.lua`: reuses `refbolt.png` as an orbiting wisp + light.
- `re_overcharge.draw.lua`, `re_charge_store.draw.lua`: charge-bar overlays (2.2).
- `re_blast_hit` -> `re_traitblast` (`projectiles/re/traitblast/traitblast.png`, 5 frames of
  44x44, `generate_blast.py`): orange disc -> ring -> dashed ring, thick black outline;
  reads as a UI selection ring, not an explosion.
- Status effects created by traits (`assets/re/stats/effects/re/traits/`):
  `re_trait_freeze` (`fade=7fd8ff=0.6` + 1 px border + vanilla `icetrail` + ember;
  no ice block/encasement), `re_trait_mark` (gold fade + 2 px border + vanilla `sparkle4`),
  `re_trait_fear` (`fade=8a5cff=0.3` purple tint + "sweat" ember drops; no fear icon/
  exclamation), `re_trait_shield` (cyan 2 px border scaled by pool + sparkles + light; no
  bubble, no break shatter beyond a flicker).
- No visual at all (pure numbers; candidates for small cues): `dot` (no burn/poison look),
  `slow` (only `re_slow` faint blue fade), `vulnerability` (stacks invisible), `knockback`,
  `leech_life` / `kill_heal` (no heal numbers/particles beyond vanilla), `hit_shield` /
  `kill_shield` grant moment, `energy_*` / `hurt_energy` / `calm_energy` / `still_energy`
  (energy gain has only the HUD trail), `max_hp_strike`, `full_hp_damage`,
  `low_hp_damage`, `re_close_range` / `re_long_range` (no "bonus hit" cue), `re_echo_shot`
  (echo looks identical to the original), `re_seeker` / `re_homing_*` (no redirect flash),
  `re_ricochet` (no wall bounce spark), `re_pierce`, `re_triple_shot`, `size`,
  `attack_speed`, `re_charge_focus` / `re_charge_guard` (charge that cannot be
  interrupted looks identical), `re_quick_release` (partial release looks like a full one).
- Trait icons (`icons/`, `icons_projectile/`, `icons_legendary/`, generators
  `generate_icons.py`), trait cards (`items/re/traits/generate_cards.py`), tooltip and
  trait bench art (`interface/re/...`) are UI, out of scope for combat VFX but share the
  palette.

### 2.4 Legendaries (`legend_*.retrait` + `.draw.lua`, shared art `re/traits/legend_fx/{glow,ring,spark,mote}.png` from `generate_fx.py`)
- **Orbiting Blades** (melee): up to 5 copies of the weapon sprite + `glow.png` orbit the
  holder; launched blades are `re_legendblade` (weapon sprite blended onto a 128x128 white
  `blank.png` canvas via `?blendmult`) -> `re_legendbladeswing` with `bladeswoosh.png`
  (6 frames 64x64 brown/grey crescent). Swoosh colour is a muddy brown-grey unrelated to
  the weapon or element; glow is a generic grey radial blob.
- **Gunslinger's Halo** (gun): 5 copies of the gun sprite in a ring above the head with
  `ring.png` and vanilla muzzle flashes per copy; gold light.
- **Living Staff** (staff): the staff sprite flies on its own, `glow.png` halo, `ring.png`
  charge rings converging on the target, `spark`/`mote` sparkles, focus ring.
- legend_fx art is 4 tiny generic sprites (32 px glow with 7 quantised alpha steps, 1.6 px
  ring, 5x5 spark, 3x3 mote) reused by all three: no per-legend identity, the radial
  gradient bands are visible.

### 2.5 Status effects created by the overhaul (`assets/re/stats/effects/re/`)
- `re_slow`: tint `fade=7fd4ff` up to 0.25 by stacks; nothing else.
- `re_icefield`: tint `fade=9fdcff=0.18`.
- `re_lightningfield`: cloud + sparks + status icon (`re_lightningfield_icon.png`).
- `re_ricochetmark`: pulsing gold 1 px border.
- trait effects (2.3).

### 2.6 Ammo pickups (`assets/re/projectiles/re/ammopickup/`, behaviour `projectiles/re/reammopickup.lua`)
- `ammopickup.png` (12 frames of 12x12 from `generate_ammopickup.py`): 2 pop frames (dot
  -> white flash), 6 loop frames of a single gold cartridge with a pulsing highlight, 4
  fade frames; ember particles; warm light. Behaviour: pop arc, rest, magnet flight,
  "flash and die" on pickup. A single small brass bullet (8 px tall) lying on the ground is
  hard to see in grass and identical regardless of amount (merged pickups only "grow a
  little"); no collection streak to the gun, no "+N" readout.

## 3. Sandbox (`assets/sandbox`, doc `doc/sandbox.md`)

How a dev previews a weapon's VFX today: title screen -> "debug" -> a scenario.
- **Arsenal & Movement Lab** (`debugscenarios/arsenal/*`, instance `sandbox_arsenal`): you
  start with `re_ref_sword/staff/gun`, there are weapon racks, range dummies at 3/10/20/30
  tiles (`monsters/sandbox/dummy/*`, `objects/sandbox/arsenal/dummystand/*` with a
  DPS/last/peak board), an attacking turret dummy (`objects/sandbox/arsenal/turret/*`,
  settable cadence/telegraph/damage) and panes on F5-F9 (`debugscenarios/arsenal/ui/`):
  weapon console (refill, infinite energy/ammo, god mode, level +/-, reset), trait editor,
  card dispenser, range readouts, movement tuning/HUD, teleport. Persistent player effect
  `stats/effects/sandbox/arsenallab/*`.
- **Combat Testing** (`debugscenarios/combat/*`, instance `sandbox_combat`): admin player,
  armory room, isolated arena; a browser pane (`debugscenarios/combat/ui/browser.*`) spawns
  any item or monster with level/seed/element/alt ability/colors/parts/raw JSON; the
  `enemymachine` object can clear/kill/freeze (refreshed `paralysis`) the arena. Admins take
  no damage, so player hurt effects cannot be previewed there.
- `debugscenarios/worldgen/*` (the only user of `setFullBright`), `debugscenarios/hello/*`
  (template), `debugscenarios/lib/freecam.lua` (WASD/zoom free camera, spectator only).
- Scenario API: warp/restart/exit, `setCameraOverride`, `setSpectator`, `setHudVisible`,
  `setFullBright`, `serverCall`, `setData/getData`.

**Missing for VFX iteration** (none exists in the sandbox or the scenario API):
1. Time control: slow motion / time scale, pause, single-frame step, "hold this frame".
2. Effect spawner: spawn a projectile / particle / explosion / animation / status effect by
   name at the cursor, once or looping.
3. Status applier for targets and the player (burning, frozen, electrified, poisoned,
   bleeding, marked, shielded, feared...). Only arena-wide paralysis exists.
4. Damage-number and hit preview: trigger a hit of a chosen damage kind / element / crit /
   block / heal on demand.
5. Backdrop and lighting presets in Arsenal/Combat: bright sky, night, dark cave, liquid,
   flat grey, checkerboard; day/night switch; fullbright toggle. All arenas are grey tile.
6. Pose station: hold-charge-to-X% macro, hang-in-air test (to look at air charge poses),
   left-facing mirror, "repeat last attack" loop.
7. Overlays: 8 px tile grid, hitbox/damage-poly overlay vs. sprite, zoom presets / 1x
   pixel ratio.
8. Capture: no recorder / GIF / frame sequence; `testing/sbtest shot` is the only capture.

## 4. Client screenshot scenarios and the latest PNGs

Scenarios (`testing/assets/sbtest/scenarios/client/`; conventions `testing/docs/client.md`,
1280x720, forest `arena` world with flat dirt, tick-exact timing):
- `combat/re_weapons.lua` - ref sword (idle gauges, basic mid-swing, charge half/full,
  charged swing), ref staff (charged, cast mid), ref gun (mid shot, ammo + pickups).
- `combat/re_melee_weapons.lua` - crescent (idle, spin slash front/back, sword energy),
  gale (plunge leap/dive/impact, spin jump ground/air), spear (flurry, counter
  window/hold/parry), hammer (thunder slam + wave, sky slash, field clouds, lightning
  strike, field after).
- `combat/re_staves.lua` - ice (idle, charge half/full, icicle wave cast/mid/end, ice field
  spreading/settled/fading, wave inside field), fire (charge, flare bomb fast/slowing/
  explosion/late, ember ring start/full/fading), wind (charge, hurricane thrown/grinding/
  fading, updraft launch/rising, `updraft_air_charge`), tentacle (charge, tendril fan/hit,
  tentacle erupting/stab/thrashing/retracting).
- `combat/re_guns.lua` - pistol (gauges, shot, pickups on ground / mid-magnet / after,
  ricochet mark), rifle (auto fire, ammo rows, overclock prime/fire, vent), shotgun (shot,
  blast jump start/air/forward), sniper (shot, recall ring).
- `combat/proj_charge_traits.lua` - flying weapon, overcharge bar half/max + release burst,
  homing + blast (5 shots), auto-aim reticle, stored-charge ghost/resumed bar.
- `combat/traits/legend_blades.lua`, `legend_halo.lua`, `legend_living_staff.lua` - the
  three legendaries through their states.
- `combat/traits/universal_visuals.lua` - chain arcs, mark + freeze tint, shield outline,
  attack light, fear.
- `combat/melee_monster.lua` (vanilla broadsword), `combat/re_traitbench.lua` (UI),
  `combat/sandbox_arsenal.lua` (sandbox stations), `projectile/visual.lua` (generic
  projectile, last shot 2026-10-24), `movement/clean_feel.lua` (run / jump apex pose ref).

Coverage gaps: no wisp trait shot (`re_ref_wisp`), no death/kill effect shot, no burning /
poison / bleed / electrified status on targets, no player hurt / low-health shot, no
left-facing charge pose, no ground-level air-charge pose for melee, no dark/cave/bright
backdrop variants.

Runs used (newest PNG per scenario; 149 run dirs exist): `testing/out/20261206-211743-client`
(re_melee_weapons, proj_charge_traits), `20261206-193345-client` (sandbox_arsenal),
`20261206-192655-client` (re_guns), `20261206-192112-client` (re_weapons, re_staves,
traits/*, universal_visuals, melee_monster, traitbench, clean_feel). 52 PNGs were opened.
Below `R1 = testing/out/20261206-192112-client/client`, `R2 =
testing/out/20261206-211743-client/client`, `R3 = testing/out/20261206-192655-client/client`.

Common to every shot: forest backdrop, player ~48 px tall at screen centre; the weapon HUD
(charge bar, energy gauge, ammo) sits under the feet *on the dirt*, the empty/low energy
gauge (dark slate) is unreadable on brown ground; the bottom item label always says
"Broken Broadsword - 1" (stale), and the pickup label ("Pixels - 5") overlaps it.

### Pose
- `R2/client__combat__re_melee_weapons/shots/gale_spinjump_air.png` - airborne, knees
  tucked, facing right, both hands at chest with the blade pointing straight BACK (left),
  horizontal at head height. No spin VFX in frame. Reads as a flex / cross-body pose.
- `R1/client__combat__re_staves/shots/updraft_air_charge.png` - the user's complaint
  exactly: air-frozen in the jump body frame (one knee up, one leg trailing), staff held
  vertical directly in front of the face, the orb over the head, arm raised; no hover /
  levitation effect explains why the player hangs there.
- `R1/client__combat__re_weapons/shots/staff_charged.png`, `R1/.../re_staves/shots/
  icestaff_charge_full.png` - ground staff charge: staff vertical through the face; at full
  the ~70 px ice glow disc sits on the head and hides it completely.
- `R1/client__combat__re_weapons/shots/charge_bar_full.png` - sword overhead, blade passes
  through hair/face; nothing on the weapon signals "full".
- `R3/client__combat__re_guns/shots/rifle_vent.png` (rifle points into the ground behind the
  player), `sniper_mid_shot.png` (rifle covers face), `shotgun_blast_jump_air.png` (stiff
  straight legs, gun straight down).
- `R2/.../gale_plunge_impact.png` - crouch with blade in the ground is fine, but the plunge
  dive (`gale_plunge_dive.png`) has no streak; `gale_plunge_leap.png` missed the leap.

### Scale / readability
- Icicle wave: `R1/.../re_staves/shots/iciclewave_cast.png` (starburst at the tip),
  `iciclewave_mid.png` (3 short cyan streaks on the target, no icicles in the ground, no
  wave front), `iciclewave_end.png` (scattered specks). See 2.1 for why.
- `R2/.../crescent_swordenergy.png` - Sword Energy is a ~4x20 px sliver far away.
- `R1/.../re_weapons/shots/gun_mid_shot.png` - muzzle flash is a dot, tracer barely visible;
  `R3/.../sniper_recall_ring.png` - recall ring is ~30 single pixels.
- `R1/.../re_staves/shots/hurricane_grinding.png` - "hurricane" is one thin pale arc.
- `R1/.../re_staves/shots/icefield_settled.png` - a 10-tile translucent dome with cracks:
  reads as a shield bubble, not frost on the ground.
- `R1/.../re_staves/shots/tentacle_thrashing.png` - flat purple tentacle 1 tile beside the
  target, no ground break.
- `R2/.../crescent_spinslash_front.png` - spin swoosh only ~1 tile at the tip;
  `crescent_spinslash_back.png` shows no arc at all.
- `R2/.../spear_flurry.png` - one thrust visible, no afterimages: "flurry" does not read.

### Colour / lighting
- **Light flooding**: `R1/.../re_weapons/shots/staff_cast_mid.png` (verified: trees, sky
  and player turn blue, player skin grey), `R2/client__combat__proj_charge_traits/shots/
  overcharge_release_burst.png`, `R1/.../re_staves/shots/tendrilshot_fan.png` (scene goes
  purple), `R2/.../hammer_lightning_strike.png` (cyan). Point lights on casts/projectiles
  are far too strong/large and recolour the whole screen.
- Sword swoosh is pale cyan (vanilla) for a physical steel sword; charged swing
  (`R1/.../re_weapons/shots/sword_charged_mid_swing.png`) is identical to the basic one.
- Damage numbers: dark red / lavender on brown dirt and green trees, often drawn on the
  player's face (`R2/.../hammer_thunderslam_wave.png` "30", `R1/client__combat__traits__
  legend_living_staff/shots/staff_charge_nearly_full.png` "17", `crescent_swordenergy.png`
  "14").
- Target tints conflict: frozen target pink/yellow (`iciclewave_in_icefield.png`), mark vs.
  freeze indistinguishable (`R1/client__combat__traits__universal_visuals/shots/
  mark_glow_freeze_tint.png`), shield = blocky cyan rectangle over the player
  (`shield_outline.png`), fear = purple tint only, target not visibly fleeing
  (`fear_running_away.png`).
- Ammo pickups (`R3/.../pickups_on_ground.png`) look like the monster's yellow eyes;
  `pickup_mid_magnet.png` shows no trail.
- Flat explosions: flare bomb = flat orange disc in the air (`flarebomb_explosion.png`),
  blast jump = green "bush" puff (`shotgun_blast_jump_air.png`).

### Legendaries
- `R1/client__combat__traits__legend_blades/shots/blades_full_ring.png` - 5 full-size
  broadswords fanned upright around the player at ground level (like swords stuck in the
  ground), no glow, hide the player; `blade_circular_swing_mid.png` swing arc clips into
  the dirt.
- `R1/client__combat__traits__legend_halo/shots/halo_five_muzzle_flashes.png` - 5 revolvers
  piled diagonally above the head, no ring/halo glow.
- `R1/client__combat__traits__legend_living_staff/shots/staff_hovering_idle.png` - a plain
  staff hanging beside the head, nothing "alive" about it.

### HUD / timing glitches
- Fading charge bar after release shows garbled grey/white noise
  (`R2/.../gale_plunge_dive.png`, `R1/.../re_staves/shots/iciclewave_mid.png`): likely the
  release scale-up (`drawCharge`, 1.25x of a pixel-snapped sprite + poly fill) breaking the
  pixel grid while `?multiply` alpha fades it (not verified in code).
- Overclock heat bar floats above the head while the other gauges are under the feet
  (`R3/.../rifle_vent.png`): HUD split in two places.
- `R2/client__combat__proj_charge_traits/shots/overcharge_bar_max.png` - overcharge = a flat
  pink bar, no pulse in the frame, nothing on the weapon.
- Missed captures: plunge leap, spin slash back, chain arcs (`chain_arcs_1.png`), gun shots
  after the target already died (`R1/.../re_weapons/shots/gun_ammo_gauge_and_pickups.png`).

## 5. Top 30 visual problems (ranked by player impact)

1. **Air charge pose** ("flexing in midair"): same arms-up `charge` stance as on the ground,
   body frozen in the jump/fall frame by `freezeInAir`, no hover effect explaining the hang
   (`reweapon.lua:701,1315`; `updraft_air_charge.png`, `gale_spinjump_air.png`). Needs
   dedicated `airCharge`/`airCharged` stances, a hover/levitation effect and a body pose.
2. **Icicle Wave is the wrong spell**: one small flying sprite of horizontal icicles instead
   of a ground-hugging wave that grows forward and plants icicles (`re_iciclewave`, 2.1).
3. **Ground charge poses** clip the weapon through the face/head (staves vertical in front
   of the face, swords overhead through the hair) and change only ~10 degrees from charge
   to charged: no anticipation, no "ready" pose.
4. **No full-charge / charging cue on the weapon or body** (melee has none; staves have a
   glow that grows into a 70 px disc covering the head). Charge reads only from the HUD bar
   under the feet.
5. **Charged attacks look like basic attacks** (same vanilla swoosh, same colour, same
   size): no payoff for charging (`sword_charged_mid_swing.png`).
6. **Point lights flood the screen**: casts, projectiles, overcharge and lightning recolour
   the whole scene and turn the player grey (`staff_cast_mid.png`, `tendrilshot_fan.png`).
7. **Elemental hits look physical**: vanilla shows element only on stronghit; all re
   elements (ice staff, storm hammer) hit with the generic blue star + red dust (1.1).
8. **Hit feedback is weak overall**: 70 ms red monster flash, no flash on weak hits, no
   player hit flash, no impact light, no directional sparks, hitstop only on the weapon, no
   camera shake (1.3, 1.9).
9. **Damage numbers unreadable**: translucent dark red/lavender, land on the player's face,
   overlap, crits barely bigger, DOT ticks plain red (1.2, section 4 shots).
10. **Swooshes are vanilla one-frame flashes** in pale cyan for steel blades, with no
    weight difference between shortsword, broadsword and hammer and no trail (1.8, 2.0).
11. **Weapon HUD on the floor**: charge bar / energy / ammo 3.25-5.25 blocks below centre,
    sitting in the dirt, energy gauge dark on dark; overclock bar above the head splits the
    HUD; garbled pixels while the bar fades after release.
12. **Legendary Orbiting Blades**: five full-size swords fanned at ground level hiding the
    player; swing arc clips into the ground; muddy brown swoosh (`blades_full_ring.png`).
13. **Gunslinger's Halo** is a diagonal pile of revolvers, not a halo.
14. **Status effects are tint + 1 px specks**: burning, frozen, poisoned, electrified,
    slow, marked, feared all read as "slightly coloured"; stacking tints mix into mud;
    stun = electrified; no bleed exists (1.5, 2.3, 2.5).
15. **Freeze has no frozen look** (re_trait_freeze tint + vanilla sparkles; target often
    shows pink/yellow hit tint instead).
16. **Death effects**: one 0.35 s red puff for everything, no elemental deaths (1.4).
17. **Gun tracers / muzzle flash nearly invisible**: 3 px tall tracers, most without light,
    muzzle flash a dot, no entity-impact spark, sniper round as thin as a pistol round.
18. **Sword Energy crescent** is a 2-3 px blue sliver, wrong colour for a physical sword.
19. **Hurricane** reads as one thin pale arc, too small and low contrast.
20. **Ice Field** floats as a mid-air translucent dome/bubble instead of frost on the ground.
21. **Flare Bomb / blast effects** are flat vanilla discs; blast jump smoke looks like a
    green bush; trait blast is a UI selection ring.
22. **Thunder Slam pillars and Lightning Field cloud**: picket-fence vanilla pillars, dull
    grey cloud with dithered flash (looks like a bug), thin bolt.
23. **Plunge**: no leap/dive streak, impact is a grey low-contrast puff.
24. **Spin Slash / Spin Jump / Flurry** have no radial arc, afterimages or multi-stab read
    (spin back half invisible, flurry shows one stab).
25. **Ember Ring** looks like a cog/rubber ring and hides the player; burn DOT invisible.
26. **Updraft / Tentacle**: grey scanline streaks; tentacle with no ground emergence or
    telegraph, often beside the target.
27. **Counter / shield / block**: thin vector lines, "BLOCK" text tiny, perfect block nearly
    invisible, trait shield = cyan rectangle over the player.
28. **Ammo pickups** read as monster eyes; no magnet trail, no "+N", no collect flash
    visible in shots.
29. **legend_fx / trait visuals are generic and tiny** (32 px glow with visible bands,
    3x3 motes, 1 px rings); many traits (dot, slow stacks, vulnerability, echo, seeker,
    ricochet, leech/kill heal, energy gain, charge focus/guard, quick release) have no cue.
30. **Healing / low health / energy**: healing particles are red crosses (look like damage),
    no heal numbers, no low-health cue, energy depletion is 20 sub-pixel embers.

## 6. Remake checklist (every effect content agents must (re)make)

Legend: [new] = does not exist yet, [redo] = exists but must be replaced.
Paths are where the current asset/config lives.

### 6.1 Hit effects (global)
- [ ] [redo] Physical hit spark (melee + projectile variants; directional, light, FB):
      `vanilla:/animations/{defaulthitspark,largehitspark}`
- [ ] [new] Per-element normal-hit sparks: fire, ice, electric, poison (shown on every hit,
      not only stronghit)
- [ ] [redo] Strong hit / crit spark per element (`flamepuff`, `icecloudpuff`, `poisondust`,
      `lightningsparks`)
- [ ] [redo] Material debris: organic (blood), robotic (sparks), stone (chips), wooden
      (splinters), [new] metal
- [ ] [new] Kill hit accent (distinct from normal hit)
- [ ] [redo] Damage numbers: normal/strong/weak x {default, fire, ice, poison, electric}
      (+ FU element keys) `vanilla:/particles/damagenumbers/*`; [new] heal number, DOT tick
      style, kill/crit style; BLOCK/BLOCKED/guard broken text
- [ ] [redo] Monster/NPC hit flash (incl. weak hits) and [new] player hit flash
- [ ] [redo] Player invulnerability blink
- [ ] [new] Knockback trail / skid dust
- [ ] [new] Stun read (stars/dizzy) distinct from electrified (`vanilla:/animations/stunned` unused)
- [ ] [redo] Monster death (generic) `monstersplosion` + fizz + ember; [new] elemental deaths
      (burn, shatter, electrocute, dissolve)
- [ ] [redo] Player death beam-out
- [ ] [redo] Explosions: regular + fire/ice/electric/poison (`regularexplosion2`,
      `elementalexplosions`), small/vsmall, bullet impact on entities and tiles,
      `elementimpact/*`
- [ ] [new] Screen-level hooks used by content: impact flash, shake presets, hitstop
      presets (engine side per DESIGN.md; content picks per attack)

### 6.2 Status effects (target-side looks; one coherent visual language + stacking rule)
- [ ] [redo] burning, electrified, frostslow/frozen, weakpoison/poisoned, wet, tar/slime/
      mud/glue slows, staffslow (invisible now), paralysis, techstun
- [ ] [new] bleeding (FU has one; vanilla none)
- [ ] [redo] stun (unique read)
- [ ] [redo] shields: staticshield, bubbleshield, re_trait_shield (+ grant and break)
- [ ] [redo] healing: heal, regeneration*, healingwater; energyregen, shieldregen
- [ ] [new] invulnerable, vulnerability, elite marker (currently none)
- [ ] [redo] re_slow (stack levels), re_icefield (standing in field), re_ricochetmark,
      re_trait_freeze (real frozen look), re_trait_mark, re_trait_fear (fleeing read),
      re_lightningfield (holder buff), DOT trait (burn/poison over time)
- [ ] [new] vulnerability stacks (trait), slow stacks readout

### 6.3 Melee
- [ ] [redo] Swooshes per class with weight and trail: broadsword (3 combo steps),
      shortsword (3 steps, distinct 3rd), hammer (2 smashes), spear thrusts, physical +
      element tints
- [ ] [new] Charge build-up and full-charge flash for melee (blade glow, converging
      particles), ground AND air variants
- [ ] [redo] Charge / charged stances for crescentblade, galeblade, stormhammer, wardspear,
      ref sword; [new] `airCharge`/`airCharged` stances for every weapon (core needs the
      stance hook) + air hover effect
- [ ] [redo] Spin Slash (radial arc, both halves), Spin Jump (upward spin + launch gust)
- [ ] [redo] Sword Energy crescent (physical colour, bigger, wall-pass flash)
- [ ] [redo] Plunge leap/dive streak + impact shock ring (`re_plungeimpact`)
- [ ] [redo] Thunder Slam: slam impact, ground wave (`re_meleeshockwave`, now vanilla
      `electricshockwave.png`)
- [ ] [redo] Lightning Field: cloud (`clouds.png`), sky-slash, strike bolt
      (`re_lightningstrike`), impact scorch/flash
- [ ] [redo] Flurry multi-stab afterimages
- [ ] [redo] Counter: guard arc, window ring, block pulse, parry burst (`counter.draw.lua`)
- [ ] [redo] Dash Slash (ref) afterimage/dust; Heavy Slash (ref)

### 6.4 Staff
- [ ] [redo] Staff charge: orb glow per element (not covering the head), charge particles,
      full-charge flash; ground + air poses; cast snap + cast burst
- [ ] [redo] Icicle Wave as ONE ground wave growing forward and planting icicles (new
      projectile type/behaviour, icicle sprites erupt -> linger -> shatter)
- [ ] [redo] Ice Field as frost spreading on the ground (+ ice crust on tiles), not a disc
- [ ] [redo] Flare Bomb orb + trail + explosion (`re_flarebomb`, `re_flareexplosion`)
- [ ] [redo] Ember Ring burst + lingering embers (`re_emberring`)
- [ ] [redo] Hurricane vortex with debris/suction (`re_hurricane`)
- [ ] [redo] Updraft column + caster launch trail (`re_updraft`)
- [ ] [redo] Tendril Shot (`re_tendril`) (keep, polish), Tentacle Unleash eruption,
      telegraph, ground break, retract (`re_tentacle`, `re_tentaclestab`)
- [ ] [redo] Ref staff bolt / Nova (`re_refbolt`)

### 6.5 Gun
- [ ] [redo] Muzzle flash per gun class, muzzle smoke, casings/shells
- [ ] [redo] Tracers: pistol, rifle, overclocked rifle, sniper (heavier), pellets,
      ricochet, mark dart (`projectiles/re/gun/*`) + lights
- [ ] [new] Bullet impact on entities and on tiles; ricochet hop arc
- [ ] [redo] Ricochet Mark reticle/pips/outline
- [ ] [redo] Overclock heat/vent (gun tint, particles, heat bar placement)
- [ ] [redo] Blast Jump cone + launch trail (`blast`, `blastSmoke`)
- [ ] [redo] Magnetic Recall pulse (`magrecall.draw.lua`)
- [ ] [redo] Ref gun bullet / Overdrive

### 6.6 Traits
- [ ] [redo] chain arcs, blast burst (`re_traitblast`), light, auto-aim reticle, flying
      weapon (trail/glow), wisp (`re_ref_wisp`, reuses refbolt), overcharge on bar and
      weapon, stored charge ghost bar
- [ ] [new] cues for: dot, slow, vulnerability, knockback, leech_life / kill_heal (heal
      motes), hit_shield / kill_shield grant, energy gain traits, max_hp_strike /
      full_hp / low_hp damage, close/long range bonus, echo shot (ghost tint), seeker /
      homing redirect flash, ricochet wall spark, pierce, triple shot, size, charge focus /
      guard (uninterruptible aura), quick release (partial-charge release look)
- [ ] [redo] trait status looks (freeze, mark, fear, shield) - see 6.2

### 6.7 Legendaries
- [ ] [redo] Orbiting Blades: orbit ring (small spectral blades, not full-size swords),
      formation effect, launch, flight, circular swing (`bladeswoosh.png`, `blank.png`
      canvas hack), per-element tint
- [ ] [redo] Gunslinger's Halo: real halo arrangement + ring glow + synchronized flashes
- [ ] [redo] Living Staff: aura/trail while flying, charge rings, cast, focus marker
- [ ] [redo] Shared legend_fx kit (`re/traits/legend_fx/*`: glow, ring, spark, mote) ->
      proper per-legend identity

### 6.8 HUD / charge
- [ ] [redo] Charge bar (placement, contrast on any ground, element colour, full pop,
      release/interrupt/cancel, fix fade glitch) `hud/chargeframe|chargegloss|chargeglow`
- [ ] [redo] Energy gauge + cost notch + ready diamond (`energyframe`, `ready_on/off`)
- [ ] [redo] Ammo pips / ticks / bar (`ammopip*`) and the empty blink
- [ ] [redo] Overcharge, stored charge, overclock heat bar (unify placement)
- [ ] [new] Weapon-side charge glow mirroring the bar (so charge reads without the HUD)
- [ ] [new] Low health cue; [redo] out-of-energy burst

### 6.9 Pickups
- [ ] [redo] Ammo pickup: pop, rest (readable vs. grass and gold eyes), magnet trail,
      collect flash, amount/merge read (`ammopickup.png`, `reammopickup.lua`)
- [ ] [new] "+N rounds" readout / pip flash link from pickup to HUD

### 6.10 Environment interactions
- [ ] [new] Ground impact dust/cracks for slams, plunge, landing after air charge
- [ ] [new] Wall/tile hit sparks for melee (currently none) and per-material bullet
      impacts on entities
- [ ] [new] Liquid interactions: splash for projectiles/waves entering water, steam for fire
      on water, freezing water for ice wave/field
- [ ] [new] Ice Field / Icicle Wave frost on tiles, fire scorch on ground, lightning scorch
- [ ] [new] Sword Energy / wall-piercing projectile wall-pass flash
- [ ] [new] Light discipline: small, short, coloured lights instead of screen-flooding
      point lights (affects every projectile/cast `lightColor` and animation light)
- [ ] [new] Sandbox VFX tools (section 3 list): time scale/frame step, effect spawner,
      status applier, hit/number preview, backdrop presets, pose station, grid/hitbox
      overlay
- [ ] [new] Screenshot coverage: wisp, deaths, status effects on targets, player hurt /
      low health, left-facing and air charge for every weapon, dark/bright backdrops

