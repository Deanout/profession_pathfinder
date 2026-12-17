Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

-- A Classic trade skill window for Alchemy.
local frame = Stub.newWidget("Frame", "TradeSkillFrame")
frame:Hide()
GetTradeSkillLine = function() return "Alchemy", 40, 75 end
GetNumTradeSkills = function() return 0 end

local function openWindow()
  frame:Show()
  Stub.FireEvent("TRADE_SKILL_SHOW")
  Stub.Drain()
end

local Overlay = PP.RouteOverlay

test("opening the profession window shows the route panel beside it", function()
  openWindow()
  local f = truthy(Overlay.frame, "built")
  truthy(f:IsShown(), "shown")
  eq(Overlay.prof.id, 171)
  truthy(f.title._text:find("Alchemy  40 → 150", 1, true), "next milestone: " .. f.title._text)
  local seg = truthy(Overlay.segment, "has a current step")
  truthy(f.step._text:find(seg.craftCount .. "× ", 1, true), "names the craft and count")
  eq(f.stepSub._text, "Skill " .. seg.from .. " → " .. seg.to)
end)

test("reagent lines say what your bags cover", function()
  local recipe = Overlay.segment.cand.recipe
  local first = recipe.reagents[1]
  Stub.bags = {}
  Overlay:Update()
  Stub.Drain()
  local line = Overlay.frame.reagents[1]
  truthy(line:IsShown())
  eq(line.count._text, "0 / " .. first[2] * Overlay.segment.craftCount)
  truthy(Overlay.frame.cover._text:find("You can make 0", 1, true))
  for _, r in ipairs(recipe.reagents) do Stub.bags[r[1]] = 999 end
  Stub.FireEvent("BAG_UPDATE_DELAYED")
  Stub.Drain()
  truthy(Overlay.frame.cover._text:find("Your bags cover all", 1, true), Overlay.frame.cover._text)
  Stub.bags = {}
end)

test("the panel shows the next steps", function()
  local shown = 0
  for _, t in ipairs(Overlay.frame.next) do if t:IsShown() then shown = shown + 1 end end
  truthy(shown > 0, "at least one next step")
end)

test("Open route opens the Route screen for that profession", function()
  Stub.Click(Overlay.frame.open)
  Stub.Drain()
  eq(PP.Window.current, "route")
  eq(PP.charDB.route.prof, 171)
  PP.Window:Hide()
end)

test("closing the window hides the panel", function()
  frame:Hide()
  Stub.FireEvent("TRADE_SKILL_CLOSE")
  eq(Overlay.frame:IsShown(), false)
end)

test("the close button and /pp overlay turn it off and on", function()
  openWindow()
  Stub.Click(Overlay.frame.close)
  eq(Overlay.frame:IsShown(), false)
  eq(PP.db.settings.overlay, false)
  openWindow()
  eq(Overlay.frame:IsShown(), false, "stays hidden")
  SlashCmdList.PROFITPATHFINDER("overlay")
  Stub.Drain()
  eq(PP.db.settings.overlay, true)
  truthy(Overlay.frame:IsShown(), "back")
end)

test("a profession the addon doesn't track shows nothing", function()
  GetTradeSkillLine = function() return "Lockpicking", 1, 1 end
  Overlay.frame:Hide()
  openWindow()
  eq(Overlay.frame:IsShown(), false)
  GetTradeSkillLine = function() return "Alchemy", 40, 75 end
end)

test("without a price source the panel explains", function()
  local saved = Auctionator
  Auctionator = nil
  PP.Planner:Invalidate()
  openWindow()
  truthy(Overlay.frame.message:IsShown())
  truthy(Overlay.frame.message._text:find("Auctionator", 1, true))
  Auctionator = saved
end)
