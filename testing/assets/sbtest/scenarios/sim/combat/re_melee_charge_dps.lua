--! tier: sim
--! tags: combat, item, reweapon, melee
--! description: Every melee test weapon: sustained DPS of a charge-release loop (released a human 0.15 s after the bar fills) beats spamming the basic combo on a training dummy, and no swing moves the holder (no lunge)
--! timeout: 9000
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

local WEAPONS = {
  { item = "re_test_crescentblade", charge = 0.9 },
  { item = "re_test_galeblade", charge = 0.6 },
  { item = "re_test_stormhammer", charge = 1.1 },
  { item = "re_test_wardspear", charge = 0.8 }
}
local REACTION = 9          -- ticks between the full bar and the release
local WINDOW = 360          -- ticks of attacking per measurement

local function weaponState(t)
  local promise = world.sendEntityMessage(t.world.playerId(), "re.weaponState")
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers", promise:error())
  return promise:result()
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.applyStatusEffect(t.world.playerId(), "invulnerable", 6000)

  for _, w in ipairs(WEAPONS) do
    t.world.playerSetPosition({ sp[1] - 20, sp[2] })
    t.require(t.world.playerEquip("primary", w.item), w.item .. "_equipped")
    t.wait(20)
    local pp = t.world.playerInfo().position
    local dummy = t.world.spawnMonster("sandboxdummy", { pp[1] + 2.5, pp[2] }, { sandboxDummy = { healDelay = 30 } })
    t.require(dummy ~= nil, w.item .. "_dummy_spawned")
    t.wait(40)
    local aim = t.world.position(dummy)

    local last, dealt = t.world.health(dummy)[1], 0
    local function sample()
      local h = t.world.health(dummy)[1]
      if h < last then dealt = dealt + (last - h) end
      last = h
    end
    local function step(n)
      for _ = 1, n do
        t.wait(1)
        sample()
      end
    end
    local function waitIdle()
      for _ = 1, 120 do
        step(1)
        if weaponState(t).state == "idle" then break end
        sample()
      end
      sample()
    end

    -- basic: a 2-tick click every 5 ticks (the combo buffers it: the best a player can do)
    local x0 = t.world.playerInfo().position[1]
    local drift = 0
    dealt, last = 0, t.world.health(dummy)[1]
    local start = world.time()
    for _ = 1, WINDOW / 5 do
      t.world.playerFire("primary", 2, aim)
      step(5)
      drift = math.max(drift, math.abs(t.world.playerInfo().position[1] - x0))
    end
    waitIdle()
    local basicDps = dealt / (world.time() - start)
    t.lt(drift, 0.3, w.item .. "_basic_combo_does_not_move_the_holder")

    -- charged: hold until full + reaction, release, wait for the sequence to end, repeat
    local hold = math.ceil(w.charge * 60) + REACTION
    step(30)
    dealt, last = 0, t.world.health(dummy)[1]
    start = world.time()
    local releases = 0
    while (world.time() - start) * 60 < WINDOW do
      t.world.playerFire("primary", hold, aim)
      step(hold + 2)
      waitIdle()
      releases = releases + 1
    end
    local ls = weaponState(t).lastAttack or {}
    t.metric(w.item .. "_charged_hits_per_release", ls.hits or 0)
    local chargedDps = dealt / (world.time() - start)

    t.metric(w.item .. "_basic_dps", basicDps)
    t.metric(w.item .. "_charged_dps", chargedDps)
    t.metric(w.item .. "_charged_cycle_ticks", (world.time() - start) * 60 / math.max(releases, 1))
    t.metric(w.item .. "_charged_over_basic", chargedDps / math.max(basicDps, 1e-6))
    t.gt(releases, 1, w.item .. "_charged_attacks_released")
    t.gt(chargedDps, basicDps * 1.15, w.item .. "_charged_loop_beats_basic_by_15_percent")
    t.world.remove(dummy)
    t.wait(10)
  end
end
