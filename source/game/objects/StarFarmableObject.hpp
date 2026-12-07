#pragma once

#include "StarObject.hpp"

namespace Star {

class FarmableObject : public Object {
public:
  FarmableObject(ObjectConfigConstPtr config, Json const& parameters);

  void init(World* world, EntityId entityId, EntityMode mode, ConnectionId originConnection = ServerConnectionId) override;
  void update(float dt, uint64_t currentStep) override;

  bool damageTiles(List<Vec2I> const& position, Vec2F const& sourcePosition, TileDamage const& tileDamage) override;
  InteractAction interact(InteractRequest const& request) override;

  bool harvest();
  int stage() const;

protected:
  void readStoredData(Json const& diskStore) override;
  Json writeStoredData() const override;

  // cook: tags the object's own item (seed) with this farmable's "cook" parameter.
  Maybe<ItemDescriptor> cookDropItem(ItemDescriptor const& item) const override;

private:
  void enterStage(int newStage);

  // cook: the "cook" tag for item, if its config cookCrop matches this farmable's cookCrop.
  Json cookTagFor(ItemDescriptor const& item) const;
  // cook: a meat tag for item if its config has cookMeat (meat plants), else null.
  Json cookMeatTagFor(ItemDescriptor const& item) const;
  // cook: stage duration multiplier from the parameter cookGrowthMult (default 1).
  float cookGrowthMult() const;

  int m_stage;
  int m_stageAlt;
  double m_stageEnterTime;
  double m_nextStageTime;

  SlidingWindow m_immersion;
  float m_minImmersion;
  float m_maxImmersion;

  bool m_consumeSoilMoisture;

  JsonArray m_stages;
  bool m_finalStage;

  // cook: cookHarvestLuck of the player harvesting via interact(), only set during that call.
  float m_cookHarvestLuck = 0.0f;
};

}
