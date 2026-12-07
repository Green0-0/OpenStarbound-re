-- Offline smoke test of the arsenal sandbox Lua (assets/sandbox: debugscenarios/arsenal,
-- objects/sandbox/arsenal, the dummies, the lab status effect) under plain lua / lua5.4.
-- No game needed: tiny mocks of the engine tables, enough to execute every script's init and
-- a few hundred updates and to check the statistics / formatting / UI logic.
--
--   cd testing/tools/sandbox_mock && python3 conv.py && lua t_arsenal.lua
--
-- conv.py exports the JSON the scripts read (layout, trait files, a few configs) to
-- assets.lua. Prints "ok ..." / "FAIL ..." lines and exits non-zero on any failure.
-- This proves logic, not engine behaviour: the sim / client scenarios remain the real test.

local HERE = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local REPO = HERE .. "/../../.."
local SOURCES = { REPO .. "/assets/sandbox", REPO .. "/assets/re" }
local ASSETS = dofile(HERE .. "/assets.lua")

local failures, passes = 0, 0
local function check(cond, name, detail)
  if cond then
    passes = passes + 1
    print("ok   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. (detail ~= nil and ("  (" .. tostring(detail) .. ")") or ""))
  end
end

local function findFile(path)
  for _, src in ipairs(SOURCES) do
    local f = io.open(src .. path, "r")
    if f then f:close() return src .. path end
  end
  return nil
end

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deepcopy(x) end
  return out
end

-- ------------------------------------------------------------------ shared fake world
local World = { time = 0, properties = {}, entities = {}, messages = {}, nextId = 100 }

local function promise(ok, value)
  return {
    finished = function() return true end, succeeded = function() return ok end,
    result = function() return value end, error = function() return ok and nil or tostring(value) end
  }
end

local function newEnv(extra)
  local env = {}
  local loaded = {}
  for _, k in ipairs({ "pairs", "ipairs", "type", "tostring", "tonumber", "select", "pcall", "error", "assert", "next",
      "string", "table", "math", "print", "setmetatable", "getmetatable", "rawget", "rawset", "unpack" }) do
    env[k] = _G[k]
  end
  env._ENV = env
  env.self = {}
  env.storage = {}
  env.jobject = function() return {} end
  env.jarray = function() return {} end
  env.require = function(path)
    if loaded[path] then return end
    loaded[path] = true
    local file = findFile(path)
    if not file then error("mock require: no such asset " .. path) end
    local chunk = assert(loadfile(file, "t", env))
    chunk()
  end
  env.sb = {
    logInfo = function() end, logWarn = function(fmt, ...) print("     [warn] " .. string.format(fmt, ...)) end,
    logError = function(fmt, ...) print("     [error] " .. string.format(fmt, ...)) end,
    printJson = function(v) return tostring(v) end
  }
  env.root = {
    assetJson = function(path)
      local base, query = path:match("^([^:]+):(.+)$")
      local v = ASSETS[base or path]
      if v == nil then error("mock assetJson: " .. path) end
      v = deepcopy(v)
      if query then v = v[query] end
      return v
    end,
    assetsByExtension = function(ext)
      local out = {}
      for path in pairs(ASSETS) do
        if path:sub(-#ext - 1) == "." .. ext then out[#out + 1] = path end
      end
      table.sort(out)
      return out
    end,
    itemConfig = function(desc)
      local name = type(desc) == "table" and desc.name or desc
      for path, cfg in pairs(ASSETS) do
        if type(cfg) == "table" and cfg.itemName == name then
          return { config = deepcopy(cfg), parameters = type(desc) == "table" and deepcopy(desc.parameters or {}) or {}, directory = path }
        end
      end
      return nil
    end,
    evalFunction = function() return 1 end
  }
  env.world = {
    time = function() return World.time end,
    setProperty = function(k, v) World.properties[k] = deepcopy(v) end,
    getProperty = function(k, d) local v = World.properties[k] if v == nil then return d end return deepcopy(v) end,
    entityExists = function(id) return World.entities[id] ~= nil end,
    entityQuery = function() return {} end,
    objectQuery = function() return {} end,
    entityName = function(id) return World.entities[id] and World.entities[id].name end,
    entityPosition = function(id) return World.entities[id] and World.entities[id].position or { 0, 0 } end,
    callScriptedEntity = function(id, fn, ...)
      local e = World.entities[id]
      if not e or not e.env then error("no scripted entity " .. tostring(id)) end
      local f = e.env
      for part in fn:gmatch("[^.]+") do f = f[part] end
      return f(...)
    end,
    sendEntityMessage = function(id, name, ...)
      World.messages[#World.messages + 1] = { id = id, name = name, args = { ... } }
      local e = World.entities[id]
      local h = e and e.handlers and e.handlers[name]
      if not h then return promise(false, "no handler") end
      return promise(true, h(name, true, ...))
    end,
    spawnMonster = function(kind, pos, params)
      World.nextId = World.nextId + 1
      World.entities[World.nextId] = { name = kind, position = pos, params = params }
      World.lastSpawn = { kind = "monster", type = kind, id = World.nextId, params = params, position = pos }
      return World.nextId
    end,
    spawnNpc = function(pos, species, kind, level, seed, params)
      World.nextId = World.nextId + 1
      World.entities[World.nextId] = { name = kind, position = pos, params = params }
      World.lastSpawn = { kind = "npc", type = kind, id = World.nextId, params = params, position = pos }
      return World.nextId
    end,
    spawnProjectile = function(kind, pos, source, dir, track, params)
      World.lastProjectile = { type = kind, position = pos, params = params }
      return 1
    end,
    containerSize = function() return 64 end,
    containerItems = function() return {} end,
    containerAddItems = function(id, item) World.added = World.added or {} table.insert(World.added, item) return nil end
  }
  for k, v in pairs(extra or {}) do env[k] = v end
  return env
end

local function run(env, path)
  local file = assert(findFile(path), "missing " .. path)
  local chunk, err = loadfile(file, "t", env)
  if not chunk then error(err) end
  chunk()
end

local function configTable(params)
  return { getParameter = function(name, default) local v = params[name] if v == nil then return default end return deepcopy(v) end }
end

-- ------------------------------------------------------------------ 1. dummy stand
do
  local tags = {}
  local handlers = {}
  local env = newEnv({
    config = configTable({ dummyId = "d10", dummyLabel = "10 tiles", dpsWindow = 5.0, boardOffset = { 0, 2.75 } }),
    object = { position = function() return { 50, 300 } end, setInteractive = function() end, direction = function() return 1 end },
    entity = { id = function() return 7 end },
    message = { setHandler = function(name, fn) handlers[name] = fn end },
    animator = {
      setGlobalTag = function(k, v) tags[k] = v end, resetTransformationGroup = function() end,
      translateTransformationGroup = function(g, o) tags._offset = o end
    }
  })
  run(env, "/objects/sandbox/arsenal/dummystand/sandboxdummystand.lua")
  World.entities[7] = { name = "sandboxdummystand", env = env, handlers = handlers }
  env.init()
  check(World.properties["sandboxArsenal"] == true, "stand marks the world")
  check(tags._offset and tags._offset[2] == 2.75, "stand applies boardOffset")
  check(tags.l1c6 == "dash" and tags.l1c1 == "blank", "empty board shows a dash", tags.l1c6)

  for _ = 1, 10 do World.time = World.time + 0.1 env.update(0.1) end
  check(World.lastSpawn and World.lastSpawn.type == "sandboxdummy", "stand spawns a monster dummy")
  check(World.lastSpawn.params.sandboxDummy.standId == 7, "dummy knows its stand")
  check(math.abs(World.lastSpawn.position[2] - 301.25) < 1e-6, "monster dummy spawn height")

  check(env.formatNumber(0) == "     -", "format 0", env.formatNumber(0))
  check(env.formatNumber(12.34) == "  12.3", "format 12.34", env.formatNumber(12.34))
  check(env.formatNumber(1234.56) == "1234.6", "format 1234.56", env.formatNumber(1234.56))
  check(env.formatNumber(12345.6) == " 12346", "format 12345.6", env.formatNumber(12345.6))
  check(env.formatNumber(1234567) == " 1235k", "format 1234567", env.formatNumber(1234567))

  env.sandboxDummyHit({ damage = 30, re = true, kind = "basic", element = "fire" })
  env.update(0.1)
  local s = World.properties["sandboxArsenal.dummy.d10"]
  check(s.last == 30 and s.total == 30 and s.hits == 1, "first hit recorded")
  check(math.abs(s.dps - 30) < 1e-6, "single hit dps uses the 1 s floor", s.dps)
  check(s.lastInfo == "basic, fire", "last hit info", s.lastInfo)
  check(tags.l2c3 == "3" and tags.l2c4 == "0" and tags.l2c5 == "dot" and tags.l2c6 == "0", "board shows last hit 30.0")
  for i = 1, 4 do
    World.time = World.time + 0.5
    env.sandboxDummyHit({ damage = 10 })
    env.update(0.1)
  end
  s = World.properties["sandboxArsenal.dummy.d10"]
  check(s.hits == 5 and s.total == 70, "five hits total 70", s.total)
  check(math.abs(s.dps - 70 / 2.0) < 1e-6, "dps = damage / elapsed streak time", s.dps)
  World.time = World.time + 5.5
  env.update(0.1)
  s = World.properties["sandboxArsenal.dummy.d10"]
  check(s.dps == 0, "dps window expires")
  -- best window: 30 + 10 + 10 within the first second
  check(math.abs(s.peak - 50) < 1e-6, "peak kept", s.peak)
  local r = handlers.sandboxDummyReset()
  check(r.hits == 0 and r.peak == 0, "reset message clears")
  env.sandboxDummyDied({})
  check(World.properties["sandboxArsenal.dummy.d10"] ~= nil, "property survives death")

  -- npc flavour
  local env2 = newEnv({
    config = configTable({ dummyId = "npc", dummyKind = "npc", dummyBoss = true }),
    object = { position = function() return { 60, 300 } end, setInteractive = function() end },
    entity = { id = function() return 8 end },
    message = { setHandler = function() end },
    animator = { setGlobalTag = function() end, resetTransformationGroup = function() end, translateTransformationGroup = function() end }
  })
  run(env2, "/objects/sandbox/arsenal/dummystand/sandboxdummystand.lua")
  env2.init()
  for _ = 1, 10 do env2.update(0.1) end
  check(World.lastSpawn.kind == "npc" and World.lastSpawn.type == "sandboxdummynpc", "npc stand spawns an npc")
  check(World.lastSpawn.params.scriptConfig.sandboxDummy.boss == true, "npc dummy config carries the boss flag")
  check(math.abs(World.lastSpawn.position[2] - 302.5) < 1e-6, "npc dummy spawn height")
end

-- ------------------------------------------------------------------ 2. dummy core (monster flavour)
do
  local st = { health = 0, maxHealth = 100, props = {}, effects = {}, notes = {}, step = 0, directives = nil }
  local pos = { 50.5, 301.25 }
  local hits = {}
  World.entities[7].env.sandboxDummyHit = function(info) hits[#hits + 1] = info end
  local died = 0
  World.entities[7].env.sandboxDummyDied = function() died = died + 1 end
  local function makeEnv(cfg)
    return newEnv({
      config = configTable({ sandboxDummy = cfg }),
      script = { setUpdateDelta = function() end },
      monster = setmetatable({}, { __index = function() return function() end end }),
      mcontroller = {
        position = function() return { pos[1], pos[2] } end, onGround = function() return true end,
        setPosition = function(p) pos = { p[1], p[2] } end, setVelocity = function() end
      },
      status = {
        damageTakenSince = function(since)
          local out = {}
          for i = (since or 0) + 1, #st.notes do out[#out + 1] = st.notes[i] end
          return out, #st.notes
        end,
        setPersistentEffects = function(cat, list) st.effects = list
          for _, e in ipairs(list) do if e.stat == "maxHealth" then st.maxHealth = 100 + e.amount end end end,
        setStatusProperty = function(k, v) st.props[k] = v end,
        setResource = function(_, v) st.health = v end,
        setResourcePercentage = function(_, p) st.health = st.maxHealth * p end,
        resourcePercentage = function() return st.health / st.maxHealth end,
        resourcePositive = function() return st.health > 0 end,
        setPrimaryDirectives = function(d) st.directives = d end
      }
    })
  end
  local env = makeEnv({ standId = 7, id = "boss", boss = true, weakness = "fire" })
  run(env, "/monsters/sandbox/dummy/sandboxdummy.lua")
  env.init()
  check(st.maxHealth > 100000 and st.health == st.maxHealth, "dummy gets a huge full health pool")
  check(st.props.reBoss == true, "boss dummy sets the reBoss property")
  local hasBoss, hasWeak, hasGrit = false, false, false
  for _, e in ipairs(st.effects) do
    if e.stat == "reBoss" then hasBoss = true end
    if e.stat == "fireResistance" and e.amount < 0 then hasWeak = true end
    if e.stat == "grit" then hasGrit = true end
  end
  check(hasBoss and hasWeak and hasGrit, "boss / weakness / grit stats")
  check(st.directives ~= nil, "boss dummy is tinted")
  for _ = 1, 40 do env.update(1 / 30) end
  st.notes[#st.notes + 1] = { damageDealt = 50, healthLost = 50, sourceEntityId = 1, sourceData = { re = true, kind = "charged", element = "ice" } }
  st.notes[#st.notes + 1] = { damageDealt = 0, healthLost = 0, negated = true }
  st.health = st.health - 50
  env.damage({})
  check(#hits == 1 and hits[1].damage == 50 and hits[1].kind == "charged" and hits[1].re == true, "hit forwarded to the stand once")
  env.update(1 / 30)
  check(#hits == 1, "no double report")
  pos = { 53, 301.25 }
  env.update(1 / 30)
  check(math.abs(pos[1] - 50.5) < 1e-6, "dummy snaps back home")
  check(st.health < st.maxHealth, "no heal right after a hit")
  for _ = 1, 100 do env.update(1 / 30) end
  check(st.health == st.maxHealth, "heals after the delay")
  check(env.shouldDie() == false, "normal dummy never dies")
  check(env.sandboxDummyId() == "boss", "dummy answers its id")

  st = { health = 0, maxHealth = 100, props = {}, effects = {}, notes = {}, step = 0 }
  local env2 = makeEnv({ standId = 7, id = "fragile", fragile = true })
  run(env2, "/monsters/sandbox/dummy/sandboxdummy.lua")
  env2.init()
  check(st.health == 1, "fragile dummy has 1 HP")
  st.notes[1] = { damageDealt = 12, healthLost = 1 }
  st.health = 0
  env2.damage({})
  check(hits[#hits].damage == 12 and hits[#hits].killed == true, "fragile kill reported with full damage")
  check(env2.shouldDie() == true, "fragile dummy dies")
  env2.die()
  check(died == 1, "death reported to the stand")

  -- npc script loads and runs the same core
  st = { health = 0, maxHealth = 100, props = {}, effects = {}, notes = {}, step = 0 }
  local env3 = makeEnv({ standId = 7, id = "npc" })
  env3.npc = setmetatable({}, { __index = function() return function() end end })
  run(env3, "/npcs/sandbox/sandboxdummynpc.lua")
  env3.init()
  env3.update(1 / 30)
  check(env3.sandboxDummyId() == "npc", "npc dummy script runs")
end

-- ------------------------------------------------------------------ 3. turret
do
  local handlers, anim, sources, cleared = {}, {}, nil, false
  local env = newEnv({
    config = configTable(ASSETS["/objects/sandbox/arsenal/turret/sandboxturret.object"]),
    object = {
      position = function() return { 7, 343 } end, direction = function() return 1 end,
      setInteractive = function() end, setDamageSources = function(s) if s then sources = s else cleared = true end end
    },
    entity = { id = function() return 9 end },
    message = { setHandler = function(name, fn) handlers[name] = fn end },
    animator = { setAnimationState = function(t, s) anim[#anim + 1] = s end, playSound = function() end }
  })
  env.world.entityQuery = function() return { 1 } end
  run(env, "/objects/sandbox/arsenal/turret/sandboxturret.lua")
  env.init()
  local d = handlers.sandboxTurretGet()
  check(d.settings.enabled == true and d.settings.interval == 2.0 and d.settings.mode == "shot", "turret defaults")
  local warned, fired = false, 0
  World.lastProjectile = nil
  for i = 1, 60 * 5 do
    env.update(1 / 60)
    if env.self.phase == "warn" then warned = true end
  end
  d = handlers.sandboxTurretGet()
  check(warned, "turret telegraphs")
  check(d.attacks == 2, "2 attacks in 5 s at a 2 s cadence", d.attacks)
  check(World.lastProjectile and World.lastProjectile.params.damageTeam.type == "enemy" and World.lastProjectile.params.power == 5,
    "shot is an enemy projectile with the configured power")
  d = handlers.sandboxTurretSet("sandboxTurretSet", true, { interval = 0.01, damage = 9999, mode = "zone", telegraph = 5 })
  check(d.settings.interval == 0.3 and d.settings.damage == 200 and d.settings.telegraph == 0.3, "settings are clamped")
  for i = 1, 30 do env.update(1 / 60) end
  check(sources ~= nil and sources[1] and sources[1].team.type == "enemy" and sources[1].poly[2][1] == 11, "zone damage source in front", sources and sources[1] and sources[1].poly[2][1])
  check(sources and sources[1].sourceEntityId == 9 and sources[1].damage == 200, "zone damage source is attributed to the turret")
  for i = 1, 8 do env.update(1 / 60) end
  check(cleared, "zone damage source is removed again")
  handlers.sandboxTurretSet("sandboxTurretSet", true, { enabled = false })
  local n = handlers.sandboxTurretGet().attacks
  for i = 1, 120 do env.update(1 / 60) end
  check(handlers.sandboxTurretGet().attacks == n, "disabled turret does not attack")
end

-- ------------------------------------------------------------------ 4. racks
do
  local env = newEnv({
    config = configTable({ sandboxLockerKind = "melee" }),
    entity = { id = function() return 10 end },
    message = { setHandler = function() end }
  })
  World.added = {}
  run(env, "/objects/sandbox/arsenal/locker/sandboxarsenallocker.lua")
  env.init()
  for _ = 1, 50 do env.update(0.1) end
  local names = {}
  for _, it in ipairs(World.added) do names[#names + 1] = it.name end
  local hasSword, onlyMelee = false, true
  for _, n in ipairs(names) do
    if n == "re_ref_sword" then hasSword = true end
    if n == "re_ref_gun" or n == "re_ref_staff" then onlyMelee = false end
  end
  check(hasSword and onlyMelee, "melee rack holds the melee re-weapons only", table.concat(names, ","))
  check(names[#names] == "re_ref_sword" or #names == 1, "reference weapons come last", names[#names])
end

-- ------------------------------------------------------------------ 5. lab status effect
local Player = { props = {}, persistent = {}, pos = { 100.5, 345.5 }, vel = { 0, 0 }, onGround = true, air = 0 }
local function statusTable()
  return {
    statusProperty = function(k, d) local v = Player.props[k] if v == nil then return d end return deepcopy(v) end,
    setStatusProperty = function(k, v) Player.props[k] = deepcopy(v) end,
    getPersistentEffects = function(cat) return Player.persistent[cat] or {} end,
    setPersistentEffects = function(cat, list) Player.persistent[cat] = list end,
    clearPersistentEffects = function(cat) Player.persistent[cat] = nil end,
    resource = function() return 100 end, resourceMax = function() return 100 end,
    setResourcePercentage = function() end
  }
end
do
  local controlled
  local env = newEnv({
    config = configTable(ASSETS["/stats/effects/sandbox/arsenallab/sandboxarsenallab.statuseffect"].effectConfig),
    script = { setUpdateDelta = function() end },
    effect = { expire = function() end },
    entity = { id = function() return 1 end },
    status = statusTable(),
    mcontroller = {
      position = function() return { Player.pos[1], Player.pos[2] } end,
      velocity = function() return { Player.vel[1], Player.vel[2] } end,
      onGround = function() return Player.onGround end,
      airTime = function() return Player.air end, groundTime = function() return 0 end,
      jumpBuffered = function() return Player.buffered or false end,
      jumping = function() return false end, canJump = function() return true end,
      liquidPercentage = function() return 0 end,
      baseParameters = function() return { runSpeed = 14, airJumpProfile = { jumpSpeed = 42 } } end,
      controlParameters = function(p) controlled = p end,
      setPosition = function(p) Player.pos = { p[1], p[2] } end, setVelocity = function(v) Player.vel = { v[1], v[2] } end
    }
  })
  local weapon = { energy = 3, energyMax = 100, ammo = 2, ammoMax = 12 }
  World.entities[1] = { name = "player", handlers = {
    ["re.weaponState"] = function() return deepcopy(weapon) end,
    ["re.refill"] = function(_, _, e, a) weapon.energy = e or weapon.energyMax weapon.ammo = a or weapon.ammoMax end
  } }
  run(env, "/stats/effects/sandbox/arsenallab/sandboxarsenallab.lua")
  env.init()
  check(Player.props["sandboxArsenal.base"].runSpeed == 14, "effect publishes the base parameters")
  local function tick(n)
    for _ = 1, n or 1 do World.time = World.time + 1 / 60 env.update(1 / 60) end
  end
  Player.props["sandboxArsenal.telemetryUntil"] = World.time + 1000
  tick(5)
  check(type(Player.props["sandboxArsenal.telemetry"]) == "table", "telemetry published while wanted")
  check(controlled == nil, "no overrides by default")

  Player.props["sandboxArsenal.move"] = { enabled = true, params = { runSpeed = 20, airJumpProfile = { coyoteTime = 0.2 } } }
  tick(4)
  check(controlled and controlled.runSpeed == 20 and controlled.airJumpProfile.coyoteTime == 0.2, "overrides applied through controlParameters")
  Player.props["sandboxArsenal.move"] = { enabled = false, params = { runSpeed = 20 } }
  tick(4)
  controlled = nil
  tick(2)
  check(controlled == nil, "disabled overrides are not applied")
  Player.props["sandboxArsenal.move"] = nil

  Player.props["sandboxArsenal.teleport"] = { position = { 20, 400 }, seq = 1 }
  tick(1)
  check(Player.pos[1] == 20 and Player.pos[2] == 400, "teleport request moves the player")
  Player.pos = { 30, 400 }
  tick(3)
  check(Player.pos[1] == 30, "a teleport is applied once per seq")

  -- a run: 0 -> 14 in 5 ticks, then a stop in 3
  Player.vel = { 0, 0 } tick(2)
  for i = 1, 5 do Player.vel = { 14 * i / 5, 0 } Player.pos[1] = Player.pos[1] + Player.vel[1] / 60 tick(1) end
  tick(10)
  for i = 2, 0, -1 do Player.vel = { 14 * i / 3, 0 } Player.pos[1] = Player.pos[1] + Player.vel[1] / 60 tick(1) end
  tick(2)
  local tel = Player.props["sandboxArsenal.telemetry"]
  check(tel.accelTicks == 5, "acceleration ticks measured", tel.accelTicks)
  check(tel.stopTicks == 3, "stop ticks measured", tel.stopTicks)

  -- a jump: 42 up, gravity 120 then 204, apex ~7.3
  local y0 = Player.pos[2]
  Player.onGround = false Player.vel = { 14, 42 }
  local steps, top = 0, y0
  repeat
    Player.pos = { Player.pos[1] + Player.vel[1] / 60, Player.pos[2] + Player.vel[2] / 60 }
    Player.vel[2] = Player.vel[2] - (Player.vel[2] > 0 and 120 or 204) / 60
    if Player.pos[2] > top then top = Player.pos[2] end
    if Player.pos[2] <= y0 then Player.pos[2] = y0 Player.onGround = true Player.vel[2] = 0 end
    tick(1)
    steps = steps + 1
  until Player.onGround or steps > 200
  tick(1)
  tel = Player.props["sandboxArsenal.telemetry"]
  check(tel.jumpHeight and math.abs(tel.jumpHeight - (top - y0)) < 0.8 and tel.jumpHeight > 6, "jump height measured", tel.jumpHeight)
  check(tel.jumpLength and tel.jumpLength > 8 and tel.jumpLength < 12, "jump length measured", tel.jumpLength)
  check(type(tel.events) == "table" and tel.events[1] and tel.events[1].text:find("jump:"), "jump event logged")

  -- coyote jump: walk off, 4 ticks later the jump impulse arrives
  Player.onGround = false Player.vel = { 14, -1 } tick(1)
  for _ = 1, 3 do Player.vel[2] = Player.vel[2] - 3 tick(1) end
  Player.vel[2] = 42 tick(1)
  tel = Player.props["sandboxArsenal.telemetry"]
  check(tel.coyote and math.abs(tel.coyote - 4 / 60) < 0.02, "coyote delay measured", tel.coyote)
  Player.onGround = true Player.vel = { 0, 0 } tick(2)

  -- infinite energy only: ammo untouched
  Player.props["sandboxArsenal.flags"] = { infiniteEnergy = true, infiniteAmmo = false }
  tick(40)
  check(weapon.energy == 100 and weapon.ammo == 2, "infinite energy refills energy only", weapon.energy .. "/" .. weapon.ammo)
  Player.props["sandboxArsenal.flags"] = { infiniteEnergy = false, infiniteAmmo = true }
  weapon.energy = 5
  tick(40)
  check(weapon.energy == 5 and weapon.ammo == 12, "infinite ammo refills ammo only", weapon.energy .. "/" .. weapon.ammo)
  Player.props["sandboxArsenal.flags"] = nil

  -- outside the sandbox world the effect goes inert
  World.properties["sandboxArsenal"] = nil
  Player.props["sandboxArsenal.move"] = { enabled = true, params = { runSpeed = 30 } }
  controlled = nil
  tick(60 * 12)
  controlled = nil
  tick(5)
  check(controlled == nil, "inert outside the sandbox world")
  World.properties["sandboxArsenal"] = true
  tick(70)
  check(controlled ~= nil, "active again inside the sandbox world")
  Player.props["sandboxArsenal.move"] = nil
end

-- ------------------------------------------------------------------ 6. panes (canvas UI)
local function canvasMock()
  local c = { texts = {}, rects = 0, mousePos = { -10, -10 }, w = 420, h = 270 }
  function c:size() return { self.w, self.h } end
  function c:mousePosition() return { self.mousePos[1], self.mousePos[2] } end
  function c:clear() self.texts = {} self.rects = 0 end
  function c:drawRect(r, color) assert(#r == 4 and type(color) == "table") self.rects = self.rects + 1 end
  function c:drawText(text, pos, size, color)
    assert(type(text) == "string" and type(pos.position) == "table" and type(size) == "number")
    self.texts[#self.texts + 1] = { text = text, x = pos.position[1], y = pos.position[2] }
  end
  function c:drawImage() end
  function c:find(needle)
    for _, t in ipairs(self.texts) do if t.text:find(needle, 1, true) then return t end end
    return nil
  end
  return c
end

local given, interactions, heldItem = {}, {}, nil
local sdata = {}
local function paneEnv(name, size, source)
  local canvas = canvasMock()
  canvas.w, canvas.h = size[1], size[2]
  local dismissed = { false }
  local texts = { searchBox = "" }
  local env = newEnv({
    widget = { bindCanvas = function() return canvas end, getText = function(n) return texts[n] end },
    pane = { sourceEntity = function() return source or 0 end, dismiss = function() dismissed[1] = true end },
    input = { events = function() return {} end },
    status = statusTable(),
    scenario = {
      getData = function(k) return sdata[k] end, setData = function(k, v) sdata[k] = v end
    },
    interface = { queueMessage = function() end },
    clipboard = { setText = function(text) World.clipboard = text end },
    player = {
      id = function() return 1 end,
      giveItem = function(item) given[#given + 1] = item end,
      interact = function(kind, cfg, src) interactions[#interactions + 1] = { kind = kind, config = cfg, source = src } end,
      primaryHandItem = function() return deepcopy(heldItem) end,
      selectedActionBarSlot = function() return 1 end,
      actionBarSlotLink = function() return { type = "mainBag", location = 0 } end,
      item = function() return deepcopy(heldItem) end,
      setItem = function(slot, item) heldItem = deepcopy(item) end
    }
  })
  env.sb.logInfo = function(fmt, ...) World.log = string.format(fmt, ...) end
  run(env, "/debugscenarios/arsenal/ui/" .. name .. ".lua")
  local api = { env = env, canvas = canvas, dismissed = dismissed, texts = texts }
  -- click at top-down coordinates (as the ui lib uses them)
  function api.click(x, y)
    canvas.mousePos = { x, canvas.h - y }
    env.canvasClickEvent({ x, canvas.h - y }, 0, true)
    env.update(1 / 60)
    env.canvasClickEvent({ x, canvas.h - y }, 0, false)
    env.update(1 / 60)
  end
  -- click the centre of the widget whose label text is found
  function api.clickText(needle)
    env.update(1 / 60)
    local t = canvas:find(needle)
    if not t then return false end
    api.click(t.x, canvas.h - t.y + 3)
    return true
  end
  return api
end

do
  local layout = ASSETS["/dungeons/sandbox/arsenal/sandbox_arsenal_layout.json"]

  -- teleport
  local p = paneEnv("teleport", { 230, 270 })
  p.env.init()
  p.env.update(1 / 60)
  check(p.canvas:find("Hub:") ~= nil, "teleport pane lists the stations")
  check(p.clickText("Training range"), "teleport pane row found")
  local tp = Player.props["sandboxArsenal.teleport"]
  check(tp and math.abs(tp.position[1] - layout.firingLine[1]) < 2, "teleport pane writes the request", tp and tp.position[1])
  check(p.dismissed[1], "teleport pane closes after the jump")
  check(Player.persistent.sandboxarsenal and Player.persistent.sandboxarsenal[1] == "sandboxarsenallab", "panes add the lab effect")
  p.env.uninit()

  -- range readouts
  World.properties["sandboxArsenal.dummy.d10"] = { id = "d10", standId = 7, last = 12.5, dps = 30, peak = 44, total = 1234, hits = 9, lastInfo = "basic, fire" }
  p = paneEnv("range", { 420, 250 })
  p.env.init()
  p.env.update(1 / 60)
  check(p.canvas:find("10 tiles") ~= nil and p.canvas:find("1234") ~= nil, "range pane shows a dummy row")
  check(p.canvas:find("not loaded") ~= nil, "range pane marks dummies without data")
  World.messages = {}
  check(p.clickText("Reset all"), "range pane reset-all button")
  local resets = 0
  for _, m in ipairs(World.messages) do if m.name == "sandboxDummyReset" then resets = resets + 1 end end
  check(resets == 2, "reset all messages every loaded stand (d10 + npc)", resets)
  p.env.uninit()

  -- detach: a pane opened from an object reopens itself without a source entity
  interactions = {}
  p = paneEnv("range", { 420, 250 }, 55)
  p.env.init()
  p.env.update(1 / 60)
  check(p.dismissed[1] and #interactions == 1 and interactions[1].source == nil and interactions[1].config:find("range.config"),
    "object-bound pane detaches itself")

  -- turret pane
  local set
  World.entities[9] = { name = "sandboxturret", handlers = {
    sandboxTurretGet = function() return { settings = { enabled = true, interval = 2, telegraph = 0.6, damage = 5, mode = "shot", knockback = 10 },
      ranges = { interval = { 0.3, 10 }, telegraph = { 0.1, 3 }, damage = { 0, 200 } }, phase = "idle", timeToAttack = 1, attacks = 3, active = true } end,
    sandboxTurretSet = function(_, _, patch) set = patch return World.entities[9].handlers.sandboxTurretGet() end
  } }
  p = paneEnv("turret", { 220, 150 })
  p.env.world.objectQuery = function() return { 9 } end
  p.env.init()
  for _ = 1, 3 do p.env.update(1 / 60) end
  check(p.canvas:find("next hit in") ~= nil, "turret pane shows the countdown")
  check(p.clickText("Melee zone") and set and set.mode == "zone", "turret pane switches the mode")
  p.env.uninit()

  -- movement tuner
  Player.props["sandboxArsenal.base"] = { runSpeed = 14, walkSpeed = 8, groundAcceleration = 220, airJumpProfile = { jumpSpeed = 42, coyoteTime = 0.1 } }
  Player.props["sandboxArsenal.move"] = nil
  p = paneEnv("movement", { 420, 280 })
  p.env.init()
  p.env.update(1 / 60)
  check(p.canvas:find("runSpeed") ~= nil and p.canvas:find("0 changed") ~= nil, "movement pane lists parameters at defaults")
  -- "+" of the first row (runSpeed, step 0.5)
  p.click(309, 42 + 6)
  local move = Player.props["sandboxArsenal.move"]
  check(move and move.params and move.params.runSpeed == 14.5, "+ button overrides runSpeed", move and move.params and move.params.runSpeed)
  check(move.params.groundAcceleration == nil and move.params.airJumpProfile == nil, "only changed values are written")
  p.env.update(1 / 60)
  check(p.canvas:find("1 changed") ~= nil, "changed counter")
  check(p.clickText("Print patch"), "print patch button")
  check(World.clipboard and World.clipboard:find('"runSpeed" : 14.50', 1, true) and World.clipboard:find('"airJumpProfile" : {', 1, true)
    and World.clipboard:find('"coyoteTime" : 0.10', 1, true), "patch snippet has current values", World.clipboard)
  check(World.clipboard:find("runSpeed 14.00 -> 14.50", 1, true) ~= nil, "patch snippet lists what changed")
  check(p.clickText("Reset to defaults"), "reset button")
  move = Player.props["sandboxArsenal.move"]
  check(move and move.params == nil, "reset clears every override")
  -- slider drag on the first row
  p.canvas.mousePos = { 142 + 110, p.canvas.h - 49 }
  p.env.canvasClickEvent({ 142 + 110, p.canvas.h - 49 }, 0, true)
  p.env.update(1 / 60)
  move = Player.props["sandboxArsenal.move"]
  check(move.params and move.params.runSpeed == 40, "slider drag to the right end = max", move.params and move.params.runSpeed)
  p.env.canvasClickEvent({ 0, 0 }, 0, false)
  p.env.update(1 / 60)
  p.env.uninit()
  Player.props["sandboxArsenal.move"] = nil

  -- movement HUD
  Player.props["sandboxArsenal.telemetry"] = { velocity = { 13.9, 0 }, position = { 10, 10 }, onGround = true, hasQueries = true,
    airTime = 0, groundTime = 1.2, jumpHeight = 7.31, jumpLength = 10.2, events = { { text = "jump: height 7.31" } } }
  p = paneEnv("movehud", { 196, 132 })
  p.env.init()
  p.env.update(1 / 60)
  check(p.canvas:find("13.9") ~= nil and p.canvas:find("7.31") ~= nil, "movement HUD shows speed and jump height")
  check(type(Player.props["sandboxArsenal.telemetryUntil"]) == "number", "HUD keeps the telemetry heartbeat")
  Player.props["sandboxArsenal.hud"] = false
  p.env.update(1 / 60)
  check(p.dismissed[1], "HUD closes when switched off")

  -- card dispenser
  given = {}
  p = paneEnv("cards", { 420, 270 })
  p.env.init()
  p.env.update(1 / 60)
  local traitCount = #p.env.arsenal.traitList()
  check(traitCount > 0, "trait registry has traits (" .. traitCount .. ")")
  check(p.canvas:find("COMMON") ~= nil, "cards pane groups by rarity")
  local first = p.env.arsenal.traitList()[1]
  check(p.clickText(first.name), "cards pane trait row", first.name)
  check(p.clickText("Give card"), "give card button")
  check(#given == 1 and given[1].name == "re_traitcard" and given[1].parameters.traitId == first.id, "named card given with traitId",
    given[1] and given[1].parameters and given[1].parameters.traitId)
  p.texts.searchBox = "zzzz-no-such-trait"
  p.env.onSearchChanged()
  p.env.update(1 / 60)
  check(p.canvas:find("No trait matches") ~= nil, "search filters the list")
  p.env.uninit()

  -- trait editor
  heldItem = { name = "re_ref_sword", count = 1, parameters = {} }
  p = paneEnv("traiteditor", { 420, 270 })
  p.env.init()
  p.env.update(1 / 60)
  check(p.canvas:find("melee") ~= nil, "trait editor shows the held weapon")
  local melee
  for _, def in ipairs(p.env.arsenal.traitList()) do
    if p.env.arsenal.traitHasCategory(def, "melee") and not def.hidden then melee = def break end
  end
  check(melee ~= nil and p.clickText(melee.name), "trait editor: click a trait to add it")
  local list = heldItem.parameters.reTraits or {}
  check(#list >= 1 and list[#list].id == melee.id and list[#list].source == "bound", "trait written to the held item as bound",
    list[#list] and list[#list].id)
  check(heldItem.parameters.tooltipFields == nil, "tooltip fields dropped so the build script refreshes them")
  check(p.clickText("Clear all"), "clear all button")
  check(#(heldItem.parameters.reTraits or { 1 }) == 0, "clear all empties the list")
  p.env.uninit()

  -- weapon console
  World.entities[1].handlers["re.weaponState"] = function()
    return { uid = "abcdef123456", category = "melee", state = "idle", energy = 40, energyMax = 100, ammo = 0, ammoMax = 0,
      secondaryCost = 30, traits = { melee.id }, attackCount = 2,
      lastAttack = { id = 2, kind = "basic", ability = "Combo", hits = 1, damageMultiplier = 1, energyBudget = 2.5, lastDamage = 5.75 } }
  end
  local refilled
  World.entities[1].handlers["re.refill"] = function(_, _, e, a) refilled = { e, a } end
  p = paneEnv("weaponconsole", { 300, 250 })
  p.env.init()
  for _ = 1, 4 do p.env.update(1 / 60) end
  check(p.canvas:find("40.0 / 100") ~= nil, "weapon console shows the energy gauge")
  check(p.canvas:find("last attack #2") ~= nil, "weapon console shows the last attack")
  check(p.clickText("Fill energy") and refilled and refilled[1] == nil and refilled[2] == 0, "fill energy keeps the ammo")
  check(p.clickText("Infinite energy") == true, "infinite energy label found")
  p.click(6 + 138 - 14, 5 + 10 + 12 + 10 + 12 + 17 + 6)
  check(Player.props["sandboxArsenal.flags"] and Player.props["sandboxArsenal.flags"].infiniteEnergy == true, "infinite energy toggle sets the flag")
  heldItem = { name = "re_ref_sword", count = 1, parameters = { level = 1 } }
  p.env.update(0.3)
  p.click(232 + 62 - 6, 5 + 10 + 12 + 10 + 12 + 17 + 15 + 6)
  check(heldItem.parameters.level == 2, "level stepper rewrites the held item", heldItem.parameters.level)
  p.env.uninit()

  -- host script
  local keys = {}
  interactions = {}
  local host = newEnv({
    status = statusTable(),
    scenario = { config = function() return ASSETS["/debugscenarios/arsenal/arsenal.debugscenario"].config end,
      inputFocus = function() return false end, getData = function(k) return sdata[k] end, setData = function(k, v) sdata[k] = v end },
    interface = { queueMessage = function(text) World.hint = text end },
    input = { keyDown = function(k) return keys[k] end },
    player = {
      id = function() return 1 end, interact = function(kind, cfg) interactions[#interactions + 1] = cfg end,
      getProperty = function(k) return Player.props["player." .. k] end, setProperty = function(k, v) Player.props["player." .. k] = v end,
      giveItem = function(item) given[#given + 1] = item end
    }
  })
  host.world.entityPosition = function() return { 103.5, 345.5 } end
  given = {}
  run(host, "/debugscenarios/arsenal/arsenal.lua")
  host.init()
  check(#given == 3, "host gives the starter weapons that exist", #given)
  for _ = 1, 120 do host.update(1 / 60) end
  check(World.hint ~= nil, "host shows the hint")
  keys.F6 = 1
  host.update(1 / 60)
  keys.F6 = nil
  check(#interactions == 1 and interactions[1]:find("movement.config"), "F6 opens the movement pane")
  local course = layout.rooms.laneA
  host.world.entityPosition = function() return { course[1] + 5, course[2] + 3 } end
  Player.props["sandboxArsenal.hud"] = nil
  host.update(1 / 60)
  check(interactions[#interactions]:find("movehud.config") ~= nil, "HUD opens on the course")
end

print(string.format("\n%d ok, %d FAILED", passes, failures))
os.exit(failures == 0 and 0 or 1)
