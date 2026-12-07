# Cooking / agriculture overhaul: audit of FU + vanilla

Date: 2026-12-07. Source: merged view of vanilla `packed.pak` + `fu.pak` (FU `.patch` files applied),
unpacked to `../.cache/unpacked-vanilla` and `../.cache/unpacked-fu`. Scripts that produced every
number here are in `audit-scripts/` (run `load.py` first, it writes a pickle DB; the rest read it).
Full item lists per disposition: `disposition.json`.

## 1. Headline numbers

| Thing | Count |
|---|---|
| Food-type items (`food`, `preparedFood`, `drink`, `cookingIngredient`, or has `foodValue`) | ~720 |
| Cooking recipes (kitchen, plating, brewing, coffee, honey stations) | 531 |
| Food-shop recipes (5 FU "shop" stations that sell food for pixels) | 152 |
| Campfire-group recipes (kept as "standard food") | 25 |
| Cooked/prepared foods to remove (outputs of the above, minus campfire, crops, meat, animal and bee products) | 416 |
| Farmable objects (incl. `wild*` variants) | 335 |
| Food crops to repurpose into typed planet varieties | 49 (+8 tree fruits, +2 wild pickups) |
| FU "effect plants" (produce is eaten raw for a status effect, no cooking use) | 92 items |
| Biomes that place wild farmables | 199 (164 distinct farmables) |
| Planet types with / without any wild farmables | 65 / 14 |

## 2. Stations

`craftingfood` (new food goes here): woodencookingtable, all race kitchen counters (apex, avali cutting board,
boreal, frontier, human, hylotl, medieval, neon, outpost, plant, pristine, protectorate, slime, tribal,
industrial 1/2, okea hi-tech counter + oven), honeytable, nightarstove (also campfire).

`campfire` group (standard food today): campfire, **and 23 ovens/stoves/microwaves/grill/cooking pots**
(apexoven, avalikitchenstove, cabinstove, floranstove, grill, industrialoven, kitchenstovetop,
medievallargecookingpot, microwave, nanostove, nightarcookingpot, oven1, outpostmicrowave,
protectorateoven, rusticoven, skathmicrowave, slimefire, ...).

Other food stations: platingtable (food <-> decorative food objects, crop baskets -> crops), fermenter,
distillery, winepress, mashingtun (FU brewing chain), coffeemachine, honeyextractor / honeyjarrer.

Shops selling food: fufoodshop, fufoodshopfloran, fustarbucks, burgerfool, fushadowstore.

## 3. Plant categories

### 3a. Food crops: remove as fixed crops, repurpose as typed planet varieties (49)
Proposed type tags (to be confirmed):

- **starch**: wheat, rice, corn, potato, currentcorn, dunestalk
- **fruit**: banana, grapes, kiwi, pineapple, avesmingo, pussplum, neonmelon, oculemon, kadavancactus,
  solusberry, plasmango, phasefruit, thornfruit, fusnowberry, varanberry
- **vegetable**: carrot, tomato, automato, beakseed, feathercrown, toxictop, wartweed, dirturchin, boneboo,
  coralcreep, reefpod, diodia, boltbulb, eggshoot, violiroot, leafshell, whitespineshell
- **legume**: pearlpea, bolbohn
- **spice**: chili, cinnamon, avikanspices, mint
- **sweetener**: sugar (sugarcane), cocoa
- **brewing**: coffeebeans, hops
- **fungus**: shroom (mushroom)

Not farmables, but plant food that needs the same treatment:
- Tree fruit (FU modular foliage drops): redapple, cherry, peach, pear, orange, alienfruit, coconut, tearnut (nut).
  Trees are already generated per planet, so they get planet tagging naturally once drops carry parameters.
- Wild biome pickups: kelp, cacti.

Crops with significant **non-cooking** uses (they keep working if varieties keep the base item name, see 5.1):
oculemon (seed recipes, eyepiles, weapons), pussplum (6 xenolab seed recipes), toxictop, shroom (22 recipes),
wheat (ranch feed, egg incubator, research currency), sugar (candy block, bee frame), carrot (snowmen),
thornfruit, corvex (medkit), alienmeat (pet food, Xi furniture).

### 3b. Plants kept as-is (not primarily cooking)
- **FU effect plants (92 produce items)**: exploration/utility/combat/energetic/aquatic research nodes
  (bluemelon = waterwalk, etc.). Eaten raw for a timed status effect; no `foodValue`, almost no recipes.
- **Material plants**: cotton, algae, erithian algae, bamboo, reeds, brackentree/wretchel (silk), mutavisk,
  the Elduukhar mineral plants (emera, feya, oceanite, thanatite, apalite, duskiline, exonite, phosite,
  rasiline, rukar, sahkite, tokanite), poetree, xi bulbs, beeflower, bioshrooms, flowers + petals (dyes, seed recipes).
- **Throwable plants**: pekkit, shockshroom, crystallite, ignus chili, hellfire, deathblossom, bellamorte, arkaen.
- **Odd ones**: isn_meatplant (drops alienmeat, so the meat becomes a meat source), futombstone (loot).

## 4. Non-plant ingredients
- **Meat** (to tag by creature + world): alienmeat, rawpoultry, rawbacon, rawham, rawribmeat, rawtentacle.
  `meatchunk` is an intermediate (4 alienmeat).
- **Fish**: all fishing ends in generic `rawfish` via `fishing.treasurepools`. Also fulobster (trap) and fupest (pest trap).
- **Animal products** (generic, keep): egg, milk, cheese, fubutter. Ranched animals produce them.
- **Bee products** (48 items: combs, honey jars, honey foods): keep honey/combs as generic ingredients.
- **Generic non-food** inputs used by cooking: bottle, fu_salt, CO2, liquids (water, blood, oil...), ores and bars.
  These stay "specified normally".

## 5. Pressing concerns (engine)

1. **Recipe matching is name-only** (`ItemDescriptor::matches`, params ignored unless `matchInputParameters`).
   This is good news: if a variety is `wheat` + `{planet, variety, rarity, latentBuffs, hue}`, every existing
   non-cooking consumer keeps working (extraction lab, xenolab, centrifuge, ranch feed, bee frames, research costs).
   But the vanilla crafting UI cannot do abstract types, effectiveness, latent-buff summing or parameterised output.
   So the kitchen needs a **new cooking pane** (scripted pane + a few Lua/C++ callbacks), not recipes in `craftingfood`.
   Parameterised items also won't stack across varieties. That's intended, but it costs inventory space.
2. **Hunger is one float** (`food` resource, `foodDelta` -0.0583/s). The queue of (food, buffs, amount)
   segments must live in the player (persisted, cleared on death), drive status effects proportional to share,
   and replace the HUD food bar (`frontend/StarTeamBar.cpp`) with coloured chunks + icons.
3. **`wellfed` blocks eating when full** (`StarConsumableItem.cpp`). Force-eat needs that removed and push-out logic added.
4. **Item parameters are lost on every harvest path**. Each needs to tag drops:
   C++ `FarmableObject::harvest` (treasure pool, no params) and the seed re-drop; FU
   `objects/isn_unifiedgrowingtray.lua` (growing trays/hydroponics), `kheAA harvestTurret.lua`,
   `colonysystem2/.../communitygarden.lua`, pandora's box farmables; wild placement from biomes (placed objects
   need world/planet params); tree foliage drops (`StarPlant` dropConfig); monster drops (`Monster` drop pools)
   for meat; fishing scripts; lobster/pest traps; ranch animals (`scripts/actions/monsters/farmable.lua`).
5. **Other things use the `food` resource directly**: FU techs (xi_bulb, huntersclaw, veluuclaw,
   dragonfireburst, tenebrhaeburst) read and drain it; FU melee `meleecombo.lua`, `spearstab.lua`,
   `lancestab.lua` scale off it. Race perks change `maxFood` (e.g. human +15%) and many effects change `foodDelta`.
   Draining food from a tech would now push buffs out.
6. **Casual mode has `hunger: false`** (the engine resets `food` every tick). That means no gauge, so no buffs.
7. **The combat rework (`assets/re`, `damagepipeline.lua`) owns damage/defense/health maths.** Food buffs like
   "+100% damage" must hook into it, not into vanilla `powerMultiplier` stacking. The rest of the game
   (FU armour, augments, race perks) is balanced around much smaller multipliers.

## 6. Pressing concerns (content)

1. **Campfire recipes use the crops being removed**: popcorn (corn), bakedpotato, boiledrice, cookedtomato,
   roastedcarrot, boiledpearlpeas, roastedmushrooms (shroom), toast (bread+egg), potatogrids (mashedpotato).
   Only the 7 meat ones and the FU pest/lobster/kibble/robosnax ones are crop-free. Campfire needs abstract inputs too,
   or should be cut to meat + a couple of typed-plant dishes.
2. **Intermediates** (60 distinct). Squash candidates (plant-derived): bread, mashedpotato, jams, juices, mashes,
   wort/malt/darkmalt/grainwater/wheatsprout/soakedwheat, yeastwater, caramel, chocolate, relish, popcorn,
   coconutmilk, dunebun, tearnutbutter, meatchunk. Generic keepers: milk, cheese, fubutter, egg, honey jars, salt, bottle.
   The brewing chain is deep: spirits = sugar + 4 fruit mashes + yeastwater + water + bottle;
   darkrum = caramel + agedrum + spirits (3 levels of intermediates).
3. **Decorative food objects**: ~129 placeable objects (cakeobject, *basket, *jamobject...) convert to and from
   food at the plating table. When their food is removed they become decoration-only, or get removed.
4. **FU race diets** (`scripts/fr_diets.config`, `stats/effects/food/foodBase.lua`): every food carries
   `plant_food`/`meat_cooked`/... effects that give bonus/penalty per race (herbivore, carnivore...). Some races
   eat inorganic food (moonrock, lead, uranium/plutonium "radien", robosnax). Those 67 "uncategorised" items in
   `disposition.json` are mostly this, plus pet food, ranch feed and loot food.
5. **Research tree**: agriculture `crops1` unlocks 29 crop seeds and `crops2` 12 more; craftsmanship
   `cooking1` (115 unlocks), `cooking3` (65), `coffee`, `booze1-3`. Research costs use wheat, coffeebeans,
   hops, beer and spirits as currency. `husbandry` unlocks slew/cattlefeed (made from crops).
6. **Quests**: FU outpost booze questline (`quests/fu_questlines/outpost/booze/*`, 9 steps), `quests/food/firstcrops`,
   `hoe`; bees `7combs`; genetics quests; vanilla `protectorate`/`human_mission1` mention food. Quest generation
   uses `quests/generated/pools/cookedfood.config` (128 items), `farmable.config` (73), `gifts.config` (29),
   and the `cooking`/`farming` quest templates.
7. **Other references to removed items**: `npcs/merchantpools.config` (237), vending machines/terramart/infinity
   express, crop shipper (359 entries), treasure pools (cropharvest 316, common/elduucommon 62 each,
   extradungeons 157...), `player.config` default blueprints (65 food entries incl. the whole booze chain),
   `collections/cooking.collection` (150), dungeons (51 files, food placed as loot), ranching
   `scripts/actions/monsters/farmable.config` (181), golemancer `.evo`, bees `beeData.config`,
   machine recipes (extraction lab 377, xenostation 197, centrifuge 50, honeyjarrer 47).
8. **Tiers**: FU planet threat goes to 10 (`(5,10.4)`, `(10,10)` planet types). Food tiers are T1-T7.
9. **"Planet has no plants"**: 14 planet types have no wild farmables (gas giants, barren, plain moons, arctic,
   tentacle, cyberspace). But shadow, volcanic, crystal, ice and metallic moons do have them (mostly the mineral
   plants), so the rule must be decided, not inferred.
10. **Rot**: `rottingMultiplier` on 260 foods is 1.0, and 94 have none (never rot). "Original time" means carrying
    the base food's multiplier over to the generated food.
