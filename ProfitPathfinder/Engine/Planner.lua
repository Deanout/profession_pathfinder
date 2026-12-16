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
        plan = PP.Solver:Solve(req.prof, req.from, req.target, opts)
        if generation == self.generation then self.cache[k] = plan end
      end
      plans[i] = plan
    end
    return plans
  end, onDone)
end

local function invalidate() Planner:Invalidate() end
PP:On("SKILLS_UPDATED", invalidate)
PP:On("KNOWN_UPDATED", invalidate)
PP:On("TRAINER_UPDATED", invalidate)
PP:On("LEGACY_UPDATED", invalidate)
PP:On("SETTINGS_CHANGED", invalidate)
-- Auctionator scans don't announce themselves; re-price whenever the AH closes.
PP:RegisterEvent("AUCTION_HOUSE_CLOSED", invalidate)
