#pragma once

// Global hit-effect table (DESIGN.md 5.2, 7.1): turns every damage
// notification a client receives into VFX requests (impact, damage number,
// hit flash, camera) chosen by element, hit weight and target material, and
// tells WorldClient whether the damage kind's legacy particles / number
// particle should still be spawned. Config: /vfx/hiteffects.config and
// /vfx/damagenumbers.config.

#include "StarVfxTypes.hpp"
#include "StarDamage.hpp"

namespace Star {

class VfxPalette;

enum class VfxHitWeight : uint8_t {
  Blocked, // negated / shield hits (damageDealt 0 or hitType ShieldHit)
  Light,
  Normal,
  Heavy,
  Critical,
  Kill
};
extern EnumMap<VfxHitWeight> const VfxHitWeightNames;

// What the client knows about a notification beyond the notification itself.
struct VfxHitContext {
  DamageNotification const* notification = nullptr;
  String elementalType;               // DamageKind::elementalType of damageSourceKind
  Maybe<Vec2F> sourcePosition;        // source entity position on this client, if it exists
  Maybe<RectF> targetBounds;          // target bound box on this client, if it exists
  Maybe<float> targetMaxHealth;       // from the notification extras (re pipeline) when present
  EntityId localPlayer = NullEntityId;
};

struct VfxHitResult {
  struct Effect {
    String name;
    VfxParams params;
    VfxSpawnOptions options;
  };
  List<Effect> effects;
  bool suppressLegacyParticles = false; // damage kind "effects" particles
  bool suppressLegacySounds = false;    // normally false: sounds stay vanilla
  bool suppressLegacyNumber = false;    // true when the VFX damage number replaces the text particle
  String element;
  VfxHitWeight weight = VfxHitWeight::Normal;
};

class VfxHitEffects {
public:
  VfxHitEffects();
  VfxHitEffects(Json const& hitConfig, Json const& numberConfig, VfxPalette const& palette);

  // Element of a hit: sourceData.element (re weapons) > damage kind override
  // table > palette alias of the elemental type > "physical".
  String elementOf(VfxHitContext const& context) const;
  VfxHitWeight weightOf(VfxHitContext const& context) const;
  // Unit direction of the hit (source -> target), default up.
  Vec2F directionOf(VfxHitContext const& context) const;

  // First matching rule wins (DESIGN.md 7.1 for the rule format).
  VfxHitResult resolve(VfxHitContext const& context) const;

  // Damage number for an accumulated amount (WorldClient keeps its batching
  // by source/target/kind); returns the effect to spawn or nothing when the
  // config is disabled / set to "vanilla".
  Maybe<VfxHitResult::Effect> damageNumber(float amount, Vec2F position, String const& element, VfxHitWeight weight,
      bool involvesLocalPlayer) const;

  bool enabled() const;

private:
  struct Rule {
    Maybe<StringSet> elements;
    Maybe<Set<VfxHitWeight>> weights;
    Maybe<StringSet> materials;
    Maybe<StringSet> damageKinds;
    Maybe<StringSet> attackKinds;     // sourceData.kind: basic / charged / secondary / trait
    Maybe<bool> involvesLocalPlayer;
    StringList effects;
    JsonObject params;
    bool replaceLegacyParticles = true;
    bool replaceLegacyNumber = true;
    bool stop = true;                 // false: keep matching further rules (layering)
  };

  bool m_enabled = false;
  List<Rule> m_rules;
  StringMap<String> m_damageKindElements;
  float m_lightFraction = 0.04f;
  float m_heavyFraction = 0.2f;
  Json m_numbers;
};

}
