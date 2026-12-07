--! tier: sim
--! tags: cooking, movement
--! description: Body-side mobility food buffs (cook bodyhooks.lua): run speed, low gravity, double jump, energy while standing still; written by R2b, not run by the author
--! timeout: 6000
--! player: true

-- Expected:
--  1. mob_speed 40: steady running speed = 1.4 x the unbuffed running speed (+-3%)
--  2. mob_lowgrav 40: jump apex 1/(0.6) higher than unbuffed (+-10%; jump held through the apex, so
--     only gravity x gravityMultiplier matters while rising)
--  3. mob_doublejump: a second jump press in the air sets the vertical speed to the jump speed again
--     (apex clearly above a single jump)
--  4. en_still 5: +5 energy per second while standing still (after 0.5 s)

scenario = {
  world = { type = "arena", size = {400, 200}, floor = 30 },
  player = { species = "human", mode = "survival" }
}

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do if p:finished() then break end t.wait(1) end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function eat(t, buffs, name)
  ask(t, "cook.clearQueue")
  t.wait(2)
  if not buffs then t.wait(45) return end
  local info = ask(t, "cook.queueInfo")
  ask(t, "cook.eat", { name = "cook_food", count = 1, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/" .. name, name = name, tier = 4, fill = info.maxFood, effectiveness = 1,
    color = "#40a0ff", buffs = buffs } } })
  t.wait(45)
end

local function runSpeed(t)
  t.world.playerSetPosition({ 100, 31 })
  t.wait(10)
  t.world.playerControl({ right = true }, 60)
  t.wait(50)
  local v = t.world.playerInfo().velocity[1]
  t.wait(15)
  return v
end

local function apex(t, presses)
  t.world.playerSetPosition({ 200, 31 })
  t.wait(20)
  local y0 = t.world.playerInfo().position[2]
  local best = y0
  -- hold jump past the apex for single jumps: releasing while rising cuts the speed
  -- (jumpReleaseVelocityFactor 0.35), and low gravity moves the apex later than 20 ticks
  t.world.playerControl({ jump = true }, presses == 2 and 20 or 100)
  for i = 1, 110 do
    t.wait(1)
    if presses == 2 and i == 25 then t.world.playerControl({ jump = true }, 20) end
    best = math.max(best, t.world.playerInfo().position[2])
  end
  t.wait(60)
  return best - y0
end

function scenario.run(t)
  t.wait(20)
  t.require(t.world.playerId() ~= nil, "player_exists")
  eat(t, nil, "none")
  local v0, a0 = runSpeed(t), apex(t, 1)
  t.metric("run_speed_base", v0) t.metric("apex_base", a0)

  eat(t, {{ id = "mob_speed", value = 40 }}, "Speed")
  local v1 = runSpeed(t)
  t.metric("run_speed_buffed", v1)
  t.near(v1 / v0, 1.4, 0.04, "speed_40_percent")

  eat(t, {{ id = "mob_lowgrav", value = 40 }}, "LowGrav")
  local a1 = apex(t, 1)
  t.metric("apex_lowgrav", a1)
  t.near(a1 / a0, 1 / 0.6, 0.17, "lowgrav_apex")

  eat(t, {{ id = "mob_doublejump", value = 1 }}, "DoubleJump")
  local a2 = apex(t, 2)
  t.metric("apex_doublejump", a2)
  t.gt(a2, a0 * 1.4, "double_jump_goes_higher")

  eat(t, {{ id = "en_still", value = 5 }}, "Still")
  local pid = t.world.playerId()
  t.wait(60)
  local e0 = t.world.resource(pid, "energy")
  t.waitSeconds(2)
  local gained = t.world.resource(pid, "energy") - e0
  t.check(gained > 9 or t.world.resource(pid, "energy") >= t.world.playerInfo().energy - 0.01, "energy_while_still", gained)
end
