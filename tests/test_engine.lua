Boot()
Stub.PriceEverything(PP)

local TAILORING, ALCHEMY, ENCHANTING = 197, 171, 333

-- Recipe shaped like the generated data, for model tests.
local function fake(learn, yellow, gray)
  return { learn = learn, yellow = yellow, green = math.floor((yellow + gray) / 2), gray = gray }
end

test("skill-up chance follows the Classic color bands", function()
  local r = fake(10, 30, 50)
  eq(PP.SkillUp.Chance(r, 9), 0, "below learn")
  eq(PP.SkillUp.Chance(r, 10), 1, "orange at learn")
  eq(PP.SkillUp.Chance(r, 29), 1, "orange until yellow")
  eq(PP.SkillUp.Chance(r, 30), 1, "yellow starts at 100%")
  near(PP.SkillUp.Chance(r, 40), 0.5, 1e-9, "halfway to gray")
  eq(PP.SkillUp.Chance(r, 50), 0, "gray")
  eq(PP.SkillUp.Color(r, 9), nil)
  eq(PP.SkillUp.Color(r, 10), "orange")
  eq(PP.SkillUp.Color(r, 35), "yellow")
  eq(PP.SkillUp.Color(r, 45), "green")
  eq(PP.SkillUp.Color(r, 50), "gray")
end)

test("Working Overtime raises chance but never past 100%", function()
  local r = fake(1, 10, 20)
  near(PP.SkillUp.Chance(r, 15, nil, 0.2), 0.6, 1e-9)
  eq(PP.SkillUp.Chance(r, 5, nil, 0.2), 1)
end)

test("recipes whose yellow equals gray don't divide by zero", function()
  local r = fake(10, 20, 20)
  eq(PP.SkillUp.Chance(r, 19), 1)
  eq(PP.SkillUp.Chance(r, 20), 0)
end)

test("money formatting", function()
  eq(PP.FormatMoney(123456, { plain = true }), "12g 34s")
  eq(PP.FormatMoney(10203, { plain = true }), "1g 2s 3c")
  eq(PP.FormatMoney(0, { plain = true }), "0c")
  eq(PP.FormatMoney(-250, { plain = true }), "-2s 50c")
  eq(PP.FormatMoney(nil), "—")
end)

-- Structural checks every route must pass.
local function checkPlan(plan)
  truthy(not plan.gapAt, "unexpected gap at " .. tostring(plan.gapAt))
  local skill, spend, crafts = plan.from, 0, 0
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" then
      eq(seg.from, skill, "segments are contiguous")
      truthy(seg.to > seg.from, "segment advances")
      truthy(seg.cand.learn <= seg.from, seg.cand.recipe.name .. " used before it can be learned")
      truthy(seg.to - 1 < seg.cand.recipe.gray, seg.cand.recipe.name .. " used while gray")
      truthy(not seg.cand.recipe.cooldown, "cooldown recipes are skipped")
      truthy(seg.craftCount >= 1, "at least one craft")
      spend = spend + seg.spend
      crafts = crafts + seg.craftCount
      skill = seg.to
    end
  end
  eq(skill, plan.target, "route reaches the target")
  eq(plan.spend, spend + plan.unlockCost, "spend adds up")
  eq(plan.crafts, crafts, "crafts add up")
  truthy(plan.spend > 0, "costs something")
end

for _, case in ipairs({
  { TAILORING, 1, 150 }, { TAILORING, 150, 300 }, { ALCHEMY, 1, 300 }, { ENCHANTING, 1, 225 },
}) do
  test("route is valid: prof " .. case[1] .. " " .. case[2] .. "->" .. case[3], function()
    checkPlan(SolveNow(case[1], case[2], case[3]))
  end)
end

test("a route crossing rank caps includes training steps", function()
  local plan = SolveNow(TAILORING, 1, 150)
  local trains = {}
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "train" then trains[#trains + 1] = seg.rank.name .. "@" .. seg.at end
  end
  eq(#trains, 1, "one training step between 1 and 150")
  truthy(trains[1]:match("^Journeyman@7%d$"), "Journeyman around 75, got " .. tostring(trains[1]))
end)

test("cheaper prices for one recipe's reagents pull the route toward it", function()
  local before = SolveNow(TAILORING, 1, 50)
  -- Make linen nearly free: linen recipes should dominate and the total should drop.
  local linen = 2589
  local old = Stub.prices[linen]
  Stub.prices[linen] = 1
  PP.Planner:Invalidate()
  local after = SolveNow(TAILORING, 1, 50)
  Stub.prices[linen] = old
  truthy(after.spend < before.spend, "cheaper linen lowers the cost")
end)

test("Working Overtime never makes a route more expensive", function()
  local base = SolveNow(ALCHEMY, 1, 150, { bonus = 0 })
  local boosted = SolveNow(ALCHEMY, 1, 150, { bonus = 0.2 })
  truthy(boosted.crafts <= base.crafts, "fewer or equal crafts")
end)

test("excluding a recipe removes it from the route", function()
  local plan = SolveNow(TAILORING, 1, 75)
  local first = plan.segments[1].cand.recipe.id
  local again = SolveNow(TAILORING, 1, 75, { excluded = { [first] = true } })
  for _, seg in ipairs(again.segments) do
    if seg.kind == "craft" then truthy(seg.cand.recipe.id ~= first, "excluded recipe still used") end
  end
end)

test("'only recipes I know' with nothing known leaves a gap, not a crash", function()
  local plan = SolveNow(TAILORING, 1, 150, { onlyKnown = true, known = {} })
  eq(plan.gapAt, 1, "gap starts at the beginning")
  eq(#plan.segments, 0)
end)

test("missing prices produce a gap that names the missing items", function()
  Stub.ClearPrices()
  PP.db.vendor = {}
  local plan = SolveNow(TAILORING, 1, 150)
  truthy(plan.gapAt, "expected a gap without prices")
  truthy(#plan.missing > 0, "missing items listed")
  Stub.PriceEverything(PP)
end)

test("counting resale never raises net cost", function()
  local gross = SolveNow(TAILORING, 1, 150, { countResale = false })
  local net = SolveNow(TAILORING, 1, 150, { countResale = true })
  truthy(net.net <= gross.net, "optimizing for net cost can't do worse on net cost")
end)

test("vendor reagents are priced at the vendor, not the AH", function()
  local vial = 3371 -- Empty Vial, sold by vendors
  Stub.prices[vial] = 999999
  PP.Pricing:BeginPass()
  local price, source = PP.Pricing:BuyPrice(vial)
  eq(source, "Vendor")
  eq(price, PP.Data.Items[vial].buy)
end)

test("intermediates can be priced as crafted (bolts from cloth)", function()
  local bolt, linen = 2996, 2589 -- Bolt of Linen Cloth <- 2 Linen Cloth
  Stub.prices[bolt] = 1000000
  Stub.prices[linen] = 10
  PP.Pricing:BeginPass()
  local price, source = PP.Pricing:BuyPrice(bolt, TAILORING)
  eq(source, "Crafted")
  eq(price, 20)
  Stub.PriceEverything(PP)
end)

test("Forever's high-level recipes come from patterns, and routes use them", function()
  local plan = SolveNow(TAILORING, 150, 300)
  local kinds = {}
  for _, seg in ipairs(plan.segments) do
    if seg.unlockKind then kinds[seg.unlockKind] = true end
  end
  truthy(kinds.vendor or kinds.favor, "uses a vendor or Favor pattern")
  if kinds.vendor then truthy(plan.unlockCost > 0, "vendor patterns cost gold") end
end)

test("without patterns, high Tailoring can't be routed", function()
  local plan = SolveNow(TAILORING, 150, 300, { vendorRecipes = false, includeBuyable = false })
  truthy(plan.gapAt, "expected a gap")
end)

test("a pattern's one-time cost is charged once per run, not per craft", function()
  local plan = SolveNow(TAILORING, 150, 300)
  local seen = {}
  for _, seg in ipairs(plan.segments) do
    if seg.unlockCost then
      truthy(not seen[seg.cand.recipe.id], "unlock charged twice for " .. seg.cand.recipe.name)
      seen[seg.cand.recipe.id] = true
    end
  end
end)

test("an expensive pattern isn't bought to save pennies", function()
  -- Price every vendor pattern absurdly high: the route should avoid them where trainer recipes exist.
  for _, r in ipairs(PP.Data.ProfByID[TAILORING].recipes) do
    if r.recipeKind == "vendor" then PP.db.vendor[r.recipeItem] = 100000000 end
  end
  local plan = SolveNow(TAILORING, 1, 200)
  for _, seg in ipairs(plan.segments) do
    truthy(seg.unlockKind ~= "vendor", "bought " .. (seg.cand and seg.cand.recipe.name or "?"))
  end
  PP.db.vendor = {}
end)

for _, prof in ipairs(PP.Data.Professions) do
  test("default settings route " .. prof.name .. " 1->300", function()
    PP.db.vendor = {}
    local plan = SolveNow(prof.id, 1, 300)
    truthy(not plan.gapAt, "gap at " .. tostring(plan.gapAt) .. "-" .. tostring(plan.gapEnd))
  end)
end
