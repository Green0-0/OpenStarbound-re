-- Re-weapon rack of the arsenal sandbox (server side container script).
-- Fills itself at runtime with every item whose config has a "reWeapon" object and whose
-- reWeapon.category matches this rack's kind (object parameter sandboxLockerKind:
-- melee | staff | gun | other). "other" takes every re-weapon with an unknown category.
-- Nothing is hardcoded: new re-weapons show up as soon as their .activeitem exists.
-- Refills when found completely empty (config refillWhenEmpty).

local FILES_PER_TICK = 80
local KNOWN = { melee = true, staff = true, gun = true }

function init()
  self.kind = config.getParameter("sandboxLockerKind", "melee")
  self.refill = config.getParameter("refillWhenEmpty", true)
  self.size = world.containerSize(entity.id()) or 64
  self.checkTimer = 1
  message.setHandler("sandboxLockerRefill", function() startBuild() return true end)
  if not storage.filled then
    startBuild()
  end
end

function update(dt)
  if self.job then
    stepBuild()
    return
  end
  self.checkTimer = self.checkTimer - dt
  if self.checkTimer <= 0 then
    self.checkTimer = 2
    if self.refill and storage.filled and isEmpty() then
      startBuild()
    end
  end
end

function isEmpty()
  local items = world.containerItems(entity.id())
  if not items then return false end
  for _, v in pairs(items) do
    if v then return false end
  end
  return true
end

function startBuild()
  local files = {}
  local ok, list = pcall(root.assetsByExtension, "activeitem")
  if ok and type(list) == "table" then
    for k, v in pairs(list) do
      files[#files + 1] = type(v) == "string" and v or k
    end
  end
  table.sort(files)
  self.job = { files = files, index = 1, entries = {} }
end

function stepBuild()
  local job = self.job
  local last = math.min(#job.files, job.index + FILES_PER_TICK - 1)
  for i = job.index, last do
    local ok, cfg = pcall(root.assetJson, job.files[i])
    if ok and type(cfg) == "table" and type(cfg.itemName) == "string" and type(cfg.reWeapon) == "table" then
      local category = tostring(cfg.reWeapon.category or "other")
      if not KNOWN[category] then category = "other" end
      if category == self.kind then
        job.entries[#job.entries + 1] = { name = cfg.itemName, ref = cfg.itemName:find("^re_ref_") ~= nil }
      end
    end
  end
  job.index = last + 1
  if job.index > #job.files then
    -- test weapons first, the reference weapons last
    table.sort(job.entries, function(a, b)
      if a.ref ~= b.ref then return b.ref end
      return a.name < b.name
    end)
    fill(job.entries)
    self.job = nil
    storage.filled = true
  end
end

function fill(entries)
  local added = 0
  for i, e in ipairs(entries) do
    if i > self.size then break end
    local ok, leftover = pcall(world.containerAddItems, entity.id(), { name = e.name, count = 1, parameters = jobject() })
    if ok and not leftover then added = added + 1 end
  end
  sb.logInfo("[sandbox] re-weapon rack '%s' filled with %s/%s items", self.kind, added, #entries)
end
