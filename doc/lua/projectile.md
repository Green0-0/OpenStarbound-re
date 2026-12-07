The projectile table contains bindings specific to projectiles which are available in addition to their common tables.

---

#### `Json` projectile.getParameter(`String` parameter, `Json` default)

Returns the value for the specified config parameter. If there is no value set, returns the default.

---

#### `void` projectile.die()

Destroys the projectile.

---

#### `EntityId` projectile.sourceEntity()

Returns the entity id of the projectile's source entity, or `nil` if no source entity is set.

---

#### `float` projectile.powerMultiplier()

Returns the projectile's power multiplier.

---

#### `float` projectile.power()

Returns the projectile's power (damage).

---

#### `void` projectile.setPower(`float` power)

Sets the projectile's power (damage).

---

#### `float` projectile.timeToLive()

Returns the projectile's current remaining time to live.

---

#### `void` projectile.setTimeToLive(`float` timeToLive)

Sets the projectile's current remaining time to live. Altering the time to live may cause visual disparity between the projectile's master and slave entities.

---

#### `bool` projectile.collision()

Returns `true` if the projectile has collided and `false` otherwise.

---

#### `void` projectile.processAction(`Json` action)

Immediately performs the specified action. Action should be specified in a format identical to a single entry in e.g. actionOnReap in the projectile's configuration. This function will not properly perform rendering actions as they will not be networked.

---

#### 'void' projectile.setReferenceVelocity(Maybe<`Vec2F`> velocity)

Sets the projectile's reference velocity (a base velocity to which movement is relative)


---

#### `int` projectile.pierceCount()

Returns how many more (non passive) entities the projectile can pass through before the next hit stops it. `-1` means infinite. For projectiles without a `pierceCount` (legacy rules) this is `-1` when `piercing` is `true` and `0` otherwise. See `doc/combat/engine.md`.

---

#### `void` projectile.setPierceCount(`int` pierceCount)

Sets the number of remaining pierces (negative = infinite) and switches the projectile to counted piercing if it was using the legacy `piercing` flag.

---

#### `float` projectile.scale()

Returns the projectile's size multiplier (config / parameter `scale`, default `1`).

---

#### `void` projectile.setScale(`float` scale)

Sets the projectile's size multiplier (minimum 0.01). Scales the sprite, damage poly, physics collision poly, light, bound box, status effect area and the offsets of `projectile` / `particle` actions. Networked to slaves.

---

#### `Json` projectile.sourceData()

Returns the projectile's `damageSourceData` (the `sourceData` of the damage sources it produces), or `nil`.

---

#### `void` projectile.setSourceData(`Json` sourceData)

Replaces the projectile's `damageSourceData`. Networked to slaves.

---

#### `unsigned` projectile.hitCount()

Returns how many times this projectile has hit an entity so far (every call of the `hit` script callback counts, including hits on passive entities).

---

#### `int` projectile.bounces()

Returns the remaining number of tile bounces (negative = infinite).

---

#### `void` projectile.setBounces(`int` bounces)

Sets the remaining number of tile bounces (negative = infinite). The projectile's movement settings need a `bounceFactor` for it to actually bounce.

---

### Script callbacks

Besides `init()`, `update(dt)`, `uninit()`, `destroy()` and `shouldDestroy()`, the engine calls (master only):

* `hit(EntityId entityId, DamageRequest damageRequest)`: the projectile hit an entity. `damageRequest` is the request sent to the target (`damage`, `damageType`, `hitType`, `knockbackMomentum`, `sourceEntityId`, `damageSourceKind`, `statusEffects`, `sourceData`, `sourcePosition`). Called after the pierce count was updated, so `projectile.pierceCount()` is the number of pierces left after this hit.
* `bounce()`: the projectile collided with a tile and had bounces left.
