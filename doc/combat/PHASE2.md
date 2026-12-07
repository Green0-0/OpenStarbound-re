# Phase 2 common brief (test weapons, traits, cards, sandbox)

You are one of eight agents working in parallel in the same tree
(`/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re`, notes in `CLAUDE.md`).
Phase 1 is done, built and tested: engine hooks (`doc/combat/engine.md`), movement
(`doc/combat/movement.md`), item limbo (`doc/combat/limbo.md`) and the Lua weapon core
(`doc/combat/framework.md`: READ IT FULLY, it is the API you code against; then read the
core code and the reference weapons/traits it describes, they are working examples).
Owner's spec: `doc/combat/SPEC.md`. Contract: `doc/combat/DESIGN.md` (section 0 ground
rules and section 5 process rules bind you).

Verified working in game: reference sword/staff/gun (basic, charge bar, charged x1.2,
secondary, energy gain, ammo pips and pickups), sourceData round trip, pierceCount /
scale / bounces, status hooks.

Rules
- Do NOT run the game, the sim/client test tiers or builds. Only the orchestrator tests.
  You may run `testing/sbtest static` (fast lint of JSON/Lua) and the offline Lua mock
  harness in `testing/tools/re_mock/` (`lua`/`lua5.4` on PATH; read `mock.lua`,
  `weapon_env.lua` and a `t_*.lua` example) to execute your Lua without the game. Do so.
- Stay in your own files. The core (`assets/re/scripts/re/*`, `reweapon.lua`,
  `reability.lua`, `reweaponanimation.lua`, `/re/combat.config`) is shared by all eight
  agents: if something is impossible without a core change, make the smallest surgical,
  backwards-compatible `Edit` (never rewrite or reformat a core file, re-read the region
  right before editing because others edit concurrently) and list it in your report.
  Engine C++ changes: only if truly unavoidable, tiny, syntax-checked per DESIGN section 5,
  and reported prominently (the orchestrator must rebuild).
- New art: reuse vanilla sprites/animations/sounds first (unpacked vanilla assets:
  `/home/user/Documents/Games/OpenStarbound-Re/.cache/unpacked-vanilla/`); otherwise
  generate with Python+Pillow and keep the generator script next to the art. Every asset
  path you reference must exist (vanilla or yours): missing images/sounds are test
  failures. Check each referenced path.
- Quality bar from the owner: "Everything should be visually clean and responsive/fluid
  (animations where necessary)". Wind-up, active frames and recovery must read clearly;
  inputs must never feel dropped; effects must match their hitboxes.
- Write sbtest scenarios for what you build (sim for numbers, client for screenshots;
  patterns: `testing/assets/sbtest/scenarios/sim/combat/re_*.lua`,
  `client/combat/re_weapons.lua`; docs `testing/README.md`, `testing/docs/sim.md`,
  `testing/docs/client.md`). Tag them `combat` plus your area. Do not run them. Keep each
  under ~10 s of sim time where possible.
- Final report under 500 words: files, what each thing does, core/engine edits made,
  what is unverified, what the orchestrator should test first.
