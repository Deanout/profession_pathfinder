local _, PP = ...

-- What we know about the logged-in character (and every character seen on this account):
-- profession skills, known recipes. Also captures vendor prices and trainer data the client
-- data can't tell us.
local State = {}
PP.State = State

local function charRecord()
  local key = PP.CharacterKey()
  local chars = PP.db.characters
  chars[key] = chars[key] or { skills = {}, known = {} }
  local rec = chars[key]
  rec.class = select(2, UnitClass("player"))
  rec.level = UnitLevel("player")
  return rec, key
end

function State:Current()
  return (charRecord())
end

-- { rank = n, max = n } or nil if this character doesn't have the profession (or gathering skill).
function State:Skill(profID)
  return charRecord().skills[profID]
end

function State:Knows(spellID)
  return charRecord().known[spellID] == true
end

function State:KnownSet()
  return charRecord().known
end

---------------------------------------------------------------------------
-- Skill scanning
---------------------------------------------------------------------------
local function scanSkills()
  if not PP.db then return end
  local rec = charRecord()
  local seen = {}
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      local prof = not isHeader and name and (PP.Data.ProfByName[name] or PP.Data.GatherByName[name])
      if prof then seen[prof.id] = { rank = rank, max = maxRank } end
    end
  elseif GetProfessions and GetProfessionInfo then
    for _, index in ipairs({ GetProfessions() }) do
      if index then
        local _, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
        if PP.Data.ProfByID[skillLine] or PP.Data.GatherByID[skillLine] then
          seen[skillLine] = { rank = rank, max = maxRank }
        end
      end
    end
  end
  rec.skills = seen
  PP.Legacy:Observe(seen, PP.CharacterKey())
  PP:Fire("SKILLS_UPDATED")
end

local pendingScan
local function queueSkillScan()
  if pendingScan then return end
  pendingScan = true
  C_Timer.After(0.2, function()
    pendingScan = nil
    scanSkills()
  end)
end

-- Read skills right now (the skill-up log needs the rank after a craft, not 0.2s later).
function State:RefreshSkills()
  scanSkills()
end

PP:On("LOGIN", queueSkillScan)
PP:RegisterEvent("SKILL_LINES_CHANGED", queueSkillScan)
PP:RegisterEvent("CHAT_MSG_SKILL", queueSkillScan)

---------------------------------------------------------------------------
-- Known recipes (trade skill window, and the craft window Enchanting uses in Classic)
---------------------------------------------------------------------------
local function spellFromLink(link)
  return link and tonumber(link:match("enchant:(%d+)"))
end

-- entries: { name, link or spellID, color }. rank: skill shown by the window, if it shows one.
local function recordKnown(profName, entries, rank)
  local prof = PP.Data.ProfByName[profName or ""]
  if not prof then return end
  local known = charRecord().known
  local added = 0
  local seen = {}
  for _, e in ipairs(entries) do
    local spellID = e.spellID or spellFromLink(e.link)
    if not (spellID and PP.Data.Recipes[spellID]) then
      local byName = prof.recipeByName[e.name or ""]
      spellID = byName and byName.id
    end
    if spellID then
      if not known[spellID] then
        known[spellID] = true
        added = added + 1
      end
      seen[#seen + 1] = { spellID = spellID, color = PP.Verify.ColorOf(e.kind) }
    end
  end
  local skill = charRecord().skills[prof.id]
  PP.Verify:Observe(rank or (skill and skill.rank), seen)
  if added > 0 then PP:Fire("KNOWN_UPDATED", prof.id) end
end

-- The modern ProfessionsFrame (C_TradeSkillUI). Returns true if it handled the window.
local function scanModern()
  if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo) then return false end
  local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
  local profName = ok and info and info.professionName
  if not profName or profName == "" then return false end
  local entries = {}
  for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    local r = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if r and r.learned then
      entries[#entries + 1] = { name = r.name, spellID = r.recipeID or recipeID, kind = r.relativeDifficulty }
    end
  end
  recordKnown(profName, entries, info.skillLevel)
  return true
end

local function scanTradeSkill()
  if scanModern() then return end
  if not GetNumTradeSkills then return end
  local profName, rank
  if GetTradeSkillLine then profName, rank = GetTradeSkillLine() end
  local entries = {}
  for i = 1, GetNumTradeSkills() do
    local name, kind = GetTradeSkillInfo(i)
    if name and kind ~= "header" and kind ~= "subheader" then
      entries[#entries + 1] = { name = name, link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i), kind = kind }
    end
  end
  recordKnown(profName, entries, rank)
end

local function scanCraft()
  if not GetNumCrafts then return end
  local profName, rank
  if GetCraftDisplaySkillLine then profName, rank = GetCraftDisplaySkillLine() end
  if not profName and GetCraftSkillLine then profName = GetCraftSkillLine(1) end
  local entries = {}
  for i = 1, GetNumCrafts() do
    local name, _, kind = GetCraftInfo(i)
    if name and kind ~= "header" then
      local link = (GetCraftRecipeLink and GetCraftRecipeLink(i)) or (GetCraftItemLink and GetCraftItemLink(i))
      entries[#entries + 1] = { name = name, link = link, kind = kind }
    end
  end
  recordKnown(profName, entries, rank)
end

PP:RegisterEvent("TRADE_SKILL_SHOW", function() C_Timer.After(0.1, scanTradeSkill) end)
PP:RegisterEvent("TRADE_SKILL_UPDATE", scanTradeSkill)
PP:RegisterEvent("TRADE_SKILL_LIST_UPDATE", scanTradeSkill)
PP:RegisterEvent("CRAFT_SHOW", function() C_Timer.After(0.1, scanCraft) end)
PP:RegisterEvent("CRAFT_UPDATE", scanCraft)

---------------------------------------------------------------------------
-- Merchants: remember what vendors sell for gold (unlimited stock only).
---------------------------------------------------------------------------
local function merchantInfo(i)
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = C_MerchantFrame.GetItemInfo(i)
    if info then return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
  end
  if GetMerchantItemInfo then
    local _, _, price, quantity, numAvailable, _, _, extendedCost = GetMerchantItemInfo(i)
    return price, quantity, numAvailable, extendedCost
  end
end

PP:RegisterEvent("MERCHANT_SHOW", function()
  local vendor = PP.db.vendor
  for i = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
    local link = GetMerchantItemLink(i)
    local itemID = link and tonumber(link:match("item:(%d+)"))
    local price, quantity, numAvailable, extendedCost = merchantInfo(i)
    if itemID and price and price > 0 and not extendedCost and numAvailable == -1 then
      vendor[itemID] = math.floor(price / math.max(1, quantity or 1) + 0.5)
    end
  end
end)

---------------------------------------------------------------------------
-- Trainers: real learn levels and costs (the client data only has thresholds).
---------------------------------------------------------------------------
PP:RegisterEvent("TRAINER_UPDATE", function()
  if not GetNumTrainerServices then return end
  local trainer = PP.db.trainer
  local changed = false
  for i = 1, GetNumTrainerServices() do
    local name, _, category = GetTrainerServiceInfo(i)
    if name and category ~= "header" then
      local skillName, skillRank = GetTrainerServiceSkillReq(i)
      local prof = skillName and PP.Data.ProfByName[skillName]
      local recipe = prof and prof.recipeByName[name]
      if recipe then
        trainer[recipe.id] = { learn = skillRank, cost = GetTrainerServiceCost(i) }
        changed = true
      end
    end
  end
  if changed then PP:Fire("TRAINER_UPDATED") end
end)

-- Learn level and training cost, preferring what we saw at a trainer.
function State:LearnInfo(recipe)
  local seen = PP.db.trainer[recipe.id]
  if seen and seen.learn and seen.learn > 0 then
    return seen.learn, false, seen.cost
  end
  return recipe.learn, recipe.learnEstimated, nil
end
