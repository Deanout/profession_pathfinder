Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

local ELIXIR = 1245246 -- Minor Arcane Elixir: 1 Peacebloom + 1 Empty Vial -> item 247754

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

local function evaluate(recipeID)
  local e
  PP:RunAsync("test-eval", function()
    PP.Pricing:BeginPass()
    return PP.Profit:Evaluate(PP.Data.Recipes[recipeID])
  end, function(result) e = result end)
  Stub.Drain()
  return e
end

-- Synthetic evaluations for the pure ranking helpers.
local function fake(learn, profit, access)
  return { recipe = { name = "R" .. learn .. "/" .. profit }, learn = learn, profit = profit,
    access = access or "trainer" }
end

---------------------------------------------------------------------------
-- Engine
---------------------------------------------------------------------------
test("a craft's profit is sale value after the AH cut minus reagent cost", function()
  local recipe = PP.Data.Recipes[ELIXIR]
  Stub.prices[recipe.product] = 1000
  local e = truthy(evaluate(ELIXIR))
  eq(e.revenue, 950, "5% AH cut")
  eq(e.channel, "AH")
  truthy(e.cost > 0, "reagents cost something")
  eq(e.profit, e.revenue - e.cost)
  truthy(PP.Profit.Priced(e), "fully priced")
end)

test("a reagent without a price makes the craft unrankable", function()
  local saved = Stub.prices[2447]
  Stub.prices[2447] = nil
  local e = truthy(evaluate(ELIXIR))
  eq(e.unpriced and e.unpriced[1], 2447)
  eq(PP.Profit.Priced(e), false)
  Stub.prices[2447] = saved
end)

test("recipes without a product (enchants) are skipped", function()
  eq(PP.Profit:Evaluate({ reagents = {} }), nil)
end)

test("filters: make now, learnable at your skill, any skill", function()
  local evals = { fake(1, 100, "known"), fake(30, 200), fake(120, 900) }
  eq(#PP.Profit.Filter(evals, "now", 40), 1)
  eq(#PP.Profit.Filter(evals, "learnable", 40), 2)
  eq(#PP.Profit.Filter(evals, "all", 40), 3)
end)

test("best profit by skill only counts recipes learnable by then", function()
  local buckets = PP.Profit.BestBySkill({ fake(10, 100), fake(60, 500), fake(280, 50) })
  eq(#buckets, 12)
  eq(buckets[1].best.profit, 100, "by 25")
  eq(buckets[3].best.profit, 500, "by 75")
  eq(buckets[12].best.profit, 500, "a later, cheaper craft doesn't replace it")
end)

test("jumps mark where the best available profit rises sharply", function()
  local jumps = PP.Profit.Jumps({
    fake(10, 3000), fake(20, 3100), -- too small a gain to count
    fake(80, 9000), fake(150, 9500), fake(200, 30000), fake(250, -100),
  })
  eq(#jumps, 3)
  eq(jumps[1].skill, 10)
  eq(jumps[2].skill, 80)
  eq(jumps[3].skill, 200)
  eq(jumps[3].gain, 21000)
end)

test("sorts by profit, margin and fresh prices", function()
  local a = { profit = 100, margin = 2, ageDays = 5 }
  local b = { profit = 300, margin = 0.5, ageDays = 0 }
  local c = { profit = 200, margin = 1 }
  eq(PP.Profit.Sort({ a, b, c }, "profit")[1], b)
  eq(PP.Profit.Sort({ a, b, c }, "margin")[1], a)
  local fresh = PP.Profit.Sort({ a, b, c }, "fresh")
  eq(fresh[1], b)
  eq(fresh[3], c, "never seen goes last")
end)

test("with TSM, sale rate ranks what sells and shows on the row", function()
  TSM_API = { GetCustomPriceValue = function(price, item)
    if price:find("SaleRate", 1, true) then return item == "i:" .. PP.Data.Recipes[ELIXIR].product and 420 or 50 end
    return Stub.prices[tonumber(item:match("%d+"))]
  end }
  local e = truthy(evaluate(ELIXIR))
  near(e.saleRate, 0.42)
  local sorted = PP.Profit.Sort({ { profit = 900, saleRate = 0.05 }, e }, "fresh")
  eq(sorted[1], e, "higher sale rate first")
  PP.Window:Open("profit", { prof = 171, filter = "learnable" })
  Stub.Drain()
  truthy(shownTexts(PP.Window.frame):find("42% of listings sell", 1, true), "row shows the rate")
  TSM_API = nil
end)

---------------------------------------------------------------------------
-- Market screen
---------------------------------------------------------------------------
test("Market compares every profession and names the best one", function()
  -- Make one craft clearly the best at 300.
  Stub.prices[PP.Data.Recipes[ELIXIR].product] = 5000000
  PP.Window:Open("market")
  Stub.Drain()
  eq(PP.Window.current, "market")
  local screen = PP.Window.screens.market
  truthy(screen.table, "table computed")
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("Which profession pays best at each skill level?", 1, true), "question in header")
  truthy(not text:find("Comparing professions", 1, true), "finished loading")
  eq(screen.hero.title._text, "Alchemy")
  truthy(screen.hero.body._text:find("Minor Arcane Elixir", 1, true), "names the craft")
end)

test("hovering every Market cell builds a tooltip without errors", function()
  for _, row in ipairs(PP.Window.screens.market.rows) do
    for _, cell in ipairs(row.cells) do Stub.Hover(cell) end
  end
end)

test("clicking a Market cell opens that profession's crafts", function()
  local screen = PP.Window.screens.market
  local tailoring
  for _, row in ipairs(screen.rows) do if row.prof.id == 197 then tailoring = row end end
  Stub.Click(tailoring.cells[2])
  Stub.Drain()
  eq(PP.Window.current, "profit")
  eq(PP.charDB.profit.prof, 197)
  eq(PP.charDB.profit.filter, "all")
  eq(PP.Window.screens.profit.evalProf, 197)
end)

---------------------------------------------------------------------------
-- Profit screen
---------------------------------------------------------------------------
test("Profit lists crafts with the most profitable first", function()
  PP.Window:Open("profit", { prof = 171, filter = "learnable" })
  Stub.Drain()
  local screen = PP.Window.screens.profit
  eq(screen.evalProf, 171)
  truthy(screen.shown > 0, "rows shown")
  eq(screen.rows[1].eval.recipe.id, ELIXIR, "the 50g elixir leads")
  for i = 2, screen.shown do
    truthy(screen.rows[i - 1].eval.profit >= screen.rows[i].eval.profit, "sorted by profit")
  end
  truthy(screen.chart:IsShown(), "chart shown")
  truthy(screen.chart.jump._text:find("Best at your skill", 1, true), "summary line")
end)

test("hovering Profit rows and chart bars builds tooltips without errors", function()
  local screen = PP.Window.screens.profit
  for i = 1, screen.shown do Stub.Hover(screen.rows[i]) end
  for _, bar in ipairs(screen.chart.bars) do Stub.Hover(bar) end
end)

test("Profit filters and sort are saved per character", function()
  local screen = PP.Window.screens.profit
  local learnable = screen.shown
  Stub.Click(screen.filter.buttons[3]) -- any skill
  eq(PP.charDB.profit.filter, "all")
  truthy(screen.shown >= learnable, "any skill shows at least as many")
  Stub.Click(screen.filter.buttons[1]) -- make now: nothing known yet
  eq(screen.shown, 0)
  truthy(screen.empty:IsShown(), "empty state explains")
  Stub.Click(screen.filter.buttons[2])
  Stub.Click(screen.sort.buttons[2]) -- margin
  eq(PP.charDB.profit.sort, "margin")
  for i = 2, screen.shown do
    truthy((screen.rows[i - 1].eval.margin or 0) >= (screen.rows[i].eval.margin or 0), "sorted by margin")
  end
end)

test("Profit without a price source shows an empty state", function()
  local saved = Auctionator
  Auctionator = nil
  PP.Window:Open("profit")
  Stub.Drain()
  truthy(shownTexts(PP.Window.frame):find("No price source", 1, true))
  Auctionator = saved
end)

---------------------------------------------------------------------------
-- Data Health screen
---------------------------------------------------------------------------
test("Data Health lists unpriced items first", function()
  Stub.prices[2447] = nil -- Peacebloom
  PP.Window:Open("health")
  Stub.Drain()
  local screen = PP.Window.screens.health
  truthy(screen.unpriced, "unpriced items collected")
  local found = false
  for _, id in ipairs(screen.unpriced) do if id == 2447 then found = true end end
  truthy(found, "Peacebloom is unpriced")
  local first = screen.checks[1]
  truthy(first.status == "warn" or first.status == "bad", "problems sort first")
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("Peacebloom", 1, true), "names the item")
  truthy(text:find("Recipe data", 1, true), "build check shown")
  Stub.prices[2447] = 100
end)

test("the AH search button works only while the Auction House is open", function()
  local searched
  Auctionator.API.v1.MultiSearchExact = function(_, terms) searched = terms end
  local screen = PP.Window.screens.health
  local function actionRow()
    for i = 1, #screen.checks do
      if screen.rows[i].check.action then return screen.rows[i] end
    end
  end
  Stub.prices[2447] = nil
  PP.Window:Open("health")
  Stub.Drain()
  local row = truthy(actionRow(), "unpriced check has an action")
  Stub.Click(row.action)
  eq(searched, nil, "closed AH: nothing happens")
  Stub.FireEvent("AUCTION_HOUSE_SHOW")
  row = actionRow()
  eq(row.action.label._text, "Search them at the AH")
  Stub.Click(row.action)
  truthy(searched and #searched > 0, "searched")
  Stub.FireEvent("AUCTION_HOUSE_CLOSED")
  Auctionator.API.v1.MultiSearchExact = nil
  Stub.prices[2447] = 100
end)

test("clicking the header's data badge opens Data Health", function()
  PP.Window:Open("legacy")
  Stub.Drain()
  PP.Window.status._scripts.OnMouseUp(PP.Window.status, "LeftButton")
  Stub.Drain()
  eq(PP.Window.current, "health")
end)
