-- sbtest client helpers: t.client.* (and the t.world proxy) for the client tier.
-- Contract: testing/DESIGN.md sections 3/4, full reference in testing/docs/client.md.
--
-- Everything here talks to the C++ host through the `testing` callback table.
-- Functions that "take time" (press, move, screenshot, ...) yield the scenario
-- coroutine via t.wait, so call them only from inside scenario.run.
--
-- Input timing: events queued with testing.input are delivered at the start
-- of the next client tick through ClientApplication::processInput, the same
-- path SDL events take, so key binds, the GUI and player controls react
-- exactly as for a real player.

sbtestClient = sbtestClient or {}

local PANE_ALIASES = {
  inventory = "Inventory",
  crafting = "CraftingPlain",
  codex = "Codex",
  quests = "QuestLog",
  questlog = "QuestLog",
  tech = "Tech",
  escape = "EscapeDialog",
  menu = "EscapeDialog",
  options = "Options",
  songbook = "Songbook",
  collections = "Collections",
  ai = "Ai",
  chat = "Chat"
}

local DIRECTION_BINDS = {
  left = "PlayerLeft", right = "PlayerRight", up = "PlayerUp", down = "PlayerDown"
}

local function vec(v)
  return { v[1], v[2] }
end

function sbtestClient.make(core)
  local c = {}
  local function T() return core.t end

  -- -------------------------------------------------------------- timing
  -- One client update per tick; renders happen between updates, so waiting N
  -- ticks also waits about N frames at 60 fps.
  function c.waitFrames(n) T().wait(n or 1) end
  function c.waitTicks(n) T().wait(n or 1) end

  -- -------------------------------------------------------------- keys
  local function keyEvent(kind, key, mods)
    testing.input({ type = kind, key = key, mods = mods or jarray() })
  end

  function c.hold(key, mods) keyEvent("keydown", key, mods) end
  function c.release(key) keyEvent("keyup", key) end

  -- press: key down, wait `ticks` (default 2), key up, wait one tick.
  function c.press(key, ticks, mods)
    c.hold(key, mods)
    T().wait(ticks or 2)
    c.release(key)
    T().wait(1)
  end
  c.key = c.press

  -- Bind actions (InterfaceAction names such as "PlayerJump", "InterfaceInventory").
  function c.bindKey(action)
    local binds = testing.bindKeys(action) or {}
    for _, b in ipairs(binds) do
      if b.type == "key" then return b.value, b.mods end
    end
    error("action '" .. tostring(action) .. "' has no key binding", 2)
  end

  function c.holdBind(action)
    local key, mods = c.bindKey(action)
    c.hold(key, mods)
    return key
  end

  function c.releaseBind(action)
    local key = c.bindKey(action)
    c.release(key)
  end

  function c.pressBind(action, ticks)
    local key, mods = c.bindKey(action)
    c.press(key, ticks, mods)
  end

  function c.releaseAll()
    testing.releaseAll()
    T().wait(1)
  end

  -- -------------------------------------------------------------- movement
  -- move("left"|"right"|"up"|"down", ticks): hold the bind for N ticks.
  function c.move(direction, ticks)
    local action = DIRECTION_BINDS[direction] or direction
    c.holdBind(action)
    T().wait(ticks or 1)
    c.releaseBind(action)
    T().wait(1)
  end

  function c.jump(ticks)
    c.holdBind("PlayerJump")
    T().wait(ticks or 1)
    c.releaseBind("PlayerJump")
    T().wait(1)
  end

  function c.crouch(ticks)
    c.move("down", ticks)
  end

  -- Controller left stick (requires controllerInput, which test mode enables).
  function c.stick(x, y)
    testing.input({ { type = "axis", axis = "LeftX", value = x or 0 }, { type = "axis", axis = "LeftY", value = y or 0 } })
  end

  -- -------------------------------------------------------------- mouse
  -- Positions: {world = {x, y}} in world tiles, or {screen = {x, y}} in
  -- screenshot pixel coordinates (origin top left). A bare {x, y} is world.
  local function pointer(pos)
    if pos == nil then return {} end
    if pos.world or pos.screen then return pos end
    return { world = vec(pos) }
  end

  local function withType(kind, pos, extra)
    local e = pointer(pos)
    local ev = { type = kind, world = e.world, screen = e.screen }
    for k, v in pairs(extra or {}) do ev[k] = v end
    return ev
  end

  function c.mouseMove(pos)
    testing.input(withType("mousemove", pos))
  end

  -- Keep the cursor (and so the player's aim) on a world position every tick,
  -- even while the camera moves. aimAt(nil) clears it.
  function c.aimAt(worldPos)
    if worldPos == nil then
      testing.input({ type = "aim", clear = true })
    else
      testing.input({ type = "aim", world = vec(worldPos) })
    end
  end

  function c.mouseDown(button, pos) testing.input(withType("mousedown", pos, { button = button or "left" })) end
  function c.mouseUp(button, pos) testing.input(withType("mouseup", pos, { button = button or "left" })) end

  function c.click(button, pos, ticks)
    if pos then c.mouseMove(pos) end
    c.mouseDown(button, pos)
    T().wait(ticks or 2)
    c.mouseUp(button, pos)
    T().wait(1)
  end

  -- Use the held item: which = "primary" (left mouse) or "alt" (right mouse).
  function c.useItem(which, ticks, aimPos)
    if aimPos then c.aimAt(aimPos) T().wait(1) end
    local button = (which == "alt") and "right" or "left"
    c.mouseDown(button)
    T().wait(ticks or 2)
    c.mouseUp(button)
    T().wait(1)
  end

  function c.scroll(direction, pos)
    testing.input(withType("wheel", pos, { direction = direction or "up" }))
  end

  function c.text(str) testing.input({ type = "text", text = str }) end

  -- -------------------------------------------------------------- items
  -- equip(itemDescriptor, barIndex=0): put an item in the bags, link it to the
  -- action bar slot and select it (so it is in the player's hand).
  function c.equip(item, barIndex)
    if type(item) == "string" then item = { name = item, count = 1, parameters = jobject() } end
    local r = testing.equip(item, barIndex)
    T().wait(2)
    return r
  end

  -- -------------------------------------------------------------- interfaces
  local function paneName(name)
    return PANE_ALIASES[string.lower(name)] or name
  end

  function c.open(name) local r = testing.pane(paneName(name), "open") T().wait(2) return r end
  function c.close(name) local r = not testing.pane(paneName(name), "close") T().wait(2) return r end
  function c.toggle(name) local r = testing.pane(paneName(name), "toggle") T().wait(2) return r end
  function c.isOpen(name) return testing.pane(paneName(name), "query") end
  -- Close all regular/modal windows (not the HUD), e.g. mod welcome popups.
  function c.closeWindows() testing.closeWindows() T().wait(2) end
  function c.setHudVisible(visible) testing.setHudVisible(visible ~= false) end

  -- -------------------------------------------------------------- camera
  function c.camera() return testing.camera() end
  function c.cameraPosition() return testing.camera().position end
  function c.zoom() return testing.camera().zoom end
  function c.setZoom(z) testing.setZoom(z) end
  -- Lock the camera on a world position (nil unlocks and follows the player again).
  function c.setCamera(pos) testing.setCamera(pos and vec(pos) or nil) end
  function c.worldToScreen(pos) return testing.worldToScreen(vec(pos)) end
  function c.screenToWorld(pos) return testing.screenToWorld(vec(pos)) end

  -- -------------------------------------------------------------- player state
  function c.player() return testing.playerState() end
  function c.position() return testing.playerState().position end
  function c.velocity() return testing.playerState().velocity end
  function c.health() local p = testing.playerState() return p.health, p.maxHealth end
  function c.energy() local p = testing.playerState() return p.energy, p.maxEnergy end
  function c.playerId() return testing.playerState().id end
  function c.onGround() return testing.playerState().onGround end

  -- Wait until the player stands still on the ground (or timeout); returns bool.
  function c.waitGrounded(timeoutTicks)
    return T().waitUntil(function()
      local p = testing.playerState()
      -- grounded actors keep a small downward velocity from gravity contact
      return p.onGround and math.abs(p.velocity[1]) < 0.05 and math.abs(p.velocity[2]) < 3
    end, timeoutTicks or 300, "player_grounded")
  end

  function c.worldInfo() return testing.worldInfo() end

  -- -------------------------------------------------------------- perf
  function c.perf() return testing.perf() end
  function c.perfReset() testing.perfReset() end

  -- -------------------------------------------------------------- screenshots
  -- screenshot(name, opts) -> info table {ok, path, width, height, mean, darkFraction, colors}
  -- opts:
  --   ui = false        capture the world only (before any interface is drawn)
  --   hideHud = true    hide HUD panes (action bar, status, ...) for this shot
  --   settle = N        wait N ticks before capturing (default 2)
  --   stable = true     first wait until the player is grounded and still
  --   dir = "shots"     subdirectory of outDir
  -- The PNG is registered as a "screenshot" artifact named `name`.
  function c.screenshot(name, opts)
    opts = opts or {}
    local t = T()
    name = name or ("shot" .. t.tick())
    if opts.stable then c.waitGrounded(opts.stableTimeout or 300) end
    local hid = false
    if opts.hideHud then c.setHudVisible(false) hid = true end
    t.wait(math.max(1, opts.settle or 2))
    local rel = (opts.dir or "shots") .. "/" .. name .. ".png"
    local id = testing.screenshot(rel, { ui = opts.ui ~= false, name = name })
    local result = nil
    for _ = 1, 120 do
      t.wait(1)
      result = testing.screenshotResult(id)
      if result then break end
    end
    if hid then c.setHudVisible(true) end
    if not result then
      t.check(false, "screenshot_" .. name, "screenshot was never captured (no frame rendered?)")
      return { ok = false }
    end
    if result.ok then
      t.artifact("screenshot", name, result.path)
    else
      t.check(false, "screenshot_" .. name, result.error)
    end
    return result
  end

  -- Asserts a screenshot is not blank: few dark pixels and some color variety.
  function c.checkNotBlank(shot, name)
    local t = T()
    name = name or ("shot_not_blank_" .. tostring(shot and shot.name))
    if not (shot and shot.ok) then return t.check(false, name, "no screenshot") end
    local ok = shot.darkFraction < 0.9 and shot.colors > 50
    return t.check(ok, name, string.format("darkFraction=%.3f colors=%d", shot.darkFraction, shot.colors))
  end

  return c
end

-- t.world proxy: any t.world.<name>(...) runs sbtestWorld[name](...) inside the
-- player's current server world (see client_world_bridge.lua). Calls are
-- synchronous: the result is returned immediately, no ticks pass. Entities
-- created server-side reach the client a tick or two later.
function sbtestClient.makeWorldProxy()
  return setmetatable({}, {
    __index = function(_, name)
      return function(...)
        local packed = table.pack(...)
        local args = jarray()
        for i = 1, packed.n do args[i] = packed[i] end
        local r = testing.worldCall(name, { args = args, n = packed.n })
        if not r or not r.ok then
          error("t.world." .. tostring(name) .. " failed: " .. tostring(r and r.error or "no result"), 2)
        end
        return table.unpack(r.results or {}, 1, r.n or 0)
      end
    end
  })
end
