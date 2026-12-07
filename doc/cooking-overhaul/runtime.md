# Cooking overhaul: runtime Lua

Companion to `DESIGN.md` section 8. One section per runtime piece; other owners append their own.

## Queue

`assets/cook/scripts/cook/queue.lua` (`/scripts/cook/queue.lua`, owner R1). Registered by
`assets/cook/re/statushooks.config.patch` (appends it to `/re/statushooks.config` `primaryScriptSources`), so it
is loaded into every status controller after the entity's own primary scripts. It wraps `init`/`update`
like `damagepipeline.lua` and does nothing unless `entity.entityType() == "player"`. Errors are logged
once and disable the script until reload; they never break the player's primary script.

### State
- Status property **`cookQueue`** (persisted, networked; written when an entry is added or removed, on
  maxFood changes, on reset, and otherwise at most every 5 s for amount drift):
  array, oldest first, of
  `{ amount, fill, name, icon, directives, color, tier, effectiveness, recipe, uid, eatenAt, plain?, buffs = [ {id, value, latent?} ] }`.
  `buffs` are objects `{ "id": ..., "value": ... }` (the cookFood display values); `latent: true` marks ids
  listed in the food's `latents`. Plain entries: `plain: true`, `name "Food"`, colour `#8e8e8e`, no buffs.
- Status property **`cookTotals`**: `{ buffId: effective total }` (after share, mode, hard cap). Hooks,
  HUD and tooltips read this. Ids with a zero total are absent.
- Persistent effect category **`cookFood`**: all stat modifiers and `cook_<effect>` unique effects.
- The `food` resource always equals the queue sum.

### Eating (`cook.eat`, one arg: the item descriptor, count 1)
`cookFood` comes from `parameters.cookFood`, else from `root.itemConfig(descriptor).config.cookFood`
(standard campfire foods). A bare `{ cookFood = ... }` table is also accepted. Items without `cookFood` are
ignored (returns `false`). Buff values are clamped to the buff's food `cap` (both signs) plus what the food's
own `latents` add to that id (at most `latents.maxContributions x latents.legendary` = 100). The new entry has
`amount = fill` and is appended; if the sum exceeds `maxFood` the excess is removed from the oldest entries
(force eat). Then `food` is set to the sum, the on-eat effects run and totals are applied immediately.
**Local only**: non-local `cook.eat` / `cook.reset` return `false` (remote entities cannot feed or wipe buffs).
sbtest scenarios send them from the sim world (server-mastered player) or the client's own world, both local.

### Reconcile (every tick)
- `food` below the recorded sum (vanilla drain `foodDelta`, FU weather hunger drain, techs, weapons, maxFood
  shrinking): the difference comes off the oldest entries.
- `food` above it (any non-cook source: race perks, vanilla revive refill, hunger-disabled/admin reset):
  the gain grows the newest entry if it is plain, otherwise a new plain entry is appended.
- Hunger off / admin (the engine resets `food` to max after every status tick): the queue converges after
  one tick of drain and stays put, so buffs never drain away and no plain entries pile up.
- `maxFood` is `status.resourceMax("food")` (vanilla 70, FU `maxFood` stat, race perks, `uti_appetite`).
  The engine keeps a maxStat resource's percentage when the max changes (`StatSet::update`), so the queue
  scales every entry by `newMax / oldMax` before reconciling: a max change is neither a drain nor a plain
  gain, and shares (so buffs) stay the same. `cook.eat` reconciles first, so changes between ticks count too.
- Network budget: totals are recomputed (locally) at most every 0.5 s while something changed. The
  `cookFood` effects and `cookTotals` are re-sent only when an entry was added or removed, maxFood changed,
  or some total moved by more than 1 % relative (a new or vanished id always counts), and only if the
  result differs. `cookQueue` amounts may lag the resource by up to 5 s: **HUD/readers must subtract
  `max(0, sum(amount) - food)` from the oldest entries** (that is exactly what the queue will do).

### Death
The engine (DESIGN 7.2) clears `cookQueue`/`cookTotals`/`cookFood` on death and revive and sends the local
message **`cook.reset`**. The script then drops its cached queue (it never writes it back); the food that
is left (vanilla revive refills it) becomes one plain entry, so the player respawns fed but without buffs.
As a fallback the script also resets when it sees `health` not positive, and when `cookQueue` was cleared
by someone else (checked every 0.5 s).

### Totals
`share_i = amount_i / maxFood`. Per buff id:
- **L / C** (and unknown ids): `total = sum(value_i * share_i)` (C: the value is the proc chance).
- **S**: weight `w = sum(share_i * eff_i)` where `eff_i` = the food's `effectiveness`, or 1 for latent
  contributions. Active when `w >= budget.stepThreshold` (0.25). On/off stats: total `1` (`-1` if the
  value is negative). Integer stats (`def.integer == true` or `unit == "+1"`): total = largest display
  value among the foods (rounded, at least 1), **+1 more at `w >= budget.stepHigh`** (default 0.75).
- **T**: active like S; the total is the **highest food tier** among the foods carrying it (hooks scale
  radius/damage from it).
- `hardCap` (from `buffs.config`) clamps the total to `[-hardCap, hardCap]`.

### Apply (`buffs.config` `apply` list per id)
- `stat`: `v = total * scale`; `op` `value` -> `{stat, amount = v}`, `baseMultiplier` ->
  `{stat, baseMultiplier = 1 + v}`, `effectiveMultiplier` -> `{stat, effectiveMultiplier = max(0, 1 + v)}`.
  (Engine: base multipliers add `(m-1)*base`, values add, effective multipliers multiply.)
- Defense: `core_defense` always becomes `{stat reDamageTaken, amount = 1/(1+d) - 1}`, `d = total/100`,
  `d >= -0.9`, whatever its apply says (D1's data: `kind hook, hook core_defense`; a stat apply on
  `reDamageTaken` is not doubled). Any other apply with `op`/`transform` `"defense"` is converted the same way.
  The damage pipeline sums every `reDamageTaken` modifier (`mult = 1 + sum`); bodyhooks' conditional defense
  builds on it (`(1+core)/(1+core+cond)`).
- Mode `I` ids (the `eat_*` entries of `buffs.config`) never become totals; they only run as on-eat effects.
- `effect`: unique effect `cook_<effect>` (prefix added if missing) plus stat modifier
  `{stat = "cook_<id>", amount = total}` carrying the strength.
- `hook`: nothing here; `foodhooks.lua` reads `cookTotals`.
- `env_hunger` is expected as `{stat foodDelta, op baseMultiplier, scale -0.01}` (drain x (1 - v/100)).

### On-eat effects (`cookFood.onEat`: `[ {id, value, ...} ]`, buffs.md 10)
| id | value | effect |
|---|---|---|
| `eat_heal` | % max HP (default 10) | instant heal through `cookBody.heal` (bodyhooks, same Lua context) so the overflow feeds shd_overheal; plain `modifyResource` without bodyhooks |
| `eat_energy` | % max energy (default 100) | instant energy |
| `eat_cleanse` | - | removes burning, chill, poison, slow, bleed effects (vanilla + FU names) |
| `eat_warm` / `eat_cool` | seconds (default 60) | `cook_eat_warm` / `cook_eat_cool`: `biomecold/heatImmunity`, `ffextremecold/heatImmunity` (FU), `cookHazard_cold/heat = 1` |
| `eat_madness` | FU research points (default 5) | spawns that many `fumadnessresource` at the player (FU's own madnessgain mechanism); nothing without FU |
| `eat_drunk` | strength (default 1) | `cook_eat_drunk` for 30 s x strength: FU booze tint, "Tipsy" text, FU blur particles; no movement penalty |
| `eat_rush` | % (default 20), `duration` (default 30) | category `cookEatRush` for 30 s: `reFood_attackSpeed` + run speed (`cookEatRushSpeed`, applied by `cook_eat_rush`) |
| `eat_glow` | seconds (default 120) | vanilla `glow` |
| `eat_novelty` | seconds (default 60), `effect` `nude` or `cook_eat_novelty` | joke effect (default: colour cycling) |

Cooldown: `eat_heal`, `eat_energy`, `eat_rush`, `eat_madness` apply at most once per 10 s (override per id with
`"cooldown": <s>` in the id's `buffs.config` entry; 0 disables). On cooldown the food is still queued, only the
instant effect is skipped. Cooldowns reset on reload.

Effects live in `assets/cook/stats/effects/cook/cook_eat_*`.

### Messages
- `cook.eat(descriptor)` -> `true`/`false` (local only).
- `cook.queueInfo()` -> `{ queue, totals, weights (S-mode weight per id), food, maxFood, active }`.
  For the kitchen preview / debug UI: `world.sendEntityMessage(player.id(), "cook.queueInfo")`.
- `cook.clearQueue()` (local only) -> empties queue and food (debug, tests).
- `cook.reset()` (engine, local only) -> see Death.
- Lua global `cookQueue` (the module) exists in the player's primary script context for other primary
  scripts (e.g. `cookQueue.state.totals`).

### Tests
- Offline: `cd testing/tools/re_mock && lua t_cook_queue.lua` (plain Lua, fake status table; 82 checks: maxFood scaling, local-only messages, cap clamping, network budget, on-eat cooldowns,
  eat, overflow trim, drain from oldest, plain entries, standard food via item config, L/C/S/T modes,
  hard caps, apply ops, maxFood change, hunger-off convergence, on-eat effects, reset/death, reload).
- Sim (`testing/assets/sbtest/scenarios/sim/cooking/`, tags `cooking`, `hunger`):
  - `queue_message.lua`: messages only (no item needed). Half-gauge food -> totals 50/50, maxHealth and
    powerMultiplier x1.5; force eat a full food -> queue length 1, `reDamageTaken` -0.5; 60 s survival drain
    comes off the oldest entry only and the sum equals the resource; S-mode `mob_doublejump` inactive at
    20 %, active at 30 %. Steps 1/2/4 need D1's `buffs.config`.
  - `eat_item.lua`: needs the `cook_food` item (I1) and E1's ConsumableItem change. Eating 4 x 40 % fill
    stews: queue grows, food rises by fill, `eat_heal` heals 25 %, the gauge ends full with damage total 60.

## Weapon hooks

Owner R2a. The weapon side of DESIGN 8.2: everything a food does through a held **re-weapon**.
Body-side triggers (being hurt, standing still, time, regen, barrier) are R2b's (`foodhooks.lua`).

### Files
| file | context | what |
|---|---|---|
| `assets/cook/re/traits/cook_food.retrait` | registry | the trait: `hidden`, `categories: []` (no item can carry it), tunables in `config` |
| `assets/cook/re/combat.config.patch` | | appends `cook_food` to `/re/combat.config` `systemTraits` |
| `assets/cook/scripts/cook/foodweapon.lua` | weapon script | hooks `init`, `update`, `modifyStats`, `computeDamage`, `sourceData`, `hitDealt`, `kill` (Lua global `cookWeapon`) |
| `assets/cook/scripts/cook/foodweapon.target.lua` | target status controller | `reTarget` handlers `cook_target` (modifier) and `cook_proc` (effect); its `targetScript`, so the pipeline may load it |
| `assets/cook/stats/effects/cook/cook_root.*`, `cook_blind.*`, `cook_postkill.*` | target / holder | proc_entangle root, proc_blind, mob_postkill run speed |

### How every re-weapon gets it (core edit, generic)
`/re/combat.config` has a new key `"systemTraits": []`. `reTraits.systemInstances(weapon)` (traits.lua) builds an
instance per id (script required, hooks attached, no validation) and `ReWeapon:init` adds them to the hook
dispatcher **before** the item's traits. They are not in `w.traits` (`hasTrait`, `describe()`/`re.weaponState`,
tooltips, cards, trait bench, max-4 rule all ignore them) and are reachable as `w.systemTraits`. Without the
cook source the list is empty and nothing changes.

### Inputs
- `status.statusProperty("cookTotals")` (R1): `{ buffId = effective total }`. Hook name == buff id. Read at init
  and every `pollInterval` (0.25 s). Empty table = the trait does nothing but that poll (NPC holders).
- Status stats `reFood_<stat>` (R1 from D1's `stat` applies): bonuses in re trait-stat units (`0.3` = +30 %;
  `pierce`/`bounces` integers; a cost reduction is negative: `reFood_secondaryCost = -0.25`).

### Bridge (`modifyStats`)
For every stat of `/re/combat.config` `stats` except `bridgeSkip` (`damage`): mult stats
`max(0, aggregated + reFood)`, add stats `aggregated + reFood`, i.e. the food is one more trait. When the
polled values change the trait calls `w:refreshStats()`. `damage` is skipped on purpose: `core_damage` also
sets the owner's `powerMultiplier`, which the core already applies to every re damage source; adding
`reFood_damage` too would count it twice. Energy / ammo stored above the base max are restored on the first
tick (the core's first stat refresh runs without hooks and clamps them).

### Damage layers
`computeDamage` multiplies the attack by `max(0, 1 + holder bonuses) * crit`. The target-side entry
multiplies the hit by `max(0, 1 + target bonuses)`. Inside each layer the food bonuses add; the layers
multiply with each other and with everything else (traits, stats, powerMultiplier). Trait attacks (procs,
chain hits, DOT ticks, strikes) get no food bonus and never crit; `noProc` hits carry no food entries.

| buff ids | where | rule |
|---|---|---|
| `off_critchance`, `off_critdmg` | weapon | one roll per attack instance (all its hits crit or none): chance = pp/100, multiplier `1.5 + critdmg/100` (FU convention). The hit request and its notifications get `hitType "stronghit"` (vanilla strong-hit number, sound and particles; a kill stays a kill). Only cookTotals counts (FU `critChance` augments do not reach re-weapons). |
| `off_el_<element>` (8) | weapon | attack element (`atk.element`) equals the element |
| `sit_fullhp_self` / `sit_lowhp_self` | weapon | health >= 99.9 % / < 30 % |
| `sit_airborne` / `sit_grounded` | weapon | not on ground and not in liquid / `onGround()` |
| `sit_still` / `sit_moving` | weapon | on ground with x speed < 0.5 for 0.5 s / on ground with x speed >= 4 |
| `sit_night` / `sit_day` | weapon | underground, or terrestrial world with `timeOfDay() >= 0.5` / terrestrial, not underground, `timeOfDay() < 0.5` |
| `sit_liquid` | weapon | `liquidPercentage() >= 0.3` |
| `sit_crowd` | weapon | value x enemies within 8 blocks of the holder (max 5); query cached 0.25 s |
| `sit_alone` | weapon | at most 1 enemy (the target) within 12 blocks |
| `sit_momentum` | weapon | value x kills of this holder in the last 10 s (max 5), kept in status property `cookKills` = `{world, times}` (survives weapon swaps; only valid on the world id of `world.cookWorld()` that wrote it, only times with 0 <= now - t <= 10 s count, stale lists are cleared on read and when a weapon is drawn) |
| `sit_fullenergy` (`en_overclock`) | weapon | the **weapon gauge** above 80 % |
| `sit_hazard` | weapon | `world.environmentStatusEffects` or `world.weatherStatusEffects` at the holder is not empty |
| `sit_shielded` | weapon | `damageAbsorption` > 0 (any shield, food barrier included) |
| `sit_creatures` / `sit_npcs` / `sit_bosses` | target | pipeline `targetType` creature / npc, `reTarget.isBoss()` |
| `sit_fresh_target` / `sit_execute` | target | target health before the hit > 90 % / < 30 % |
| `sit_close` | target | full value within 5 blocks of the attack origin, then -5 percentage points per block |
| `sit_far` | target | +5 percentage points per block beyond 15, capped at the value |
| `sit_firsthit` | target | first hit of this weapon (uid) on this entity |
| `sit_ramp` | target | value x previous hits of this weapon on this entity without a gap over 2 s (max 10) |
| `sit_debuffed` | target | `reSlow` > 0, or a cook burn running, or one of `re_slow re_trait_freeze re_trait_fear re_trait_mark burning frostslow cook_root cook_blind stun weakpoison electrified` active |
| `off_anti_<element>` (8) | target | the target is **attuned** to the element when its `<element>Resistance` is >= 0.25 AND at least 0.2 above its lowest resistance among physical/fire/ice/electric/poison. Plain `> 0` is wrong in the FU profile: FU gives most monsters (poptops included) a flat 0.1 to every element. Vanilla elemental monsters and guardians (+0.5 to their own element) qualify; a target resisting everything equally does not. |

Negative values (trade-off mirrors) use the same rules with the sign kept.

### Procs (mode C: value = chance in pp, rolled per direct hit; magnitudes fixed, not tier-scaled)
Target-applied (`cook_proc` onHit entry, rolled on the target; nothing on a killing hit or on `other` targets):

| id | effect | notes |
|---|---|---|
| `proc_burn` | DOT 30 % of the hit over 3 s, kind `fire` (tag `cook_burn`) | stacks; marks the target "burning" for `sit_debuffed` |
| `proc_chill` | stack `cook_chill`: `reSlow` 0.2, 2 s (`re_slow`) | not bosses |
| `proc_freeze` | `re_trait_freeze` 0.5 s, 2 s cooldown per target | not bosses |
| `proc_poison` | DOT 20 % of the hit over 5 s (4 %/s), kind `poison`, at most 5 running | |
| `proc_bleed` | DOT 50 % over 5 s, kind `default` | |
| `proc_mark` | stack `cook_mark`: `reDamageTaken` +0.03 per stack, 10 stacks, 5 s; `re_trait_mark` glow | |
| `proc_fear` | `re_trait_fear` 2 s on the first hit of the weapon on that enemy | monsters and NPCs, not bosses |
| `proc_stun` | stagger: vanilla `stunned` resource 0.3 s + vanilla `stun` visual, 3 s cooldown | not bosses (deviation: buffs.md does not say) |
| `proc_radiate` | DOT 25 % over 4 s (kind `poison`: FU's radioactive kind is missing in vanilla-only) + `reDamageTaken` +0.10 for 4 s | |
| `proc_corrode` | "defense -15 %" as `reDamageTaken` +0.15 for 4 s | |
| `proc_entangle` | `cook_root` 1 s (no walking/jumping, can still attack), 4 s cooldown | not bosses (deviation) |
| `proc_blind` | `cook_blind` 3 s: "attacks miss 30 %" as its expected value, `powerMultiplier` x0.7 | not bosses (deviation) |
| `proc_sticky` | stack `cook_sticky`: `reSlow` 0.35, 3 s | not bosses (deviation) |

Weapon-spawned (`hitDealt`, direct damaging hits only; the extra hit is a `noProc` projectile with
`sourceData.only`, so it never procs again and never hits anyone else):

| id | effect |
|---|---|
| `proc_shock` | nearest other enemy within 8 blocks (line of sight) takes 40 % of the hit, `re_lightningstrike` bolt, element electric, tag `cook_shock` |
| `proc_chain` | nearest other enemy within 8 blocks takes 50 %, `re_traitblast` burst, tag `cook_chain` |
| `proc_cosmic` | the same target takes 60 % as a cosmic bolt (`re_lightningstrike`, hue-shifted), tag `cook_cosmic` |
| `proc_energyleech` | +3 weapon energy (deviation: buffs.md's "+1 per pp" read as mode C) |
| `proc_lifeleech` | value = % of the health every hit removes (DOT and proc hits included, like `leech_life`), not a chance |

### Hit and kill sustain (re-weapon hits/kills only)
| id | rule |
|---|---|
| `sus_onhit` | heal value % max HP, at most once per 0.5 s |
| `shd_onhit` | shield value % max HP (`reShield.grant`, pool cap 20 %), at most once per s |
| `sus_onkill` | heal value % max HP per kill |
| `shd_onkill` | shield value % max HP per kill, pool cap 50 % |
| `en_onkill` | + value weapon energy per kill |
| `mob_postkill` | `cook_postkill` 3 s: speed x(1 + value/100), strength in status property `cookPostKillSpeed` |

`off_pierce` / `off_bounce` and all other `off_*` stat buffs are bridge stats (no hook).

### Non-re weapons (vanilla, FU)
They get only plain status stats: `powerMultiplier` (core_damage), resistances, `critChance`/`critDamage` if D1
maps the crit buffs to the FU stats (FU weapons roll them themselves), and every body-side effect. No
elemental, situational, anti-element, proc, on-hit or on-kill food effect, no `reFood_*` stat.

### Tests
- Offline: `cd testing/tools/re_mock && python3 conv.py && lua t_cook_weapon.lua && lua t_cook_target.lua`
  (61 + 51 checks). `conv.py` now also exports `assets/cook` JSON, `mock.lua`'s `require` also looks in
  `assets/cook`.
- Sim (not run by the author): `sim/cooking/weapon_hooks.lua` (state set directly through the test effect
  `sbtest_cookweaponprobe`): bridge B x1.2 and energyMax 150 with `reFood_damage` ignored, crit B x2.0 with
  `stronghit`, physical +20 %, creatures + first hit B x1.65 then x1.4, anti-fire B x1.5 (plain FU poptop: B),
  burn 6 ticks = 0.3 D, freeze once per 2 s, chill `reSlow` 0.2, shock 0.4 D on the second poptop (6 blocks
  behind, out of sword reach), leech 3 % of D, kill +10 % HP and +20 energy. D = damage the swing dealt =
  B x (1 - physicalResistance) = 5.175 on FU poptops: DOT, shock, chain, starfall and leech are fractions of
  the damage dealt (after the target's resistance), like the re `dot`/`chain`/`leech_life` traits. `sim/cooking/weapon_food_e2e.lua` (needs D1's `buffs.config`): a full-gauge food with
  off_primary 20, sit_creatures 40, core_damage 50, proc_bleed 25 -> one swing = B x1.2 x1.4 x1.5 = 14.49
  (21.7 would mean core_damage counted twice), bleed ticks in tens.

## Body hooks

Owner R2b. Files (all in `assets/cook/`):

| file | what |
|---|---|
| `scripts/cook/bodyhooks.lua` | player primary status script (after `queue.lua` in `re/statushooks.config.patch`); wraps `init`, `update`, `applyDamageRequest` |
| `scripts/cook/bodyshared.lua` | `cookBodyShared`: buffs.config / bodyhooks.config access, `runsHook(id)`, `fraction(id, stat)` |
| `scripts/cook/hazardscale.lua` | appended to hazard status effects (patches), scales them by food |
| `scripts/cook/techcost.lua` | appended to every tech (patches), en_techcost |
| `scripts/cook/petbuff.lua`, `stats/effects/cook/pets/cook_uti_pets_1..10` | uti_pets buff sent to pets and crew |
| `scripts/cook/glow.lua`, `stats/effects/cook/cook_env_glow.*` | env_glow light |
| `stats/effects/cook/cook_mob_*.statuseffect`, `cook_uti_pickup` | generated markers for D1's `effect` applies (the queue adds them; the work is in bodyhooks) |
| `projectiles/cook/cook_sensemarker.projectile` | uti_sense light marker |
| `cook/bodyhooks.config` | every tunable, negative-effect list, ore list, stat fallbacks |
| `stats/effects/**.statuseffect.patch` (72), `tech/**.tech.patch` (96) | generated by `tools/cook/gen_body_assets.py` (re-run after FU or buffs.config changes) |

**Who runs what.** For each id in its list, bodyhooks runs the id when its buffs.config apply has a kind other than
`stat` (or the id is missing). Plain `stat` applies stay with the queue. The `effect`-kind ids that D1 chose for
mobility (`cook_mob_*`, `cook_uti_pickup`) are empty marker effects: the primary script already gets per-tick
`mcontroller` control (player `primaryScriptDelta` 1), so the logic lives in one place. `statFallbacks` in
`bodyhooks.config` turn hook-applied ids into stat modifiers (persistent category `cookBody`), used today for
uti_research (`researchBonus`). Weapon-side ids (sus/shd/en on-hit and on-kill, mob_postkill, procs, off_*, sit_*)
are not touched here (R2a, "Weapon hooks").

**Damage wrapper.** bodyhooks is the last primary script, so its `applyDamageRequest` wraps player_primary, FU's
wrappers and the re damage pipeline and sees every request: re and non-re hits, monster contact and projectiles,
status-effect self damage, falls. Classification of a request:
- *self damage* (`sourceEntityId` = the player): DoT unless falling. *falling*, self damage in a hazard liquid
  (`hazardLiquids`), `damageType` Environment, and sources of type object / plant are *hazards*;
- *weather*: no source entity (ownerless projectiles: meteors, lightning);
- from a monster / NPC / player: *projectile* if a projectile is within 1.5 blocks of `sourcePosition` or the causing
  entity was more than 3 blocks from its owner, else *contact* (melee and touch damage). *boss* = monsterClass boss.
  Requests without `sourcePosition` (scripted damage) are neither projectile nor contact.

Order: def_statusdur scales the durations of negative entries of `statusEffects` (also for `Status` requests);
def_dodge (not self damage / falls / DoT, hard cap 20 pp) returns a negated notification (`hitType` ShieldHit,
`negated`, `cookDodged`); the damage is multiplied by `(1+core)/(1+core+cond)` where core = core_defense (the
pipeline already applied 1/(1+core)) and cond = the sum of def_lowhp (<30 % HP), def_fullhp, def_still (0.5 s),
def_moving (running), def_airborne, def_liquid (>=30 % submerged), def_projectile, def_contact, def_boss; then by
`1 - def_dot` (DoT), `1 - def_hazard_dmg` (hazards), `1 - cookHazard_storm` (weather); then def_flat removes
1.5 x tier per hit (not DoT). Everything is applied to the raw request, before armor and resistances.

After the inner scripts: def_hitcap refunds health above 35 % max HP per hit (not DoT); sus_secondwind turns a lethal
hit into 1 HP + 30 % max HP (cooldown 300 s, saved in status property `cookSecondWindCooldown`); `kill` notifications
are rewritten to `Hit` when the player survived (inner wrappers such as FU's death-position recorder already saw
the kill). Then, for non-DoT hits that took health: def_iframes adds its seconds to player_primary's
`self.hitInvulnerabilityTime` (shared Lua context, so the flashing shows), en_onhurt (1/s), mob_posthurt (3 s of
speed), shd_thorns (contact only: `re_strike` at the attacker, power = v % of the raw hit, 0.25 s per attacker).

**Per tick** (only while some owned total is non-zero):
- regen in % max HP / min: sus_regen + sus_regen_ooc (5 s without damage taken) + sus_regen_still +
  sus_photosynth (surface, `timeOfDay` < 0.5, light >= 0.4) + sus_tidal (water ids 1, 6, 12, 73), x3 below 30 % HP with
  sus_regen_lowhp (which also triples the `healthRegen` stat), x(1 + `healingBonus`). Negative regen never kills.
  Note: `healthRegen` is the health resource's deltaStat in **absolute HP/s**, so % max HP/min cannot be a stat apply.
- shd_barrier: tops `damageAbsorption` up to v % max HP (over 1 s) 8 s after the last damage; only the part it added
  is removed when the buff ends. shd_overheal: heal overflow (own regen, `cook.heal`, `healthRegen` at full health)
  goes to `damageAbsorption` up to v % (+ barrier). The re `re_trait_shield` outline shows while there is a pool.
- sus_cleanse: removes one active negative effect (`negativeEffects` + `cookQueue.CLEANSE`), then waits 20 s.
- sus_medkit: while an effect matching `medkitPatterns` is active, health gained from other sources gets +v %.
- en_still / en_calm: +v energy/s standing still / not having dealt damage for 2 s.
- mobility: `controlModifiers` speedModifier (mob_speed, + mob_posthurt), airJumpModifier = sqrt(1+mob_jump) (jump
  *height* +v %; the `jumpModifier` stat is only read by NPC pathing, so a stat apply would do nothing),
  liquidMovementModifier (mob_swim); `controlParameters` air accelerations (mob_air) and gravityMultiplier
  (mob_lowgrav, floor 35 %). Jumps use `mcontroller.jumpBuffered()` edges as "jump pressed in the air" (status
  scripts get no input): mob_doublejump (1 or 2 air jumps), mob_wallcling (slide at 5 blocks/s against the wall the
  player faces, a press jumps away), mob_feather (a press with no air jump left toggles gliding, max fall 6
  blocks/s, reset on landing; "hold to glide" is not detectable from a status script). mob_waterwalk /
  mob_lavawalk refresh FU's `waterwalk` effect over an allowed liquid (lava ids 2, 8, 52 need lavawalk); without
  FU a buoyancy fallback is used.
- utility: uti_pickup refreshes FU `fu_pickuprange1/2/3` (<50, <100, more); uti_pets sends `applyStatusEffect`
  `cook_uti_pets_<n>` (n = v/10, +n0 % damage and defense via `powerMultiplier` / `reDamageTaken`) to friendly
  monsters and NPCs of the player's team within 30 blocks; uti_pixels lives in `playerbody.lua` (see below); uti_sense spawns `cook_sensemarker` lights on ore mods within 8 + 2 x tier blocks every 10 s.

**Hazards** (`hazardscale.lua`). Each patched effect gets `effectConfig.cookHazard` (kind, list, or
`{kind, liquid}` entries that only count in that liquid). Strength = stat `cookHazard_<kind>` or, for hook-applied
ids, cookTotals `env_<kind>`/100; clamp [-1, 0.75]; multiplier 1 - strength. For FU's `fuWeatherBase` family the
multiplier scales `resistModifier`, i.e. health, hunger and energy drain, movement penalties and stat debuffs;
immunity checks are untouched (food never replaces EPPs). Other effects get `applySelfDamageRequest`, negative
resource changes and the slow part of `controlModifiers` scaled. Mapping: heat (ffbiomeheat*, heatweathernew*,
desert*, heatwave*, jungleweathernew), cold (coldweathernew, ffbiomecold*, suddenchill*, nitrogenfreeze), rad
(radioactiveweathernew*, radiationburn; irradium liquid 47 also counts env_liquid_irradium), toxic (biomepoison*,
poisonweathernew, protoweather*, sulphuric*, mercurypoison), dark (aetherweathernew*), pressure (gasworld*,
mountainmass), storm (ffbiomeelectric*), madness (insanitynew, insanitynew2, insanitynew3, insanitynew3arena, duncetteinsanity, insanity2, insanity; elder fluid 45
also env_liquid_elder), liquid_lava (melting, moltenmetal*), liquid_acid (sulphuricacideffect), liquid_tar (tarslow,
blacktarslow), liquid_pus (puseffect, biooozepoison*), liquid_darkwater (darkwaterpoison). env_madness applies two
stats: FU's `mentalProtection` (read as a resistance type only by insanitynew3unknown, which is therefore not
patched) and `cookHazard_madness`, read by the patched insanity effects; no effect counts both.

**Tech cost** (`techcost.lua`): in each tech's context, `consumeResource` / `overConsumeResource` and negative
`modifyResource(Percentage)` on energy are scaled by 1 - en_techcost (cap 60 %). FU's `fr_techHandler.lua` only
grants racial techs; there is no central tech energy handler.

**Messages**: `cook.heal` (local, fraction of max HP; overflow -> shd_overheal; the queue's eat_heal could use it),
`cook.bodyInfo` (debug snapshot).

**Not implemented** (exact hook needed):
- mob_climb: the engine has no climbing state (ropes and ladders are platforms); needs an ActorMovementController
  climb mode. Marker effect only.
- env_nightvision: client lighting floor in `WorldClient`/renderer (`// cook:` minimum light around the main player
  while a stat `cookNightVision` > 0).
- uti_oreluck: `WorldServer` tile-break drop path for ore mods: extra mod drop with chance = breaker's stat.
- uti_loot, uti_meat: `Monster::...` drop pool roll (`treasure` pools) with the killer's stat (the E2 tagging code
  already touches monster drops: add a second roll / extra meat item with chance = killer stat).
- uti_greenthumb: `FarmableObject::harvest` (also E2's code): extra produce with chance = harvester stat; needs the
  harvesting player's id passed into harvest.
- uti_capture (pools emptied): the threshold is `captureHealthFraction` from the monster's own config, checked in
  FU's `scripts/companions/capturable.lua` (`capturable.capturable`), which a JSON patch cannot reach. A
  status-effect workaround does not work either: raising the monster's maxHealth scales its health with it
  (`StatSet` keeps the percentage). Needs a full override of `capturable.lua` (capturer id is passed in, so
  `world.entity(capturer):statusProperty("cookTotals")` could raise the threshold) or a monster script hook.
- mob_climb (pools emptied): see above.

**Utility through other contexts** (all read the player's networked `cookTotals` with OpenStarbound's
`world.entity(id):statusProperty`):
- uti_mining: `scripts/cook/playerbody.lua`, a player generic script (`player.config.patch`,
  `genericScriptContexts.cook_body`). Sets the matter manipulator's (`beamaxe` essential item) `tileDamage` parameter
  to base x (1 + v); remembers `cookMiningBase` / `cookMiningApplied`, re-bases when FU upgrades rewrite the value,
  restores the base when the buff ends. Checked every second.
- uti_pixels: also `playerbody.lua`: every positive change of `player.currency("money")` earns v % on top via
  `player.addCurrency` (fractions carried; spending ignored; the bonus is excluded from the next delta). Note that
  this counts every gain, including selling to merchants.
- uti_stealth: `scripts/cook/stealthquery.lua`, appended to `behaviors/monsters/modular/targeting.behavior` and
  `tracking.behavior` (patches). Behaviour scripts are an unordered set loaded with `require`, so it requires
  `query.lua` itself and wraps the global `queryEntity`: a player with uti_stealth v is not acquired beyond
  range x (1 - v) (cap 75 %). Monsters that already target the player keep it.
- uti_fishing: `scripts/cook/fishinglure.lua`, appended to the four vanilla lure projectiles. Bite time
  (`spawnTimeRange`) / (1 + v); the spawner's rarity roll (lower = rarer) / (1 + v) while it picks a fish.
- uti_mech: `scripts/cook/mechwrap.lua` replaces the modular mech's vehicle `script` (conditional patch) and loads
  the original: damage taken x 1/(1 + v), power of every projectile the mech spawns x (1 + v) (beam / melee
  damage sources not covered). Driver read every 0.5 s.

**Tests.** Offline: `cd testing/tools/re_mock && lua t_cook_body.lua` (68 checks, incl. pixels, stealth, fishing, mech, mining: the maths, the wrapper with a
fake player script, hazardscale, techcost). Sim (not run by the author): `sim/cooking/body_defense.lua`
(fullhp, DoT, regen, hit cap, barrier, Second Wind), `sim/cooking/body_mobility.lua` (speed, low gravity, double jump,
energy while still), `sim/cooking/body_hazards.lua` (FU profile: env_heat halves ffbiomeheat2, env_liquid_lava
halves melting).
