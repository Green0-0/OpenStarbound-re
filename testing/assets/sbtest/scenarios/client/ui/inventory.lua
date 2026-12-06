--! tier: client
--! tags: ui, smoke
--! description: Opens the inventory with its key bind (I), screenshots it, closes it with Esc; also crafting and codex
--! timeout: 1200

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  t.require(not c.isOpen("inventory"), "inventory_closed_initially")

  -- Real input path: the InterfaceInventory bind.
  c.pressBind("InterfaceInventory")
  t.wait(10)
  t.require(c.isOpen("inventory"), "inventory_opened_by_key")
  local shot = c.screenshot("inventory_open")
  c.checkNotBlank(shot, "inventory_shot_not_blank")

  c.pressBind("GuiClose")
  t.wait(10)
  t.check(not c.isOpen("inventory"), "inventory_closed_by_esc")

  -- Crafting (C) and codex (L) via binds; direct open/close as fallback API.
  c.pressBind("InterfaceCrafting")
  t.wait(10)
  t.check(c.isOpen("crafting"), "crafting_opened_by_key")
  c.screenshot("crafting_open")
  c.close("crafting")
  t.check(not c.isOpen("crafting"), "crafting_closed")

  c.open("codex")
  t.check(c.isOpen("codex"), "codex_opened")
  c.screenshot("codex_open")
  c.close("codex")
  t.check(not c.isOpen("codex"), "codex_closed")
end
