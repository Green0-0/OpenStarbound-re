# Item limbo

`doc/combat/SPEC.md` opens with three global rules: "First, remove all shields. Second, make
all one handed weapons two handed. Third, remove all bow weapons." Legacy weapons (vanilla and
mods such as Frackin' Universe) are not converted to the new combat yet. Until the owner redoes
them they stay "in limbo": they still load, but the three rules already hold for all of them.

Nothing is patched per item. The item database reads one rule file,
`/items/re_limbo.config` (in `assets/re`), when it is built, and applies it to every item of
every asset source. Without that file the engine behaves exactly like upstream OpenStarbound.

Code: `source/game/StarItemDatabase.{hpp,cpp}` (search for "limbo"), plus null checks in the
callers listed under [Touch points](#touch-points).

## Rule file

```
{
  "removed"        : [ rule, ... ],   // items that no longer exist as obtainable content
  "forceTwoHanded" : [ rule, ... ]    // items whose config gets "twoHanded" : true
}
```

A rule is an object of matchers. Every matcher present must match (AND). A matcher takes one
pattern or a list of patterns, of which any may match (OR). Patterns are case-insensitive globs
(`*` any run of characters, `?` one character); there is no regex support.

| key | matches against |
|---|---|
| `type` | item type name: `activeitem`, `generic`, `object`, `consumable`, `thrownitem`, `headarmor`, ... (`ItemTypeNames`; one per file extension) |
| `category` | the item config's `category` |
| `itemTags` | any of the item's `itemTags` |
| `name` | `itemName` |
| `path` | asset path of the item file, e.g. `/items/active/shields/*` |
| `builder` | absolute asset path of the item's `builder` script |
| `twoHanded` | `true`/`false`: the config's own `twoHanded` (absent counts as false) |
| `except` | list of rules; the rule does not match an item that any of them matches |
| `comment` | ignored |

A rule without any matcher never matches (a warning is logged), so an empty `{}` cannot remove
everything by accident. Unknown keys log a warning. `removed` wins over `forceTwoHanded`.

Rules see the item's base config: the asset file after `.patch` files, before any build script.
They are evaluated once per item while the database is built (file items and object items;
generated blueprint and codex items are skipped). Nothing is matched when an item is created.
Changing the file needs an asset reload (`/reload` or a restart).

### Rules shipped

Counted on the unpacked vanilla assets and on the files of `fu.pak`:

| rule | vanilla | FU's own files |
|---|---|---|
| removed: active items of category `shield`, or tagged `shield` | 9 | 40 |
| removed: active items of category `bow` | 13 (incl. `harpoongun`, `npcbow`, `npcfirebow`, `npctungstenbow`) | 23 |
| removed: active items built by `*/buildbow.lua`, `*/*-buildbow.lua`, `*/*buildrandombow.lua` | +1 (`pollenpump`, category `uniqueWeapon`) | +1 (`corruptionpump`) |
| forced two-handed: active items tagged `weapon`, except category `throwableItem` | 72 one-handed weapons change | 613 change |
| forced two-handed: active items of a weapon category (list in the file) | no extra item | +1 (`precursorpistol`, untagged) |

Decisions worth knowing:

- The `bow` item tag is not used to find bows. FU tags its NPC throwing weapons (category
  `boomerang`, e.g. `throwingkunainpc`) `bow` so NPCs use the bow behaviour with them.
- Pollen Pump / Corruption Pump are bows mechanically (`bow.lua`, built by `buildbow.lua`) and
  are removed. To keep them, add `"except" : [ { "name" : ["pollenpump", "corruptionpump"] } ]`
  to the builder rule.
- FU crossbows (category `crossbow`) are **not** removed: they are guns
  (`/items/active/weapons/ranged/gun.lua`) named after bows. The one-handed ones ("stynger") are
  forced two-handed. The rule file contains the one line to add if they should go too.
- Fist weapons are designed to be dual-wielded (the combo finisher needs one in each hand).
  They are forced two-handed like every other weapon, as the spec says; only one can be held.
- Items the rules do not touch: everything not tagged `weapon` and not in a weapon category:
  flashlights, tools, grappling hooks, detectors, capture pods (tagged
  `weapon` but category `throwableItem`), vehicle controllers, `.thrownitem` throwables.
  Vanilla `bubblegun` (category `toy`, no `weapon` tag) also stays one-handed.
  Torches are untouched as well, but note that they were never one-handed: the engine makes
  object, material and liquid items two-handed unless their config says `"twoHanded" : false`
  (`ObjectItem`, `MaterialItem`, `LiquidItem` constructors), in vanilla too.

To see what the rules do on a running game: the log has one Info line,
`ItemDatabase: re limbo removed N items and forces M items two-handed`.

## Mechanism

### Removed items

A removed item is not registered: it is absent from `ItemDatabase::hasItem`, `allItems` and
`itemFile`, exactly like an item of a mod that is not installed. Two things differ from an
unknown item:

1. Creating one is not an error. For an unknown item `ItemDatabase::item` / `itemShared` log
   `[Error] Could not instantiate item`, run the rebuild scripts (`errorHandlers`,
   `doc/lua/openstarbound/errorHandling.md`) and return a `perfectlygenericitem` that wraps the
   descriptor. For a removed item they return **null**, the same value a null descriptor gives:
   no log, no rebuild script, no stand-in item. A `perfectlygenericitem` that wraps a removed
   item (from a save made while the mod was missing) also becomes null.
2. Its metadata stays queryable: `itemType`, `itemTags`, `itemFriendlyName` (Lua
   `root.itemType`, `root.itemTags`, `root.itemHasTag`) still answer. Vanilla and FU NPC scripts
   call these with item names from configs; for an unknown item they throw.

`ItemDatabase::isRemovedItem(name)` / `removedItems()` tell the two cases apart.
With `ignoreInvalid` (only `/spawnitem` uses it) `item()` throws `ItemException` instead.

### Forced two-handedness

`ItemDatabase::itemConfig()` is the single place every item config is assembled (base config,
then the Lua build script). For a flagged item it sets `twoHanded = true` in the config before
the build script runs, again in the config the build script returns, and replaces an explicit
`"twoHanded" : false` in the instance parameters. `Item` reads `twoHanded` once, with
`instanceValue` (parameters, then config), so the engine (`ToolUser`, `PlayerInventory`), the
tooltip (`handednessLabel` shows "2-Handed"), `config.getParameter("twoHanded")` in item
scripts and `root.itemConfig(...).config.twoHanded` all agree.

The item's scripts are untouched: a legacy one-handed weapon keeps its one-hand grip animation
and has no alt ability; alt fire does nothing unless the weapon script handles it.

## Touch points

| where | what happens with a removed item |
|---|---|
| `root.createItem` | returns `nil` (was: null dereference for a null descriptor) |
| `root.itemConfig`, `root.itemFile` | `nil`, as for any unknown item |
| `root.itemType`, `root.itemTags`, `root.itemHasTag` | answer from the kept metadata |
| `world.spawnItem` | returns `nil`, one Warn line ("item empty"), no entity |
| `player.giveItem`, `player.setSwapSlotItem`, `player.setItem`, container callbacks | nothing is given / the slot is cleared, as with a `nil` item |
| `/spawnitem x` | "Item 'x' has been removed from the game (see /items/re_limbo.config)" |
| `/giveessentialitem x slot` | same message |
| treasure pools (`TreasureDatabase::createTreasure`, `root.createTreasure`, `world.spawnTreasure`, monster / NPC / object / chest drops) | the entry rolls nothing; the rest of the pool is unaffected. A pool of only removed items rolls empty |
| recipes | a `.recipe` whose output or any input is removed is not loaded: it is in no crafting list and gets no blueprint item. `ItemDatabase::parseRecipe` returns a null recipe for inline recipes (crafting pane `recipes` lists skip it, `craftingRecipe` object scripts get "no recipe") |
| blueprints | `Player::addBlueprint` ignores removed items. Already known blueprints stay in the save, harmlessly |
| NPC equipment (`.npctype` `items`, dungeon NPC overrides, saved NPCs) | `NpcDatabase` drops the slot from the NPC variant, so the hand stays empty and `npc.getItemSlot` (including `sheathedprimary` / `sheathedalt`) returns `nil`. `npc.setItemSlot` with a removed item clears the slot |
| NPC combat scripts | vanilla `/scripts/actions/npc.lua` guards every `root.itemHasTag(self.primary.name, ...)` with a nil check, so unarmed NPCs do not error. Guards that carried a sword and shield now hold the sword in two hands; archers are unarmed |
| merchants | static lists: `MerchantPane` already filters with `hasItem`. Generated lists (`/scripts/actions/merchant.lua` calls `root.createItem`, which now returns nil and leaves an entry without `item`): `MerchantPane` skips such entries |
| quest rewards | removed from quest templates at load, and from saved quests |
| quest text | item parameters fall back to the item name |
| collections | a collectable whose item is removed keeps its config title and has no icon |
| starting gear (`player.config` / species `defaultItems`) | skipped |
| player saves: bags, action bar, equipment, hands, swap and trash slot | load normally; the slot is empty afterwards. The item is gone for good once the player is saved again |
| containers, item drops in a world | container slots load empty. An item drop entity of a removed item holds an empty stack and disappears on its first update |
| augments, item aging | a result that is a removed item is discarded and the original item kept |
| network | `loadItem` reports "unchanged" for a removed descriptor that was already null, so a net state holding one is not rebuilt every tick |
| sandbox item browser (`assets/sandbox/debugscenarios/combat/ui/itemprovider.lua`) | skips items for which `root.itemFile` is nil |
| asset validation (`sbtest_tool validate-assets`) | removed items are not enumerated; treasure, recipe, NPC and quest reward checks see no reference to them |

Removed items in saves are dropped rather than kept as a `perfectlygenericitem` placeholder.
A placeholder would restore the item if the rule were lifted, but it would also leave a junk
item in every bag, hand and chest that held a shield or bow, which is the opposite of "removed".
Back up `dist/storage/` before the first run if old characters matter.

## Known gaps

- Lua scripts that index `root.itemConfig(name)` without a nil check error for a removed item
  as they do for an unknown one. Known case: FU quest `fuquest_ancientsentry` asks the player
  to gather `furelicshield`; its objective text is built by `/quests/scripts/conditions/gather.lua`
  that way, and the quest cannot be completed.
- `world.spawnItem` logs a Warn line per call.
- Unarmed NPCs are harmless, not rebalanced. Rearming them is part of redoing the weapons.
- Item names inside script storage (for example a display object that remembers its item) are
  only dropped when the script hands them back to the engine.

## Tests

- `testing/assets/sbtest/scenarios/sim/item/limbo_removed.lua`: shields and bows cannot be
  created, spawned, given, equipped or rolled as treasure, with no Lua error; their recipes and
  blueprint items are gone; metadata queries still answer. Uses the fixture pools in
  `testing/assets/sbtest/fixtures/item/sbtest_limbo.treasurepools`.
- `testing/assets/sbtest/scenarios/sim/item/limbo_two_handed.lua`: twelve vanilla one-handed
  weapons report `twoHanded` after their build script ran, an explicit `twoHanded = false`
  parameter is overridden, a held shortsword / revolver / dagger empties the alt hand, the
  revolver still fires, flashlights, grappling hook, watering can and parasol stay one-handed
  (two flashlights are held together), and the torch config gets no `twoHanded` key.
