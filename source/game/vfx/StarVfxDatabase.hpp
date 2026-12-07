#pragma once

// Loads and owns every VFX definition and the global VFX configs
// (DESIGN.md 3.10). Registered in Root (Root::vfxDatabase()), rebuilt on
// /reload like every other database; live instances keep a shared pointer to
// the definition they were created from, so a reload never invalidates them.

#include "StarVfxDefinition.hpp"
#include "StarThread.hpp"

namespace Star {

STAR_CLASS(VfxDatabase);

// /vfx/system.config: budgets, quality tables, camera limits.
struct VfxSystemConfig {
  // Live particle caps per quality (Low, Medium, High, Ultra). Deliberately
  // low: the art direction is restrained (DESIGN.md 1.4), the caps are a
  // safety net, not a target.
  Array<unsigned, 4> maxParticles = {600, 1200, 2000, 3000};
  Array<unsigned, 4> maxInstances = {120, 200, 320, 480};
  Array<unsigned, 4> maxDecals = {8, 16, 24, 32};
  float maxSubEffectDepth = 3;
  float cullPadding = 6.0f;          // world units around the view rect
  float maxShake = 3.0f;             // world pixels at trauma 1 (hard cap, DESIGN.md 1.4)
  float shakeDecay = 2.2f;           // trauma per second
  float emissiveScale = 2.0f;        // HDR boost of emissive = 1 (shader uniform)
  float fixedStep = 1.0f / 60.0f;
  Json raw;

  static VfxSystemConfig fromJson(Json const& json);
};

class VfxDatabase {
public:
  // Scans assets with extension "vfx", compiles them with the palette from
  // /vfx/palettes.config and loads the other /vfx/*.config files. Missing
  // configs give empty defaults (the system then plays nothing; never throws).
  VfxDatabase();

  // nullptr when unknown or invalid (logged once per name).
  VfxDefinitionConstPtr definition(String const& name) const;
  bool contains(String const& name) const;
  // Sorted names, optionally filtered by name prefix or category prefix.
  StringList names(String const& prefix = "") const;
  StringList namesInCategory(String const& categoryPrefix) const;

  VfxPalette const& palette() const;
  VfxSystemConfig const& systemConfig() const;

  // Raw configs consumed by their owners (VfxHitEffects, damage numbers,
  // status visuals, legacy bridge). Each is an object; {} when missing.
  Json const& hitEffectsConfig() const;     // /vfx/hiteffects.config
  Json const& damageNumbersConfig() const;  // /vfx/damagenumbers.config
  Json const& statusVisualsConfig() const;  // /vfx/statusvisuals.config
  Json const& legacyConfig() const;         // /vfx/legacy.config

  // Every load problem (compile errors / warnings, duplicate names, dangling
  // references). Used by sbtest_tool validate-assets --kinds vfx.
  List<VfxIssue> const& issues() const;

  // Compiles a definition from JSON without registering it (gallery "live
  // edit", unit tests and the validator).
  VfxDefinitionPtr compile(Json const& config, String const& assetPath, List<VfxIssue>* issues = nullptr) const;

private:
  StringMap<VfxDefinitionPtr> m_definitions;
  VfxPalette m_palette;
  VfxSystemConfig m_systemConfig;
  Json m_hitEffects;
  Json m_damageNumbers;
  Json m_statusVisuals;
  Json m_legacy;
  List<VfxIssue> m_issues;
  mutable Mutex m_missingMutex;
  mutable StringSet m_reportedMissing;
};

}
