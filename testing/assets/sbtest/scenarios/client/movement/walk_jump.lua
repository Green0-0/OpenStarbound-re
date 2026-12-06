--! tier: client
--! tags: movement, smoke
--! description: Real key input (A/D/Space through the bind system) moves the player: walk distance and jump height
--! timeout: 1200

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded_at_start")
  local start = c.position()

  -- Walk right for 60 ticks (1 s) holding the PlayerRight bind (D).
  c.holdBind("PlayerRight")
  t.wait(60)
  c.releaseBind("PlayerRight")
  c.waitGrounded(120)
  local afterRight = c.position()
  local dxRight = afterRight[1] - start[1]
  t.metric("walk_right_1s", dxRight)
  t.between(dxRight, 6, 20, "walked_right")
  t.near(afterRight[2], start[2], 0.6, "stayed_on_floor")

  -- Walk left for 30 ticks.
  c.move("left", 30)
  c.waitGrounded(120)
  local dxLeft = c.position()[1] - afterRight[1]
  t.metric("walk_left_0_5s", dxLeft)
  t.lt(dxLeft, -3, "walked_left")

  -- Jump: hold the jump bind for 40 ticks and track the peak height.
  local base = c.position()
  local peak, airborne = base[2], false
  c.holdBind("PlayerJump")
  for i = 1, 90 do
    t.wait(1)
    if i == 40 then c.releaseBind("PlayerJump") end
    local p = c.player()
    if not p.onGround then airborne = true end
    peak = math.max(peak, p.position[2])
  end
  c.waitGrounded(200)
  local jumpHeight = peak - base[2]
  t.metric("jump_height", jumpHeight)
  t.check(airborne, "left_ground")
  t.between(jumpHeight, 2, 15, "jump_height_plausible")
  t.near(c.position()[2], base[2], 0.6, "landed_back")

  -- Short tap jump should be lower than the held jump.
  local base2 = c.position()
  local peak2 = base2[2]
  c.press("Space", 3)
  for _ = 1, 60 do
    t.wait(1)
    peak2 = math.max(peak2, c.position()[2])
  end
  t.metric("tap_jump_height", peak2 - base2[2])
  t.lt(peak2 - base2[2], jumpHeight, "tap_jump_lower_than_held")
end
