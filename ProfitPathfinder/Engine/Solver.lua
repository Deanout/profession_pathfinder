local _, PP = ...

-- Cheapest route from one skill to a target, by dynamic programming over skill points.
--   best[s] = min over usable recipes r of  cost(r) / chance(r, s) + best[s + skillups(r)]
-- cost(r) is the reagent cost of one craft (minus resale value if the player counts it).
-- One-time costs (recipe purchases, training fees) are charged when a run of that recipe starts,
-- so the solver won't buy a pattern to save a few copper on one craft.
--
-- Selling: the AH only absorbs a few of any one item, so only the first `sellLimit` crafts of a
-- recipe sell at the AH price; the rest are worth their vendor price. When the route counts resale
-- with a limit, ordinary steps are valued at vendor price, and a "sell batch" is an extra move:
-- at skill s, make exactly sellLimit of a recipe, sell them on the AH, and advance by the skill-ups
-- they're expected to give. Each recipe's batch is used at most once per route. The route then
-- reads "make 2 of X to sell, then level on the cheap recipe".
-- Must run inside PP:RunAsync (it yields).
local Solver = {}
PP.Solver = Solver

local INF = math.huge
-- What one sell batch costs in hassle (deposits, undercuts, a trip to the AH), in copper. A batch is
-- only planned when selling beats vendoring by more than this.
Solver.SELL_BATCH_OVERHEAD = 5000

-- How a recipe this character doesn't know would be unlocked, and its one-time gold cost.
-- Returns kind ("vendor" | "favor" | "ah"), cost; or nil if it can't be unlocked under opts.
local function itemUnlock(recipe, opts)
  local Pricing = PP.Pricing
  local ah = recipe.recipeItem and Pricing:AuctionPrice(recipe.recipeItem)
  local kind = recipe.recipeKind
  if kind == "vendor" and opts.vendorRecipes then
    local cost = PP.db.vendor[recipe.recipeItem] or recipe.recipeCost or 0
    if ah and ah < cost then return "ah", ah end
    return "vendor", cost
  elseif kind == "favor" and opts.vendorRecipes then
    return "favor", 0
  elseif ah and opts.includeBuyable then
    return "ah", ah
  end
end

Solver.ItemUnlock = itemUnlock

-- opts: { onlyKnown, vendorRecipes, includeBuyable, countResale, sellLimit (crafts; math.huge = no limit), bonus,
--         excluded = {[spellID]=true}, known = {[spellID]=true},
--         supply = Supply snapshot or nil, priceScale = {[itemID]=0..1} or nil }
-- priceScale discounts items you mostly have or gather, so the route leans toward them.
local function candidates(prof, opts)
  local list, missing = {}, {}
  local Pricing, State = PP.Pricing, PP.State
  for _, recipe in ipairs(prof.recipes) do
    local known = opts.known[recipe.id]
    local usable = not recipe.cooldown and not opts.excluded[recipe.id]
    local unlockCost, unlockKind = 0, nil
    if usable and not known then
      if opts.onlyKnown then
        usable = false
      elseif recipe.source == "item" and not PP.db.trainer[recipe.id] then -- seen at a trainer: it's trainable
        unlockKind, unlockCost = itemUnlock(recipe, opts)
        usable = unlockKind ~= nil
        unlockCost = unlockCost or 0
      end
    end
    if usable then
      local cost, marketCost, unpriced = 0, 0, nil
      local scale = opts.priceScale
      for _, r in ipairs(recipe.reagents) do
        local price = Pricing:BuyPrice(r[1], prof.id)
        if price then
          marketCost = marketCost + price * r[2]
          cost = cost + price * r[2] * (scale and scale[r[1]] or 1)
        else
          unpriced = unpriced or {}
          unpriced[#unpriced + 1] = r[1]
        end
      end
      if unpriced then
        for _, itemID in ipairs(unpriced) do missing[itemID] = (missing[itemID] or 0) + 1 end
      else
        -- resale: best value of one craft (AH after cut, or vendor). vendorResale: vendor only.
        local resale, vendorResale = 0, 0
        if recipe.product then
          resale = (Pricing:SaleValue(recipe.product) or 0) * recipe.qty
          local item = PP.Data.Items[recipe.product]
          vendorResale = (item and item.sell or 0) * recipe.qty
        end
        local learn, estimated, trainCost = State:LearnInfo(recipe)
        if known then learn, estimated = math.min(learn, recipe.yellow), false end
        if not known and recipe.source ~= "item" and trainCost then
          unlockCost, unlockKind = trainCost, "train"
        end
        local c = {
          recipe = recipe, learn = learn, learnEstimated = estimated and not known, known = known,
          cost = cost, marketCost = marketCost, resale = resale, vendorResale = vendorResale,
          stepCost = cost, unlockCost = unlockCost, unlockKind = unlockKind,
        }
        list[#list + 1] = c
        if opts.countResale then
          local limited = opts.sellLimit and opts.sellLimit < math.huge
          c.stepCost = cost - (limited and vendorResale or resale)
          c.batchable = limited and resale > vendorResale
        end
      end
    end
    PP:Yield(200)
  end
  return list, missing
end

local function rankAt(skill)
  for _, rank in ipairs(PP.Data.RANKS) do
    if skill < rank.cap then return rank end
  end
end

-- Returns a plan:
-- { prof, from, target, segments = { ... }, spend, resale, net, crafts, unlockCost,
--   points, gapAt, missing = { itemID, ... }, priced = n }
-- A segment is { kind = "craft", from, to, cand, crafts, craftCount, spend, resale, chanceStart, chanceEnd,
--                 sold = crafts to sell on the AH, batch = true for a sell batch }
--           or { kind = "train", rank, at }.
function Solver:Solve(profID, fromSkill, target, opts)
  local prof = PP.Data.ProfByID[profID]
  opts.known = opts.known or {}
  opts.excluded = opts.excluded or {}
  local bonus = opts.bonus or 0
  local list, missingCount = candidates(prof, opts)

  -- A sell batch at skill s: { batch = true, cand, recipe, crafts, to, cost, chanceStart, chanceEnd },
  -- or nil if the crafts wouldn't give a skill-up.
  local batchSize = opts.sellLimit
  local function sellBatch(c, s)
    local x, p, first = s, 0, nil
    for _ = 1, batchSize do
      p = PP.SkillUp.Chance(c.recipe, math.floor(x), c.learn, bonus)
      first = first or p
      x = x + p * c.recipe.skillups
    end
    local points = math.floor(x - s + 0.5)
    if points < 1 then return nil end
    return { batch = true, cand = c, recipe = c.recipe, crafts = batchSize, to = math.min(target, s + points),
      cost = batchSize * (c.cost - c.resale) + Solver.SELL_BATCH_OVERHEAD, chanceStart = first, chanceEnd = p }
  end

  -- best[s]: cheapest cost from s to target. choice[s]: a candidate (one step) or a sell batch.
  -- sold[s]: recipes whose sell batch the route from s already uses.
  local best, choice, usable, sold = {}, {}, {}, {}
  best[target], sold[target] = 0, {}
  for s = target - 1, fromSkill, -1 do
    local bestCost, bestChoice, bestNext = INF, nil, nil
    for _, c in ipairs(list) do
      if c.learn <= s and s < c.recipe.gray then
        local p = PP.SkillUp.Chance(c.recipe, s, c.learn, bonus)
        if p > 0 then
          usable[s] = true
          local nextSkill = math.min(target, s + c.recipe.skillups)
          local total = c.stepCost / p + best[nextSkill]
          local after = choice[nextSkill]
          if c.unlockCost > 0 and (not after or after.recipe ~= c.recipe) then total = total + c.unlockCost end
          if total < bestCost then bestCost, bestChoice, bestNext = total, c, nextSkill end
          if c.batchable then
            local b = sellBatch(c, s)
            if b and not sold[b.to][c.recipe.id] and best[b.to] < INF then
              total = b.cost + best[b.to]
              after = choice[b.to]
              if c.unlockCost > 0 and (not after or after.recipe ~= c.recipe) then total = total + c.unlockCost end
              if total < bestCost then bestCost, bestChoice, bestNext = total, b, b.to end
            end
          end
        end
      end
    end
    best[s], choice[s] = bestCost, bestChoice
    if bestChoice and bestChoice.batch then
      local set = {}
      for id in pairs(sold[bestNext]) do set[id] = true end
      set[bestChoice.recipe.id] = true
      sold[s] = set
    else
      sold[s] = bestNext and sold[bestNext] or {}
    end
    PP:Yield(4)
  end

  local missing = {}
  for itemID in pairs(missingCount) do missing[#missing + 1] = itemID end
  table.sort(missing, function(a, b) return missingCount[a] > missingCount[b] end)

  local plan = {
    prof = prof, from = fromSkill, target = target, segments = {}, missing = missing,
    spend = 0, resale = 0, crafts = 0, unlockCost = 0,
    points = PP.Legacy:PointsBetween(profID, fromSkill, target),
  }
  if best[fromSkill] == INF then
    -- Report the highest stretch with no usable recipe at all, e.g. "no recipe for 135-150".
    local high = target - 1
    while high > fromSkill and usable[high] do high = high - 1 end
    local low = high
    while low > fromSkill and not usable[low - 1] do low = low - 1 end
    plan.gapAt, plan.gapEnd = low, high + 1
    return plan
  end

  -- Walk the chosen steps and group runs of the same recipe into segments.
  local s, current = fromSkill, nil
  local unlocked = {}
  local lastRank = rankAt(fromSkill)
  while s < target do
    local rank = rankAt(s)
    if rank and lastRank and rank ~= lastRank then
      table.insert(plan.segments, { kind = "train", rank = rank, at = s })
      current = nil
    end
    lastRank = rank
    local c = choice[s]
    if c.batch then
      -- A sell batch is its own segment: exactly sellLimit crafts.
      local b = c
      c = b.cand
      local seg = { kind = "craft", batch = true, from = s, to = b.to, cand = c, crafts = b.crafts,
        chanceStart = b.chanceStart, chanceEnd = b.chanceEnd }
      table.insert(plan.segments, seg)
      if c.unlockKind and not unlocked[c.recipe.id] then
        unlocked[c.recipe.id] = true
        plan.unlockCost = plan.unlockCost + c.unlockCost
        seg.unlockCost, seg.unlockKind = c.unlockCost, c.unlockKind
        if c.unlockKind == "favor" then plan.favorRecipes = (plan.favorRecipes or 0) + 1 end
      end
      current = nil
      s = b.to
    else
      local p = PP.SkillUp.Chance(c.recipe, s, c.learn, bonus)
      local nextSkill = math.min(target, s + c.recipe.skillups)
      if not current or current.cand ~= c then
        current = { kind = "craft", from = s, to = nextSkill, cand = c, crafts = 0, chanceStart = p }
        table.insert(plan.segments, current)
        if c.unlockKind and not unlocked[c.recipe.id] then
          unlocked[c.recipe.id] = true
          plan.unlockCost = plan.unlockCost + c.unlockCost
          current.unlockCost, current.unlockKind = c.unlockCost, c.unlockKind
          if c.unlockKind == "favor" then plan.favorRecipes = (plan.favorRecipes or 0) + 1 end
        end
      end
      current.to = nextSkill
      current.crafts = current.crafts + 1 / p
      current.chanceEnd = p
      s = nextSkill
    end
  end

  -- Totals. market: everything at current prices. spend: what you'd actually pay, after what
  -- you have and will gather (equal to market without a supply snapshot). resale: the first
  -- sellLimit crafts of each recipe at their best price, the rest at vendor price.
  plan.needs = {}
  plan.market = 0
  plan.sellLimit = opts.sellLimit or math.huge
  -- The AH takes sellLimit of each recipe: sell batches claim them first, then runs in route order.
  local soldAH = {}
  for pass = 1, 2 do
    for _, seg in ipairs(plan.segments) do
      if seg.kind == "craft" and (seg.batch == true) == (pass == 1) then
        seg.craftCount = math.ceil(seg.crafts - 0.05) -- 3.02 expected crafts -> plan for 3
        local id = seg.cand.recipe.id
        local ah = 0
        if seg.cand.resale > seg.cand.vendorResale then
          ah = math.min(seg.craftCount, math.max(0, plan.sellLimit - (soldAH[id] or 0)))
          soldAH[id] = (soldAH[id] or 0) + ah
        end
        seg.sold = ah -- crafts to sell at the AH; the rest are vendored
      end
    end
  end
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" then
      seg.spend = seg.craftCount * seg.cand.marketCost
      local ah = seg.sold
      seg.resale = ah * seg.cand.resale + (seg.craftCount - ah) * seg.cand.vendorResale
      plan.market = plan.market + seg.spend
      plan.resale = plan.resale + seg.resale
      plan.crafts = plan.crafts + seg.craftCount
      for _, r in ipairs(seg.cand.recipe.reagents) do
        plan.needs[r[1]] = (plan.needs[r[1]] or 0) + r[2] * seg.craftCount
      end
    end
  end
  plan.market = plan.market + plan.unlockCost
  plan.spend = plan.market
  local supply = opts.supply
  if supply then
    plan.supply = supply
    plan.spend = plan.unlockCost
    for itemID, need in pairs(plan.needs) do
      local buy = math.max(0, need - supply:Total(itemID))
      plan.spend = plan.spend + buy * (PP.Pricing:BuyPrice(itemID, prof.id) or 0)
    end
  end
  plan.covered = plan.market - plan.spend
  plan.net = plan.spend - plan.resale
  plan.profit = plan.resale - plan.spend -- gold you end up with if you sell everything you craft
  return plan
end

-- Options from saved settings + the current character's known recipes.
function Solver:DefaultOptions()
  local settings = PP.db.settings
  return {
    onlyKnown = settings.onlyKnown,
    vendorRecipes = settings.vendorRecipes,
    includeBuyable = settings.includeBuyableRecipes,
    countResale = settings.countResale,
    sellLimit = (settings.sellLimit or 0) > 0 and settings.sellLimit or math.huge,
    bonus = PP.SkillUp.Bonus(),
    excluded = settings.excluded,
    known = PP.State:KnownSet(),
    supply = settings.useSupply and PP.Supply:Snapshot({
      inventory = true, gathering = true, hours = settings.gatherHours,
    }) or nil,
  }
end

-- Where a route for this profession starts: the character's skill, or 1 if not learned.
function Solver:StartSkill(profID)
  local skill = PP.State:Skill(profID)
  return skill and math.max(1, skill.rank) or 1
end
