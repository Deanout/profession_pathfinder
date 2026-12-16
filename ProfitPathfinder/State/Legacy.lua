local _, PP = ...

-- Legacy Point milestones: 150 / 225 / 300 in each crafting profession, paid once per account.
-- The game doesn't expose which are claimed, so we infer it from any character's skill and let
-- the player correct it by hand.
local Legacy = {}
PP.Legacy = Legacy

local function profEntry(profID)
  PP.db.legacy[profID] = PP.db.legacy[profID] or {}
  return PP.db.legacy[profID]
end

function Legacy:Claim(profID, milestone)
  return profEntry(profID)[milestone]
end

function Legacy:IsClaimed(profID, milestone)
  return profEntry(profID)[milestone] ~= nil
end

function Legacy:SetClaimed(profID, milestone, claimed)
  profEntry(profID)[milestone] = claimed and { by = PP.CharacterKey(), at = time(), manual = true } or nil
  PP:Fire("LEGACY_UPDATED")
end

-- skills: { [profID] = { rank, max } } for one character.
function Legacy:Observe(skills, charKey)
  local changed = false
  for profID, skill in pairs(skills) do
    local prof = PP.Data.ProfByID[profID]
    if prof and prof.legacy then
      local entry = profEntry(profID)
      for _, m in ipairs(PP.Data.LEGACY_MILESTONES) do
        if skill.rank >= m and not entry[m] then
          entry[m] = { by = charKey, at = time() }
          changed = true
        end
      end
    end
  end
  if changed then PP:Fire("LEGACY_UPDATED") end
end

function Legacy:Counts()
  local claimed, total = 0, 0
  for _, prof in ipairs(PP.Data.LegacyProfessions()) do
    for _, m in ipairs(PP.Data.LEGACY_MILESTONES) do
      total = total + 1
      if self:IsClaimed(prof.id, m) then claimed = claimed + 1 end
    end
  end
  return claimed, total
end

-- Unclaimed milestones in (fromSkill, target].
function Legacy:PointsBetween(profID, fromSkill, target)
  local prof = PP.Data.ProfByID[profID]
  if not (prof and prof.legacy) then return 0 end
  local n = 0
  for _, m in ipairs(PP.Data.LEGACY_MILESTONES) do
    if m > fromSkill and m <= target and not self:IsClaimed(profID, m) then n = n + 1 end
  end
  return n
end

-- "Name-Realm" -> "Name"
function Legacy.ShortName(charKey)
  return charKey and charKey:match("^[^-]+") or "?"
end
