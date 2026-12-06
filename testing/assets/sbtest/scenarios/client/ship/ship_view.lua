--! tier: client
--! tags: ship, smoke
--! description: Spawns on the fixture player's own ship and screenshots it
--! timeout: 900

scenario = {
  world = { type = "ship" }
}

function scenario.run(t)
  local info = t.client.worldInfo()
  t.require(info ~= nil, "in_world")
  t.check(string.find(info.id, "ClientShipWorld", 1, true) ~= nil, "on_ship", info.id)
  t.client.waitGrounded(600)
  t.wait(30)
  local shot = t.client.screenshot("ship", { stable = true })
  t.client.checkNotBlank(shot, "ship_not_blank")
  t.client.screenshot("ship_noui", { ui = false })
end
