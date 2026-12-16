local _, PP = ...

-- What a craft earns: sale value of the output minus what its reagents cost at the market.
-- (Market price, not out-of-pocket: reagents you own could be sold instead, so they still cost you.)
local Profit = {}
PP.Profit = Profit

Profit.BUCKET = 25 -- skill bucket size for "best profit by skill"

-- How a character would get this recipe: "known" | "trainer" | "auto" | "vendor" | "favor" | "ah",
-- and its one-time cost; nil if it can't be obtained under the current settings.
function Profit:Access(recipe, known, settings)
  if known[recipe.id] then return "known", 0 end
  if recipe.source ~= "item" or PP.db.trainer[recipe.id] then
    local _, _, cost = PP.State:LearnInfo(recipe)
    return recipe.source == "auto" and "auto" or "trainer", cost or 0
  end
  return PP.Solver.ItemUnlock(recipe, {
    vendorRecipes = settings.vendorRecipes, includeBuyable = settings.includeBuyableRecipes,
  })
end

-- One recipe's economics, or nil if it makes nothing sellable.
-- { recipe, cost, revenue, profit, margin, channel = "AH"|"Vendor", ageDays, saleRate, unpriced = {itemID...} }
function Profit:Evaluate(recipe)
  if not recipe.product then return nil end -- enchants etc.: nothing to sell
  local revenue, channel = PP.Pricing:SaleValue(recipe.product)
  local cost, unpriced = 0, nil
  for _, r in ipairs(recipe.reagents) do
    local price = PP.Pricing:BuyPrice(r[1], recipe.prof)
    if price then
      cost = cost + price * r[2]
    else
      unpriced = unpriced or {}
      unpriced[#unpriced + 1] = r[1]
    end
  end
  local e = { recipe = recipe, cost = cost, unpriced = unpriced, channel = channel }
  if not revenue then
    e.unpricedProduct = true
    return e
  end
  e.revenue = revenue * recipe.qty
  e.profit = e.revenue - cost
  e.margin = cost > 0 and e.profit / cost or nil
  e.ageDays = PP.Pricing:AgeDays(recipe.product)
  e.saleRate = PP.Pricing:SaleRate(recipe.product)
  return e
end

-- Is the evaluation complete enough to rank?
function Profit.Priced(e)
  return e and e.profit ~= nil and not e.unpriced
end

-- Every sellable recipe of a profession with its access for this character. Yields.
-- Returns list of evaluations (with .access, .unlockCost, .learn, .learnEstimated).
function Profit:ForProfession(profID)
  local prof = PP.Data.ProfByID[profID]
  local known = PP.State:KnownSet()
  local settings = PP.db.settings
  local out = {}
  for _, recipe in ipairs(prof.recipes) do
    if not settings.excluded[recipe.id] then
      local e = self:Evaluate(recipe)
      if e then
        e.access, e.unlockCost = self:Access(recipe, known, settings)
        local learn, estimated = PP.State:LearnInfo(recipe)
        e.learn, e.learnEstimated = learn, estimated
        if e.access == "known" then e.learn, e.learnEstimated = math.min(learn, recipe.yellow), false end
        out[#out + 1] = e
      end
    end
    PP:Yield(40)
  end
  return out
end

-- Filters: "now" = you know it (or can learn it right now) at your skill; "learnable" = within
-- reach at your skill; "all" = everything obtainable.
function Profit.Filter(evals, mode, skill)
  local out = {}
  for _, e in ipairs(evals) do
    if Profit.Priced(e) and e.access then
      local ok
      if mode == "now" then
        ok = e.access == "known"
      elseif mode == "learnable" then
        ok = e.access == "known" or e.learn <= skill
      else
        ok = true
      end
      if ok then out[#out + 1] = e end
    end
  end
  return out
end

local SORTS = {
  profit = function(a, b) return a.profit > b.profit end,
  margin = function(a, b) return (a.margin or 0) > (b.margin or 0) end,
  -- Likeliest to sell first: TSM sale rate when known, else most recently seen on the AH.
  fresh = function(a, b)
    if a.saleRate or b.saleRate then
      local ar, br = a.saleRate or -1, b.saleRate or -1
      if ar ~= br then return ar > br end
      return a.profit > b.profit
    end
    local aa, ba = a.ageDays or 99, b.ageDays or 99
    if aa ~= ba then return aa < ba end
    return a.profit > b.profit
  end,
}

function Profit.Sort(list, key)
  table.sort(list, SORTS[key] or SORTS.profit)
  return list
end

-- Best profit per craft available at each skill bucket end (25, 50, ... 300), counting every
-- obtainable recipe whose learn level is at or below it. Returns { { skill, best = eval|nil } ... }.
function Profit.BestBySkill(evals)
  local buckets = {}
  for skill = Profit.BUCKET, PP.Data.MAX_SKILL, Profit.BUCKET do
    local best
    for _, e in ipairs(evals) do
      if Profit.Priced(e) and e.access and e.learn <= skill and (not best or e.profit > best.profit) then
        best = e
      end
    end
    buckets[#buckets + 1] = { skill = skill, best = best }
  end
  return buckets
end

-- Skill levels where the best available profit jumps: { { skill, eval, gain } ... } in skill order.
-- A jump counts when it beats the previous best by both MIN_GAIN copper and MIN_RATIO.
local MIN_GAIN, MIN_RATIO = 2000, 1.25
function Profit.Jumps(evals)
  local sorted = {}
  for _, e in ipairs(evals) do
    if Profit.Priced(e) and e.access and e.profit > 0 then sorted[#sorted + 1] = e end
  end
  table.sort(sorted, function(a, b)
    if a.learn ~= b.learn then return a.learn < b.learn end
    return a.profit > b.profit
  end)
  local jumps, best = {}, 0
  for _, e in ipairs(sorted) do
    if e.profit >= best + MIN_GAIN and e.profit >= best * MIN_RATIO then
      jumps[#jumps + 1] = { skill = e.learn, eval = e, gain = e.profit - best }
      best = e.profit
    end
  end
  return jumps
end
