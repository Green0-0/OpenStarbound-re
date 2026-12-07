# Cooking and agriculture overhaul: start here

Status 2026-12-07: implemented, built and tested (see "Verification"). All work is uncommitted in the working tree.

## What it is
Food is a buff queue. The hunger gauge holds the foods you ate (oldest left). Each food grants its buffs in
proportion to the share of the full gauge it occupies, and the oldest drains first. Eating at full gauge pushes the
oldest out, and death clears all buffs. Crops are planet varieties (common / uncommon / rare / legendary,
with latent buffs and planet tags that survive farming). Meat and fish carry latent buffs fixed per creature and
world. Recipes are blueprint cards found on planets (chests, NPC quest rewards, food merchants). They take abstract
typed inputs (starch, fruit, vegetable, legume, spice, sweetener, brewing, fungus, meat, fish) and roll fixed and
random buffs from the planet's theme and tier. They are cooked at any kitchen counter or brewing station, with
75/90/100% effectiveness depending on how many ingredients come from the recipe's planet. Campfire and loot food is
"standard food" that weakens you.

## Read in this order
| Doc | What |
|---|---|
| `SPEC.md` | the owner's spec, verbatim, plus every decision since |
| `DESIGN.md` | the implementation contract (formats, APIs, ownership) |
| `buffs.md` / `rebalance.md` | buff catalogue, budgets and themes / recipe rules R1-R9 and tier gates |
| `audit.md`, `disposition.json` | what existed in FU and vanilla and what happened to each item |
| `engine.md`, `hud.md` | C++ changes (world tag, eat hook, drop tagging, luck stats, night vision, origin stamping, gauge HUD) |
| `runtime.md` | queue.lua, weapon hooks (re traits), body hooks, network budget, security |
| `cookgen.md`, `data.md`, `recipes.md` | the deterministic generator, data files, generated recipe list |
| `kitchen.md`, `items.md` | the cooking pane, items, builders, tooltips |
| `content.md` | every FU/vanilla patch (old cooking removal, quests and economy, agriculture, meat and fish) |
| `TESTING.md` | test commands, scenario list, manual checklist for the "Cooking Lab" debug scenario |

## Where things are
- Mod: `assets/cook/` (`re_cooking`, loads after FU). Lua in `scripts/cook/`, data in `cook/`, the pane in
  `interface/cook/`, items in `items/cook/`, plus about 1800 patch files.
- Engine: `source/game/StarCookTags.*`, plus `// cook:` edits in ConsumableItem, Player, PlayerInventory, Object,
  NetworkedAnimator, FarmableObject, Plant, PlantDrop, Monster, ItemDrop, ContainerObject, WorldServer,
  WorldClient, WorldLuaBindings and frontend/TeamBar.
- Generators (rerun after editing data):
  - `tools/cook/gen_recipes.py`, which writes recipes.config.
  - `lua5.4 tools/cook/gen_cookindex.lua`, which must be rerun after any change to buffs, crops, recipes, meats or
    wildcrops.
  - `tools/cook/gen_*`, plus `tools/cook/c1`, `tools/cook/d1` and the `gen_*.py` scripts next to the art.
- Debug: the sandbox scenario "Cooking Lab" (`assets/sandbox/debugscenarios/cooking/`, F5 pane).

## Verification (2026-12-07, orchestrator)
- Static lint, unit tests, and asset validation pass on the vanilla and FU profiles.
- Offline suites pass:
  - cookgen 137, queue 78, weapon and target 65 + 51, body 68, builders 61, kitchen 72;
  - generator `--check` runs are clean.
- All 18 cooking sims pass on the FU profile. The vanilla profile needs the final rerun after the icon fixes.
- Client:
  - Scenarios with real eating, the gauge, the tooltip, the death reset, the kitchen pane from every station, and the
    sandbox pass.
  - Screenshots were reviewed: the segmented gauge with icons, the tooltip with summed buffs, and the kitchen pane.
- Regression check: 69 non-cooking sims, all pass. Two flaked only under parallel load and pass alone.

## Known limitations and open items
- **Not implemented (excluded from rolls):**
  - `uti_capture`: FU's capture threshold lives inside capturable.lua.
  - `mob_climb`: the engine has no climbing state.
- **Vanilla-only profile:** FU-only dish art falls back to a default icon. FU-only ingredients make those recipes
  uncookable without FU. The target configuration is FU.
- **Race diets** (FU fr_diets) are untouched, as decided. Rock and robot races' special foods are now weakening
  standard food, so those races need a pass when diets are reworked.
- **Recipe-card origin:** chests and drops stamp the origin world. Quest rewards and merchant purchases roll on the
  world where the card is first held.
- **Recipe-card display:** a card's rarity border and price refresh only when the item is rebuilt.
- **re combat traits:** `anti_fire`, `anti_ice`, `anti_electric` and `anti_poison` (in your re framework, not
  cooking) treat any resistance > 0 as attuned. FU gives poptops a flat 0.1 resistance, so these traits trigger
  against all of them. The cooking `off_anti_*` buffs use a stricter rule.
- **Recipe sizes:** caps are loosened per the owner (8 slots, 24 items).
- **Effectiveness:** counts matching slots (majority rule within a slot).
