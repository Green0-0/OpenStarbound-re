# sbtest client tier (tier 4, plus 5/6 helpers)

The client tier runs the real `starbound` binary, fully rendered on the GPU but
headless (`SDL_VIDEODRIVER=offscreen`), with a fixture player in a chosen world,
and hosts a scenario that can press keys, click, open interfaces, read player
state, control the in-process server world (`t.world.*`) and take screenshots.

Contract: `testing/DESIGN.md` (sections 2-4, 7-9). This file documents the
client host's side of it.

## 1. Enabling test mode

Test mode is active only when the environment variable `SBTEST_CLIENT_CONFIG`
names a JSON file. Without it the client behaves exactly as normal (all hooks
are behind a null `m_testMode` pointer).

```
SBTEST_CLIENT_CONFIG=/abs/out/client.json \
SDL_VIDEODRIVER=offscreen SDL_AUDIODRIVER=dummy \
  dist/starbound -bootconfig /abs/out/bootconfig.json
```

Run it with `cwd = dist/` (the client changes to its own directory anyway).
The bootconfig is the one from DESIGN.md section 10; `testing/assets` must be
in `assetSources` because the host scripts, the arena fixture and the
scenarios live there. Logs go to `logDirectory` (`starbound.log`).

What test mode does, in order:

1. Reads the config (a broken config still produces `result.json`, exit 3).
2. Loads Root; overrides configuration for determinism (window size, vsync off,
   zoom, volumes 0, hardware cursor so no cursor is drawn in frames, no
   IP/P2P joining, controller input on). Root/asset load failures -> exit 3.
3. Skips the mods/splash cinematics and the title screen; creates the fixture
   player (species/gender/appearance indices from the config, intro marked
   complete so there is no intro mission, cinematic or forced quest), saves it
   into the per-run storage dir.
4. Starts singleplayer (in-process `UniverseServer`) or, with `connect`,
   joins a running `starbound_server`. The loading cinematic is skipped.
5. When the player first stands in a world (its ship), creates the scenario
   host Lua context (`/sbtest/lua/client_host.lua`), which loads `sbtest.lua`
   and the scenario. `scenario.world` (merged with `config.world`, config
   wins) decides where to go; the host warps there (beam animation unless a
   `spawnPoint` is given, then an instant warp plus `moveTo`).
6. Waits until the player is in the target world, applies world settings
   (weather off, monster spawning off, frozen time of day), waits
   `settleFrames` ticks (default 60) and starts `scenario.run`.
7. One coroutine resume per client tick (60 Hz). `t.*` checks are streamed to
   `events.jsonl`; `testing.finish` writes `result.json` and quits; the
   process exits with the DESIGN.md section 8 code.

## 2. Config schema (`SBTEST_CLIENT_CONFIG`)

| key | type | default | meaning |
|---|---|---|---|
| `scenario` | string | required | asset path, e.g. `/sbtest/scenarios/client/smoke/enter_world.lua` |
| `seed` | int | null | passed through to `t.seed()` |
| `params` | object | `{}` | `t.param(name)` values |
| `outDir` | string | `<config dir>/sbtest-client-out` | absolute output dir |
| `timeout` | int | 3600 | scenario tick limit (sbtest.lua enforces it) |
| `wallTimeout` | number | `120 + timeout/60*3` | wall-clock watchdog in seconds for the whole process |
| `windowSize` | [w,h] | [1280,720] | window/frame size in pixels |
| `zoom` | number | 3 | camera zoom (`zoomLevel`) |
| `interfaceScale` | number | 0 (auto: 2 at 1280x720) | GUI scale |
| `settleFrames` | int | 60 | ticks to wait in the target world before `run` |
| `connectTimeout` / `warpTimeout` | seconds | 90 / 120 | setup limits (exit 3 when exceeded) |
| `player` | object | see below | fixture player |
| `world` | object | none | world spec, overrides `scenario.world` key by key |
| `server` | `{address, port}` | none | tier 6 (runner convention): join this dedicated server instead of singleplayer; `clientIndex` is accepted and ignored |
| `connect` | `"host:port"` | none | alias of `server` |
| `animateWarp` | bool | true unless `spawnPoint` is set | beam animation on the warp to the target world (holds the player while the arrival region loads) |
| `closeWindowsAtStart` | bool | true | dismiss regular/modal windows (mod welcome popups) when the scenario starts |
| `fastExit` | bool | true | `_exit` right after `result.json` instead of the graceful universe shutdown (which can take 20 s with FU) |
| `account` / `password` | string | "" | server login for `connect` |
| `configuration` | object | none | extra `starbound.config` keys to set (e.g. `{"hdr": false}`) |
| `hostScript` | string | `/sbtest/lua/client_host.lua` | host driver override |
| `worldBridgeScript` | string | `/sbtest/lua/client_world_bridge.lua` | server-side bridge override |

`player`: `{species="human", name="sbtest", gender (name like "male"/"female"),
mode="casual", bodyColor, alty, hair, heady, shirt, shirtColor, pants,
pantsColor, personality}` - the integer fields are character-creator option
indices (default 0), so the same config always gives the same look.

### World spec (DESIGN.md section 5, client support)

| `type` | client behaviour |
|---|---|
| `ship` (or absent) | stay on the fixture player's ship (species ship, tier from a fresh character) |
| `arena` | instance world `sbtest_client_arena` (fixture below); `instance=` picks another instance name |
| `instance` | `name` from `/instance_worlds.config` (e.g. `outpost`) |
| `planet` | `planetType` mapped to a known vanilla coordinate from `/sbtest/fixtures/client_planets.json` (`seed` mod count picks one); no planet generation by type |
| `celestial` | `coordinate` `"x:y:z:planet[:sat]"` (prefix `CelestialWorld:` optional) |
| `warp` | raw warp string, e.g. `"InstanceWorld:outpost"` (escape hatch) |
| `dungeon` | not supported in the client tier (setup error) |

Common keys: `spawnPoint={x,y}` (arrival position; the host also `moveTo`s
the player there on arrival because instance worlds ignore the warp target;
**without it a planet picks a random surface start every run**), `timeOfDay` (0..1 fraction
of the day, 0 = mid dawn; the universe clock is re-pinned every tick unless
`freezeTime=false`), `weather` (default false: forces `clear`), `noMonsters`
(default true: disables natural spawning). These are applied server side and
therefore only in singleplayer.

The arena fixture (`testing/assets/sbtest/fixtures/dungeons/client_arena/`,
registered by `testing/assets/instance_worlds.config.patch` and
`dungeon_worlds.config.patch`) is a 240x80 image dungeon in a 1000x1000
floating-dungeon world: 12 rows of dirt floor, 3-tile walls at both ends,
forest backdrop, no spawning, no tile protection. Placement: x 0..239, floor
tiles y 488..499 (surface at y=500), walls x 0..2 and 237..239. The default
arrival point is (120.5, 502.5) (player center; feet on y=500).
`client/tools/find_planet` lists planet coordinates by type.

## 3. The `testing` table (C++ host, `source/client/StarClientTestMode.cpp`)

DESIGN.md section 4 core: `config()`, `report(event)`, `finish(result)`,
`wallClock()`. Client extras (prefer the `t.client` wrappers):

| function | returns | notes |
|---|---|---|
| `phase()` | string | `boot/title/connecting/warping/settling/running/finished` |
| `screenshot(relPath, {ui=true,name})` | id | captured at the next rendered frame |
| `screenshotResult(id)` | nil or `{ok, path, width, height, mean={r,g,b}, darkFraction, colors, error}` | |
| `input(event or list)` | | queued, delivered at the start of the next tick via `ClientApplication::processInput` |
| `releaseAll()` | | key up for all held keys, mouse buttons up, stick centered |
| `bindKeys(action)` | list of binds | from `starbound.config` `bindings` |
| `perf()` / `perfReset()` | stats | see section 6 |
| `playerState()` | `{id, position, velocity, health, maxHealth, energy, maxEnergy, dead, teleporting, onGround, aim, world}` | |
| `camera()` | `{position, zoom, screenSize, worldRect, locked}` | |
| `setCamera(pos or nil)` / `setZoom(z)` | | lock camera / change zoom instantly |
| `worldToScreen(pos)` / `screenToWorld(pos)` | vec2 | screen = screenshot pixels, origin top left |
| `pane(name, "open"/"close"/"toggle"/"query")` | bool open | `MainInterfacePanes` names (`Inventory`, `CraftingPlain`, `Codex`, ...) |
| `setHudVisible(bool)` | | |
| `closeWindows()` | | dismiss Window/ModalWindow panes |
| `equip(itemDescriptor, barIndex)` | `{slot, barIndex, name}` | add to bags, link to action bar, select |
| `movePlayer(pos)` | | teleport player locally |
| `worldCall(name, {args, n})` | `{ok, results, n}` or `{ok=false, error}` | t.world backend |
| `worldInfo()` | `{id, size, timeOfDay, dayLength, gravity, singleplayer, spec}` | |
| `quit(code)` | | emergency exit with an error result |

Input events (`testing.input`):

```
{type="keydown", key="A", mods={"LShift"}}   {type="keyup", key="A"}   key names: KeyNames (A, Space, Esc, Return, F1, ...)
{type="mousemove", world={x,y}} | {screen={x,y}} | {engineScreen={x,y}}
{type="mousedown"|"mouseup", button="left"|"right"|"middle", world=..|screen=..}   (no position: last cursor position)
{type="wheel", direction="up"|"down"}
{type="text", text="..."}
{type="aim", world={x,y}}  sticky: re-sends the cursor every tick so it stays on that world point; {type="aim", clear=true}
{type="axis", axis="LeftX", value=-1..1}   {type="buttondown"|"buttonup", button="A"}   (controller)
```

`screen` coordinates are screenshot pixel coordinates (origin top left);
`world` coordinates are world tiles. Injected events go through the same
`processInput` as SDL events, so the GUI, key binds (`InterfaceAction`s,
OpenStarbound binds) and player controls react exactly as to a real player.

## 4. `t.client` (sbtest_client.lua)

Calls marked (yields) advance time; use them only inside `scenario.run`.

- Timing: `waitFrames(n)` / `waitTicks(n)` (yields).
- Keys: `hold(key, mods)`, `release(key)`, `press(key, ticks=2, mods)` (yields), alias `key`.
- Binds: `bindKey(action) -> key, mods`, `holdBind(action)`, `releaseBind(action)`,
  `pressBind(action, ticks)` (yields), `releaseAll()` (yields). Actions are
  `InterfaceAction` names: `PlayerLeft`, `PlayerJump`, `InterfaceInventory`, `GuiClose`, ...
- Movement: `move("left"|"right"|"up"|"down", ticks)`, `jump(ticks)`, `crouch(ticks)` (yield), `stick(x, y)`.
- Mouse: `mouseMove(pos)`, `aimAt(worldPos | nil)`, `mouseDown(button, pos)`,
  `mouseUp(button, pos)`, `click(button, pos, ticks)` (yields),
  `useItem("primary"|"alt", ticks, aimPos)` (yields), `scroll(dir)`, `text(str)`.
  `pos` is `{x,y}` (world), `{world={x,y}}` or `{screen={x,y}}`.
- Items: `equip(nameOrDescriptor, barIndex=0)` (yields 2 ticks).
- Interfaces: `open(name)`, `close(name)`, `toggle(name)` (yield 2 ticks), `isOpen(name)`,
  `setHudVisible(bool)`, `closeWindows()` (yields 2 ticks). Aliases: `inventory, crafting, codex, quests, tech, escape, options, songbook, collections, ai, chat`, or any `MainInterfacePanes` name.
- Camera: `camera()`, `cameraPosition()`, `zoom()`, `setZoom(z)`, `setCamera(pos | nil)`,
  `worldToScreen(pos)`, `screenToWorld(pos)`.
- Player: `player()`, `position()`, `velocity()`, `health() -> cur, max`, `energy() -> cur, max`,
  `playerId()`, `onGround()`, `waitGrounded(timeout)` (yields).
- `worldInfo()`, `perf()`, `perfReset()`.
- Screenshots: `screenshot(name, opts) -> info` (yields), `checkNotBlank(info, checkName)`.
  opts: `ui=false` world only (captured after world rendering, before any
  interface or in-world UI such as nameplates), `hideHud=true` hide HUD panes,
  `settle=N` ticks before capture (default 2), `stable=true` wait until the
  player is grounded and still, `dir` subdirectory (default `shots`). The file
  is `<outDir>/<dir>/<name>.png` and is registered as a `screenshot`
  artifact. `info` has `ok, path, width, height, mean, darkFraction, colors`.

The scenario also has every client Lua API: `world` (WorldClient bindings),
`player`, `status` (the main player's status controller), `interface`,
`camera`, `input`, `celestial`, `universe`, `chat`, `root`, `sb`, ...

## 5. `t.world` forwarding

`t.world.<name>(...)` calls `sbtestWorld[name](...)` inside the player's
current **server** world, with the same names and arguments as the sim tier:

1. `sbtest_client.lua` packs the arguments (`{args, n}`, nil-safe) and calls
   `testing.worldCall(name, payload)`.
2. C++ calls `UniverseServer::executeForClient(connectionId, ...)` on the
   in-process server, which runs the lambda synchronously while holding that
   world thread's lock (the same mechanism admin commands use).
3. The lambda finds or creates a bridge Lua context in that `WorldServer`
   (`LuaWorldComponent`, i.e. server `world` bindings, scripts
   `/sbtest/lua/client_world_bridge.lua` which `require`s
   `/sbtest/lua/sbtest_world.lua`) and invokes
   `sbtestBridgeCall(name, payload)`, which `xpcall`s `sbtestWorld[name]`.
4. Results (all return values) come back as JSON; Lua errors become
   `t.world.<name> failed: <traceback>` errors in the scenario.

Calls are synchronous: no ticks pass, the result is available immediately.
Entities spawned server-side appear on the client one or two ticks later
(`t.waitUntil(function() return world.entityExists(id) end, 60)`). One bridge
context exists per server world; it is never destroyed before exit (doing so
off the world thread could race the world's Lua engine).

The bridge context gets the same C++ `testing` host callbacks as the sim tool
(`source/game/scripting/StarSbtestWorldCallbacks.cpp`: worldInfo, setTile, fillRect,
setLiquid, setTimeOfDay, setGravity, placeDungeon, damage, stat, resource,
statusEffects, ...), so every `[host]` helper in `sbtest_world.lua` works here too
(guarded by `client/smoke/world_bridge`). The sim-only `player*` helpers do not: drive the
player with `t.client.*`. `t.world.info()` here returns the shared basic fields
(size, timeOfDay, dayLength, threatLevel, worldId, worldParameters), not the sim's
spawnPoint/floor.
`t.world` is not available with `connect` (out-of-process server): calls raise
an error.

## 6. Performance numbers

`perf()` returns, since the last `perfReset()` (or scenario start):
`seconds, frames, updates, avgRenderFps, avgUpdateRate, renderFps,
updateRate` (engine's own monitors) and distributions
`{count, mean, p50, p95, p99, min, max}` in milliseconds for `frameMs`
(wall time between rendered frames), `updateCpuMs` (time in
`ClientApplication::update`, which includes the client world update and, in
singleplayer, waiting on server world locks), `renderCpuMs` (time in
`ClientApplication::render`, CPU side of GL submission). The client runs at its
normal 60 Hz target with vsync off and sleeps for spare time, so `frameMs`
sits near 16.7 ms unless the frame is over budget; the CPU costs are the
better regression signal. `result.json` also gets `client.perf` for the whole
scenario.

## 7. Determinism and visual baselines

Done by the host: fixed window size, fixed zoom, fixed interface scale, vsync
off, no cursor in frames, no splash/loading/intro cinematics, deterministic
fixture player look, weather forced to `clear`, natural spawning off, frozen
time of day when `timeOfDay` is given, `settleFrames` wait after arrival, the
cursor parked right of the player at start (so it faces right).

Guidance for scenario authors:
- Use the arena or an instance world with a fixed day length; for celestial
  worlds pass `timeOfDay`.
- Take shots with `stable=true` (player grounded and still) or lock the
  camera with `t.client.setCamera(pos)`; the camera follows the player with
  smoothing otherwise.
- Prefer `ui=false` for world visuals; HUD panes animate (e.g. status bars).
- Entities with idle animations, particles and projectile trails are not
  frame-locked to the scenario; compare with a tolerance.

Measured run-to-run differences: see section 9.

Baselines live in `testing/baselines/screenshots/<scenario-id>/<shot>.png`,
where `<scenario-id>` is the short id with `/` kept as directories (e.g.
`client/smoke/enter_world/arena.png`).

## 8. Results, exit codes, failures

`result.json` follows DESIGN.md section 7 plus a `client` object:
`{phase, processWallSeconds, bootSeconds, worldReadySeconds,
startupToFirstTickSeconds, world, perf}`. `engineLog` counts warnings and
errors logged during the run.

Exit codes: 0 pass/skip, 1 fail, 2 error/timeout, 3 setup error (bad config,
Root/asset failure, player creation failure, scenario file failing to load,
world never reached, unsupported world type). Failures before the scenario starts still write `result.json`
with `status: "error"` and `error: "setup error (<phase>): ..."`.
A wall-clock watchdog thread writes `status: "timeout"` (exit 2) if the
process is still running after `wallTimeout`; checks reported so far are
rebuilt from `events.jsonl` into that result. After `finish` the process
`_exit`s immediately (`fastExit`); otherwise the watchdog forces the exit if
shutdown takes over 20 s.

## 9. Timings and measured determinism

Vanilla profile, 1280x720, Intel Meteor Lake (Mesa), while another agent was
compiling (numbers from one full pass; repeats vary by ~0.5 s):

| scenario | boot (process start -> title skipped) | startup -> first scenario tick | scenario wall | process total |
|---|---|---|---|---|
| smoke/enter_world | 4.2 s | 7.5 s | 0.3 s | 7.8 s |
| ship/ship_view | 4.2 s | 6.1 s | 1.5 s | 7.6 s |
| planet/surface_view | 4.3 s | 12.4 s (planet generation) | 1.5 s | 13.9 s |
| ui/inventory | 3.9 s | 7.1 s | 1.0 s | 8.1 s |
| movement/walk_jump | 3.9 s | 7.1 s | 4.4 s | 11.6 s |
| combat/melee_monster | 4.0 s | 7.2 s | 1.3 s | 8.5 s |
| projectile/visual | 4.1 s | 7.5 s | 0.8 s | 8.3 s |
| perf/many_entities | 4.1 s | 7.4 s | 9.4 s | 16.8 s |
| tools/shot (arena, 2 spawns) | 4.0 s | 7.1 s | 1.1 s | 8.2 s |
| multiplayer/connect (+server) | 4.0 s | 7.3 s | 1.2 s | 8.5 s |

With Frackin' Universe: boot ~16.6 s, first tick ~21 s. The ~3 s between boot
and first tick in the arena is world creation + `settleFrames` (1 s).

Perf (perf/many_entities, 40 gleaps on screen): frame 16.3 ms mean / 20.7 ms
p95, update CPU 5.3 ms mean (1.3 ms empty), render CPU 4.1 ms mean (3.3 ms
empty), 61 fps.

Run-to-run pixel differences, 3 runs each, run 1 vs runs 2 and 3
(`changed` = any channel differs, `>8` = differs by more than 8/255):

| shot | changed | >8 | notes |
|---|---|---|---|
| smoke/enter_world arena | 0.00-0.07 % | 0.00-0.07 % | HUD only |
| smoke/enter_world arena_noui | 0 % | 0 % | bit exact |
| ui/inventory inventory/crafting/codex | 0-0.02 % | 0 % | |
| projectile/visual midflight | 0.42-0.44 % | 0.42-0.44 % | projectile/smoke particles at slightly different phase |
| combat/melee_monster (3 shots) | 0.05-0.27 % | 0.04-0.27 % | monster idle animation/AI position |
| planet/surface_view (spawnPoint, frozen noon) | 0.5-2.1 % | 0.06-0.17 % | grass/plant wind sway, critters |
| perf/many_entities | 4.9-5.0 % | 4.9-5.0 % | 40 monsters wander |
| ship/ship_view | 20-77 % | 0.3-30 % | the starting star system is random per new character, so the space background differs; sleeping "z" particles; ship pet moves |

What remains nondeterministic: entity AI and idle animations (monsters,
NPCs, pets), particles, plant/grass wind, the fixture player's ship location
(space backdrop), planet arrival point without `spawnPoint`, and transient
UI (planet name banner, item pickup message, chat fade) in `ui=true` shots.
Use `ui=false`, lock the camera, prefer the arena, and compare with a
per-shot tolerance (e.g. allow ~1 % pixels > 8 for scenes with entities;
ship shots need a mask or a very loose threshold).

## 10. Limitations

- One scenario per process (boot is ~5-10 s vanilla).
- `dungeon` world specs are not supported; `planet` only maps a type to a
  fixed vanilla coordinate (other mods' universes may differ).
- `t.world`, `timeOfDay`, `weather`, `noMonsters` need singleplayer.
- Real-time only: the client runs at 60 Hz wall-clock; there is no
  fast-forward (the server world threads run independently in real time).
- Screenshots are taken from the back buffer at the end of `render()`
  (before ImGui overlays) or right after world rendering for `ui=false`.
- The window size is passed to the SDL platform through the env var
  `SBTEST_WINDOW_SIZE` (set by test mode itself before the window exists),
  because the offscreen driver cannot resize its surface later.
- ImGui writes `imgui.ini` into `dist/` (cwd), as in normal play.
- Natural death (e.g. a fall) ends in the respawn cinematic and a warp back to
  the ship; check `t.client.player().dead` / `world` if a scenario misbehaves.
