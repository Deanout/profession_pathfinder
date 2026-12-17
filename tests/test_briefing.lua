Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

local Briefing = PP.Window.screens.briefing
local OK = { tone = "success", label = "Seen today", source = "Auctionator" }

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

---------------------------------------------------------------------------
-- Recommendation priority
---------------------------------------------------------------------------
local fakePlan = {
  prof = { id = 171, name = "Alchemy" }, from = 40, target = 75, spend = 12000, points = 0,
  segments = { { kind = "craft", from = 40, to = 52, craftCount = 14,
    cand = { recipe = { name = "Minor Healing Potion", product = 118 } } } },
}
local legacyPlan = { prof = { id = 197, name = "Tailoring" }, from = 1, target = 150, spend = 380000, points = 1 }

test("no recent scan comes first", function()
  local rec = Briefing.Recommend({ fresh = { tone = "danger", label = "No recent scan", detail = "Scan." },
    route = { plan = fakePlan, active = true } })
  eq(rec.kind, "scan")
  eq(rec.action.screen, "health")
end)

test("an active route says what to craft next", function()
  local rec = Briefing.Recommend({ fresh = OK, route = { plan = fakePlan, active = true }, legacyBest = legacyPlan })
  eq(rec.kind, "route")
  eq(rec.title, "Make 14× Minor Healing Potion")
  truthy(rec.body:find("Alchemy 40 → 52, on the way to 75", 1, true), rec.body)
  eq(rec.action.screen, "route")
end)

test("a route that starts with training says so", function()
  local plan = setmetatable({ segments = { { kind = "train", rank = { name = "Expert", cap = 225 }, at = 150 } } },
    { __index = fakePlan })
  eq(Briefing.Recommend({ fresh = OK, route = { plan = plan, active = true } }).title, "Train Expert Alchemy")
end)

test("without an active route, the cheapest Legacy Point", function()
  local rec = Briefing.Recommend({ fresh = OK, route = { plan = fakePlan, active = false }, legacyBest = legacyPlan,
    claimed = 0, total = 18 })
  eq(rec.kind, "legacy")
  eq(rec.title, "Level Tailoring to 150")
  eq(rec.action.args.prof, 197)
  eq(rec.action.args.target, 150)
end)

test("with every point claimed, money: craft or farm, whichever pays", function()
  local craft = { profit = 5000, recipe = { name = "Elixir", prof = 171 } }
  local farm = { name = "Westfall", perHour = 500000 }
  local base = { fresh = OK, claimed = 18, total = 18 }
  base.bestCraft, base.bestFarm = craft, nil
  eq(Briefing.Recommend(base).kind, "profit")
  base.bestFarm = farm
  eq(Briefing.Recommend(base).kind, "farm", "50s a craft loses to 50g an hour")
  base.bestCraft, base.bestFarm = nil, nil
  eq(Briefing.Recommend(base).kind, "done")
end)

---------------------------------------------------------------------------
-- Screen
---------------------------------------------------------------------------
test("the Briefing opens on /pp and recommends continuing your route", function()
  SlashCmdList.PROFITPATHFINDER("")
  Stub.Drain()
  eq(PP.Window.current, "briefing")
  eq(Briefing.recommendation.kind, "route", "Alchemy 40 is being leveled")
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("What should I do right now?", 1, true))
  truthy(text:find("Next step", 1, true))
  truthy(text:find("of 18 claimed", 1, true), "legacy card")
  truthy(not text:find("Working it out", 1, true), "finished loading")
end)

test("the hero button opens the route", function()
  Stub.Click(Briefing.hero.action)
  Stub.Drain()
  eq(PP.Window.current, "route")
end)

test("cards and footer link to their screens", function()
  for _, case in ipairs({ { Briefing.cards.legacy.link, "legacy" }, { Briefing.cards.money.link, "profit" },
    { Briefing.cards.farm.link, "farm" }, { Briefing.footer, "health" } }) do
    PP.Window:Open("briefing")
    Stub.Drain()
    Stub.Click(case[1])
    Stub.Drain()
    eq(PP.Window.current, case[2])
  end
end)

test("the money card names the best craft you know", function()
  local recipe = PP.Data.Recipes[1245246] -- Minor Arcane Elixir
  PP.charDB.known = PP.charDB.known or {}
  PP.State:KnownSet()[recipe.id] = true
  Stub.prices[recipe.product] = 900000
  PP.Window:Open("briefing")
  Stub.Drain()
  truthy(Briefing.bestCraft, "found a craft")
  eq(Briefing.bestCraft.recipe.id, recipe.id)
  truthy(Briefing.cards.money.title._text:find("per craft", 1, true))
end)

test("without a price source the Briefing explains instead of breaking", function()
  local saved = Auctionator
  Auctionator = nil
  PP.Window:Open("briefing")
  Stub.Drain()
  truthy(shownTexts(PP.Window.frame):find("No price source", 1, true))
  Auctionator = saved
end)

test("compact layout stacks the cards", function()
  PP.Window:Open("briefing")
  Stub.Drain()
  Briefing:Layout(500, 600, true)
  Briefing:Layout(900, 600, false)
end)
