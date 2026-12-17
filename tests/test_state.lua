Stub.skills = { { name = "Tailoring", rank = 160, max = 225 }, { name = "Cooking", rank = 40, max = 75 } }
Boot()

test("generated data is indexed", function()
  eq(#PP.Data.LegacyProfessions(), 6)
  truthy(#PP.Data.ProfByID[197].recipes > 100, "tailoring has recipes")
  truthy(PP.Data.ProducedBy[2996], "bolt of linen has a producer")
  for _, prof in ipairs(PP.Data.Professions) do
    for _, r in ipairs(prof.recipes) do
      truthy(r.learn >= 1 and r.learn <= r.yellow, r.name .. ": learn in range")
      truthy(r.yellow <= r.green and r.green <= r.gray, r.name .. ": thresholds ordered")
      truthy(#r.reagents > 0, r.name .. ": has reagents")
    end
  end
end)

test("skills are read on login", function()
  local tailoring = truthy(PP.State:Skill(197), "tailoring found")
  eq(tailoring.rank, 160)
  eq(PP.State:Skill(185).rank, 40)
  eq(PP.State:Skill(171), nil, "no alchemy")
end)

test("reaching a milestone claims it for the account", function()
  truthy(PP.Legacy:IsClaimed(197, 150), "150 claimed")
  eq(PP.Legacy:IsClaimed(197, 225), false, "225 not yet")
  eq(PP.Legacy:Claim(197, 150).by, "Tester-Realm")
  local claimed, total = PP.Legacy:Counts()
  eq(claimed, 1)
  eq(total, 18)
end)

test("secondary skills never claim Legacy Points", function()
  Stub.skills[2].rank = 300
  Stub.FireEvent("SKILL_LINES_CHANGED")
  Stub.Drain()
  eq(PP.db.legacy[185] and PP.db.legacy[185][150], nil)
end)

test("a skill-up past a milestone claims it", function()
  Stub.skills[1].rank = 225
  Stub.FireEvent("CHAT_MSG_SKILL")
  Stub.Drain()
  truthy(PP.Legacy:IsClaimed(197, 225))
end)

test("manual claims toggle", function()
  PP.Legacy:SetClaimed(171, 300, true)
  truthy(PP.Legacy:Claim(171, 300).manual)
  PP.Legacy:SetClaimed(171, 300, false)
  eq(PP.Legacy:IsClaimed(171, 300), false)
end)

test("points between skills count only unclaimed milestones", function()
  eq(PP.Legacy:PointsBetween(171, 1, 300), 3)
  eq(PP.Legacy:PointsBetween(197, 1, 300), 1, "150 and 225 already claimed")
  eq(PP.Legacy:PointsBetween(185, 1, 300), 0, "cooking gives none")
end)

test("known recipes are read from the trade skill window", function()
  GetTradeSkillLine = function() return "Tailoring", 225, 225 end
  GetNumTradeSkills = function() return 3 end
  GetTradeSkillInfo = function(i)
    if i == 1 then return "Cloth", "header" end
    if i == 2 then return "Bolt of Linen Cloth", "trivial" end
    return "Some Renamed Recipe", "optimal"
  end
  GetTradeSkillRecipeLink = function(i)
    if i == 3 then return "|cffffd000|Henchant:3915|h[Brown Linen Shirt]|h|r" end
  end
  Stub.FireEvent("TRADE_SKILL_UPDATE")
  truthy(PP.State:Knows(2963), "matched by name: Bolt of Linen Cloth")
  truthy(PP.State:Knows(3915), "matched by link spell ID")
end)

test("merchants record unlimited gold-priced items only", function()
  GetMerchantNumItems = function() return 2 end
  GetMerchantItemLink = function(i) return "|Hitem:" .. (i == 1 and 3371 or 4291) .. ":0|h" end
  GetMerchantItemInfo = function(i)
    if i == 1 then return "Empty Vial", 0, 18, 1, -1, true, true, false end
    return "Silken Thread", 0, 450, 1, 5, true, true, false -- limited stock
  end
  Stub.FireEvent("MERCHANT_SHOW")
  eq(PP.db.vendor[3371], 18)
  eq(PP.db.vendor[4291], nil)
  PP.Pricing:BeginPass()
  eq(PP.Pricing:VendorPrice(3371), 18, "seen price beats seed data")
end)

test("trainers replace estimated learn levels", function()
  local recipe
  for _, r in ipairs(PP.Data.ProfByID[197].recipes) do
    if r.learnEstimated then recipe = r break end
  end
  truthy(recipe, "an estimated tailoring recipe exists")
  GetNumTrainerServices = function() return 1 end
  GetTrainerServiceInfo = function() return recipe.name, nil, "available" end
  GetTrainerServiceSkillReq = function() return "Tailoring", 77, true end
  GetTrainerServiceCost = function() return 1500 end
  Stub.FireEvent("TRAINER_UPDATE")
  local learn, estimated, cost = PP.State:LearnInfo(recipe)
  eq(learn, 77)
  eq(estimated, false)
  eq(cost, 1500)
end)
