# OpenStarbound-re: notes for agents

C++17 fork of the Starbound engine (OpenStarbound), being overhauled: combat, movement,
enemies, projectiles, bosses, planets, ships, game modes. Vanilla assets are not in git:
`assets/packed.pak` is a symlink to `../Assets/packed.pak`.

## Build (Linux, this machine)

- `. ../env.sh` first (vcpkg in ~/vcpkg, user-local ninja/zip, overlay ports; there is no sudo).
- `cd source && cmake --build --preset=linux-release -j 6`, or `../build.sh`, or
  `testing/sbtest build --detach`. Binaries go to `dist/`. Never exceed `-j 6` (15 GB RAM).
- Full build ~15-20 min, incremental 1-3 min (linking ~1 GB debug binaries is slow).
  Tool calls time out at 10 min: run builds detached and wait on a marker file.
- Play: `../run.sh` (uses `dist/sbinit.config`, saves in `dist/storage/`; tests never touch it).

## Testing: read `testing/README.md` before changing anything

`testing/sbtest` is the test entry point. Minimum before reporting a change as done:

```sh
testing/sbtest changed --plan   # what your diff affects and which tiers/tags to run
testing/sbtest quick            # static + core unit + fast asset validation + sim smoke (~1-2 min)
testing/sbtest changed          # the tiers/tags your diff maps to
```

Read `testing/out/latest/summary.md` after every run. Exit 2 (INCOMPLETE / NOTHING RAN)
means not verified. To *see* the game: `testing/sbtest shot ...` prints PNG paths; open them.
New gameplay features need new scenarios (sim for numbers, client for screenshots): see
`testing/docs/sim.md` and `testing/docs/client.md`. The framework contract is
`testing/DESIGN.md`; keep it in sync if you change the framework.

Test hooks in the engine (`source/client/StarClientTestMode.*`,
`source/game/scripting/StarSbtestWorldCallbacks.*`, `source/testing/`) are inert in normal
play; keep them working when refactoring the client application, renderer or world server.
