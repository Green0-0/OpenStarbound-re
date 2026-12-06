# sbtest: how to test a change

`testing/sbtest` is the single entry point for testing OpenStarbound-re. Run it from the
repo root. Every run writes `testing/out/<run-id>/summary.md` (read this first; it is written
for you) and `report.json`; `testing/out/latest` points at the newest run.

Exit code: `0` PASS, `1` FAIL, `2` INCOMPLETE (a tier could not run, e.g. a binary is missing;
treat as **not verified**) or NOTHING RAN (your filters matched no scenario), `130` interrupted. The last console line is the verdict.

## Which command for which change

Start with `testing/sbtest changed --plan`. It reads `git diff` against the merge-base with
`main` (plus uncommitted and untracked files), maps every path through `testing/impact.json`
and prints which tiers and tags it would run and why. Drop `--plan` to run them.

| You changed | Run | Then |
|---|---|---|
| anything, fast feedback | `sbtest quick` | `sbtest changed` |
| combat / damage / weapons | `sbtest sim --tags combat,projectile` | `sbtest perf --tags combat` if hot code |
| movement / physics / collision | `sbtest sim --tags movement,physics` | `sbtest perf --tags movement` |
| projectiles | `sbtest sim --tags projectile,combat` | |
| enemies / monsters / AI | `sbtest sim --tags monster,npc` + `sbtest assets` | `sbtest shot` to look at them |
| bosses | `sbtest sim --tags boss` (bosses are `slow`, so `quick` skips them) | `sbtest client --tags boss` |
| planets / worldgen / dungeons | `sbtest sim --tags worldgen,planet,dungeon` | `sbtest shot --world planet:garden:42` |
| ships | `sbtest sim --tags ship` | `sbtest client --tags ship` |
| game modes / universe server | `sbtest sim --tags gamemode` + `sbtest unit` | `sbtest mp` |
| UI (frontend/, windowing/, interface assets) | `sbtest client --tags ui` | look at the PNGs in the summary |
| rendering (rendering/, application/, shaders) | `sbtest client` (all) | `sbtest perf` |
| asset-only (JSON, patches, Lua) | `sbtest static` then `sbtest assets` | `sbtest sim --tags <domain>` |
| core/ (Json, Lua, containers) | `sbtest unit` + `sbtest sim` | `sbtest full` |
| networking | `sbtest unit` + `sbtest mp` | |
| before handing off a big change | `sbtest full` | |

`--filter` takes scenario ids or prefixes (`sim/combat`, `sim/combat/melee_damage`, `'*boss*'`).
`--tags a,b` means any of; `+a` required; `!a` excluded. Multiple `--filter`/`--tags` are allowed.

## Tiers

| Tier | Command | What | Typical time (this machine) |
|---|---|---|---|
| 0 | `static` | engine-dialect JSON lint of loose assets, `.patch` structure + targets, Lua syntax, scenario headers | < 1 s for `assets/opensb` + `testing/assets`; 14 s with all vanilla assets via `--path` |
| 1 | `unit` | `core_tests` (5 s) and `game_tests` (20 s vanilla, 49 s FU) | ~25 s |
| 2 | `assets` | `sbtest_tool validate-assets`; only failures not in `baselines/assets_known.json` fail | 18 s vanilla (9 s `--fast`), 55 s FU |
| 3 | `sim` | headless world scenarios via `sbtest_tool sim`, parallel, 5x-5000x realtime | ~40 s for all 17 |
| 4 | `client` | real client, GPU, `SDL_VIDEODRIVER=offscreen`; injected input; screenshot diff | 8-17 s per scenario, serial |
| 5 | `perf` | `perf`-tagged scenarios, median of `--repeat` (3) runs vs `baselines/perf/<profile>.json` | minutes |
| 6 | `mp`, `soak` | dedicated server + N clients (`--! clients: N`); long runs with RSS-growth check | long |

Composite commands: `quick` = static + core_tests + assets `--fast` + sim `smoke` scenarios
that are not `slow`. `full` = static + unit + assets + sim + client + perf (`--with-mp` adds mp).
`selftest` runs the runner's own tests.

Scenarios tagged `perf`, `soak`, `multiplayer` or `tool` only run in their own tier, or when
selected explicitly with `--filter <exact id>`.

Other commands: `calibrate` (see Baselines), `list` (discover scenarios: `sbtest list --tier sim --tags combat`), `shot`,
`baseline`, `report [run-id]` (re-print; `--md` prints summary.md, `--json` report.json),
`build`, `doctor`. `sbtest <command> -h` lists every option.

## Reading failures

`summary.md` lists failures first. For each failed case you get:
- status: `fail` (a check failed), `error` (Lua error, setup error), `timeout` (tick timeout
  in the host or wall-clock kill by the runner), `crash` (process died, or died after writing its result);
- the failed checks with name, message and tick (`damage_applied @tick 35: expected 40 +- 0.01, got 50`);
- engine log error excerpts (`[Error]` lines of `starbound.log`; Discord/Steam noise is ignored),
  stack trace lines and the log tail for crashes/timeouts;
- artifacts (screenshots, visual diff heatmap and side-by-side PNGs; open them with your image viewer/Read tool);
- the case's `outDir` (bootconfig, `cmd.json` with the exact command line, `stdout.txt`,
  `starbound.log`, `events.jsonl`, `result.json`, storage) and the exact **re-run command**.

Statuses that do not fail a run: `pass`, `skip`, `known` (listed in a known-failures baseline),
`new` (no baseline yet), and for screenshots `review` (calibrated as too noisy to diff; look at it).
Every summary ends with a **Screenshots** table listing every PNG a client run produced, so
you can open them after a passing run too. `missing` makes the run INCOMPLETE.

Re-run one scenario with the same seed: copy the `re-run:` line. Default seed is 1234;
`--seed random` picks one and records it. Use `--keep` to keep storage dirs of passing cases,
`--timeout-scale 3` when debugging, `--fail-fast` to stop at the first failure, `--json`
for machine-readable output on stdout.

## Writing a scenario

Scenarios are Lua files under `testing/assets/sbtest/scenarios/{sim,client}/<domain>/<name>.lua`
with a `--!` header (tier, tags, description, timeout, player, profiles, slow) and a global
`scenario` table with `scenario.run(t)`. The contract is `testing/DESIGN.md` (sections 2-5);
the `t` API is implemented by `testing/assets/sbtest/lua/sbtest.lua`.
- Sim scenarios (`t.world.*`, world types, fixtures): see `testing/docs/sim.md`.
- Client scenarios (`t.client.*`, screenshots, input, UI): see `testing/docs/client.md`.

Tag every scenario with its domains, and add `smoke` to the few fast ones that should run in
`quick`. Mark anything over ~10 s `--! slow: true`. Record numbers with `t.metric` so `perf`
can track them. Runner-only header extensions: `--! wallTimeout: <seconds>` (override the
wall-clock kill) and `--! clients: <n>` (mp tier).

After adding a scenario: `sbtest list --filter <id>` (header parses), then
`sbtest sim --filter <id>`; `sbtest static` also validates headers.

## Looking at the game: `sbtest shot`

```sh
testing/sbtest shot --world arena --pos 100,105 --zoom 2 --spawn monster:poptop@110,105 --delay 60 --hide-ui
testing/sbtest shot --world planet:garden:42 --pos 500,800 --size 1920x1080 --name surface
```
This runs `/sbtest/scenarios/client/tools/shot.lua` in the offscreen client and prints the
PNG paths (one per line on stdout). `--world`: `arena`, `planet:<type>[:seed]`,
`instance:<name>`, `ship[:species]`, `celestial:<coord>`, `dungeon:<name>` or a JSON world
spec. `--spawn` (repeatable): `monster:<type>@x,y`, `npc:<species>:<type>@x,y`,
`item:<name>@x,y`, `object:<name>@x,y` or JSON. Extra `--param k=v` are passed through.

## Baselines (update them deliberately)

| Baseline | File | Updated by |
|---|---|---|
| screenshots | `testing/baselines/screenshots/<scenario-id>/<shot>.png` | `sbtest baseline --screenshots` |
| perf | `testing/baselines/perf/<profile>.json` | `sbtest baseline --perf` |
| known asset failures | `testing/baselines/assets_known.json` | `sbtest baseline --assets` |
| known unit failures / skips | `testing/baselines/unit_known.json` | by hand, with a reason |
| visual thresholds / masks | `testing/visual.json` (per scenario or `id:shot`, incl. `ignoreRegions`, `compare`) | `sbtest calibrate`, or by hand |

`sbtest baseline` reads a finished run (`--run <id>`, default latest) and is a dry run unless
you pass `--yes`. Only accept a baseline after looking at the images (`*.side.png` shows
baseline | current | heatmap) or the perf numbers and confirming the change is intended.
Screenshots are only accepted from scenarios whose non-visual checks passed. Never accept a
baseline just to make a red run green. A missing screenshot baseline is reported as `new`,
not as a failure; perf metrics without a baseline are `new` too.

**New or changed screenshot scenarios: use `sbtest calibrate --filter <id>`** (dry run first,
then `--yes`). It runs the scenario 3 times with the same seed, writes run 1's shots as the
baselines, and masks in `visual.json` only the 32 px cells that changed between those identical
runs (idle animations, particles, the random star background on ships). Shots with more than
35% noisy area get `compare: false` and are listed as `review`. Everything outside the masks
is still compared strictly. Re-calibrate after intended visual changes; read the dry-run noise
table, because a large masked area means that shot can no longer catch regressions there.

Visual diff: a pixel counts as changed when any channel differs by more than
`channelTolerance`; the shot fails when more than `maxBlurChangedPercent` of 4x4 blocks
differ after box-averaging (this ignores isolated noisy pixels) or more than
`maxChangedPercent` of raw pixels changed.

Perf: each perf scenario runs `--repeat` times serially; the median is compared with the
baseline value using `tolerance` % (default 10) and `better` (`lower`/`higher`/`either`, guessed
from the metric name when absent) and an absolute `minDelta`. Metrics whose run-to-run
spread exceeds the tolerance are flagged `noisy`.

## Testing a worktree or another build

```sh
testing/sbtest quick --dist /path/to/wt-sim/dist          # tree under test = /path/to/wt-sim
SBTEST_DIST=/path/to/wt-sim/dist testing/sbtest sim --tags combat
testing/sbtest build --dist /path/to/wt-sim/dist --target sbtest_tool --detach
```
`--dist` (or `SBTEST_DIST`) picks the binaries; the tree under test (its `assets/`,
`testing/assets` scenarios, baselines) defaults to the parent of `dist`, override with `--repo`.
`--profile fu` adds Frackin' Universe (`<workspace>/Mods/`); profiles live in
`testing/profiles.json` (add overhaul mod dirs to `overhaul`, and to `lintDirs` so `static` lints them).

`sbtest build` runs the incremental cmake build (`--preset linux-release`, never above `-j 6`).
Builds take minutes; with a 10-minute tool limit use `--detach` and wait for
`testing/out/build-<tree>.done`.

## Isolation, parallelism, resources

Each scenario run gets its own `outDir` with a generated `boot.config` (DESIGN.md section 10):
absolute asset paths, a temp `storage/`, logs in the outDir. Runs never touch `dist/storage`.
Sim scenarios run in parallel: default `-j` is about cores/2 limited by RAM
(measured ~1.5 GB peak per engine process with vanilla assets, ~2.4 GB with FU; measurements
are kept in `testing/out/.memstats.json`), and a new process only starts while
`MemAvailable` stays above its footprint + 1.5 GB (`SBTEST_MEM_RESERVE_MB`). Client
scenarios run one at a time (`-j 2` max). Timeouts kill the whole process group.
`sbtest doctor` shows the chosen `-j`, missing binaries, stale binaries, asset links, GPU,
profiles (`--offscreen` launches the client headless for a 25 s probe).

## What the tiers can and cannot tell you

- **Sim vs client.** Sim scenarios run on a server-mastered player in a `WorldServer` with no
  network, much faster than realtime: use them for game logic (damage numbers, movement
  constants, AI, worldgen). Client scenarios are realtime and go through real input, the
  network layer to the in-process server, rendering and UI: use them for "does it actually
  work and look right in the game". A mechanic that matters to players should have both.
- **`t.world` in client scenarios runs synchronously** on the in-process server (no ticks pass
  during the call) and only in singleplayer. The `player*` helpers of `t.world` are sim-only;
  client scenarios drive the player with `t.client.*`.
- **Not everything is seeded.** Monster/NPC AI randomness and the planet player-start search
  are not seeded by the run seed, so a scenario must assert ranges or fractions, not exact
  positions (see `sim/planet/garden_worldgen` for the pattern). Re-run a suspicious failure
  2-3 times before concluding.
- **Arena and ship worlds have no day cycle**: `setTimeOfDay` only works on planet, celestial
  and instance worlds. `weather=false` (default in the client tier) forces no weather in every
  weather domain; `t.world.setWeather(name)` changes it mid-scenario.
- **Coverage is a starting set, not complete.** Tags in the table above that have no scenarios
  yet (for example `gamemode`, client `boss`) select nothing and the run says NOTHING RAN.
  When you add a feature (a new projectile system, boss, game mode), add scenarios for it in
  the same change: a sim scenario that pins its numbers and a client scenario with a
  screenshot, then `sbtest calibrate --filter <id> --yes` after reviewing the dry run.
- Prove a new scenario is sensitive: break the mechanic once (a throwaway asset patch or a
  temporary code change) and confirm the scenario fails with a clear message.

## Known issues of the current tree

- `game_tests` `SpawnTest.*` hang (empty test-player species in `shipWorldPromise`); skipped via
  `baselines/unit_known.json`. `ItemTest.ItemComparison` fails upstream; listed as knownFail.
- In player-mode sim runs one engine error per run is expected: `opensb/player/copy_paste.lua`
  uses the client-only `input` table. It is counted in `engineLog`, not failed.
- If `dist/sbtest_tool` is missing (fresh clone), `assets` and `sim` report MISSING (run is
  INCOMPLETE) and `static` falls back to `luac5.4 -p`. Build it with `sbtest build`.
