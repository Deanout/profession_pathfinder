local _, PP = ...

-- Gold per hour from killing mobs, from what you've logged (State/Farm.lua).
-- Two numbers per spot:
--   instant  = coin + every item vendored         (gold you have the moment you leave)
--   ifSold   = coin + each item at its best price  (AH after cut when that beats the vendor)
local Farm = {}
PP.Farm = Farm

local AH_CUT = 0.05
local TRADESKILL_CLASS = 7 -- Enum.ItemClass.Tradegoods: cloth, leather, herbs, ore, meat...
Farm.MIN_HOURS = 0.25 -- a spot is "proven" after 15 minutes of farming...
Farm.MIN_KILLS = 20   -- ...and 20 kills
Farm.TOP_DROPS = 5

-- Highest mob level that is gray (no XP, poor drops) for a player level. Classic formula.
function Farm.GrayLevel(level)
  if level <= 5 then return 0 end
  if level <= 39 then return level - math.floor(level / 10) - 5 end
  if level <= 59 then return level - math.floor(level / 5) - 1 end
  return level - 9
end

-- "gray" (mobs too low), "high" (mobs too dangerous) or "ok", for a mob level range.
function Farm.LevelFit(min, max, playerLevel)
  if not min or not max then return "ok" end
  if max <= Farm.GrayLevel(playerLevel) then return "gray" end
  if min > playerLevel + 3 then return "high" end
  return "ok"
end

local function itemInfo(itemID)
  local cached = PP.db.farm.items[itemID]
  if cached then return cached end
  PP.FarmLog:CacheItem(itemID)
  return PP.db.farm.items[itemID] or {}
end

-- Does this drop sell on the AH? Green and better gear does. Gray and white drops go to a vendor,
-- except trade goods (cloth, leather, herbs, ore...), which crafters buy. Soulbound never sells.
function Farm.AuctionWorthy(itemID)
  local info = itemInfo(itemID)
  if info.bind == 1 then return false end
  if PP.Data.Items[itemID] or info.class == TRADESKILL_CLASS then return true end
  return info.quality ~= nil and info.quality >= 2
end

-- What one unit is worth: vendor sell price, and its best price with where it comes from.
-- Returns vendor, best, channel ("AH" | "Vendor" | nil when worthless).
function Farm.ItemValue(itemID)
  local info = itemInfo(itemID)
  local data = PP.Data.Items[itemID]
  local vendor = info.sell or (data and data.sell) or 0
  local ah
  if Farm.AuctionWorthy(itemID) then
    local price = PP.Pricing:AuctionPrice(itemID)
    ah = price and math.floor(price * (1 - AH_CUT)) or nil
  end
  if ah and ah > vendor then return vendor, ah, "AH" end
  if vendor > 0 then return vendor, vendor, "Vendor" end
  return 0, 0, nil
end

-- Adds an item bag ({ [itemID] = n }) into a spot's totals.
local function addItems(spot, items, tag)
  for itemID, n in pairs(items) do
    local vendor, best, channel = Farm.ItemValue(itemID)
    spot.instant = spot.instant + vendor * n
    spot.ifSold = spot.ifSold + best * n
    if channel == "AH" then
      spot.ah = spot.ah + best * n
    else
      spot.vendor = spot.vendor + best * n
    end
    if best > 0 then
      spot.drops[#spot.drops + 1] = { itemID = itemID, count = n, value = best * n, channel = channel, tag = tag }
    end
    PP:Yield(40)
  end
end

local function finish(spot, playerLevel)
  local hours = spot.time / 3600
  spot.hours = hours
  spot.coin = spot.coin or 0
  spot.instant = spot.instant + spot.coin
  spot.ifSold = spot.ifSold + spot.coin
  spot.perHour = hours > 0 and spot.ifSold / hours or 0
  spot.instantPerHour = hours > 0 and spot.instant / hours or 0
  spot.killsPerHour = hours > 0 and spot.kills / hours or 0
  spot.proven = hours >= Farm.MIN_HOURS and spot.kills >= Farm.MIN_KILLS
  table.sort(spot.drops, function(a, b) return a.value > b.value end)
  for i = Farm.TOP_DROPS + 1, #spot.drops do spot.drops[i] = nil end
  spot.fit = Farm.LevelFit(spot.min, spot.max, playerLevel)
  return spot
end

local function newSpot(fields)
  local spot = { instant = 0, ifSold = 0, vendor = 0, ah = 0, drops = {} }
  for k, v in pairs(fields) do spot[k] = v end
  return spot
end

local function zoneName(mapID)
  local zone = PP.Data.Zones[mapID]
  if zone then return zone.name end
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
  return info and info.name or ("Zone " .. mapID)
end

-- Every zone you've farmed, best first, each with its mob types (also best first).
-- Returns { { mapID, name, hours, kills, coin, instant, ifSold, vendor, ah, perHour, instantPerHour,
--             killsPerHour, proven, drops, min, max, fit, skinned, mobs = { spot... } } ... }
function Farm:Spots(playerLevel)
  playerLevel = playerLevel or UnitLevel("player")
  local spots = {}
  for mapID, z in pairs(PP.db.farm.zones) do
    if z.time > 0 or z.kills > 0 then
      local zone = newSpot({ mapID = mapID, name = zoneName(mapID), time = z.time, kills = z.kills,
        loots = z.loots, coin = z.coin, combat = z.combat, mobs = {} })
      addItems(zone, z.items)
      -- Skinning on the same mobs counts toward the spot (it comes from the gathering log).
      local activity = PP.db.activity[mapID]
      local skins = activity and activity.items and activity.items.skinning
      if skins and next(skins) then
        local before = zone.ifSold
        addItems(zone, skins, "skinning")
        zone.skinned = zone.ifSold - before
      end
      for npcID, m in pairs(z.mobs) do
        local info = PP.db.farm.mobs[npcID] or {}
        local mob = newSpot({ npcID = npcID, name = info.name or ("Mob " .. npcID), time = m.time,
          kills = m.kills, loots = m.loots, coin = m.coin, min = info.min, max = info.max })
        addItems(mob, m.items)
        zone.mobs[#zone.mobs + 1] = finish(mob, playerLevel)
        -- The zone's level range is the range of the mobs you actually fought there.
        if info.min then
          zone.min = math.min(zone.min or info.min, info.min)
          zone.max = math.max(zone.max or info.max, info.max)
        end
      end
      if not zone.min and PP.Data.Zones[mapID] then
        zone.min, zone.max = PP.Data.Zones[mapID].min, PP.Data.Zones[mapID].max
      end
      table.sort(zone.mobs, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.kills > b.kills
      end)
      spots[#spots + 1] = finish(zone, playerLevel)
    end
  end
  return spots
end

-- Sorts spots for display: proven before unproven, then by the chosen gold per hour.
-- mode: "ifSold" (default) or "instant".
function Farm.Sort(spots, mode)
  local key = mode == "instant" and "instantPerHour" or "perHour"
  table.sort(spots, function(a, b)
    if a.proven ~= b.proven then return a.proven end
    if a[key] ~= b[key] then return a[key] > b[key] end
    return a.kills > b.kills
  end)
  return spots
end

-- The best proven spot that suits your level, or nil.
function Farm.Best(spots, mode)
  local key = mode == "instant" and "instantPerHour" or "perHour"
  local best
  for _, s in ipairs(spots) do
    if s.proven and s.fit == "ok" and (not best or s[key] > best[key]) then best = s end
  end
  return best
end

-- Total time and kills logged, for Data Health.
function Farm:Totals()
  local seconds, kills, zones = 0, 0, 0
  for _, z in pairs(PP.db.farm.zones) do
    seconds, kills, zones = seconds + z.time, kills + z.kills, zones + 1
  end
  return seconds, kills, zones
end
