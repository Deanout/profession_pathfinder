local _, PP = ...

-- Classic skill-up model (verify against Forever in game):
--   below learn: can't craft        learn..yellow: orange, always skills up
--   yellow..gray: chance falls linearly from 1 to 0 (green starts halfway)
--   gray: never
-- Working Overtime (Legacy talent) adds 4% per rank; we apply it as a multiplier on the chance.
local SkillUp = {}
PP.SkillUp = SkillUp

SkillUp.COLORS = {
  orange = { 1.00, 0.50, 0.25 },
  yellow = { 1.00, 1.00, 0.00 },
  green = { 0.25, 0.75, 0.25 },
  gray = { 0.50, 0.50, 0.50 },
}

function SkillUp.Color(recipe, skill, learn)
  learn = learn or recipe.learn
  if skill < learn then return nil end
  if skill < recipe.yellow then return "orange" end
  if skill < recipe.green then return "yellow" end
  if skill < recipe.gray then return "green" end
  return "gray"
end

-- bonus: e.g. 0.12 for Working Overtime rank 3.
function SkillUp.Chance(recipe, skill, learn, bonus)
  learn = learn or recipe.learn
  if skill < learn or skill >= recipe.gray then return 0 end
  local p
  if skill < recipe.yellow then
    p = 1
  else
    p = (recipe.gray - skill) / (recipe.gray - recipe.yellow)
  end
  if bonus and bonus > 0 then p = p * (1 + bonus) end
  return p > 1 and 1 or p
end

function SkillUp.Bonus()
  local rank = PP.db and PP.db.settings.workingOvertime or 0
  return rank * 0.04
end
