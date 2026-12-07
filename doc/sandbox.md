# Debug scenarios ("sandbox" manual testing mode)

Title screen **debug** button -> scenario list -> **Launch**. A scenario is data
(a `.debugscenario` file) plus Lua scripts; the engine exposes generic primitives
and assumes nothing about what a scenario does. Everything lives in the asset
source `assets/sandbox/` (`_metadata` name `sandbox`); delete that folder and the
feature is gone (the C++ stays inert: the button simply is not there).

Code: `source/client/StarDebugScenario.{hpp,cpp}` (runtime, Lua tables, binding
registry), `source/frontend/StarDebugScenarioSelect.{hpp,cpp}` (definition
parsing + selection pane), small hooks in `StarClientApplication.cpp` and
`StarTitleScreen.cpp`. Selection pane layout:
`/interface/debugscenario/debugscenarioselect.config`.

## Writing a scenario

1. Copy `assets/sandbox/debugscenarios/hello/` to `debugscenarios/<id>/`, rename
   `hello.debugscenario` to `<id>.debugscenario`, set `"id"`.
2. Edit the definition and scripts. Any asset source (a mod too) can add
   scenarios: they are discovered with `assets->scanExtension("debugscenario")`.
3. In game: the list is rescanned every time it is opened; `/reload` reloads
   scripts (the host script re-initialises itself after an asset reload).

### Definition format (as implemented)

```jsonc
{
  "id" : "combat",            // optional, default: file name. [A-Za-z0-9_.-], max 64; storage folder name
  "name" : "Combat Testing",  // default: id
  "description" : "long text, shown in a scroll area",
  "category" : "Combat",      // default "Other"; list is grouped by category
  "order" : 20,               // sort key inside a category (then name)
  "icon" : "icon.png",        // optional, relative paths resolve against the definition's folder

  "player" : {
    "mode" : "temporary",     // "temporary" (default) | "select" (normal character selection first)
    // temporary player only:
    "species" : "human", "name" : "Tester", "gender" : "female",
    "bodyColor" : 0, "hair" : 0, "shirt" : 0, ... ,   // same choice indices as character creation
    "difficulty" : "casual",                        // casual | survival | hardcore
    "shipUpgrades" : { "shipLevel" : 1 },           // default {"shipLevel":1}: repaired T1 ship, not the broken T0
    // both modes:
    "admin" : false,          // server admin flag (NB: admins take no damage)
    "invulnerable" : false,   // persistent "invulnerable" stat
    "items" : [ "torch", { "name" : "torch", "count" : 20 } ]   // ItemDescriptors, given on arrival
  },
  "universe" : { "persistent" : false },  // keep <storage>/debug/<id>/universe between launches
  "world" : {                 // initial warp; omit = stay on the ship
    "type" : "instance",      // ship | instance | celestial | warp
    "name" : "sandbox_combat",               // instance: must exist in /instance_worlds.config
    "uuid" : "<hex>", "level" : 1,           // instance, optional
    "coordinate" : "CelestialWorld:x:y:z:planet[:moon]",   // celestial
    "warp" : "InstanceWorld:outpost",        // warp: any warp string
    "spawn" : [x, y]          // optional, player is moved there on arrival
  },
  "scripts" : [ "host.lua" ],          // client-side host scripts: init(), update(dt), uninit()
  "serverScripts" : [ "server.lua" ],  // for scenario.serverCall
  "bindings" : [ "worldgen" ],         // native Lua tables by registered name
  "hud" : true,               // false hides the HUD panes (see below)
  "config" : { }              // free-form, scenario.config()
}
```

Every script / serverScript must exist (checked when the list is built); bad
files are listed in red with the error instead of crashing anything. Unknown
`bindings` are reported when launching.

### What happens on launch

* Storage: `<storage>/debug/<id>/player` and `.../universeclient` are wiped and
  recreated; `.../universe` too unless `universe.persistent`. The app's
  `PlayerStorage`, `Statistics` (no statistics service: no achievements) and
  `UniverseClient` are swapped for ones pointing there, and the local
  `UniverseServer` uses `.../universe`. On return to the title everything is
  swapped back, so the real `storage/player` and `storage/universe` are never
  read or written by a scenario. The zoom level is restored on exit.
* Player: a new temporary character (intro marked complete: no protectorate
  mission, no intro cinematic). With `"select"` the chosen character is *copied*
  (its `.shipworld` too) into the scenario storage; the original is never saved.
* The universe is private (not joinable over IP / P2P).
* Phases: `connecting` (player in a world, admin / invulnerable / items applied)
  -> `warping` (only with `world`, 60 s timeout) -> `settling` (30 ticks, spawn
  applied) -> `running` (host scripts start).
* Failures before `running` (bad world, missing instance, timeout, Lua bindings
  that throw) return to the title screen with the normal error screen.
  Errors while running (host script errors, failing `serverCall`s that are not
  caught, ...) are logged, shown as a red chat line + HUD message, and the
  session stays up (the host script stops; `/reload` or restart revives it).
* Way out: `scenario.exit()`, the Esc menu's normal quit, or any error. You end
  up back in the scenario list.

## Host scripts

Run in their own context on the client LuaRoot, updated every client tick, with
everything universe-client scripts get (`world`, `root`, `sb`, `interface`,
`chat`, `camera`, `input`, `celestial`, `universe`, `team`, `voice`, `renderer`,
`clipboard`), plus `player`, `status`, `scenario` and the requested bindings.
UI is made the normal way, e.g.
`player.interact("ScriptPane", "/debugscenarios/<id>/pane.config")`.

`scenario` and the bindings are registered on the scenario's own
`UniverseClient` (via `UniverseClient::setLuaCallbacks`), so **every
ScriptPane** opened while the scenario runs has them too. They vanish with the
scenario's UniverseClient when it ends.

## `scenario` API

| call | |
|---|---|
| `scenario.id()`, `scenario.definition()`, `scenario.config()` | the normalized definition (`definition().path` = asset path) |
| `scenario.phase()` | `"connecting"`, `"warping"`, `"settling"`, `"running"` |
| `scenario.exit()` | back to the scenario list (deferred to the end of the tick) |
| `scenario.restart()` | full relaunch (fresh storage, same definition / selected character) |
| `scenario.warp(spec, [animate=true])` | `spec`: a warp string or a `world` object as in the definition |
| `scenario.worldId()` | printed WorldId of the player's world |
| `scenario.setCameraOverride(pos or nil)`, `scenario.cameraOverride()` | free camera; X wraps, Y is clamped; sectors stream in around the camera |
| `scenario.setSpectator(bool)`, `scenario.spectator()` | ghost mode, see below |
| `scenario.setHudVisible(bool)`, `scenario.hudVisible()` | HUD panes only |
| `scenario.setFullBright(bool)`, `scenario.fullBright()` | turn world lighting off (everything fully lit); survives warps |
| `scenario.serverCall(name, args...) -> json` | calls global `name` in the server scripts (raises a Lua error on failure; use `pcall`) |
| `scenario.setData(key, json)`, `scenario.getData(key)`, `scenario.data()` | shared store for host + panes (+ server scripts); `nil` deletes |
| `scenario.inputFocus()` | true while a text box has focus or the Esc menu is open |
| `scenario.reportError(message)` | log + red chat line + HUD message |

**Spectator** (`setSpectator(true)`): persistent stats `invisible`,
`invulnerable`, `statusImmunity` (category `debugscenarioSpectator`); every tick
collision and gravity are disabled through `ActorMovementController`
control parameters, the player is parked at the camera position (so the server
keeps simulating what you look at), hands are emptied and fire / use are
released; ClientApplication ignores movement / interact / emote keys. HUD panes
are hidden. If no camera override exists, one is created at the current camera
and dropped again when spectating ends; after a warp it restarts at the player.
Default controls: `require "/debugscenarios/lib/freecam.lua"`, call
`freecam.init(params)` and `freecam.update(dt)` (WASD / arrows pan, Shift
faster, wheel / PageUp / PageDown / `=` / `-` zoom via `camera.setPixelRatio`;
params: `speed`, `fastMultiplier`, `zoomStep`, `minZoom`, `maxZoom`,
`alwaysActive`).

**HUD**: `"hud": false` / `setHudVisible(false)` / spectator dismiss the action
bar, status pane and team bar; windows (scenario panes), chat and
messages stay. The main bar (top right buttons) cannot be hidden without
touching MainInterface. `interface.setHudVisible(false)` is the full F1 hide
(it also hides all windows).

**serverCall**: singleplayer only. The first call in a world creates a
`LuaWorldComponent` from `serverScripts` on that WorldServer (tables `world`
(server), `root`, `sb`, `universe` (server), and a small `scenario` with `id`,
`config`, `definition`, `getData`, `setData`); later calls reuse it. Runs
synchronously under the world lock (`UniverseServer::executeForClient`).
Contexts are never destroyed before the universe server has stopped; a context
that errored is replaced on the next call. Arguments / results are JSON.

## Native bindings (C++ extension point)

```cpp
// source/client/StarDebugScenario.hpp
struct DebugScenarioContext { ClientApplication* app; UniverseClientPtr universeClient;
  UniverseServerPtr universeServer; WorldPainterPtr worldPainter; MainInterfacePtr mainInterface;
  Json definition; };
typedef function<LuaCallbacks(DebugScenarioContext const&)> DebugBindingFactory;
void registerDebugScenarioBinding(String const& name, DebugBindingFactory factory);
```

Add one line to `registerBuiltinDebugScenarioBindings()` in
`StarDebugScenario.cpp` (that is where `"worldgen"` ->
`makeDebugWorldgenCallbacks` is registered). The factory runs once per launch,
after the MainInterface exists and before any pane; the table is published as
a global named after the binding (names of standard tables are refused).
Capturing the context's shared pointers is fine: the tables are replaced with
empty ones when the scenario ends, which releases them. Keep work done on the
server's objects under the world lock (`UniverseServer::executeForClient`).

### `worldgen` maps (World Generation Testing)

`worldgen.renderMap{mode, maxWidth, maxHeight, step, samples, threads, region, background, parameters, seed}`
renders a map from the world's `WorldTemplate` on background threads
(`source/game/StarDebugWorldMap.*`). Modes: `terrain` (default; caves dark on
bright ground), `material`, `structure`, `biome`. Without `region` it renders
the whole-world overview; with `region = {x0, y0, x1, y1}` (tiles, x wraps) a
detail map of that region (both can exist at once). `samples` (1..4 per axis)
averages several samples per pixel. Poll `worldgen.mapStatus()`: overview
fields at top level (`state`, `progress`, `image`, `imageSize`, `step`,
`region`, `legend`, ...) and the detail map under `detail`; partial images are
published while rendering. `image` names are canvas textures
(`"runtime:<name>"`, see `CanvasWidget::setRuntimeImage`), drawn with
`canvas:drawImageRect`. `worldgen.cancelMap(which)`, `worldgen.clearDetailMap()`,
`worldgen.renderLiveMap{step, mode, region}` (generated tiles of loaded
sectors). A `WorldTemplate` is not thread safe (unsynchronized block and
terrain selector caches), so every render worker uses its own instance from a
per-world pool.

## Scenario `arsenal` (Arsenal & Movement Lab)

Hands-on lab for the re-combat framework (`doc/combat/framework.md`) and the clean
movement (`doc/combat/movement.md`). Instance world `sandbox_arsenal`, generated by
`assets/sandbox/dungeons/sandbox/arsenal/gen_sandbox_arsenal.py` (rerun after editing; it
writes the dungeon, the wall sign images, `sandbox_arsenal_layout.json` = every coordinate
Lua and the tests use, and `sandbox_arsenal_preview.png`, a mock-up to look at). Sprites
and pane configs: `debugscenarios/arsenal/tools/gen_art.py`.

| where | what |
|---|---|
| hub | racks with every item that has a `reWeapon` config, by category (`sandboxarsenallocker`); trait bench (opens `/interface/re/traitbench/traitbench.config`); card dispenser; trait editor; weapon console; enemy spawner for the arena (the combat sandbox machine with this layout) |
| range (left) | dummy stands (`sandboxdummystand`): each keeps a `sandboxdummy` monster or `sandboxdummynpc` NPC alive and shows DPS over 5 s (D), last hit (L), peak DPS (P); interact = reset. Distance lane 3 / 10 / 20 / 30 tiles, creature / NPC / boss (`reBoss`) / 1 HP (dies, respawns) / elemental weakness, cluster of five, wall cover, attacking dummy (`sandboxturret`: cadence, telegraph, damage, projectile or melee zone) |
| course (below) | lane B: coyote ledge, jump buffer strip, drop-through platforms, corner correction slabs, gap series; lane A: sprint strip, jump ruler, slopes, platform stairs, water; fall tower with marked ledges |

The player is **not** an admin (admins take no damage); god mode is a toggle in the weapon
console. Keys (scenario `config.keys`): F5 weapon console, F6 movement tuning, F7 movement
HUD, F8 teleport, F9 range readouts.

How it is wired:

* Panes are one canvas each, drawn by `debugscenarios/arsenal/lib/ui.lua` (immediate mode);
  shared helpers in `lib/common.lua`. They work without the scenario host script, so the
  world can also be entered directly (`/warp instanceworld:sandbox_arsenal`, sbtest).
* The persistent status effect `sandboxarsenallab` is the only script context with the
  player's `mcontroller`. Panes talk to it through status properties `sandboxArsenal.*`:
  `move` (parameter overrides, applied with `controlParameters` every tick), `flags`
  (infinite energy / ammo through `re.weaponState` / `re.refill`), `teleport`, and it
  publishes `telemetry` (speed, air / ground time, jump height and length, coyote and
  buffer timings) and `base` (default parameters). It is inert outside this world.
* Dummy statistics are world properties `sandboxArsenal.dummy.<id>` written by the stands.
* The movement tuner's "Print patch" logs and copies a `player.config.patch` snippet.
* The trait editor rewrites `parameters.reTraits` of the held weapon. The core still
  validates the list (max traits, one legendary, category); the editor shows what it drops.

Tests: `sim/instance/sandbox_arsenal_layout`, `sim/combat/sandbox_arsenal_dummies`,
`client/combat/sandbox_arsenal` (screenshots of every station and pane), and the offline
Lua smoke test `testing/tools/sandbox_mock/t_arsenal.lua`.

## Scenario `cooking` (Cooking Lab)

Test kitchen for the cooking / agriculture overhaul (`doc/cooking-overhaul/DESIGN.md`). Instance world
`sandbox_cooking`, a shell generated by `assets/sandbox/dungeons/sandbox/cooking/gen_sandbox_cooking.py`
(writes the dungeon, `sandbox_cooking_layout.json` and the scenario's spawn). The room is furnished at
runtime by the stagehand `sandboxcookingsetup` (`debugscenarios/cooking/lib/kitchen.lua`), because the
contents need cookgen and fall back when Frackin' Universe is missing; so the world also works without
the host script (`/warp instanceworld:sandbox_cooking`, sbtest). Casual player with hunger, not admin.

| where | what |
|---|---|
| left | stations: kitchen counter (`humankitchencounter`, else `woodencookingtable`), fermenter, distillery, winepress, mashing tun (FU only), coffee machine, campfire |
| middle | chests: every plant type + meat + fish tagged with test planets forest T3, desert T3, snow T5, volcanic T6; one from this world; one with untagged crops and the most used specific recipe inputs |
| right | tilled strip, 8 plots: common / uncommon / rare / legendary, each a ripe plant + a seedling |
| far right | monster pen behind a low wall (spawn / kill from the pane) |

The **Cooking Lab** pane (`debugscenarios/cooking/ui/console.*`, layout from `tools/gen_ui.py`) opens
on arrival. It is a Hud-layer pane with `"dismissable": false` (like the worldgen control panel), so
**Escape does not close it**; inventory, kitchen pane and other windows still close on Escape as usual.
Hide / show it with **F5** (`config.paneKey`) or its **x** button (the title bar says so). The host
script tracks it through `scenario` data `cooking.paneOpen` / `cooking.closePane`, so F5 never opens a
second copy. There is no chat command (scenario host scripts cannot register one). The pane offers:
planet type / tier / seed selectors; give or learn N rolled recipes; ingredients of a type and rarity,
the same type from 3 planets, seeds, a full ingredient set; eat 1 or 3 test foods with 0/1/2 matching
slots (via `cook.eat`) or get them as items; campfire standard foods; show / clear the queue, print
cookTotals and stats, set the food resource, die; spawn monsters in the pen and kill them (tagged meat).
Rebuild re-runs the setup (`serverCall("setupKitchen", true)`). Helpers shared by pane, server and
stagehand: `debugscenarios/cooking/lib/cooklab.lua`.

Tests: `sim/cooking/sandbox_cooking_layout`, `client/cooking/sandbox_kitchen`; the full list and a manual
checklist are in `doc/cooking-overhaul/TESTING.md`.

## Limitations

* Singleplayer only (no remote server, `serverCall` needs the in-process server).
* Monsters may still notice an invisible spectator (AI targeting is untouched);
  it cannot be hurt.
* HUD hiding leaves the main bar and the quest tracker (MainInterface re-shows it every tick) visible.
* Host scripts stop at their first error (like other script components);
  `/reload` or `scenario.restart()` brings them back.
* A world that never finishes loading is detected only by the 60 s warp timeout.
* With FU or other mods, a fresh character may still get mod-specific popups or
  quests on first spawn; scenarios can close them with `interface`/pane APIs.
