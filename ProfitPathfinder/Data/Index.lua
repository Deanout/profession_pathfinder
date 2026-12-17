-- Lookup tables built once over the generated data.
local _, PP = ...
PP.Data.MAX_SKILL = 300
local Data = PP.Data

Data.LEGACY_MILESTONES = { 150, 225, 300 }
Data.MAX_SKILL = 300

-- Classic training ranks. Forever may differ; shown as guidance only.
Data.RANKS = {
  { name = "Apprentice", cap = 75, learnAt = 1, level = 5 },
  { name = "Journeyman", cap = 150, learnAt = 50, level = 10 },
  { name = "Expert", cap = 225, learnAt = 125, level = 20 },
  { name = "Artisan", cap = 300, learnAt = 200, level = 35 },
}

Data.ProfByID, Data.ProfByName = {}, {}
for _, prof in ipairs(Data.Professions) do
  prof.recipes = {}
  prof.recipeByName = {}
  Data.ProfByID[prof.id] = prof
  Data.ProfByName[prof.name] = prof
end

Data.ProducedBy = {} -- [itemID] = { spellID, ... }
for spellID, recipe in pairs(Data.Recipes) do
  recipe.id = spellID
  recipe.skillups = recipe.skillups or 1
  recipe.qty = recipe.qty or 1
  local prof = Data.ProfByID[recipe.prof]
  if prof then
    table.insert(prof.recipes, recipe)
    prof.recipeByName[recipe.name] = prof.recipeByName[recipe.name] or recipe
  end
  if recipe.product then
    Data.ProducedBy[recipe.product] = Data.ProducedBy[recipe.product] or {}
    table.insert(Data.ProducedBy[recipe.product], spellID)
  end
end

for _, prof in ipairs(Data.Professions) do
  table.sort(prof.recipes, function(a, b)
    if a.learn ~= b.learn then return a.learn < b.learn end
    return a.id < b.id
  end)
end

-- Gathering skills by name/key/id, and which gathered items each node yields.
Data.GatherByName, Data.GatherByKey, Data.GatherByID = {}, {}, {}
for _, skill in ipairs(Data.GatheringSkills) do
  Data.GatherByName[skill.name] = skill
  Data.GatherByKey[skill.key] = skill
  Data.GatherByID[skill.id] = skill
end
Data.Gatherable = {} -- [itemID] = "herbalism" | "mining"
for _, nodes in pairs(Data.GatherNodes) do
  for _, node in pairs(nodes) do
    for _, drop in ipairs(node.items) do Data.Gatherable[drop[1]] = node.prof end
  end
end

function Data.LegacyProfessions()
  local list = {}
  for _, prof in ipairs(Data.Professions) do
    if prof.legacy then list[#list + 1] = prof end
  end
  return list
end

local QUALITY_HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80" }

function Data.ItemName(itemID, colored)
  local item = Data.Items[itemID]
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = item and item.name or (getInfo and getInfo(itemID)) or ("Item " .. itemID)
  if colored then
    local hex = QUALITY_HEX[item and item.quality or 1] or "ffffff"
    return "|cff" .. hex .. name .. "|r"
  end
  return name
end

function Data.ItemIcon(itemID)
  local item = Data.Items[itemID]
  if item and item.icon and item.icon > 0 then return item.icon end
  local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return (getIcon and getIcon(itemID)) or 134400 -- question mark
end
