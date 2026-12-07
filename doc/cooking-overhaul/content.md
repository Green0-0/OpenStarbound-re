# Cooking overhaul: content agents (C1-C4)

Each content agent owns its own section.

## C4: meat and fish

### Items (`cookMeat`, builder)
Patches add `"cookMeat"`, `"builder": "/items/buildscripts/cook/buildmeat.lua"` (I1) and
`"cookBaseBuilder": "/items/buildscripts/buildfood.lua"` (I1's builder runs it first, so rotting tooltips keep
working; `itemAgingScripts`/`rottingMultiplier` untouched):

| item | cookMeat | file |
|---|---|---|
| alienmeat, rawpoultry, rawbacon, rawham, rawribmeat, rawtentacle | meat | `assets/cook/items/generic/meat/*.consumable.patch` |
| rawfish | fish | `items/generic/meat/rawfish.consumable.patch` |
| fulobster | fish | `items/generic/food/fulobster.consumable.patch` (FU) |
| fupest | meat | `items/generic/food/fupest.consumable.patch` (FU) |
| meatchunk | meat | `items/generic/meat/meatchunk.consumable.patch` (FU; the intermediate is squashed by the recipe pipeline; legacy stacks still fill a `meat` slot, untagged) |

Not tagged on purpose: cooked meats, kibble/robosnax (campfire), humaneyeball/severedear/faceskin, race-mod
meats FU patches (kelbetmeat, sandcrawlermeat, avikanmeatchunk: not loaded). Milk, eggs, cheese, butter stay
generic (no `cookMeat`, never tagged).
**Shared patch paths**: other agents that must change these items (C1: `foodValue`, `learnBlueprintsOnPickup`
of fulobster/fupest, standard food) append ops to these files instead of creating a second patch at the same path.

### Helper `/scripts/cook/tagdrop.lua` (global `cookTag`)
| function | does |
|---|---|
| `cookTag.kindOf(name)` | the item's `cookMeat` or nil (cached) |
| `cookTag.world()` | `world.cookWorld()`; nil when the binding is missing, or on a client that is not in a world yet (empty tag) |
| `cookTag.meat(item, monsterType, worldTag?, elite?)` | descriptor; tagged `{kind=<cookMeat>, monster, world, elite?}` |
| `cookTag.fish(item, catch, worldTag?, monsterType?)` | as above, plus `catch` for `kind "fish"` |
| `cookTag.tagItem(item, source, count?, params?)` | -> descriptor, tagged(bool); `source` = `{monster, catch, elite, world, position}` or a function returning one |
| `cookTag.spawnTagged(item, pos, source, count?, params?, vel?, intangible?)` | `world.spawnItem` with tagging |
| `cookTag.wrapWorld(source)` | wraps this context's `world.spawnItem`, `containerPutItemsAt`, `containerAddItems`, `containerStackItems`; returns `restore()`; idempotent |
| `cookTag.withSource(source, fn, ...)` | runs `fn` wrapped, restores, returns its results |
| `cookTag.objectSource()` | source from the object's `cookSource` config (`catch: "@liquid"` = liquid at the object) |
| `cookTag.liquidAt(pos)`, `cookTag.catchAt(pos, worldTag?)` | liquid name; catch = liquid, else primary biome, else world type |

Rules, identical to E2's `Monster::destroy`: only items with `cookMeat` are tagged, `kind` = the item's `cookMeat`,
an existing `cook` parameter is never overwritten, and without a world tag nothing changes (vanilla behaviour).
`item` may be a name, a descriptor (`name`/`item`, `count`, `parameters`/`data`) or a drop-option array.
Tags of one source on one world are identical, so they stack.

### Sources
| source | how | tag |
|---|---|---|
| Monster deaths (hunting, ranch animals killed, golemancer-grown poptops/raptors, `lobster` monster, generated swimming fish) | engine (E2) | `{kind, monster, world, elite?}`; fish from generic swimming monsters have no `catch` |
| Fishing (48 `/monsters/fishing/**` types) | `/scripts/cook/fishcatch.lua` appended to `baseParameters.scripts`: remembers the liquid at spawn and the pool landedState sets; in `die()` it sets the drop pool to nil and rolls it itself | `{kind:"fish", catch:<liquid, e.g. "water">, monster:<fishing type>, world}`; prizes untouched |
| Ranch produce (`dropMonsterHarvest`; behaviour tree and kheAA harvest turret) | `/scripts/cook/farmable.lua` added to `farmable`/`farmable2` behaviour scripts; requires FU's `farmable.lua` (behaviour scripts are an unordered set, `require` is de-duplicated) then `harvestwrap.lua` wraps the global | meat items only: `{kind, monster:<monster.type()>, world}`. No current harvest pool contains meat (milk, eggs, wool, ores...), so today this changes nothing; it covers future/other pools. Ranch meat comes from killing, i.e. E2 |
| Lobster trap / pest trap (`fupesttrap.lua`) | `objectsource.lua` appended; `cookSource` `{monster:"lobster", catch:"@liquid"}` / `{monster:"mousecritter"}`. A put onto an existing untagged stack stays untagged so old stock keeps stacking | lobster: `{kind:"fish", catch:<liquid>, monster:"lobster", world}`; pest: `{kind:"meat", monster:"mousecritter", world}` |
| Elder altar, autopsy table (`embalmingtable`) | `objectsource.lua`, `cookSource {monster:"corpse"}` | `{kind:"meat", monster:"corpse", world}` (world where processed) |
| Heck bushes 1-10, heck lights 1-2, bloodbloom | patches move `smashDropOptions` to `cookSmashDropOptions`, add `scripts: [/scripts/cook/smashmeat.lua]`, `scriptDelta: 0`; `die(smash)` drops one random option like `Object::destroy` (only when smashed) | `{kind:"meat", monster:"heckbush" / "bloodbloom", world}`; fleshstrand untagged |
| Golemancer `.evo` | nothing to do: meat is an input, matched by `world.entityName` (tags ignored); the grown monsters drop meat through E2 | n/a |
| `isn_meatplant` | **decision: meat**, `{kind:"meat", monster:"isn_meatplant", world:<the plant's cook.world>}`, so farmed meat keeps its planet like crops. Harvest is `FarmableObject::harvest` (C++), which E2 tags only for `cookCrop` items: **request to E2**: in `FarmableObject::harvest`/`cookDropItem`, items with `cookMeat` get `{kind:cookMeat, monster:<objectName>, world:<cook.world of the farmable, else cookWorldTag>}`. Growing trays (C3, `isn_unifiedgrowingtray.lua`) can do the same with `cookTag.meat(item, "isn_meatplant", seedTag.world)`. Until then this meat is untagged ("no planet") | |

Left untagged ("no planet", legal): dungeon/chest/NPC loot pools with meat (`deadloot`, `meatBasic`, floran
village, `basicMonsterTreasure` on elduukhar NPCs), extraction lab honey -> alienmeat, bee apiary meat drops,
merchants/Infinity Express, `fumysterioustrashbag`, tentacle tree `rawtentacle` (count 0 anyway). Pandora's box
farmable monsters (`pandorasboxsimplefarmablemonster.lua`) produce no meat; `harvestwrap.lua` can be appended to
their `scripts` if that changes.

### For D1/G1 (`meats.config`, `cookgen.meat`)
Pseudo monster names used by C4 (not monster types, give them traits or let them fall back to planet themes):
`heckbush`, `bloodbloom`, `corpse`, `isn_meatplant`. Real types used: `lobster`, `mousecritter`, the 48
`fishing*` types. Fish tags from engine kills of swimming monsters (smallfish, fufish ...) have no `catch`: use the
monster's traits (aquatic) then.

### Vanilla safety
Every script degrades to vanilla behaviour without `world.cookWorld` (no tag; fishing leaves the engine drop pool
in place; traps/altars/ranching call the original functions unchanged; smash drops are still dropped). The FU-only
patches (heck, traps, elder objects, fulobster/fupest/meatchunk, farmable2) target files missing in the vanilla
profile.

### Test
`testing/assets/sbtest/scenarios/sim/cooking/meat_tag.lua` (tags `cooking, meat, monster`, not run): kills 16 hens
and expects every dropped `rawpoultry` to carry `{kind:"meat", monster:"hen", world == world.cookWorld()}` (E2);
checks `cookTag.meat/fish/spawnTagged` (milk untagged, existing tags kept); with FU, smashes `heckbush1` and expects
alienmeat + rawtentacle tagged `monster "heckbush"`.

## C2: quests, quest generation, treasure, merchants and shops

The C2 files are 56 `.patch` files plus one new pool file (`treasure/cook.treasurepools`) in `assets/cook/`. `tools/cook/gen_c2_content.py` generates them from the
unpacked vanilla and FU caches (it is idempotent, so run it again after cache changes). It builds a vanilla-only view
and a merged vanilla+FU view of every target, so the same patch works in both profiles:
- List edits use OpenStarbound's value-based ops (`"search"`: remove or replace the first matching element, and do
  nothing when nothing matches). One op is emitted for each occurrence, and nothing depends on array indices.
- Each group sits in its own sub-array behind a `test` that its parent path exists, so a path that is missing in
  one profile only skips that group (debug log).
- I checked this offline by applying every patch to both views: no removed food is left in any patched list,
  and every group applies in the FU view. `sbtest static` passes.

**Removed set**: `disposition.json` `removed_cooked_foods`, minus non-food shop outputs (armour, blocks,
`fu_lootbox`, `unstableparticles`...), minus the R9 generic ingredients (`chocolate`, `caramel`, plus
`bottledwater`, which is plain water), minus FU farm harvests sold by the shadow store (`blizzberry`, `capriole`,
`vashtaclaw`, `itahead`, `zathitails`, `lumivine`, `crystalplantedible`, `darklightblossom`). Those are crops, so
they belong to C3. 371 items remain.
**Substitute** for a removed food in loot (deterministic):
- body parts and joke foods become `alienmeat`;
- fish dishes become `cookedfish`;
- drinks become `bottledwater`;
- meat dishes become a campfire meat;
- everything else becomes a campfire vegetable dish (`bakedpotato`, `roastedcarrot`, `popcorn`...).

The item `cook_recipe` (I1) goes in unrolled. Pinned recipes use `parameters.recipe` with D2 ids.

### Quests
- **FU booze questline** (`quests/fu_questlines/outpost/booze/`, starboozenpc). It keeps all 12 ids and
  prerequisites, so `scienceoutpost_foodShop` (needs `5wort`), the `vina_plush` stock (needs `9merrymead`) and the
  FU quest list all still work. It now teaches recipe brewing:
  - `1boozekit`, `2brew_a` and `3hops` are unchanged.
  - `2brew_b` asks for 2 wheat. Its reward is bottles, sugarcane seeds and a pinned `cook_wartwine` recipe.
  - `2brew_c` asks for grapes 2, wartweed 2 and sugar 1.
  - `2brew_d` asks you to brew any dish (`cook_food` x1).
  - `4malt` becomes "Barrel Wood": bring 2 `darkwoodmaterial`.
  - `5wort` becomes "Fizz": bring `fu_carbondioxide` and 2 hops. Reward: `cook_wheatbeer`.
  - `6beer` asks for `cook_food` x3.
  - `7distill` asks for 1 each of apple, pear, grapes and peach. Reward: `cook_rectifiedspirits`.
  - `8spirits` asks for `cook_food` x1. Reward: `cook_taelonmead`.
  - `9merrymead` asks for `cook_food` x1. Its reward (`vina_plush`) is kept.

  These checks use FU `main.lua` `gatherItem`, which goes through `player.hasItem({name})` and matches by name
  only, so any `cook_food` counts. A dish the player already carries satisfies a step. That is accepted: nothing
  is consumed.
- `kevin_tasks/create_clothingfabricator3b` used to ask for 200 `babyheadonastick`, a joke recipe dropped by R8.
  It now asks you to cook 20 dishes of anything (consumed, turned in to Kevin). The 3c-3e chain is unchanged.
- `khe_stuff/khecoinbreadcrumb` and `khecrystalbreadcrumb` used `giveBlueprints` with removed recipes. That is now
  `[]`, and the rewards are pinned `cook_miracleambrosia` and `cook_soulleafspritz` recipes, which keeps the
  "get recipe" flavour. `kevin_feedkhe` still has its prerequisites.
- Vanilla `quests/food/firstcrops`: rewards one `cook_recipe` and has new completion text. `hoe` and
  `wateringcan` give seeds that still exist, so they are unchanged.
- No change needed:
  - Vanilla `protectorate`: `confiscateItems` lists oculemonade and chocolate. It only takes them away, so it is
    harmless. `human_mission1` has no food.
  - Bees `7combs` and the genetics quests do not depend on food (the audit hits were `fu_lootbox` false positives).
  - `quests/madness/madnessdata.lua` only checks whether you hold "weird stuff".

### Quest generation
- `pools/cookedfood.config` is now `["cook_food"]`.
- `questpools/common.config` `cooking` no longer uses recipes (vanilla recipes for removed foods would ask for the
  impossible). It is now a leaf like `fetch`: `isCookedFood` gives "cook N dishes", which the gift chain can use.
- `templates/cooking.questtemplate`: the `ingredients` and `recipes` parameters are dropped, the text is new ("cook
  any dish you know"), and the static reward is `cook_recipe` x1.
- `pools/gifts.config`: the 28 removed foods are removed and `cook_food` is added once.
- `pools/farmable.config`: fixes the vanilla pair `coffeeseed -> coffee` to `coffeebeans`.
- No change needed:
  - `barteritems` uses `shroom`, which is a crop, by name.
  - `hatrecipes` uses fabric and glass.
  - The `craft` quest only plans items that other pools ask for.
  - The `farming` template uses crops by name.
  - `cake` and `luckydip` in template `example` fields are cosmetic.
- **NPC quest rewards**: `treasure/questrewards.treasurepools`. The low, medium and high reward bags get
  `cook_recipe` at weight 0.5 (about 30% of bags). The high bag rolls the new pool `cookRecipePair`
  (`assets/cook/treasure/cook.treasurepools`, a fill of two single cards), because `cook_recipe` has maxStack 1 and
  `["cook_recipe", 2]` would be clamped to one card. Every other entry is count 1. Chest cards get their planet from
  E1's `cookOrigin` stamping.

### Treasure
- `cook_recipe` added to every level of these chest pools (the share is per roll; chests roll 1-5 times):
  - `basicTreasure`: 1.5%. Through `basicChestTreasure`, `smallChestTreasure` and `weaponChestTreasure`, this
    reaches almost every vanilla and FU dungeon or biome chest.
  - `valuableTreasure`: 4%.
  - `ffbasicTreasure` and the 10 FU biome chest pools that bypass it (atropus, beechest, chem, elder, metallic,
    metallicbig, primeval, rainforest, shadow, wasteland): 1.5%.
  - Tenant rent `villagerGift`, `merchantGift` and FU `futenantLoot`: 3%.
- `extradungeons` `extrafood` (147 cooked foods) is rewritten. Every level has the campfire foods plus
  `cook_recipe` (about 3%).
- Removed foods are replaced in place, keeping weight and count, in:
  - `biome`, `fftreasure`, `elduucommon` (kahla becomes `bandage`), `fuquesttreasure`, `futreasurepools` and
    `smashable` (corpse loot becomes `alienmeat`);
  - `futenantloot`, `tenantgifts` `tarGift`, and `microdungeons` `vendingtreasure` (popcorn and water);
  - `madness` (precursor brain harvest: the 0-price beer becomes 0-price water).
- Ship lockers (`shiplocker` `starterTreasure`, `nightarstart`): 4 `cannedfood` become 1 `cook_recipe` and 3
  campfire foods. The recipe stays unrolled until it is first held on a plant-bearing world (I1).
- Monster drops: `garflippTreasure` garflipp becomes `rawfish`, and `hunting` horkulsausage becomes `rawham`. C4's
  monster-drop tagging then tags them.
- Not touched: `cropharvest` (C3), fishing pools (C4), monster meat pools.

### Merchants and shops
- `npcs/merchantpools.config`: removes 207 removed-food entries across 19 pools.
  - Chef, bartender, barkeep, barista, parlor, itamae, fool cook and Elduukhar pub sell `cook_recipe` (rarity 0.5,
    0.7 for the chef, price 400).
  - The chef also sells campfire foods.
  - The shroom merchant's tier 2 sells roasted mushrooms and shroom.
  - Food goods sells potato and toast.
  - Any level left empty gets campfire food.
- `npcs/unsorted-anid/humansmuggler.npctype`: orphanpaste and poutine are removed.
- Vending: removed drinks and snacks are taken out of `interactData/items`, and plain stock is added (water,
  chocolate, popcorn, toast):
  - lab vending machine;
  - human vending machine;
  - Hylotl drinks;
  - Protectorate lobby;
  - station vending machine;
  - Peacekeeper donut vendor (all 5 donuts removed);
  - Corsair minibar (the rums are removed, water is added);
  - Infinity Express (cannedfood and soda removed).

  Terramart and the aether vending machines sell nothing that was removed.
- `interface/scripted/spaceStation/spaceStationData.config`: cannedfood, oculemonade, reefcola and soda are taken
  out of `potentialStock`.
- `interface/scripted/cropshipper/cropshippergui.config`: 148 removed foods are removed from `acceptItems`. Crops
  are matched by name, so varieties still sell.
- In-map dungeon shops (FU tiled parts with the stock in an embedded parameters string): the string is replaced
  behind a `test` on its exact old value. The files are weaponsfactory `largeroom6`, fungalden `tunnel3`,
  japaneseruins, letheiafacility, penguinhighway, letheiafleet, outlawmine `base3`, ninjapagoda `room3` and
  wizardabode `base3` and `smallroom6`. Food objects placed as decoration are left alone.

### Left to others / not done
- `player.config` and `fupeglaci.species` default blueprints, the elder scroll desk `initialRecipeUnlocks`, the
  coffee window config and `collections/cooking.collection` belong to C1.
- Ranch `scripts/actions/monsters/farmable.config` belongs to C3/C4. `cropharvest` belongs to C3.
- Booze steps 1 (`boozekit`) and the brewing stations depend on C1 keeping the station unlocks after it removes
  the `booze1` research node.
- Test (not run): with FU, start `2brew_b` and check that the reward is a `cook_recipe` with `recipe=cook_wartwine`.
  Roll `basicChestTreasure` at level 3, 1000 times, and expect `cook_recipe` in about 3-5% of chests. Generate a
  questgen arc with `cooking` and check that it asks for `cook_food` and pays `cook_recipe`. Open the chef
  merchant and check that it sells no removed foods.

## C1: old cooking removed, standard food, research, collection

All JSON patches below are in `assets/cook/` at the target's path. The generator and the audit queries that
produced them live outside the repo (`/tmp/claude-1000/cook-c1/gen.py`, `classify.py`, run on the merged
vanilla+FU pickle of `audit-scripts/load.py`). Every patch set that edits an existing value first `test`s the
merged vanilla+FU value, so a changed upstream file makes that one set a no-op instead of corrupting it; all
sets were applied to the merged view offline and none was a no-op. `testing/sbtest static --path assets/cook`
passes.

### What "removed" means
`REMOVED` (374 items) = `disposition.json` `removed_cooked_foods` restricted to food-type items (category
food/preparedFood/drink/cookingIngredient or a `foodValue`; the list also held shadow-store armour, dark matter...
which stay), minus kept items, plus the brewing intermediates the disposition kept as campfire food
(`malt`, `darkmalt`) and `wheatsprout`, `soakedwheat`. Kept on purpose: `bottledwater` (generic drink),
`caramel`, `chocolate` (R9 generic ingredients), `slew` (ranch feed), and the FU effect plants the shadow store
sells (`blizzberry`, `capriole`, `crystalplantedible`, `darklightblossom`, `itahead`, `lumivine`,
`vashtaclaw`, `zathitails`). The items themselves are **not** deleted or limbo'd: they stay in saves and loot,
and are still edible through the legacy foodValue path (the queue records them as anonymous "plain" food). If
the owner wants them gone from saves too, `/items/re_limbo.config` (doc/combat/limbo.md) can list them by name.

### Recipes: unreachable group, not `[]`
`groups: []` is **not** unreachable: `ItemDatabase::recipesFromSubset` accepts a recipe with an empty group set
in every station when "have materials" is ticked. Removed recipes get `"groups": ["cook_removed"]`, a group no
station filters on. Neutralised (591 recipe files):
- every recipe (any station: kitchen, plating table, honey table, brewing, coffee, toaster, rain barrel,
  sprouting, madness esoteric/chemlab, shadow store...) whose output is in `REMOVED`;
- every food-type output of the food shops `fufoodstore`, `fufoodshopfloran`, `fustarbucks`, `fuburgerfool`
  (raw crops, meat, campfire food, chocolate too: untagged produce for pixels would bypass the planet system).
  Their decorative outputs (cafe mug, Starbucks sign, to-go coffee) stay. The shops become empty/decor-only;
  `fushadowstore` sells only non-food and effect plants, so it is untouched;
- plating-table basket -> crop (36): baskets are decoration now; crop -> basket stays (it is a decor recipe);
- `liquidbeer` (distillery, needs wort).

### Decorative food objects (103 recipes rewritten)
The plating-table food -> object recipes and the boozekit bottle placeables now cost pixels instead of the food:
`max(100, object price)` (FU's own `platingtable/others/*` precedent: 100 pixels). The plating table needs no
blueprint, boozekit placeables are FU default blueprints, so every decor object stays obtainable. Objects whose
food survives (cooked chicken, popcorn, baked potato, boiled rice, lobster) keep their food recipes both ways.
No decor object drops food when broken (checked), so nothing breaks. `beerkeg`: beer x9 -> bottle x9.

### Non-food recipes that ate removed food: input swapped
crew contract hobo bread -> toast; schrodingerscat (2) tearnut-butter sandwich -> tearnut x3; madness books
espresso/pitch black -> coffeebeans x2, american coffee x2 -> coffeebeans x4, spirits -> methanol; dreamer armour
(3) soul-leaf spritz xN -> soul-leaf seed x5N; khe exosuit (3) miracle ambrosia xN -> genesiberry seed x5N; BYOS
precursor teleporter puka cola -> elder fluid x5; methanol applejuice -> redapple x2; wineglass grapejuice ->
grapes x2. Left alone: esoteric garflipp recipes (garflipp still exists as loot; only its shop recipe is gone).

### Campfire
- `potatogrids`: mashed potato x2 -> potato x2. `toast`: bread + egg -> wheat + egg. Toaster `fu_toast`: bread
  -> wheat. All other campfire recipes already used raw items (crops match by name, any variety).
- Recipes left craftable only at kitchens (which now open the cook pane, K1) get the `campfire` group, so
  campfire, ovens, stoves and microwaves make them: cheese, fubutter, chocolate, caramel (R9 generic
  ingredients), meatchunk, pet food 1-4, the four FU narcotics, bottled water. Methanol (both recipes) and
  wineglass get `boozekit` (its "material" tab), since distillery/fermenter open the cook pane.
- `malt`/`darkmalt` campfire recipes are neutralised (brewing intermediates, R2).

### Standard food (DESIGN 6)
Static `cookFood` = `{recipe "standard", standard true, name, icon (absolute), directives "", tier 0, fill,
effectiveness 1, buffs [core_damage -15, core_defense -15], latents [], dropped [], onEat [], color,
rottingMultiplier (only when the item rots)}`; `foodValue` removed; `wellfed` dropped from `blockingEffects`.
`effects` keep only the FU diet effects (every `/stats/effects/food/food_basic|food_complex` effect:
plant_food, meat_cooked, frenchtoast_meal...), so race diets still fire; buff effects are stripped
(maxhealthscalingboostfood, heal_tier0/1, critchance1, runboostfood, jumpboostfood, glow, fireblock1,
regeneration01/negativehealth10). Raw crops also keep their short harmful flavour effects (`burning`,
`weakpoison`).
- Cooked (colour `#8f7556`, fill = old foodValue): every campfire output, `fu_toast`, `toastburnt`,
  `frostburntmeat`, `slushpaste` (Peglaci hand-craft survival food), `cheese`, `fubutter`, `chocolate`, and the
  animal products `egg`, `milk`. Builder -> `/items/buildscripts/cook/buildfood.lua` (I1) with
  `cookBaseBuilder` = the old builder.
- Raw (colour `#7e8a6a`, fill = old foodValue clamped to 5-10): the 42 edible crops/tree fruits with a
  foodValue, and raw meat/fish (`alienmeat`, `raw*`, `meatchunk`, `fulobster`, `fupest`). Builders untouched
  (C3 `buildcrop.lua`, C4 `buildmeat.lua`). Crop and meat files are C3/C4's: my ops are **appended as separate
  patch sets** inside their `.patch` files (marked `// cook (C1)`).
- **Every other consumable with a `foodValue` is standard food too** (orchestrator review; 338 items): the
  remaining removed cooked foods (legacy items in saves and any loot left), loot/event/madness foods
  (crunchychick x3, deliciousmeat, valentinechocolates, pizza, faceskin, greghead, brainyummy, jarredfetus,
  soylentgnome, sanityleech, snarshedgarflipps, bluejelly, pandora's box cakes), radien race foods, bee comb
  `redcomb`, `primedegg`, `greenapple`, and the effect plants with a foodValue (corvex, nailery, sweetscoop:
  raw colour, fill 5-10, their effects kept since effect plants are raw-eat effect items). Fill = foodValue
  clamped to 1-70 (pizza 200 and miracleambrosia 9 999 999 -> 70, fubloodchalice -10 -> 10). Effects keep diet
  effects plus harmful/mechanic ones (burning, weakpoison, negativehealth*, bleedinglong2, cattlepoison,
  eatself, insanity, madnessgain*/madnessloss*, booze, slow); every buff, immunity, heal and resistance is
  stripped. Builder -> I1 `buildfood.lua`, `cookBaseBuilder` = old builder (`false` if none).
  Ranch feed (`slew*`, `cattlefeed*`) and pet food (`petfood1-4`) get `cookFood` but **keep `foodValue`**:
  FU `farmable.lua` feeds animals by it, and the engine ignores it once `cookFood` is set.
  After all patches no `.consumable` has a `foodValue` without a `cookFood` (checked on the merged view).
- Still not converted: consumables without a foodValue (fusnowberry, leafshell, mint, varanberry,
  whitespineshell and the other effect plants: raw-eat effect items, no gauge fill).
- Side effects: FU ranch animals (`farmable.lua`) read `foodValue`; without it they count any food-category
  item as 10. FU's `buildfood.lua` would show "Food: 0"; I1's builders show the fill instead.

### wellfed
`/stats/effects/food/wellfed/wellfed.statuseffect.patch` -> new `cook_wellfed.lua` (same heal, no
`setResourcePercentage("food", 1)`): vanilla pinned the gauge to 100% for 2 minutes after a legacy food or an
FU madness event, which would make the queue append "plain" food and push buffs out every tick.

### Blueprints
- `player.config.patch.lua` and `species/fupeglaci.species.patch.lua`: Lua patches that drop every
  `defaultBlueprints` entry in `REMOVED` by name (FU removes vanilla blueprints by index, so index patches would be
  fragile), and add `cheese`, `fubutter`, `chocolate`, `caramel` to tier1 (R9 "always known"). Campfire food
  blueprints stay.
- `learnBlueprintsOnPickup`: removed outputs stripped from every item that taught them (76 items).

### Research (`zb/researchTree/fu_craftsmanship.config.patch`)
| node | price | unlocks after |
|---|---|---|
| cooking1 | science 200 + wheat 4 -> + plant fibre 20 | woodencookingtable, platingtable, chocolate, fubutter, meatchunk, frostburntmeat, slushpaste, fulobsterpaste, fulobsterpastetoast |
| cooking3 | unchanged (science 400) | fuwarmsoup, petfood1-4 |
| coffee | coffeebeans 5 -> glass 10 | coffeemachine, glasscoffeemug |
| booze1 | hops 5 -> darkwood 20 | boozekit, distillery, fermenter, winepress, mashingtun, rainbarrel, methanol, tacticalmug |
| booze2 | beer/spirits/darkale/... -> science 750 + bottle 10 | none (milestone) |
| booze3 | 7 booze -> science 1400 + bottle 20 | none (milestone) |
Node texts rewritten to explain planet recipes. booze2/3 are kept (not deleted) so saved research strings and
the tree layout stay valid. Not touched: madness tree `genes1` (fubloodchalice) and `weapon4`
(timewinderschnapps) unlocks, agriculture `bees1/bees2/husbandry` (C3's file): they unlock unreachable recipes,
harmless. `fu_power electronicsbasic` (potato 1) and `workbenchsnowpeople` (carrot 1) keep their crop costs
(the crops still exist by name).

### Collection
`collections/cooking.collection.patch`: title "Campfire Cooking", entries = the 31 standard cooked foods plus
caramel; their recipes get `"collectables": {"cooking": <item>}` so crafting completes them. Cooked `cook_food`
cannot be a collection entry (one item name, many dishes). Possible later: K1's pane could send the player
message `addCollectable` with a per-recipe entry. The orchestrator later cut the patched entry list to
vanilla items only (FU-only entries broke the vanilla profile).

### Casual hunger
`playermodes.config.patch`: `/casual/hunger` -> true (FU's patch only touches hardcore/survival).

### Notes for others
- K1: kept non-food recipes that only had kitchen/brewing groups were given campfire/boozekit groups (above).
  The coffee machine object still filters on group `coffee` (all removed). `elderscrolldesk*.object`
  `initialRecipeUnlocks` still list butteronastick/sourmilkandbees (unreachable, harmless).
- C2: vending machines, merchants, corsair shelf, infinity express still sell removed foods; ranch
  `farmable.config` foodlists name rustchowder/honeyham/humaneyeball/severedear.
- C3: agriculture `bees1/bees2` unlock honey foods whose recipes are neutralised.

### Files
**Recipes, beer x9 -> bottle x9** (1):
- `/recipes/starbooze/stations/`: beerkeg

**Recipes, collectable** (24):
- `/recipes/campfire/`: bakedpotato, boiledpearlpeas, boiledrice, cookedalienmeat, cookedbacon, cookedfish, cookedham, cookedpoultry, cookedribmeat, cookedtentacle, cookedtomato, popcorn, roastedcarrot, roastedmushrooms
- `/recipes/cooking/`: fulobstercooked, fulobsterpaste, fulobsterpastetoast, fupestcooked, fuwarmsoup
- `/recipes/food/`: meatkibble, robosnax
- `/recipes/okeatoaster/`: toastburnt
- `/recipes/peglaci/starter/`: frostburntmeat, slushpaste

**Recipes, decor** (103):
- `/recipes/platingtable/plating/`: alienfruitjamobject, alienfruitjuiceobject, automatoshakeobject, avesmingoicecreamobject, avesmingojuiceobject, bananacreamdonutobject, bananacreampieobject, bananaicecreamobject, bananasplitobject, beakseedbreadobject, beakseedjamobject, beakseedtartobject, bloodypussobject, boltosobject, bonbonbonbonsobject, bonbonsobject, breadloaf, breadloaf2, cactiicecreamobject, cactusjuiceobject, cakeobject, candyappleobject, candyautomatoobject, canstack, carrotcakeobject, carrotjuiceobject, cheeseburgerobject, chocolatecakeobject, choconutobject, coconuticecreamobject, coconutriceobject, coffeecakeobject, coffeeobject, cornpeckersobject, desertsalsaobject, eggshooticecreamobject, eggshootsaladobject, feathercrownjamobject, fishdumplingsobject, flatwhiteobject, fruitsaladobject, fuapplehoneypieplate, fufrostedcake, fuplaincake, gardensaladobject, grapejuiceobject, kiwijamobject, kiwijuiceobject, meatdumplingsobject, mochaobject, mushroomriceobject, neonmelonjamobject, oceanrisottoobject, oceansalsaobject, oceansurpriseobject, oculemonadeobject, oculemonmeringueobject, orphanpasteobject, pearlpeajamobject, pearlpearisottoobject, pineapplejamobject, pineapplejuiceobject, pozestobject, pussplumjamobject, reefcolaobject, reefjuiceobject, reefshakeobject, relishobject, ricecakeobject, roastdinnerobject, saltsaladobject, snowconeobject, sodaobject, specialriceobject, spookydonutobject, spookypieobject, stuffedtomatoobject, sushitray1, sushitray2, sushitray3, sushitray4, sweetpunchobject, tablecrayonbox, tomatojuiceobject, toxicjamdonutobject, toxicjuiceobject, toxictopjamobject, tropicalpunchobject, ultimatejuiceobject, volcanicsalsaobject, wartweedjamdonutobject, wartweedjamobject
- `/recipes/starbooze/decoration/`: champagnebucket, placeablealebottle, placeablebeer, placeablechampagne, placeablecyanider, placeabledarkalebottle, placeabledarkbeer, placeablelagerbottle, placeablelambicbottle, placeablemead, placeablestout

**Recipes, group +boozekit** (1):
- `/recipes/starbooze/booze/`: sb_methanol2

**Recipes, group +campfire** (11):
- `/recipes/cooking/mains/`: petfood1, petfood2, petfood3, petfood4
- `/recipes/cooking/sides/`: meatchunk
- `/recipes/cookingtable1/desserts/`: chocolate
- `/recipes/cookingtable1/sides/`: cheese
- `/recipes/narcotics/`: aethercreep, driedfayshroom, driedradleaf, fu_driedghostmushroom

**Recipes, group +campfire; collectable** (2):
- `/recipes/cooking/sides/`: fubutter
- `/recipes/starbooze/booze/`: caramel

**Recipes, group +campfire; old collectable removed** (1):
- `/recipes/cookingtable1/drinks/`: bottledwater

**Recipes, input swapped** (19):
- `/recipes/armory/armors/tier 7/`: exosuitchestkhe, exosuitheadkhe, exosuitlegskhe
- `/recipes/armory/armors/tier 8/`: dreamerchest, dreamerhead, dreamerpants
- `/recipes/campfire/`: potatogrids, toast
- `/recipes/chemlab/compounds/`: schrodingerscat, schrodingerscat2
- `/recipes/crewcontracts/`: crewcontract_hobo
- `/recipes/fu_shipcraftingtable/functional/`: fu_byosteleporterprecursor
- `/recipes/madness/`: bizarreerotica, bizarrefiction, impossibletheories, insaneramblings
- `/recipes/okeatoaster/`: fu_toast
- `/recipes/starbooze/booze/`: sb_methanol, wineglass

**Recipes, neutralised (basket->crop)** (36):
- `/recipes/platingtable/food/`: alienfruit, automato, avesmingo, banana, beakseed, boltbulb, boneboo, carrot, chili, cocoa, coffeebeans, coralcreep, corn, currentcorn, diodia, dirturchin, eggshoot, feathercrown, grapes, kiwi, neonmelon, oculemon, orange, pearlpea, pineapple, potato, pussplum, reefpod, rice, shroom, sugar, thornfruit, tomato, toxictop, wartweed, wheat

**Recipes, neutralised (brewing liquid)** (1):
- `/recipes/starbooze/booze/`: liquidbeer

**Recipes, neutralised (food shop)** (23):
- `/recipes/fucoffeeshop/`: chocolate
- `/recipes/fufoodstore/`: cherry, orange, peach, pear
- `/recipes/fufoodstorefloran/`: cookedalienmeat, cookedbacon, cookedfish, cookedham, cookedpoultry, cookedribmeat, cookedtentacle, fupest, fupestcooked, meatchunk, rawalienmeat, rawbacon, rawfish, rawham, rawpoultry, rawribmeat, rawtentacle, slew

**Recipes, neutralised (removed food)** (531):
- `/recipes/`: coffee
- `/recipes/bees/honeytable/`: applehoneystraw, grapehoneystraw, honeybread, honeyham, honeynutboltos, honeystraw, neonhoneystraw, orangehoneystraw
- `/recipes/coffeemachine/`: americancoffee, chunkymeatcoffee, espresso, filteredcoffee, fubloodchalice, pitchblack
- `/recipes/cooking/condiments/`: bluecheese, bolbohnjam, cherryjam, tearnutbutter
- `/recipes/cooking/desserts/`: applecinnamonpie, bananapudding, bloodycorpsewaffles, butteronastick, cherrycrumble, cherrypie, churros, cinnamonroll, cinnamonsugarcups, fuchocolatebar, minthumbug, ocularoobleck, tearnutbuttercookie
- `/recipes/cooking/drinks/`: awfuloffalsmoothie, bananamilk, cherryjuice, chickenjuice, fubloodchalice, fupinacolada, horchata, ictea, kadavancactusjuice, kadavanmeatjuice, kahla, kahla2, nightmarefuel, pukacola, putridpestpuree, sourmilkandbees
- `/recipes/cooking/mains/`: avikanmeal, bigbreakfast, bloodyboogerbread, boogerbread, cherryporridge, cinnamonoatmeal, cinnamonswirlbread, cthushi, eldurkey, erchiusomlette, fualgaemeal, fuerithianalgaemeal, fulemonlobster, fulobsterbisque, gnomeandveggiesandwich, idiotsandwich, leadandjsandwich, marrowsoup, plaguepestpancakes, tearnutbuttersandwich
- `/recipes/cooking/sides/`: dunebun, sewerfrieswithbacon, stuffeddunebun, wartweedsalad
- `/recipes/cooking/snacks/`: bowelchocolate, chewablemagnet, cinnamonchallenge, fierycandy, fuavikanspices, gutstoppers, hobbyglue, sentientcookie, spicebol, spidercotton
- `/recipes/cookingtable1/condiments/`: alienfruitjam, beakseedjam, desertsalsa, feathercrownjam, kiwijam, neonmelonjam, oceansalsa, pearlpeajam, pineapplejam, pussplumjam, relish, solusjam, toxictopjam, volcanicsalsa, wartweedjam
- `/recipes/cookingtable1/desserts/`: aetherdonut, apegrapes, applecrumble, avesmingoicecream, babychickpie, bananacreampie, bananaicecream, bananasplit, batteredbanana, beakseedtart, bonbonbonbons, bonbons, brineapple, cactiicecream, cake, cakevegan, campfirebanana, caramelsoggypaper, carrotcake, carrotcakevegan, chocolatecake, chocolatecakevegan, coconuticecream, coffeecake, coffeecakevegan, eggshooticecream, fruitsalad, fuapplehoneypie, fucake, fucake2, oculemonmeringue, peachpie, pearpie, plasmangoicecream, pussplumpudding, pussplumtart, ricepudding, snowcone, toxictart
- `/recipes/cookingtable1/drinks/`: alienfruitjuice, apejuice, applejuice, automatoshake, avesmingojuice, bloodypuss, cactusjuice, carrotjuice, coconutmilk, codezerches, coffee, corvexdrink, crystalcola, cyanider, flatwhite, grapejuice, kiwijuice, mocha, peachjuice, pearjuice, phaseshake, pineapplejuice, pozest, reefjuice, reefshake, slamrockshake, sweetpunch, thornjuice, tomatojuice, toxicjuice, tropicalpunch, ultimatejuice
- `/recipes/cookingtable1/mains/`: 16gbpasty, 8gbpizzap, apexfritter, automatostew, baconpancakes, boltos, bowlofbrains, cheeseburger, coralcreepcurry, cornpeckers, featherfood, fishdumplings, fishfingers, fishinabone, fishnchips, fishpie, fishstew, fusoggypaper, glowburger, hamburger, hothothotpot, meatdumplings, meatpie, meatstew, mushroomquiche, oceanrisotto, oceansurprise, oculemonstew, oilstew, omelette, pasty, pearlpeapancakes, pearlpearisotto, pineapplepizzaslice, piodia, pizzaslice, porridge, quichelorraine, reefpodsurprise, roastdinner, rustchowder, seafoodgratin, solstew, spicyribs, spookypie, stickyribs, sushi, uberdinner, wartweedstew
- `/recipes/cookingtable1/sides/`: 2kbpotage, bananacon, beakseedbread, bread, burningeyeballs, carrotbread, carrotsoup, coconutrice, corncob, eggshootsalad, eyebowls, fluffyruffs, gardensalad, hotbone, mashedpotato, mushroombread, mushroomrice, pearlpeabroth, pearlpeaparcels, ricecake, saltsalad, smash, soggysack, specialrice, spicyfeathercrown, stuffedautomato, stuffeddirturchin, stuffedtomato, sweetmeat, tomatosoup, violirootplate
- `/recipes/cookingtable1/snacks/`: bananacreamdonut, candiedcorn, candyapple, candyautomato, choconut, duncecookie, eldercookie, fleshcookie, fuchocolatechipcookie, fuchocolatechipcookie2, icecookie, luckydip, magmacookie, nutsandbolts, orphanpaste, plutoniumcookie, smallcrayonbox, solariumcookie, spikycookies, spookydonut, sweetpopcorn, toxicjamdonut, uraniumcookie, wartweedjamdonut
- `/recipes/corpsewagon/`: babyheadonastick
- `/recipes/fuburgerfool/burgerfooldrink/`: codezerches, corvexdrink, crystalcola, soda, sourmilkandbees
- `/recipes/fuburgerfool/burgerfoolfood/`: baconpancakes, cheeseburger, fishnchips, hamburger, mashedpotato
- `/recipes/fuburgerfool/burgerfoolmisc/`: orphanpaste
- `/recipes/fucoffeeshop/`: americancoffee, applecrumble, cake, carrotcake, chunkymeatcoffee, coffee, espresso, filteredcoffee, fleshcookie, fucake, fucake2, fuchocolatebar, fuchocolatechipcookie, fupeachpie, fupearpie, icecookie, magmacookie, pitchblack, tearnutbuttercookie, uraniumcookie
- `/recipes/fufoodstore/`: blam, butteronastick, chocodonut, chocolateyumyum, duncecookie, fuapplehoneypie, fucake, fucake2, fuchocolatebar, fuchocolatechipcookie, fuchocolatechipcookie2, fupeachpie, fupearpie, irradiumroll, latte, pancakes, poutine, protopancakes, pyreitecurry, sludgecone, solariumbiscuit, sushi, tearnutbuttercookie, tofu, toxicsludge, yettas
- `/recipes/fufoodstorefloran/`: babyheadonastick, baconpancakes, bloodycorpsewaffle, corpsecandy, eyebowls, fishinabone, fishpie, fishstew, fuburger, garflipp, gorgecake, grilledsneeze, honeyham, horkulsausage, hotbone, humaneyeball, licecream, magicallunch, meatdumplings, meatpickle, meatpie, meatsmoothie, meatstew, murdermeatMysteryBox, orphanpaste, roastdinner, severedear, severedheadplatter, spicyribs, stickyribs, sweetmeat
- `/recipes/madness/`: poutine
- `/recipes/madness/esoteric/`: bananapudding, snarshedmeatpickle, sourmilkandbees, uraniumcookie
- `/recipes/madness/narcotics/`: orphanpaste
- `/recipes/peglaci/kitchen/desserts/`: acutaque, redsnow
- `/recipes/peglaci/kitchen/entrees/`: berrymeat, coldmarrowpanini
- `/recipes/platingtable/food/`: alienfruitjam, alienfruitjuice, automatoshake1, avesmingoicecream, avesmingojuice, bananacreamdonut, bananacreampie, bananaicecream, bananasplit, beakseedbread, beakseedjam, beakseedtart, bloodypuss, boltos, bonbonbonbons, bonbons, bread 1, bread 2, cactiicecream, cactusjuice, cake, candyapple, candyautomato, cannedfood, carrotcake, carrotjuice, cheeseburger, chocolatecake, choconut, coconuticecream, coconutmilk, coconutrice, coffee, coffeecake, cornpeckers, desertsalsa, eggshooticecream, eggshootsalad, feathercrownjam, fishdumplings, flatwhite, fruitsalad, fuapplehoneypie, fucake, fucake2, gardensalad, grapejuice, kiwijam, kiwijuice, meatdumplings, mocha, mushroomriceobject, neonmelonjam, oceanrisotto, oceansalsa, oceansurprise, oculemonade, oculemonmeringue, orphanpaste, pearlpeajam, pearlpearisotto, pineapplejam, pineapplejuice, pozest, pussplumjam, reefcola, reefjuice, reefshake1, relish, ricecake, roastdinner, saltsalad, smallcrayonbox, snowcone, soda, specialrice, spookydonutobject, spookypie, stuffedtomato, sushi 1, sushi 2, sushi 3, sushi 4, sweetpunchobject, tomatojuice, toxicjamdonut, toxicjuice, toxictopjam, tropicalpunch, ultimatejuice, volcanicsalsa, wartweedjam, wartweedjamdonut
- `/recipes/rainbarrel/`: soakedwheat
- `/recipes/starbooze/booze/`: agedrum, alemash, amberrum, ambrosia, applecider, applemash, appleschnapps, bananaschnapps, beer, blisterwhiskey, bloodbrandy, champagne, cherrymash, cherryschnapps, cinnamonschnapps, coconutmilk, darkale, darkalemash, darkbeer, darkmalt, darkrum, darkwort, deathvodka, elderbeer, esteemedvintage, goldmead, grainwater, grapemash, grapeschnapps, greggnog, gygaxjuice, iceglobespirit, kilvratjug, lager, lambic, lavawhiskey, lightale, malt, meadbottle, meatwine, miracleambrosia, peachmash, peachschnapps, pearmash, perry, perrybottle, premiumcyanider, protovex, radienbeer, ricewine, rustmead, scumslim, shadowspirit, soulleafspritz, spirits, stout, thelusianwine, timewinderschnapps, vxspecialblend, wartwine, weyene, wheatsprout, whiterum, winebottle, wort, yeastwater

**Items** (`.patch`, "appended" = set added inside C3/C4's file) (160):
- `/items/generic/crafting/`: oceanite.item, seaweed.item
- `/items/generic/drinks/`: kahla.consumable
- `/items/generic/food/`: fu_toast.consumable, fubutter.consumable, fulobster.consumable (appended), fulobstercooked.consumable, fulobsterpaste.consumable, fulobsterpastetoast.consumable, fupest.consumable (appended), fupestcooked.consumable, fuwarmsoup.consumable, vakkisalad.consumable
- `/items/generic/food/tier1/`: bakedpotato.consumable, boiledpearlpeas.consumable, boiledrice.consumable, cookedtomato.consumable, fishdumplings.consumable, fishfingers.consumable, fishstew.consumable, meatdumplings.consumable, meatstew.consumable, popcorn.consumable, potatogrids.consumable, roastedcarrot.consumable, roastedmushrooms.consumable, toast.consumable
- `/items/generic/food/tier2/`: beakseedbread.consumable, beakseedjam.consumable, bonbons.consumable, cactusjuice.consumable, cake.consumable, candyapple.consumable, carrotjuice.consumable, carrotsoup.consumable, coffee.consumable, feathercrownjam.consumable, flatwhite.consumable, hamburger.consumable, kiwijuice.consumable, mocha.consumable, mushroombread.consumable, mushroomquiche.consumable, pearlpeapancakes.consumable, pizzaslice.consumable, porridge.consumable, quichelorraine.consumable, relish.consumable, ricepudding.consumable, tomatojuice.consumable, tomatosoup.consumable
- `/items/generic/food/tier3/`: 2kbpotage.consumable, apegrapes.consumable, automatoshake.consumable, automatostew.consumable, bananacreampie.consumable, batteredbanana.consumable, campfirebanana.consumable, coconutmilk.consumable, grapejuice.consumable, pineapplejuice.consumable, snowcone.consumable, spookypie.consumable, stuffedautomato.consumable, sweetpunch.consumable
- `/items/generic/food/tier4/`: alienfruitjam.consumable, alienfruitjuice.consumable, avesmingoicecream.consumable, brineapple.consumable, cyanider.consumable, oceanrisotto.consumable, pussplumjam.consumable, pussplumtart.consumable, reefjuice.consumable, ricecake.consumable, saltsalad.consumable, seafoodgratin.consumable, toxicjuice.consumable, toxictopjam.consumable
- `/items/generic/food/tier5/`: 8gbpizzap.consumable, eggshootsalad.consumable, nutsandbolts.consumable
- `/items/generic/food/tier6/`: burningeyeballs.consumable, coralcreepcurry.consumable, hotbone.consumable, pearlpeaparcels.consumable, pozest.consumable, spicyfeathercrown.consumable, wartweedjam.consumable
- `/items/generic/honeyextractor/`: honeyjar.consumable
- `/items/generic/meat/`: alienmeat.consumable (appended), cookedalienmeat.consumable, cookedbacon.consumable, cookedfish.consumable, cookedham.consumable, cookedpoultry.consumable, cookedribmeat.consumable, cookedtentacle.consumable, frostburntmeat.consumable, meatchunk.consumable (appended), meatkibble.consumable, rawbacon.consumable (appended), rawfish.consumable (appended), rawham.consumable (appended), rawpoultry.consumable (appended), rawribmeat.consumable (appended), rawtentacle.consumable (appended), robosnax.consumable
- `/items/generic/produce/`: alienfruit.consumable (appended), automato.consumable (appended), avesmingo.consumable (appended), avikanspices.item (appended), banana.consumable (appended), beakseed.consumable (appended), bolbohn.consumable (appended), boltbulb.consumable (appended), boneboo.consumable (appended), carrot.consumable (appended), cherry.consumable (appended), chili.consumable (appended), coffeebeans.consumable (appended), coralcreep.consumable (appended), corn.consumable (appended), currentcorn.consumable (appended), diodia.consumable (appended), dirturchin.consumable (appended), eggshoot.consumable (appended), feathercrown.consumable (appended), grapes.consumable (appended), kadavancactus.consumable (appended), kelp.item (appended), kiwi.consumable (appended), neonmelon.consumable (appended), oculemon.consumable (appended), orange.consumable (appended), peach.consumable (appended), pear.consumable (appended), pearlpea.consumable (appended), pineapple.consumable (appended), potato.consumable (appended), pussplum.consumable (appended), redapple.consumable (appended), reefpod.consumable (appended), sugar.item (appended), tearnut.consumable (appended), thornfruit.consumable (appended), tomato.consumable (appended), toxictop.consumable (appended), wartweed.consumable (appended)
- `/items/generic/produce/phasefruit/`: phasefruit.consumable (appended)
- `/items/generic/produce/plasmango/`: plasmango.consumable (appended)
- `/items/generic/produce/solusberry/`: solusberry.consumable (appended)
- `/items/generic/produce/violiroot/`: violiroot.consumable (appended)
- `/items/generic/shop/`: cheese.consumable, chocolate.consumable, egg.consumable, milk.consumable
- `/items/generic/sides/`: slushpaste.consumable
- `/items/throwables/`: coconut.thrownitem (appended), snowball.thrownitem

**Other**: `collections/cooking.collection.patch`, `player.config.patch.lua`, `species/fupeglaci.species.patch.lua`, `zb/researchTree/fu_craftsmanship.config.patch`, `playermodes.config.patch`, `stats/effects/food/wellfed/wellfed.statuseffect.patch`, `stats/effects/food/wellfed/cook_wellfed.lua` (new).

## C3: agriculture

Generator: `tools/cook/gen_c3_farming.py` (reads the merged vanilla+FU audit pickles, see its header; re-running
replaces only the `// cook (C3)` segment of each patch and keeps other agents' segments, e.g. C1's standard-food
sets appended to the crop items). Every op set was applied to the merged view offline; none is a no-op.

### Tag keys and builders
- **Crop items** (49 crops, 8 tree fruits, kelp, cacti; 59 files): `"cookCrop": <crop>`, `"builder":
  "/items/buildscripts/cook/buildcrop.lua"`, plus `"cookBaseBuilder"` = the builder they had (FU `buildfood.lua`).
- **Seeds and farmable objects** (98: every seed object, every `wild*` variant, `mushroomseed`, `thornplant`,
  `whitespine`): `cookCrop`, the crop builder, `"scripts": ["/scripts/cook/farmableplant.lua"]`; `wild*` objects
  also `"cookWild": true`.
- **Sapling** (`/objects/generic/sapling/sapling.object`): `"cookCrop": "sapling"` (a tag carrier: E2 hands the
  sapling's tag to the tree and replaces `crop` by each drop's own `cookCrop`), crop builder (I1 chains
  `buildsapling.lua`).

### Plant object script `/scripts/cook/farmableplant.lua`
Deviation: DESIGN/C3 brief named it `/scripts/cook/farmable.lua`; C4 already uses that path for the ranch
behaviour wrapper. Chains any previous `init/update/die`. On the master, once the object has a `cook` tag
(planted tagged seed, or E2's init tag for wild/untagged plants):
1. `cookgen.resolvePlant` -> `object.setConfigParameter("cook", resolved)` (harvests then copy a resolved tag);
2. `cookGrowthMult` = `cookgen.variety(tag).growthMult` (1 / 1.25 / 1.6 / 2.2 by rarity, `cookgen.config`), which
   E2 multiplies into every stage duration roll -> **rarer varieties fruit more slowly** (6);
3. `object.setProcessingDirectives(variety.directives)` (`?hueshift=H?saturation=S`);
4. a `cookWild` object on a celestial world where `cookgen.worldInfo(...).hasPlants` is false smashes itself (no
   drops): planets without plants have no crops even where FU placed some (switch:
   `/cook/wildcrops.config` `removeWildOnPlantless`). Instances/ships keep their decorative wild crops.
Then it stops updating (`script.setUpdateDelta(0)`, after at most 4 tries for a late engine tag). Scripted
farmables that spawn their own harvest (`dropHarvest`/`die`, FU `fu_farmableobject.lua` style) get those spawns
tagged. Without `world.cookWorld`/cookgen/`object.setConfigParameter` every step is skipped: vanilla behaviour.

### Harvest paths
| Path | How tags survive |
|---|---|
| Hand harvest, break, hoe/scythe, kheAA harvest turret (`damageTiles` "plantish"), FU harvester beam harvest | engine `FarmableObject::harvest` / `Object::destroy` (E2). The turret and beam only damage tiles. |
| FU harvester beam auto-replant (`hbeamscriptbug.lua`) | copied into `assets/cook` at the same path, 3 marked lines: the replanted seed gets the `cook` tag of the seed it dropped (FU replanted a bare object). Saplings already kept their parameters. |
| Growing trays, iron tray, hydroponics tray, colony community garden | `/scripts/cook/traywrap.lua` appended to their `scripts`: wraps `fu_sendOrStoreItems` (produce whose `cookCrop` matches the seed gets the seed's tag; FU already copies seed parameters onto returned seeds) and `readSeedData` (resolved tag written into the seed, stage durations x `growthMult`). |
| Trees (fruit, coconut, tearnut), kelp/cacti plants, saplings | engine (E2, `Plant`/`PlantDrop`). |
| Pandora's box farmables (`pandorasboxfarmableobject.lua`), `fu_scriptedfarmableexample` | grow monsters / non-crop loot: nothing to tag (if a crop farmable ever uses `fu_farmableobject.lua`, farmableplant.lua tags it). |
| Ranch animals, traps | C4. |
Helper for all of these: `/scripts/cook/planttag.lua` (global `cookPlant`: `cropOf`, `tagOf`, `resolve`,
`variety`, `growthMult`, `tagItem`, `world`, `positionSeed`, `scaleStages`).

### Machines (5)
Extraction lab, xenostation and centrifuge match inputs by item name (`containerAvailable`/`containerConsume`
with a parameterless descriptor, `exactMatch = false`), so tagged crops and seeds are accepted unchanged; the
xenostation's seed -> genetic material recipes keep working. Outputs that are crops (extraction: cocoaseed ->
cocoa, coffeeseed -> coffeebeans, sugarcaneseed -> sugar, avikancactusseed -> cacti, mushroom seeds / blocks ->
shroom, candy block -> sugar; centrifuge milk/candyblock -> sugar) stay **untagged generic** ("no planet": 75%
effectiveness, no latents). Decision: machine processing is not a source of planet varieties; tagging them
would need FU script copies for no gameplay gain. No machine outputs a crop seed.

### Wild placement (3) and `cookgen.planetCrops`
FU audit: of 65 plant-bearing planet types (`themes.config` `planetThemes` minus `noPlantPlanetTypes`) only 12
have 3+ crop types guaranteed by their primary surface biomes (many have 0-2; atropus, bloodstone, penumbra,
protoworld... none). Fix without hand-picking crops per biome:
- **Invisible spawner** `cook_wildcrop` (`/objects/cook/cook_wildcrop/`, no tiles, no item, script
  `/scripts/cook/wildcrop.lua`) added to the surface placeables of the **68 primary surface biomes** of those
  planet types (`/biomes/surface*/<biome>.biome.patch`, new distribution `distributions.config:cookWildCrops`,
  half the density of `surfaceCrops`). On its first server update it takes `cookgen.planetCrops(world.cookWorld())`,
  keeps the crops that have a wild farmable in `/cook/wildcrops.config` and suit the spot (underwater crops only
  under liquid), picks one from hash(world id, position), places it mature with the tag
  `{plant, crop, world, seed}` resolved through `cookgen.resolvePlant`, and removes itself. On worlds without
  plants `planetCrops` is empty and the spawner just vanishes, so biomes shared with plantless planets (barren in
  `ffunknown`) are safe.
- **Interplay**: cookgen decides *which crops and varieties a planet has* (`planetCrops`: 6-11 crops, at least 3
  types); the spawner guarantees they are actually found on the surface. FU's own thematic wild seeds stay; the
  engine tags them at init and `resolvePlant` picks a variety for any crop (crops outside `planetCrops` get variety
  1 of that planet). Underground FU crops and secondary-biome crops are a bonus.
- **No-plant planets** (arctic, barren, cyberspace, gas giants, plain moons, tentacle, asteroids): FU places no
  farmable crops there (checked all layers), the spawner self-removes, farmableplant.lua removes any wild crop that
  still appears on a celestial plantless world.

### Research (4) (`zb/researchTree/fu_agriculture.config.patch`, `madness.config.patch`)
Food-crop seeds and produce are no longer unlocked (they come from the wild); every node is kept (saved research
acronyms index nodes), children unchanged, so the tree stays connected. Each unlock list is `test`ed first.
| node | removed unlocks | now |
|---|---|---|
| crops1 | 29 crop seeds | designlab, sproutingtable; text: seeds are found wild, this is seed science |
| crops2 | coffee, sugarcane, cocoa, cinnamon, neonmelon, hops seeds | cotton, meat plant, miracle grass, bamboo, algae |
| kadavan | bolbohn, dunestalk, avikan spices, kadavan cactus (+seeds) | knowledge node, no unlocks; price 500 science + 10 cacti -> 100 science |
| explorationplants1/2, utilityplants1, combatplants1, energeticplants | snowberry, whitespine, varanberry, leafshell, mint (+seeds) | their effect plants |
| madness genes2 | plasmango, phasefruit, violiroot, solusberry seeds | the rest unchanged |
No agriculture cost uses a removed item (crops still exist by name). Not touched: bees1/bees2 honey-food unlocks
(C1: neutralised recipes), husbandry.

### Engine gap (not fixed, needs E1/E2)
`object.setProcessingDirectives` only reaches `NetworkedAnimator` drawables; farmables render through
`Object::orientationDrawables`, which ignores it. Until `Object::render` (non-animated branch) or
`orientationDrawables` also applies the animator's processing directives, the plant recolour is invisible
(items/seeds are recoloured by I1's builder).

### Notes for D1/G1
- `cookgen.config` `noPlantPlanetTypes`/prefixes mark `moon_shadow`, `moon_volcanic`, `icemoon`, `crystalmoon`,
  `metallicmoon` plantless while `themes.config` (buffs.md 11.1) and FU (mint, chili, currentcorn... placed there)
  treat them as plant-bearing. With G1's list those moons get no spawner crops and farmableplant.lua removes FU's
  wild crops there. One of the two lists should change.
- `planetCrops` may pick tree fruits / kelp / cacti (no farmable): the spawner skips them, so a planet whose
  3 guaranteed types include one only satisfied by a tree crop still relies on trees for that type.

### Tests (not run)
- Note: `root.itemConfig(<object>).config` has no `scripts` (ItemDatabase::addObjectDropItem strips object
  scripts from object items); the scenarios check the patched object asset via `root.assetJson` instead.
- `sim/cooking/farm_tagged_seed` (all profiles): tagged wheatseed on tilled arena soil with 1 s stages; expects the
  variety written back, `cookGrowthMult` = `cookgen.variety(tag).growthMult`, harvest via plantish damage drops
  wheat/wheatseed with the planted tag (crop, world id, seed, variety) and untagged plant fibre.
- `sim/cooking/farm_tray_tag` (fu): fu_growingtray fed 5 tagged wheat seeds + water; expects tagged wheat and
  tagged seeds in the tray, untagged fibre.
- Offline: the four Lua files were exercised with a fake root/world/object against the real cookgen
  (`lua5.4`, scratch script): resolve + growthMult per rarity, write-back, directives, plantless smash, spawner
  placement, tray tagging and stage scaling.

### Files
`scripts/cook/{planttag,farmableplant,traywrap,wildcrop}.lua`, `objects/cook/cook_wildcrop/*`,
`cook/wildcrops.config`, `items/active/unsorted/HarvesterBeam/hbeamscriptbug.lua` (FU copy), patches: 59 crop
items, 98 farmables, sapling, 4 growers, `biomes/distributions.config`, 68 biomes, 2 research trees;
`tools/cook/gen_c3_farming.py`; `testing/assets/sbtest/scenarios/sim/cooking/farm_{tagged_seed,tray_tag}.lua`.

**Items, legacy food -> standard food (review round)** (338; new `.patch` or a set appended to an existing C1 file):
- `/bees/combs/`: redcomb.consumable
- `/items/generic/crafting/`: uraniumradien.consumable
- `/items/generic/crafting/isotopes/`: neptuniumradien.consumable, plutoniumradien.consumable, thoriumradien.consumable
- `/items/generic/crafting/starbooze/`: applejuice.consumable, peachjuice.consumable, pearjuice.consumable
- `/items/generic/desserts/`: acutaque.consumable, aetherdonut.consumable, applehoneystraw.consumable, crunchychickpie.consumable, eldercookie.consumable, fleshcookie.consumable, fuapplehoneypie.consumable, fucake.consumable, fucake2.consumable, fuchocolatebar.consumable, fuchocolatechipcookie.consumable, fuchocolatechipcookie2.consumable, fupeachpie.consumable, fupearpie.consumable, grapehoneystraw.consumable, honeystraw.consumable, icecookie.consumable, magmacookie.consumable, neonhoneystraw.consumable, orangehoneystraw.consumable, plutoniumcookie.consumable, solariumcookie.consumable, tearnutbuttercookie.consumable, uraniumcookie.consumable
- `/items/generic/drinks/`: cherryjuice.consumable, fupinacolada.consumable, greggnog.consumable
- `/items/generic/drinks/bloodchalice/`: fubloodchalice.consumable
- `/items/generic/drinks/ciders/`: miracleambrosia.consumable
- `/items/generic/drinks/coffeemachine/`: americancoffee.consumable, chunkymeatcoffee.consumable, espresso.consumable, filteredcoffee.consumable, pitchblack.consumable
- `/items/generic/drinks/sodas/`: apejuice.consumable
- `/items/generic/entrees/`: berrymeat.consumable, coldmarrowpanini.consumable
- `/items/generic/food/`: applecinnamonpie.consumable, avikanmeal.consumable, awfuloffalsmoothie.consumable, bananapudding.consumable, bigbreakfast.consumable, blam.consumable, bloodyboogerbread.consumable, bloodycorpsewaffles.consumable, bluecheese.consumable, bluejelly.consumable, bolbohnjam.consumable, boogerbread.consumable, bowelchocolate.consumable, bowlofbrains.consumable, brainyummy.consumable, butteronastick.consumable, caramelsoggypaper.consumable, cattlefeed.consumable, cattlefeed2.consumable, cattlefeed3.consumable, cattlefeed4.consumable, cherrycrumble.consumable, cherryjam.consumable, cherrypie.consumable, cherryporridge.consumable, chickenjuice.consumable, chocodonut.consumable, chocolateyumyum.consumable, churros.consumable, cinnamonchallenge.consumable, cinnamonoatmeal.consumable, cinnamonroll.consumable, cinnamonsugarcups.consumable, cinnamonswirlbread.consumable, corpsecandy.consumable, cthushi.consumable, duncecookie.consumable, dunebun.consumable, eldurkey.consumable, erchiusomlette.consumable, fierycandy.consumable, fualgaemeal.consumable, fuburger.consumable, fuerithianalgaemeal.consumable, fulemonlobster.consumable, fulobsterbisque.consumable, fusoggypaper.consumable, fusushi.consumable, garflipp.consumable, gnomeandveggiesandwich.consumable, gorgecake.consumable, greghead.consumable, grilledsneeze.consumable, gutstoppers.consumable, hobbyglue.consumable, honeybread.consumable, honeynutboltos.consumable, horchata.consumable, horkulsausage.consumable, ictea.consumable, idiotsandwich.consumable, irradiumroll.consumable, jarredfetus.consumable, kadavancactusjuice.consumable, kadavanmeatjuice.consumable, latte.consumable, leadandjsandwich.consumable, licecream.consumable, magicallunch.consumable, marrowsoup.consumable, meatpickle.consumable, meatsmoothie.consumable, minthumbug.consumable, murdermeatmysterybox.consumable, nightmarefuel.consumable, ocularoobleck.consumable, oilstew.consumable, orphanpaste.consumable, pancakes.consumable, plaguepestpancakes.consumable, poutine.consumable, protopancakes.consumable, putridpestpuree.consumable, pyreitecurry.consumable, rustchowder.consumable, sanityleech.consumable, sentientcookie.consumable, severedheadplatter.consumable, sewerfrieswithbacon.consumable, slew.consumable, slew2.consumable, slew3.consumable, slew4.consumable, sludgecone.consumable, smallcrayonbox.consumable, snarshedgarflipps.consumable, solariumbiscuit.consumable, sourmilkandbees.consumable, soylentgnome.consumable, spicebol.consumable, spidercotton.consumable, stuffeddunebun.consumable, tearnutbutter.consumable, tearnutbuttersandwich.consumable, tofu.consumable, toxicsludge.consumable, wartweedsalad.consumable, yettas.consumable
- `/items/generic/food/glowburger/`: glowburger.consumable
- `/items/generic/food/pandorasbox/`: pandorasboxcaketopcake.consumable, pandorasboxcupcaketopcake.consumable, pandorasboxgummicake.consumable, pandorasboxgummicupcake.consumable, pandorasboxgummiglob.consumable
- `/items/generic/food/phaseshake/`: phaseshake.consumable
- `/items/generic/food/plasmangoicecream/`: plasmangoicecream.consumable
- `/items/generic/food/solstew/`: solstew.consumable
- `/items/generic/food/solusjam/`: solusjam.consumable
- `/items/generic/food/tier1/`: bread.consumable, corncob.consumable, fishdumplings.consumable, fishfingers.consumable, fishnchips.consumable, fishpie.consumable, fishstew.consumable, mashedpotato.consumable, meatdumplings.consumable, meatpie.consumable, meatstew.consumable, pearlpeabroth.consumable, pearlpearisotto.consumable
- `/items/generic/food/tier2/`: applecrumble.consumable, baconpancakes.consumable, beakseedbread.consumable, beakseedjam.consumable, beakseedtart.consumable, bonbonbonbons.consumable, bonbons.consumable, cactusjuice.consumable, cake.consumable, cakevegan.consumable, candiedcorn.consumable, candyapple.consumable, carrotbread.consumable, carrotcake.consumable, carrotcakevegan.consumable, carrotjuice.consumable, carrotsoup.consumable, cheeseburger.consumable, chocolatecake.consumable, chocolatecakevegan.consumable, coffee.consumable, coffeecake.consumable, coffeecakevegan.consumable, cornpeckers.consumable, feathercrownjam.consumable, featherfood.consumable, flatwhite.consumable, fluffyruffs.consumable, gardensalad.consumable, hamburger.consumable, kiwijam.consumable, kiwijuice.consumable, mocha.consumable, mushroombread.consumable, mushroomquiche.consumable, mushroomrice.consumable, omelette.consumable, pasty.consumable, pearlpeajam.consumable, pearlpeapancakes.consumable, pizza.consumable, pizzaslice.consumable, porridge.consumable, quichelorraine.consumable, relish.consumable, ricepudding.consumable, roastdinner.consumable, specialrice.consumable, spikycookies.consumable, stickyribs.consumable, stuffedtomato.consumable, sweetmeat.consumable, sweetpopcorn.consumable, tomatojuice.consumable, tomatosoup.consumable
- `/items/generic/food/tier3/`: 2kbpotage.consumable, apegrapes.consumable, apexfritter.consumable, automatoshake.consumable, automatostew.consumable, bananacon.consumable, bananacreamdonut.consumable, bananacreampie.consumable, bananaicecream.consumable, batteredbanana.consumable, cactiicecream.consumable, campfirebanana.consumable, candyautomato.consumable, choconut.consumable, coconuticecream.consumable, coconutmilk.consumable, coconutrice.consumable, desertsalsa.consumable, fishinabone.consumable, fruitsalad.consumable, grapejuice.consumable, luckydip.consumable, pineapplejam.consumable, pineapplejuice.consumable, pineapplepizzaslice.consumable, snowcone.consumable, spookydonut.consumable, spookypie.consumable, stuffedautomato.consumable, sweetpunch.consumable, thornjuice.consumable, tropicalpunch.consumable
- `/items/generic/food/tier4/`: alienfruitjam.consumable, alienfruitjuice.consumable, avesmingoicecream.consumable, avesmingojuice.consumable, bananasplit.consumable, bloodypuss.consumable, brineapple.consumable, cyanider.consumable, oceanrisotto.consumable, oceansalsa.consumable, oceansurprise.consumable, oculemonmeringue.consumable, oculemonstew.consumable, pussplumjam.consumable, pussplumpudding.consumable, pussplumtart.consumable, reefjuice.consumable, reefpodsurprise.consumable, reefshake.consumable, ricecake.consumable, saltsalad.consumable, seafoodgratin.consumable, soggysack.consumable, stuffeddirturchin.consumable, sushi.consumable, toxicjamdonut.consumable, toxicjuice.consumable, toxictart.consumable, toxictopjam.consumable
- `/items/generic/food/tier5/`: 16GBpasty.consumable, 8gbpizzap.consumable, boltos.consumable, eggshooticecream.consumable, eggshootsalad.consumable, eyebowls.consumable, nutsandbolts.consumable, piodia.consumable, smash.consumable
- `/items/generic/food/tier6/`: burningeyeballs.consumable, coralcreepcurry.consumable, hotbone.consumable, hothothotpot.consumable, neonmelonjam.consumable, pearlpeaparcels.consumable, pozest.consumable, spicyfeathercrown.consumable, spicyribs.consumable, ultimatejuice.consumable, volcanicsalsa.consumable, wartweedjam.consumable, wartweedjamdonut.consumable, wartweedstew.consumable
- `/items/generic/food/uberdinner/`: uberdinner.consumable
- `/items/generic/food/violirootplate/`: violirootplate.consumable
- `/items/generic/loot/`: babyheadonastick.consumable, faceskin.consumable
- `/items/generic/loot/healing/`: crunchychick.consumable, crunchychickdeluxe.consumable, crunchychickevil.consumable
- `/items/generic/meat/`: deliciousmeat.consumable, honeyham.consumable, humaneyeball.consumable, severedear.consumable
- `/items/generic/other/`: valentinechocolates.consumable
- `/items/generic/petfood/`: petfood1.consumable, petfood2.consumable, petfood3.consumable, petfood4.consumable
- `/items/generic/produce/`: corvex.consumable, greenapple.consumable, nailery.consumable, sweetscoop.consumable
- `/items/generic/shop/`: bananamilk.consumable, cannedfood.consumable
- `/objects/crafting/eggstra/items/`: primedegg.consumable
