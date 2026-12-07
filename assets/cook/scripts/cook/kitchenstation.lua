-- kitchenstation.lua (owner K1): appended to scripted cooking stations whose own script answers
-- onInteraction with the vanilla crafting window (FU's upgradeable wooden cooking table).
-- Loaded after that script, so this onInteraction wins: it opens the kitchen pane described by
-- the object's (patched) interactData. The station's tier does not matter for cooking.

function onInteraction(args)
  local data = config.getParameter("interactData")
  if type(data) ~= "table" or not data.baseConfig then
    data = { baseConfig = "/interface/cook/kitchen.config", station = "kitchen" }
  end
  return { "ScriptPane", data }
end
