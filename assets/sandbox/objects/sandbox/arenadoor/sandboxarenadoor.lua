-- Sandbox arena airlock door (server side).
-- * Only players can open it (interaction). There is deliberately NO "openDoor" message handler,
--   so NPC door-opening behaviour does nothing; while closed its spaces are
--   metamaterial:lockedDoor, which NPC pathing treats as a wall.
-- * Interlocked with the other sandboxarenadoor within partnerSearchRadius: a door refuses to
--   open while its partner is open, so room 1 and the arena are never directly connected.
-- * The armory-side door also refuses to open while a monster/NPC is inside the vestibule.
-- * Auto-closes after autoCloseTime once no player stands in the doorway.

function init()
  self.side = config.getParameter("sandboxDoorSide", "armory")
  self.autoCloseTime = config.getParameter("autoCloseTime", 2.0)
  self.searchRadius = config.getParameter("partnerSearchRadius", 12)
  self.timer = 0
  storage.open = false
  setDirection(object.direction())
  applyState(false)
  object.setInteractive(true)
end

function update(dt)
  if storage.open then
    self.timer = self.timer - dt
    if self.timer <= 0 and not playerInDoorway() then
      closeDoor()
    end
  end
end

function onInteraction(args)
  if storage.open then
    closeDoor()
    return
  end
  if partnerOpen() or (self.side == "armory" and hostileInVestibule()) then
    animator.playSound("locked")
    return
  end
  openDoor(args and args.source and args.source[1])
end

-- called by the partner door through world.callScriptedEntity
function sandboxDoorIsOpen()
  return storage.open == true
end

function partners()
  return world.objectQuery(object.position(), self.searchRadius, {
    name = "sandboxarenadoor",
    withoutEntityId = entity.id()
  })
end

function partnerOpen()
  for _, id in ipairs(partners()) do
    local ok, open = pcall(world.callScriptedEntity, id, "sandboxDoorIsOpen")
    if ok and open then return true end
  end
  return false
end

function hostileInVestibule()
  local pos = object.position()
  local minX, maxX = pos[1], pos[1]
  for _, id in ipairs(partners()) do
    local p = world.entityPosition(id)
    if p then
      minX = math.min(minX, p[1])
      maxX = math.max(maxX, p[1])
    end
  end
  local found = world.entityQuery({minX, pos[2]}, {maxX + 1, pos[2] + 5}, {
    includedTypes = {"monster", "npc"},
    boundMode = "CollisionArea"
  })
  return #found > 0
end

function playerInDoorway()
  local pos = object.position()
  local found = world.entityQuery({pos[1] - 0.5, pos[2]}, {pos[1] + 1.5, pos[2] + 5}, {
    includedTypes = {"player"},
    boundMode = "CollisionArea"
  })
  return #found > 0
end

function setDirection(direction)
  animator.setGlobalTag("doorDirection", direction < 0 and "Left" or "Right")
end

function applyState(open)
  local spaces = {}
  if not open then
    for _, space in ipairs(object.spaces()) do
      table.insert(spaces, {space, "metamaterial:lockedDoor"})
    end
  end
  object.setMaterialSpaces(spaces)
end

function openDoor(direction)
  storage.open = true
  self.timer = self.autoCloseTime
  setDirection((direction == nil or direction * object.direction() < 0) and -1 or 1)
  animator.playSound("open")
  animator.setAnimationState("doorState", "open")
  applyState(true)
end

function closeDoor()
  storage.open = false
  animator.playSound("close")
  animator.setAnimationState("doorState", "closing")
  applyState(false)
end
