# sbtest design contract

This file is the contract between the parts of the test framework. Code in every part must
match it. If a part needs to change the contract, change this file in the same patch.

Paths below are relative to the repo root (`OpenStarbound-re/`).

## 1. Layout

```
testing/
  DESIGN.md                 this contract
  README.md                 guide for agents/humans: how to test a change (written last)
  sbtest                    Python CLI entry point (executable, python3 stdlib + Pillow + numpy)
  sbtest_py/                Python package behind the CLI
  profiles.json             asset/mod profiles (which asset dirs are loaded)
  impact.json               map of source/asset path globs -> tiers/tags to run
  assets/                   asset source named "sbtest", only loaded during test runs
    _metadata
    sbtest/lua/sbtest.lua            core scenario library (shared by every tier)
    sbtest/lua/sbtest_world.lua      server-side world helpers (t.world.*)
    sbtest/lua/sbtest_client.lua     client-side helpers (t.client.*)
    sbtest/lua/*_host.lua            per-host drivers that wire sbtest.lua to a script context
    sbtest/scenarios/sim/<domain>/<name>.lua
    sbtest/scenarios/client/<domain>/<name>.lua
    sbtest/fixtures/...              test-only monsters, items, dungeons, worlds, players
  baselines/screenshots/<scenario-id>/<shot>.png
  baselines/perf/<profile>.json
  out/                      run outputs (gitignored)
source/testing/             C++ for the `sbtest_tool` executable (headless)
source/client/              client test mode (StarClientApplication + StarTestingLuaBindings)
```

Domains used for scenario folders and tags (extend freely):
`smoke, combat, movement, projectile, monster, npc, boss, status, tech, item, worldgen,
planet, dungeon, ship, ui, liquid, physics, multiplayer, perf, gamemode`.

## 2. Scenario files

A scenario is a Lua asset. Its id is its asset path, for example
`/sbtest/scenarios/sim/combat/melee_damage.lua`. The short id drops the prefix and the
extension: `sim/combat/melee_damage`.

Header comments are parsed by the Python runner for discovery without loading the game.
Lines start with `--!` and come before any code:

```lua
--! tier: sim                      -- sim | client  (required)
--! tags: combat, monster, smoke   -- comma separated (required, may be empty)
--! description: Monster takes the damage the projectile config says it should
--! timeout: 1800                  -- max ticks (60 ticks = 1 game second). Default 3600.
--! player: true                   -- sim only: needs a player entity. Default false.
--! profiles: vanilla, fu          -- optional: profiles this scenario is valid for. Default all.
--! slow: true                     -- optional: excluded from `quick` runs.
```

The file defines a global `scenario` table. `scenario.world` is plain data read before the
world exists. `scenario.run(t)` runs as a coroutine, one resume per world tick.

```lua
scenario = {
  world = { type = "arena", size = {512, 256}, floor = 100, material = "dirt" },
  -- other world types (see section 5): "planet", "instance", "ship", "celestial"
}

function scenario.run(t)
  local id = t.world.spawnMonster("smallbiped", {100, 105}, {level = 1})
  t.wait(30)
  t.require(world.entityExists(id), "monster_spawned")
  local hp0 = world.entityHealth(id)[1]
  t.world.damage(id, 10)
  t.wait(5)
  t.near(world.entityHealth(id)[1], hp0 - 10, 0.01, "damage_applied")
  t.metric("hp_after", world.entityHealth(id)[1])
end
```

Scenario code may use every Lua API its host context already has (`world`, `root`,
`entity`, `player`, `interface`, ... depending on host) plus the `t` object.

## 3. The `t` object (implemented in sbtest.lua, shared by all hosts)

Flow control (all yield the coroutine; only call from inside `scenario.run`):
- `t.wait(ticks)` wait N ticks (default 1).
- `t.waitSeconds(s)` wait game seconds.
- `t.waitUntil(fn, timeoutTicks, name)` -> bool. Polls `fn()` every tick. On timeout records a
  failed check named `name` and returns false.

Checks (record into the result; soft unless noted):
- `t.check(cond, name, msg)` -> cond
- `t.require(cond, name, msg)` hard: on false the scenario stops with status `fail`.
- `t.eq(actual, expected, name)`, `t.near(actual, expected, eps, name)`,
  `t.gt(a, b, name)`, `t.lt(a, b, name)`, `t.between(v, lo, hi, name)` -> bool
- `t.fail(msg)` stop with `fail`. `t.skip(reason)` stop with `skip`.

Data:
- `t.metric(name, number)` record a metric (last write wins). Perf tier compares these.
- `t.log(...)` free text into the result log.
- `t.tick()` ticks since scenario start. `t.seed()` the run seed.
- `t.param(name, default)` value passed with `--param name=value` (strings; JSON parsed if valid).
- `t.artifact(type, name, path)` register a produced file (screenshots do this automatically).

Host extensions (attached by the host driver before `run` starts):
- `t.world.*` server-side world helpers (sim tier; also reachable from client tier, see 6).
- `t.client.*` client-only helpers: screenshots, input, UI (client tier).
- `t.host` string: `"sim"` or `"client"`.

Lua errors inside `run` end the scenario with status `error` and the traceback in `error`.
Exceeding `timeout` ends it with status `timeout`. If every check passed and `run` returned,
status is `pass`; if any soft check failed, status is `fail`.

## 4. Host contract: the `testing` Lua callback table (C++)

Every host (sim tool, client test mode) exposes a C++ callback table named `testing` in the
script context that runs the scenario. sbtest.lua only talks to the host through it:

- `testing.config()` -> Json object: `{ scenario, seed, params:{}, outDir, timeout, host }`
- `testing.report(eventJson)` stream one event (check/log/metric/artifact). Hosts may write
  these straight to `<outDir>/events.jsonl` so data survives a crash.
- `testing.finish(resultJson)` final result (section 7). The host writes `<outDir>/result.json`,
  then shuts down and exits with the code in section 8.
- `testing.wallClock()` -> seconds (double) since host start, for timing.

Hosts may add more functions; the client host adds at least
`testing.screenshot(path)`, `testing.input(eventJson)` (see the client section of its docs).

## 5. World setup spec (`scenario.world`)

- `{type="arena", size={w,h}, floor=y, material="dirt", background=true, gravity=g?}`
  Flat, fully generated-in-memory world. Fastest. Default when `world` is absent.
- `{type="planet", planetType="garden", seed=1234, threatLevel=1, size?}` a real generated
  terrestrial world (biomes, dungeons). `seed` defaults to the run seed.
- `{type="celestial", coordinate="CelestialWorld:x:y:z:planet[:sat]"}` exact universe world.
- `{type="instance", name="outpost"}` an instance world from `/instance_worlds.config`.
- `{type="ship", species="human", tier=0}` a player ship world.
- `{type="dungeon", dungeon="name", size?}` an arena with one dungeon placed at the center.
Common optional keys: `spawnPoint={x,y}`, `timeOfDay`, `noMonsters=true` (disable natural
spawning; default true for arena), `weather=false`.

## 6. Tiers

| Tier | Name    | What it runs                                                      | Target time |
|------|---------|-------------------------------------------------------------------|-------------|
| 0    | static  | JSON/patch lint, Lua syntax of all asset sources, impact report   | < 20 s      |
| 1    | unit    | `core_tests`, `game_tests` (gtest)                                | < 2 min     |
| 2    | assets  | `sbtest_tool validate-assets`: load Root, instantiate everything  | < 3 min     |
| 3    | sim     | headless world scenarios via `sbtest_tool sim`, parallel, fast    | < 3 min     |
| 4    | client  | full client, GPU, SDL offscreen; screenshots + visual diff        | minutes     |
| 5    | perf    | perf-tagged scenarios, metrics compared to baselines              | minutes     |
| 6    | mp/soak | dedicated server + client(s); long soak runs                      | long        |

`sbtest quick` = tiers 0, 1 (core only), 2 (fast mode), and sim scenarios tagged `smoke`.

Client-tier scenarios also need server-side control (spawn monsters, set tiles). The client
host gives them `t.world.*` with the same names as the sim tier, forwarded to the in-process
server world. Exact mechanism is the client host's choice, documented in its docs.

## 7. Result JSON (`<outDir>/result.json`, one per scenario run)

```json
{
  "scenario": "/sbtest/scenarios/sim/combat/melee_damage.lua",
  "id": "sim/combat/melee_damage",
  "host": "sim",
  "status": "pass",               "status values": "pass|fail|error|timeout|skip|crash",
  "seed": 1234,
  "ticks": 600,
  "wallSeconds": 1.42,
  "checks":   [{"name": "monster_spawned", "ok": true, "msg": "", "tick": 30}],
  "metrics":  {"hp_after": 40},
  "artifacts":[{"type": "screenshot", "name": "after_hit", "path": "shots/after_hit.png"}],
  "log":      ["free text lines"],
  "error":    null,
  "engineLog": {"errors": 0, "warnings": 3, "path": "starbound.log"}
}
```
`crash` is written by the Python runner when the process dies without a result.json.
Artifact paths are relative to the scenario's outDir.

## 8. Exit codes (sbtest_tool and client test mode)

`0` pass/skip, `1` fail, `2` error/timeout, `3` setup error (bad args, world failed to build),
anything else / signal = crash.

## 9. Command lines

All C++ tools take the normal Starbound `-bootconfig <file>` option. The Python runner
generates a bootconfig per run (absolute asset paths, temp storage dir) so tests never touch
the player's real `dist/storage`.

```
dist/sbtest_tool validate-assets -bootconfig B --json OUT [--kinds items,monsters,...] [--fast]
dist/sbtest_tool check-lua       -bootconfig B --json OUT [--prefix /scripts/]
dist/sbtest_tool sim             -bootconfig B --scenario PATH --out DIR [--seed N]
                                 [--param k=v ...] [--timeout TICKS] [--realtime]
dist/starbound                   -bootconfig B   (client; test mode enabled by env below)
   SBTEST_CLIENT_CONFIG=<json file> with {scenario, seed, params, outDir, timeout,
                                          windowSize:[w,h], player:{...}, world:{...}}
   SDL_VIDEODRIVER=offscreen SDL_AUDIODRIVER=dummy for headless
```

## 10. Bootconfig generated by the runner

```json
{
  "assetDirectories": ["<repo>/assets/", "<profile mod dirs>..."],
  "assetSources": ["<repo>/testing/assets"],
  "storageDirectory": "<outDir>/storage/",
  "logDirectory": "<outDir>/",
  "assetsSettings": {"pathIgnore": [], "digestIgnore": [".*"]},
  "defaultConfiguration": {"allowAdminCommandsFromAnyone": true,
                           "anonymousConnectionsAreAdmin": true}
}
```
`assetDirectories` entries are scanned: each child pak/dir becomes a source. `assetSources`
entries are exact source paths, which is how `testing/assets` (with its own `_metadata`) loads.
`<repo>/assets/` holds `opensb/` and the `packed.pak` symlink to the vanilla assets.
Profiles (`testing/profiles.json`): `vanilla` = no mods, `fu` = adds Frackin' Universe
(`<workspace>/Mods/`), `overhaul` = the project's own mod dirs (list kept in profiles.json).

## 11. Extensions as built (keep in sync with the code)

Scenario headers (runner): `--! wallTimeout: <seconds>` (wall-clock kill), `--! clients: <n>`
(mp tier). Scenarios under `client/tools/` are auto-tagged `tool`. Tags `perf`, `soak`,
`multiplayer`, `tool` only run in their own tier or by exact `--filter` id.

Scenario table: optional `scenario.player = {species, mode, techs, items, quests}` (sim).
Optional `scenario.update(t, dt)` and `scenario.teardown(t, result)` hooks (sbtest.lua).

World spec: sim adds `observer`, `breathable`; `celestial` accepts `planetType` without a
`coordinate` (picks a world deterministically from the seed). Arena default floor is
`h/2-20`; `noMonsters` defaults to true for arena, dungeon and ship. `weather=false` forces no
weather in every weather domain (`sbtestForceWeather`). Client tier: the arena is a fixed
240x80 instance-world fixture (`size`/`floor`/`material` ignored), `planet` maps a type to a
fixed vanilla coordinate, `dungeon` is unsupported, `ship` ignores species/tier; extra keys
`spawnPoint`, `freezeTime`, `zoom`, `settleFrames`, `closeWindowsAtStart`, `fastExit`.

Host `testing` table: world-level callbacks shared by both hosts live in
`source/game/scripting/StarSbtestWorldCallbacks.cpp` (worldInfo, entityCount, damage,
removeEntity, setTile, fillRect, setLiquid, setTimeOfDay, setGravity, setWeather,
placeDungeon, keepAlive, trackEntity, applyStatusEffect, stat, resource, statusEffects).
Sim-only: player* callbacks (docs/sim.md 3.3). Client-only: screenshot, input, perf, pane,
camera, playerState, ... (docs/client.md). In the client tier `t.world` calls are
synchronous (no yield, no ticks pass) and need singleplayer.

Client config (`SBTEST_CLIENT_CONFIG`) extra keys: `server: {address, port}` (alias
`connect: "host:port"`), `clientIndex`, `wallTimeout`. Startup errors before `run` exit 3.

Result JSON extras: `world`, `engineLog.firstErrors`, `engineLog.rootLoad`, `client` (phase,
timings, perf); metrics `tick_ms_median`, `tick_speedup`, `sim_speedup` (sim).
Runner-only statuses: `known`, `new`, `missing`; screenshot status `review`
(`visual.json` `compare: false`). Run verdicts: PASS 0, FAIL 1, INCOMPLETE / NOTHING RAN 2.

Baselines: `assets_known.json` is `{"_keyFormat": "kind:name", "<profile>": [{kind, name, msg}]}`.
`visual.json` per-shot keys `ignoreRegions`, `compare`, `calibratedRuns`, `noisyPercent`
are written by `sbtest calibrate`. `baselines/perf/<profile>.json` entries
`{value, better, tolerance, minDelta}`.
