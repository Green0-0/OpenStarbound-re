-- sbtest core scenario library. Shared by every host (sim tool, client test mode).
-- Contract: testing/DESIGN.md sections 3, 4 and 7. Host drivers call, in order:
--   sbtest.load()            once, after the `testing` callback table exists
--   sbtest.extend(name, tbl) zero or more times, to attach t.world / t.client / ...
--   sbtest.update(dt)        once per tick until sbtest.done() is true
-- sbtest.update() calls testing.finish(result) exactly once when the scenario ends.

sbtest = sbtest or {}

local STOP = {} -- unique sentinel thrown to unwind the coroutine on require/fail/skip

local function emptyObject()
  if jobject then return jobject() end
  return {}
end

local function emptyArray()
  if jarray then return jarray() end
  return {}
end

local function toText(v)
  if type(v) == "table" then
    if sb and sb.printJson then
      local ok, s = pcall(sb.printJson, v)
      if ok then return s end
    end
    return tostring(v)
  end
  return tostring(v)
end

local function report(event)
  if testing and testing.report then
    pcall(testing.report, event)
  end
end

local function engineLog(level, msg)
  if sb then
    local f = level == "error" and sb.logError or sb.logInfo
    if f then pcall(f, "[sbtest] %s", msg) end
  end
end

function sbtest.load()
  local config = (testing and testing.config and testing.config()) or {}
  sbtest.config = config
  sbtest.params = config.params or {}
  sbtest.tickCount = 0
  sbtest.finished = false
  sbtest.result = {
    scenario = config.scenario,
    id = sbtest.shortId(config.scenario),
    host = config.host,
    status = "running",
    seed = config.seed,
    ticks = 0,
    wallSeconds = 0,
    checks = emptyArray(),
    metrics = emptyObject(),
    artifacts = emptyArray(),
    log = emptyArray(),
    error = nil
  }
  sbtest.timeout = tonumber(config.timeout) or 3600
  sbtest.startWall = sbtest.wall()

  local t = sbtest.makeT()
  sbtest.t = t

  if not config.scenario then
    sbtest.finish("error", "testing.config() has no scenario")
    return
  end

  scenario = nil
  local ok, err = pcall(require, config.scenario)
  if not ok then
    sbtest.finish("error", "failed to load scenario: " .. toText(err))
    return
  end
  if type(scenario) ~= "table" or type(scenario.run) ~= "function" then
    sbtest.finish("error", "scenario file does not define scenario.run(t)")
    return
  end
  sbtest.scenario = scenario

  sbtest.co = coroutine.create(function()
    scenario.run(t)
  end)
end

function sbtest.shortId(path)
  if type(path) ~= "string" then return nil end
  local s = path:gsub("^/sbtest/scenarios/", ""):gsub("%.lua$", "")
  return s
end

function sbtest.wall()
  if testing and testing.wallClock then
    local ok, v = pcall(testing.wallClock)
    if ok and v then return v end
  end
  return os and os.clock and os.clock() or 0
end

function sbtest.extend(name, tbl)
  sbtest.extensions = sbtest.extensions or {}
  sbtest.extensions[name] = tbl
  if sbtest.t then sbtest.t[name] = tbl end
end

function sbtest.done()
  return sbtest.finished == true
end

-- Resume the scenario once. Returns true while still running.
function sbtest.update(dt)
  if sbtest.finished then return false end
  if not sbtest.co then return false end

  sbtest.tickCount = sbtest.tickCount + 1

  if sbtest.scenario and type(sbtest.scenario.update) == "function" then
    local ok, err = pcall(sbtest.scenario.update, sbtest.t, dt)
    if not ok then
      sbtest.finish("error", "scenario.update: " .. toText(err))
      return false
    end
  end

  if sbtest.waitTicks and sbtest.waitTicks > 0 then
    sbtest.waitTicks = sbtest.waitTicks - 1
  else
    local ok, err = coroutine.resume(sbtest.co)
    if not ok then
      if err == STOP then
        -- status already set by require/fail/skip
        sbtest.finish(sbtest.pendingStatus or "fail", sbtest.pendingError)
      else
        local msg = toText(err)
        if type(err) == "userdata" then
          -- engine exceptions surface as userdata; the common case is the
          -- per-call instruction limit (an endless loop without t.wait)
          msg = "engine error object " .. msg .. " (most likely the Lua instruction limit: a loop without t.wait?)"
        end
        local tb = debug and debug.traceback and debug.traceback(sbtest.co, msg) or msg
        sbtest.finish("error", tb)
      end
      return false
    end
    if coroutine.status(sbtest.co) == "dead" then
      sbtest.finish(nil)
      return false
    end
  end

  if sbtest.tickCount >= sbtest.timeout then
    sbtest.finish("timeout", string.format("scenario exceeded timeout of %d ticks", sbtest.timeout))
    return false
  end
  return true
end

-- Ends the scenario. status nil means "pass unless a check failed".
function sbtest.finish(status, err)
  if sbtest.finished then return end
  sbtest.finished = true
  local r = sbtest.result or {}
  if status == nil then
    status = "pass"
    for _, c in ipairs(r.checks or {}) do
      if not c.ok then status = "fail" break end
    end
  end
  r.status = status
  r.error = err
  r.ticks = sbtest.tickCount or 0
  r.wallSeconds = sbtest.wall() - (sbtest.startWall or 0)
  if err then engineLog("error", status .. ": " .. toText(err)) end
  engineLog("info", string.format("scenario %s finished: %s", toText(r.id), status))

  -- teardown hook, never allowed to change the outcome
  if sbtest.scenario and type(sbtest.scenario.teardown) == "function" then
    pcall(sbtest.scenario.teardown, sbtest.t, r)
  end

  if testing and testing.finish then
    testing.finish(r)
  end
end

local function stop(status, msg)
  sbtest.pendingStatus = status
  sbtest.pendingError = msg
  error(STOP, 0)
end

local function addCheck(ok, name, msg)
  ok = ok and true or false
  local c = { name = name or "check", ok = ok, msg = msg and toText(msg) or "", tick = sbtest.tickCount }
  table.insert(sbtest.result.checks, c)
  report({ type = "check", name = c.name, ok = c.ok, msg = c.msg, tick = c.tick })
  if not ok then engineLog("error", "check failed: " .. c.name .. " " .. c.msg) end
  return ok
end

function sbtest.makeT()
  local t = {}
  t.host = sbtest.config and sbtest.config.host

  -- flow control ---------------------------------------------------------
  function t.wait(ticks)
    ticks = math.max(1, math.floor(tonumber(ticks) or 1))
    sbtest.waitTicks = ticks - 1
    coroutine.yield()
  end

  function t.waitSeconds(s)
    t.wait(math.ceil((tonumber(s) or 0) * 60))
  end

  function t.waitUntil(fn, timeoutTicks, name)
    timeoutTicks = timeoutTicks or 600
    for _ = 1, timeoutTicks do
      local ok, v = pcall(fn)
      if ok and v then return true end
      t.wait(1)
    end
    addCheck(false, name or "waitUntil", "timed out after " .. timeoutTicks .. " ticks")
    return false
  end

  -- checks -----------------------------------------------------------------
  function t.check(cond, name, msg)
    return addCheck(cond, name, msg)
  end

  function t.require(cond, name, msg)
    if not addCheck(cond, name, msg) then
      stop("fail", "required check failed: " .. tostring(name) .. (msg and (" " .. toText(msg)) or ""))
    end
    return true
  end

  function t.eq(actual, expected, name)
    local ok = actual == expected
    if not ok and type(actual) == "table" and type(expected) == "table" and sb and sb.printJson then
      ok = toText(actual) == toText(expected)
    end
    return addCheck(ok, name, string.format("expected %s, got %s", toText(expected), toText(actual)))
  end

  function t.near(actual, expected, eps, name)
    eps = eps or 1e-6
    local ok = type(actual) == "number" and type(expected) == "number" and math.abs(actual - expected) <= eps
    return addCheck(ok, name, string.format("expected %s +- %s, got %s", toText(expected), toText(eps), toText(actual)))
  end

  function t.gt(a, b, name)
    local ok = type(a) == "number" and type(b) == "number" and a > b
    return addCheck(ok, name, string.format("expected %s > %s", toText(a), toText(b)))
  end

  function t.lt(a, b, name)
    local ok = type(a) == "number" and type(b) == "number" and a < b
    return addCheck(ok, name, string.format("expected %s < %s", toText(a), toText(b)))
  end

  function t.between(v, lo, hi, name)
    local ok = type(v) == "number" and v >= lo and v <= hi
    return addCheck(ok, name, string.format("expected %s in [%s, %s]", toText(v), toText(lo), toText(hi)))
  end

  function t.fail(msg)
    addCheck(false, "fail", msg)
    stop("fail", msg and toText(msg) or "t.fail()")
  end

  function t.skip(reason)
    stop("skip", reason and toText(reason) or "skipped")
  end

  -- data -------------------------------------------------------------------
  function t.metric(name, value)
    sbtest.result.metrics[name] = value
    report({ type = "metric", name = name, value = value, tick = sbtest.tickCount })
  end

  function t.log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = toText(select(i, ...)) end
    local line = table.concat(parts, " ")
    table.insert(sbtest.result.log, line)
    report({ type = "log", msg = line, tick = sbtest.tickCount })
    engineLog("info", line)
  end

  function t.tick() return sbtest.tickCount end
  function t.seed() return sbtest.config and sbtest.config.seed end
  function t.wallClock() return sbtest.wall() end

  function t.param(name, default)
    local v = sbtest.params and sbtest.params[name]
    if v == nil then return default end
    return v
  end

  function t.artifact(kind, name, path)
    local a = { type = kind, name = name, path = path }
    table.insert(sbtest.result.artifacts, a)
    report({ type = "artifact", kind = kind, name = name, path = path, tick = sbtest.tickCount })
  end

  -- measure wall time of fn(), returns seconds and records metric if named
  function t.time(name, fn)
    local t0 = sbtest.wall()
    fn()
    local dtw = sbtest.wall() - t0
    if name then t.metric(name, dtw) end
    return dtw
  end

  for k, v in pairs(sbtest.extensions or {}) do t[k] = v end
  return t
end
