#pragma once

// Bridge between the legacy visual systems and the VFX system
// (DESIGN.md section 5): restyled rendering of vanilla Ember / Streak
// particles, status-effect visuals by effect name, effect-source
// replacements. Everything is data-driven by /vfx/legacy.config and
// /vfx/statusvisuals.config and degrades to exact vanilla behaviour when the
// configs are missing or the reVfx group is disabled.

#include "StarVfxTypes.hpp"
#include "StarParticle.hpp"

namespace Star {

struct VfxLegacyParticleStyle {
  bool enabled = false;
  // Fullbright Ember particles: drawn additive with this emissive drive.
  bool additiveFullbrightEmbers = true;
  float emberAdditive = 0.85f;
  float emberEmissive = 0.25f;
  // Streak particles: tapered quad from head to tail with a fading tail,
  // additive when fullbright (vanilla: a flat rotated quad).
  bool taperedStreaks = true;
  float streakAdditive = 0.9f;
  float streakEmissive = 0.35f;
  // Snap ember / streak positions to world pixels.
  bool snap = true;

  static VfxLegacyParticleStyle fromJson(Json const& json);
};

// Converts Ember and Streak particles of one render layer into VFX batches.
// Textured / Animated / Text particles keep the vanilla drawable path.
void vfxAppendLegacyParticles(List<Particle> const& particles, Particle::Layer layer,
    VfxLegacyParticleStyle const& style, RectF const& viewRect, VfxLayerBatch& out);

// Status-effect visuals by unique effect name (vanilla, FU and re effects).
struct VfxStatusVisual {
  String sustain;            // effect kept alive while the status is active (attached to the entity)
  String start;              // one-shot when the status appears
  String end;                // one-shot when it disappears
  JsonObject params;
  // Hide the status effect animator's particle emitters (vanilla burning
  // embers etc.) while the VFX replacement is active. Drawables and lights of
  // the animator are kept.
  bool suppressAnimatorParticles = false;
};

class VfxStatusVisuals {
public:
  VfxStatusVisuals();
  explicit VfxStatusVisuals(Json const& config);

  Maybe<VfxStatusVisual> visual(String const& effectName) const;
  bool empty() const;

private:
  StringMap<VfxStatusVisual> m_visuals;
};

// Effect sources (/effects/*.effectsource, used by EffectEmitter for item and
// tech effects): optional VFX replacements by effect source kind.
struct VfxEffectSourceReplacement {
  String effect;              // sustained while the effect source is active
  bool suppressParticles = true;
};

Maybe<VfxEffectSourceReplacement> vfxEffectSourceReplacement(Json const& legacyConfig, String const& effectSourceKind);

}
