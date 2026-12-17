local _, PP = ...

-- Caches solved plans and runs solves in the background. Screens ask for plans; the planner
-- answers immediately when it can and calls back when a background solve finishes.
local Planner = { cache = {}, generation = 0 }
PP.Planner = Planner

local function key(profID, from, target)
  return profID .. ":" .. from .. ":" .. target
end

-- Drop cached plans: prices, settings, skills or known recipes changed.
function Planner:Invalidate()
  self.cache = {}
  self.generation = self.generation + 1
end

function Planner:Cached(profID, from, target)
  return self.cache[key(profID, from, target)]
end

-- Solve a batch of { prof, from, target } requests under one job key, then call onDone(plans)
-- with plans in request order. Cached requests don't re-solve.
function Planner:Request(jobKey, requests, onDone)
  local generation = self.generation
  PP:RunAsync(jobKey, function()
    PP.Pricing:BeginPass()
    local opts = PP.Solver:DefaultOptions()
    local plans = {}
    for i, req in ipairs(requests) do
      local k = key(req.prof, req.from, req.target)
      local plan = self.cache[k]
      if not plan then
        plan = self:SolveWithSupply(req.prof, req.from, req.target, opts)
        if generation == self.generation then self.cache[k] = plan end
      end
      plans[i] = plan
    end
    return plans
  end, onDone)
end

-- With a supply snapshot: solve at market prices, then discount each reagent by how much of the
-- route's need you already cover, and solve again so the route leans toward what you have.
function Planner:SolveWithSupply(profID, from, target, opts)
  local plan = PP.Solver:Solve(profID, from, target, opts)
  local supply = opts.supply
  if not supply or plan.gapAt then return plan end
  local scale, any = {}, false
  for itemID, need in pairs(plan.needs) do
    local have = supply:Total(itemID)
    if have > 0 then
      scale[itemID] = math.max(0, 1 - have / need)
      any = true
    end
  end
  -- Gathered items the first route didn't use may still be worth building around.
  for itemID in pairs(supply.gather) do
    if not scale[itemID] then scale[itemID], any = 0.5, true end
  end
  if not any then return plan end
  local scaledOpts = setmetatable({ priceScale = scale }, { __index = opts })
  local second = PP.Solver:Solve(profID, from, target, scaledOpts)
  if second.gapAt or second.spend > plan.spend then return plan end
  return second
end

local function nextMilestone(from)
  for _, m in ipairs(PP.Data.LEGACY_MILESTONES) do
    if m > from then return m end
  end
  return PP.Data.MAX_SKILL
end

-- The route the player is working on: saved choice, else their first Legacy profession, else
-- Alchemy; target defaults to the next milestone above their skill.
-- Returns profID, from, target.
function Planner:CurrentRoute()
  local route = PP.charDB.route
  local profID = route.prof
  if not PP.Data.ProfByID[profID or 0] then
    profID = nil
    for _, prof in ipairs(PP.Data.LegacyProfessions()) do
      if PP.State:Skill(prof.id) then profID = prof.id break end
    end
    profID = profID or PP.Data.LegacyProfessions()[1].id
  end
  return self:RouteFor(profID)
end

-- From and target for a profession's route: the saved target if it's this profession's route,
-- else the next milestone above your skill. Returns profID, from, target.
function Planner:RouteFor(profID)
  local route = PP.charDB.route
  local from = PP.Solver:StartSkill(profID)
  local target = route.prof == profID and route.target or nil
  if not target or target <= from then target = nextMilestone(from) end
  return profID, from, target
end

local function invalidate() Planner:Invalidate() end
PP:On("SKILLS_UPDATED", invalidate)
PP:On("KNOWN_UPDATED", invalidate)
PP:On("TRAINER_UPDATED", invalidate)
PP:On("THRESHOLDS_UPDATED", invalidate)
PP:On("LEGACY_UPDATED", invalidate)
PP:On("SETTINGS_CHANGED", invalidate)
-- Auctionator scans don't announce themselves; re-price whenever the AH closes.
PP:RegisterEvent("AUCTION_HOUSE_CLOSED", invalidate)
-- Supply changes: bags (looting, buying) and zone (gathering estimate).
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ZONE_CHANGED_NEW_AREA" }) do
  PP:RegisterEvent(event, function()
    if PP.db.settings.useSupply then
      invalidate()
      PP:Fire("SUPPLY_CHANGED")
    end
  end)
end
