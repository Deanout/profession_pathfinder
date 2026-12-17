local _, PP = ...

-- How much you'll likely gather while questing in a zone.
--   Prior (no history): nodes you can gather there, weighted by how common they are in
--   GatherMate2's database, at a questing pace of NODES_PER_HOUR. Skinning has no prior.
--   History: your own items/hour in that zone (State/Activity.lua). It takes over as you
--   spend time there: full weight after HISTORY_FULL_WEIGHT seconds.
local Gathering = {}
PP.Gathering = Gathering

Gathering.NODES_PER_HOUR = 15        -- questing with small detours; estimate
Gathering.SHARED_PACE = 0.6          -- with herbalism AND mining, each gets this share of the pace
local HISTORY_FULL_WEIGHT = 3600

local DB_FOR_PROF = { herbalism = "Herb Gathering", mining = "Mining" }

local function gatherMate()
  local ace = LibStub and LibStub("AceAddon-3.0", true)
  return ace and ace:GetAddon("GatherMate2", true)
end

function Gathering:HasNodeData()
  local gm = gatherMate()
  return gm ~= nil and gm.gmdbs ~= nil
end

-- { [node name] = count } for a GatherMate2 database in a zone. Cached for the session: node
-- databases only grow slowly as you play, and counting a zone walks thousands of entries.
local countCache = {}
function Gathering:NodeCounts(mapID, dbName)
  local key = dbName .. ":" .. mapID
  if not countCache[key] then countCache[key] = self:CountNodes(mapID, dbName) end
  return countCache[key]
end

function Gathering:ClearNodeCache()
  countCache = {}
end

function Gathering:CountNodes(mapID, dbName)
  local gm = gatherMate()
  local zone = gm and gm.gmdbs and gm.gmdbs[dbName] and gm.gmdbs[dbName][mapID]
  if not zone then return {} end
  local names = gm.reverseNodeIDs and gm.reverseNodeIDs[dbName] or {}
  local counts = {}
  for _, nodeID in pairs(zone) do
    local name = names[nodeID]
    if name then counts[name] = (counts[name] or 0) + 1 end
  end
  return counts
end

-- Typical items/hour from nodes, for the skills given ({ herbalism = rank, mining = rank }).
function Gathering:PriorRates(mapID, skills)
  local rates = {}
  local both = skills.herbalism and skills.mining
  for prof, dbName in pairs(DB_FOR_PROF) do
    local rank = skills[prof]
    if rank then
      local known = PP.Data.GatherNodes[dbName]
      local counts, total = {}, 0
      for name, count in pairs(self:NodeCounts(mapID, dbName)) do
        local node = known[name]
        if node and node.skill <= rank then
          counts[name] = count
          total = total + count
        end
      end
      local pace = self.NODES_PER_HOUR * (both and self.SHARED_PACE or 1)
      for name, count in pairs(counts) do
        local nodesPerHour = pace * count / total
        for _, drop in ipairs(known[name].items) do
          rates[drop[1]] = (rates[drop[1]] or 0) + nodesPerHour * drop[2]
        end
      end
    end
  end
  return rates
end

-- Your own items/hour in a zone, per gathering skill, and the seconds behind each.
function Gathering:HistoryRates(mapID, skills)
  local zone = PP.db.activity and PP.db.activity[mapID]
  local out = {}
  if not zone then return out end
  for prof in pairs(skills) do
    local seconds = zone.time[prof] or 0
    if seconds > 0 then
      local rates = {}
      for itemID, n in pairs(zone.items[prof] or {}) do rates[itemID] = n / (seconds / 3600) end
      out[prof] = { seconds = seconds, rates = rates }
    end
  end
  return out
end

-- Blended items/hour for this character in a zone.
-- Returns rates { [itemID] = perHour }, basis { prior = bool, historySeconds = n }.
function Gathering:Rates(mapID, skills)
  skills = skills or PP.Activity:GatherSkills()
  local prior = self:PriorRates(mapID, skills)
  local history = self:HistoryRates(mapID, skills)
  local rates, historySeconds = {}, 0

  for prof in pairs(skills) do
    local h = history[prof]
    local w = h and math.min(1, h.seconds / HISTORY_FULL_WEIGHT) or 0
    if h then historySeconds = math.max(historySeconds, h.seconds) end
    -- Prior items for this profession
    local profItems = {}
    if DB_FOR_PROF[prof] then
      for name, node in pairs(PP.Data.GatherNodes[DB_FOR_PROF[prof]]) do
        for _, drop in ipairs(node.items) do profItems[drop[1]] = true end
      end
    end
    if w < 1 then
      for itemID in pairs(profItems) do
        if prior[itemID] then rates[itemID] = (rates[itemID] or 0) + (1 - w) * prior[itemID] end
      end
    end
    if h then
      for itemID, r in pairs(h.rates) do rates[itemID] = (rates[itemID] or 0) + w * r end
    end
  end
  return rates, { prior = next(prior) ~= nil, historySeconds = historySeconds }
end

-- { [itemID] = qty } you'd likely gather in `hours` of questing in the zone.
function Gathering:Expected(mapID, hours, skills)
  local rates, basis = self:Rates(mapID, skills)
  local out = {}
  for itemID, r in pairs(rates) do
    local qty = math.floor(r * hours)
    if qty > 0 then out[itemID] = qty end
  end
  return out, basis
end

-- The zone to plan gathering for: where you are, or the last questing zone if you're in a town.
function Gathering:PlanningZone()
  local here = PP.Activity:CurrentMap()
  if here and PP.Data.Zones[here] then return here end
  return PP.charDB.lastZone or here
end

-- Zones for your level, ranked by the value of what you'd gather there toward `needs`
-- ({ [itemID] = qty }). Returns { { mapID, zone, value, rates } ... } best first.
function Gathering:ZonesForLevel(level, needs, hours, skills)
  skills = skills or PP.Activity:GatherSkills()
  local out = {}
  for mapID, zone in pairs(PP.Data.Zones) do
    if level >= zone.min - 2 and level <= zone.max + 2 then
      local rates = self:Rates(mapID, skills)
      local value = 0
      for itemID, need in pairs(needs) do
        local r = rates[itemID]
        if r then
          local price = PP.Pricing:BuyPrice(itemID) or 0
          value = value + math.min(need, r * hours) * price
        end
      end
      if value > 0 then out[#out + 1] = { mapID = mapID, zone = zone, value = value, rates = rates } end
    end
  end
  table.sort(out, function(a, b) return a.value > b.value end)
  return out
end
