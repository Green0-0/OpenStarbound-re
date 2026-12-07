dofile("mock.lua") dofile("weapon_env.lua")
local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_sword.activeitem")
local w = E.w
E.tick(5)
E.fire = "primary" E.tick(3) E.fire = "none"
for i = 1, 20 do E.tick(1) io.write(i, ":", w.state, "/", tostring(w.cancelable), "/", w.abilities.basic.comboStep, " ") end print()
E.fire = "primary" E.tick(1) E.fire = "none"
for i = 1, 30 do E.tick(1) io.write(i, ":", w.state, "/", tostring(w.cancelable), "/", string.format("%.2f", w.bufPrimary), "/", w.abilities.basic.comboStep, "/", w.lastAttack.data.comboStep or "?", " ") end print()
