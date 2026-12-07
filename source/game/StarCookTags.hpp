#pragma once

// cook: helpers for the cooking / agriculture overhaul (doc/cooking-overhaul/DESIGN.md sections 2, 7).
// Inert unless the cook assets call world.cookWorld() or tag items.

#include "StarJson.hpp"
#include "StarItemDescriptor.hpp"

namespace Star {

STAR_CLASS(World);
STAR_CLASS(Item);
STAR_CLASS(ItemBag);

// cook: the world tag of DESIGN section 2:
//   { id, type, biome, threat, tier, name, celestial }
// Computed only from the world template (and the world id for non-celestial worlds), so a
// WorldServer and the WorldClient showing the same world return identical tags.
// Returns a tag with id "" / type "unknown" when world is null or has no template yet.
Json cookWorldTag(World const* world);

// cook: returns item with its parameter "cook" set to tag (a null tag removes the parameter).
ItemDescriptor cookTagItem(ItemDescriptor const& item, Json const& tag);

// cook (wave 2): origin stamping of recipe cards. An item whose base config has "cookRecipeItem": true
// and whose parameters lack "cookOrigin" gets parameter "cookOrigin" = cookWorldTag(world).
// cookNeedsOrigin: whether item qualifies (null-safe).
bool cookNeedsOrigin(ItemConstPtr const& item);
// Returns item unchanged when no stamp is needed (or world is null), otherwise a rebuilt stamped copy
// (same name, count and parameters plus cookOrigin).
ItemPtr cookStampOrigin(ItemPtr const& item, World const* world);
// Stamps every qualifying item in the bag in place.
void cookStampOrigins(ItemBag& bag, World const* world);

}
