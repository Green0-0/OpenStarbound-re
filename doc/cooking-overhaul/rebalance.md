# Cooking overhaul: recipe rebalancing audit

Companion to `audit.md`. Data: 351 distinct kitchen/brewing foods (370 recipes, campfire excluded), with plant-derived
intermediates squashed down to base ingredients and crops mapped to their plant types (`audit-scripts/expand.py`,
then `flags.py`). Gauge reference: `maxFood` = 70, drain 0.0583/s, so a full gauge lasts 20 minutes.

## Decisions already made (2026-12-07)
- Ovens, stoves and microwaves stay campfire-tier. Brewing stations (fermenter, distillery, winepress, mashing tun)
  and the coffee machine become extra cooking stations.
- FU effect plants are not folded in; they stay raw-eat effect items.
- Race diets stay as they are (to be handled later).
- Techs and weapons that drain hunger eat from the queue.
- Casual mode gets hunger ON. Planets at T7 or higher make T7 food.
- Everything else: the owner's best judgement, following the rules below.

## Problems found

### P1. The brewing chain explodes when flattened
`spirits` = sugar + apple mash + pear mash + peach mash + grape mash + yeast water + water + bottle. Every liquor is
built on spirits, so liquors flatten to 9-15 distinct ingredients and 20-40 items. Examples: darkrum (21 sugar,
15 water, 8 darkwood, 4 tree fruits), soulleafspritz (15 ingredients), elderbeer, fupinacolada.
It also needs 4 different fruit trees at once, which can never come from the same planet.

### P2. Absurd quantities
liquidpus 50 (chunkymeatcoffee), bonemeal 40 (hobbyglue), liquidelderfluid 25 (elderbeer), aether 20 + oil 20
(aetherdonut), and 10x of tearnut, soggypaper, fleshblock, spidersilk, oceanite, algae, soul-leaf seeds,
genesiberry seeds and drone bees.

### P3. Progression-locked materials
Recipe tier now comes from the planet, but about 40 recipes need materials gated by progression. A T1 planet
could hand out a recipe you can't make for hours. The materials: exotic matter, precursor fluid/grease,
unstable particles, dark matter, phase matter, thorium rod, zerchesium bar, effigium/quietus/corruption/uranium/
plutonium ore, durasteel ore, elder fluid, metallic hydrogen, aether, dark water, irradium, liquid crystal and
proto vials.

### P4. Recipes that can never reach 100%
18 final foods have no plant, meat or fish ingredient, so they're stuck at 75%: hobbyglue, bluecheese,
fubloodchalice, sourmilkandbees, pukacolaquantum, butteronastick, fualgaemeal, fuerithianalgaemeal,
thelusianwine, timewinderschnapps, protovex, rustmead, vxspecialblend, smallcrayonbox, orphanpaste,
fusoggypaper, bowlofbrains, oilstew, redsnow. (Plus intermediates like cheese, wort and honey jars, which leave the pool anyway.)

### P5. Effects that are terrible as permanent buffs
The effect is shown in parentheses, with the number of foods that carry it.
- Negative on-eat effects: burning (13), weakpoison (9), slow (39, every booze), negativehealth (7),
  insanity/madness (about 25). As a permanent share of the gauge these would be a constant DoT or slow.
- Full environmental immunities, which would bypass FU's EPP/augment progression:
  - the 7 cookies (magma, ice, uranium, plutonium, solarium, elder, flesh);
  - aetherdonut, shadowspirits, corvexdrink, codezerches;
  - soulleafspritz (no fall damage, breath, `dontstarve`, `nodamagedummy`).
- Resource or instant effects that aren't buffs: madnessgain (FU research currency), honeyheal/heal_tier/medkitheal
  (instant heals), booze (screen wobble).
- miracleambrosia has foodValue 9 999 999 and a special cooldown effect. fubloodchalice has foodValue -10.

### P6. Missing or odd gauge fill
81 foods have no foodValue: every booze and brewing product, 12 kitchen foods, and honey jars. Range of the rest: 3-95.
Nine foods fill 80 or more, which is more than the whole 70-point gauge.

### P7. Recipes that become identical once crops are types
42 groups covering 124 recipes. Examples:
- 10 juices become "1 fruit".
- 7 jams become "fruit + sweetener", and 5 more become "vegetable + sweetener".
- 5 schnapps, 5 fruit mashes, 4 vegetable juices.
- bread, corncob, dunebun and mashedpotato all become "1 starch".
- 3 fish dishes become "fish + starch".

The names (Grape Juice, Carrot Cake, Banana Split) would also be wrong when made from another crop of that type.

### P8. Joke and non-food recipes
fusoggypaper, caramelsoggypaper, smallcrayonbox, hobbyglue, gnomeandveggiesandwich, idiotsandwich (greghead),
greggnog, orphanpaste (jarredfetus), bowelchocolate (poop), sentientcookie (brain), duncecookie.

### P9. Odd inputs
- Seeds used as ingredients: soul-leaf and genesiberry seeds (10 each).
- Decorative objects as inputs: plating-table recipes turn food objects back into food.
- Batch outputs up to x24 (tearnutbuttercookie) and x10 (aetherdonut, soggy paper).

## Proposed rules (applied when generating the new recipe set)

- **R1 Size caps (loosened 2026-12-07).** After squashing: at most 8 ingredient slots, at most 8 of any one
  ingredient, at most 24 items in total. Only recipes over that are scaled down (proportionally, rounded up).
  This hits the outliers (pus 50, bonemeal 40, elder fluid 25, aether/oil 20) and leaves ordinary recipes alone.
- **R2 Brewing (loosened).** No spirits/mash/wort/yeast intermediates; they are squashed like the rest. The
  "4 different tree fruits" pattern becomes 4 `fruit` slots (any fruit, so one planet can satisfy them all).
  Liquors keep their character and size up to the R1 caps. Darkwood (the barrel) at most 2. Wheat sprout and malt
  become `starch`. Recipes stay at their original brewing station.
- **R3 Tier gates (replaces "no progression-gated inputs").** Progression-locked inputs are KEPT. Instead every
  recipe gets a tier window `[minTier, maxTier]` (planet tiers 1-7; T7+ planets count as 7), and recipe drops are
  weighted towards planets near the recipe's preferred tier:
  - `minTier` = the highest progression tier among its inputs (ore/bar/liquid/material tier in FU, e.g. durasteel
    and titanium T4, aegisalt/ferozium/violium T5, solarium T6, quietus/precursor/exotic matter/dark matter T6-7).
    A recipe never drops on a planet below `minTier`.
  - Complexity score = slots + total items / 4 + gated-input tier + original rarity (common 0 ... legendary 3).
    It maps to a preferred tier `pT` (1-7).
  - **Universal recipes (~30%)**: simple recipes (no gated inputs, complexity in the bottom third) have the window
    [1,7] and a flat weight, so they can come from any planet.
  - **Gated recipes (~70%)**: window `[max(minTier, pT-2), 7]`. Drop weight on a planet of tier t is
    `exp(-((t - pT)^2) / 2)`, so a T7 recipe mostly drops on T6-7 planets, a T2 recipe mostly on T1-3 planets but
    can still show up higher. High tiers get more complex recipes and low tiers more simple ones, and nothing is
    impossible to craft where it is found.
  - The recipe's food tier is still the planet's tier, not `pT`.
- **R4 Every food has at least one planet ingredient** (a plant type, meat or fish). The 18 in P4 each get one that
  fits their theme, e.g. algae meals + vegetable, bloodchalice + fruit.
- **R5 Effects become buffs.**
  - Negative effects turn into trade-offs inside the buff set. Spicy: +fire resistance and fire damage,
    -ice resistance. Toxic: +poison. Booze: +damage, -accuracy or -speed. Never a permanent DoT or slow.
  - Drunk wobble, madness gain and instant heals become **on-eat effects**: applied once when eaten, outside the queue.
  - Environmental hazards: food gives at most partial resistance (scaled by tier and share of the gauge),
    never full immunity, no breath, no `dontstarve`.
- **R6 Fill.** Keep the original foodValue and clamp it to 5-70. Missing values: drink 10, booze 15, honey 10.
  fubloodchalice becomes 10; miracleambrosia becomes 70 and is turned into a normal legendary food.
- **R7 Merge crop-named duplicates.** Families that collide only because of the crop become one recipe named after
  the variety used, e.g. "<Variety> Juice", "<Variety> Jam", "<Variety> Schnapps". About 60-70 fewer recipes.
  Collisions with distinct identities (fishdumplings, fishfingers, fishpie) stay separate but get a second
  ingredient or different counts so they are distinguishable.
- **R8 Drop pure joke recipes** (P8 list) from the blueprint pool. Gross but real foods (booger bread, offal smoothie,
  pest puree, sewer fries) stay, with quantities normalised.
- **R9 Not blueprints.** Cheese, butter, honey jars, caramel and chocolate stay plain kitchen-craftable generic
  ingredients, with no tags and always known. Seeds are never ingredients. Batch output is capped at x5, with fill
  per item scaled so total fill per craft is preserved.
