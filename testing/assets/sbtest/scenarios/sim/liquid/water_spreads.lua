--! tier: sim
--! tags: liquid, physics
--! description: Water placed in a walled basin spreads out horizontally, settles and is roughly conserved
--! timeout: 2400

scenario = {
  world = { type = "arena", size = {200, 120}, floor = 40 }
}

function scenario.run(t)
  -- basin: floor at y=40, walls at x=90 and x=111, 20 tiles wide inside
  t.world.fillRect({89, 40, 91, 50}, "foreground", "cobblestone")
  t.world.fillRect({110, 40, 112, 50}, "foreground", "cobblestone")
  -- background wall behind the basin: liquid over open background drains away
  t.world.fillRect({89, 40, 112, 50}, "background", "cobblestone")
  t.world.keepAlive({80, 30, 120, 60})
  -- a 2x5 column of water at the left side of the basin
  for x = 91, 92 do
    for y = 40, 44 do t.world.setLiquid({x, y}, "water", 1) end
  end
  t.wait(2)
  local rect = {91, 40, 110, 50}
  local initial = t.world.liquidAmount(rect, "water")
  t.log("initial water", initial)
  t.gt(initial, 9, "water_placed")

  t.waitSeconds(t.param("settle_seconds", 20))
  local final = t.world.liquidAmount(rect, "water")
  t.metric("water_initial", initial)
  t.metric("water_final", final)
  -- spread: the far right of the basin has water now
  local far = t.world.liquidAt({108.5, 40.5})
  t.check(far ~= nil and far[2] > 0.05, "water_reached_far_side", far and far[2] or "none")
  -- settled: the top of the original column drained
  local top = t.world.liquidAt({91.5, 44.5})
  t.check(top == nil or top[2] < 0.5, "column_drained", top and top[2] or "none")
  t.between(final, initial * 0.8, initial * 1.05, "water_roughly_conserved")
end
