-- Test-only status primary script, appended after /stats/monster_primary.lua by
-- the scenarios that need it (spawn parameter statusSettings.primaryScriptSources).
-- TARGET side: records every DamageRequest the entity receives and copies its
--   sourceData plus two extra keys into the returned notifications.
-- SOURCE side: records what status.inflictedDamageSince() reports.
-- Results go to world properties so the scenario (a world script) can read them:
--   sbtest.probe.requests.<entityId>   list of damage requests received
--   sbtest.probe.inflicted.<entityId>  list of notifications for damage dealt

local baseApplyDamageRequest = applyDamageRequest
local baseUpdate = update

local requests = {}
local inflicted = {}
local inflictedStep = nil

function applyDamageRequest(damageRequest)
  -- append to the world property (not a local list) so a scenario can clear the record
  local key = "sbtest.probe.requests." .. entity.id()
  requests = world.getProperty(key) or {}
  requests[#requests + 1] = damageRequest
  world.setProperty(key, requests)

  local notifications = baseApplyDamageRequest and baseApplyDamageRequest(damageRequest) or {}
  for _, notification in ipairs(notifications) do
    notification.sourceData = damageRequest.sourceData
    notification.sbtestExtra = 42
    notification.sbtestNested = { kind = "probe", values = {1, 2, 3} }
  end
  return notifications
end

function update(dt)
  if baseUpdate then baseUpdate(dt) end

  local notifications
  notifications, inflictedStep = status.inflictedDamageSince(inflictedStep)
  if #notifications > 0 then
    inflicted = world.getProperty("sbtest.probe.inflicted." .. entity.id()) or {}
    for _, notification in ipairs(notifications) do
      inflicted[#inflicted + 1] = notification
    end
    world.setProperty("sbtest.probe.inflicted." .. entity.id(), inflicted)
  end
end
