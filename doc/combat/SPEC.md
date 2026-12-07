# Combat & movement overhaul: owner's spec (verbatim)

First, remove all shields. Second, make all one handed weapons two handed. Third, remove all bow weapons.

Now, first of all, the movement should be made substantially cleaner, with smooth controls like those from Hollow Knight or Celeste. The combat should also be cleaned up and made smoother/more responsive.

For the actual changes:

The player no longer regenerates energy naturally. Furthermore, each weapon now holds their own energy gauge.

For all melee weapons (shields, swords, etc), create a basic attack - charged attack system - ability. The charged attack is taken from offense-based secondary abilities. The player can either click to do a basic attack, or hold the mouse button down to begin charging. While charging, the player cannot move, and being hit interrupts the charge. A charging indicator bar is shown beneath the player. The charged attack will not be unleashed unless the player is done charging and releases the mouse hold. However, charging/using the charged attack no longer costs energy. After releasing, the charged attack sequence will play; for attacks which are held (like the spin slash) the entire sequence will be played forcefully. To make up for the charging time, the damage is buffed by 20%.

Melee weapons now gain energy upon hitting an enemy. An energy-based secondaries (activated with right click) are now auxiliary attacks with interesting mechanics to play around with rather than substitute attacks (since the energy does not recharge naturally, they cannot be fired at will). They are also fully made from scratch, and should be properly animated (reuse existing animations as necessary). Here are some examples:

1. Sword Energy: Slashes with the sword and shoots out a slash projectile that penetrates walls and has a very long range. Meant to compliment the sword with ranged attacks.
2. Spin Jump: Does a spinning slash and jumps. Works midair, serves as a mobility option.
3. Counter: Consumes 50% of energy on use and rapidly consumes energy while held. Cannot move while held, but resists all damage. If an enemy attack occurs within the first few frames of counter, immediately performs a powerful hit with significant knockback, and restores 30% energy.
4. Lightning Field: Slashes at the sky and clouds form overhead. Every time an enemy is hit for the next 7 seconds lightning also strikes at them and hits them again. Also, attack speed and movement speed are increased by 25% for the duration.

Of course, secondaries should be thematically suited and unique for a given weapon.

Mage weapons will be modified similarly. Currently, magic weapons (staffs) serve as an extremely boring long distance weapon where stalling is encouraged: the optimal gameplay is to stand very far from an enemy, charge while moving away, and then use the projectile fired to chase the enemy down at a distance. The goal of modification is to make magic weapons become mid-range weapons that require active engagement. There will no longer be a large focus on spells that follow the mouse, nor will there be infinite range.

Unlike melee weapons, the new mage weapons will not have an uncharged attack. The charged attack works in the same way as the melee weapons, where they must charge uninterrupted before attacking. The nature of the charged attacks are different from previous; instead of long range projectiles they will be aggressive mid range attacks. Some examples:

1. Icicle Wave: A wave of icicles expands into the fired direction. Does not pierce walls.
2. Flare Bomb: A fireball is fired in the direction that starts off fast but slows down. Upon either stopping or hitting an enemy it explodes.
3. Hurricane: Fires a spinning ball of wind in the direction that moves slowly and then fades away. Does tick damage to all hit enemies.
4. Tendril Shot: Fires several fast moving projectiles in a shotgun spread. They do not pierce and have a long trail resembling a tentacle.

The mage weapon secondary is similar to the melee weapon secondary, with mana gained from hitting enemies. Here are some examples:

1. Tentacle Unleash: Swings the staff; a giant tentacle appears from the ground and stabs upwards at the target area. In addition to dealing damage from the first hit, also lasts 3 seconds and inflicts DOT/knockback.
2. Ice Field: Swings the staff; a field of ice (circle) emits outwards from the player before settling at a given radius. All enemies within the field are slowed by 50% and take 35% more damage from ice attacks.

Note that charging while in midair will lead to the player freezing in midair instead of falling, allowing them to charge after jumping and hit midair attacks. This can be done at most once during a fall, otherwise during the second charge they will fall normally.

Guns work similarly to bows, however, instead of dropping an arrow, hitting an enemy with a gun drops particles that can be picked up (they magnetize to the player within a small range) to restore ammo. Hitting an obstacle or wall will not drop anything.

Note that for consistency purposes, all weapons of every type have their energy gains balanced by adjusting for attack speed, so that all weapons roughly gain the same amount of energy (~5 energy/sec) while in combat. For balancing purposes, the energy limit and consumption are modified instead of the energy gain.

All weapons can have up to four traits. A trait is some modifier that changes the weapon's behavior or stats. Traits come in four rarities: common, uncommon, rare, and legendary. A weapon may only have one legendary trait. Traits do not stack. Traits are only avaliable for their given weapon types.

A trait can be added or removed from a weapon by using:

Random Trait Card - Adds or replaces a trait with a random trait on the weapon.

[Trait Name] Card - Adds or replaces a trait with the given trait on the weapon. This trait is bound.

Trait Extractor - Removes a bound trait, returning the card. Cannot remove random traits or inherent weapon traits.

Note that secondary always refers to the ability that consumes energy (right click), while primary refers to all left click attacks, including charged attacks.

**Traits for all weapons include:**

**Common**

- Primary Damage +30%
- Secondary (Energy Ability) Damage +50%
- Knockback +100%
- Energy Gain +30%
- Energy Limit +50%
- Weapon / Projectile Size +75%
- Attack / Charging Speed +40%
- Damage Against Creatures +40%
- Damage Against Hostile NPC/Bandit +40%
- [Per element] Anti-Element Effectiveness +50%
- Damage at full HP +40%
- Damage when below 15% HP + 50%

**Uncommon**

- Leech Life +1%
- Enemies at max hp are hit for +100% damage
- Upon defeating an enemy, heal 20% of HP
- Upon defeating an enemy, generate a shield equal to 10% of max HP (max 50% of max HP)
- Upon hitting an enemy, generate a shield equal to 2% of max HP (max 20% of max HP, activates at most once per sec)
- Gain 20 energy upon taking damage (activates at most once per sec)
- Gain 5 energy every second stood still
- Gain 5 energy every second not attacking
- Primary attacks may consume 50% of the energy they would gain from hitting an enemy. If energy is consumed this way, damage increases by 50%.
- All attacks inflict DOT equal to 30% of attack damage over 5 seconds. Stacks.
- Attacks chain and hit nearby targets for 50% of attack damage.
- Attacking, and all projectiles, emit light
- Hit enemies are marked and emit light for 5 seconds
- Hit enemies take 3% more damage (stacks up to 10 times, stacks all disappear after 5 seconds of not being hit)
- The secondary ability costs 50% less energy, but does 35% less damage and all its effects are reduced by 35% as well.

**Rare**

- Upon being hit for the first time, enemies receive fear and will run away for 2 seconds
- Hit enemies are slowed by 20% (max 1 stack per sec, stacks up to 3 times, stacks all disappear after 2 seconds of not being hit), ineffective on bosses
- Hit enemies freeze for 0.5 sec (max once per 2 sec), ineffective on bosses

**Traits for non-melee weapons:**

**Common**

- Penetration +1
- Fired Projectile Speed +100%
- Fired Projectile Speed -50%
- Projectiles bounce on walls up to three times, penetration +1
- Projectile lifetime +50%

**Uncommon**

- Projectiles turn towards the mouse
- Projectiles turn towards the nearest enemy
- When an enemy is hit, the hit radius is expanded and hits nearby enemies for 100% of damage (like an explosion, but for every hit point)
- Deal up to 50% more damage against close enemies (-5% per block of distance)
- Deal up to 40% more damage against faraway enemies (+2% per block of distance, starting at 20 blocks)

**Rare**

- The projectile fires again from the same position and direction (even if the player moved) after 0.2 seconds, but the damage of all projectiles are reduced by 40%.
- Fires three times in a shotgun arc, but damage of each projectile is reduced by half
- Penetration +1, upon hitting an enemy the projectile redirects and points towards the closest next enemy
- The weapon flies and moves up to 7 blocks towards the mouse, firing at that position instead of the player. The firing direction is still determined by the angle between the player and the mouse, and the weapon always stops right before the mouse instead of moving on top of it (so the firing point is always before the mouse point). The weapon cannot fly through walls.
- The weapon ignores the mouse and automatically aims, and primary damage +30%.

**Traits for melee and mage weapons:**

**Rare**

- Primary damage +30%; the charged attack can be unleashed without fully charging but will deal damage proportional to the charging time
- Primary damage +30%; the charged attack gains damage if it is held for longer than required proportional to the extra charging time
- Damage taken while charging -50%
- Cannot be interrupted by damage while charging
- The charge is stored even if it is interrupted or cancelled

**Melee weapon traits:**

**Legendary**

- Up to 5 swords respawn over time that spin around the player. If the player performs an attack but doesn't hit anything while there is a enemy near the cursor, one of the swords (if any) will fly out until it reaches that point and then performs a circular swing, dealing 50% of the swords damage. This functions as a ranged projectile for enemies too far for the sword to hit. The flying swords will not go through walls.

**Gun weapon traits**:

**Legendary**

- The player no longer holds the weapon. Instead, 5 copies of the weapon spin in a circle above the player like a halo. They individually deal 25% damage. They accumulate energy together, the energy limit is increased by 5x, but the ability is fired by only one (randomly chosen) weapon at a time (to prevent odd stacking).

**Staff weapon traits:**

**Legendary**

- The staff is no longer controlled by the player. Instead, it automatically flies towards enemies, and once within range, charges by itself and fires at them. The player still triggers the secondary manually.

## Orchestrator's interpretation notes

- "Guns work similarly to bows": the bow section is not in the spec (bows are removed).
  Interpreted as: guns spend ammo (a per-weapon gauge that does not regenerate); enemy
  hits drop ammo pickups that magnetize to the player. Guns also have the energy gauge +
  energy secondary like every other weapon.
- "mana" for staves == the weapon's energy gauge.
- Existing weapons are not converted yet ("limbo").
