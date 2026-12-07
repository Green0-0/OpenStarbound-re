dofile("mock.lua") dofile("weapon_env.lua")
local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_sword.activeitem")
local w = E.w
check(w.uid ~= nil and E.instance.reUid == w.uid, "uid stored")
check(w.energy == 0 and w.energyMax == 100, "energy init", w.energy)
E.tick(5)
check(w.state == "idle", "idle")
-- tap: press 3 ticks then release
E.fire = "primary" E.tick(3)
check(w.state == "press", "press state", w.state)
E.fire = "none" E.tick(1)
check(w.state == "attack", "tap -> attack", w.state)
local atk1 = w.lastAttack
check(atk1.kind == "basic" and near(atk1.energyBudget, 2.5), "basic budget 2.5", atk1.energyBudget)
-- run until hitbox live
local ds
for i = 1, 30 do E.tick(1) if #E.itemSources > 0 then ds = E.itemSources[1] break end end
check(ds ~= nil, "damage source set")
check(ds and near(ds.damage, 11.5 * 0.5), "basic damage = dps*cycle", ds and ds.damage)
check(ds and ds.sourceData.re and ds.sourceData.weapon == w.uid and ds.sourceData.kind == "basic" and ds.sourceData.slot == "primary", "sourceData")
E.hit(ds) E.tick(1)
check(near(w.energy, 2.5), "energy +2.5", w.energy)
E.hit(ds) E.tick(1)
check(near(w.energy, 2.5), "second hit same attack: no more energy", w.energy)
check(E.anim.reEnergy == 2.5, "hud energy", E.anim.reEnergy)
-- combo: click during recovery -> step 2
E.tick(8)
E.fire = "primary" E.tick(1) E.fire = "none"
E.tick(40)
check(w.lastAttack ~= atk1 and w.lastAttack.data.comboStep == 2, "combo step 2", w.lastAttack.data.comboStep)
E.tick(120)
check(w.state == "idle", "back to idle", w.state)
check(#E.itemSources == 0, "sources cleared")
-- hold: charge
E.fire = "primary" E.tick(10)
check(w.state == "charging", "hold -> charging", w.state)
check(E.mods.movementSuppressed == true, "movement locked")
check(E.effects.reWeaponLock ~= nil, "tech lock")
check(E.anim.reCharge.state == "charging", "hud charge")
-- early release
E.fire = "none" E.tick(1)
check(w.state == "recovery", "early release -> recovery", w.state)
local n = w.attackCount
E.tick(30)
check(w.state == "idle" and w.attackCount == n, "early release: no attack")
check(E.effects.reWeaponLock == nil, "tech lock cleared")
-- damage interrupt
E.fire = "primary" E.tick(20)
check(w.state == "charging", "charging again")
E.damage(5) E.tick(1)
check(w.state == "recovery" and E.anim.reCharge.state == "interrupt", "damage interrupts", w.state)
E.fire = "none" E.tick(40)
-- full charge and release
E.fire = "primary" E.tick(60)
check(w.state == "charging" and w.charge.full, "full", w.charge and w.charge.progress)
E.fire = "none" E.tick(1)
check(w.state == "charged", "release -> charged", w.state)
local catk = w.lastAttack
check(catk.kind == "charged" and near(catk.damageMultiplier, 1.2), "x1.2", catk.damageMultiplier)
check(near(catk.cycleTime, 1.3) and near(catk.energyBudget, 6.5), "charged budget", catk.energyBudget)
ds = nil
for i = 1, 30 do E.tick(1) if #E.itemSources > 0 then ds = E.itemSources[1] break end end
check(ds and near(ds.damage, 11.5 * (1.3 + 0.25) * 1.2), "charged damage", ds and ds.damage)
-- pressing during the charged attack must not cancel it
E.fire = "alt" E.tick(2) E.fire = "none"
check(w.state == "charged", "charged is forced")
E.hit(ds) E.tick(60)
check(near(w.energy, 9.0), "energy after charged hit", w.energy)
-- secondary without energy
E.tick(30)
local d0 = E.anim.reDeny
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(1)
check(w.state == "idle" and E.anim.reDeny == d0 + 1, "secondary denied", w.state)
-- with energy
w:setEnergy(50) E.tick(30)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(1)
check(w.state == "secondary" and near(w.energy, 20), "secondary consumes 30", w.energy)
local satk = w.lastAttack
E.tick(3)
ds = E.itemSources[1]
check(ds and near(ds.damage, 14) and ds.sourceData.slot == "secondary", "secondary flat damage", ds and ds.damage)
E.hit(ds) E.tick(60)
check(near(w.energy, 20), "secondary grants no energy", w.energy)
-- air charge
E.onGround = false E.tick(2)
E.fire = "primary" E.tick(20)
check(w.state == "charging" and w.airFrozen, "air freeze")
local sv = E.setVel
E.tick(1) check(E.setVel == sv + 1, "velocity zeroed each tick")
E.fire = "none" E.tick(20)
check(not w.airFrozen, "freeze released on cancel")
E.fire = "primary" E.tick(20)
check(w.state == "charging" and not w.airFrozen, "second air charge falls")
E.fire = "none" E.onGround = true E.tick(30)
-- persistence
uninit()
check(near(E.instance.reEnergy, 20), "energy persisted", E.instance.reEnergy)
check(E.instance.tooltipFields and E.instance.tooltipFields.energyLabel == "20 / 100", "tooltip energy", E.instance.tooltipFields and E.instance.tooltipFields.energyLabel)
print("describe", w:describe().state)
print("FAILS", FAILS or 0, "LOG", #LOG)
