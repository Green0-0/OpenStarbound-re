-- re_homing_mouse: every projectile of the weapon gets the "re_home" behaviour
-- (/re/traits/re_homing.proj.lua) configured by config.behavior. Weapon script context.

reTraits.define("re_homing_mouse", {
  modifyProjectile = function(self, w, spec, atk)
    if spec.noHoming then return end
    local behaviors = {}
    re.append(behaviors, spec.behaviors)
    behaviors[#behaviors + 1] = re.copy(self.config.behavior)
    spec.behaviors = behaviors
    local scripts = {}
    re.append(scripts, spec.behaviorScripts)
    if not re.contains(scripts, "/re/traits/re_homing.proj.lua") then scripts[#scripts + 1] = "/re/traits/re_homing.proj.lua" end
    spec.behaviorScripts = scripts
  end
})
