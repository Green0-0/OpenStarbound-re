# sbtest_tool: asset validation, Lua check and the sim tier

`dist/sbtest_tool` is a headless C++ executable (source: `source/testing/`, linked
like `game_tests`). It implements tier 0 (Lua syntax), tier 2 (asset validation)
and tier 3 (world simulation) of `testing/DESIGN.md`. The Python runner calls it;
you can also run it by hand.

All commands take the normal Starbound `-bootconfig <file>` (DESIGN.md section 10).
Engine logs go to `starbound.log` in the bootconfig `logDirectory` (or
`storageDirectory` when absent). Exit codes (section 8): `0` pass/skip, `1` fail,
`2` error/timeout, `3` setup error (bad args, Root or world failed to build).

```
dist/sbtest_tool validate-assets -bootconfig B --json OUT [--kinds items,monsters,...] [--fast]
                                 [--baseline testing/baselines/assets_known.json --profile vanilla]
dist/sbtest_tool check-lua       -bootconfig B --json OUT [--prefix /scripts/ ...]
dist/sbtest_tool sim             -bootconfig B --scenario PATH --out DIR [--seed N]
                                 [--param k=v ...] [--timeout TICKS] [--realtime]
                                 [--wall-timeout SECONDS]
```

Options may also be written `--name=value`. Anything that does not start with `--`
is passed to the engine's RootLoader (`-bootconfig`, `-loglevel debug`, ...).

---

## 1. validate-assets (tier 2)

Loads Root, constructs every database, then instantiates and cross-checks content.
It never stops at the first problem: each check runs in isolation, exceptions are
caught, and **every engine Error-level log line emitted while a check runs is
attributed to that check** (e.g. "Could not load image asset ..., using placeholder").
Error lines emitted while Root itself loads are reported under kind `load`.

Kinds (`--kinds` takes a comma list; default all):

| kind | what is checked |
|------|-----------------|
| `load` | engine errors while loading Root/asset sources; constructing each database |
| `items` | `ItemDatabase::item()` for every item (fixed seed); inventory icon drawables and `largeImage` resolve (file exists, frame exists in `.frames`); `objectName` points to an object |
| `objects` | config + orientations parse; `createObject`; every orientation image layer resolves (tags resolved like `Object::orientationDrawables`); object has a matching item |
| `monsters` | `monsterVariant(type, seed 1234)`, scripts exist, drop pools exist, `createMonster` |
| `npcs` | every `.npctype` x every playable species (`charcreation.config:speciesOrdering`): `generateNpcVariant`, scripts exist, item slots reference real items, drop pools exist, `createNpc` |
| `projectiles` | `createProjectile`, base image exists |
| `statuseffects` | registered, scripts / animationConfig / icon exist |
| `techs` | registered, scripts / animationConfig / icon exist |
| `species` | `generateHumanoid` (both genders) and `humanoidConfig` |
| `materials`, `mods`, `liquids` | render profiles, `itemDrop` items exist, liquid status effects exist |
| `biomes` | `createBiome`, biome status effects and weather pool entries exist |
| `weather` | weather projectiles and status effects exist |
| `dungeons` | `DungeonDefinitions::get` (parses parts / tmx) |
| `treasure` | every pool rolled with seeds 1,2,3 (fast: 1); results are known items |
| `recipes` | inputs / output items and currencies exist |
| `quests` | template loads, script exists, reward / required items exist |
| `codex` | icon exists, has pages, `<id>-codex` item exists |
| `vehicles`, `stagehands`, `behaviors` | instantiate each (stagehand scripts exist) |
| `spawntypes` | spawn type parses, monster types exist |
| `tenants` | tenant parses, npc species/types and monster types exist |

`--fast` samples each kind deterministically (evenly spaced over the sorted ids,
e.g. 1500 items, 800 objects, 400 monsters, 250 npc types with one species each),
so a run fits in about 30 s including Root load.

### Report (`--json OUT`)

```json
{
  "tool": "validate-assets", "fast": false, "profile": "vanilla",
  "summary": {"items": {"checked": 9123, "failed": 4, "seconds": 3.1}, "...": {}},
  "checked": 31000, "failed": 12,
  "failures": [
    {"kind": "items", "id": "someitem", "path": "/items/x/someitem.item",
     "error": "inventory icon image '/items/x/icon.png' does not exist",
     "name": "someitem", "key": "items:someitem",
     "signature": "inventory icon image '/items/x/icon.png' does not exist", "known": true}
  ],
  "rootLoadSeconds": 6.2, "databaseLoadSeconds": 3.0, "wallSeconds": 60.1,
  "engineLog": {"errors": 40, "warnings": 300},
  "newFailures": 0, "baselineKnown": 34, "fixedKnown": []
}
```

### Known failures baseline: `testing/baselines/assets_known.json`

Vanilla and Frackin' Universe ship with broken content (vanilla: 34 failing ids,
FU: 309, found on a clean tree with full runs). The baseline uses the format the
runner's `testing/sbtest_py/assetsdiff.py` reads:

```json
{"_keyFormat": "kind:name",
 "vanilla": [{"kind": "monsters", "name": "fish", "msg": "dropPool references unknown treasure pool 'smallfishingtreasure'"}, ...],
 "fu":      [...]}
```

**Key format**: identity of a failure is `kind:name`, where `name` is the failing
id (item name, object name, monster type, `npctype/species`, treasure pool,
recipe output, status effect, `/path/file.lua` ...). Every report entry carries
it as `key` (and `name` = `id`). Messages are for display only. Each entry also
has a `signature` (error text, digit runs -> `#`, whitespace collapsed, max 200
chars) so a tool can tell different problems of one id apart.

With `--baseline FILE --profile NAME` every failure gets `"known": true|false`,
the report gets `newFailures` (number of new failing ids) and `fixedKnown`
(known ids no longer failing; full runs only), and the exit code is `1` only for
new failures. Without a baseline any failure exits `1`.

Refresh after fixing content: run a full validation per profile on a clean tree
and rewrite the profile's list (the runner has `sbtest baseline --assets`; or
by hand: one `{"kind","name","msg"}` per distinct `kind:id`, sorted).

Validation is itself sensitive: a throwaway asset source with an item whose icon is
missing and an object with a missing orientation image produced exactly those 3
new failures (`items:sbtestbrokenitem`, `items:sbtestbrokenobject`,
`objects:sbtestbrokenobject`) against the vanilla baseline.

---

## 2. check-lua (tier 0)

Compiles (without executing) the effective version of every `.lua` asset across
all asset sources (`Assets::scanExtension("lua")`; when a mod overrides a file the
mod's version is the one compiled). `--prefix` limits to path prefixes (repeatable).
Report: `{checked, failed, failures:[{kind:"lua", id, path, source, error, key}]}`
where `source` is the asset source that provides the file.

---

## 3. sim (tier 3)

`sim` builds a world from `scenario.world`, runs the scenario inside a server world
Lua context, and steps the world as fast as the CPU allows (`--realtime` sleeps to
60 Hz). One tick = one `WorldServer::update(1/60)`, exactly what a dedicated server
does, but with no `UniverseServer`/`WorldServerThread` and no sleeping.

Outputs in `--out DIR`:
- `events.jsonl`: one JSON object per line, written immediately (survives crashes):
  `{"type":"check"|"log"|"metric"|"artifact"|"host", ..., "tick", "wall"}`.
- `result.json`: DESIGN.md section 7, plus `world` (type, spec, spawnPoint, player)
  and `engineLog.firstErrors` / `engineLog.rootLoad`.
- `starbound.log` when the bootconfig `logDirectory` points there.

Metrics added automatically to every result:

| metric | meaning |
|--------|---------|
| `tick_ms_avg`, `tick_ms_p95`, `tick_ms_max` | wall time of `WorldServer::update` per tick (scenario Lua excluded) |
| `world_build_seconds` | world construction incl. spawn region generation and player |
| `entity_count_max` | max entities in the world (sampled every 30 ticks) |
| `sim_speedup` | simulated seconds / wall seconds for the whole run |

`engineLog.errors` / `warnings` count engine Error/Warn lines after Root finished
loading (Root load counts are in `engineLog.rootLoad`).

Robustness: Lua errors end the scenario with `error` and a traceback; `timeout`
header (or `--timeout`) ends it with `timeout`; a hard host tick limit
(timeout + 600) and a wall clock watchdog (`--wall-timeout`, default
`timeout/60 + 120` s) write a `timeout` result even if the engine hangs; C++
exceptions anywhere produce an `error` result. Only a hard crash (signal) leaves no
result.json; the runner reports that as `crash` and `events.jsonl` shows how far it got.

`--scenario` accepts an asset path (`/sbtest/scenarios/sim/smoke/arena_ticks.lua`),
a short id (`sim/smoke/arena_ticks`) or a file path inside `testing/assets/`.

### 3.1 World spec (`scenario.world`)

| type | keys | notes |
|------|------|-------|
| `arena` (default) | `size={w,h}` (512x256), `floor=y` (h/2-20), `material="dirt"`, `background=true`, `gravity=g?`, `breathable=bool?` | blank `WorldTemplate`; rows `0..floor-1` filled with `material`. Spawn point `{w/2, floor+2.5}`. Whole arena kept active. |
| `planet` | `planetType="garden"`, `size="small"` (terrestrial_worlds.config planetSizes), `seed` (default run seed), `threatLevel?` | real terrestrial worldgen, biomes, dungeons. Spawn point from the engine's `findPlayerStart`. |
| `celestial` | `coordinate="CelestialWorld:x:y:z:planet[:sat]"` | exact universe world via a `CelestialMasterDatabase` in the run's storage dir. |
| `instance` | `name="outpost"`, `level?` | from `/instance_worlds.config` (Terrestrial / Asteroids / FloatingDungeon), world properties, spawning flag, universe flag dungeons. |
| `ship` | `species="human"`, `tier=0` | the species ship structure from `universe_server.config:speciesShips`, ship properties as UniverseServer sets them. |
| `dungeon` | `dungeon="name"`, `size` (1024x512), `floor`, `position?` | arena with the dungeon placed (forced) at `{w/2, floor}` or `position`. |

Common keys: `spawnPoint={x,y}`, `timeOfDay` (fraction of day), `noMonsters`
(natural spawning off; default true for arena/dungeon/ship, false otherwise),
`weather="name"` (force a weather type), `observer=bool` (see 3.4).

`scenario.player` (optional table, used when the header has `--! player: true`):
`{species="human", mode="casual", admin=false, position={x,y}, techs={"dash"}, items={...}}`.

### 3.2 Script context

The scenario runs in a `WorldServer::ScriptComponent` (the same component type the
server uses for its own world scripts) initialised on the sim world, so it has the
normal server-side APIs: `world` (including server-only spawn functions), `root`,
`sb`, `threads`, `self`, plus:
- `testing`: host table (DESIGN.md section 4: `config`, `report`, `finish`,
  `wallClock`) and the sim extensions listed in 3.3.
- `player`: the normal player Lua API (`player.giveItem`, ...) bound to the sim
  player, in player mode only.

Not available: `universe` and `celestial` callback tables (there is no
UniverseServer).

### 3.3 `t.world` API reference (`/sbtest/lua/sbtest_world.lua`)

All arguments and return values are plain data (numbers, strings, tables, entity
ids), so another host can forward calls by name. Positions are `{x, y}` in tiles;
rects are `{x1, y1, x2, y2}` with the max edge exclusive.

World:
- `info()` -> `{type, size, spawnPoint, floor?, buildSeconds, seed, timeOfDay, dayLength, gravity, threatLevel, ticks, playerId?, worldParameters?}`
- `spawnPoint()`, `floor()`, `entityCount()`
- `setTimeOfDay(fraction)`, `timeOfDay()` (worlds with a day cycle: planet,
  celestial, instance; blank arena/ship templates have none, timeOfDay stays 0), `setGravity(g)` (arena-wide override), `setWeather(name)` (nil = none, every domain), `gravity(pos)`
- `keepAlive(rect)`: keep a region generated and simulated. Entities created
  by the spawn helpers below are tracked (`testing.trackEntity`) and the area
  around them is kept active automatically; naturally spawned entities are not.

Spawning (each returns an entity id or nil):
- `spawnMonster(type, pos, params)`: `params.level` (default 1), `params.seed`
  (default derived from the run seed, so variants are reproducible),
  `params.aggressive` (default true).
- `spawnNpc(species, npcType, pos, level, params, seed?)`
- `spawnProjectile(type, pos, dir, params, sourceId?, trackSource?)`: without a
  `sourceId` the engine gives a projectile a null damage team (it hits nothing),
  so `params.damageTeam` defaults to `{type="indiscriminate"}` in that case.
- `spawnItem(name, pos, count, params)`, `spawnVehicle(name, pos, params)`,
  `spawnStagehand(type, pos, params)`
- `placeObject(name, pos, dir, params)` -> bool, `placeDungeon(name, pos, force=true)` -> bool

Tiles and liquids:
- `setTile(pos, layer, material)` (`layer` "foreground"/"background"; material nil or "empty" clears)
- `fillRect(rect, layer, material)` -> count, `clearRect(rect, layer?)`
- `material(pos, layer)`
- `setLiquid(pos, liquid, level)` (liquid nil clears), `fillLiquid(rect, liquid, level)`
- `liquidAt(pos)` -> `{name, level}` or nil, `liquidAmount(rect, liquid?)` -> total level

Entities:
- `exists(id)`, `health(id)` -> `{cur, max}`, `position(id)`, `velocity(id)`,
  `entityType(id)`, `typeName(id)`
- `damage(id, amount, damageType="IgnoresDef", kind="", sourceId?)` -> `{applied, notifications}`:
  a real `DamageRequest` applied through the target's damage pipeline (status
  controller scripts such as `monster_primary.lua`, armor when `damageType="Damage"`,
  invulnerability, death). Hit detection is skipped; spawn a projectile to test that.
- `kill(id)`: lethal IgnoresDef damage for anything with health, otherwise removes
  the entity with `die=true`. `remove(id)` removes without dying.
- `entities(rect, kinds?)`, `entitiesNear(pos, radius, kinds?)` -> ids; kinds are
  entity type names (`monster`, `npc`, `player`, `projectile`, `itemDrop`, `object`, ...).
- `applyStatusEffect(id, effect, duration?, sourceId?)`, `statusEffects(id)` -> names,
  `stat(id, name)`, `resource(id, name)`
- `callScript(id, fn, ...)` (world.callScriptedEntity)

Player (player mode only):
- `playerId()`, `playerInfo()` -> `{id, inWorld, dead, position, velocity, onGround,
  liquidPercentage, facing, health, maxHealth, energy, species, primaryItem?, altItem?, techs}`
- `playerGive(item)`, `playerEquip(slot, item)` with slot `primary` / `alt`
  (item goes to the bag and is linked to action bar slot 1), `swap`, or an
  equipment slot (`head`, `chest`, `legs`, `back`, cosmetics)
- `playerEquipTech(name)`, `playerSetPosition(pos)` (pos = FEET position, `Player::moveTo`; `playerInfo().position` is the body centre, 2.5 higher), `playerAim(pos)`
- `playerControl(controls, ticks)`: hold `{left, right, up, down, jump, walk,
  primary, alt, special=n, aim={x,y}}` for `ticks` ticks then release all (fire
  buttons get begin/end edges exactly like mouse down/up). Call `t.wait(ticks)`
  after it. `playerRelease()`, `playerControlTicksLeft()`
- `playerFire(which, ticks, aimPos)` shorthand.

Host table extensions used by these helpers (a host that wants to support the same
helpers implements the same names): `testing.worldInfo, entityCount, damage,
removeEntity, setTile, fillRect, setLiquid, setTimeOfDay, setGravity, setWeather, placeDungeon,
keepAlive, applyStatusEffect, stat, resource, statusEffects, playerId, playerInfo,
playerGive, playerEquip, playerEquipTech, playerSetPosition, playerAim,
playerControl, playerControlTicksLeft, trackEntity`.

### 3.4 Player mode

Scenarios with `--! player: true` get a real `Player` entity (from
`PlayerFactory`, identity from `SpeciesDatabase::generateHumanoid`) added to the
server world as a **server-mastered entity**. Its movement controller, tech
controller, tool user (active items with their Lua), status controller (with
`player_primary.lua`), inventory and generic player scripts run exactly as they
do on a client, just on the server's tick. Input is injected through the same
`Player` methods the client's input code calls (`moveLeft`, `jump`,
`beginPrimaryFire`, `aim`, `special`, ...), so weapons, techs and movement go
through the real code paths.

What the sim adds to make a client-less Player work: a standalone
`ClientContext` and `Statistics` object (player scripts call
`player.serverUuid()` / `player.recordEvent()`), and quests are completed as
soon as they appear unless `scenario.player.quests = true`: a fresh character
otherwise gets the species tutorial quest whose script suppresses running.
The aim defaults to 10 tiles ahead in the movement direction (aiming behind you
makes the player walk backwards, slower). Two tiny engine fixes were needed for
a Player without UniverseClient: `QuestManager::m_client` / `Quest::m_client`
were uninitialized, and `Quest::initScript` now only adds `celestial`
callbacks when there is a client (no change when a client exists).

A virtual "observer" client connection is registered whose `WorldClientState`
window follows the player and whose player id is the sim player, so the world
treats it as a connected player: `world.players()` lists it, monitoring regions
keep the area loaded and natural monster spawning works around it. Its outgoing
packets are drained and discarded each tick. The observer is also used (without a
player) for planet / celestial / instance worlds unless `noMonsters=true`, so
natural spawning happens there; set `observer=false` to disable.

Why this and not an in-process `UniverseServer` + `UniverseClient` (like
`source/test/StarTestUniverse.cpp`): UniverseServer and every WorldServerThread run
their own fixed 60 Hz loops on their own threads and the client side needs a
UniverseClient with its connection/warp state machine, so that setup can not run
faster than realtime without invasive engine changes, and it is nondeterministic
across threads. A server-mastered player keeps everything on one thread and runs
at full CPU speed.

Limits of player mode:
- No `UniverseClient`: no quests progression via universe, no `celestial`
  callbacks, no warping, no client-only Lua (interface panes, `interface.*`,
  client scripts like `playerscripts` that need client APIs log errors).
- No client-side prediction/interpolation: what you test is the authoritative
  server-side simulation. Client rendering, camera, input mapping and UI are tier 4
  (client test mode).
- Player death: the player entity is removed like on a server; `playerInfo().dead`
  turns true and `playerId()` becomes nil. There is no respawn.
- `/scripts/opensb/player/copy_paste.lua` (an OpenStarbound player script) uses
  the client-only `input` table and logs one engine error per run
  (`engineLog.errors == 1` in player mode is expected).

### 3.5 Writing a sim scenario

1. Create `testing/assets/sbtest/scenarios/sim/<domain>/<name>.lua` with the
   header (DESIGN.md section 2). Tag fast (< ~5 s wall) scenarios `smoke`.
2. Define `scenario.world` (and `scenario.player` if needed) as plain data.
3. Write `scenario.run(t)`. Wait with `t.wait`, `t.waitSeconds`, `t.waitUntil`;
   assert with `t.check/require/eq/near/gt/lt/between`; record numbers with
   `t.metric`. Name checks so a failure message alone says what broke
   (`bullet_damage_equals_power`, not `check3`).
4. Prefer expectations derived from configuration when testing engine behaviour
   (e.g. run speed == `default_actor_movement.config:runSpeed`) and hard-coded
   ranges when the point is to catch any change in feel (e.g. jump height).
   Make thresholds overridable with `t.param` when tuning is likely.
5. Run it: `dist/sbtest_tool sim -bootconfig B --scenario sim/<domain>/<name> --out /tmp/x`
   and read `/tmp/x/result.json`.
6. Prove it is sensitive: temporarily break the mechanic (asset patch in a
   throwaway asset source added to `assetSources`, or a code change) and check it fails.

Example:

```lua
--! tier: sim
--! tags: combat, smoke
--! description: Monster takes exactly the damage applied
--! timeout: 600
scenario = { world = { type = "arena", size = {256, 128}, floor = 40 } }

function scenario.run(t)
  local id = t.world.spawnMonster("poptop", t.world.spawnPoint(), {level = 1})
  t.require(id ~= nil, "monster_spawned")
  t.wait(10)
  local hp0 = t.world.health(id)[1]
  t.world.damage(id, 10)
  t.wait(2)
  t.near(t.world.health(id)[1], hp0 - 10, 0.01, "damage_applied")
end
```

Determinism: monster variants and npc seeds derive from the run seed, and the
arena/planet layout is fixed by the spec and seed. Engine AI uses unseeded random
sources in places (behavior trees, `math.random` in scripts), so assert on ranges
and outcomes, not on exact trajectories.

## 4. Scenarios shipped (`testing/assets/sbtest/scenarios/sim/`)

Measured on the dev machine (14 cores, vanilla profile, one process at a time).
"proc s" is the whole process (Root load ~2 s, first use of the item database
~1.5 s, player creation ~1.5 s); "median tick" is the steady state
`WorldServer::update` cost; "x realtime" = 16.67 ms / median tick.

| scenario | tags | status | ticks | proc s | build s | median tick ms | avg tick ms | x realtime |
|---|---|---|---|---|---|---|---|---|
| `sim/boss/robotboss` | boss, combat, monster | pass | 1051 | 5.3 | 2.11 | 0.19 | 1.30 | 87x |
| `sim/combat/player_revolver` | combat, item, projectile | pass | 201 | 5.3 | 2.08 | 0.24 | 6.07 | 69x |
| `sim/dungeon/humancamp` | dungeon, worldgen, smoke | pass | 71 | 5.6 | 3.40 | 1.33 | 4.23 | 13x |
| `sim/instance/outpost` | instance, worldgen | pass | 301 | 10.7 | 6.61 | 1.98 | 5.69 | 8x |
| `sim/liquid/water_spreads` | liquid, physics | pass | 1203 | 2.4 | 0.61 | 0.00 | 0.02 | 5194x |
| `sim/monster/spawn_and_wander` | monster, smoke | pass | 952 | 2.6 | 0.59 | 0.02 | 0.06 | 815x |
| `sim/movement/player_walk_jump` | movement, smoke | pass | 313 | 4.9 | 2.04 | 0.14 | 3.59 | 116x |
| `sim/npc/villager` | npc, smoke | pass | 1231 | 4.0 | 0.70 | 0.02 | 0.06 | 733x |
| `sim/perf/monsters_100` | perf, monster | pass | 601 | 6.7 | 0.68 | 2.79 | 6.07 | 6x |
| `sim/physics/fall_and_land` | physics, smoke | pass | 162 | 3.9 | 0.62 | 0.02 | 0.16 | 917x |
| `sim/planet/celestial_random_garden` | planet, worldgen | pass | 62 | 9.0 | 5.72 | 3.49 | 19.09 | 5x |
| `sim/planet/garden_worldgen` | planet, worldgen | pass | 121 | 8.8 | 5.67 | 3.18 | 9.29 | 5x |
| `sim/projectile/bullet_damage` | projectile, combat, smoke | pass | 85 | 2.6 | 0.63 | 0.02 | 1.24 | 670x |
| `sim/ship/human_ship` | ship, smoke | pass | 61 | 2.8 | 0.85 | 0.03 | 1.07 | 487x |
| `sim/smoke/arena_ticks` | smoke | pass | 121 | 2.4 | 0.61 | 0.00 | 0.14 | 5258x |
| `sim/smoke/world_api` | smoke | pass | 36 | 4.0 | 0.63 | 0.03 | 0.63 | 486x |
| `sim/status/burning_dot` | status, combat, smoke | pass | 443 | 2.6 | 0.68 | 0.02 | 0.27 | 767x |
| `sim/tech/dash` | tech, movement | pass | 59 | 4.9 | 2.06 | 0.17 | 18.89 | 98x |

- Smoke set (10 scenarios tagged `smoke`): ~36 s run one after another, ~10 s
  with the runner's 5 parallel processes.
- Arena worlds run 100x-5000x faster than realtime; with 100 monsters ~6x;
  planets / instances 5-8x in steady state (generation of new sectors and
  hundreds of scripted entities dominate); the first tick after world build costs
  0.1-1.5 s (lazy asset loading), visible in `tick_ms_max`.
- Frackin' Universe: Root load ~6 s. `world_api`, `bullet_damage`, `burning_dot`
  and `garden_worldgen` assert exact vanilla numbers (FU changes damage rounding,
  burning, worldgen) and are marked `--! profiles: vanilla`; the other smoke
  scenarios pass on FU.

Sensitivity (each mechanic broken with a throwaway asset source on top, then removed):
- `burning.lua` with `tickDamagePercentage = 0.05`: `status/burning_dot` fails
  `burn_tick_N_amount expected 3 +- 0.01, got 5.0`.
- `player.config` patch `movementParameters.runSpeed = 10`: `movement/player_walk_jump`
  fails `run_speed_matches_config expected 14.0 +- 0.7, got 9.896`.
- `itemdrop.config` patch `movementSettings.gravityMultiplier = 8`:
  `physics/fall_and_land` fails `not_faster_than_free_fall expected 0.317 > 0.773`.

## 5. Tool timings

| command | vanilla | FU |
|---|---|---|
| `validate-assets` full | 18 s, 16.5k entries, 36 failures (34 ids) | 55 s, 61.7k entries, 458 failures (309 ids) |
| `validate-assets --fast` | 9 s, 7.2k entries | 21 s, 8.6k entries |
| `check-lua` | 1.9 s, 863 files, 0 failures | 4.6 s, 2401 files, 1 failure (`/objects/generic/extractionlab_validate.lua`) |

## 6. Limitations

- One world per process; no warping between worlds, no UniverseServer features
  (universe flags beyond instance dungeon flags, celestial/universe Lua tables,
  system worlds, ship flight).
- Natural spawning, `world.players()` and sector activity depend on the observer
  client (on by default in player mode and on non-arena worlds unless
  `noMonsters=true`).
- `weather=false` forces no weather in every weather domain (surface, caves, space...)
  via `sbtestForceWeather`; `t.world.setWeather(name)` does the same mid-scenario.
- Engine randomness is not fully seeded (behavior trees, Lua `math.random`,
  `Random::` calls), so AI trajectories differ run to run; assert ranges.
- Player mode is server-side only (see 3.4); client prediction, rendering, UI and
  input mapping belong to the client tier.

