-- Chain Seeker: penetration +1 (stat) and every projectile gets the "re_redirect" behaviour
-- (/re/traits/re_homing.proj.lua): after a hit it survives it points at the closest enemy
-- in line of sight that it has not hit yet. Weapon script context.

reTraits.define("re_seeker", {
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
