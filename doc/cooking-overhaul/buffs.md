# Cooking overhaul: food buff catalogue

Every effect that can appear on a food: as a recipe's fixed buffs, its random buffs, a plant variety's latent
buffs, or a meat/fish latent buff. Companion to `audit.md` and `rebalance.md`. Draft 1, 2026-12-07.

## 0. How the numbers work

### 0.1 Display, share and effectiveness
- A food shows every buff at **100%**: the strength you get if that food alone fills the whole gauge.
- What you actually get = displayed value x **share** (that food's part of the full gauge, 0-1) x
  **effectiveness** (75-100%, from cooking).
- The same buff from several foods in the queue sums: the gauge works as a weighted average, so one food's
  display value is also the most that buff can reach through recipe buffs.
- **Latent buffs** (from plants, meat, fish) are added to the finished food's display. They are scaled by share but
  **not** by effectiveness, so a rare plant is always worth its full value.
- **At most 5 latent contributions per food** (one contribution = one stat from one variety or creature). They are
  taken in ingredient order and the rest are dropped; the tooltip shows dropped ones greyed out. Each variety still
  counts only once, however many of it the recipe uses (spec). Stats marked with a **hard cap** are clamped on the
  player's *total*, whatever the source.

### 0.2 Budget (points)
1 point (pt) = +1% max health. The three core stats cost 1 pt per 1%, so the spec's reference
("T7 = +100% damage, defense and health on average") is 300 pt. The recipe's own buffs get 2/3 of that (200 pt at T7);
the rest comes from latents: 5 contributions x up to 20 pt = up to 100 pt. A T7 dish therefore tops out around
200 + 5 x 20 = 300 pt.

| Food tier | T1 | T2 | T3 | T4 | T5 | T6 | T7 (T7+ planets) |
|---|---|---|---|---|---|---|---|
| Reference avg improvement | 50% | 60% | 70% | 80% | 90% | 95% | 100% |
| Recipe budget B | 100 | 120 | 140 | 160 | 180 | 190 | 200 |
| Max with 5 latents (+100) | 200 | 220 | 240 | 260 | 280 | 290 | 300 |

- **Core block** s x B (s random, median 0.73, mostly even over damage, defense, health), the rest half **flavour fixed buffs**, half **random buffs** (section 13).
- **Trade-offs.** Each random slot has a 15% chance to be a trade-off: a negative stat whose |cost| x 0.75
  is refunded into the positive buffs of the same food.
- **Budget split inside a slot.** A slot's points go to one buff. The displayed value = points / cost, clamped to the
  buff's **food cap**. Points lost to the cap flow back into the next slot.

### 0.3 Scaling modes
| Mode | Meaning |
|---|---|
| **L** linear | value x share x effectiveness. The default. |
| **C** chance | the proc *chance* scales linearly; magnitude, duration and cooldown are fixed. |
| **S** step | an on/off or integer effect. Active (or +1) once the summed share x effectiveness of foods carrying it reaches **0.25**, +2 at 0.75 for integer stats. The tooltip says "needs 25% of gauge". |
| **T** tiered magnitude | an S-mode effect whose *strength* (radius, damage, size) uses the food's tier, not share. |

### 0.4 Implementation keys
- **S** existing engine/FU stat: a status-effect stat modifier with the same id.
- **B** re-weapon bridge (new, small): `reweapon.lua` adds `status.stat("reFood_<stat>")` into its trait stat
  aggregation, so food feeds the `re` stat vocabulary (`damage`, `attackSpeed`, `pierce`...) for every re weapon.
- **P** target-side pipeline stat (`damagepipeline.lua`): `reDamageTaken`, `reDamageTaken_<element>`,
  `reNegateDamage`, plus new conditional stats.
- **H** a re hook on the holder (hitDealt, kill, damage taken...), run by a new `foodhooks.lua` primary script that
  also implements every proc.
- **N** new status effect / script (listed in its row).
- **E** engine change (named in its row).

For non-re weapons, techs and FU weapons, "damage" also feeds vanilla `powerMultiplier`. Elemental and
conditional damage buffs only work on re weapons.

### 0.5 Pools
- **F**: fixed recipe buff (picked from the recipe's flavour, section 11.3).
- **R**: random recipe buff.
- **U / Ra / L**: plant latent at uncommon / rare / legendary.
- **M**: meat/fish latent.
- `!` = **legendary signature**: a fixed-cost on/off effect. A legendary plant may roll one in place of its 20 pt
  (its flat cost is ignored for latents). Recipe rolls take at most one signature per food, and only if the slot
  budget covers the flat cost.

Costs are pt per displayed unit (per 1% for % stats, per 1 for flat stats). The food cap is the largest displayed
value one food may show.

---------------------------------------------------------------------------------------------------------

## 1. Core (the balance reference)

| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Impl |
|---|---|---|---|---|---|---|---|
| core_health | Max Health | +% | 1.0 | 150 | L | F R U Ra L M | S `maxHealth` (effective multiplier) |
| core_damage | Damage (all you deal) | +% | 1.0 | 150 | L | F R U Ra L M | B `damage` + S `powerMultiplier` |
| core_defense | Defense: incoming damage x 1/(1+d) | +% | 1.0 | 150 | L | F R U Ra L M | P `reDamageTaken` = 1/(1+d)-1 |

Defense is defined so that +100% defense is worth exactly +100% health.

## 2. Offense

### 2.1 Weapon stats (re vocabulary)
| ID | Buff | Unit | Cost | Food cap | Hard cap | Mode | Pools | Impl |
|---|---|---|---|---|---|---|---|---|
| off_primary | Primary damage | +% | 0.7 | 150 | | L | F R U Ra M | B `primaryDamage` |
| off_basic | Uncharged attack damage | +% | 0.6 | 150 | | L | R U Ra | B `basicDamage` |
| off_charged | Charged attack damage | +% | 0.5 | 200 | | L | R U Ra | B `chargedDamage` |
| off_secondary | Secondary (energy ability) damage | +% | 0.6 | 200 | | L | F R U Ra | B `secondaryDamage` |
| off_secpower | Secondary effect power | +% | 0.8 | 75 | 100 | L | R Ra L | B `secondaryPower` |
| off_seccost | Secondary energy cost | -% | 1.2 | 40 | 60 | L | R Ra L | B `secondaryCost` |
| off_atkspeed | Attack speed | +% | 1.5 | 40 | 60 | L | F R U Ra L | B `attackSpeed` |
| off_chargespeed | Charge speed | +% | 0.8 | 75 | 100 | L | F R U Ra | B `chargeSpeed` |
| off_knockback | Knockback dealt | +% | 0.15 | 200 | | L | F R U M | B `knockback` |
| off_size | Weapon / projectile size | +% | 0.3 | 75 | 120 | L | R U Ra | B `size` |
| off_projspeed | Projectile speed | +% | 0.15 | 100 | | L | R U | B `projectileSpeed` |
| off_projlife | Projectile range (lifetime) | +% | 0.2 | 75 | | L | R U | B `projectileLifetime` |
| off_pierce! | Penetration | +1 | 30 | 1 | 2 | S | Ra L | B `pierce` |
| off_bounce | Projectiles bounce on walls | +1 | 15 | 2 | 3 | S | Ra L | B `bounces` |
| off_critchance | Critical hit chance | +pp | 3.0 | 25 | 35 | L | F R U Ra L M | H crit roll in `computeDamage` + S `critChance` (FU weapons) |
| off_critdmg | Critical hit damage | +% | 0.5 | 100 | 200 | L | R U Ra L | H + S `critDamage` |
| off_energygain | Energy gained per hit | +% | 0.8 | 75 | 100 | L | F R U Ra | B `energyGain` |
| off_ammo | Ammo capacity | +% | 0.3 | 100 | | L | R U | B `ammoMax` |

### 2.2 Elemental damage (re `atk.element`)
One buff per element: **physical, fire, ice, electric, poison, shadow, cosmic, radioactive** (8 x 2 rows).

| ID pattern | Buff | Unit | Cost | Food cap | Mode | Pools | Impl |
|---|---|---|---|---|---|---|---|
| off_el_<element> | <Element> damage | +% | 0.4 | 150 | L | F R U Ra L M | H `computeDamage` if `atk.element` matches |
| off_anti_<element> | Damage vs <element> enemies (SPEC anti-element) | +% | 0.3 | 150 | L | R U Ra M | H (target's element affinity) |

Theme pick: a planet theme picks its element (section 8). Fire, ice, electric and poison appear most.

### 2.3 Situational damage (all +%, H in `computeDamage`)
| ID | Condition | Cost | Food cap | Pools | Themes |
|---|---|---|---|---|---|
| sit_creatures | vs creatures (monsters) | 0.5 | 100 | F R U Ra M | verdant, flesh |
| sit_npcs | vs hostile NPCs | 0.5 | 100 | R U Ra | industrial |
| sit_bosses | vs bosses | 0.8 | 60 | R Ra L | eldritch, temporal |
| sit_fullhp_self | while you are at full HP | 0.5 | 100 | R U Ra | light, crystal |
| sit_lowhp_self | while you are below 30% HP | 0.35 | 150 | R U Ra M | flesh, fire |
| sit_fresh_target | vs enemies above 90% HP | 0.4 | 150 | R U Ra | crystal, ice |
| sit_execute | vs enemies below 30% HP | 0.5 | 100 | R U Ra M | shadow, flesh |
| sit_close | within 5 blocks (fades -5%/block) | 0.5 | 100 | R U Ra M | earth, flesh |
| sit_far | beyond 15 blocks (ramps +5%/block) | 0.5 | 100 | R U Ra | cosmic, aquatic |
| sit_airborne | while airborne | 0.4 | 100 | R U Ra | gravity, cosmic |
| sit_grounded | while standing on ground | 0.3 | 100 | R U | earth |
| sit_still | while standing still | 0.4 | 100 | R U Ra | crystal, earth |
| sit_moving | while running | 0.5 | 80 | R U Ra | arid, electric |
| sit_night | at night or underground | 0.4 | 100 | R U Ra M | shadow, fungal |
| sit_day | in daylight on a surface | 0.4 | 100 | R U Ra M | light, verdant, arid |
| sit_liquid | while in liquid | 0.3 | 120 | R U Ra M | aquatic, slime, tar |
| sit_firsthit | first hit on each enemy | 0.4 | 150 | R U Ra | shadow |
| sit_crowd | per enemy within 8 blocks (max 5) | 2.0 per %-per-enemy | 10/enemy | R Ra | eldritch, flesh |
| sit_alone | no other enemy within 12 blocks | 0.4 | 100 | R U Ra | shadow, ice |
| sit_momentum | per kill in the last 10 s (max 5 stacks) | 2.0 per %-per-stack | 10/stack | R Ra L | fire, electric |
| sit_ramp | per consecutive hit on the same target (max 10) | 2.5 per %-per-stack | 5/stack | R Ra | electric, industrial |
| sit_debuffed | vs slowed / frozen / feared / marked / burning enemies | 0.5 | 100 | R U Ra | ice, poison |
| sit_fullenergy | while energy is above 80% | 0.4 | 100 | R U Ra | electric, industrial |
| sit_hazard | while in a hazardous biome or weather | 0.3 | 120 | R U Ra M | radiation, fire, ice |
| sit_shielded | while a food barrier is up | 0.4 | 100 | Ra | crystal |

### 2.4 On-hit procs (H `hitDealt`; mode C unless noted)
Magnitudes scale with the food tier (T). The cost is per 1 pp of proc chance.

| ID | Effect | Magnitude (fixed) | Cost /pp | Food cap | Pools | Themes |
|---|---|---|---|---|---|---|
| proc_burn | Ignite: DoT 30% of hit over 3 s | | 1.2 | 30 | F R U Ra M | fire |
| proc_chill | Chill: slow 20% for 2 s (not bosses) | | 1.0 | 30 | F R U Ra M | ice |
| proc_freeze | Freeze 0.5 s (cooldown 2 s per target, not bosses) | | 3.0 | 15 | Ra L | ice |
| proc_shock | Shock: arcs to 1 enemy for 40% of hit | | 1.5 | 30 | F R U Ra M | electric |
| proc_poison | Poison stack: 4%/s of hit for 5 s, stacks to 5 | | 1.2 | 30 | F R U Ra M | poison, fungal |
| proc_bleed | Bleed: 50% of hit over 5 s | | 1.4 | 25 | R U Ra M | flesh, physical |
| proc_mark | Vulnerable: +3% damage taken per stack (10 stacks, 5 s) | | 1.5 | 40 | R Ra | shadow, eldritch |
| proc_fear | Fear on first hit: flees 2 s (not bosses) | | 2.5 | 30 | Ra L | eldritch, shadow |
| proc_stun | Stagger 0.3 s (cooldown 3 s per target) | | 2.0 | 15 | R Ra M | earth, gravity |
| proc_radiate | Irradiate: radioactive DoT + target takes +10% damage | | 1.5 | 25 | R Ra M | radiation |
| proc_corrode | Corrode: target defense -15% for 4 s | | 1.4 | 25 | R Ra M | poison, tar |
| proc_entangle | Root: immobile 1 s (cooldown 4 s per target) | | 2.5 | 15 | Ra M | verdant, fungal |
| proc_blind | Blind: enemy attacks miss 30% for 3 s | | 2.0 | 20 | Ra | light, shadow |
| proc_sticky | Glue: slow 35% for 3 s | | 1.0 | 30 | R U M | slime, tar |
| proc_cosmic | Starfall: a cosmic bolt hits for 60% of hit | | 2.0 | 20 | Ra L | cosmic |
| proc_chain | Chain: the hit jumps to 1 nearby enemy at 50% | | 2.0 | 30 | Ra L | electric |
| proc_lifeleech | Leech life: heal % of damage dealt | % of dmg | 10 per 1% | 3 | Ra L M | flesh, shadow |
| proc_energyleech | Siphon: +1 energy per hit, per pp | | 1.0 | 25 | R U Ra | electric, cosmic |

## 3. Defense

### 3.1 Resistances (FU resistance stats, additive)
| ID | Buff | Unit | Cost | Food cap | Hard cap | Mode | Pools | Impl |
|---|---|---|---|---|---|---|---|---|
| def_res_<element> (x8) | <Element> resistance | +% | 0.35 | 60 | +75 from food | L | F R U Ra L M | S `<element>Resistance` + P `reDamageTaken_<element>` |
| def_res_all | All elemental resistance (not physical) | +% | 1.8 | 25 | 40 | L | R Ra L | S all 7 |

### 3.2 Conditional and structural defense
| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|
| def_lowhp | Defense while below 30% HP | +% | 0.35 | 150 | L | R U Ra M | earth, flesh | P |
| def_fullhp | Defense while at full HP | +% | 0.35 | 150 | L | R U Ra | crystal, light | P |
| def_still | Defense while standing still (after 0.5 s) | +% | 0.4 | 120 | L | R U Ra | earth, crystal | P |
| def_moving | Defense while running | +% | 0.4 | 100 | L | R U Ra | arid, verdant | P |
| def_airborne | Defense while airborne | +% | 0.3 | 100 | L | R U | gravity | P |
| def_liquid | Defense while in liquid | +% | 0.3 | 120 | L | R U M | aquatic, slime | P |
| def_projectile | Defense vs projectiles | +% | 0.5 | 120 | L | R U Ra | crystal, industrial | P |
| def_contact | Defense vs melee and contact damage | +% | 0.5 | 120 | L | R U Ra M | earth, flesh | P |
| def_boss | Defense vs bosses | +% | 0.6 | 80 | L | R Ra L | temporal, eldritch | P |
| def_dot | Damage-over-time taken | -% | 0.3 | 60 | L | R U Ra M | fungal, poison | P (Status damage type) |
| def_hazard_dmg | Damage from hazards: lava, acid, spikes, falls | -% | 0.2 | 60 | L | R U M | fire, earth | P |
| def_knockback | Knockback resistance | +% | 0.15 | 100 | L | F R U M | earth, gravity | S `knockbackThreshold`, `grit` |
| def_fall | Fall damage | -% | 0.1 | 100 | L | F R U M | gravity, slime | S `fallDamageMultiplier` |
| def_statusdur | Negative status duration | -% | 0.4 | 50 | L | R U Ra | verdant, light | N duration scaler in `foodhooks` |
| def_dodge | Dodge chance (attack fully avoided) | +pp | 4.0 | 15 | L (hard cap 20) | R Ra L M | arid, shadow | P `reNegateDamage` roll |
| def_flat | Thick Hide: -X damage per hit (X = 1.5 x tier) | per hit | 12 per X | 1 roll | T | R Ra M | earth, flesh, crystal | P |
| def_hitcap! | No single hit takes more than 35% of max HP (S) | | 40 flat | | S | L | crystal, temporal | P clamp |
| def_iframes | Invulnerability after being hit | +0.1 s per step | 15 per 0.1 s | 0.3 s | L | Ra L | slime, temporal | P |
| def_stagger | Immune to stun and stagger (S) | | 12 flat | | S | Ra L M | earth, gravity | S `stunImmunity` |

### 3.3 Shields and blocking
| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|
| shd_barrier | Barrier: absorbs X% max HP; refills after 8 s without taking damage | % max HP | 1.5 | 30 | L | R Ra L | crystal, light, cosmic | N (`damageAbsorption` resource) |
| shd_onkill | Shield on kill: 10% max HP (max 50%) per kill, scaled | % per kill | 2.5 | 15 | L | R Ra L | crystal, shadow | H (SPEC kill_shield) |
| shd_onhit | Shield on hit: % max HP (max 20%, once per s) | % per hit | 8 | 3 | L | R Ra | crystal, electric | H (SPEC hit_shield) |
| shd_block | Shield item health and regen | +% | 0.25 | 100 | L | R U | earth, industrial | S `shieldHealth`, `shieldRegen` |
| shd_perfect | Perfect-block window and regen | +% | 0.3 | 100 | L | R U | crystal | S `perfectBlockLimitRegen` |
| shd_overheal | Healing past max HP becomes shield (max X% HP) | % max HP | 0.8 | 40 | L | Ra L | light, verdant | N |
| shd_thorns | Thorns: reflect % of contact/melee damage taken | +% | 0.4 | 100 | L | F R U Ra M | verdant, crystal, flesh | H (FU `thorns` exists) |

## 4. Sustain
| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|
| sus_regen | Health regen | % max HP / min | 3.0 | 25 | L | F R U Ra L M | verdant, aquatic, fungal | S `healthRegen` |
| sus_regen_ooc | Regen out of combat (5 s without damage) | % max HP / min | 1.0 | 60 | L | F R U M | verdant, light | N |
| sus_regen_still | Regen while standing still | % max HP / min | 1.2 | 50 | L | R U Ra | earth, fungal | N |
| sus_regen_lowhp | Regen x3 below 30% HP (S, needs some regen) | | 15 flat | | S | Ra | flesh | N |
| sus_healbonus | Healing received | +% | 0.4 | 100 | L | F R U Ra M | light, verdant | S `healingBonus` |
| sus_onkill | Heal on kill | % max HP | 4.0 | 10 | L | R U Ra M | flesh, shadow | H (SPEC kill_heal) |
| sus_onhit | Heal on hit (once per 0.5 s) | % max HP | 15 | 1 | L | Ra L | flesh | H |
| sus_secondwind! | Second Wind: a lethal hit leaves you at 1 HP and heals 30% (cooldown 300 s) | | 60 flat | | S | L | temporal, light, fire | P intercept |
| sus_cleanse | Every 20 s, remove one negative status | | 15 flat | | S | Ra L | light, verdant | N |
| sus_medkit | Stims and medkits heal more | +% | 0.15 | 100 | L | R U | industrial | S `healingBonus` (consumables) |
| sus_photosynth | Photosynthesis: regen % max HP/min in sunlight | % / min | 1.2 | 50 | L | U Ra L | verdant, light | N |
| sus_tidal | Tidal: regen % max HP/min while in water | % / min | 1.0 | 60 | L | U Ra L M | aquatic | N |

## 5. Energy
| ID | Buff | Unit | Cost | Food cap | Hard cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|---|
| en_max | Max energy | +% | 0.5 | 100 | | L | F R U Ra M | electric, cosmic | S `maxEnergy` + B `energyMax` |
| en_regen | Energy regen rate | +% | 0.5 | 100 | | L | F R U Ra M | electric, light | S `energyRegenPercentageRate` |
| en_delay | Energy regen delay | -% | 0.4 | 50 | 70 | L | R U Ra | electric | S `energyRegenBlockTime` |
| en_onhurt | Energy when hit (once per s) | +energy | 0.6 | 30 | | L | R U Ra M | flesh, electric | H (SPEC hurt_energy) |
| en_still | Energy per s standing still | +energy/s | 3.0 | 8 | | L | R U Ra | earth, crystal | H (SPEC still_energy) |
| en_calm | Energy per s not attacking | +energy/s | 3.0 | 8 | | L | R U Ra | aquatic, light | H (SPEC calm_energy) |
| en_onkill | Energy on kill | +energy | 0.5 | 40 | | L | R U Ra M | shadow, fire | H |
| en_overclock | +% damage while energy > 80% | +% | see sit_fullenergy | | | | | | |
| en_techcost | Tech energy cost | -% | 0.4 | 40 | 60 | L | R U Ra | cosmic, gravity | N (FU tech handler) |
| en_tech_<kind> | FU tech bonus: dash / jump / heal / defense / phase / bomb (6 rows) | +% | 0.25 | 100 | | L | R U | by theme | S `dashtechBonus` etc. |

## 6. Mobility
| ID | Buff | Unit | Cost | Food cap | Hard cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|---|
| mob_speed | Run speed | +% | 0.8 | 40 | 50 | L | F R U Ra M | arid, electric, verdant | N `speedModifier` effect |
| mob_jump | Jump height | +% | 0.5 | 60 | 80 | L | F R U Ra M | gravity, cosmic | S `jumpModifier` |
| mob_air | Air control | +% | 0.3 | 80 | | L | R U Ra M | cosmic, gravity | N `airForce` modifier |
| mob_lowgrav | Gravity | -% | 0.4 | 40 | 60 | L | R U Ra L | gravity, cosmic | N gravity multiplier (FU `lowgrav`) |
| mob_swim | Swim speed and control | +% | 0.2 | 100 | | L | F R U M | aquatic | N `liquidForce` modifier |
| mob_climb | Climb speed (ropes, ladders) | +% | 0.1 | 100 | | L | R U | verdant, industrial | N |
| mob_postkill | Run speed for 3 s after a kill | +% | 0.3 | 60 | | L | R U Ra | fire, shadow | H |
| mob_posthurt | Adrenaline: run speed for 3 s after being hit | +% | 0.3 | 60 | | L | R U Ra M | flesh, arid | H |
| mob_feather | Feather fall: hold jump to glide down slowly | | 10 flat | | | S | U Ra L | gravity, cosmic | N |
| mob_doublejump! | Double jump | | 35 flat | | | S | L | gravity, cosmic | N (multiJump modifier) |
| mob_wallcling! | Wall slide and wall jump | | 30 flat | | | S | L | earth, slime | N |
| mob_waterwalk | Walk on liquids (not lava) | | 15 flat | | | S | Ra L M | aquatic, ice | S/N (FU `waterwalk`) |
| mob_lavawalk! | Walk on lava (still takes lava damage) | | 20 flat | | | S | L | fire | N |
| mob_slowimm_<family> | Immune to one slow family: mud/jungle, snow/slush/ice-slip, slime/honey/web, tar, sand/quicksand (5 rows) | | 4 flat each | | | S | U Ra M | by theme | S FU `*slowImmunity` stats |
| mob_noslip | No sliding on ice and slime | | 4 flat | | | S | U | ice, slime | S `iceslipImmunity`, `slimefrictionImmunity` |

## 7. Environment and survival
Partial resistances only (rebalance R5): a hazard buff reduces the hazard's damage, rate or severity. It never removes
the need for EPPs or augments. Hard cap 75% from food.

| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|
| env_heat | Heat hazard severity | -% | 0.15 | 60 | L | F R U Ra M | fire, arid | N scale FU biome effects by `reFood_heat` |
| env_cold | Cold hazard severity | -% | 0.15 | 60 | L | F R U Ra M | ice | N |
| env_rad | Radiation hazard severity | -% | 0.15 | 60 | L | R U Ra M | radiation | N |
| env_toxic | Toxic air / poison gas / sulphur severity | -% | 0.15 | 60 | L | R U Ra M | poison | N |
| env_dark | Darkness and shadow hazard severity | -% | 0.15 | 60 | L | R U Ra M | shadow | N |
| env_pressure | Pressure and gravity hazard severity | -% | 0.15 | 60 | L | R U Ra M | gravity | N |
| env_storm | Electric storm and weather damage | -% | 0.1 | 80 | L | R U M | electric | N |
| env_madness | Insanity and madness build-up | -% | 0.15 | 60 | L | R U Ra M | eldritch | S `mentalProtection` |
| env_liquid_<l> | Damage from one hazard liquid: lava, acid, tar, pus/bio-ooze, elder fluid, dark water, irradium (7 rows) | -% | 0.1 | 75 | L | R U M | by theme | P by liquid source |
| env_breathmax | Breath capacity | +% | 0.15 | 200 | L | F R U M | aquatic | S `maxBreath` |
| env_breathregen | Breath regen | +% | 0.1 | 200 | L | R U M | aquatic | S `breathRegenerationRate` |
| env_breathdrain | Breath drain | -% | 0.2 | 60 | L | R U Ra M | aquatic, cosmic | S `breathDepletionRate` |
| env_weather | Unbothered by sandstorms, rain and gravity rain (S) | | 3 flat | | S | U M | arid, aquatic | S `sandstormImmunity`, `wetImmunity`, `gravrainImmunity` |
| env_hunger | Hunger drain (makes all buffs last longer) | -% | 0.6 | 35 | L (hard cap 50) | F R U Ra | starch, earth | S `foodDelta` |
| env_glow | Emits light (radius by tier) | | 6 flat | | T | F R U M | light, fungal, crystal | N light emitter |
| env_nightvision! | Night vision: you see better in dark areas | | 12 flat | | S | Ra L | shadow, fungal | E small client lighting floor |

## 8. Utility, economy and progression
| ID | Buff | Unit | Cost | Food cap | Mode | Pools | Themes | Impl |
|---|---|---|---|---|---|---|---|---|
| uti_pickup | Pickup range | +% | 0.05 | 150 | L | R U | industrial | S FU `fu_pickuprange` |
| uti_mining | Mining speed | +% | 0.15 | 100 | L | R U Ra M | earth, crystal | N (MM/beam tool power via stat) |
| uti_oreluck | Chance of extra ore from mined ore tiles | +% | 0.3 | 50 | L | R U Ra | earth, crystal, industrial | E tile drop hook |
| uti_pixels | Pixels from kills and containers | +% | 0.15 | 75 | L | R U Ra | industrial | N |
| uti_loot | Monster drop chance | +% | 0.3 | 50 | L | R U Ra L | eldritch, shadow | E drop-pool roll |
| uti_meat | Meat and hunting drop chance (synergy) | +% | 0.15 | 100 | L | R U M | flesh, verdant | E |
| uti_greenthumb | Harvests give extra produce (chance) | +% | 0.2 | 75 | L | F R U Ra | verdant, fungal | E harvest hook (with the tagging work) |
| uti_fishing | Faster bites, rarer catches | +% | 0.1 | 100 | L | R U M | aquatic | N fishing script |
| uti_capture | Pet capture chance | +% | 0.1 | 100 | L | R U | verdant, slime | N FU capture pods |
| uti_charisma | Better merchant prices | +% | 0.15 | 30 | L | F R U | light, industrial | S `fuCharisma` |
| uti_research | FU research points gained | +% | 0.2 | 50 | L | R U Ra | temporal, cosmic | N |
| uti_pets | Pet and crew damage and defense | +% | 0.2 | 100 | L | R U Ra | verdant, slime | N |
| uti_mech | Mech damage and defense | +% | 0.2 | 100 | L | R U Ra | industrial, electric | N |
| uti_stealth | Monster aggro range | -% | 0.3 | 50 | L | R Ra M | shadow | N (FU NPC/monster sight) |
| uti_sense! | Prospector: shows nearby ores every 10 s (radius by tier) | | 15 flat | | T | Ra L | earth, crystal | N (FU ore detector) |
| uti_appetite | Big Appetite: max food (gauge lasts longer, same shares) | +% | 0.5 | 40 | L | R U Ra L | starch, flesh | S `maxFood` |

## 9. Trade-offs (negatives)
Negative versions of normal stats, refunding |cost| x 0.75. Only R pools.
Every positive L-mode stat in sections 1-7 has a negative mirror, except dodge, crit, the hard-capped
movement stats, and everything in section 8. These are the preferred mirrors per flavour (section 10):

| Flavour | Typical trade-off |
|---|---|
| spicy | -ice resistance, -cold hazard resistance |
| frozen / icy | -fire resistance, -run speed |
| boozy | -accuracy (Tipsy: +x% aim spread, N), -defense |
| heavy (big meat/starch meals) | -run speed, -jump |
| sweet / sugary | +hunger drain (sugar crash) |
| caffeinated | -max HP or +energy regen delay (jitters) |
| gross / rotten | -healing received, +poison/DoT taken |
| toxic | -max HP, -healing received (the positive side is poison damage and resistance) |
| eldritch | +madness build-up |
| mineral / robotic | -swim speed, -jump (heavy) |
| glass cannon (any, rare) | -defense with extra damage |

## 10. On-eat effects (instant; outside the queue)
Applied once when the food is eaten. Not budgeted: they come from the recipe's original FU effect, kept or
translated. They are shown in their own tooltip line ("When eaten").

| ID | Effect | From FU effects |
|---|---|---|
| eat_heal | Instant heal: X% max HP | honeyheal1-5, heal_tier0-5, heal_1, medkitheal, bottledwaterheal, healingwater |
| eat_energy | Refill X% energy | energy_100, percentenergyboost |
| eat_cleanse | Remove burning, chill, poison, slows | healingwater, warm soups |
| eat_warm / eat_cool | 60 s of full heat or cold hazard relief (a short stop-gap, not a buff) | warm soups, frozen desserts |
| eat_madness | Grants FU madness research points | madnessgain, madnessgain2, madnessgain3 |
| eat_drunk | Drunk visuals for a duration that scales with booze strength | booze, booze2, booze3 |
| eat_rush | 30 s burst: +20% run and attack speed | coffee, strongcoffee1-4 |
| eat_glow | 2 min glow | glow, ghostlyglow |
| eat_novelty | Harmless joke effects (nude, colour shift...) for gross or joke foods | nude, iceblock |

---------------------------------------------------------------------------------------------------------

## 11. Themes

### 11.1 Planet themes (latent rolls: x8 weight; recipe random: x2)
21 themes: verdant, aquatic, arid, fire, ice, electric, poison, radiation, shadow, light, cosmic, gravity, earth,
crystal, fungal, flesh, slime, tar, eldritch, industrial, temporal. A planet type has 1-3 themes; the first is
primary (weight x1.5 over the others).

| Planet type | Themes | Planet type | Themes |
|---|---|---|---|
| forest | verdant | jungle, thickjungle | verdant, poison |
| garden | verdant, light | eden | verdant, light |
| arboreal, arboreal2 | verdant, earth | arborealdark | verdant, shadow |
| savannah | arid, verdant | desert | arid, fire |
| desertwastes | arid, radiation | desertwastesdark | arid, shadow, radiation |
| tidewater | aquatic, verdant | ocean | aquatic |
| strangesea | aquatic, eldritch | nitrogensea | aquatic, ice |
| aethersea | cosmic, aquatic, light | sulphuricocean | poison, aquatic |
| snow | ice | snowdark | ice, shadow |
| tundra | ice, earth | tundradark | ice, earth, shadow |
| icewaste | ice | icewastedark | ice, shadow |
| arcticdark | ice, shadow | icemoon | ice, cosmic |
| frozenvolcanic | ice, fire, earth | volcanic | fire, earth |
| magma | fire, earth | magmadark | fire, shadow |
| infernus | fire, eldritch | infernusdark | fire, eldritch, shadow |
| moon_volcanic | fire, cosmic | scorchedcity | fire, industrial |
| toxic | poison | bog | poison, slime, aquatic |
| sulphuric | poison, earth | sulphuricdark | poison, shadow |
| irradiated | radiation | urbanwasteland, urbanwasteland2 | industrial, radiation |
| metallicmoon | industrial, electric, earth | chromatic | crystal, light, electric |
| crystalmoon | crystal, cosmic | mountainous | earth |
| superdense | gravity, earth | astral | cosmic, gravity, light |
| tabularasa | cosmic, light | midnight | shadow, cosmic |
| shadow | shadow | moon_shadow | shadow, cosmic |
| lightless | shadow, eldritch | penumbra | shadow, eldritch |
| fungus | fungal | slimeworld | slime |
| tarball | tar, fire | bloodstone | flesh, earth |
| bloodstonesea | flesh, aquatic | atropus | flesh, verdant |
| atropusdark | flesh, shadow | alien | eldritch, flesh |
| shoggothbiome | eldritch, flesh, slime | protoworld | temporal, poison |
| protoworlddark | temporal, shadow | ffunknown | temporal, eldritch |

### 11.2 Theme -> element, favoured buffs and opposite (trade-off source)
| Theme | Element | Favoured buffs | Opposite |
|---|---|---|---|
| verdant | poison | regen, healing received, thorns, green thumb, root proc, photosynthesis | fire |
| aquatic | ice | breath, swim, water walking, tidal regen, fishing, liquid buffs | fire, electric |
| arid | fire | run speed, dodge, heat resistance, daylight damage | aquatic |
| fire | fire | fire damage and resistance, burn proc, momentum, low-HP damage | ice |
| ice | ice | ice damage and resistance, chill/freeze procs, damage vs debuffed | fire |
| electric | electric | energy stats, attack speed, shock/chain procs, full-energy damage | aquatic |
| poison | poison | poison damage and resistance, poison proc, DoT reduction, corrode | light |
| radiation | radioactive | radioactive damage and resistance, irradiate proc, radiation hazard | verdant |
| shadow | shadow | crit, execute damage, night damage, dodge, stealth, first-hit damage | light |
| light | (none: cosmic/physical) | full-HP buffs, barrier, healing received, cleanse, daylight damage | shadow |
| cosmic | cosmic | energy, jump/air, range, starfall proc, tech cost | earth |
| gravity | physical | knockback, low gravity, feather fall, stagger immunity, pressure | aquatic |
| earth | physical | defense, knockback resistance, mining, ore luck, thick hide, standing-still defense | cosmic |
| crystal | cosmic | barrier, shields, hit cap, prospector, mining, fresh-target damage | flesh |
| fungal | poison | regen, DoT reduction, glow, night vision, poison proc | radiation |
| flesh | physical | max HP, leech, heal on kill, bleed proc, low-HP damage | crystal |
| slime | poison | fall reduction, sticky proc, liquid defense, i-frames | fire |
| tar | fire | sticky/corrode procs, liquid resistance, contact defense | fire (self) |
| eldritch | shadow | fear/mark procs, boss damage, madness resistance, loot luck | light |
| industrial | electric | NPC damage, mech, pixels, pickup range, projectile stats | verdant |
| temporal | cosmic | attack/charge speed, i-frames, Second Wind, research | earth |

### 11.3 Recipe flavours (fixed buffs) and the FU effect translation
A recipe's flavour comes from its ingredient types plus the old FU effect list. The fixed buffs (1-3 of them) come
from the flavour pool; the old effect, when it maps to a stat, is always one of them.

| Flavour (detected by) | Fixed buff pool |
|---|---|
| hearty (meat, fish, starch-heavy mains) | core_health, core_defense, def_knockback, sus_regen |
| savory (meat + vegetable) | core_damage, core_health, off_primary |
| fresh (fruit/vegetable, salads, juices) | sus_regen, sus_healbonus, en_regen, mob_speed |
| baked (bread, pies, cakes) | core_health, env_hunger, def_contact |
| spicy (chili, spice, burning effects) | off_el_fire, def_res_fire, proc_burn, env_cold |
| frozen (ice cream, snowball, chilled) | def_res_ice, env_heat, off_el_ice, proc_chill |
| sweet (sugar, candy, desserts, jam) | en_max, en_regen, mob_speed, mob_jump |
| caffeinated (coffee, cocoa) | off_atkspeed, off_chargespeed, en_delay, mob_speed |
| boozy (all brewing-station drinks) | core_damage, off_knockback, def_res_all (liquid courage), sit_lowhp_self |
| dairy (milk, cheese, butter) | core_defense, def_knockback, def_res_physical |
| honeyed (honey, comb) | sus_regen, sus_healbonus, shd_barrier |
| seafood (fish, kelp, reef/coral crops) | env_breathmax, mob_swim, sus_tidal, def_res_ice |
| fungal (shroom) | def_dot, def_res_poison, env_glow, sus_regen_still |
| toxic (toxictop, poison effects) | off_el_poison, def_res_poison, proc_poison |
| gross (rot, pus, offal, bugs; madness effects) | env_madness, def_dot, def_res_poison, uti_loot |
| mineral / robotic (ores, bars, robot_food) | core_defense, def_res_electric, def_res_physical, en_max |
| exotic (aether, precursor, phase matter, elder fluid) | off_el_cosmic / shadow, uti_research, def_res_cosmic |

| Old FU effect | New fixed buff |
|---|---|
| maxhealthscalingboostfood, maxhealthboost* | core_health |
| maxenergyscalingboostfood, maxenergyboost*, percentenergyboost | en_max |
| ragefood, rage | core_damage |
| defense2/3/6, defenseboost* | core_defense |
| runboostfood, runboost15/25 | mob_speed |
| jumpboostfood | mob_jump |
| lowgrav | mob_lowgrav |
| regeneration1, regenerationmiraclegrass | sus_regen |
| thorns | shd_thorns |
| critchance2 | off_critchance |
| glow, ghostlyglow, glowpurple2 | env_glow |
| fu_pickuprange2 | uti_pickup |
| energyregenfu05 | en_regen |
| fu*resistance*, furesistall | def_res_<element> / def_res_all |
| lavaimmunity, fireStatusImmunity, heatimmunity | env_heat + def_res_fire (partial) |
| coldimmunity, liquidnitrogenimmunity | env_cold + def_res_ice |
| radiationimmunity, radiationburnimmunity, ffextremeradiationimmunity | env_rad + def_res_radioactive |
| shadowimmunity, darknessimmunity, shadowblock | env_dark + def_res_shadow |
| insanityimmunity, pusimmunity | env_madness, env_liquid_pus |
| nofalldamage | def_fall (cap 100 still gives no fall damage at full share: allowed, it's not a gate) |
| breathprotectionvehicle | env_breathdrain (partial) |
| iceblock1/2, physicalblock, cosmicblock2 | def_res_ice / physical / cosmic |
| electrified, nova, burning (as an *effect* on the food) | spicy/electric flavour + the matching proc |
| weakpoison, slow, negativehealth*, melting | trade-off slot (section 9) |
| honeyheal*, heal_*, medkitheal, energy_100, madnessgain*, booze*, strongcoffee* | on-eat (section 10) |
| plant_food, meat_cooked, fruit_dessert, *_meal (diet tags) | unchanged: FU diet bonus/penalty system (kept as is) |

## 12. Latent rules

### 12.1 Plant varieties
| Variety rarity | Share of varieties | Latent budget | Buffs | Pool | Fruiting |
|---|---|---|---|---|---|
| common | ~75% | 0 | none | | normal |
| uncommon | ~18% | 10 pt | 1 stat | U | x1.25 slower |
| rare | ~6% | 15 pt | 1-2 stats, may include a proc | Ra | x1.6 slower |
| legendary | ~1% | 20 pt | 1-2 stats, or one `!` signature (about 35% of legendaries) | L | x2.2 slower |

- Picks are weighted heavily (x8) towards the planet's themes. The plant's own type nudges the pick (x2):
  starch towards health and hunger, fruit towards regen and energy, vegetable towards defense and resistances,
  legume towards defense and knockback, spice towards element damage, sweetener towards energy and speed,
  brewing towards attack speed and energy, fungus towards DoT and glow.
- A variety's latents are fixed forever (seeded by planet + plant type + variety index) and travel with its
  seeds when farmed elsewhere.
- Not tier-scaled, so a T1 legendary plant stays valuable. T-mode effects (glow radius, prospector) use the food's tier.
- Each stat a variety carries is one of the food's 5 latent contributions.
- Display: "Latent (Rare): +12% Fire Damage" in the plant, seed and finished food tooltips.

### 12.2 Meat and fish
Every meat/fish drop gets latents fixed by **(monster type, world)**, using the M pool. Budget 5-10 pt (1 stat);
bosses and elite variants 15 pt (1-2 stats). They count towards the 5-contribution cap like plant latents. The pick is weighted by:
- **creature traits** (x4):
  - its attack element → that element's damage or proc;
  - flying → jump, air, low gravity;
  - aquatic → breath, swim, tidal;
  - burrowing or armoured → defense, knockback resistance;
  - large or high HP → max health;
  - fast → run speed;
  - venomous → poison;
  - boss/elite → the higher budget;
- **planet themes** (x4).

Fish use their catch biome/liquid as the creature traits.

## 13. Roll rules (recipe generation)
Owner rules (2026-12-07): power per tier should be consistent, so most of a recipe is usually the three core stats,
but how much is random. Tunables: `cookgen.config` `coreBlock`.
1. Tier t = planet tier (capped at 7) → budget B(t).
2. **Core share s** (random per roll, from the roll seed): an asymmetric Laplace density with mode 0.80,
   f(s) ∝ exp(-6 (0.8 - s)) below the mode and exp(-20 (s - 0.8)) above it, truncated to [0, 1]. Quantiles:
   1% 0.16, 5% 0.36, 25% 0.62, median 0.73, 75% 0.80, 95% 0.87, 99% 0.94; mean 0.69; P(s < 0.3) ≈ 3%,
   P(s < 0.1) ≈ 0.5%.
3. **Core block** (s x B), on every recipe, marked fixed: split over core_damage, core_defense and core_health by
   symmetric Dirichlet(8, 8, 8) weights (the even split is the most likely; each share has mean 1/3, sd ≈ 0.09).
   An old FU effect that translates to a core stat (maxhealthscalingboostfood → core_health, ragefood →
   core_damage, defense* → core_defense) does not add a buff: it multiplies that stat's weight by 1.10 and the
   others by 0.95 before normalising.
4. **The rest** ((1 - s) x B): half to **flavour fixed buffs** (1 buff at T1-3, 2 at T4-7, from the flavour pool of
   11.3 without the core ids; the translated non-core FU stat first), half to **random buffs** (1 slot at T1-4, 2 at
   T5-7, R pool without the core ids, x2 towards the planet's themes, x1.5 towards the recipe's flavour). A slot
   worth less than 4 pt is skipped (its points go to the core). Each random slot has a 15% trade-off chance;
   trade-offs never target a core stat and their refund goes to the slot's (non-core) buff.
5. No duplicate IDs on one food. A random roll that hits a flavour fixed ID merges into it, raising it up to the cap.
6. Integer and step stats (pierce, bounce, double jump, signatures) only appear when the slot budget covers their
   flat cost; otherwise reroll.
7. Spill-over: points a food cap leaves unused flow to the next slot; whatever is left after the last slot goes to
   the core block in proportion to its split (then other linear buffs), under the caps. No extra buffs are bought.
8. All values round to clean numbers (%: whole numbers; small values: 1 decimal place).
9. Latents (section 12): each latent stat of a plant variety or creature has a 55% chance to be one of the three core
   stats (even odds), otherwise the theme-weighted pick of section 12. Legendary signatures are unchanged.

Total distinct effects: 3 core + 18 weapon + 16 elemental + 25 situational + 18 procs + 9 resistances + 19
conditional defense + 7 shield + 12 sustain + 14 energy + 15 mobility (+5 slow families) + 23 environment
(incl. 7 liquids) + 16 utility, plus trade-off mirrors and 9 on-eat effects: **about 200 rollable buffs**.
Legendary signatures (`!`): off_pierce, def_hitcap, sus_secondwind, mob_doublejump, mob_wallcling, mob_lavawalk,
env_nightvision, uti_sense.
