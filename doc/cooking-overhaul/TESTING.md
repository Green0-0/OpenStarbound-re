# Cooking overhaul: test plan (orchestrator)

Owner of this file and of the e2e / sandbox scenarios: S1. Subagents never run these; the orchestrator
does, in the order below, and routes failures to the owning agent. Read `testing/out/latest/summary.md`
after every step. Exit 2 = not verified.

## 0. Commands, in order

```sh
# 1. lint (JSON/patch/Lua syntax of assets/cook, assets/sandbox, scenario headers)
testing/sbtest static

# 2. build once the C++ agents (E1-E3) are done (detached; wait for the marker)
testing/sbtest build --detach            # -> testing/out/build-<tree>.done

# 3. assets load and validate, both profiles (vanilla must load the cook assets without errors)
testing/sbtest assets --profile fu
testing/sbtest assets --fast

# 4. pure generation in a world context (fast; if these fail nothing downstream is meaningful)
testing/sbtest sim --profile fu --filter sim/cooking/e2e_recipe_roll --filter sim/cooking/e2e_effectiveness_latents

# 5. queue / player runtime, end to end
testing/sbtest sim --profile fu --filter sim/cooking/e2e_eat_queue_drain --filter sim/cooking/e2e_force_eat \
                   --filter sim/cooking/e2e_campfire_standard_food --filter sim/cooking/e2e_casual_hunger

# 6. the debug world furnishes itself
testing/sbtest sim --profile fu --filter sim/cooking/sandbox_cooking_layout

# 7. everything cooking in sim (adds the owners' scenarios: queue_message, eat_item, meat_tag,
#    farm_tagged_seed, weapon_hooks, weapon_food_e2e, ...) and the vanilla profile
testing/sbtest sim --profile fu --tags cooking
testing/sbtest sim --tags cooking

# 8. client (real rendering; serial, ~10-25 s each with FU)
testing/sbtest client --profile fu --filter client/cooking/e2e_death_clears_queue
testing/sbtest client --profile fu --filter client/cooking/e2e_eat_gauge --filter client/cooking/sandbox_kitchen
testing/sbtest client --profile fu --tags cooking        # also client/ui/cook_gauge (E3) and others

# 9. after looking at the PNGs listed in summary.md: baselines for the screenshot scenarios
testing/sbtest calibrate --profile fu --filter client/cooking/e2e_eat_gauge          # dry run, then --yes
testing/sbtest calibrate --profile fu --filter client/cooking/sandbox_kitchen        # dry run, then --yes

# 10. regressions elsewhere
testing/sbtest changed --plan && testing/sbtest changed
```

`--profile fu` is the target configuration (the cook assets include FU). The vanilla runs prove the
cook assets degrade gracefully: scenarios that need FU-only items (brewing stations, FU crops) skip those
parts (they log which), and `e2e_casual_hunger` / `e2e_campfire_standard_food` still apply.

## 1. What each scenario proves

| scenario | tier | proves | depends on |
|---|---|---|---|
| `sim/cooking/e2e_recipe_roll` | sim, planet `garden` | `world.cookWorld()` exists, is well formed (`tier = clamp(round(threat),1,7)`), stable over calls and time; `pickRecipe` / `rollRecipe` are deterministic for the real tag and for 6 planet types x 7 tiers x 12 seeds; recipes picked inside their `tierWindow`; recipe tier = planet tier; T7+ planets give T7; uid format `<world id>/<recipe>/<seed>`; no duplicate buff ids; positive values within the food cap; fixed buff count = `slots.fixed[tier]` (>= 1), total within fixed + random slots; tradeoffs negative; recipe points within `B(t) x 1.1 + refunded tradeoff points` and at least half of `B(t)`; seeds and planet ids vary the result; moon / asteroids roll nothing | E1 (`cookWorld`), G1, D1, D2 |
| `sim/cooking/e2e_effectiveness_latents` | sim, arena | `cookgen.cook` effectiveness 0.75 / 0.90 / 1.00 with 0 / 1 / 2 slots from the recipe's planet (>= 3 stays 1.00); a single-matchable-slot recipe reaches 1.00 with one; untagged ingredients = no planet, no latents; recipe buffs x effectiveness (L/C modes; S/T unscaled), latents added unscaled; at most 5 latent contributions, the rest in `dropped` (exercised when the data offers > 5, logged otherwise); the same variety in several slots / a bigger stack contributes once; `cook` deterministic | G1, D1-D2, crops/meats data |
| `sim/cooking/e2e_eat_queue_drain` | sim, player | real item consumption consumes exactly one `cook_food` and queues it (name, amount = fill, colour, icon); `cook.eat` messages append in order; `food` = queue sum; `cookTotals` = sum(value x amount / maxFood) for linear, non-hard-capped buffs; `stat`/`value` buffs move the player's stats by total x scale; lowering `food` drains the oldest entry, then the next; totals shrink accordingly; natural hunger drains the oldest and leaves the newest; a rise from a non-cook source appends a plain buff-less entry | E1 (consumable), R1, I1 (item), G1 |
| `sim/cooking/e2e_force_eat` | sim, player | at a full gauge a `cook_food` can still be eaten (no `wellfed`), enters whole at the newest end, the oldest entries are trimmed so the sum stays `maxFood`; totals follow | E1, R1 |
| `sim/cooking/e2e_campfire_standard_food` | sim, player | every existing campfire food has a static `cookFood` with a negative buff and no `foodValue`; a raw crop is weakening standard food with less fill; eating one (real item) queues it, the totals go negative and stats move | C1, R1 |
| `sim/cooking/e2e_casual_hunger` | sim, player | `playermodes.config` casual `hunger = true`; the food resource is not reset to full, drains over 30 s, the queue follows (metric `casual_food_drain_per_second`) | C1, R1 |
| `sim/cooking/sandbox_cooking_layout` | sim, instance | the `sandbox_cooking` world builds; the setup stagehand runs; spawn open with a floor; soil tilled; kitchen counter, coffee machine, campfire placed (brewing stations logged); 6 chests filled, tagged stacks are real cookgen ingredients, one planet per planet chest; 8 plots with plant tags, every rarity present | S1 + G1, data |
| `client/cooking/e2e_eat_gauge` | client, arena | the full client path: 3 rolled foods eaten by using the items -> queue, `food` = sum, totals non-empty; shots of the gauge, its tooltip, a force eat at full gauge, the inventory with a food stack | E1, E3, R1, I1 |
| `client/cooking/e2e_death_clears_queue` | client, arena | death (health 0) -> respawn on the ship -> no buff entries (at most one plain entry), `cookTotals` empty, food full, `powerMultiplier` back to its pre-food value | E1 (death hook), R1 |
| `client/cooking/sandbox_kitchen` | client, instance | the debug world on the client: stagehand report logged, stations / chests / plots present; shots of each zone; the kitchen pane of every station kind with learned recipes and ingredients in the bag; the pane opened by pressing E at the counter; harvest of the ripe legendary plot (tagged drops logged); the Cooking Lab pane | S1, K1, C3 |

Not duplicated here (owned elsewhere): `client/ui/cook_gauge` (E3: synthetic queue, low-food flash, plain
fallback), `sim/cooking/queue_message` (R1: exact share numbers, defense), `eat_item`, `meat_tag`,
`farm_tagged_seed`, `weapon_hooks`, `weapon_food_e2e`.

Fixtures: `testing/assets/sbtest/fixtures/cook/cook_e2e.lua` (helpers, global `CK`) and the test-only status
effect `sbtest_cookprobe` (`cookprobe.lua`: messages `sbtestCook.state / setFood / setProperty / ping`), which
lets a sim world script read `cookQueue`, `cookTotals`, `food` and stats of the server-mastered player.

### Assumptions a failure may point at (check before blaming the runtime)
- `cookgen.cook` ingredients = list of item descriptors (matches cookgen.lua as built); it returns
  `nil, match` when unsatisfied, reported as `cookgen_cook_<recipe>` with the missing slots.
- `crops.config` / `meats.config` (D1) were not in the tree when these were written; the helpers accept a
  flat map or a `crops` / `items` / `meats` sub-table, like cookgen.
- Death: the queue holds one plain entry after the revive refill (orchestrator update to DESIGN 7.2).
- `e2e_campfire_standard_food` expects a raw crop's fill below a cooked campfire food's fill ("tiny fill").
- The sim death path cannot be observed (the sim removes a dead player), hence the client scenario.
- Sensitivity: break once, e.g. set `effectiveness.oneMatch` to 0.8 in `cookgen.config` (e2e_effectiveness
  fails `effectiveness_with_1_matching_slots`), or drop the `cook.eat` push in `queue.lua` (e2e_eat fails).

## 2. Manual checklist: debug scenario "Cooking Lab"

Title screen -> debug -> Gameplay -> **Cooking Lab** -> Launch (use `../run.sh` with FU loaded).

1. Arrival: hint message; the Cooking Lab pane is open. Escape does NOT close it (open the inventory and
   press Escape: only the inventory closes); F5 and the pane's x button hide / show it, never twice. Pane shows "Ready" (red text = cookgen
   missing). Food bar visible (casual has hunger) and slowly draining.
2. Stations (left to right): kitchen counter, fermenter, distillery, winepress, mashing tun, coffee machine,
   campfire. Pressing E on each of the first six opens the kitchen pane titled for that station; the campfire
   opens the vanilla crafting window with standard food only.
3. Pane: Planet `forest`, Tier `T3`, Count 3 -> **Learn**: output lists 3 recipes with buffs. Open the kitchen
   counter: the kitchen-station ones are listed (others under their stations).
4. **Give recipes**: 3 `cook_recipe` items; hover shows recipe, tier, planet, inputs, buffs; left click learns.
   Same seed twice -> identical recipe (determinism); change tier -> different budget size.
5. Chests: open each; crop / meat / fish names and recoloured icons per planet; tooltips show variety, rarity
   colour, planet and latents. The last chest has untagged crops and specific inputs (milk, sugar...).
6. **Full set** (Match 2) then cook it at its station: preview says 100% ("2 ingredients from the recipe's
   planet"). Repeat with Match 1 (90%) and Match 0 (75%). With a one-typed-slot recipe, one match = 100%.
   Latents: more than 5 shown greyed; the same variety twice counts once.
7. Ingredients: Type `fruit`, Rarity `legendary` -> **Give x20**: output shows the latents; cook with it and see
   the latents added at full value.
8. Eat: **Eat 3 kinds** -> gauge shows 3 coloured chunks with icons, oldest left; hover the gauge: tooltip with
   foods, shares and summed buffs. **Totals** prints `cookTotals`; **Stats** shows the moved stats.
9. **Food %** 50 -> **Set**: oldest chunk shrinks first. **100** -> a grey plain chunk appears at the right.
   **Eat 1** at full gauge (force eat): the oldest is pushed out, the new chunk appears at the right.
10. **Give 5** foods, eat one by hand from the hotbar: same result as the message path; no "well fed" block.
11. **Campfire** standard foods: eating one adds a chunk with negative buffs (red in tooltip, Stats go down).
12. **Die**: respawn (ship); back in the lab (Reset or warp): queue = one plain chunk, Totals empty, food full.
13. Monster `poptop` -> **Spawn** -> **Kill** (or fight it): meat drops; tooltip names the monster, this world,
    and latents; a second poptop from the same world shows identical latents.
14. Farm: harvest the ripe plants (first of each pair): drops are tagged with the plot's variety (legendary
    plot recoloured, rarity colour in the tooltip); seedlings grow slower the rarer they are. **Seeds** gives
    tagged seeds that keep their variety when planted on the strip.
15. **Rebuild** clears and refurnishes the room (report in the output); **Clear** empties the queue (food 0).
16. Vanilla profile (no FU): the lab still launches; missing stations are reported in red by Rebuild.
