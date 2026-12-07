# Cooking overhaul: the kitchen pane and stations (K1, DESIGN 8.3)

## Files
| Path | What |
|---|---|
| `assets/cook/interface/cook/kitchen.config` | Scripted pane (plain `ScriptPane`, no metagui). Layout, per-station titles, typed-slot icons. |
| `assets/cook/interface/cook/kitchen.lua` | Widgets only: list, slots, preview, count, tooltips. |
| `assets/cook/scripts/cook/kitchencore.lua` | All logic, no widget/world access (global `cookKitchen`): recipe entries, slot matching, auto-fill, effectiveness reason, max count, preview, cook (consume + give), player inventory adapter. |
| `assets/cook/scripts/cook/kitchenstation.lua` | `onInteraction` override for the one scripted station (FU's upgradeable wooden cooking table). |
| `assets/cook/interface/cook/*.png` + `gen_kitchen_art.py` | Generated art: window frame (vanilla crafting header/footer widened, body drawn in the vanilla crafting palette), list rows, swatch, planet marker, MAX button. Re-run `python3 gen_kitchen_art.py` (needs Pillow and `../.cache/unpacked-vanilla`). |
| `assets/cook/objects/**.object.patch` (26) | Station patches, below. |
| `testing/tools/cook_kitchen/t_kitchen.lua` | Offline test (plain `lua5.4`, real cookgen and data): 35 checks. |
| `testing/assets/sbtest/scenarios/sim/cooking/kitchen_cook.lua` | Sim scenario (real player inventory). |
| `testing/assets/sbtest/scenarios/client/cooking/kitchen_pane.lua` | Client scenario (screenshots). |
| `source/game/StarPlayerInventory.cpp` | One-line engine fix (`// cook:`), below. |

## Opening the pane
Stations use `"interactAction": "ScriptPane"` and
`"interactData": { "baseConfig": "/interface/cook/kitchen.config", "station": "<kind>", "title": "..." }`
(`BaseScriptPane` merges `baseConfig` with the rest, so `config.getParameter("station")` works). Optional
`title` / `subtitle` override the per-station defaults in `kitchen.config:stations`. The title icon is the
station's own inventory icon (via `pane.sourceEntity()` + `world.entityName`) when it is at most 24x24, else
`/interface/crafting/culinaryarts.png`. The engine closes the pane when the player walks out of reach.
Any script can open it: `player.interact("ScriptPane", { baseConfig = ..., station = "fermenter" }, entityId)`.

## Stations
`station` kinds are the `recipes.config` station names: `kitchen`, `fermenter`, `distillery`, `winepress`,
`mashingtun`, `coffee` (the coffee machine's recipes say `coffee`, not `coffeemachine`).

| kind | objects (source) |
|---|---|
| kitchen | woodencookingtable (vanilla; FU makes it upgradeable), outpostcookingtable "Chic Cooking Table" (vanilla), apexkitchencounter, avalicuttingboard, tribalkitchencounter, plantkitchencounter, medievalkitchencounter, humankitchencounter, hylotlclassickitchencounter, frontierkitchencounter, borealcounter, industrialcounter1/2, neoncounter, pristinekitchencounter, protectoratecounter, slimecookingtable, fuokeahitechcounter, fuokeahitechoven, honeytable, nightarstove (FU) |
| fermenter / distillery / winepress / mashingtun | FU starbooze objects (`fruitpress.object` is `winepress`) |
| coffee | coffeemachine (vanilla file, replaced by FU) |

This is every object whose crafting filter contains `craftingfood` (vanilla + FU, verified by grep over both
unpacks) plus the brewing stations. Decisions:
- **honeytable**: all its other recipes (`honeytable` group: honey straws, honey ham, honey bread...) are foods
  C1 removes, so it becomes a plain kitchen; the honey jars stay at the honey jarrer.
- **nightarstove**: had `campfire` + `craftingfood`; it is now a kitchen only. Standard (campfire) food is made
  at the campfire and the 23 ovens/stoves, which stay vanilla crafting.
- **fuokeahitechoven** is an oven but sat in `craftingfood`, so it is a kitchen (keeps its title "Hi-Tech Oven").
- **woodencookingtable**: FU's `upgradeablecraftingobject.lua` answers `onInteraction` with the crafting
  window, so the patch also appends `/scripts/cook/kitchenstation.lua` (array-of-arrays patch, `test /scripts`
  first, so the vanilla profile only gets the static interaction). The upgrade to "Chef's Kitchen" lived in the
  crafting window and is no longer reachable; already-upgraded tables keep their look. Station tier is
  irrelevant to cooking (spec).
- winepress and mashingtun have no recipes in `recipes.config` yet: their pane shows "No recipes known".
Patches to FU files are ignored in the vanilla-only profile.

## Layout (448x339 interface px)
- Left: **RECIPES** list (count of known recipes in the strip). Rows: dish icon (recoloured with the recipe's
  hue), name, planet name, tier `T4` in the tier colour (I1's `cookitems.tierColor`), colour swatch
  (`cookgen.buffColor` of the recipe's buffs). Learned recipes of this station kind (`player` property
  `cookRecipes`), then the always-known generic recipes (`"generic": true`, same station; R9: butter, caramel,
  cheese, chocolate, bottled water). Sorted: cookable first, learned before generic, tier descending, name.
  Rows that cannot be cooked with the current inventory are darkened. Hover = the recipe card tooltip text
  (`cookitems.recipeDisplay`) plus "You can cook N". Search box (name, planet, recipe id).
- Right top: dish icon, name (the variant name once the slots are filled), "Tier N - planet", Fill, Food/Drink.
- **INGREDIENTS**: up to 8 slots (2 columns x 4). Each: slot (the real item, count = the input's count, vanilla
  item tooltip on hover), a gold planet marker when the item is from the recipe's planet (planet-matchable
  slots only), line 1 = type ("Fruit x2") or item name, line 2 = variety name in its rarity colour plus stock,
  or "click to choose" / "none in inventory". An empty typed slot shows a ghosted type icon (vanilla produce
  icons).
  - **Several stacks per slot.** A slot draws from an ordered list of stacks (other varieties of the same
    type, or the same exact item; one exact item spread over several bags is already one stack). For N
    cooks `cookKitchen.alloc` takes the items in list order (specific-item slots first, then typed slots with
    fewer candidates, so shared stacks go where they are needed). The slot shows the first stack used, then
    "+N more", the total held, or "(k short)".
  - **Auto-fill** (also on selecting a recipe and whenever the inventory changes) lists every matching stack:
    recipe's planet first (planet-matchable slots), then most summed latents, then largest stack.
  - **Drop** an item from the cursor onto a slot to put that exact item first in the slot's list (it stays on the cursor; cooking
    counts and takes from the cursor too, and the inventory takes it back when closed). Wrong type -> message.
  - **Click** a slot to cycle which stack goes first; **right-click** clears it (stays empty until Auto-fill). **Clear** empties all.
- **PREVIEW**: effectiveness at the right (green 100, yellow 90, orange 75) and as first line its reason
  ("1 ingredient from Foo III b (2 for 100%)", "No ingredient from Foo (1: 90%, 2: 100%)"...). With all slots
  filled: exactly the lines of the cook_food tooltip from `cookitems.foodDisplay(cookgen.cook(...).food)`
  (final buffs, latents with source, dropped latents greyed, on-eat). Incomplete: the recipe's 100% buffs.
- Footer: status ("Can cook 3", "Cooked 3 x Frostmelon Jam", errors in red), count spinner (wraps 1..max),
  count box, MAX, Cook.

## Planet match of a slot (majority rule)
A matchable slot counts as "from the recipe's planet" when **more than half of its items by count** are from
that planet (e.g. 3 of 4, not 2 of 4; a 1-item slot needs that item). Same rule in `cookgen` (`assign`,
`planetMatch`, small edit marked `cook (K1)`) and in the pane's reason text. The allocation takes planet stacks
first, so effectiveness can only drop for counts that run past the planet stacks; the preview always shows
the value for the chosen count. Latents are de-duplicated by variety by cookgen as before (each variety in
any slot contributes once, at most 5 contributions).

## Cook flow (robust to inventory changes)
`cook()` re-reads the inventory, re-applies the selection, then `cookKitchen.cook`:
1. live max = the largest N whose allocation succeeds with exact counts (`player.hasCountOfItem(desc, true)`);
   0 -> refused. The count is clamped to it.
2. `cookgen.cook(cookRecipe, ingredients, count)` with the allocation as pre-assigned entries
   (`{ descriptor, count, slot = i }`, several per slot, cookgen.md), before anything is taken.
3. per stack (summed over slots): `player.consumeItem(desc x n, false, true)` (exact) and a recount;
   any failure gives back what was already taken and reports, nothing is cooked.
4. `player.giveItem({ name = "cook_food", count = outputCount x N, parameters = { cookFood = food } })`.
   Generic recipes give `{ name = output, count = outputCount x N }` and skip cookgen.
   Everything given (output and rollback) goes out in stacks of at most the item's `maxStack`
   (`cookKitchen.giveStacks`): the engine clamps a descriptor's count to `maxStack`, so one `giveItem` of
   2 bottled water (maxStack 1) used to hand out 1.

## Vanilla-only profile
- Generic recipes whose `output` item does not exist (e.g. `fubutter`) are not listed, and `cook` refuses
  (consuming nothing) if the output item cannot be created.
- `recipes.config` dish icons point at FU sprites; a `cook_food` whose `cookFood.icon` is missing cannot be
  instantiated (the engine drops it after the ingredients were taken). The pane replaces a missing icon with
  `/items/generic/food/tier1/meatstew.png` (directives kept) before giving, and uses the same fallback in the
  list. (I1's `cookitems.DEFAULT_FOOD_ICON` `/items/generic/food/meatstew.png` does not exist in vanilla.)

## Engine fix
`PlayerInventory::consumeItems` counted each bag with a non-exact `available(one)` and then consumed
`exactMatch` from it: with a same-name stack of another variety in an earlier bag, the exact consume failed
silently (starAssert only) and the wanted variety was never taken. Now `available(one, exactMatch)`.
Covered by `sim/cooking/kitchen_cook` (untagged decoy stacks placed in every bag).

## Tests (not run by K1)
- `lua5.4 testing/tools/cook_kitchen/t_kitchen.lua` (offline, ran: 65/65 pass, incl. the maxStack regression and the multi-stack / majority / rollback / pin / blank cases).
- `sim/cooking/kitchen_cook` (tags cooking, item, ui; player): listing per station, auto-fill planet
  preference, max 3, effectiveness 1.0 / 0.75 agreeing with cookgen, cook of 3 takes the home stacks first, exact variety
  consumed, foreign stacks and decoys untouched, cook_food x3 with `cookFood.recipe/uid`, refusal after an
  inventory change consumes nothing, generic recipe gives its plain item.
- `client/cooking/kitchen_pane` (tags cooking, ui): see the header for what each shot shows. Clicks are
  computed from pane coordinates (centred pane); a miss only fails `cook_button_gives_cook_food` softly.
- `client/cooking/sandbox_kitchen` (S1) opens the pane for every station kind.
