# Combat & movement overhaul: foundation contract

This is the contract for the new combat/movement foundation ("re-combat"). The owner's
full spec is in `doc/combat/SPEC.md` (read it). This file fixes names, ownership and the
interfaces between the parts. If you must deviate, do the minimal thing, and list every
deviation in your final report so the orchestrator can reconcile this file.

Scope of the foundation: core systems + a set of test weapons per category + traits +
a debug sandbox. Converting the game's existing weapons is NOT in scope: legacy content
is "in limbo" (still loads, not converted, not balanced, allowed to be unusable).

## 0. Ground rules

- New assets live in a new asset source **`assets/re/`** (`_metadata` name `re_overhaul`,
  priority 500, `requires: ["base"]`, `includes: ["opensb_base"]`). It is loaded by the
  game (`dist/sbinit.config` scans `../assets/`) and by every test profile. Do not put new
  content in `assets/opensb/`. Sandbox-only content goes in `assets/sandbox/`.
- Never override a vanilla file wholesale when a `.patch` or a script hook works
  (Frackin' Universe replaces many vanilla scripts; we must coexist with it).
- Everything new is prefixed `re` / lives under an `re` folder so it is easy to find:
  item names `re_*`, projectiles `re_*`, status effects `re_*`, stats/resources `re*`.
- Vanilla assets unpacked for reading: `/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla/`.
  Lua API docs: `doc/lua/` and `doc/lua/openstarbound/`.
- Engine changes are data-driven and inert unless configured: monsters/NPCs and legacy
  content keep vanilla behaviour unless a config opts in.
- Network: this fork does not need vanilla-protocol compatibility for new features, but
  must not corrupt streams. Gate every new serialized field on
  `ds.streamCompatibilityVersion() >= 22` and bump `CurrentStreamVersion`
  (`source/core/StarDataStream.cpp`) and `OpenProtocolVersion`
  (`source/core/StarNetCompatibility.cpp`) to 22 (one bump, shared by all agents: if it is
  already 22, leave it).
- Visual quality matters: attacks, charge-up, releases, pickups and gauges need clean,
  readable animation and VFX (reuse vanilla sprites/animations/sounds wherever possible;
  new art may be generated with Python+Pillow, keep generator scripts next to the art).
  Responsiveness matters more: no input may feel dropped (buffer inputs, cancel windows).

## 1. Movement (engine: `StarActorMovementController.*`, config: player only)

New optional `ActorMovementParameters` / `ActorJumpProfile` fields (all `Maybe`, default
behaviour identical to vanilla when unset, mergeable through `controlParameters`, JSON
round-trip, network-serialized with the version gate). Target feel: Hollow Knight /
Celeste: instant, precise, no ice-skating, generous input forgiveness.

Required features (exact field names are the movement agent's choice; document them in
`doc/combat/movement.md` and in `doc/lua/actormovementcontroller.md`):
- separate ground accel / decel / turn-around and air accel / decel (snappy start, near
  instant stop, fast reversal; air control slightly lower than ground);
- coyote time (jump shortly after leaving a ledge) and jump buffering (jump pressed
  shortly before landing fires on landing);
- variable jump height by early release (velocity cut), stronger gravity while falling,
  reduced gravity at the apex while jump is held (apex hang), max fall speed;
- corner correction for jumps that clip a ceiling corner by a few pixels (nudge sideways);
- must coexist with techs (dash, double jump: `multiJump`), liquids, zero-g, lounging,
  path movement (monsters/NPCs untouched) and `controlModifiers`.
- Lua: `mcontroller` gets whatever small additions are needed for weapons, at least a
  reliable "air time / left ground since" query and `mcontroller.onGround()` semantics
  unchanged.

Player tuning lives in `assets/re/player.config.patch` (`movementParameters`) and/or
`assets/re/default_actor_movement.config.patch` only for fields that must be global.

## 2. Engine combat hooks (C++)

### 2.1 Damage metadata (`StarDamage.*`, `StarDamageManager.*`, bindings)
- `DamageSource::sourceData` (Json, default null; JSON key `sourceData`), copied into
  `DamageRequest::sourceData` and available to Lua `applyDamageRequest(damageRequest)`.
- `DamageNotification::sourceData` (Json; JSON key `sourceData`). The Lua primary script
  returns notifications as tables, so Lua fills it. `toJson`/from-Json/DataStream for all
  three, version gated.
- `DamageRequest` additionally carries `Vec2F sourcePosition` (position of the causing
  entity / damage area centre when the hit was computed; JSON `sourcePosition`).
- Lua damage sources set by active items / monsters / objects (`activeItem.setDamageSources`,
  `setItemDamageSources`, etc.) accept `sourceData` through the normal `DamageSource(Json)`.

### 2.2 Global status primary hooks (`StarStatusController.*`)
`StatusController` appends the scripts listed in asset **`/re/statushooks.config`**, key
`primaryScriptSources` (array, may be patched by mods), to every status controller's primary script list (after the entity's own primary scripts,
same Lua context, so they can wrap `applyDamageRequest`, `init`, `update`). Missing file or
empty list = vanilla behaviour.

### 2.3 Projectiles (`StarProjectile.*`, `StarProjectileDatabase.*`, bindings)
New config keys / per-instance parameters (parameters override config, as usual):
- `pierceCount` (int): number of entities the projectile passes through before the next
  hit destroys it. Legacy `piercing: true` == infinite (-1). `0` == vanilla non-piercing.
  A projectile never damages the same entity twice unless `damageRepeatTimeout` says so.
- `scale` (float, default 1): scales sprite, damage poly, physics collision poly,
  light and periodic-action offsets consistently.
- `damageSourceData` (Json): becomes `DamageSource::sourceData` of the projectile's
  damage sources. The engine adds nothing to it.
- Speed and lifetime stay the ordinary parameters (`speed`, `timeToLive`).
- Wall bounces: existing `bounces` stays; make sure it works together with pierceCount.
- Lua (`projectile` table): `pierceCount()`, `setPierceCount(n)`, `scale()`, `setScale(f)`,
  `sourceData()`, `setSourceData(json)`, `hitCount()`; script callback
  `hit(entityId, damageRequest)` (second arg new), and new optional callback
  `bounce()` invoked when the projectile bounces off a tile.
- Projectile actions on reap/periodic that spawn child projectiles propagate
  `damageSourceData` to children unless the action config says `"inheritSourceData": false`.

### 2.4 Items (`StarItemDatabase.*`)
Asset `/items/re_limbo.config` (in `assets/re`) drives two data-driven rules:
- `forceTwoHanded`: rules (by item category / itemTags / name patterns) for active items
  that are forced `twoHanded: true` at item-config load: all legacy one-handed weapons.
- `removed`: rules (category `shield`, bows: category `bow`, tag patterns, explicit names)
  for items that no longer exist as obtainable content: the item database refuses to
  create them and yields nothing (or the engine's standard missing-item replacement where
  an item instance must exist), treasure pools / recipes / NPC equipment / vendor lists
  silently skip them, no Error-level log spam at load or in play. Player saves containing
  them must still load.
The limbo agent decides the exact mechanism after reading the engine; it must hold for
vanilla and for Frackin' Universe content without per-item patches.

## 3. Lua weapon framework (`assets/re/items/active/reweapons/`)

Vocabulary: **primary** = everything on left click (basic attack and charged attack);
**secondary** = the energy ability on right click. All re-weapons are two-handed.

### 3.1 Files (core agent owns unless noted)
```
/re/combat.config                    global tuning (energyGainRate 5/s, charge bonus 1.2, ...)
/re/statushooks.config               global status primary hook list (2.2)
/scripts/re/util.lua                 small shared helpers
/scripts/re/damagepipeline.lua       TARGET side: status primary hook (wraps applyDamageRequest)
/scripts/re/hits.lua                 SOURCE side: reads status.inflictedDamageSince, dispatches
/scripts/re/traits.lua               trait registry + trait manager (hook dispatch)
/scripts/re/projectiles.lua          spawn pipeline (3.5)
/items/active/reweapons/reweapon.lua         core weapon script (state machine)
/items/active/reweapons/reweaponanimation.lua client animation script: gauges, charge bar
/items/active/reweapons/abilities/...        primary / charged / secondary ability modules
/items/buildscripts/re_buildweapon.lua       build script: tooltip, trait list, defaults
/items/active/reweapons/test/<category>/...  test weapons (weapon agents)
/re/traits/<id>.retrait (+ optional <id>.lua) one file per trait (trait agents)
/projectiles/re/...                           projectiles
/stats/effects/re/...                         status effects
```
The core agent writes **`doc/combat/framework.md`**: the definitive Lua API (ability module
interface, trait hook list with signatures, sourceData schema, config schema of a weapon
`.activeitem`, how to add a weapon / ability / trait). Phase-2 agents code against that
document and the code itself.

### 3.2 Weapon model
- Categories: `melee`, `staff` (mage), `gun`. Item config `reWeapon: { category, ... }`.
- **Energy gauge per weapon instance**: stored in item instance parameters (survives
  unequip, relog, dropping). `energyMax` per weapon; secondary costs come from it. The
  player's global `energy` resource no longer regenerates (config patch) and is not used
  by re-weapons.
- **Energy gain**: only from hitting enemies. Every attack instance has an energy budget
  `energyGainRate (5/s) * cycleTime` (cycleTime = full time the attack occupies, incl.
  charge time for charged attacks), split over a declared number of hit slots; the first
  N enemy hits of that attack instance grant budget/N each. So all weapons gain ~5/s in
  sustained combat regardless of attack speed. Secondary abilities grant no energy unless
  they say so. Balance levers are `energyMax` and costs, never the gain rate.
- **Melee primary**: click = basic attack (combo allowed); hold = charge. While charging:
  no movement, a hit taken interrupts (charge lost), a charge bar is drawn beneath the
  player. Release before full = cancel (nothing happens; brief recovery); release at full
  = charged attack, which then plays its entire sequence forcibly (cannot be cancelled,
  even "held" style attacks play their full fixed sequence). Charged attacks cost no
  energy and deal x1.2 damage (`/re/combat.config:chargedDamageBonus`) over the time they
  take: charge + release sequence, plus `chargedReleaseAllowance` (0.25 s) on weapons that
  also have a basic attack, for the moment between the full bar and the release. Measured
  by `sim/combat/re_melee_charge_dps`: a charge loop deals ~1.4-1.6x the DPS of spamming
  the basic combo. No melee swing moves the holder (no lunges).
- **Staff primary**: no basic attack; hold to charge, release at full to cast. Same
  charging rules. Casts are aggressive mid-range attacks, fired in the aim direction, no
  mouse-following, finite range.
- **Gun primary**: fires on click/hold using **ammo** (a second per-instance gauge,
  `ammoMax`, no natural regeneration, no reload). Enemy hits drop ammo pickups at the hit
  position (tile hits drop nothing); pickups idle in the world, magnetize to their owner
  within a small radius and restore ammo on contact. Guns also have the energy gauge and
  an energy secondary like everything else.
- **Air charge**: starting a charge in mid-air freezes the player in the air (no gravity,
  zero velocity) for the duration of the charge and the release; only once per airtime
  (reset on landing); a second mid-air charge falls normally.
- **Secondary**: right click, costs weapon energy, unique per weapon, never a substitute
  for the primary. Counter-style abilities must be able to consume energy over time while
  held and to observe incoming hits that were negated.
- Responsiveness: input buffering (a click during recovery queues the next action),
  early-cancel windows declared per attack, immediate facing/aim response, hit-stop is
  allowed but short. 60 Hz script delta for re-weapons.

### 3.3 Damage metadata schema (`sourceData`)
Every damage source created by a re-weapon (melee damage areas and projectiles) carries:
```
sourceData = {
  re = true,
  weapon = "<weapon instance uid>",   -- stable per item instance (stored in item parameters)
  attack = <int>,                     -- unique per attack instance (swing / shot / cast / ability use)
  kind = "basic" | "charged" | "secondary" | "trait",
  slot = "primary" | "secondary",     -- primary covers basic+charged
  ability = "<ability name>",
  element = "physical" | "fire" | "ice" | "electric" | "poison" | ...,
  origin = {x, y},                    -- attacker position when the attack started
  target = { ... },                   -- TARGET-side modifiers evaluated by damagepipeline.lua (traits fill this)
  onHit = { ... },                    -- TARGET-side effects applied by damagepipeline.lua (traits fill this)
}
```
Energy bookkeeping (budget, hit slots) stays on the source side keyed by `attack`.
`damagepipeline.lua` (target side) applies `target` multipliers (target type, target at
max HP, distance from `origin`, vulnerability stacks, element effectiveness, ...) before
the entity's own `applyDamageRequest`, applies `onHit` (status effects, marks, ...) and
adds to each returned notification: `sourceData`, `killed`, `targetHealthBefore`,
`targetMaxHealth`, `targetType` ("creature" | "npc" | "player" | "other"), `boss` (bool),
`negated` (bool). It must also report hits that were fully negated (e.g. by a counter
stance) as notifications with `damageDealt = 0, negated = true` so both sides see them.
`hits.lua` (source side, used by reweapon.lua) reads `status.inflictedDamageSince`,
keeps only notifications of its own `weapon` uid, grants energy and dispatches trait hooks.

### 3.4 Traits
- Registry: one JSON file per trait `/re/traits/<id>.retrait`, discovered with
  `root.assetsByExtension("retrait")`:
  `{ id, name, description, rarity: common|uncommon|rare|legendary, categories: ["melee","staff","gun"],
     icon?, stats: { declarative modifiers }, script?: "/re/traits/<id>.lua", config: {} }`.
- A weapon stores `reTraits: [ { id, source: "inherent" | "random" | "bound" } ]`, max 4, at
  most one legendary, no duplicates (traits do not stack), category must match.
- Declarative `stats` cover the simple traits (damage %, knockback %, energy gain/limit,
  size, speed, ...). Behaviour traits use a script returning a table of hooks; the trait
  manager calls hooks at defined points (weapon init/update/uninit, attack start, damage
  source build, projectile spawn, hit dealt, kill, damage taken, charge start/progress/
  interrupt/release, energy change, draw). The core agent defines and documents the hook
  list so that EVERY trait in `doc/combat/SPEC.md` is implementable without editing the core.
- Items: `re_traitcard_random`, `re_traitcard` (parameter `traitId`, generated name/icon),
  `re_traitextractor`, plus a ScriptPane ("trait bench") where a weapon is slotted and a
  card/extractor is applied. Random card: adds (or, when full, replaces a chosen/random
  non-inherent) trait with a random valid one, source `random`. Named card: source `bound`.
  Extractor: removes a `bound` trait and returns its card; cannot remove `random` or
  `inherent` traits.

### 3.5 Projectile spawn pipeline (`/scripts/re/projectiles.lua`)
All re-weapon projectiles are spawned through one function so traits can modify them:
`reprojectiles.fire(weaponCtx, spec)` where `spec` = `{ type, position, aimVector, damage,
count, spread, speed, timeToLive, pierce, bounces, scale, params, kind, ability, ... }`.
Traits get a hook to mutate `spec` (speed, lifetime, pierce, bounces, count/arc, delayed
re-fire from the original position/direction, homing mode, light, scale, origin override
for "flying weapon" style traits) before spawn, and the pipeline fills `damageSourceData`.
A generic scripted projectile behaviour module `/projectiles/re/reprojectile.lua` provides
homing (toward the owner's aim position / nearest enemy), decelerate-then-explode,
redirect-on-hit, tick damage, trails; projectiles opt in through their config.

## 4. Test content (phase 2)
- Melee: 4 test weapons, each with a basic combo, a charged attack adapted from a vanilla
  offensive alt ability, and one of: Sword Energy, Spin Jump, Counter, Lightning Field.
- Staff: 4 test staves: Icicle Wave / Flare Bomb / Hurricane / Tendril Shot as charged
  casts; secondaries Ice Field, Tentacle Unleash and two more invented to suit.
- Guns: 3 test guns (e.g. pistol, rifle, shotgun) with ammo pickups and invented secondaries.
- All traits of the spec implemented as `.retrait` files; cards/extractor/trait bench.
- Sandbox: debug scenario `arsenal` (category Combat) in `assets/sandbox/`: test weapons,
  trait bench + every card, training dummies with damage/DPS readout, enemy spawner
  (reuse the combat sandbox machines), energy/ammo refill, and a movement course.

## 5. Process rules for agents
- Do not run the game, `sbtest` tiers other than `testing/sbtest static`, or any long
  build. The orchestrator builds and tests. C++ agents may syntax-check single translation
  units WITHOUT touching the shared build directory (several agents work at once and
  concurrent ninja runs corrupt its logs): print the compile command with
  `. ../env.sh; ninja -C build/linux-release -t commands <obj target> | tail -1` (find the
  target with `ninja -C build/linux-release -t targets all | grep File.cpp.o`), then run
  that command from `build/linux-release` with `-o <obj>` replaced by `-fsyntax-only`
  (drop `-MD -MT -MF` arguments). One compile at a time per agent. Never run ninja to
  build, never link. Lua/JSON agents may run `testing/sbtest static`
  (needs `assets/re` in `testing/profiles.json` lintDirs; already configured).
- Do not `git commit`/push/switch branches. Stay inside your file ownership; if you need a
  change in someone else's file make the smallest surgical edit and report it.
- Write sbtest scenarios for what you build (sim for numbers, client for visuals; read
  `testing/README.md`, `testing/docs/sim.md`, `testing/docs/client.md`) but do not run
  them; say in your report what each is expected to show.
- Final report under 500 words: files, the API as built, deviations from this contract,
  anything you could not verify, and risks the orchestrator should test first.
