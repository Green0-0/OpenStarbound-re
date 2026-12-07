# cookgen: deterministic generation API (G1)

`assets/cook/scripts/cook/cookgen.lua` (load with `require "/scripts/cook/cookgen.lua"`, defines the
global `cookgen`). Tunables: `assets/cook/cook/cookgen.config`. Contract: `DESIGN.md` section 3.

## Determinism and cost
- All randomness is a pure-Lua 64-bit FNV-1a hash of the inputs feeding a splitmix64 generator
  (`cookgen.hash(...)`, `cookgen.rng(...)`). `sb.makeRandomSource` / `sb.staticRandom*` are **not** used, so
  builder scripts, panes, status/object scripts, the server, the client and the offline tools all get
  bit-identical results. JSON numbers `5` and `5.0` hash the same. Golden value:
  `cookgen.hash("cookgen", 1) == -3728285601061872030`; if it ever changes, every untagged variety rerolls.
- No world access. Only `root.assetJson` (plus `root.monsterConfig`/`root.monsterParameters` for meat traits
  and `root.itemConfig` as a last-resort ingredient classifier), all in `pcall`.
- Item builders run in a fresh Lua context, so the builder paths (`variety`, `meat`, `resolvePlant`,
  `ingredient`, `describeBuff`, `buffColor`, `cropName`) only do keyed reads
  (`/cook/buffs.config:buffs.<id>`, `/cook/themes.config:planetThemes`, ...) plus the generated
  **`/cook/cookindex.config`** (latent candidate pools per pool letter, crops with display names, item ->
  crop map). Whole files are loaded only by `pickRecipe`/`rollRecipe` (and by fallbacks if the index is
  missing). **After editing `buffs.config`, `crops.config`, `recipes.config`, `meats.config` or `wildcrops.config`, run `lua5.4 tools/cook/gen_cookindex.lua`**
  (`--check` exits 1 when stale; the test suite also checks it).
- Results of `variety`, `meat`, `worldInfo`, `planetCrops` are cached per Lua context: treat them as read-only.

## API
| Function | Returns |
|---|---|
| `worldInfo(worldTag)` | `{ id, tier (1-7), themes, primaryTheme, themeSet, elements, hasPlants, celestial, name }`. Themes: `themes.config` planetThemes -> biomeThemes -> biomeKeywordThemes -> defaultThemes. `hasPlants` is false for non-celestial worlds, `noPlantPlanetTypes` (cookgen.config + themes.config) and `noPlantPlanetPrefixes`. |
| `planetCrops(worldTag)` | `{ <crop> = {1, 2, ...} }`: only crops the wild spawner can place (`wildcrops.config`, via the index `placeable` flag). Types are picked first (3-6 per planet, `typesPerPlanet`, equal weight x1.5 when a crop of the type fits the planet themes), one crop per type, then fill-ups to 6-11 crops inside those types; 1-3 varieties each. Every type lands on 53-60% of planets (500-planet test). `{}` on plantless worlds. Tree fruits, kelp and cacti are not listed but still resolve. |
| `resolvePlant(tag)` | copy of the plant tag with `variety` (one of the planet's varieties, rarer ones less likely, picked by `tag.seed`); variety 1 when the crop is not native. `planted = true` (player-planted untagged seed): the planet's common variety of that crop, a listed one when available, else the first common index past the listed ones (index 0 = forced common as a last resort). Returns the tag itself if already resolved. |
| `variety(tag)` | `{ crop, type, variety, rarity, latents = {{id, value, source[, signature]}}, hueShift, saturation, directives, name, cropName, theme, growthMult, planetId, varietyKey }`. Rarity odds = buffs.config `latents.rarityShare` (75/18/6/1), budgets 10/15/20, stats per rarity from `latents.stats`, legendary signature 0.35, theme x8 (primary x1.5), type nudge x2. Name "`<theme word> <Crop>`" (word lists in cookgen.config, variety i uses planet theme i, words distinct per crop). |
| `meat(tag)` | `{ kind, creature, latents, name, hueShift, saturation, directives, planetId, varietyKey, traits, elite }`. Budget 5-10 pt (elite 15, 1-2 stats); creature traits x4 (meats.config `heuristics`, `pseudoMonsterTraits`, `fishCatchTraits`/`fishCatchKeywords`), planet themes x4, element-less creatures take the planet's element at half weight. |
| `monsterTraits(type)` | `{ <trait> = 1 }` from `root.monsterConfig` + meats.config heuristics. |
| `ingredient(descriptor)` | `{ name, kind = plant/meat/fish/seed/item, type, crop, planetId, latents, varietyKey, display, varietyName, rarity, tag }`. Untagged crops/meat: no planetId, no latents. Seeds are `seed` (never ingredients). |
| `pickRecipe(worldTag, seed)` | recipe id or nil (plantless worlds; `generic`/`blueprint=false`/`drop=false` recipes never drop). Weight: universal flat 0.6, gated `exp(-((t-pT)^2)/2)`, 0 outside `tierWindow`, x `dropWeight`. |
| `rollRecipe(id, worldTag, seed)` | cookRecipe of DESIGN 6 plus `saturation`, `theme`, `budget`, `variantName`, `station`, `category`. |
| `match(cookRecipe, ingredients, count)` | `{ ok, slots[i] = {input, need, have, items = {{index, descriptor, count, ingredient}}, matchable, planetMatch}, missing = {{slot, input, need, have}}, maxCount, matchable, planetMatches }`. `ingredients` = item descriptors (auto-assign) or `{ descriptor, count, slot }` entries (pre-assigned by the pane; several per slot allowed). `planetMatch`: more than half of the slot's items by count are from the recipe's planet (K1, majority rule). |
| `effectiveness(matchable, planetMatches)` | value, reason text. |
| `cook(cookRecipe, ingredients, count)` | `{ food = cookFood (DESIGN 6), effectiveness, reason, latents, dropped, count = count x outputCount, match }`, or `nil, match`. |
| `describeBuff(id, value)` | "+12% Fire Damage" (uses `desc`/`descNeg`, `{v}` = absolute value). |
| `buffColor(cookFood)` | `#rrggbb`: dominant buff's group colour (cookgen.config `groupColors`) tinted 35% towards the planet theme colour. |
| `rarityColor(r)`, `cropName(crop)`, `cropDef(crop)`, `buffDef(id)`, `recipeDef(id)`, `directives(hue, sat)`, `dropWeight(def, t)`, `round(v)`, `data(name)`, `reset()`, `buildIndex(buffs, crops, nameOf)` | helpers |

## Rules as built
- **Recipe roll** (buffs.md 13, owner rules): core share `s` = `sampleCoreShare(rng)` (truncated asymmetric
  Laplace, mode `shareMode` 0.8, decay `shareDecayLow` 6 below / `shareDecayHigh` 20 above, inverse-CDF); the
  core block `s x B` is split by `sampleSplit(rng, 3, splitConcentration = 8)` (symmetric Dirichlet via
  Marsaglia-Tsang Gamma draws); FU effects mapping to a core stat nudge the weights (x1.10 / x0.95, then
  normalised; such rolls carry `coreShift = { ids }`). All three core buffs are `fixed = true, core = true`; the roll
  carries `coreShare` (3 decimals). The rest `(1 - s) x B` goes half to flavour fixed buffs (1 at T1-3, 2 at T4-7;
  translated non-core FU stats first, then the flavour pool, themes x1.5) and half to random buffs (1 slot at T1-4,
  2 at T5-7; R pool, themes x2, flavour x1.5, capacity factor); a slot worth less than `minSlotPoints` (4) is
  skipped and its points go to the core. Core ids are excluded from flavour, random and trade-off picks; a random
  roll that hits a flavour fixed id merges into it. Trade-off chance 15% per random slot (plus one forced slot per
  `"tradeoff"` FU effect): the negative is worth 50% of the slot's points (at most -50% for % stats and the buff's
  cap), |cost| x 0.75 refunded into the slot's positive pick; `glassCannon` is skipped (it targets core stats).
  Signatures at most 1 per food, flat buffs only when affordable, no value whose clean rounding moves it more than
  25%, no zero-value buffs. Leftover points go to the core block in proportion to its split, then other linear
  buffs. `cookgen.slotCounts(tier)` returns the maximum layout `{ core = 3, flavour, random }`. Rounding: |v| >= 10
  whole, else one decimal. The sampler uses `math.log/exp/sqrt/cos`: bit-identical on one platform; a recipe is
  rolled once and stored in its item, so cross-platform last-bit differences cannot desync anything.
- **Latents**: each latent stat pick has `coreBlock.latentChance` = 55% to be a core stat (even odds among the
  three), else the theme / type / trait weighted pick. Measured: 58% of plant latent stats, 56% of meat.
- **Effectiveness**: matchable slots = typed plant/meat/fish inputs plus specific inputs that name a crop or meat item.
  0 matches 0.75; one matchable slot matched 1.0; else 1 match 0.9, 2+ 1.0. Scales L/C-mode recipe buffs only
  (S/T steps stay). The matcher fills specific slots first, then typed slots with the fewest planet candidates,
  preferring stacks from the recipe's planet, then stacks that fill the slot alone.
- **Latents**: union over distinct `varietyKey`s in slot order (items in fill order), at most 5 contributions; the rest
  go to `dropped`. Same ids sum (on/off effects take the max). Not scaled by effectiveness, not capped.
- **Name**: `variantName` with `{variety}` = the variety name of the ingredient in `variantSlot` (else the first typed slot).

## Offline tools
- `lua5.4 tools/cook/test_cookgen.lua [--sample FILE]` (also runs on `lua` 5.5 with identical output; luajit is
  not supported: no 64-bit integers). Uses `tools/cook/fakeroot.lua` (`path:query` aware) and
  `tools/cook/sbjson.lua`. Falls back to `tools/cook/fixtures/*.config` (from `make_fixtures.py`) when a data
  file is missing.
- `lua5.4 tools/cook/gen_cookindex.lua [--check]`.

## Test results (2026-12-07, real D1/D2 data, probabilistic core block)
`test_cookgen.lua`: 156 checks pass (lua5.4 and lua 5.5, identical output). Includes: core share sampler vs the
analytic quantiles, 2000-roll distribution (median, P(s<0.3), P(s<0.1)), core split mean/spread vs Dirichlet(8),
core block present and fixed, trade-offs never core, no zero-value buffs, random buffs within slots, per-tier mean
core value ≈ mean(s) x B / 3, latent core share 45-65%, budgets, caps, duplicates, signatures, tier gates,
effectiveness, latent cap 5, type coverage, planted seeds, builder cost.

Core share s (quantiles):

| quantile | 1% | 5% | 25% | 50% | 75% | 95% | 99% | mean | P(s<0.3) | P(s<0.1) |
|---|---|---|---|---|---|---|---|---|---|---|
| analytic | 0.157 | 0.363 | 0.615 | 0.729 | 0.795 | 0.873 | 0.940 | 0.687 | 3.2% | 0.53% |
| sampler (100k) / rolls (2000) | 0.157 | 0.360 / 0.36 | 0.615 / 0.61 | 0.729 / 0.73 | 0.795 / 0.80 | 0.872 / 0.88 | 0.939 | | 3.5% | 0.60% |

```
  sampler quantiles (analytic): 1% 0.157 (0.157)  5% 0.360 (0.363)  25% 0.615 (0.615)  50% 0.729 (0.729)  75% 0.795 (0.795)  95% 0.872 (0.873)  99% 0.939 (0.940)
  2000 rolls: s quantiles 5% 0.36  25% 0.61  50% 0.73  75% 0.80  95% 0.88;  P(s<0.3) 3.5%  P(s<0.1) 0.60%
  core split over 1173 unshifted rolls: core_damage 0.335 (sd 0.095), core_defense 0.335 (sd 0.093), core_health 0.330 (sd 0.094)  (Dirichlet(8): 0.333, sd 0.094)
```

Recipe rolls (300 per tier; positive points above B are trade-off refunds):
```
  tier  budget  mean pts(+)  mean -pts  buffs/food  core dmg/def/hp (mean)  mean s
  T1    100      101.7         2.3      5.25        23.3 / 23.6 / 23.8      0.692
  T2    120      122.2         3.0      5.30        28.8 / 27.6 / 28.2      0.680
  T3    140      142.2         3.0      5.28        32.0 / 33.3 / 34.2      0.683
  T4    160      162.7         3.6      6.28        37.6 / 38.7 / 37.8      0.677
  T5    180      182.6         3.5      7.44        41.9 / 41.8 / 42.4      0.690
  T6    190      192.9         3.8      7.39        42.2 / 43.5 / 44.5      0.674
  T7    200      202.6         3.5      7.35        48.9 / 44.7 / 50.5      0.707
```
Tier gates:
```
  tier  mean pT  universal  distinct  (2000 picks each)
  T1    2.13     81.3%      128
  T2    2.38     59.6%      166
  T3    2.90     39.7%      197
  T4    3.32     34.6%      230
  T5    3.85     36.5%      240
  T6    4.31     39.2%      223
  T7    4.63     41.8%      195
```

## Type coverage (500 planets)
```
== planet crop type coverage (500 planets)
  8.3 crops per planet
  type        planets
  brewing      55.6%
  fruit        55.2%
  fungus       55.8%
  legume       57.6%
  spice        58.2%
  starch       53.0%
  sweetener    57.4%
  vegetable    59.8%
```

## Sample output
```
T1 forest (themes: verdant)
  Dunebun                hue   -4  +30% Damage [fixed]; +21% Defense [fixed]; +30% Max Health [fixed]; +3.2% max HP regenerated per minute [fixed]; +24% Healing Received
  Dark Roast Coffee      hue  -16  +26% Damage [fixed]; +24% Defense [fixed]; +5.9% Max Health [fixed]; +27% Run Speed [fixed]; 5.4% chance to Dodge attacks
  Bread                  hue  -12  +21% Damage [fixed]; +31% Defense [fixed]; +27% Max Health [fixed]; +3.6% max HP regenerated per minute [fixed]; +18% Uncharged Attack Damage
T2 snow (themes: ice)
  Pb and J Sandwich      hue  144  +22% Damage [fixed]; +37% Defense [fixed]; +38% Max Health [fixed]; -60% Madness Build-up [fixed]; 10% chance to cause Bleeding (50% of hit over 5 s)
  Honey Bread            hue  147  +15% Damage [fixed]; +7.5% Defense [fixed]; +25% Max Health [fixed]; +12% max HP regenerated per minute [fixed]; +36% max HP per minute out of combat
  Mochaccino             hue  164  +17% Damage [fixed]; +22% Defense [fixed]; +30% Max Health [fixed]; +52% Max Energy [fixed]; +8.6% max HP regenerated per minute
T3 volcanic (themes: fire, earth)
  Pizzap Slice           hue  -52  +37% Damage [fixed]; +25% Defense [fixed]; +22% Max Health [fixed]; +56% Max Energy [fixed]; +56% Damage within 5 blocks
  Pussplum Tart          hue  -55  +56% Damage [fixed]; +23% Defense [fixed]; +38% Max Health [fixed]; +24% Max Energy [fixed]; +30% Poison Damage
  Legume Jam             hue  -30  +31% Damage [fixed]; +56% Defense [fixed]; +44% Max Health [fixed]; +9.4% Max Energy [fixed]; -23% Damage from lava, acid, spikes and falls
T4 jungle (themes: verdant, poison)
  Wattage Potage         hue   -5  +16% Damage [fixed]; +29% Defense [fixed]; +27% Max Health [fixed]; +55% Max Energy [fixed]; +60% Electric Resistance [fixed]; Heal 10% max HP on kill
  Compressed Algae       hue   13  +29% Damage [fixed]; +68% Defense [fixed]; +31% Max Health [fixed]; +20% Healing Received [fixed]; +10% Run Speed [fixed]; -20% Physical Damage [trade-off]; 15% chance to Mark (+3% damage taken per stack)
  Ocean Risotto          hue   -2  +24% Damage [fixed]; +50% Defense [fixed]; +66% Max Health [fixed]; +36% Breath Capacity [fixed]; +27% Swim Speed and Control [fixed]; -60% Darkness Hazard Severity
T5 toxic (themes: poison)
  Roast Dinner           hue   84  +45% Damage [fixed]; +59% Defense [fixed]; +39% Max Health [fixed]; +13% Primary Damage [fixed]; +3.1% max HP regenerated per minute [fixed]; -60% Radiation Hazard Severity; +96% Breath Regen
  Candy Automato         hue  106  +22% Damage [fixed]; +70% Defense [fixed]; +38% Max Health [fixed]; +25% Max Energy [fixed]; +36% Electric Resistance [fixed]; +7% All Elemental Resistances; 13% chance to Chill (20% slow for 2 s)
  Uberdinner             hue   83  +76% Damage [fixed]; +23% Defense [fixed]; +31% Max Health [fixed]; +16% Run Speed [fixed]; +25% Jump Height [fixed]; +21% Uncharged Attack Damage; +25% Defense vs projectiles
T6 midnight (themes: shadow, cosmic)
  Wheat Beer             hue -133  +35% Damage [fixed]; +39% Defense [fixed]; +30% Max Health [fixed]; +58% Jump Height [fixed]; +16% All Elemental Resistances [fixed]; -50% Heal Tech Power [trade-off]; +100% Ammo Capacity; -31% Uncharged Attack Damage [trade-off]; +60% Ice Resistance
  Liquid Oceanite Bottle hue -107  +28% Damage [fixed]; +57% Defense [fixed]; +46% Max Health [fixed]; +74% Swim Speed and Control [fixed]; +42% Ice Resistance [fixed]; +59% Shield Health and Regen; +49% Damage vs Cosmic Enemies
  Tearnut Butter Cookie  hue -110  +54% Damage [fixed]; +58% Defense [fixed]; +42% Max Health [fixed]; +28% Physical Resistance [fixed]; +19% Max Energy [fixed]; -48% Breath Drain; -75% Damage from Irradium
T7 alien (themes: eldritch, flesh)
  Cafe Au Lait           hue -100  +44% Damage [fixed]; +33% Defense [fixed]; +71% Max Health [fixed]; +17% Run Speed [fixed]; +17% Charge Speed [fixed]; +44% Damage while on the ground; +38% Physical Resistance
  Eggshoot Salad         hue  -93  +41% Damage [fixed]; +37% Defense [fixed]; +47% Max Health [fixed]; +38% Jump Height [fixed]; +47% Healing Received [fixed]; +30 Energy when hit (once per s); -20% Damage while at full HP [trade-off]; +34% Run Speed
  Garden Salad           hue  -74  +15% Damage [fixed]; +47% Defense [fixed]; +36% Max Health [fixed]; +62% Energy Regen [fixed]; +10% max HP regenerated per minute [fixed]; +78% Ice Damage; -31% Damage vs Creatures [trade-off]; +10% Damage per enemy within 8 blocks (max 5)

Varieties on a T3 jungle planet:
  Grove Automato           vegetable  common    ?hueshift=-6?saturation=6    
  Nettle Automato          vegetable  uncommon  ?hueshift=90?saturation=21   -100% Fall Damage
  Mossy Cocoa Pod          sweetener  rare      ?hueshift=-9?saturation=15   -19% Negative Status Duration; +7.5% Damage
  Thorn Cocoa Pod          sweetener  common    ?hueshift=101?saturation=20  
  Meadow Coffee Beans      brewing    common    ?hueshift=14                 
  Verdant Corn             starch     common    ?hueshift=16?saturation=1    
  Blight Corn              starch     common    ?hueshift=93?saturation=32   
  Wildwood Leafshell       vegetable  common    ?hueshift=-6?saturation=17   
  Mossy Potato             starch     uncommon  ?hueshift=-3?saturation=7    +10% Damage
  Leafy Rice               starch     common    ?hueshift=6                  
  Grove Mushroom           fungus     common    ?hueshift=3?saturation=3     
  Nettle Mushroom          fungus     common    ?hueshift=100?saturation=19  
  Verdant Tomato           vegetable  uncommon  ?hueshift=-5?saturation=8    +67% Meat Drop Chance
```
