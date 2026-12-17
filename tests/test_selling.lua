-- Realistic selling: the AH takes only a few of each item.
Stub.skills = { { name = "Tailoring", rank = 1, max = 75 } }
Boot()
Stub.PriceEverything(PP)
local TAILORING = 197

local function soldByRecipe(plan)
  local sold, batches = {}, {}
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" then
      local id = seg.cand.recipe.id
      sold[id] = (sold[id] or 0) + seg.sold
      if seg.batch then batches[id] = (batches[id] or 0) + 1 end
    end
  end
  return sold, batches
end

test("no recipe sells more than the limit on the AH", function()
  for _, limit in ipairs({ 1, 2, 5 }) do
    for _, countResale in ipairs({ false, true }) do
      local plan = SolveNow(TAILORING, 1, 150, { countResale = countResale, sellLimit = limit })
      local sold, batches = soldByRecipe(plan)
      for id, n in pairs(sold) do truthy(n <= limit, "recipe " .. id .. " sells " .. n .. " > " .. limit) end
      for id, n in pairs(batches) do eq(n, 1, "one sell batch per recipe") end
    end
  end
end)

test("sell batches are exactly the limit and the rest is vendored", function()
  local plan = SolveNow(TAILORING, 1, 150, { countResale = true, sellLimit = 2 })
  local resale = 0
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" then
      if seg.batch then eq(seg.craftCount, 2) eq(seg.sold, 2) end
      resale = resale + seg.sold * seg.cand.resale + (seg.craftCount - seg.sold) * seg.cand.vendorResale
    end
  end
  near(plan.resale, resale, 1e-6)
end)

test("a valuable item gets a sell batch, then the route goes back to the cheap recipe", function()
  -- Make one mid-level craft worth a fortune on the AH.
  local target
  for _, r in ipairs(PP.Data.ProfByID[TAILORING].recipes) do
    if r.name == "Gray Woolen Shirt" then target = r end
  end
  truthy(target, "recipe exists")
  Stub.prices[target.product] = 5000000
  PP.Pricing:BeginPass()
  local plan = SolveNow(TAILORING, 1, 150, { countResale = true, sellLimit = 2 })
  local batch, after
  for i, seg in ipairs(plan.segments) do
    if seg.kind == "craft" and seg.cand.recipe.id == target.id then
      if seg.batch then batch = seg else after = seg end
    end
  end
  truthy(batch, "sells a batch of the valuable shirt")
  eq(batch.craftCount, 2)
  eq(after, nil, "doesn't keep crafting it once the AH is saturated")
  truthy(plan.profit > 0, "the batch pays for the route")
  Stub.prices[target.product] = math.floor((PP.Data.Items[target.product].sell or 1) * 4)
end)

test("with no limit every craft sells, like before", function()
  local plan = SolveNow(TAILORING, 1, 150, { countResale = true, sellLimit = math.huge })
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" then
      truthy(not seg.batch, "no batches without a limit")
      if seg.cand.resale > seg.cand.vendorResale then eq(seg.sold, seg.craftCount) end
    end
  end
end)

test("the realistic route never does worse than ignoring resale", function()
  local gross = SolveNow(TAILORING, 1, 150, { countResale = false, sellLimit = 2 })
  local net = SolveNow(TAILORING, 1, 150, { countResale = true, sellLimit = 2 })
  truthy(net.net <= gross.net, net.net .. " > " .. gross.net)
end)

---------------------------------------------------------------------------
-- Screen
---------------------------------------------------------------------------
test("the Sell up to control re-plans and marks sell batches", function()
  PP.db.settings.countResale = true
  PP.charDB.route = { prof = TAILORING, target = 150 }
  PP.Window:Open("route")
  Stub.Drain()
  local route = PP.Window.screens.route
  eq(route.sellLimit.value, 2, "default 2")
  eq(route.plan.sellLimit, 2)
  Stub.Click(route.sellLimit.buttons[3]) -- 5
  Stub.Drain()
  eq(PP.db.settings.sellLimit, 5)
  eq(route.plan.sellLimit, 5)
  local badge = false
  for _, row in ipairs(route.rows) do
    if row:IsShown() and row.segment and row.segment.batch then
      for _, b in ipairs(row.badges) do
        if b:IsShown() and b.label._text == "SELL ON AH" then badge = true end
      end
    end
    if row:IsShown() then Stub.Hover(row) end
  end
  truthy(badge, "a sell batch is badged")
  Stub.Hover(route.stats.resale)
  truthy(Stub.TooltipText():find("up to 5 of each item", 1, true))
  Stub.Click(route.sellLimit.buttons[4]) -- All
  Stub.Drain()
  eq(PP.db.settings.sellLimit, 0)
  eq(route.plan.sellLimit, math.huge)
  Stub.Hover(route.stats.resale)
  truthy(Stub.TooltipText():find("buys every craft", 1, true))
end)
