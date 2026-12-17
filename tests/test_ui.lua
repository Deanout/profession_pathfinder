Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

local function shownTexts(root)
  local out = {}
  for _, w in ipairs(Stub.frames) do
    if w._kind == "FontString" and w:IsVisible() and w._text ~= "" then
      local p = w._parent
      while p and p ~= root do p = p._parent end
      if p == root then out[#out + 1] = w._text end
    end
  end
  return table.concat(out, "\n")
end

test("/pp opens the Briefing first", function()
  SlashCmdList.PROFITPATHFINDER("")
  Stub.Drain()
  truthy(PP.Window:IsShown(), "window shown")
  eq(PP.Window.current, "briefing")
end)

test("the Legacy Board fills in", function()
  PP.Window:Open("legacy")
  Stub.Drain()
  eq(PP.Window.current, "legacy")
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("Which Legacy Points are cheapest to claim?", 1, true), "question in header")
  truthy(text:find("Cheapest unclaimed", 1, true), "summary shown")
  truthy(not PP.Window.screens.legacy.loading, "all cells finished")
  truthy(text:find("BEST", 1, true), "a best cell is marked")
end)

test("hovering every board cell builds a tooltip without errors", function()
  local screen = PP.Window.screens.legacy
  for _, row in ipairs(screen.rows) do
    for _, cell in ipairs(row.cells) do Stub.Hover(cell) end
  end
end)

test("clicking a cell opens its route", function()
  local screen = PP.Window.screens.legacy
  Stub.Click(screen.rows[1].cells[2]) -- Alchemy 225
  Stub.Drain()
  eq(PP.Window.current, "route")
  eq(PP.charDB.route.prof, 171)
  eq(PP.charDB.route.target, 225)
  local route = PP.Window.screens.route
  truthy(route.plan, "plan computed")
  eq(route.plan.from, 40, "starts at current skill")
  local shownRows = 0
  for _, row in ipairs(route.rows) do if row:IsShown() then shownRows = shownRows + 1 end end
  eq(shownRows, #route.plan.segments, "one row per segment")
end)

test("the current step is highlighted", function()
  local route = PP.Window.screens.route
  truthy(route.rows[1].current, "first row is where the player is")
end)

test("hovering and right-clicking a step excludes that recipe", function()
  local route = PP.Window.screens.route
  local row = route.rows[1]
  Stub.Hover(row)
  local id = row.segment.cand.recipe.id
  Stub.Click(row, "RightButton")
  Stub.Drain()
  truthy(PP.db.settings.excluded[id], "excluded saved")
  for _, seg in ipairs(route.plan.segments) do
    if seg.kind == "craft" then truthy(seg.cand.recipe.id ~= id, "recipe gone from route") end
  end
  truthy(route.resetExcluded:IsShown(), "reset link appears")
  Stub.Click(route.resetExcluded)
  Stub.Drain()
  eq(next(PP.db.settings.excluded), nil, "reset clears exclusions")
end)

test("toggles and target chips re-plan", function()
  local route = PP.Window.screens.route
  Stub.Click(route.toggles[5]) -- sell what I craft
  Stub.Drain()
  eq(PP.db.settings.countResale, true)
  Stub.Click(route.targets.buttons[4]) -- 300
  Stub.Drain()
  eq(route.plan.target, 300)
end)

test("profession menu switches profession", function()
  local route = PP.Window.screens.route
  Stub.Click(route.profSelect)
  route.profSelect:SetValue(197, true)
  Stub.Drain()
  eq(route.plan.prof.id, 197)
  eq(route.plan.from, 1, "tailoring not learned: from 1")
end)

test("compact layout swaps the sidebar for tabs", function()
  local f = PP.Window.frame
  f:SetSize(560, 600)
  f._scripts.OnSizeChanged(f)
  eq(PP.Window.sidebar:IsShown(), false)
  eq(PP.Window.tabs:IsShown(), true)
  Stub.Click(PP.Window.tabs.buttons[2])
  Stub.Drain()
  eq(PP.Window.current, "legacy")
  f:SetSize(900, 620)
  f._scripts.OnSizeChanged(f)
  eq(PP.Window.sidebar:IsShown(), true)
end)

test("no price source shows an empty state instead of a broken screen", function()
  local saved = Auctionator
  Auctionator = nil
  PP.Window:Open("route")
  Stub.Drain()
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("No price source", 1, true), "empty state explains")
  Auctionator = saved
end)

test("a skill-up refreshes the open route", function()
  Auctionator = Auctionator
  PP.charDB.route.prof = 171
  PP.charDB.route.target = 150
  PP.Window:Open("route")
  Stub.Drain()
  Stub.skills[1].rank = 41
  Stub.FireEvent("CHAT_MSG_SKILL")
  Stub.Drain()
  eq(PP.Window.screens.route.plan.from, 41)
end)

test("/pp toggles closed", function()
  SlashCmdList.PROFITPATHFINDER("")
  eq(PP.Window:IsShown(), false)
end)
