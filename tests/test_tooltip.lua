Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
-- A modern client's tooltip processor, captured so the test can show an item.
local postCall
Enum = Enum or {}
Enum.TooltipDataType = { Item = 0 }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) if kind == 0 then postCall = fn end end }
Boot()
Stub.PriceEverything(PP)

local function showItem(itemID)
  GameTooltip:SetText("Item " .. itemID)
  postCall(GameTooltip, { id = itemID })
  return Stub.TooltipText()
end

local function planRoute()
  PP.Window:Open("route")
  Stub.Drain()
  return truthy(PP.Window.screens.route.plan, "route planned")
end

test("installs through TooltipDataProcessor on modern clients", function()
  truthy(postCall, "post call registered")
end)

test("a reagent of your route says how many it needs and how many you have", function()
  local plan = planRoute()
  local itemID, need = next(plan.needs)
  Stub.bags[itemID] = 2
  local text = showItem(itemID)
  truthy(text:find("Your Alchemy route needs " .. need, 1, true), text)
  truthy(text:find("have 2", 1, true), text)
  Stub.bags[itemID] = nil
end)

test("items the route doesn't use get no line", function()
  local text = showItem(999999)
  truthy(not text:find("route needs", 1, true), text)
end)

test("no route planned yet: no line, and no solving from a tooltip", function()
  PP.Planner:Invalidate()
  local plan = planRoute()
  local itemID = next(plan.needs)
  PP.Planner:Invalidate()
  local text = showItem(itemID)
  truthy(not text:find("route needs", 1, true), "nothing cached")
end)

test("/pp tooltip turns it off and on", function()
  local plan = planRoute()
  local itemID = next(plan.needs)
  SlashCmdList.PROFITPATHFINDER("tooltip")
  truthy(not showItem(itemID):find("route needs", 1, true), "off")
  SlashCmdList.PROFITPATHFINDER("tooltip")
  truthy(showItem(itemID):find("route needs", 1, true), "on")
end)
