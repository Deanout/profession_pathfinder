local TAILORING, ALCHEMY = 197, 171
local LINEN, BOLT = 2589, 2996

Stub.skills = { { name = "Alchemy", rank = 40, max = 75 }, { name = "Herbalism", rank = 50, max = 75 } }
Stub.UseGatherMate({ ["Herb Gathering"] = { [1429] = { Peacebloom = 30, Silverleaf = 20 } } })
Boot()
Stub.PriceEverything(PP)
local Shopping = PP.Window.screens.shopping

test("intermediates cheaper to craft are expanded into raw materials", function()
  Stub.prices[BOLT] = 1000000
  Stub.prices[LINEN] = 10
  PP.Pricing:BeginPass()
  local plan = { prof = PP.Data.ProfByID[TAILORING], needs = { [BOLT] = 10 }, unlockCost = 0 }
  local list, totals = Shopping.BuildList(plan)
  local byID = {}
  for _, line in ipairs(list) do byID[line.itemID] = line end
  eq(byID[BOLT].section, "craft")
  eq(byID[LINEN].section, "ah")
  eq(byID[LINEN].need, 20, "2 linen per bolt")
  eq(totals.buy, 200, "only the linen is bought")
  Stub.PriceEverything(PP)
end)

test("bags and gathering move items into the covered section", function()
  local plan = { prof = PP.Data.ProfByID[ALCHEMY], needs = { [2447] = 10, [765] = 10, [3371] = 5 }, unlockCost = 0,
    supply = PP.Supply:Snapshot({ inventory = true, gathering = false }) }
  plan.supply.gather = { [765] = 4 }
  Stub.bags[2447] = 12
  Stub.prices[3371] = nil -- Empty Vial: not on the AH, so the vendor sells it
  PP.Pricing:BeginPass()
  local list, totals = Shopping.BuildList(plan)
  local byID = {}
  for _, line in ipairs(list) do byID[line.itemID] = line end
  eq(byID[2447].section, "covered")
  eq(byID[765].buy, 6, "10 needed - 4 gathered")
  eq(byID[3371].section, "vendor", "Empty Vial from a vendor")
  truthy(totals.fromBags > 0 and totals.fromGather > 0)
  Stub.bags = {}
end)

test("the Shopping screen renders the current route's list", function()
  PP.charDB.route.prof, PP.charDB.route.target = ALCHEMY, 150
  PP.Window:Open("shopping")
  Stub.Drain()
  eq(PP.Window.current, "shopping")
  truthy(Shopping.plan, "plan loaded")
  local shown = 0
  for _, row in ipairs(Shopping.rows) do if row:IsShown() then shown = shown + 1 end end
  truthy(shown > 0, "rows shown")
  truthy(Shopping.context:GetText():find("Alchemy  40", 1, true), Shopping.context:GetText())
  for _, row in ipairs(Shopping.rows) do if row:IsShown() then Stub.Hover(row) end end
end)

test("the gathering card shows what you'll gather here", function()
  local body = Shopping.gather.body:GetText()
  truthy(body:find("you'll likely gather", 1, true), body)
  truthy(Shopping.gather.basis:GetText():find("GatherMate2", 1, true))
end)

test("changing questing hours re-plans with more gathering", function()
  local before = Shopping.plan.supply.gather[2447] or 0
  Stub.Click(Shopping.gather.hours.buttons[4]) -- 8h
  Stub.Drain()
  eq(PP.db.settings.gatherHours, 8)
  truthy((Shopping.plan.supply.gather[2447] or 0) > before, "more peacebloom expected")
end)

test("export writes the AH items to an Auctionator list with quantities", function()
  truthy(Shopping.export:IsShown(), "export available")
  Stub.Click(Shopping.export)
  local terms = truthy(Stub.shoppingLists["Profit Pathfinder"], "list created")
  truthy(#terms > 0, "has terms")
  for _, line in ipairs(Shopping.list) do
    if line.section == "ah" then
      local found = false
      for _, t in ipairs(terms) do
        if t:find('"' .. PP.Data.ItemName(line.itemID) .. '"', 1, true) and t:find(tostring(line.buy) .. "$") then found = true end
      end
      truthy(found, "term for " .. PP.Data.ItemName(line.itemID))
    end
  end
  truthy(Shopping.exportStatus:GetText():find("✓", 1, true))
end)

test("without gathering skills the card says what one would save", function()
  Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
  Stub.FireEvent("SKILL_LINES_CHANGED")
  Stub.Drain()
  local body = Shopping.gather.body:GetText()
  truthy(body:find("Herbalism could cover", 1, true), body)
end)

test("looting into bags refreshes the list", function()
  Stub.bags[3371] = 500
  Stub.FireEvent("BAG_UPDATE_DELAYED")
  Stub.Drain()
  for _, line in ipairs(Shopping.list) do
    if line.itemID == 3371 then eq(line.section, "covered") end
  end
  Stub.bags = {}
end)
