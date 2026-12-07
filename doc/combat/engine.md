# Combat engine additions (C++)

Reference for the engine side of `doc/combat/DESIGN.md` sections 2.1 (damage metadata),
2.2 (global status hooks) and 2.3 (projectiles). Everything here is inert unless a
config or script uses it: content that does not set the new keys behaves as before.

Stream / protocol version is **22**. Every new serialized field is only written to and
read from peers with `streamCompatibilityVersion >= 22`; older peers simply do not see it.

Source: `source/game/StarDamage.*`, `StarDamageManager.cpp`, `StarProjectile.*`,
`StarProjectileDatabase.*`, `StarStatusController.cpp`,
`scripting/StarLuaGameConverters.cpp`.

## 1. Damage metadata

### 1.1 DamageSource: `sourceData`

| key | type | default | meaning |
|-----|------|---------|---------|
| `sourceData` | Json (any) | `null` | opaque metadata, never interpreted by the engine |

Accepted wherever a damage source is given as JSON / a Lua table:
`activeItem.setDamageSources`, `activeItem.setItemDamageSources`,
`monster.setDamageSources`, `npc.setDamageSources`, `object.setDamageSources`, vehicle
damage sources, animator part damage areas go through the same `DamageSource(Json)`
constructor. It is part of `DamageSource::toJson`, of equality (changing only `sourceData`
re-sends the entity's damage sources) and of the networked form (monster / active item /
object damage source net state).

```lua
activeItem.setDamageSources({{
  poly = poly, damage = 12, damageSourceKind = "broadsword", knockback = 20,
  sourceEntityId = activeItem.ownerEntityId(), team = activeItem.ownerTeam(),
  sourceData = { re = true, weapon = uid, attack = 17, kind = "basic" }
}})
```

### 1.2 DamageRequest: `sourceData`, `sourcePosition`

When the DamageManager turns a damage source hit into a request it fills:

| key | type | meaning |
|-----|------|---------|
| `sourceData` | Json | copy of the hitting damage source's `sourceData`; key absent in Lua when null |
| `sourcePosition` | Vec2F | world position of the **causing entity** (the entity that owns the damage source: the projectile for projectile hits, the player/monster for melee damage areas) at the moment the hit was computed |

Both are visible in:
- `applyDamageRequest(damageRequest)` of the target's status primary scripts (and of
  objects / vehicles),
- the second argument of a projectile's `hit(entityId, damageRequest)`,
- `status.inflictedHitsSince()` on the causing entity.

Requests built by scripts (`status.applySelfDamageRequest`, `world.callScriptedEntity`
paths, the test host) may set both keys themselves; when absent `sourceData` is null and
`sourcePosition` is `{0, 0}`. Both travel in the HitRequest / DamageRequest packets.

### 1.3 DamageNotification: `sourceData` and free-form extra keys

`applyDamageRequest` returns a list of notification tables. The eight vanilla keys are
still required (`sourceEntityId`, `targetEntityId`, `position`, `damageDealt`,
`healthLost`, `hitType`, `damageSourceKind`, `targetMaterialKind`; a table missing one of
them makes the engine drop the whole list, as before). In addition:

- `sourceData` (Json) is kept in its own field.
- **Every other key with a string name whose value converts to JSON is kept too** and
  comes back as a top level key of the notification. Values that cannot be converted
  (functions, userdata) are skipped silently. A key can never shadow one of the built in
  fields.

So the schema of DESIGN.md 3.3 is written exactly as it reads, at the top level:

```lua
-- target side, inside a wrapped applyDamageRequest
for _, n in ipairs(notifications) do
  n.sourceData = damageRequest.sourceData
  n.killed = not status.resourcePositive("health")
  n.targetHealthBefore = healthBefore
  n.targetMaxHealth = status.resourceMax("health")
  n.targetType = "creature"
  n.boss = false
  n.negated = false
end

-- source side
local notifications
notifications, self.step = status.inflictedDamageSince(self.step)
for _, n in ipairs(notifications) do
  if n.sourceData and n.sourceData.weapon == myUid then
    if n.killed then ... end
  end
end
```

Where notifications go:
- The engine delivers a notification to the entity named by the request's
  `sourceEntityId` (for projectiles: the owner, not the projectile), which is what
  `status.inflictedDamageSince()` reads there. The target sees its own in
  `status.damageTakenSince()`.
- `sourceData` and the extra keys are part of `DamageNotification::toJson` (used by both
  `...Since` functions and by `world`/pane code that receives notifications) and of the
  DamageNotification packet, so they reach an attacker on another machine.
- A notification with `damageDealt = 0` is delivered like any other (use it for negated
  hits). Clients also receive every notification for damage number display; a script
  that does not want a "0" number for negated hits should pick a `hitType` /
  `damageSourceKind` accordingly.
- Notifications are broadcast to nearby clients: keep `sourceData` small (ids, numbers,
  short strings), it is sent once per hit per client in range.

## 2. Global status primary hooks

Asset: **`/re/statushooks.config`** (optional)

```json
{ "primaryScriptSources" : [ "/scripts/re/damagepipeline.lua" ] }
```

- Every `StatusController` (players, monsters, NPCs: anything that has one) appends the
  listed scripts to its own `primaryScriptSources`, **after** the entity's own scripts,
  in the same Lua context. A hook script therefore sees the globals the entity's primary
  script defined and can wrap them at load time:

  ```lua
  local base = applyDamageRequest
  function applyDamageRequest(damageRequest)
    local notifications = base and base(damageRequest) or {}
    return notifications
  end
  ```
  `init`, `update(dt)`, `uninit`, `notifyResourceConsumed`, `overheadBars` can be wrapped
  the same way. An entity whose primary script list was empty still gets the hooks, so
  always guard `base` against nil.
- Missing file, missing key or empty list: vanilla behaviour, nothing logged. Entries
  that are not strings, that the entity already lists, or whose asset does not exist are
  skipped silently.
- Mods extend the list with a normal `/re/statushooks.config.patch`.
- The list is read through the asset cache when a status controller is constructed, so
  `/reload` takes effect for entities created afterwards (existing entities keep their
  scripts until they are reloaded, like any other script change).
- The primary script only runs on the master side of an entity, with the entity's
  `primaryScriptDelta` (player: every tick, vanilla monsters: every 5 ticks).

## 3. Projectiles

All keys can be given in the `.projectile` config or as per-instance parameters
(`world.spawnProjectile(type, pos, sourceId, dir, track, params)` passes `params`
through unchanged; parameters override the config).

| key | type | default | meaning |
|-----|------|---------|---------|
| `pierceCount` | int | unset | counted piercing, see 3.1 |
| `scale` | float | `1` | uniform size multiplier, see 3.2 (minimum 0.01) |
| `damageSourceData` | Json | `null` | becomes `sourceData` of every damage source of the projectile |
| `bounces` | int | `0` | unchanged vanilla key: tile bounces left, negative = infinite |

### 3.1 `pierceCount`

Number of entities the projectile passes through before the next hit stops it:
`0` = stops at the first enemy, `N` = damages exactly `N + 1` enemies, negative = infinite.

- Without a `pierceCount` key (config and parameters) the projectile uses the **legacy
  rules** unchanged: `piercing: false` stops at the first hit, `piercing: true` is
  infinite, repeat hits on the same entity follow the 1 s default damage timeout.
- Precedence: parameters over config; inside one of them `pierceCount` over `piercing`.
  (A `piercing` parameter overrides a `pierceCount` in the config.)
- With a `pierceCount` key ("counted piercing", also for `0` and `-1`):
  - Entities on the Passive and Environment teams never stop the projectile and never
    use up a pierce (same as vanilla).
  - **Each entity is damaged at most once** by the projectile, however long it overlaps
    it. To get repeated (tick) damage set `damageRepeatTimeout` (seconds between hits on
    the same entity); a `damageRepeatGroup` also restores the standard timeout. Every
    repeated hit uses up a pierce, so tick damage projectiles want `pierceCount: -1`.
  - The limit also holds within a single tick: when a fast projectile touches several
    enemies at once only the nearest `pierces left + 1` are hit (nearest to where the
    projectile started the tick). Legacy projectiles keep the vanilla behaviour of
    hitting everything touched in that tick.
  - The remaining count is networked, so hits decided on another machine (a monster's
    projectile hitting a player) respect it with network latency.
- When the final hit lands the projectile behaves like a vanilla non-piercing hit:
  it snaps to the target, stops, counts as collided (`actionOnHit` runs) and dies.
- `bounces` is an independent counter: entity hits never use bounces and tile bounces
  never use pierces. A projectile only bounces if its movement settings allow it
  (`movementSettings: { bounceFactor: 1.0, stopOnFirstBounce: false }` or a `physics`
  preset that has them); with `bounces: 0` a tile collision kills it whatever pierces are
  left. A projectile coming back after a bounce does not damage the entities it already
  hit (see the once-per-entity rule).

### 3.2 `scale`

One multiplier applied consistently on master and slaves to: the sprite, the damage poly,
the physics collision poly (the `collisionPoly` the projectile was created with), the
light (colour intensity, which is what sets a point light's radius), the entity bound
box (only ever enlarged), `statusEffectArea`, the `offset` / `offsetRange` of `projectile`
actions and the position of `particle` actions.

Not scaled: speed, the travel damage line of a moving projectile (it has no width),
`physicsForces` / `physicsCollisions` regions, effect emitters, `light` action colours,
knockback, power.

`scale: 1` is exactly the vanilla code path.

### 3.3 `damageSourceData`

Copied to `DamageSource::sourceData` of all damage sources of the projectile (travel line
and damage poly), from there into every `DamageRequest` (see 1.2). The engine adds
nothing to it. Changing it with `projectile.setSourceData` is networked.

### 3.4 Child projectiles (`projectile` action in actionOnReap / periodicActions / ...)

| action key | default | meaning |
|------------|---------|---------|
| `inheritSourceData` | `true` | the child gets the parent's current `damageSourceData`, unless the action's `config` has its own `damageSourceData` |
| `inheritScale` | `true` | the child's scale is its own `scale` (config / action `config`) multiplied by the parent's |

`pierceCount` and `bounces` are **not** inherited: give them in the action's `config`.
Existing `inheritDamageFactor` / `inheritSpeedFactor` are unchanged. A parent without
`damageSourceData` and with scale 1 spawns children exactly as before.

### 3.5 Lua: `projectile` table (projectile scripts, master only)

```
int      projectile.pierceCount()            -- pierces left, -1 = infinite
void     projectile.setPierceCount(int n)    -- negative = infinite; switches to counted piercing
float    projectile.scale()
void     projectile.setScale(float scale)
Json     projectile.sourceData()             -- damageSourceData or nil
void     projectile.setSourceData(Json data)
unsigned projectile.hitCount()               -- number of hit() callbacks so far
int      projectile.bounces()                -- tile bounces left, negative = infinite
void     projectile.setBounces(int n)
```

Script callbacks (master only):

```
hit(EntityId entityId, DamageRequest damageRequest)
bounce()
```

`hit` runs after the pierce bookkeeping: `projectile.pierceCount()` is what is left after
this hit, `projectile.hitCount()` includes it, and on the final hit the projectile is
already stopped with `timeToLive` 0. Calling `projectile.setPierceCount(n)` and
`projectile.setTimeToLive(t)` there revives it (the collision flag stays set, so
`actionOnHit` still runs when it finally dies). `damageRequest` is described in 1.2; its
`sourceEntityId` is the projectile's owner. `bounce()` is called each time the projectile
collides with a tile while it has bounces left.

`config.getParameter("pierceCount")` etc. return the configured values, the `projectile`
functions return the live ones.

## 4. Tests (sim tier, not part of `smoke`)

| scenario | pins |
|----------|------|
| `sim/projectile/pierce_count` | pierceCount 0 / 2 / -1 hit exactly 1 / 3 / all enemies in a row, each for exactly the projectile's power; legacy `piercing` and no key keep vanilla behaviour; two enemies touched in one tick with pierceCount 0: only the nearest is hit |
| `sim/projectile/scale` | scale 2 doubles the damage poly reach (1 and 1.2 do not reach); child projectiles inherit scale; `inheritScale: false` |
| `sim/projectile/bounce_pierce` | bounce then pierce: exactly pierceCount + 1 hit after a wall bounce; a projectile passing the same enemies again after a bounce damages each once; no bounces left = dies on the wall |
| `sim/combat/damage_source_data` | `damageSourceData` and `sourcePosition` arrive in the target's `applyDamageRequest`; `sourceData` plus extra scalar / table keys arrive in the attacker's `status.inflictedDamageSince`; child projectile inheritance and `inheritSourceData: false` |

Fixtures: `testing/assets/sbtest/fixtures/projectiles/sbtest_*.projectile`,
`testing/assets/sbtest/fixtures/combat/statusprobe.lua`.

## Bounce normals on flat surfaces (`StarMovementController.cpp`)

Tile collision bodies are per-tile boxes, so a bouncing body (`bounceFactor != 0`) that hits a
flat wall or floor across a tile seam used to get a diagonal (corner) correction and reflect at
a skewed angle (a level bullet hitting a wall could come back at 30 degrees). When the
correction is diagonal, the controller now probes one axis at a time (0.05 blocks): if only one
axis is blocked the surface is flat and the bounce normal is that axis; real outer corners (both
or neither blocked) keep the corner normal. Applies to every bouncing body (vanilla grenades
included); non-bouncing movement is unchanged. Pinned by `sim/combat/traits/proj_bounce_lifetime`.
