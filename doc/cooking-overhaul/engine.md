# Cooking overhaul: engine changes

Each engine agent owns its own section. All engine edits are commented `// cook:`.

## E1: world tag, object parameters, consumables, player death

### Files
- `source/game/StarCookTags.hpp/.cpp` (new, listed in `source/game/CMakeLists.txt` next to `StarCommandProcessor`).
- `source/game/StarWorldClient.hpp/.cpp`: new public accessor `UniverseClient* WorldClient::universeClient() const` (`StarWorldClient.cpp:184`).
- `source/game/scripting/StarWorldLuaBindings.cpp:313`: `world.cookWorld()`.
- `source/game/items/StarConsumableItem.hpp:30`, `StarConsumableItem.cpp:18-27, 89-91`: `cook.eat`.
- `source/game/StarPlayer.cpp:517-530` (`cookClearFood`), called from `Player::destroy` (`:642`) and `Player::revive` (`:752`).
- Docs: `doc/lua/openstarbound/world.md` (`world.cookWorld`), `doc/lua/object.md` (`object.setConfigParameter`).

### C++ API (E2 codes against these)
```cpp
#include "StarCookTags.hpp"
Json cookWorldTag(World const* world);                               // DESIGN section 2 world tag
ItemDescriptor cookTagItem(ItemDescriptor const& item, Json const& tag); // sets parameter "cook" (null tag erases it)
```
`cookWorldTag` works on `WorldServer` and `WorldClient` (any other `World`, or null, gives the empty tag below).
Fields, all always present:
| key | value |
|---|---|
| `id` | Celestial worlds: `"CelestialWorld:" + coordinate` built from the world template's celestial parameters on both sides (byte-identical to `printWorldId` on the server). Other worlds: server `WorldServer::worldId()`; client `printWorldId(universeClient->playerWorld())`, `""` for headless sub-worlds, `""` instead of `"Nowhere"`. |
| `type` | `worldParameters->typeName` (same as `world.type()`), `"unknown"` without parameters |
| `biome` | terrestrial `primaryBiome`, asteroids `asteroidBiome`, floating dungeon `biome` or `""` |
| `threat` | `WorldTemplate::threatLevel()` (0 without parameters) |
| `tier` | `clamp(lround(threat), 1, 7)` |
| `name` | celestial parameters `name()` (raw, may contain colour codes), else `""` |
| `celestial` | template has celestial parameters |

On the client the tag is computed from `currentTemplate()` only while `inWorld()`; before that it is the empty
tag (`type "unknown"`, `tier 1`).

### Lua
- `world.cookWorld() -> Json`: returns `cookWorldTag(world)`; registered in the common world callbacks, so it
  exists in every world-callback context on client and server.
- `object.setConfigParameter(key, value)`: **already existed** in the engine (`StarObject.cpp`, `m_parameters`,
  a `NetElementHashMap` in the object's net group, stored by `Object::diskStore` under `"parameters"` and passed
  back to `createObject` on load; retained into the item on break with `retainObjectParametersInItem`). No code
  change, only documentation.

### Eating (`ConsumableItem`)
- `m_cookFood = !instanceValue("cookFood").isNull()`. When set: `foodValue` is ignored, `wellfed` is removed from
  the blocking effects (also if listed in `blockingEffects`), no `wellfed` effect is applied.
- In `triggerEffects()` (master side, once per use, before the item count is decremented), the engine calls
  `owner()->statusController()->receiveMessage("cook.eat", true, {descriptor().singular().toJson()})`.
  The argument is the descriptor of **one** item (count 1), not the whole stack. Only the primary status script
  and unique-effect scripts receive it; queue.lua must `message.setHandler("cook.eat", function(_, isLocal, desc) ... end)`.
  `effects`, emote and emitters work as for other consumables.

### Death and revive (`Player`)
`cookClearFood(statusController)` runs on master in `Player::destroy` (death) and in `Player::revive` (after
`resetAllResources`):
1. status properties `cookQueue` and `cookTotals` are removed (always; a no-op without cook assets);
2. only if the asset `/scripts/cook/queue.lua` exists: `clearPersistentEffects("cookFood")`, the `food` resource is
   set to 0, and the local status message `cook.reset` (no args) is sent so queue.lua can drop any cached queue.
   Persistent `effect`-kind buffs placed under another category are not cleared by the engine.

Status properties persist: `StatusController::diskStore` writes `statusProperties` and `diskLoad` restores them, and
the player stores its status controller (`Player::diskStore` key `statusController`), so `cookQueue` survives
save/load without changes.

### Wave 2: recipe card origin stamping
Recipe cards are tagged with the world they are found on, so their tier comes from that world rather than from
the world where they are first held.

- Rule: an item whose **base config** has `"cookRecipeItem": true` and whose **parameters** lack `cookOrigin` (absent
  or null) gets the parameter **`cookOrigin`** = `cookWorldTag(world)` (the section 2 world tag). Items that are
  already stamped are never re-stamped. The stamp is applied by rebuilding the item from its descriptor plus
  `cookOrigin` (`ItemDatabase::item`), so builder scripts run again.
- Helpers (`StarCookTags.hpp/.cpp:85-108`): `bool cookNeedsOrigin(ItemConstPtr const&)`,
  `ItemPtr cookStampOrigin(ItemPtr const&, World const*)` (returns the input unchanged when no stamp is needed),
  `void cookStampOrigins(ItemBag&, World const*)`.
- Paths covered:
  - `ItemDrop::init` on the master (`StarItemDrop.cpp:169`). This covers every item drop entity: monster/NPC
    drops, `world.spawnItem`, `world.spawnTreasure`, object break/smash drops, chests broken with contents,
    player-thrown drops (client master, so the client tag), and drops loaded from disk.
  - `ContainerObject::init` first fill from `initialItems` / `treasurePools` (`StarContainerObject.cpp:63`), i.e.
    chests filled at world generation.
  - `ContainerObject::doAddItems` / `doPutItems` / `doSwapItems` (`:505-520`). These cover `world.containerAddItems`,
    `containerPutItemsAt`, `containerSwapItems`, the `addItems` / `putItems` / `swapItems` entity messages, and
    players placing cards into world containers.
- Not covered (I1 falls back to the current world when `cookOrigin` is missing): quest rewards, merchant purchases,
  `player.giveItem`, crafting outputs, and items moved between player bags.
  Container `setItem`/augment paths are not stamped either, nor treasure spawned straight into a player inventory. Admin `/spawnitem` makes a drop, so it is covered.

## E2: drop tagging

All tags are written with E1's `cookTagItem` (parameter `"cook"`). Everything is inert when no item config
carries `cookCrop` / `cookMeat` and no farmable carries `cookCrop`.

### Files
- `source/game/StarObject.hpp/.cpp`: two protected helpers. `virtual Maybe<ItemDescriptor> cookDropItem(ItemDescriptor const&) const`
  (default: nothing) is consulted by `Object::destroy` for **every** drop (smash/break drop pools, smash/break drop
  options, the object's own item); `cookSetParameter(key, value)` sets an instance parameter (same storage as Lua
  `object.setConfigParameter`: networked and persisted).
- `source/game/objects/StarFarmableObject.hpp/.cpp`: `init` (wild tag), `harvest`, `cookDropItem`, `cookTagFor`,
  `cookGrowthMult`, tree stage hands the tag to the `Plant`.
- `source/game/StarPlant.hpp/.cpp`: `cookSetTag`, `cookSaplingDropConfig` (used in `breakAtPosition`).
- `source/game/StarPlantDrop.hpp/.cpp`: `cookTagDrop` for non-sapling drops.
- `source/game/StarMonster.hpp/.cpp`: meat tag in `destroy`, `cookIsElite`.

### Paths tagged
| Path | Rule |
|---|---|
| `FarmableObject::init` (server/master) | config or parameter `cookCrop` (string) and no `cook` parameter -> parameter `cook`, persisted with the object parameters. With config/parameter `cookWild: true` (C3's biome-placed `wild*` variants): `{kind:"plant", crop:<cookCrop>, world:cookWorldTag(world), seed:hash(world id, position)}`. Without it (untagged seeds a player plants, e.g. shop seeds): `{kind:"plant", crop, world, seed:hash(world id), planted:true}`, so every planted untagged seed on a world gets the same tag (cookgen resolves `planted` tags to the planet's common variety; no reroll farming by position). |
| `FarmableObject::harvest` (harvestPool) | each produced item whose config/instance `cookCrop` equals the farmable's `cookCrop` gets the farmable's `cook` tag verbatim (including `variety` if a script wrote it back). Other items untouched. |
| `Object::destroy` for farmables (seed re-drop, break pools/options) | same rule via `FarmableObject::cookDropItem`. So a broken seed keeps the tag. |
| Farmable growth | stage durations (both `duration` rolls in `enterStage`) are multiplied by the numeric parameter/config `cookGrowthMult` (default 1, ignored when not a positive number). Read when a stage is entered: a value set by a script applies from the next stage roll, not the one already scheduled. |
| Sapling -> tree (`FarmableObject` tree stage) | a `cook` parameter on the sapling object (from a tagged sapling item, since object item parameters become object parameters) is passed to `Plant::cookSetTag`, stored as `"cook"` inside the tree's `saplingDropConfig` (persisted in `Plant::diskStore`, sent in `netStore`). |
| Trees (`Plant::breakAtPosition` -> `PlantDrop`) | base tag = the tree's stored `cook`, else, if any stem/foliage `drops` item has `cookCrop`, `{kind:"plant", crop:<first such cookCrop>, world, seed}` computed at break time (not persisted; deterministic). The tag rides in the PlantDrop's sapling config, so dropped **saplings** carry it; non-sapling drops with `cookCrop` get it (crop replaced and `variety` removed if the item's crop differs from the tag's). Trees without crop drops are unchanged. |
| `Monster::destroy` (drop pools) | items whose config has string `cookMeat` get `{kind:<cookMeat>, monster:<monster type name>, world}` plus `elite:true` when `cookIsElite()`; `elite` is omitted otherwise. |

Elite heuristic (`Monster::cookIsElite`): any of variant parameter `elite == true` (FU elite variants, the ones that
get `elitemonster`), `isBoss == true`, `monsterClass` containing "boss" (vanilla/FU `boss`, `guardianboss`),
damage bar `Special` (boss health bar), status stat `reBoss > 0` or status property `reBoss == true` (re combat
markers, as in `damagepipeline.lua` `reTarget.isBoss`). `capturable` is **not** used (hundreds of ordinary monsters
are not capturable). `monsterClass: "rare"` is not elite.

### Hashing
`seed = xxHash64(s) & 0x7fffffff` (31 bits: exact in Lua integers/floats and JSON), `xxHash64` from
`source/core/StarXXHash.hpp` (platform independent).
- Wild farmables (`cookWild`): `s = "<world id>:<tile x>:<tile y>"` (world id = `cookWorldTag(world).id`).
- Planted untagged farmables: `s = "<world id>"`, plus `planted: true`.
- Trees: `s = "<tile x>:<tile y>:<stemName>:<foliageName>"` (plant tile position, names from the sapling drop
  config; world id deliberately not included, per DESIGN 7.3; the world is in the tag anyway).

### Paths NOT tagged (handle in Lua/content, or ignore)
- Lua `world.spawnItem`, `world.spawnTreasure`, `root.createTreasure`, `player.giveItem`, object scripts calling
  `object.smash`/item spawning: all FU harvest scripts (growing trays `isn_unifiedgrowingtray.lua`, kheAA harvest
  turret, colony community garden, pandora's box), fishing, traps, ranch animals (`scripts/actions/monsters/farmable.lua`),
  capture pods. Content agents C3/C4 must tag there (use `world.cookWorld()`).
- Scripted farmables that break themselves through Lua and spawn their own drops (only `Object::destroy` drops are hooked).
- NPC drop pools (`Npc::destroy`), treasure chests (`TreasureDatabase::createTreasureChest`, biome/dungeon chests),
  dungeon `addDrop`, block/mod drops (`WorldServer` tile destruction, falling blocks), projectile `item` actions
  (`Projectile` action `"item"`), `/spawnitem` and `/spawntreasure` admin commands, container overflow/break,
  player death spills. None of these is a natural crop/meat source; crops/meat obtained there stay untagged
  ("no planet").
- Grass and bush `Plant`s (they do not fall and have no drop path through `PlantDrop`).
- Monster drop pools of `monsterType`s killed by non-`destroy` paths (e.g. scripts that `monster.setDropPool(nil)`
  and spawn their own loot) are not tagged.

### Wave 2: recolour, meat plants, luck stats, night vision
Stats read (status stats, read with `StatusController::stat`, clamped by the engine):
| Stat | Clamp | Read where | Effect |
|---|---|---|---|
| `cookOreLuck` | 0..0.5 | server, `WorldServer::damageTiles` (breaker) | chance per broken tile for +1 of its ore item |
| `cookLootLuck` | 0..0.5 | `Monster::destroy` (killer) | chance to roll the monster's drop pool a second time |
| `cookMeatLuck` | 0..1 | `Monster::destroy` (killer) | per `cookMeat` drop, chance for +1 of that item (same tag) |
| `cookHarvestLuck` | 0..0.75 | server, `FarmableObject::interact` (harvester) | per harvest, chance for +1 of the first crop item (`cookCrop` match, not the seed = the object's own item) |
| `cookNightVision` | 0..0.5 | client, `WorldClient::render` (local player) | minimum light level around the player |
Player stats are read on the server from the networked stat modifiers of the player's slave copy
(`setPersistentEffects` modifiers are networked), so buffs must be stat modifiers, not Lua-only values.

- **Object recolour** (`StarObject.cpp` `render`, `StarNetworkedAnimator.hpp/.cpp` new getter
  `processingDirectives()`): objects without animation parts now append the animator's processing directives
  (`object.setProcessingDirectives`) to their orientation images. The directives are a `NetElementData` in the
  animator, which is in the object's net group, so a server-side object script's call reaches every client.
  Empty directives change nothing. Applied per frame after the cached drawables (the cache is not invalidated).
- **Meat plants** (`FarmableObject::harvest`, `cookMeatTagFor`): harvested items with config `cookMeat` (and no
  matching `cookCrop`) get `{kind:<cookMeat>, monster:<object name>, world:<the object's cook.world, else
  cookWorldTag>}`. No `elite`.
- **Killer / harvester resolution**:
  - Monsters: in `Monster::applyDamage` (master), the first damage request that leaves health <= 0 records
    `sourceEntityId`; a `Projectile` there is resolved to its `sourceEntity()`; kept only if it is a `Player`.
    Projectile damage already carries the owner as `sourceEntityId`. Kills by pets, NPCs, vehicles (mechs)
    and status-effect damage ticks without a player source give no luck.
  - Tiles: `sourceEntity` of `WorldServer::damageTiles` (matter manipulator, material item, Lua
    `world.damageTiles` with a source, client damage packets), projectile -> owner, must be a `Player`. The luck is
    recorded when the tile dies and used in the next `updateDamagedBlocks` pass. "Ore" = the drop of the tile's mod
    (`modItemDrop`): every vanilla/FU mod with an item drop is an ore-like resource (ores, coal, diamond, crystal,
    sulphur, solid fuel...). Tiles broken by explosions without a source, falling blocks and `replaceTiles` get none.
  - Farmables: only `interact` (hand harvest, `InteractRequest::sourceId` is a `Player`). Harvest by tile damage
    (`damageTiles`, e.g. a harvesting tool) has no source entity in `TileEntity::damageTiles`, so no luck there;
    Lua harvesting (growing trays, turrets) never calls `harvest()`.
- **Night vision** (`StarWorldClient.hpp/.cpp`): the render thread snapshots the stat and player position with the
  other pending lighting inputs; `lightingCalc` (sync or async thread) then raises each light-map cell within 12
  blocks to at least `strength * clamp((12 - d) / 6, 0, 1)` per channel (full strength within 6 blocks). At most
  25x25 cells, nothing at all when the stat is 0. Not applied in full-bright mode (no light map there).
