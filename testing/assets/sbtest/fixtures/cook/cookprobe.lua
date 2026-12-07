-- sbtest_cookprobe status effect: message handlers for the cooking e2e scenarios.
--   sbtestCook.state(stats)       -> { queue, totals, food, maxFood, stats = { name = value }, effects }
--   sbtestCook.setFood(value)     -> sets the food resource (absolute)
--   sbtestCook.setProperty(k, v)  -> status.setStatusProperty
--   sbtestCook.ping()             -> true (probe is alive)

function init()
  message.setHandler("sbtestCook.ping", function() return true end)
  message.setHandler("sbtestCook.state", function(_, _, stats)
    local values = {}
    for _, name in ipairs(stats or {}) do values[name] = status.stat(name) end
    return {
      queue = status.statusProperty("cookQueue"),
      totals = status.statusProperty("cookTotals"),
      food = status.resource("food"),
      maxFood = status.resourceMax("food"),
      stats = values,
      effects = status.activeUniqueStatusEffectSummary and status.activeUniqueStatusEffectSummary() or nil
    }
  end)
  message.setHandler("sbtestCook.setFood", function(_, _, value)
    status.setResource("food", value)
    return status.resource("food")
  end)
  message.setHandler("sbtestCook.setProperty", function(_, _, key, value)
    status.setStatusProperty(key, value)
    return true
  end)
end

function update(dt) end

function uninit() end
