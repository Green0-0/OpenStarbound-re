# re-combat Lua framework: the API

This is the definitive reference for writing re-weapons, abilities, traits, projectiles and
pickups (`doc/combat/DESIGN.md` section 3). The owner's spec is `doc/combat/SPEC.md`, the
engine side is `doc/combat/engine.md` and `doc/combat/movement.md`. If the code and this
file disagree, the code wins: fix this file.

Everything here was executed offline against mocks of the engine API (state machine,
pipeline, traits, HUD); nothing was run in the game by the author. Section 15 lists what
to check first.

Contents: 1 file map, 2 mental model, 3 weapon `.activeitem`, 4 state machine and input,
5 abilities, 6 weapon context (`w`), 7 attack instances / damage / energy, 8 sourceData and
the target-side pipeline, 9 traits, 10 hooks, 11 projectile pipeline, 12 pickups,
13 drawing and HUD, 14 conventions and walkthroughs, 15 testing, 16 deviations from DESIGN.

---------------------------------------------------------------------------------------

## 1. File map (`assets/re/`)

| file | side | what |
|------|------|------|
| `/re/combat.config` | all | every tuning constant: energy rate, charge bonus, input windows, HUD layout/colours, stat vocabulary, rarities |
| `/re/statushooks.config` | engine | scripts appended to every status controller (`primaryScriptSources`), extra `targetScripts` |
| `/scripts/re/util.lua` | all | `re.*` helpers (config, safe calls, math, enemy queries). No dependencies. |
| `/scripts/re/traits.lua` | weapon, animation, panes, build scripts | `reTraits.*`: registry, validation, stat aggregation, hook dispatcher |
| `/scripts/re/hits.lua` | weapon | `reHits.*`: turns damage notifications into `hit` records |
| `/scripts/re/projectiles.lua` | weapon | `reProjectiles.fire(w, spec)`: the spawn pipeline |
| `/scripts/re/damagepipeline.lua` | TARGET status controller | wraps `applyDamageRequest`: negation, target modifiers, on-hit effects, notification fields. `reTarget.*` |
| `/items/active/reweapons/reweapon.lua` | weapon (holder's machine) | the core: `ReWeapon` |
| `/items/active/reweapons/reability.lua` | weapon | `ReAbility.define`, `ReAbility.Base` helpers |
| `/items/active/reweapons/reweaponanimation.lua` | every client | HUD + `reDraw` handlers |
| `/items/active/reweapons/hud/*.png`, `generate_hud.py` | client | HUD sprites and their generator |
| `/items/active/reweapons/abilities/melee/{combo,heavyslash,dashslash}.lua` | weapon | reference abilities |
| `/items/active/reweapons/abilities/staff/{boltcast,nova}.lua` | weapon | reference abilities |
| `/items/active/reweapons/abilities/gun/{shoot,overdrive}.lua` | weapon | reference abilities |
| `/items/active/reweapons/ref/re_ref_{sword,staff,gun}.activeitem` | | reference weapons |
| `/items/buildscripts/re_buildweapon.lua` | item build | defaults, inherent traits, tooltip |
| `/interface/tooltips/reweapon.tooltip`, `re/reweaponbody.png`, `re/generate_tooltip.py` | client | tooltip kind `reweapon` |
| `/projectiles/re/reprojectile.lua` | projectile master | generic behaviours (`reBehavior`) |
| `/projectiles/re/reammopickup.lua`, `ammopickup/re_ammopickup.projectile` | projectile master | ammo pickup |
| `/projectiles/re/strike/re_strike.projectile` | | invisible instant area hit (`w:strike`) |
| `/projectiles/re/refbolt/`, `refbullet/` | | reference projectiles |
| `/stats/effects/re/re_slow/` | target | generic slow driven by the `reSlow` stat |
| `/re/traits/re_ref_{power,mark,wisp}.*` | | reference traits (hidden from random rolls) |

Where new files go:

```
/items/active/reweapons/test/<category>/<weapon>.activeitem     test weapons
/items/active/reweapons/abilities/<category>/<ability>.lua      ability modules (+ optional <ability>.draw.lua)
/re/traits/<id>.retrait   /re/traits/<id>.lua   <id>.target.lua   <id>.draw.lua   <id>.proj.lua
/projectiles/re/<name>/re_<name>.projectile                     projectiles (must run reprojectile.lua)
/stats/effects/re/<name>/re_<name>.statuseffect                 status effects
```

Naming: items `re_*`, projectiles `re_*`, status effects `re_*`, stats `re*`, persistent
effect categories `re*`, entity messages `re.*`, scripted animation parameters `re*`.

## 2. Mental model

Four Lua contexts take part in one hit. Know which one your code runs in.

| context | runs on | sees | written by |
|---------|---------|------|-----------|
| **weapon script** (`reweapon.lua` + abilities + trait scripts) | the holder's master (owning client for players, server for NPCs) | `activeItem, animator, status, mcontroller, world, config, message, item`, maybe `player` | core, abilities, trait `script` |
| **target status controller** (`damagepipeline.lua` + trait target scripts) | the TARGET's master (server for monsters/NPCs, their client for players) | `status, mcontroller, entity, world, root` of the target | core, trait `targetScript` |
| **projectile script** (`reprojectile.lua` + behaviour scripts) | the projectile's master (= machine of the weapon script that spawned it) | `projectile, mcontroller, world, entity, config` | core, `behaviorScripts` |
| **animation script** (`reweaponanimation.lua` + draw scripts) | every client that sees the holder | `localAnimator, activeItemAnimation, animationConfig, config, world, root` | core, trait/ability `animationScript` |

Data crosses between them only like this:

```
weapon  --sourceData (in damage sources / projectile damageSourceData)-->  target
target  --damage notification (sourceData + killed, targetType, ...)---->  weapon   (status.inflictedDamageSince)
weapon  --projectile params (reProjectile, damageSourceData)------------>  projectile
projectile --entity message "re.ammoPickup"----------------------------->  weapon
weapon  --scripted animation parameters (w:setAnim / w:setDrawData)----->  animation script (all clients)
```

There is no other channel. A trait that needs to change something on the target puts data
in `sourceData.target` / `sourceData.onHit`; a trait that needs to draw something puts data
in `w:setDrawData`.

The weapon script must not use the `player` table unconditionally (NPCs hold weapons too).

## 3. Weapon `.activeitem` schema

A re-weapon is an ordinary active item whose script is the core and whose behaviour is the
`reWeapon` config object. Start from a reference weapon. Commented example (all keys):

```jsonc
{
  "itemName" : "re_test_katana",
  "level" : 1, "price" : 500, "maxStack" : 1, "rarity" : "Common",
  "shortdescription" : "Test Katana", "description" : "...",
  "category" : "broadsword",                 // vanilla item category (only used for sorting)
  "twoHanded" : true,                        // all re-weapons are two-handed (builder forces it)
  "itemTags" : ["weapon", "reweapon", "melee"],
  "tooltipKind" : "reweapon",
  "inventoryIcon" : "/items/active/weapons/protectorate/ironbroadsword.png",

  // Any vanilla (or new) weapon animation. The core only touches what the config names:
  // transformation groups listed below, sounds if they exist, states named by stances/abilities.
  "animation" : "/items/active/weapons/melee/broadsword/combobroadsword.animation",
  "animationParts" : { "handle" : "", "blade" : "/items/active/weapons/protectorate/ironbroadsword.png" },
  "animationCustom" : { "sounds" : {
      "charge" : [ "..." ], "chargeFull" : [ "..." ], "chargeInterrupt" : [ "..." ],   // core, optional
      "deny" : [ "..." ],                                                           // secondary refused, optional
      "ammoPickup" : [ "..." ], "empty" : [ "..." ]                                 // guns, optional
  } },

  "scripts" : [ "/items/active/reweapons/reweapon.lua" ],           // builder default
  "scriptDelta" : 1,                                                 // 60 Hz, builder forces it
  "animationScripts" : [ "/items/active/reweapons/reweaponanimation.lua" ],
  "animationDelta" : 1,
  "builder" : "/items/buildscripts/re_buildweapon.lua",

  // Inherent traits (source "inherent"). The builder copies this into the instance
  // parameter "reTraits" the first time the item is built; cards edit the parameter.
  "reTraits" : [ { "id" : "re_some_trait" } ],

  "reWeapon" : {
    "category" : "melee",                    // "melee" | "staff" | "gun": decides which traits fit
    "element" : "physical",                  // default element of every attack; replaces "<elementalType>" in the whole config
    "baseDps" : 11.5,                        // level-1 sustained primary DPS (see section 7)
    "energyMax" : 100,
    "initialEnergy" : 0,                     // energy of a freshly created instance
    "ammoMax" : 0,                           // > 0 makes it an ammo weapon (ammo gauge, pickups)
    "ammoDrop" : { "amount" : 1, "chance" : 1.0, "maxPerAttack" : 1, "params" : {} },   // or false; guns only
    "ammoPickup" : "re_ammopickup",          // pickup projectile type (optional)
    "damageSourceKind" : "broadsword",       // default damage kind of melee damage sources
    "muzzleOffset" : [0, 0],                 // item space; fire origin = hand position + this. With a top level
                                             // "baseOffset" (vanilla gun convention) the builder adds it.
    "aimOffset" : -0.25,                     // vertical offset of the aim pivot (default muzzleOffset[2] - 0.25)
    "handGrip" : "inside",                   // inside | outside | wrap | embed (vanilla meaning)
    "cursor" : "/cursors/reticle0.cursor",
    "sprite" : "/abs/path.png",              // image for draw handlers that render copies of the weapon
                                             // (default: inventoryIcon made absolute)
    "globalTags" : { "directives" : "", "bladeDirectives" : "" },   // animator global tags set at init
    "idleBlend" : 0.08,                      // seconds to ease back into the idle stance

    // animator transformation groups the core drives every tick (they MUST exist in the animation).
    // offset "muzzle" = muzzleOffset; rotation in degrees; scale:false = ignore the size stat.
    "transformationGroups" : {
      "weapon" : { "offset" : [0, 0], "rotation" : 0 },
      "swoosh" : { "rotation" : 90 }
    },

    // weapon-level stances, looked up by abilities after their own (see 6.6 for the keys)
    "stances" : {
      "idle" : { "armRotation" : -90, "weaponRotation" : -10, "allowRotate" : false, "allowFlip" : true }
    },

    "abilities" : {
      // each slot is optional; which slots exist decides the input model (section 4)
      "basic" : {
        "script" : "/items/active/reweapons/abilities/melee/combo.lua",
        "type" : "combo",                    // name given to ReAbility.define (default: script basename)
        "name" : "Combo Slash",              // tooltip + sourceData.ability
        "animationScript" : "/.../combo.draw.lua",   // optional reDraw handler, key = type
        "element" : "fire",                  // optional override of reWeapon.element
        "hitStop" : 0.04,                    // seconds of hit-stop on the first hit of each use
        "auto" : false,                      // basic only: repeat while the button is held
        "cycleTime" : 0.5, "hitSlots" : 1,   // defaults of Base:attackInfo (section 7)
        "stances" : { /* ability stances */ }
        // ... everything else is ability specific
      },
      "charged" : {
        "script" : "/items/active/reweapons/abilities/melee/heavyslash.lua",
        "name" : "Heavy Slash",
        "charge" : {                         // handled by the core
          "time" : 0.8,                      // seconds to full (before the chargeSpeed stat)
          "lockMovement" : true, "airFreeze" : true,
          "chargeStance" : "charge", "chargedStance" : "charged",   // stance names (these are the defaults)
          "sound" : "charge", "fullSound" : "chargeFull", "loopSound" : null,
          "particleEmitter" : null,          // set active while charging
          "animationStates" : null,          // { stateType : state } at charge start
          "fullAnimationStates" : null,      // ... when the charge completes
          "endAnimationStates" : null,       // ... when charging ends for any reason
          "fullGlobalTags" : null            // { tag : value } while full (reset to "" at the end)
        },
        "cycleTime" : 0.5                    // length of the RELEASE sequence only
      },
      "secondary" : {
        "script" : "/items/active/reweapons/abilities/melee/dashslash.lua",
        "name" : "Dash Slash",
        "description" : "One or two lines for the tooltip.",
        "energyCost" : 30,                   // or "energyCostPercent" : 0.5 (of energyMax)
        "manualCost" : false,                // true: the core does not check/charge, the ability does
        "energyGain" : false                 // true: hits of this ability may grant energy (budget from attackInfo)
      }
    }
  }
}
```

Instance parameters written by the framework (never author them): `reUid` (stable weapon
uid), `reEnergy`, `reAmmo`, `reTraits`, `tooltipFields`. Energy and ammo are written at
most once per `persistInterval` (1 s) and on uninit.

Build script (`re_buildweapon.lua`): forces `twoHanded`, `scriptDelta 1`,
`animationDelta 1`, fills `scripts` / `animationScripts` / `tooltipKind` when missing,
`damageLevelMultiplier` from `level`, replaces `<elementalType>` everywhere, copies
inherent traits to `parameters.reTraits`, fills `reWeapon.sprite`, builds `tooltipFields`
(category subtitle, level, DPS, energy, ammo, ability names, secondary cost + description,
trait names in rarity colour with a source mark: `*` inherent, `~` random, none = bound).

## 4. State machine and input

`w.state` is one of:

| state | meaning |
|-------|---------|
| `idle` | nothing running |
| `press` | primary just pressed on a weapon with basic AND charged: deciding tap vs hold |
| `charging` | primary held, charge bar filling |
| `attack` | a `basic` ability coroutine runs |
| `charged` | the `charged` ability coroutine runs (forced sequence) |
| `secondary` | the `secondary` ability coroutine runs |
| `recovery` | short lockout (charge cancelled / interrupted, or `ability.recovery`) |

Primary input depends on which slots the weapon has:

- **basic + charged** (melee): press enters `press` and already eases into the charge
  stance. Release within `input.tapTime` (0.085 s) = basic attack, started on the release
  tick with `atk.preDelay` = time spent pressing (the combo subtracts it from its windup, so
  a tap costs no extra latency). Still held at `tapTime` = `charging`, with the charge
  clock counting from the press.
- **charged only** (staff): press = `charging` immediately. A tap does nothing.
- **basic only** (gun): press = basic attack immediately; with `"auto": true` it repeats
  while held.

Charging (SPEC): movement and jumping are suppressed (`controlModifiers`), techs are
blocked (stat `activeMovementAbilities`), any damage taken (`healthLost` or `damageDealt`
> 0, not negated) interrupts: charge lost, `interruptRecovery` (0.35 s), then if the button
is still held a new charge starts. Release before full = cancel: `cancelRecovery` (0.1 s),
nothing happens. Release at full = the charged ability; its coroutine cannot be cancelled
by input unless the ability itself calls `setCancelable`.

Air charge: starting a charge while airborne (not on ground, not in liquid, not zero-g;
tracked by the core) freezes the holder (`mcontroller.setVelocity({0,0})` every tick) for
the charge and the release, once per airtime (`w.airChargeUsed`, reset on landing). The
release keeps the freeze until the charged ability ends; an ability that moves the player
(rising slash, spin) calls `w:setAirFreeze(false)` first.

Secondary: press (or buffered press) in `idle` or in a cancel window. `canStart()` false =
silently nothing. Not enough energy = refused: `deny` sound, HUD shake, `secondaryDenied`
hook, nothing spent. Otherwise the cost is spent up front and the ability runs.
The engine reports only one fire mode at a time and primary wins, so the secondary cannot
be pressed while primary is held.

Buffering and cancel windows (responsiveness):

- A press that cannot act immediately is remembered. While an ability coroutine runs the
  press stays queued until that ability can be left (mashing never drops a click);
  otherwise it expires after `input.bufferTime` (0.25 s).
- An ability opens its cancel window with `self:setCancelable(v)`: `true` = any buffered
  press takes over, `"secondary"` / `"primary"` = only that button. The core then calls
  `ability:interrupt("cancel")` and starts the new action on the same tick.
- Declare windows generously on basic attacks (recovery cancelable into the secondary,
  combo window cancelable into the next step); never on the damage frames of a charged
  attack.

Hit-stop: `"hitStop": seconds` in an ability config freezes the weapon (coroutine,
animation rate, damage sources stay) on the first hit of each use, capped by
`hitStopMax` (0.08 s). `w:hitStop(s)` does it by hand.

Update order every tick (`ReWeapon:update`): timers and `w:after` callbacks; ground
tracking; input (hook `input`); new hits (`hitDealt` ...) and damage taken; every ability's
`update(dt)`; hook `update`; state machine step; ability coroutine resume; aim/stance;
damage source flush; movement control (charge lock, air freeze); attack bookkeeping
(`attackResolved`); HUD parameters; throttled persist.

## 5. Abilities

An ability is a table registered under a type name and configured from
`reWeapon.abilities.<slot>`. One instance per slot per held weapon. It is a metatable chain
`instance -> your definition -> ReAbility.Base`.

```lua
require "/items/active/reweapons/reability.lua"
local A = ReAbility.define("mytype", {})     -- type = config "type", default: script basename
```

Instance fields: `self.weapon` (the context `w`), `self.config` (its JSON), `self.slot`
(`"basic" | "charged" | "secondary"`), `self.name`, `self.id` (type name), `self.stances`,
`self.dt`, `self.attack` (the current/last attack instance), `self.recovery` (set it in
`run` to add a `recovery` state of that many seconds after a natural end).

Lifecycle (all optional):

| method | when |
|--------|------|
| `init()` | once, after the whole weapon context exists |
| `update(dt)` | every tick, whether active or not (timers, passive effects) |
| `canStart()` | before a use starts (for `charged`: before charging starts). Return false to refuse. |
| `attackInfo(opts)` | before `run`: `{ cycleTime = s, hitSlots = n, energyBudget = optional override }` (default from config) |
| `run(atk)` | coroutine body of one use. Yield with the helpers below. Returning ends the use. |
| `interrupt(reason)` | `run` was aborted: `"cancel"` (cancel window), `"uninit"` (weapon put away), `"abort"`, `"error"`. Clean up here. |
| `uninit()` | weapon put away |

Additionally an ability may define **any hook of section 10** except `init`, `update`,
`uninit` (those names are its lifecycle). Hooks are called as `ability:hook(w, ...)` after
all traits, whether or not the ability is running. That is how a secondary reacts to the
weapon's later hits (lightning field: `hitDealt`), observes negated damage (counter:
`damageNegated`) or shapes its own charge (`chargeStart`).

Helpers (`ReAbility.Base`, call from `run` unless noted):

| helper | |
|--------|--|
| `self:wait(seconds, fn)` | wait attack time, scaled by `atk.timeScale` (attack speed stat for basic attacks). `fn(progress, dt)` every tick incl. the first and a last call with progress 1; return true from `fn` to stop early. |
| `self:waitReal(seconds, fn)` | same without scaling |
| `self:waitUntil(fn, timeout)` | yield until `fn(elapsed, dt)` is truthy; returns false on timeout |
| `coroutine.yield()` | one tick |
| `self:stance(name)` / `self:setStance(name, blend)` | ability stance, then weapon stance, or a stance table; `blend` seconds eases into it |
| `self:setCancelable(v)` | open/close the cancel window (section 4) |
| `self:held()` | is this slot's button held (usable anywhere) |
| `self:stat(name)` | weapon stat |
| `self:damage(share)` | damage of one hit worth `share` of this use's cycle damage (section 7). Compute once, not per tick. |
| `self:flatDamage(base)` | damage from a flat level-1 value (secondaries) |
| `self:melee(area, opts)` | live melee hitbox for this tick (6.4) |
| `self:fire(spec)` | spawn projectiles through the pipeline (section 11) |
| `self:playSound(name)`, `self:setAnimationState(type, state, startNew)`, `self:burstParticles(emitter)` | safe animator wrappers (no error when the animation lacks them) |

Minimal examples of each kind.

Basic (one swing):

```lua
local Swing = ReAbility.define("swing", {})
function Swing:run(atk)
  local w = self.weapon
  local windup = self:setStance("windup", 0.04)
  self:wait(math.max(0, windup.duration - atk.preDelay))      -- tap already spent preDelay
  local fire = self:setStance("fire")
  w:updateAim()                                               -- snap the pose before the swoosh
  self:setAnimationState("swoosh", "fire", true)
  self:playSound("fire")
  local opts = { damage = self:damage(1), knockback = 15, knockbackMode = "facing" }
  self:wait(fire.duration, function() self:melee(w:partArea("swoosh"), opts) end)
  self:setCancelable(true)                                    -- recovery can be cancelled
  self:wait(self.config.cycleTime - windup.duration - fire.duration)
end
```

Charged (the core charges; `run` is only the release, forced):

```lua
local Cast = ReAbility.define("cast", {})
function Cast:run(atk)                       -- atk.charge = the charge table, atk.damageMultiplier already x1.2
  self:setStance("cast", 0.04)
  self:fire({ type = "re_refbolt", count = 3, spread = 0.3, damage = self:damage(1 / 3) })
  self:wait(0.2)
end
```

Secondary held with drain, observing negated hits (counter skeleton):

```lua
local Counter = ReAbility.define("counter", {})
function Counter:run(atk)
  local w = self.weapon
  w:setDamageNegation(true)                  -- auto-cleared when run ends for any reason
  self.window, self.countered = self.config.counterWindow, false
  self:waitUntil(function(elapsed, dt)
    w:lockMovement()
    self.window = self.window - dt
    return self.countered or not self:held() or not w:drainEnergy(self.config.drainPerSecond * dt)
  end)
  w:setDamageNegation(false)
  if self.countered then
    w:addEnergy(0.3 * w.energyMax, "counter")
    -- ... the counter hit: self:melee(...) over a few ticks with self:flatDamage(...)
  end
end
function Counter:damageNegated(w, notification)   -- hook; runs for every negated request
  if w.active == self and self.window > 0 and notification.sourceEntityId ~= w.ownerId then self.countered = true end
end
```

Timed self-buff reacting to later hits (lightning field skeleton):

```lua
function Field:run(atk)
  self.fieldAttack = atk                                   -- strikes are attributed to this use
  self.weapon:addStatModifier("lightningfield", { attackSpeed = 0.25 }, 7 * self:stat("secondaryPower"))
  status.addEphemeralEffect("re_lightningfield", 7)        -- movement speed lives in a status effect
  self:waitReal(0.4)
end
function Field:hitDealt(w, hit, atk)                       -- hook
  if hit.noProc or not w:hasStatModifier("lightningfield") then return end
  w:strike({ position = hit.position, damage = w:attackDamage(self.fieldAttack, { base = self.config.baseDamage }),
             atk = self.fieldAttack, tag = "lightning", projectile = "re_lightningstrike" })
end
```

Moving the player: use `mcontroller` directly inside `run` (`setVelocity`,
`setYVelocity`, `controlModifiers`), see `dashslash.lua`. Persistent area effects (ice
field, tentacle): spawn a long-lived projectile through `self:fire` (tick damage =
`pierceCount: -1` + `damageRepeatTimeout` in its config, areas = `statusEffectArea` or a
status effect applied through `sourceData.onHit`); it outlives the ability and the weapon.

## 6. Weapon context `w` (`ReWeapon`)

Hooks receive it as their second argument, abilities as `self.weapon`; `reWeapon` is a
global alias inside the weapon script.

### 6.1 Fields (read-only unless stated)

| field | |
|-------|--|
| `w.uid`, `w.ownerId`, `w.category`, `w.element`, `w.level`, `w.levelMultiplier`, `w.baseDps` | identity |
| `w.cfg` | the `reWeapon` config; `w.combat` = `/re/combat.config` |
| `w.state`, `w.stateTime` | state machine |
| `w.time`, `w.dt` | weapon clock (seconds since draw), tick length |
| `w.input` | `{ primary, secondary, primaryPressed, primaryReleased, secondaryPressed, secondaryReleased, shift, moves, aimPosition }` (after the `input` hook) |
| `w.energy`, `w.energyMax`, `w.ammo`, `w.ammoMax`, `w.secondaryCostValue` | gauges (change through the functions) |
| `w.stats` | effective stats (use `w:stat(name)`) |
| `w.abilities.basic/.charged/.secondary` | ability instances |
| `w.active`, `w.activeAttack`, `w.lastAttack` | running ability / its attack / most recent attack |
| `w.charge` | charge table while charging (10.4), else nil |
| `w.aimAngle`, `w.aimDirection` | arm aim (stance dependent) and facing (-1/1) |
| `w.cursorAngle`, `w.cursorDirection` | angle/direction to the cursor regardless of stance |
| `w.airborne`, `w.airTime`, `w.airChargeUsed`, `w.airFrozen` | air tracking |
| `w.stances`, `w.stance` | weapon stances, current stance |
| `w.traits` | trait manager: `w.traits.instances`, `.byId` |
| `w.sprite`, `w.muzzleOffset` | |

### 6.2 Traits, stats, hooks

| | |
|--|--|
| `w:stat(name)` | effective stat (1 for unknown "mult" stats, 0 for unknown "add" stats) |
| `w:addStatModifier(key, { stat = bonus, ... }, duration)` | temporary bonuses in the same units as trait `stats`; `duration` nil = until removed |
| `w:removeStatModifier(key)`, `w:hasStatModifier(key)` | |
| `w:refreshStats()` | re-aggregate (call after changing what a `modifyStats` hook returns) |
| `w:hasTrait(id)`, `w:trait(id)` | trait instance |
| `w:hook(name, a, b, c, d)` | dispatch a hook yourself (custom hook names are allowed) |

### 6.3 Energy and ammo

| | |
|--|--|
| `w:addEnergy(amount, reason)` -> added | clamps at `energyMax` |
| `w:consumeEnergy(amount, reason)` -> bool | all or nothing |
| `w:drainEnergy(amount, reason)` -> bool | spends up to `amount`; true while energy is left (cost over time while held) |
| `w:setEnergy(value, reason)`, `w:energyFraction()` | |
| `w:secondaryCost()` | current cost after stat and hook |
| `w:addAmmo(n, reason)`, `w:consumeAmmo(n)` -> bool, `w:setAmmo(n, reason)` | |
| `w:dropAmmo(position, amount, params)` | spawn a pickup (section 12) |
| `w:persist(force)` | write energy/ammo to the instance now |

### 6.4 Damage

| | |
|--|--|
| `w:attackDamage(atk, { share = s })` / `{ base = b }` | section 7 |
| `w:meleeDamage(atk, area, opts)` | live melee hitbox for THIS tick; call every tick while live |
| `w:partArea(part, polyName)` | damage poly of an animation part (`"damageArea"`), in item space |
| `w:buildDamageSource(atk, area, opts)` | the function every melee damage source goes through |
| `w:sourceData(atk, extra)` | sourceData table (section 8) |
| `w:strike(opts)` | instant area hit at a world position (procs, chains, explosions) |
| `w:hitStop(seconds)` | |
| `w:newFreeAttack(opts)` | attack instance without an ability (trait procs) |
| `w:setDamageNegation(on)` | holder negates all incoming damage (counter); auto-off when the ability ends |

`meleeDamage` `area`: poly (>= 3 points) or line (2 points). Item space by default (it
rotates with the arm and flips with facing, exactly like vanilla `setItemDamageSources`);
`opts.ownerSpace = true` = relative to the holder's position, not flipped (mirror with
`w.aimDirection`). `opts`:

| key | |
|-----|--|
| `damage` | required, from `attackDamage` (owner `powerMultiplier` is applied inside) |
| `knockback` | number (scaled by the knockback stat) or `{x, y}` |
| `knockbackMode` | `"aim"` (default) / `"facing"` / `"up"` / `"none"` |
| `kind` | damageSourceKind (default `reWeapon.damageSourceKind`) |
| `statusEffects` | vanilla status effect list |
| `timeout` | seconds between repeated hits on one target; default: each target once per attack |
| `group` | string: separate once-per-target group inside one attack (multi-hit sequences) |
| `rayCheck` | default true |
| `scale` | false = ignore the size stat (areas from `w:partArea` are never scaled twice) |
| `sourceData` | extra sourceData fields (`tag`, `noProc`, extra `target` / `onHit` entries) |

`w:strike(opts)`: `position` (required), `damage` (required, without owner power:
divide `hit.damage` by `activeItem.ownerPowerMultiplier()` when deriving it from a hit),
`radius` (blocks, default 1), `atk` (attribute to this attack; default a new `"trait"`
attack), `exclude` (entity id that must not be hit, e.g. the target that triggered it),
`noProc` (default true), `tag`, `element`, `kind` (damageKind), `knockback`, `projectile`
(default `re_strike`; any projectile with a 1-block-radius damage poly works, give it a
visual), `params`.

### 6.5 Movement

| | |
|--|--|
| `w:lockMovement()` | no walking/jumping this tick (call every tick) |
| `w:freezeInAir()` | hang this tick |
| `w:setAirFreeze(bool)` | drop or request the air freeze of the current charge/release |
| `w:setTechLock(bool)` | block techs (stat `activeMovementAbilities`); cleared on uninit |

Do not use `gravityEnabled = false` to hang (zero-g side effects, see movement.md 1.3).

### 6.6 Stances, aim, fire origin

`w:setStance(stance, blend)`: vanilla-compatible stance table: `armRotation`,
`weaponRotation` (degrees), `weaponOffset`, `weaponRotationCenter`, `armAngularVelocity`,
`weaponAngularVelocity`, `twoHanded`, `allowRotate` (arm follows the cursor),
`allowFlip` (default true: facing follows the cursor), `aimAngle`, `frontArmFrame`,
`backArmFrame`, `recoil`, `animationStates`, `playSounds`, `burstParticleEmitters`,
`duration` (read by abilities), `blend`. `w:updateAim()` applies the pose immediately
(call after a `setStance` that must be visible before a swoosh starts).

`w:fireOrigin()` -> `{ position, aimVector, aimAngle, facing, aimPosition, ownerPosition,
blocked }`, cached per tick, after the `fireOrigin` hook. Default position = hand +
`muzzleOffset`; default `aimVector` = from the holder to the cursor (even when the stance
does not rotate the arm). `w:firePosition()`, `w:aimVector(inaccuracy)`,
`w:faceVector({x, y})`. `w:setHeld(false)` hides the weapon and the arm pose (halo /
flying-weapon traits draw it themselves). While not held, `w:burstParticles` and
`w:setParticleEmitterActive(name, true)` do nothing (the animation's emitters sit at the
hand).

`w:setDetached(true)`: the weapon acts on its own away from the holder (autonomous staff):
the holder's facing is no longer driven by the aim and `w:lockMovement` / `w:freezeInAir`
do nothing. Independent of `setHeld`.

`w:claimBody(id, priority)` -> true while trait `id` owns the weapon's body (position,
visibility, fire origin); the highest priority wins (legendary 100, rare 50). A trait that
moves or draws the weapon should stand down while `w.bodyOwner` is set and is not its id.
`w:releaseBody(id)` on uninit.

### 6.7 Animation, timers, messages

`w:playSound(name, loops)`, `w:stopSound(name)`, `w:setAnimationState(type, state,
startNew)`, `w:applyNamedStates({type = state})`, `w:applyGlobalTags({tag = value})`,
`w:burstParticles(emitter)`, `w:setParticleEmitterActive(emitter, bool)`: all safe when
the animation lacks the name. `w:setAnim(name, value, force)` / `w:setDrawData(key, data)`
(section 13). `w:after(seconds, fn)`: one-shot timer on the weapon clock (dropped when the
weapon is put away). `w:recover(seconds, stance)`, `w:abortAbility(reason)`,
`w:interruptCharge(cause)`, `w:syncChargeHud()`, `w:describe()`.

Entity messages answered by the held weapon (send to the holder):

| message | args | returns |
|---------|------|---------|
| `re.weaponState` | | `{ uid, category, state, energy, energyMax, ammo, ammoMax, secondaryCost, charge (0..1 or nil), airFrozen, traits = {ids}, attackCount, lastAttack = { id, kind, ability, hits, damageMultiplier, energyBudget, lastDamage } }` |
| `re.refill` | `energy?`, `ammo?` (default: max) | same table (sandbox / tests) |
| `re.ammoPickup` | `weaponUid`, `amount` | rounds of the pickup used up (section 12) |
| `re.remoteHit` | damage notification | nothing. Sent by the target's damage pipeline for DOT ticks: the engine reports self damage with the target as its own source, so those notifications never reach the attacker's `status.inflictedDamageSince`. The weapon turns it into a normal `hit` (`hitDealt`, `kill`). |
| `re.ammoNeed` | | rounds the held weapon can still take (0: full / no ammo gauge) |

`re.util` (`/scripts/re/util.lua`): `re.config()`, `re.logOnce(key, fmt, ...)`,
`re.try(tag, fn, ...)`, `re.clamp`, `re.lerp(t, a, b)`, `re.approach`, `re.round`,
`re.ease.{linear,inQuad,outQuad,inOutQuad,inCubic,outCubic,outBack}`, `re.vadd/vsub/vmul/
vmag/vnorm/vrotate/vangle`, `re.angleDiff`, `re.copy` (deep), `re.merge(base, over)`,
`re.contains`, `re.append`, `re.targetType(id)`, `re.isEnemy(sourceId, targetId)`,
`re.findEnemies(sourceId, position, radius, { lineOfSight, exclude, max })` (nearest
first), `re.nearestEnemy(...)`.

## 7. Attack instances, damage, energy

Every swing / shot / cast / ability use is an **attack instance** `atk`, created by the
core when an ability starts (`w:newFreeAttack` for trait procs):

```
atk = {
  id,                    -- integer, unique per weapon session; = sourceData.attack
  kind,                  -- "basic" | "charged" | "secondary" | "trait"
  slot,                  -- "primary" (basic, charged) | "secondary"
  ability, abilityRef,   -- ability name / instance
  element, origin,       -- origin = holder position when the attack started
  cycleTime,             -- BASE seconds the attack occupies (charged: charge time + release sequence)
  damageTime,            -- seconds of baseDps one full hit is worth (= cycleTime; melee charged: + chargedReleaseAllowance)
  hitSlots, energyBudget, energyMultiplier, energyHits,
  damageMultiplier,      -- charged: chargedDamageBonus (1.2) * charge.damageMultiplier
  timeScale,             -- basic: 1 / attackSpeed stat; scales self:wait
  hitStop, preDelay, charge, cost,
  hits, kills, projectiles, lastDamage, lastHitTime,
  startTime, ended, endTime, endReason, resolved,
  data = {}              -- free for abilities and traits
}
```

Hooks may change `damageMultiplier`, `energyMultiplier`, `timeScale`, `element`, `data`
in `attackStart` (before the ability computes damage).

Damage (`w:attackDamage`):

```
damage = base * levelMultiplier * atk.damageMultiplier * stat(damage) * slot/kind stats * computeDamage hook
base   = baseDps * atk.cycleTime * share        (self:damage(share))
       | flat                                    (self:flatDamage(flat))
slot/kind stats: primary -> primaryDamage * (basicDamage | chargedDamage);  secondary -> secondaryDamage;  trait -> none
```

`levelMultiplier` = `root.evalFunction("weaponDamageLevelMultiplier", level)`. The owner's
`powerMultiplier` is applied when the damage source / projectile is built. A weapon whose
basic steps each deal `share` 1 over their `cycleTime` has a sustained DPS of exactly
`baseDps`; a charged attack deals `baseDps * (charge.time + cycleTime) * 1.2` split over
its hits by `share`. `cycleTime` is not shortened by speed stats, so attack / charge speed
raise DPS and energy rate as intended.

Energy (DESIGN 3.2): `atk.energyBudget = energyGainRate (5/s) * atk.cycleTime` (0 for
secondaries unless `"energyGain": true`, 0 for trait attacks). The first `hitSlots` hits
of the instance that are not `noProc`, deal damage (or kill) and hit a target type listed
in `energyTargetTypes` (creature, npc, player) each grant
`budget / hitSlots * atk.energyMultiplier * stat(energyGain)` (hook `energyGain` may
change the amount). Declare `hitSlots` as the number of enemy hits a clean use is expected
to land on ONE enemy (3-bolt fan: 2; multi-hit spin with 4 damage ticks: 4). Balance with
`energyMax` and costs, not the rate.

Attacks are remembered for `attackRetention` (15 s) after they end or last hit, so late
projectile hits still find their instance; hits of forgotten / foreign attacks are
delivered with a stub `atk` (`atk.orphan = true`, no energy).

## 8. sourceData and the target-side pipeline

### 8.1 sourceData as built (`w:sourceData(atk, extra)`)

```
sourceData = {
  re = true,
  weapon = "<uid>", attack = <atk.id>,
  kind = atk.kind, slot = atk.slot, ability = atk.ability, element = atk.element,
  origin = {x, y},             -- melee: holder position at attack start; projectiles: their FIRING POINT (spec.position)
  target = { entry, ... },     -- optional: TARGET-side damage modifiers (8.3)
  onHit  = { entry, ... },     -- optional: TARGET-side effects (8.4)
  noProc = true,               -- optional: secondary hit (strike, chain, DOT tick): see below
  exclude = <entityId>,        -- optional: this entity ignores the request completely
  only = <entityId>,           -- optional: every OTHER entity ignores the request (targeted chain hits)
  tag = "<short string>",      -- optional: free marker, comes back as hit.tag
  dot = true                   -- set by the pipeline on DOT ticks
}
```

`target` / `onHit` come from the weapon's traits (their declarative `target` / `onHit`
lists, filtered by `when`), then `extra`, then the `sourceData` hook. Built once per
(attack, `extra` table) and cached: pass the same `extra` table every tick.

`noProc` marks hits that are consequences of other hits. They carry no trait `target` /
`onHit` entries (unless an entry says `"when": { "proc": false }`), grant no energy, drop
no ammo, and trait `hitDealt` hooks must ignore them (`if hit.noProc then return end`) or
chains will chain forever.

### 8.2 What `damagepipeline.lua` does

It is appended to every status controller and wraps `applyDamageRequest`, `update`,
`init`. For a request **without** `sourceData.re` it does exactly two cheap things:

1. stat `reNegateDamage` > 0 (any damage type except `Status`): the request is swallowed;
2. stat `reDamageTaken` (additive fraction, default 0): damage is multiplied by
   `max(0, 1 + reDamageTaken)`.

For a re-weapon request it additionally: honours `exclude`; multiplies the damage by
`max(0, 1 + reDamageTaken + reDamageTaken_<element>)` and by every `target` entry; calls
the entity's own `applyDamageRequest`; adds fields to the returned notifications; runs the
`onHit` entries if the entity produced at least one notification.

Notification fields (top level, as DESIGN 3.3; read them through `hit` on the source side):

```
sourceData          trimmed: { re, weapon, attack, kind, slot, ability, element, noProc, dot, tag }
killed              the hit took the last health
targetHealthBefore, targetMaxHealth
targetType          "creature" (monster) | "npc" | "player" | "other"
boss                see below
negated             false
targetMultiplier    product of everything the pipeline applied
```

A negated request (stat `reNegateDamage`) still returns one notification so both sides see
it: `damageDealt = 0, healthLost = 0, negated = true, hitType = "ShieldHit",
damageSourceKind = "shield"` (block effect instead of a "0"), plus `negatedDamage`,
`negatedDamageType`, `negatedDamageSourceKind`, and the trimmed `sourceData` when the
attacker was a re-weapon. The defender's weapon gets it as the `damageNegated` hook, the
attacker's as `hitNegated`.

Target-side stats any status effect / ability may set (through stat modifiers on the
target): `reDamageTaken`, `reDamageTaken_<element>` (ice field: `reDamageTaken_ice` 0.35),
`reNegateDamage`, `reBoss`, `reSlow` (with the `re_slow` effect).

**Boss detection** (`reTarget.isBoss()`): stat `reBoss` > 0, or status property `reBoss`
== true, or a monster whose `monsterClass` is in `/re/combat.config:boss.monsterClasses`
(`["boss"]`: all vanilla bosses). Give custom bosses the stat or the property.

### 8.3 `target` entries (damage modifiers)

`{ "type": ..., ...params, "when": {...}? }`; the handler returns a multiplier.

| type | params | multiplier |
|------|--------|-----------|
| `targetType` | `is` (`"creature"`/`"npc"`/`"player"`/`"other"` or a list), `multiplier` | if it matches |
| `targetHealth` | `above`, `below` (fractions of max health before the hit), `multiplier` | at max HP: `above: 0.999` |
| `distance` | `base`, `perBlock`, `start`, `min` (0), `max` | `1 + clamp(base + perBlock * max(0, dist - start), min, max)`, dist from `origin` |
| `stat` | `stat`, `above`, `below`, `multiplier` | if the target's stat is in range |
| `weakness` | `element` (default: attack element), `multiplier` | if `<element>Resistance` < 0 |
| `boss` / `notBoss` | `multiplier` | |

Examples: close range `{ "type":"distance", "base":0.5, "perBlock":-0.05, "max":0.5 }`,
far `{ "type":"distance", "perBlock":0.02, "start":20, "max":0.4 }`, creatures
`{ "type":"targetType", "is":"creature", "multiplier":1.4 }`.

### 8.4 `onHit` entries (effects)

| type | params |
|------|--------|
| `statusEffect` | `effect` (name or list), `duration`, `cooldown` (internal, per target), `firstHit` (only the first hit of this weapon on this target), `bossImmune`, `chance`, `targetTypes` |
| `stack` | `id`, `max`, `duration` (all stacks vanish this long after the last hit), `interval` (min seconds between gains), `bossImmune`, `firstHit`, `stats` (`{ stat = amountPerStack }`, applied as value modifiers in the persistent effect category `re_stacks`), `effect` (status effect re-applied for `duration` on every hit) |
| `dot` | `fraction` (of the damage this hit dealt), `duration`, `interval` (0.5), `damageKind`, `bossImmune`, `tag`. Every application is its own DOT (stacks). Ticks are `IgnoresDef` self damage attributed to the attacker, with `noProc`, `dot`. |

Spec traits with these: vulnerability `{ "type":"stack", "id":"vuln", "max":10,
"duration":5, "stats":{ "reDamageTaken":0.03 } }`; slow `{ "type":"stack", "id":"slow",
"max":3, "interval":1, "duration":2, "bossImmune":true, "stats":{ "reSlow":0.2 },
"effect":"re_slow" }`; freeze `{ "type":"statusEffect", "effect":"re_freeze",
"duration":0.5, "cooldown":2, "bossImmune":true }`; fear `{ "type":"statusEffect",
"effect":"re_fear", "duration":2, "firstHit":true }`; DOT `{ "type":"dot",
"fraction":0.3, "duration":5 }`. The status effects themselves (`re_freeze`, `re_fear`,
marks with light) are ordinary status effects written by whoever needs them.

`when` (source-side filter, stripped before sending): `{ "slot": "primary"|"secondary",
"kind": "basic" | [list], "proc": false }`.

### 8.5 Custom target handlers

A trait lists `"targetScript": "/re/traits/<id>.target.lua"`. The pipeline loads it (once
per status controller, on demand, only when an entry with an unknown `type` names it in
`script`; the trait manager fills `script` in automatically for the trait's entries). Only
scripts listed by some `.retrait` `targetScript` or in
`/re/statushooks.config:targetScripts` are ever loaded. Inside, **only register handlers**:

```lua
reTarget.modifier("my_mod", function(entry, ctx) return 1.25 end)
reTarget.effect("my_effect", function(entry, ctx, result) ... end)
```

never define globals (`init`, `update`, `applyDamageRequest` belong to the entity).

`ctx` = `{ request (the damageRequest, mutable), sourceData, sourceId, targetId,
targetType, boss, healthBefore, maxHealth, healthFraction, element, firstHit, multiplier,
state (scratch table persisting for this entity) }`; `result` = `{ damage, healthLost,
killed, notifications }`. Helpers: `reTarget.distance(ctx)`, `reTarget.isBoss()`,
`reTarget.targetType()`, `reTarget.cooldown(key, seconds)` (true when ready, starts it),
`reTarget.addTicker(id, function(dt) return keepRunning end)`. The whole target API of the
entity is available (`status`, `mcontroller`, `world`, `entity`). Remember: monsters tick
their primary script every 5 ticks (tickers get the real `dt`); per-tick movement control
belongs in a status effect.

### 8.6 Source side: `hit` records

`hits.lua` polls `status.inflictedDamageSince`, keeps notifications whose
`sourceData.weapon` is this weapon's uid and builds:

```
hit = { targetId, position, damage (damageDealt), healthLost, killed, negated, targetType, boss,
        healthBefore, maxHealth, multiplier, attackId, kind, slot, ability, element, noProc, dot, tag,
        damageSourceKind, notification, attack (= atk), energyGained }
```

Only the held weapon polls: hits of projectiles that land after the weapon was put away
are lost for energy and hooks.

## 9. Traits

### 9.1 `.retrait` file

```jsonc
{
  "id" : "re_chain",                         // unique; file /re/traits/re_chain.retrait
  "name" : "Chain Reaction",
  "description" : "Attacks chain to nearby targets for 50% of the damage.",
  "rarity" : "uncommon",                     // common | uncommon | rare | legendary
  "categories" : ["melee", "staff", "gun"],  // weapon categories it may be put on
  "icon" : "/re/traits/icons/re_chain.png",  // optional (cards / bench)
  "hidden" : false,                          // true: never rolled by random cards
  "stats" : { "primaryDamage" : 0.3 },       // declarative bonuses (9.2)
  "target" : [ ],                            // declarative target modifiers (8.3)
  "onHit" : [ ],                             // declarative on-hit effects (8.4)
  "script" : "/re/traits/re_chain.lua",              // weapon-side hooks (section 10)
  "targetScript" : "/re/traits/re_chain.target.lua", // custom target handlers (8.5)
  "animationScript" : "/re/traits/re_chain.draw.lua",// draw handler (section 13), key = id
  "config" : { }                             // free; self.config in every script of the trait
}
```

A weapon stores `reTraits : [ { id, source } ]` with `source` = `inherent` | `random` |
`bound`. Rules (enforced by `reTraits.validate`, invalid entries are dropped with a
warning, never an error): max `maxTraits` (4), max `maxLegendary` (1) legendary, no
duplicates, category must match.

### 9.2 Stats

Values are bonuses that are **summed** over all traits and stat modifiers: "mult" stats
become `max(0, 1 + sum)` (`0.3` = +30%, `-0.5` = -50%), "add" stats the plain sum. Unknown
names are "add" stats (invent your own, read with `w:stat`).

| stat | type | applied by the core to |
|------|------|------------------------|
| `damage` | mult | every `attackDamage` |
| `primaryDamage`, `basicDamage`, `chargedDamage`, `secondaryDamage` | mult | by slot / kind |
| `secondaryPower` | mult | nothing: the **effect scale** of secondaries. Abilities multiply their non-damage magnitudes by it (see below) |
| `secondaryCost` | mult | secondary energy cost |
| `knockback` | mult | melee knockback (numbers and `{x, y}` vectors), projectile knockback |
| `energyGain`, `energyMax`, `ammoMax` | mult | |
| `size` | mult | melee damage areas, weapon transformation groups (a group with `"offset": "muzzle"` and the fire origin move out with the scaled sprite), projectile `scale` |
| `attackSpeed` | mult | `atk.timeScale` of basic attacks (everything timed with `self:wait`) |
| `chargeSpeed` | mult | charge duration = `charge.time / chargeSpeed` |
| `projectileSpeed`, `projectileLifetime` | mult | pipeline |
| `pierce`, `bounces` | add | pipeline |
| `chargeDamageTaken` | add | holder's `reDamageTaken` while charging (`-0.5` = -50%) |
| `chargeUninterruptible` | add | > 0: damage does not interrupt charging |

**Secondary authors: honour `secondaryPower`.** The trait `cheap_secondary` ("costs 50% less
energy, 35% less damage, all effects reduced by 35%") sets it to 0.65, and other traits may
raise it. The core applies `secondaryCost` and `secondaryDamage` for you, but only the
ability knows what its "effects" are. Read it once per use (`local power =
self:stat("secondaryPower")`, default 1) and multiply every non-damage magnitude of the
ability with it: effect / buff / field durations, radii and ranges of areas, dash distance
or speed, slow / vulnerability / stat-buff strengths, healing and shield amounts, number of
projectiles or ticks where that is the effect (round, minimum 1). Do not scale: damage
(already scaled by `secondaryDamage`), the energy cost, cast / wind-up times, cooldowns.
Status effects that carry a strength take it as a parameter or through a stat set next to
them. `dashslash.lua` scales its dash speed this way.

Spec examples: "Attack / Charging Speed +40%" = `{ "attackSpeed": 0.4, "chargeSpeed": 0.4 }`;
"secondary costs 50% less, 35% less damage and effects" = `{ "secondaryCost": -0.5,
"secondaryDamage": -0.35, "secondaryPower": -0.35 }`; "bounce 3 times, penetration +1" =
`{ "bounces": 3, "pierce": 1 }`.

### 9.3 Scripts

```lua
-- /re/traits/re_leech.lua  (weapon context)
reTraits.define("re_leech", {
  hitDealt = function(self, w, hit, atk)
    if hit.noProc then return end
    status.modifyResource("health", hit.damage * self.config.fraction)
  end
})
```

`self` is the trait instance of this weapon: `{ id, def, config, source, weapon, state = {} }`.
Keep per-weapon state in `self.state` (or any field of `self`); it lives as long as the
weapon is held and is recreated when the weapon is drawn again, so anything that must
survive goes into the item (`activeItem.setInstanceValue`) or a status property. Extra
functions you put in the table are reachable as `self:method()`. One script may define
several ids.

### 9.4 `reTraits` API (any context with `root`)

`reTraits.registry()` (id -> def), `reTraits.get(id)`, `reTraits.list(category?)`
(sorted by rarity then id), `reTraits.rarityColor(rarity)`, `reTraits.coloredName(id)`,
`reTraits.ofItem(itemDescriptor)` (its trait list), `reTraits.itemCategory(descriptor)`,
`reTraits.validate(category, list)` -> cleaned, problems,
`reTraits.canAdd(category, list, id, replaceIndex?)` -> ok, reason (`unknown`, `category`,
`duplicate`, `full`, `legendary`), `reTraits.candidates(category, list, replaceIndex?)`
(ids that can be added; skips `hidden`), `reTraits.randomCandidate(...)` (weighted by
`rarityWeights`), `reTraits.aggregateStats(listOfStatTables)`, `reTraits.statType(name)`.
To change a weapon's traits (cards, extractor, bench): edit `parameters.reTraits` of the
item descriptor and re-create the item (so the build script refreshes the tooltip); the
weapon re-reads the list when it is next initialised.

### 9.5 Universal traits (SPEC "Traits for all weapons include")

Implemented in `/re/traits/<id>.retrait` (+ `.lua`, `.target.lua`, `.draw.lua`), icons in
`/re/traits/icons/` (`generate_icons.py`), status effects in `/stats/effects/re/traits/`.
All are valid for melee, staff and gun.

| rarity | ids |
|--------|-----|
| common | `primary_damage`, `secondary_damage`, `knockback`, `energy_gain`, `energy_limit`, `size`, `attack_speed`, `creature_damage`, `npc_damage`, `anti_fire`, `anti_ice`, `anti_electric`, `anti_poison`, `full_hp_damage`, `low_hp_damage` |
| uncommon | `leech_life`, `max_hp_strike`, `kill_heal`, `kill_shield`, `hit_shield`, `hurt_energy`, `still_energy`, `calm_energy`, `energy_burn`, `dot`, `chain`, `light`, `mark`, `vulnerability`, `cheap_secondary` |
| rare | `fear`, `slow`, `freeze` |

Decisions the spec left open (each `.retrait` / script header has the details):

- `anti_<element>`: +50% damage against targets whose `<element>Resistance` stat is
  positive (vanilla elemental monsters and guardians resist their own element by 0.5).
- Shields (`kill_shield`, `hit_shield`, helper `/re/traits/shield.lua`: `reShield.grant(
  fraction, cap)`) fill the vanilla `damageAbsorption` resource (players only). One pool;
  a grant never raises it above its own cap (20% / 50% of max health). No timer. Visual:
  status effect `re_trait_shield`.
- `energy_burn`: at attack start, cost = 50% of `energyBudget * energyMultiplier *
  stat(energyGain)`; if the weapon has it, it is spent and `atk.damageMultiplier` x1.5
  (`atk.data.energyBurn` = cost). Hits still grant their normal energy.
- `still_energy` / `calm_energy`: +5 at the end of every full second standing still
  (speed < 0.5) / with the weapon in state `idle`.
- `leech_life` heals 1% of `hit.healthLost` of every hit (DOT ticks and chain hits too).
- `chain`: each direct hit arcs to the 3 nearest other enemies within 8 blocks (line of
  sight from the target) for 50% of `hit.damage`, as `noProc` strikes with
  `sourceData.only`; arcs drawn by `chain.draw.lua`.
- `fear` (`re_trait_fear`) and `freeze` (`re_trait_freeze`) stop monster / NPC AI with the
  vanilla `stunned` resource and steer with the status effect's own movement controls
  (every script component holds its own control set). `fear` uses its own target handler
  (`trait_fear`): first DIRECT hit per weapon and enemy, monsters and NPCs, bosses immune.

## 10. Hooks

Signature: `hook(self, w, ...)`. Receivers: the weapon's traits in list order, then its
abilities (basic, charged, secondary). Every call is `pcall`ed; an error is logged once
per distinct message and never stops the weapon. All run in the **weapon script** context.
Most hooks receive a mutable table: change its fields, return nothing.

### 10.1 Lifecycle and input

| hook | args | when / what you may change |
|------|------|----------------------------|
| `init` | | after abilities are created, before the first tick (traits only) |
| `update` | `dt` | every tick, before the state machine (traits only) |
| `uninit` | | weapon put away: clear draw data, persistent effects (traits only) |
| `modifyStats` | `stats` | after aggregation: adjust effective values (`stats.energyMax = stats.energyMax * 5`) |
| `input` | `input` | every tick before edges are computed: overwrite `input.primary`, `input.secondary`, `input.aimPosition` to drive the state machine (autonomous weapon) or the aim (auto-aim) |
| `stateChanged` | `old, new` | |
| `fireOrigin` | `o` | once per tick when someone asks: change `o.position`, `o.aimVector`, `o.blocked` (flying weapon, halo, autonomous staff) |

### 10.2 Attacks and damage

| hook | args | |
|------|------|--|
| `attackStart` | `atk` | attack instance created, before the ability runs: change `atk.damageMultiplier`, `atk.energyMultiplier`, `atk.timeScale`, `atk.element` |
| `secondaryStart` | `atk` | after `attackStart` for secondaries |
| `secondaryCost` | `info { cost, base, ability }` | change `info.cost` |
| `secondaryDenied` | `cost` | not enough energy |
| `computeDamage` | `d { atk, base, multiplier }` | every `attackDamage` call: change `d.multiplier` (source-side conditions: holder health, ...) |
| `sourceData` | `sd, atk` | sourceData being built: append to `sd.target` / `sd.onHit`, set fields |
| `damageSource` | `ds, atk` | every melee damage source, every tick it is live: `ds.damage`, `ds.knockback`, `ds.poly` / `ds.line`, `ds.damageSourceKind`, `ds.statusEffects`. Keep it cheap. |
| `attackEnd` | `atk` | ability coroutine ended (`atk.endReason` nil = natural) |
| `attackResolved` | `atk` | `attackResolveDelay` (0.2 s) after the end, once: `atk.hits` is now reliable for melee ("did it miss?"). Projectiles may still be flying. |

### 10.3 Hits, energy, defence

| hook | args | |
|------|------|--|
| `hitDealt` | `hit, atk` | every confirmed hit of this weapon (incl. `noProc` hits: check the flag) |
| `kill` | `hit, atk` | after `hitDealt` when `hit.killed` |
| `hitNegated` | `hit, atk` | the target negated our hit |
| `energyGain` | `g { amount, hit, atk }` | energy about to be granted for a hit |
| `energyChanged` | `old, new, reason` | reasons: `hit`, `secondary`, `drain`, `spend`, `gain`, `refill`, `max`, yours |
| `ammoChanged` | `old, new, reason` | |
| `ammoDrop` | `info { position, amount, hit, atk }` | pickup about to drop; `amount = 0` cancels |
| `ammoPickup` | `info { uid, amount, accept }` | pickup arriving |
| `damageTaken` | `notification` | holder took damage |
| `damageNegated` | `notification` | a request against the holder was negated (`reNegateDamage`) |

### 10.4 Charging

The charge table `c`: `{ ability, baseDuration, duration (after chargeSpeed), time,
progress (0..1), overTime (seconds held beyond full), full, lockMovement, interruptible,
airFreeze, allowSecondary, damageMultiplier, allow, config }`.

| hook | args | |
|------|------|--|
| `chargeStart` | `c` | set `c.time` (stored charge), `c.duration`, `c.lockMovement`, `c.interruptible`, `c.airFreeze`, `c.allowSecondary` (a secondary press cancels the charge and fires) |
| `chargeUpdate` | `c, dt` | every charging tick (after changing `c.time` / `c.duration` here call `w:syncChargeHud()`) |
| `chargeFull` | `c` | once when progress reaches 1 |
| `chargeInterrupt` | `c, info { cause, notification, prevent }` | set `info.prevent = true` to keep charging |
| `chargeRelease` | `c` | button released: `c.allow` (default `c.full`) decides whether the charged attack fires, `c.damageMultiplier` (default 1) scales it. Partial charge: `c.allow = true; c.damageMultiplier = c.progress`. Over-charge: `c.damageMultiplier = 1 + bonus(c.overTime)`. |
| `chargeEnd` | `c, reason` | `release` / `cancel` / `interrupt` / `abort` (store the charge here) |

### 10.5 Projectiles (section 11)

| hook | args | |
|------|------|--|
| `modifyProjectile` | `spec, atk` | once per `fire` call, before count/spread expansion |
| `expandProjectiles` | `specs, atk` | the expanded list (one spec per projectile): add, remove, replace |
| `projectileSpawned` | `entityId, spec, atk` | |

### 10.6 Which hook for which spec trait

| trait | how |
|-------|-----|
| stat traits, speed, pierce, bounces, lifetime | `stats` |
| vs creatures / NPCs, enemy at max HP, anti-element, near / far | `target` entries |
| DOT, mark + light, vulnerability stacks, fear, slow, freeze | `onHit` entries (+ a status effect) |
| damage at full HP / below 15% HP (holder) | `computeDamage` |
| leech, heal on kill, shields (`damageAbsorption` resource) | `hitDealt` / `kill` |
| energy on damage taken / standing still / not attacking | `damageTaken` / `update` (+ `w.state == "idle"`, `mcontroller.velocity()`) |
| primary attacks trade 50% energy for +50% damage | `attackStart`: `atk.energyMultiplier`, `atk.damageMultiplier` |
| chain hits, on-hit explosion | `hitDealt` + `re.findEnemies` + `w:strike({ exclude = hit.targetId })` |
| light on attacks / projectiles | `modifyProjectile` (`spec.lightColor`: the pipeline emits it as a per-tick `light` periodic action, the engine ignores a `lightColor` parameter), draw handler `env.addLight` |
| secondary -50% cost ... | `stats` (`secondaryCost`, `secondaryDamage`, `secondaryPower`) |
| homing to mouse / enemy, redirect on hit | `modifyProjectile`: append to `spec.behaviors` |
| fire again after 0.2 s, shotgun arc | `expandProjectiles` (`delay`, rotate `aimVector`, scale `damage`) |
| flying weapon | `update` (move it, `world.lineTileCollisionPoint`), `fireOrigin`, `w:setHeld(false)`, draw handler |
| auto-aim | `input` (`input.aimPosition`), `stats` |
| partial / over-charge, stored charge, uninterruptible, damage taken while charging | `chargeRelease`, `chargeStart` + `chargeEnd`, `stats` |
| orbiting swords | `update` (respawn), `attackResolved` (`atk.hits == 0`, enemy near `w.input.aimPosition`), `reProjectiles.fire` / `w:strike`, draw handler |
| halo of 5 copies | `init` (`w:setHeld(false)`), `modifyStats` (`energyMax`), `expandProjectiles` (5 origins at 25%, one random for `atk.slot == "secondary"`), `fireOrigin`, draw handler |
| autonomous staff | `input` (synthesise `primary`, aim), `chargeStart` (`lockMovement`, `airFreeze`, `interruptible` off, `allowSecondary` on), `fireOrigin`, `w:setHeld(false)`, draw handler |

## 11. Projectile pipeline

`reProjectiles.fire(w, spec)` (`self:fire(spec)` in abilities) -> list of entity ids spawned
immediately. Every projectile of a re-weapon goes through it.

```
spec = {
  type,                -- projectile type (required)
  damage,              -- per projectile, from attackDamage (owner power is passed as powerMultiplier)
  atk,                 -- attack instance (default: the running ability's; else a new "trait" attack)
  position, aimVector, -- default: w:fireOrigin()
  count = 1, spread = 0,     -- spread: total arc in radians across `count`
  inaccuracy = 0,            -- random angle per projectile (radians, gaussian)
  speed, timeToLive,         -- number or {min, max}; nil = the type's own
  speedMultiplier, lifetimeMultiplier,
  pierce = 0,                -- ADDED to the type's pierceCount (ignored if the type pierces infinitely)
  pierceCount,               -- absolute override
  bounces = 0,               -- ADDED to the type's bounces (movement settings are made bouncy)
  scale = 1, knockback, statusEffects, lightColor,
  trackSource = false,
  delay = 0,                 -- seconds; position and direction are frozen when fire() is called
  params = {},               -- extra projectile parameters
  sourceData = {},           -- extra sourceData fields (tag, extra target/onHit, ...); do not mutate after fire, replace
  noProc = false,
  behaviors = { {type=...}, ... }, behaviorScripts = { "/path.lua" },   -- section 11.2
  applyStats = true,         -- false: ignore projectile stats (speed, lifetime, pierce, bounces, size, knockback)
  noHooks = false            -- true: no trait hooks (used by w:strike)
  -- conventions read by the projectile traits (set them in an ability's spec when needed):
  -- noDuplicate = true: never multiplied by re_echo_shot / re_triple_shot (persistent fields, summons)
  -- noHoming = true: gets no homing / redirect behaviour from traits
}
```

Order inside `fire`: defaults -> stats (`projectileSpeed`, `projectileLifetime`, `pierce`,
`bounces`, `size`) -> hook `modifyProjectile(spec, atk)` -> expansion into one spec per
projectile (`count` / `spread` / `inaccuracy`; each gets `index`) -> hook
`expandProjectiles(specs, atk)` -> spawn (or `w:after(delay)`) -> hook `projectileSpawned`.
Use `reProjectiles.copySpec(spec)` to duplicate a spec in `expandProjectiles`.
`reProjectiles.spawn(w, spec)` spawns one resolved spec; `reProjectiles.config(type)` is
the cached projectile config.

The pipeline sets these projectile parameters: `power`, `powerMultiplier`, `speed`,
`timeToLive`, `pierceCount`, `bounces` (+ `movementSettings.bounceFactor`), `scale`,
`knockback`, `damageSourceData`, `reProjectile` (behaviours, appended to the type's own).

### 11.1 Projectile config rules

- Every re-weapon projectile runs the behaviour script, even if it uses no behaviour
  itself, so traits can add homing etc.:
  `"scripts" : ["/projectiles/re/reprojectile.lua"], "scriptDelta" : 1`.
- Declare `"pierceCount"` explicitly (`0` = stop at the first enemy) so pierce traits can
  add to it; `-1` for tick-damage clouds together with `"damageRepeatTimeout"`.
- Finite range: `speed * timeToLive` (or the `maxRange` behaviour). Staves are mid-range.
- Trails and other visuals: `periodicActions` / `emitters` in the config (script
  `processAction` is not networked).
- Child projectiles (`actionOnReap`) inherit `damageSourceData` and scale (engine.md 3.4),
  so an explosion is a hit of the same attack: it procs traits and counts toward the
  attack's hit slots. For an explosion that must not proc (`noProc`), spawn it from the
  weapon with `w:strike` in `hitDealt` instead of an `actionOnReap`.

### 11.2 Projectile behaviours (`/projectiles/re/reprojectile.lua`)

From the type's config `"reProjectile": { "behaviors": [...], "scripts": [...] }` and/or
`spec.behaviors` / `spec.behaviorScripts`.

| type | params | |
|------|--------|--|
| `homing` | `target` `"aim"` / `"enemy"`, `turnRate` (rad/s, 6), `range` (25), `delay`, `duration`, `stopDistance` (1.5) | `aim`: turns toward the owner's cursor, read inside the projectile with `world.entityAimPosition(owner)` (works for players on every machine; no weapon-to-projectile traffic), stops homing on arrival. `enemy`: nearest damageable enemy in line of sight, re-picked every 0.15 s. Keeps its speed. |
| `decelerate` | `delay`, `time` (0.6), `toSpeed` (0), `explode` (true), `ease` | slows down, then dies (its `actionOnReap` is the explosion): flare bomb |
| `redirectOnHit` | `range` (20), `speed` | after a hit it survives (needs pierces left) it turns to the nearest enemy not hit yet |
| `maxRange` | `range` | dies after travelling that far |

More behaviours in `/projectiles/re/staff/re_staffbehaviors.lua` (list it in `scripts` /
`behaviorScripts`; written for the test staves, not staff specific):

| type | params | |
|------|--------|--|
| `grow` | `from` (0.1), `to` (1), `time` (0.4, or `"life"` = the time to live), `delay`, `ease` | multiplies the spawn scale: sprite, damage poly and collision poly grow together (icicle wave, ember ring, ice field) |
| `fieldEffect` | `effect` (name or list), `radius` (blocks at scale 1), `interval` (0.2), `duration` (0.5), `lineOfSight` | keeps a status effect on every enemy of the owner inside `radius * scale` (ice field) |
| `anchor` | | pins a zero-speed projectile to its spawn point (zones, eruptions) |

Custom behaviour (in a script listed in `scripts` / `behaviorScripts`):

```lua
reBehavior("wobble", {
  init = function(b) b.phase = 0 end,                      -- b = { config = entry, owner = entityId, age, ...yours }
  update = function(b, dt) ... mcontroller / projectile ... end,
  hit = function(b, entityId, damageRequest) end,         -- engine.md 3.5
  bounce = function(b) end,
  destroy = function(b) end
})
```

Tick damage (hurricane) needs no behaviour: `pierceCount: -1`, `damageRepeatTimeout: 0.25`
and low `speed` in the config; set `hitSlots` to the number of ticks that should pay energy.

## 12. Pickup protocol (guns)

Files: `/projectiles/re/reammopickup.lua`, `ammopickup/re_ammopickup.projectile` (sprite:
`ammopickup/generate_ammopickup.py`), tuning `/re/combat.config:pickup`.

- A weapon with `ammoMax > 0` drops a pickup on every primary, non-`noProc`, damaging hit
  on an enemy (`energyTargetTypes`), at `hit.position`, at most `ammoDrop.maxPerAttack`
  (default `hitSlots`) per attack instance, `ammoDrop.amount` (1) rounds each. Tile hits
  produce no notification, so they drop nothing. Hook `ammoDrop` can change or cancel it
  (`gunfire.lua` uses it for its `ammoReturn` rules: bundles, pellet thresholds, kill bonus).
- `w:dropAmmo(position, amount, params)` spawns projectile `re_ammopickup` (or
  `reWeapon.ammoPickup`) with parameters `reOwner` (holder entity id), `reWeapon` (uid),
  `reAmount`. It is mastered where the weapon script runs. Optional parameters: `reNoPop`
  (spawn at rest), `reLifetime` (seconds).
- Life of a pickup: it **pops** out of the hit position in a small arc (biased toward its
  owner), collides with blocks and platforms, settles and **rests** (no rolling), pulsing
  and twinkling. While its owner is within `magnetRadius` (6) it asks the owner's held
  re-weapon **`"re.ammoNeed"`** every `needInterval`; when the answer is > 0 (and it is
  older than `armTime`) it becomes a **magnet**: ghost flight through terrain, homing on
  the owner with rising speed. Within `pickupRadius` (1.1) it sends
  **`"re.ammoPickup"(weaponUid, amount)`** to the owner.
- The owner's held re-weapon answers with the **rounds used up**: all of them, some (a
  merged stack that does not fit: the pickup keeps the rest and drops back) or `0` (full,
  hook `ammoPickup` veto). No held re-weapon = no answer = refused.
- **Whose ammo**: the gun the owner is HOLDING when the pickup arrives is restored,
  whichever gun dropped it (the uid is informational, for hooks). With no gun in hand, or
  a full one, pickups stay on the ground and wait: they never fly at a player who cannot
  use them.
- Collected: flash + the weapon's `ammoPickup` sound. Expiry after `lifetime` (20 s): the
  sprite's winddown frames fade it out.
- **Cap**: at most `maxPerOwner` (12) pickups per owner within `capRadius`. A pickup born
  over the cap merges into the nearest sibling (`"re.pickupAbsorb"(amount)`): no round is
  lost, the stack grows a little (`stackScale`) and its lifetime restarts.
- Pickup messages (tests, abilities): `"re.pickupInfo"` -> `{ owner, weapon, amount, age,
  state }` (`pop` / `rest` / `magnet` / `stuck` / `dead`); `"re.pickupRecall"(ownerId)`:
  for `recallTime` seconds it flies to its owner from any distance, needed or not
  (`abilities/gun/magrecall.lua`).
- A different-looking pickup = a new projectile with the same script; other pickup kinds
  (energy orbs) can reuse the pattern with their own message.

## 13. Drawing and HUD (client)

The master weapon script publishes data with scripted animation parameters; every client's
animation script reads them. Core parameters: `reEnergy`, `reEnergyMax`, `reCost`,
`reAmmo`, `reAmmoMax`, `reDeny` (counter), `reBusy`, `reCharge` (`{ seq, state, progress,
duration, over }`: the client interpolates the bar locally, so nothing is sent per tick).

HUD (`reweaponanimation.lua`, world space, layer `Overlay`, anchored to the holder and
snapped to world pixels; layout and colours in `/re/combat.config:hud`):

- charge bar beneath the holder: eased appearance, fill colour ramps, white pop and
  breathing glow at full, expand-and-fade on release, red decaying shake on interrupt,
  quick fade on cancel. Shown for every player (it telegraphs).
- energy gauge under it (local player only): eased value with a white gain / red spend
  trail, notch at the secondary cost, diamond that lights and pulses when the secondary
  becomes affordable, shake + red tint when it was refused.
- ammo: pips up to 16 rounds (pop on pickup), rows of one tick per round up to 60 (two rows
  to 40, then three), a bar beyond. An empty gun blinks red.
- gauges dim to 55% after `idleFadeDelay` idle and fade out completely when idle with full
  energy and ammo.

Sprites: `/items/active/reweapons/hud/`, regenerate with `generate_hud.py`.

Draw handlers (traits: `animationScript` in the `.retrait`, key = trait id; abilities:
`animationScript` in the ability config, key = ability type):

```lua
-- weapon side
w:setDrawData("re_orbit", { count = 3, phase = 1.2 })     -- nil removes; send on change, not per tick

-- /re/traits/re_orbit.draw.lua  (animation script context)
reDraw.define("re_orbit", {
  init = function(self, env) self.angle = 0 end,           -- self.config = trait config / ability config
  update = function(self, env, data, dt)                   -- every frame; data may be nil
    if not data then return end
    self.angle = self.angle + dt * 3                        -- animate locally
    env.addDrawable({ image = env.sprite, position = {env.ownerPosition[1], env.ownerPosition[2] + 3},
                      rotation = self.angle, centered = true }, "Player+1")
    env.addLight({ position = env.ownerPosition, color = {80, 80, 40} })
  end
})
```

`env`: `time`, `dt`, `isLocal` (holder is this client's player), `ownerPosition`,
`aimPosition`, `facing`, `armAngle`, `category`, `sprite` (weapon image path),
`addDrawable(drawable, layer)` (world coordinates; image drawables are scaled to world
pixels; layer e.g. `"Player-1"`, `"Player+1"`, `"Overlay"`), `addLight(light)`,
`spawnParticle(config, position)`, `playAudio(sound, loops, volume)`,
`handPosition(offset)`, `param(name, default)` (any scripted animation parameter).
Drawables and lights are cleared every frame: add them every frame. Use integer colour
components. Send state, not frames: the handler animates with its own clock.

Hiding the held weapon: `w:setHeld(false)` (weapon side), then draw `env.sprite` yourself.

## 14. Conventions and walkthroughs

Responsiveness rules:

- Visible reaction on the press tick (stance change, sound), damage frames early, recovery
  cancelable. Use `atk.preDelay` in basic attacks of basic+charged weapons.
- Time everything with `self:wait` (scales with attack speed) except effect durations.
- Never block the state machine with long non-cancelable tails; set `self.recovery` or a
  cancel window instead.
- No per-tick allocations in hooks that run per tick (`update`, `damageSource`, `input`):
  reuse tables, cache `opts`, compute damage once per use.
- Scripted animation parameters and instance values are networked / persisted: write on
  change only.
- Guard everything optional (`animator.hasSound`, the safe wrappers); never assume
  `player` exists.
- Always clean up in `interrupt` and `uninit`: persistent effects, looping sounds, draw
  data. `w:setDamageNegation`, the charge lock and the tech lock clean themselves up.

Add a weapon:

1. Copy `ref/re_ref_<category>.activeitem` to `test/<category>/<name>.activeitem`, rename
   `itemName`, pick `animation` + parts (vanilla sprites and swooshes work as they are).
2. Set `reWeapon`: `baseDps`, `energyMax`, (`ammoMax`), `transformationGroups` matching
   the animation, `stances.idle`.
3. Fill `abilities` with existing or new modules; tune `cycleTime`, `hitSlots`, costs.
4. `testing/sbtest static`, then `/spawnitem <name>`; `re.weaponState` shows the numbers.

Add an ability:

1. `abilities/<category>/<name>.lua`: `ReAbility.define("<name>", {})` + `run(atk)`
   (section 5), stances in its config.
2. Compute damage with `self:damage(share)` (primary) or `self:flatDamage(base)`
   (secondary); hitboxes with `self:melee`, projectiles with `self:fire`.
3. Declare `cycleTime` / `hitSlots` (or override `attackInfo`), cancel windows, `hitStop`.
4. Clean up in `interrupt`. Add hooks to the same table if it must react later.

Add a trait:

1. `/re/traits/<id>.retrait` with `rarity`, `categories`, `description`.
2. Prefer data: `stats`, `target`, `onHit`. Then `script` hooks (10.6 says which).
3. Target-side custom logic: `targetScript` registering `reTarget` handlers; visuals:
   `animationScript` + `w:setDrawData`; status effects under `/stats/effects/re/`.
4. Put it on a weapon: `/spawnitem re_ref_sword 1 '{"reTraits":[{"id":"<id>","source":"bound"}]}'`.

## 15. Testing

Scenarios (not run by the author; expectations inside each file):

| scenario | checks |
|----------|--------|
| `sim/combat/re_sword_basic` | tap = one basic attack, monster damaged, damage = `baseDps * cycleTime`, energy +2.5 per swing |
| `sim/combat/re_sword_charge` | early release does nothing; movement locked while charging; damage interrupts; full charge = charged attack, x1.2, damage 17.94, energy +6.5 |
| `sim/combat/re_sword_secondary` | refused at 0 energy; `re.refill`; cost 30 spent, no energy gained, dash moves, damages; `reEnergy` / `reUid` in the item parameters |
| `sim/combat/re_gun_ammo` | shot spends ammo, hit grants energy, pickup returns the round, misses return nothing, empty gun does not fire |
| `sim/combat/re_staff_cast` | tap does nothing, full charge casts 3 bolts, air charge hangs once per airtime |
| `client/combat/re_weapons` | screenshots: gauges, sword mid-swing, charge bar half / full, charged swing, staff charged / cast, gun shot, pickups |
| `sim/combat/traits/stats` | universal stat traits: +30% primary, +50% secondary, +100% knockback, +30% energy gain, +50% energy limit, +75% melee reach, charge time and gun fire period / 1.4, cheap secondary (cost 15, damage x0.65, dash x0.65) |
| `sim/combat/traits/conditional` | creatures / NPCs +40%, anti-element +50%, max-HP strike x2, vulnerability 3% x10 (expires after 5 s), holder at full HP +40% / below 15% +50% |
| `sim/combat/traits/sustain` | leech 1%, kill heal 20%, kill shield 10% (cap 50%), hit shield 2% (cap 20%, 1/s), shared pool absorbs damage |
| `sim/combat/traits/energy` | +20 on damage taken (1/s), +5/s standing still, +5/s not attacking, energy burn (pay 50% of the gain, +50% damage) |
| `sim/combat/traits/onhit` | DOT 30% over 5 s (10 ticks, stacks, attributed, kills count), chain 50% (targeted, no recursion), mark 5 s |
| `sim/combat/traits/crowd_control` | fear (first hit, walker + flyer flee, 2 s), slow stacks (20% each, 1/s, max 3, 2 s), freeze 0.5 s (2 s cooldown), boss immunity |
| `client/combat/traits/universal_visuals` | screenshots: chain arcs, mark glow, freeze tint, shield outline, attack light, fear flee |

Offline harness (`testing/tools/re_mock/`): mocks of the engine Lua API that execute the
real weapon / pipeline / animation scripts under plain `lua` (or `lua5.4`), no game needed.

```sh
cd testing/tools/re_mock
python3 conv.py                # re-export assets/re JSON to assets.lua (after any config / .retrait / .activeitem change)
lua t_sword.lua                # also t_staff_gun.lua, t_pipeline.lua, t_anim.lua, t_err.lua, t_traits_universal.lua: prints ok / FAIL lines
# your own test: dofile("mock.lua") dofile("weapon_env.lua")
#   local E = newWeaponEnv("/items/active/reweapons/test/melee/x.activeitem", { reTraits = { { id = "my_trait" } } })
#   E.fire = "primary" E.tick(3) E.fire = "none" E.tick(20)   -- E.w = weapon, E.itemSources, E.projectiles, E.hit(ds), E.damage(n)
```

The mocks only know what the core needed (`weapon_env.lua` is short: extend it), and
`conv.py` / `mock.lua` contain absolute paths of this workspace. It proves logic, not
engine behaviour: sim scenarios remain the real test.

Most likely to break at first run, in this order:

1. The item builds at all: `re_buildweapon.lua` in the item build context (uses
   `/scripts/re/traits.lua` -> `root.assetsByExtension`), tooltip widget names.
2. `damagepipeline.lua` loads into every status controller (watch the log at world load:
   any `[re]` warning or script error there affects every entity).
3. Stances / transformation groups against the vanilla animations (a missing group name
   throws in `ReWeapon:updateAim`).
4. Melee hit registration: `sourceData` on `setItemDamageSources`, notifications coming
   back with `sourceData` to `status.inflictedDamageSince` (energy stays 0 if not).
5. Tap vs hold feel (`input.tapTime`), the air freeze (velocity reset only), pickup
   physics (`re_ammopickup` movement settings), HUD placement (`hud.*Offset`).

## 16. Deviations from DESIGN.md

- Ability slots are `basic` / `charged` / `secondary` under `reWeapon.abilities`
  ("primary" = basic + charged, as in the spec vocabulary).
- `sourceData.target` / `onHit` are lists of typed entries, with a registration mechanism
  for trait target scripts instead of a closed vocabulary.
- Added sourceData fields `noProc`, `exclude`, `tag`, `dot`; the notification's
  `sourceData` is a trimmed copy (ids only), plus an extra top-level `targetMultiplier`.
- Negated hits are reported with `hitType "ShieldHit"`, `damageSourceKind "shield"`.
- Charged `cycleTime` in configs is the release sequence only; the core adds `charge.time`.
- Projectile homing reads the aim with `world.entityAimPosition` inside the projectile.
- `re_slow` status effect and the `reSlow`, `reDamageTaken[_element]`, `reNegateDamage`,
  `reBoss` stats are part of the core vocabulary.
