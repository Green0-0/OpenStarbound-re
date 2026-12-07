# Cooking overhaul: data files (agent D1)

The four data assets in `assets/cook/cook/`. They were generated once from `buffs.md`, `disposition.json` and the
merged vanilla+FU data (the audit pickles), and are now the source of truth: edit them by hand. Numbers come from
`buffs.md`. Where these files and `buffs.md` disagree, a judgement call below explains why.

## buffs.config (DESIGN section 4)
- `budget`, `latents`: the blocks of DESIGN 4, plus `stepHigh` 0.75, random-roll weights (theme x2, flavour x1.5),
  `maxSignaturesPerFood` 1, latent stat counts per rarity, rarity shares, growth multipliers and the latent pick
  weights (theme x8, primary x1.5, type nudge x2, meat trait x4, meat theme x4).
- `buffs`: 210 entries: every id of `buffs.md` 1-10 (8 element rows each for `off_el_`, `off_anti_` and `def_res_`;
  6 `en_tech_`; 5 `mob_slowimm_` (`mud snow slime tar sand`); 7 `env_liquid_` (`lava acid tar pus elder darkwater irradium`);
  10 `eat_*` on-eat entries, group `oneat`, mode `I`, with a `defaultValue`).
- Fields: `name group unit cost cap hardCap mode pools themes signature negative desc descNeg apply`, plus optional
  `notes`, `integer` (pierce, bounce), `tierScale` (def_flat: X = 1.5 x tier), `element`, `hazard`, `liquid`,
  `techKind`, `slowFamily`, `stacksMax`, `aliasOf`, `negativeOnly`, `defaultValue`.
- `desc` is used for values >= 0, `descNeg` for values < 0, and `{v}` is always the absolute value. `descNeg` null = never negative.
- `apply` follows the `conventions` block: multiplier ops get `1 + total x scale`, `value` gets `total x scale`,
  `effect` sets stat `cook_<id>` = total (this matches `queue.lua`). S/T totals are the step level or the tier.

### Apply decisions
- Existing stats, with semantics checked in FU scripts: `maxHealth`/`maxEnergy`/`powerMultiplier` effectiveMultiplier 0.01;
  `<element>Resistance` value 0.01; `critChance` value 1 (an integer percent, `crits.lua`); `critDamage` 0.01;
  `healingBonus` 0.01; `fuCharisma` and `maxFood` baseMultiplier 0.01 (FU uses baseMultiplier 1.2 / base 70);
  `<kind>techBonus` 0.01; `energyRegenPercentageRate` baseMultiplier; `energyRegenBlockTime`, `breathDepletionRate`
  and `foodDelta` baseMultiplier -0.01; `fallDamageMultiplier` value -0.01; `knockbackThreshold` baseMultiplier
  plus `grit` 0.005; `mentalProtection` 0.01; slow immunities, `stunImmunity`, the weather immunities and the slip immunities as value 1.
- `core_damage` uses only `powerMultiplier`. `reFood_damage` was dropped at R2a's request, because powerMultiplier
  already scales re damage. `core_defense` is a hook (1/(1+d)). `off_seccost` uses `reFood_secondaryCost` with scale -0.01.
- Hazards `env_heat..env_storm` use new stats `cookHazard_<kind>` (a fraction) that patched FU hazard effects read (DESIGN 8.2).
- `effect` kind only for movement, glow and pickup: `mob_speed jump air lowgrav swim climb feather doublejump wallcling waterwalk lavawalk`,
  `env_glow`, `uti_pickup` (FU pickup is an aura projectile, not a stat). `jumpModifier` is not used because it
  only affects AI pathing. Regen, barrier and overheal are body hooks (DESIGN 8.2), because `healthRegen` is absolute HP/s.
- `sus_medkit` is a hook, not `healingBonus`. Sharing that stat with `sus_healbonus` at a cheaper cost would be a loophole.
- `def_res_<el>` applies the FU stat only. `reDamageTaken_<element>` (also listed in buffs.md) is left out so that resistance is not counted twice.

### Trade-off flags (`negative`)
These follow the buffs.md 9 rule: only L mode, only sections 1-7, never crit, dodge, section 8 or `mob_lowgrav`.
**Deviation:** `mob_speed` and `mob_jump` are allowed although they are hard-capped, because the trade-off table itself
uses "-run speed" and "-jump". Also excluded: rewards whose negative makes no sense (on-kill/on-hit, shields, thorns,
situational regen, stacking situational damage, i-frames, secondary power, tech cost). New id **`neg_tipsy`**
(group `tradeoff`, `negativeOnly`) implements the boozy "-accuracy (Tipsy)" trade-off. `en_overclock` is an alias
of `sit_fullenergy` (no pools, never rolled).

### Themes on rows without a theme column (1, 2.1, 2.2, 3.1, tech, slows, liquids)
- Element rows use the themes whose element (11.2) matches. light counts for both cosmic and physical. The anti-element
  rows use the same themes, because a planet's creatures tend to share its element.
- Weapon stats, tech kinds, slow families and liquids were picked from the 11.2 favoured lists. `env_hunger` and
  `uti_appetite` list "starch" as a theme in buffs.md, but starch is a plant type. It now lives in
  `crops.config typeNudges`, not in the themes.

## themes.config
- `themes` (21, with a colour hint), `themeElement` (light = null, plus `themeElementFallback`), `themeOpposite`,
  `favoured` (11.2 as buff ids).
- `planetThemes`: buffs.md 11.1 plus every other planet type in the merged `terrestrial_worlds.config` (all 79 are covered),
  plus `asteroids`. `noPlantPlanetTypes`: the 14 types with no wild farmables in the merged biome data (arctic, barren,
  cyberspace, fugasgiant1-5, futentaclet10, moon, moon_desert, moon_stone, moon_toxic, tentacle), plus asteroids.
  **Decision:** moons that FU gives plants (moon_volcanic, moon_shadow, crystalmoon, icemoon, metallicmoon) keep plants.
  buffs.md 11.1 gives them themes, and C3 guarantees at least 3 crop types. `nonCelestialHasPlants` is false.
- `biomeThemes` (secondary/primary biome names and instance worlds), then `biomeKeywordThemes` (substring rules,
  first match wins), then `defaultThemes`.
- `flavours`: the pool for each flavour (11.3) and `detect` rules (`anyTypes`, `allTypes`, `noTypes`, `minTypeCount`, `items`,
  `itemPatterns` (Lua patterns), `fuEffects`, `stations`, `nameKeywords`). The rules are applied to the original recipe
  (inputs before squashing, output name, station, effects). Score = matched rule groups. Ties are broken by `flavourOrder`.
  `defaultFlavour` covers the rest.
- `fuEffectMap`: all 177 effects found on removed or kept foods. Each maps to a list of buff ids, `eat_*` ids,
  `diet`, `tradeoff` or `ignore`. `fuEffectPatterns` is the regex fallback, and `onEatValues` gives on-eat strengths for each FU effect.
- `tradeoffs`: buffs.md 9 by flavour. "heavy" is mapped to hearty and savory, "eldritch" to exotic. Fresh, baked, dairy,
  honeyed, seafood and fungal are D1 extrapolations. `glassCannon` holds the rare "any flavour" -defense/+damage rule.

## crops.config
`types`, `typeNames`, `typeNudges` (12.1; nut is a D1 pick), and `crops` (59 entries: 49 farm crops, 8 tree fruits,
kelp and cacti). Each entry has `type source produce seeds objects [plants{stems,foliage}] baseGrowth color itemPath [byproducts notes]`.
`seeds`/`objects` are every farmable object that yields the crop, wild ones included (in Starbound the seed item is the farmable object).
Stems and foliage are computed from `dropConfig` in the merged data. `objectCrop` is the reverse lookup
(`<object>` or `stems:<name>` / `foliage:<name>` -> crop).
Quirks: thornfruit's seed is `thornplant`, shroom has only `mushroomseed` (wild shrooms come from mushroom stalks and redcaps),
whitespineshell's seed is `whitespine`, coconut is a thrownitem, and snowmen dropping carrots are not tagged.

## meats.config
- `items`: alienmeat, rawpoultry, rawbacon, rawham, rawribmeat, rawtentacle, fupest (meat); rawfish, fulobster (fish).
  `notTagged` lists meatchunk (intermediate), prepared meats and tentacleproduce.
- `traitBuffs`: trait -> M-pool buff ids (element_<el>, flying, aquatic, burrowing, armoured, large, fast, venomous, plus
  D1's `predator`/`critter`). Only M-pool ids are used (checked by assertion).
- `heuristics`: which monstertype keys to read for each trait, with thresholds taken from the merged data's distributions
  (`touchDamage.damageSourceKind`, resistance + status immunity >= 0.6, `movementSettings.gravityEnabled`/`flySpeed`/`runSpeed`,
  `behavior`, `burrowProjectile`/`segmentMonster`, `protection` >= 25, `bodyMaterialKind`, `maxHealth` >= 300 or bound box >= 100,
  `monsterClass` boss/guardianboss/rare, `bossExtraResistsValue`, `damageBar`), plus keyword lists.
- `fishCatchTraits`: fishing pool keys (biomes in `fishingspawner.config`) and liquid names, with `fishCatchKeywords` as the fallback.
  `pseudoMonsterTraits`/`pseudoMonsterThemes` cover tags without a monstertype: fulobster, fupest, isn_meatplant,
  heckbush, bloodbloom, corpse (requested by C4).
