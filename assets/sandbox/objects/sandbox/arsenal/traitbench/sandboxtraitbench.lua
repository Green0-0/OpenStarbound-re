-- Trait bench of the arsenal sandbox (server side). Opens the trait bench pane that the
-- re-combat content provides at a stable path; if that pane does not exist (yet), it says so
-- instead of sending the client a broken ScriptPane.

function init()
  self.pane = config.getParameter("benchPane", "/interface/re/traitbench/traitbench.config")
  object.setInteractive(true)
end

local function paneExists()
  local ok, cfg = pcall(root.assetJson, self.pane)
  return ok and type(cfg) == "table"
end

function onInteraction(args)
  if paneExists() then
    return { "ScriptPane", self.pane }
  end
  object.say("Trait bench UI is not installed (" .. self.pane .. "). Use the Trait Editor next to me.")
  return nil
end

function update(dt)
end
