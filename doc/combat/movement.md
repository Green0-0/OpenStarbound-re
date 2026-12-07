# Clean movement

Engine: `source/game/StarActorMovementController.{hpp,cpp}`. Player tuning:
`assets/re/player.config.patch`. Contract: `doc/combat/DESIGN.md` section 1.

The actor movement controller has a set of optional parameters that turn the vanilla
force-and-friction movement into a tight platformer model (Celeste / Hollow Knight style):
direct accelerations, coyote time, jump buffering, variable jump height, asymmetric gravity,
a fall speed limit and ceiling corner correction.

Every parameter is unset by default and an unset parameter means vanilla behaviour, so
monsters, NPCs and anything else that does not configure them move exactly as before.
Path movement (`controlPathMove`, used by monsters and NPCs) never uses them. Only the
player opts in.

Units: tiles, seconds. One tile is 8 pixels; the player is 3.7 tiles tall.

## 1. Parameters

### 1.1 `ActorMovementParameters` (top level of `movementParameters`)

| field | default | player | meaning |
|---|---|---|---|
| `groundAcceleration` | unset | 220 | Acceleration towards the walk/run target speed on the ground, tiles/s². Setting it switches the ground to the acceleration model. |
| `groundDeceleration` | = `groundAcceleration` | 300 | Braking on the ground: no input, or moving faster than the target (run -> walk). |
| `groundTurnAcceleration` | = max of the two above | 400 | Used while the input points against the current velocity. |
| `airAcceleration` | unset | 150 | As above, in the air. Setting it switches the air to the acceleration model. |
| `airDeceleration` | = `airAcceleration` | 150 | |
| `airTurnAcceleration` | = max of the two above | 260 | |
| `fallGravityFactor` | unset (1) | 1.7 | Gravity is multiplied by this while airborne and moving down. |
| `fastFallSpeed` | unset (none) | 30 | If set, `fallGravityFactor` only applies while falling slower than this (tiles/s). |
| `terminalGravityFactor` | unset (1) | 0.4 | Gravity factor while falling faster than `fastFallSpeed`. |
| `apexHangGravityFactor` | unset (1) | 0.5 | Gravity is multiplied by this while airborne, jump is held and the vertical speed is below `apexHangSpeedThreshold`. Takes precedence over `fallGravityFactor`. |
| `apexHangSpeedThreshold` | unset (0) | 4.0 | tiles/s, see above. |
| `maxFallSpeed` | unset (none) | 50 | Gravity does not accelerate the actor beyond this downward speed. A higher speed set by something else (script, force region) is not reduced. |
| `ceilingCornerCorrection` | unset (off) | 0.4 | When a rising actor is about to hit a ceiling that it would clear if it were up to this many tiles further left or right, it is moved sideways instead of losing the jump. Never against its direction of travel. Platforms do not count as ceilings. |

Accelerations are true accelerations: they do not depend on `mass` (vanilla `groundForce`
/ `airForce` are forces and are divided by the mass, 1.6 for humanoids). Ground
accelerations are scaled by the `groundMovementModifier` movement modifier, like
`groundForce`. The target speed is unchanged: `walkSpeed` / `runSpeed` x `speedModifier`.

### 1.2 `ActorJumpProfile` (`airJumpProfile`, `liquidJumpProfile`)

| field | default | player (air) | meaning |
|---|---|---|---|
| `coyoteTime` | unset | 0.1 | Seconds after leaving the ground without jumping in which a ground jump is still allowed. When set, a jump also cancels any downward velocity first, so a late jump is as high as a normal one. |
| `jumpBufferTime` | unset | 0.1 | Seconds a jump press is remembered when no jump can start at that moment. The jump starts as soon as it becomes possible: on landing, or when `jumpingSuppressed` / `movementSuppressed` end. |
| `jumpReleaseVelocityFactor` | unset | 0.35 | When jump is released while the actor is still rising from a jump, its upward velocity is multiplied by this, once per jump. |

The existing jump fields keep their meaning. The player now uses `jumpSpeed` 42,
`jumpInitialPercentage` 1.0 and `jumpHoldTime` 0: one impulse instead of vanilla's
0.2 s of constant-speed "rocket" ascent.

### 1.3 Lua (`mcontroller`, every actor)

- `mcontroller.airTime()`: seconds since last on the ground, 0 on the ground or anchored.
- `mcontroller.groundTime()`: seconds on the ground since the last landing, 0 in the air.
- `mcontroller.jumpBuffered()`: a buffered jump press is waiting.
- `mcontroller.onGround()`, `groundMovement()`, `canJump()`, `jumping()` are unchanged in
  meaning. With `coyoteTime` set, `canJump()` is true during the coyote window.

Weapons that freeze the player in the air (air charge) should not use
`gravityEnabled = false` or `gravityMultiplier = 0`: both make the controller zero-g, which
switches the player to its zero-g parameters and swim animation. Call
`mcontroller.setVelocity({0, 0})` every update instead (60 Hz script delta): gravity is
applied after the position step, so a velocity reset each update holds the position exactly.
Combine with `controlModifiers({movementSuppressed = true})`. `airTime()` keeps counting
during the freeze, `groundTime() > 0` tells that the player has landed since.

## 2. How it works

All of it is in `ActorMovementController::tickMaster`, in the order below.

**Timers.** `m_airTime` / `m_groundTime` follow `onGround()`.

**Gravity** (`airborneGravityFactor`). The factor from `apexHang*` / `fallGravityFactor`
is multiplied into `gravityMultiplier` for the tick. Not on the ground, not in liquid
(`liquidMovement`), not in zero-g, not while flying.

**Jump eligibility** (`groundJumpAvailable`). Vanilla allows a ground jump while the
"ground movement sustain" timer runs (0.1 to 0.25 s after leaving the ground, depending on
how close the ground still is): a crude coyote time that is also the animation state. With
`coyoteTime` set, eligibility is instead exactly "on the ground, or left the ground at
most `coyoteTime` ago and has not jumped since". The sustain timer keeps its other job
(`groundMovement()`, i.e. the run/idle animation state) and no longer decides jumps, so
there is one rule, not two stacked ones.

**Jump buffer.** Every new press of the jump control (as given, before suppression)
arms a timer. While it runs, each tick behaves as if jump had just been pressed. Starting
any jump clears it. If the button is no longer held when the buffered jump starts, the
release cut applies on the next tick and the result is a short hop, as in Celeste.

**Release cut.** A jump sets an "ascending" flag, cleared when the actor stops rising.
While it is set, the first tick without the jump control multiplies the upward velocity by
`jumpReleaseVelocityFactor`. This follows the raw input, so an attack that suppresses
movement mid-jump does not cut the jump.

**Horizontal** (`ambulateWithAccelerations`). One `approachXVelocity` towards the target
speed (relative to a moving surface) with a rate chosen by the situation:

| situation | rate |
|---|---|
| no input | deceleration (see exceptions) |
| input against the current velocity | turn acceleration |
| input along the velocity, faster than the target but within run speed | deceleration |
| otherwise | acceleration |

Exceptions, so that the automatic brake never fights other sources of movement:
- Faster than run speed (+0.5): momentum from a dash, knockback or launch. It is not
  braked. With input in the same direction it is kept; without input it is carried until
  the actor lands, steers or has slowed below 1 tile/s (vanilla friction still applies, so
  on the ground it fades as before and then the crisp stop takes over).
- A `controlApproachVelocity*` control, a horizontal `controlForce` /
  `controlAcceleration` or a physics force region acting this tick: no automatic brake.
- `controlParameters` that set `groundForce` or `airForce` but no `...Acceleration`:
  the vanilla force model is used for that tick. This keeps content tuned for vanilla
  working unchanged: morph ball techs, wall jump slide (`airForce = 0`), rail hook,
  parasol, `windswept` and similar status effects.
- Liquid movement and zero-g always use the vanilla model.

Ground friction is untouched and still acts (`normalGroundFriction` when stopping,
`ambulatingGroundFriction` when moving), it just no longer has to do the stopping.

**Corner correction** (`correctCeilingCorner`), then the base `MovementController` tick
(integration, collision, gravity, friction), then **max fall speed**.

### Coexistence

| with | behaviour |
|---|---|
| dash tech | momentum kept during the dash (over run speed + own approach control); `jumpingSuppressed` during the dash buffers a jump press for when it ends |
| multi jump tech | unchanged: it uses `controlJump(true)`, which starts a jump regardless of eligibility. In the coyote window `canJump()` is true, so the ground jump is used first, as in vanilla. Tapping a double jump gives a short one (release cut) |
| morph ball, wall jump | vanilla horizontal model while their `controlParameters` are applied (force override rule); jump extensions still apply to their jump profile |
| liquids | vanilla: no gravity factors, no fall limit, no acceleration model; `liquidJumpProfile` has none of the new fields |
| zero-g / `controlFly` | vanilla |
| anchors (lounging, vehicles) | all state is reset; `airTime()` is 0 |
| `movementSuppressed` | input is dropped as before, so the actor brakes with its deceleration; a held jump is not cut; a jump press is buffered |
| `jumpingSuppressed` | no jump starts; a press is buffered |
| `speedModifier` | scales the target speed and the "run speed" used for momentum detection |
| `airJumpModifier` | scales `jumpSpeed`. With the impulse jump, height goes with its square (x1.2 speed = x1.44 height) |
| path movement | untouched |

Network: the new fields are appended to the `ActorMovementParameters` /
`ActorJumpProfile` stream format behind `streamCompatibilityVersion() >= 22`. All new
controller state is master side only.

## 3. Player numbers

World gravity 80 (all vanilla terrestrial planets), 60 ticks/s. Figures are from a
tick-exact replay of the integration order (impulse, position step, then gravity and
friction), not from the continuous formulas, so they include air friction and tick
quantisation.

### Vanilla, for reference

Effective player parameters (`default_actor_movement.config` + `humanoid.config` +
`player.config`): mass 1.6, `groundForce` 250, `airForce` 50, `normalGroundFriction` 35,
`gravityMultiplier` 1.5, `jumpSpeed` 23 at 75 % then held at 23 for 0.2 s.

| | vanilla |
|---|---|
| run / walk speed | 14 / 8 tiles/s |
| ground acceleration | 250 / 1.6 = 156 tiles/s², run speed in about 0.1 s |
| ground stop | friction only: exponential, time constant 1.6 / 35 = 0.046 s, 95 % stopped after 0.14 s, about 0.65 tiles of slide |
| air acceleration | 50 / 1.6 = 31 tiles/s²: 0.45 s to run speed, 0.9 s to reverse; no braking in the air |
| gravity | 80 x 1.5 = 120 tiles/s², the same up and down, no fall speed limit below `speedLimit` 200 |
| full jump | 7.2 tiles, apex after 0.42 s, 0.77 s in the air |
| shortest jump (1 tick) | 1.1 tiles |
| coyote time | 0.1 to 0.25 s (sustain timer); a late jump is weaker because the fall speed is not cancelled |
| jump buffer | none |

### New

Horizontal (`runSpeed` 14 and `walkSpeed` 8 unchanged):

| | value | result |
|---|---|---|
| `groundAcceleration` | 220 | 14 / 220 = 0.064 s; 5 ticks (0.083 s) with the first-tick friction |
| `groundDeceleration` | 300 | 14 / 300 = 0.047 s; 3 ticks, 0.4 tiles of slide |
| `groundTurnAcceleration` | 400 | full reversal 14 -> -14 in 6 ticks (0.1 s) |
| `airAcceleration` | 150 | 0.093 s (6 ticks) to run speed: 68 % of the ground value |
| `airDeceleration` | 150 | 0.093 s to a dead stop in the air |
| `airTurnAcceleration` | 260 | reversal in the air in about 0.15 s |

Vertical:

| | value | result |
|---|---|---|
| gravity rising | 120 (vanilla `gravityMultiplier` 1.5 kept) | |
| gravity falling | 120 x 1.7 = 204 up to 30 tiles/s, then 120 x 0.4 = 48 | fast out of a jump, slow build-up on long falls |
| gravity at the apex, jump held | 120 x 0.5 = 60 while the vertical speed is under 4 | about 0.03 s of extra hang |
| `jumpSpeed` | 42, single impulse | continuous estimate 42² / (2 x 120) = 7.35 tiles, 42 / 120 = 0.35 s |
| full jump | | **7.3 tiles**, apex after **0.37 s**, 0.73 s in the air |
| release cut | 0.35 | see table below |
| `maxFallSpeed` | 50 | reached after about 25 tiles of falling |
| fall from full jump height | | 0.32 s, landing at 37 tiles/s (vanilla 0.37 s, 40 tiles/s) |
| jump length at run speed | | 0.73 s x 14 = 10.3 tiles (vanilla 10.7) |
| highest drop without fall damage | | 24 tiles (vanilla 20.75) |

Jump height by how long the button is held:

| hold | height | of full |
|---|---|---|
| 1 tick (17 ms) | 1.6 tiles | 22 % |
| 3 ticks (50 ms) | 2.7 | 37 % |
| 4 ticks (67 ms, a typical tap) | 3.2 | 44 % |
| 6 ticks (0.1 s) | 4.2 | 57 % |
| 8 ticks | 5.0 | 68 % |
| 12 ticks (0.2 s) | 6.2 | 85 % |
| held to the apex (22 ticks) | 7.3 | 100 % |

Forgiveness: `coyoteTime` 0.1 s (6 ticks, 1.4 tiles of extra run-up at run speed, and the
jump is full height), `jumpBufferTime` 0.1 s (6 ticks; at landing speed that is a press
made up to about 4 tiles above the ground), `ceilingCornerCorrection` 0.4 tiles (3 px).

Why these values:
- Height and run speed match vanilla, so existing level geometry (4 to 7 tile ledges)
  works. The jump is slightly shorter in time, hence 0.4 tiles shorter in length at run
  speed; coyote time gives more than that back at the take-off edge.
- Base gravity is left at vanilla so that liquids, low-gravity effects and techs that
  scale `gravityMultiplier` see the same baseline.
- Fall damage. `/stats/player_primary.lua` (thresholds hard-coded in the script, not
  configurable) adds up the distance fallen faster than 40 tiles/s and, on landing, deals
  `(distance - 14) x 3` damage. Under vanilla gravity 40 tiles/s is reached after 6.9 tiles,
  so drops up to 20.75 tiles are harmless. A plain `fallGravityFactor` of 1.7 reaches it
  after 3.9 tiles and would make 18 tile drops hurt. Hence `fastFallSpeed` 30 and
  `terminalGravityFactor` 0.4: the strong gravity acts over the first 2.2 tiles (which is
  what a jump feels), then the speed builds slowly and passes 40 only after about 10 tiles.
  Harmless up to 24 tiles, and for every height the counted distance (so the damage) is
  below vanilla's: 20 tiles 0 (vanilla 0), 26 tiles 6 (14), 40 tiles 48 (54), 60 tiles 108
  (113). `maxFallSpeed` must stay above 40 or fall damage never triggers.
- Air friction (0.5) is left alone; it is negligible next to the new accelerations.

### Energy

The same patch sets `statusControllerSettings.stats.energyRegenPercentageRate.baseValue`
to 0 (vanilla 0.585). `/stats/player_primary.lua` adds `energyRegenPercentageRate x dt`
per tick, so the player's energy no longer regenerates by itself and the vanilla script is
not replaced. Effects that add to the stat explicitly (the `energyregen` status effect)
still work. Note the vanilla rule that energy locks at 0 and unlocks only at 100 %: once
emptied, the legacy energy bar stays locked until something refills it.

## 4. Tests

`testing/assets/sbtest/scenarios/`:

| scenario | checks |
|---|---|
| `sim/movement/player_walk_jump` | run / walk speed, full jump height (range updated to 6.8 - 7.8) |
| `sim/movement/clean_ground_control` | ticks to run speed, stop ticks and slide, reversal, air acceleration and air stop, run -> walk |
| `sim/movement/clean_jump` | full, tap, 1-tick and 10-tick jump heights, time to apex, measured rise vs fall gravity, no fall damage from 20 tiles (vanilla-safe), 20 - 80 damage from 40 tiles, max fall speed |
| `sim/movement/coyote_and_buffer` | coyote jump 3 ticks after a ledge succeeds at full height, 10 ticks after fails; no second jump in the air; a press 1-2 ticks before landing jumps on landing; a press at the apex does not |
| `sim/movement/monster_vanilla` | a monster has none of the new parameters, falls with constant vanilla gravity and no speed cap; `airTime` / `groundTime` / `jumpBuffered` Lua queries |
| `client/movement/clean_feel` | the same feel through real key input, screenshots `running` and `jump_apex` |

Not covered by a scenario: ceiling corner correction, behaviour under techs, moving
platforms, multiplayer serialization of the new fields.
