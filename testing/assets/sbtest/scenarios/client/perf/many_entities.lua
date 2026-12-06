--! tier: client
--! tags: perf, monster
--! description: Frame time and update cost with many monsters on screen
--! timeout: 2400
--! slow: true

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  local p = c.position()

  -- Baseline: empty arena.
  c.perfReset()
  t.wait(180)
  local base = c.perf()
  t.metric("empty_frame_ms_mean", base.frameMs.mean)
  t.metric("empty_update_cpu_ms_mean", base.updateCpuMs.mean)
  t.metric("empty_render_cpu_ms_mean", base.renderCpuMs.mean)

  local count = t.param("count", 40)
  local ids = {}
  for i = 1, count do
    local x = p[1] - 30 + (i % 20) * 3
    local y = p[2] + 2 + math.floor(i / 20) * 4
    local id = t.world.spawnMonster(t.param("monster", "gleap"), { x, y }, { level = 1, aggressive = false })
    ids[#ids + 1] = id
  end
  t.waitUntil(function()
    local n = 0
    for _, id in ipairs(ids) do if world.entityExists(id) then n = n + 1 end end
    return n >= count * 0.9
  end, 300, "monsters_replicated")
  t.wait(60)

  c.perfReset()
  t.wait(t.param("ticks", 300))
  local perf = c.perf()
  t.log("perf", perf)
  t.metric("entities", count)
  t.metric("frame_ms_mean", perf.frameMs.mean)
  t.metric("frame_ms_p95", perf.frameMs.p95)
  t.metric("frame_ms_max", perf.frameMs.max)
  t.metric("update_cpu_ms_mean", perf.updateCpuMs.mean)
  t.metric("update_cpu_ms_p95", perf.updateCpuMs.p95)
  t.metric("render_cpu_ms_mean", perf.renderCpuMs.mean)
  t.metric("render_cpu_ms_p95", perf.renderCpuMs.p95)
  t.metric("avg_render_fps", perf.avgRenderFps)
  t.metric("avg_update_rate", perf.avgUpdateRate)
  t.gt(perf.avgRenderFps, 20, "render_fps_above_20")
  t.gt(perf.avgUpdateRate, 50, "update_rate_near_60")
  c.screenshot("many_entities", { settle = 1 })
end
