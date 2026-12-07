-- Shared bookkeeping of the traits that multiply projectiles (re_echo_shot, re_triple_shot).
-- Weapon script context. Not a trait itself: the trait scripts require it.
--
-- Rules (SPEC: energy gain stays ~5/s, gun ammo is not multiplied):
--   * projectile counts and damage penalties multiply (echo x triple = 6 projectiles at 30%)
--   * the attack's energy budget is SPLIT over the extra projectiles: atk.hitSlots is
--     multiplied by the same factor, so every hit pays budget / (hitSlots * factor) and the
--     total can never exceed the budget of the unmodified attack
--   * ammo pickups stay at what the unmodified attack could drop (its original hitSlots),
--     unless the weapon sets an explicit ammoDrop.maxPerAttack (then the core's cap rules)
--   * a spec with `noDuplicate = true` is never multiplied (abilities: set it on persistent
--     fields / summons that must exist once)

reMultishot = reMultishot or {}

local function info(atk)
  local data = atk.data
  if not data then
    data = {}
    atk.data = data
  end
  local m = data.reMultishot
  if not m then
    m = { baseSlots = atk.hitSlots or 1, factor = 1, drops = 0, applied = {} }
    data.reMultishot = m
  end
  return m
end

-- Trait `key` multiplies the projectile count of `atk` by `factor` (applied once per attack
-- and trait, however many times the ability calls fire()).
function reMultishot.split(atk, key, factor)
  local m = info(atk)
  if m.applied[key] then return end
  m.applied[key] = true
  m.factor = m.factor * factor
  atk.hitSlots = m.baseSlots * m.factor
end

-- Call from the ammoDrop hook of every multiplying trait (safe to call from several).
function reMultishot.ammoDrop(w, dropInfo)
  local atk = dropInfo.atk
  local m = atk and atk.data and atk.data.reMultishot
  if not m or dropInfo.reMultishot then return end
  dropInfo.reMultishot = true
  local drop = w.cfg.ammoDrop
  if type(drop) == "table" and drop.maxPerAttack then return end
  if m.drops >= m.baseSlots then
    dropInfo.amount = 0
  else
    m.drops = m.drops + 1
  end
end
