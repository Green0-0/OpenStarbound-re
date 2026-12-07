#pragma once

// Deterministic, stateless-splittable random numbers for the VFX runtime
// (DESIGN.md 3.9). Every instance owns a VfxRng seeded from its seed param
// (or a hash of name + spawn tick + position); components and particles derive
// their own streams with VfxRng::split(index) so that the result does not depend
// on emission order across components or on how many particles another
// component spawned. Header-only on purpose: it is tiny and hot.

#include "StarVector.hpp"

namespace Star {

class VfxRng {
public:
  explicit VfxRng(uint64_t seed = 0x9E3779B97F4A7C15ull) : m_state(seed) {}

  // splitmix64 finaliser: good avalanche, used for seeding and hashing.
  static uint64_t mix(uint64_t x) {
    x += 0x9E3779B97F4A7C15ull;
    x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9ull;
    x = (x ^ (x >> 27)) * 0x94D049BB133111EBull;
    return x ^ (x >> 31);
  }

  static uint64_t combine(uint64_t a, uint64_t b) {
    return mix(a ^ (mix(b) + 0x632BE59BD9B4E019ull));
  }

  // Independent child stream (component index, particle serial, event id ...).
  VfxRng split(uint64_t index) const {
    return VfxRng(combine(m_state, index));
  }

  uint64_t nextU64() {
    m_state += 0x9E3779B97F4A7C15ull;
    uint64_t z = m_state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
  }

  // [0, 1)
  float unit() {
    return (float)(nextU64() >> 40) * (1.0f / 16777216.0f);
  }

  // [a, b)
  float range(float a, float b) {
    return a + (b - a) * unit();
  }

  // [-1, 1)
  float signedUnit() {
    return unit() * 2.0f - 1.0f;
  }

  int rangeInt(int a, int b) { // inclusive
    if (b <= a)
      return a;
    return a + (int)(nextU64() % (uint64_t)(b - a + 1));
  }

  bool chance(float p) {
    return unit() < p;
  }

  // Uniform point in the unit disc.
  Vec2F inDisc() {
    while (true) {
      Vec2F v(signedUnit(), signedUnit());
      if (v.magnitudeSquared() <= 1.0f)
        return v;
    }
  }

  // Approximate standard normal (sum of 4 uniforms, cheap and bounded).
  float gaussian() {
    return (unit() + unit() + unit() + unit() - 2.0f) * 1.7320508f;
  }

  uint64_t state() const { return m_state; }

private:
  uint64_t m_state;
};

}
