Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

-- Scale the AH price of everything Alchemy makes, then re-plan the open route.
local function productsAt(factor)
  for _, recipe in ipairs(PP.Data.ProfByID[171].recipes) do
    if recipe.product then
      local sell = (PP.Data.Items[recipe.product] or {}).sell or 1
      Stub.prices[recipe.product] = math.max(1, math.floor(sell * factor))
    end
  end
  PP.Planner:Invalidate()
  PP.Window:Open("route")
  PP.Window.screens.route:Refresh()
  Stub.Drain()
  return PP.Window.screens.route
end

test("selling for more than you spend shows the profit", function()
  PP.charDB.route = { prof = 171, target = 75 }
  local route = productsAt(1000)
  local plan = route.plan
  truthy(plan.profit > 0, "profitable at these prices")
  eq(plan.profit, plan.resale - plan.spend)
  local stat = route.stats.resale
  eq(stat.label._text, "Profit if you sell")
  truthy(stat.value._text:sub(1, 1) == "+", "signed +")
  truthy(stat.hint._text:find("spend", 1, true) and stat.hint._text:find("sell for", 1, true), "shows both sides")
  Stub.Hover(stat)
  local tt = Stub.TooltipText()
  truthy(tt:find("You end up with", 1, true), tt)
end)

test("selling for less than you spend shows the net cost", function()
  local route = productsAt(0.01)
  truthy(route.plan.profit < 0, "loses money: spend " .. route.plan.spend .. " resale " .. route.plan.resale)
  eq(route.stats.resale.label._text, "Net cost if you sell")
  truthy(route.stats.resale.value._text:sub(1, 1) ~= "-", "a cost, not a negative number")
  Stub.Hover(route.stats.resale)
  truthy(Stub.TooltipText():find("Leveling costs you", 1, true))
end)

test("a route whose crafts don't sell says so", function()
  local route = PP.Window.screens.route
  route.plan.resale, route.plan.profit = 0, -route.plan.spend
  route:Render()
  eq(route.stats.resale.label._text, "If you sell")
  eq(route.stats.resale.hint._text, "nothing to sell")
end)
