# Owner's spec (verbatim, 2026-12-07)

Now, we will perform a complete overhaul of how cooking and agriculture works. You will have to rip apart FU for this, that is okay. You’ll also have to patch a lot of other things; make sensible design decisions there and try to keep as many things working as possible.

The core concept will be this:

Each food item is tied to a set of buffs. The player’s hunger gauge now stores the food buffs in a queue, and the buffs are granted to the player proportional to how much space they occupy in the gauge (0 to 100%). Note that “the gauge” specifies the gauge when it is completely full, so if the player is hungry they are missing out on buffs. The hunger gauge then acts as a queue for the buffs where as the gauge depletes the oldest buff slowly drains out; eating new food adds new buffs to the gauge (you can also force eat when full to push out older buffs and replace them with new ones). The gauge is colored in chunks, where each chunk represents a specific food item with a specific buff. Icons are also attached to each chunk to further indicate the food. Note that dying causes you to lose all your food buffs.

Each food item shows its buffs directly in a list. These buffs are shown at their 100% value (ie: the strength of the buff if the player only ate that food to max out their hunger gauge). Buffs are rebalanced so that they fit a permanent buff, with the idea that:
T7 food - average 100% improvement to damage, defense, and health (all 3 at once)

T6 food - average 95% improvement…

T5 food - average 90% improvement…

T4 food - average 80% improvement…

T3 food - average 70% improvement…

T2 food - average 60% improvement…

T1 food - average 50% improvement…

The above reference is only for balancing purposes; in practice, the actual buff values will be spread between stats, resistances, special effects, and so on; food should not just have generic buffs and actually be unique/interesting.

As for how these food items are obtained, they will be completely overhauled from the previous cooking system. Only the campfire (and its associated recipes) will be able to make standard food; these foods do not provide any buff; these weaken the player and are only meant as a last resort. Any cooking station/kitchen counter is capable of making the new food. To start with, all existing recipes for cooking here are removed, and all existing foods are removed besides the generic ones found at the campfire. Additionally, all plants that primarily serve a cooking purpose (wheat, rice, banana, etc) will be removed. Do not delete these entirely; they will be repurposed. Furthermore, meat and fish will instead be classified based on the planet it originated from. The FU agriculture tree and crafting recipes will have to be adjusted accordingly to fit the modifications. Quests may also have to be changed.

Now, firstly, these plants will now spawn in randomly modified forms on planets. Each planet will have a couple random varieties. Each plant and its drops is tagged according to its type, ie: starch. If possible, the planet and its drops should also be thematically recolored. In either case, the plant and its drops are additionally tagged with the planet they came from. Plants keep their tags even if off world, enabling farming. Meat and fish will also be given latent buffs, which are fixed based on the creature and world (ie: a dark poptop from a specific shadow moon will always have the same latent buffs). Note that planets where plants do not exist (like moons) cannot have recipes or plants.

Furthermore, plant varieties may, with some low chance, hold special latent buffs. If food is cooked with a plant containing latent buffs, those buffs are added to the finished result (does not stack within the same plant variety, they are added only once if the recipe contains the planet). These buffs are usually small (ie 10%). The randomly generated plant varieties are divided into common, uncommon, rare, and legendary, with common having no buffs and uncommon/rare/legendary containing buffs of increasing strength/uniqueness (producing fruit more slowly). Planets tend towards having only common variety plants, so rarer plants are harder to find. The exact buff is randomly generated with a heavy preference towards thematically appropriate buffs (based on the planet). There is a very diverse and large list of possible buffs.

To cook something, you need a recipe (which just works like a blueprint; you acquire one and use it and it becomes learned), a cooking station, and the ingredients. At the cooking station, you select the recipe you want to make. Recipes are abstract, meaning they specify only the type of the ingredients required (ie: starch) for plant ingredients. Other ingredients are specified normally. After inputting the necessary ingredients into the cooking station, you can choose to make however many copies of the food you have enough ingredients for. By default, the recipe will be cooked with 75% effectiveness, meaning the buffs are decreased b 25%. In any of the ingredients used were sourced from the same planet as the recipe, then this rises by 15%; if two ingredients share the recipe’s planet then it rises by 25% to 100%. If the recipe only contains one ingredient where this is possible, then the first ingredient used of the same planet causes it to rise to 100%. Meat varieties and fish also count. Of course, the latent buffs of all the plants (and meat/fish) are added together. Note that latent buffs between different plants stack without limit. Note that intermediate ingredients, which would normally be crafted by plants/meat, are removed, so that there is no conflict of tagging. Their ingredients are instead squashed into the final recipe. Generic intermediates that do not interact with the new system can be kept.

Cooking recipes are similarly randomly found on a planet (and are tagged with the planet they arise from). Unlike plants, there are no specific cooking recipes found on a planet, so every recipe found will be unique. Cooking recipes/produced items are recolored based on the planet’s theme if possible. The recipes required materials are based off the ones removed from the game; they are not randomly generated. The amount of food a recipe fills is also based on its original value and not randomized. The recipes tier is based on the planets tier, not the recipes original tier. However, for certain recipes with a ridiculous amount of ingredients, they are nerfed slightly to be more reasonable to craft; rebalancing is broadly done for some recipes that wouldn’t fit the new changes (also in cases where a recipe would be too powerful). Each recipe has a tier and contains fixed buffs (buffs that are guaranteed and scaled by the tier arising from the theme, ie: a coffee gives movement speed) and random buffs (buffs randomly picked with a small bias towards thematically appropriate buffs).

The acquisition method of the recipes is not too important for now; simply put them in random chests and in NPC quests as a reward.

Lastly, note that the kitchen station’s tier is irrelevant. Rotting works as usual and the time is based on the original time.

## Decisions since (all 2026-12-07)
- All audit concerns: fix with best judgement. Casual mode: hunger ON. T7+ planets give T7 food.
- Ovens/stoves/microwaves stay campfire-tier. Brewing stations (fermenter, distillery, winepress, mashing tun) and
  the coffee machine are extra cooking stations.
- FU effect plants: not folded in, kept as raw-eat effect items.
- Race diets: keep as usual, handled later. Hunger-draining techs/weapons eat from the queue.
- Rebalancing as in `rebalance.md` (caps loosened, progression-locked inputs kept with tier gates, specials removed).
- Buffs: `buffs.md`. Specials removed. Recipe budget 200 at T7. Plant latents 10/15/20. Max 5 latent
  contributions per food ("latent buffs stack" within that cap).
- Testing is done only by the orchestrator, never by subagents.
