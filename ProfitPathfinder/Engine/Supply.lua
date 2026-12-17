local _, PP = ...

-- What you can put toward a route without buying it: items in your bags/bank, plus what you'll
-- likely gather while questing (Engine/Gathering.lua). One snapshot per planning pass.
local Supply = {}
PP.Supply = Supply

local function itemCount(itemID)
  local get = (C_Item and C_Item.GetItemCount) or GetItemCount
  return get and get(itemID, true) or 0 -- true: include bank
end

-- opts: { inventory = bool, gathering = bool, hours = n }
function Supply:Snapshot(opts)
  local snap = { haveCache = {}, gather = {}, inventory = opts.inventory, hours = opts.hours or 0 }
  if opts.gathering and snap.hours > 0 then
    snap.zone = PP.Gathering:PlanningZone()
    if snap.zone then snap.gather, snap.basis = PP.Gathering:Expected(snap.zone, snap.hours) end
  end
  return setmetatable(snap, { __index = Supply })
end

function Supply:Have(itemID)
  if not self.inventory then return 0 end
  local n = self.haveCache[itemID]
  if n == nil then
    n = itemCount(itemID) or 0
    self.haveCache[itemID] = n
  end
  return n
end

function Supply:Gather(itemID)
  return self.gather[itemID] or 0
end

function Supply:Total(itemID)
  return self:Have(itemID) + self:Gather(itemID)
end
