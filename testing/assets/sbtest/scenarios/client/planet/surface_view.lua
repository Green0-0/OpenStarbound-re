--! tier: client
--! tags: planet, worldgen
--! description: Beams down to a fixed vanilla garden planet (celestial coordinate), freezes midday, screenshots the surface
--! timeout: 1800
--! wallTimeout: 240

-- 26:16:87776806:5 is "Ruchbah Formation III", a garden planet in the vanilla
-- universe (see /sbtest/fixtures/client_planets.json). Override with
-- --param-less config world {type="planet", planetType="desert"} etc.
scenario = {
  world = { type = "celestial", coordinate = "26:16:87776806:5", timeOfDay = 0.25, weather = false,
            -- fixed arrival point on the surface (otherwise random per run)
            spawnPoint = { 451, 680 } }
}

function scenario.run(t)
  local c = t.client
  local info = c.worldInfo()
  t.require(info ~= nil, "in_world")
  t.check(string.find(info.id, "CelestialWorld:26:16:87776806:5", 1, true) ~= nil, "on_target_planet", info.id)
  c.waitGrounded(900)
  t.log("player", c.player())
  -- Pin the camera: the player lands a pixel or two differently each run, and a
  -- player-following camera would shift the whole frame.
  c.setCamera({ 451, 684 })
  t.wait(60) -- lighting and chunk settle
  t.metric("time_of_day_fraction", info.timeOfDay / info.dayLength)
  local shot = c.screenshot("surface")
  c.checkNotBlank(shot, "surface_not_blank")
  c.screenshot("surface_noui", { ui = false })
  local info2 = c.worldInfo()
  t.near(info2.timeOfDay, info.timeOfDay, 1.0, "time_of_day_frozen")
end
