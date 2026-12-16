local _, PP = ...

-- What killing mobs earns you, per zone and per mob type, measured as you play:
--   PP.db.farm.zones[uiMapID] = {
--     time = seconds farming, combat = seconds of that in combat, kills = n, loots = n,
--     coin = copper, items = { [itemID] = n },
--     mobs = { [npcID] = { time, kills, loots, coin, items } },
--   }
--   PP.db.farm.mobs[npcID] = { name, min, max }  -- levels seen on target/mouseover
--   PP.db.farm.items[itemID] = { sell, quality, bind }  -- item info, cached for drops the client forgets
-- "Farming time" is active time (see Activity:Tick) within FARM_WINDOW of your last kill in that zone,
-- so flights, town visits and AFK don't dilute gold per hour.
local Farm = {}
PP.FarmLog = Farm

Farm.FARM_WINDOW = 120
local RECENT_KILLS = 40   -- corpses remembered for loot attribution
local LOOT_FALLBACK = 180 -- seconds a kill stays "the last one" when the loot source is unknown

local lastKill            -- { at, mapID, npcID }
local recent, recentOrder = {}, {} -- [guid] = npcID, for corpses you killed
local looted = {}         -- [guid] = true once its loot is counted
local looting             -- { mapID, npcID, money } while a mob's loot window is open

-- "Creature-0-1-2-3-<npcID>-<spawn>" -> npcID; nil for players, pets, objects.
function Farm.NpcID(guid)
  if type(guid) ~= "string" then return nil end
  local kind, npcID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" then return tonumber(npcID) end
end

function Farm:Zone(mapID)
  local zones = PP.db.farm.zones
  zones[mapID] = zones[mapID] or { time = 0, combat = 0, kills = 0, loots = 0, coin = 0, items = {}, mobs = {} }
  return zones[mapID]
end

function Farm:Mob(zone, npcID)
  zone.mobs[npcID] = zone.mobs[npcID] or { time = 0, kills = 0, loots = 0, coin = 0, items = {} }
  return zone.mobs[npcID]
end

-- Remembers a mob's name and level range from a unit you can see.
function Farm:SeeUnit(unit)
  local npcID = UnitGUID and Farm.NpcID(UnitGUID(unit))
  if not npcID or (UnitPlayerControlled and UnitPlayerControlled(unit)) then return end
  local level = UnitLevel(unit)
  local mob = PP.db.farm.mobs[npcID] or {}
  PP.db.farm.mobs[npcID] = mob
  mob.name = UnitName(unit) or mob.name
  if level and level > 0 then
    mob.min = math.min(mob.min or level, level)
    mob.max = math.max(mob.max or level, level)
  elseif level == -1 then
    mob.boss = true
  end
end

-- Caches what the client knows about an item (sell price, quality, binding).
function Farm:CacheItem(itemID)
  if PP.db.farm.items[itemID] or not GetItemInfo then return end
  local name, _, quality, _, _, _, _, _, _, _, sell, _, _, bind = GetItemInfo(itemID)
  if name then PP.db.farm.items[itemID] = { sell = sell or 0, quality = quality, bind = bind } end
end

function Farm:RecordKill(guid, name, mapID)
  local npcID = Farm.NpcID(guid)
  if not npcID or not mapID then return end
  local zone = self:Zone(mapID)
  zone.kills = zone.kills + 1
  local mob = self:Mob(zone, npcID)
  mob.kills = mob.kills + 1
  local info = PP.db.farm.mobs[npcID] or {}
  PP.db.farm.mobs[npcID] = info
  info.name = info.name or name
  lastKill = { at = GetTime(), mapID = mapID, npcID = npcID }
  if not recent[guid] then
    recent[guid] = npcID
    recentOrder[#recentOrder + 1] = guid
    if #recentOrder > RECENT_KILLS then
      local old = table.remove(recentOrder, 1)
      recent[old], looted[old] = nil, nil
    end
  end
  PP:Fire("FARM_KILL", mapID, npcID)
end

function Farm:RecordLoot(mapID, npcID, items)
  local zone = self:Zone(mapID)
  local mob = self:Mob(zone, npcID)
  zone.loots = zone.loots + 1
  mob.loots = mob.loots + 1
  for itemID, qty in pairs(items) do
    zone.items[itemID] = (zone.items[itemID] or 0) + qty
    mob.items[itemID] = (mob.items[itemID] or 0) + qty
    self:CacheItem(itemID)
  end
end

function Farm:RecordCoin(mapID, npcID, copper)
  if copper <= 0 then return end
  local zone = self:Zone(mapID)
  zone.coin = zone.coin + copper
  local mob = self:Mob(zone, npcID)
  mob.coin = mob.coin + copper
end

-- Called every Activity tick with the zone you're in.
function Farm:Tick(mapID, seconds)
  if not lastKill or lastKill.mapID ~= mapID or GetTime() - lastKill.at > Farm.FARM_WINDOW then return end
  local zone = self:Zone(mapID)
  zone.time = zone.time + seconds
  local mob = self:Mob(zone, lastKill.npcID)
  mob.time = mob.time + seconds
  if UnitAffectingCombat and UnitAffectingCombat("player") then zone.combat = zone.combat + seconds end
end

-- Which of your kills is this loot window from? Returns guid (or false when unknown), npcID.
local function lootSource()
  local guid = GetLootSourceInfo and GetLootSourceInfo(1)
  if not guid then
    for _, unit in ipairs({ "mouseover", "target" }) do
      local g = UnitGUID and UnitGUID(unit)
      if g and recent[g] and UnitIsDead and UnitIsDead(unit) then guid = g break end
    end
  end
  if guid then
    if recent[guid] then return guid, recent[guid] end
    return nil -- a chest, a node, or someone else's kill
  end
  if lastKill and GetTime() - lastKill.at <= LOOT_FALLBACK then return false, lastKill.npcID end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
PP:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED", function()
  if not CombatLogGetCurrentEventInfo then return end
  local _, sub, _, _, _, sourceFlags, _, destGUID, destName = CombatLogGetCurrentEventInfo()
  -- PARTY_KILL from you or your pet (affiliation "mine" is flag bit 0x1).
  if sub == "PARTY_KILL" and sourceFlags and sourceFlags % 2 == 1 then
    Farm:RecordKill(destGUID, destName, PP.Activity:CurrentMap())
  end
end)

PP:RegisterEvent("PLAYER_TARGET_CHANGED", function() Farm:SeeUnit("target") end)
PP:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function() Farm:SeeUnit("mouseover") end)

PP:RegisterEvent("LOOT_READY", function()
  if looting then return end -- LOOT_READY can fire twice per window
  if PP.Activity.gatherLoot then return end -- a node or a skinned corpse: Activity counts it
  if IsFishingLoot and IsFishingLoot() then return end
  local guid, npcID = lootSource()
  if not npcID or (guid and looted[guid]) then return end
  local mapID = PP.Activity:CurrentMap()
  if not mapID then return end
  if guid then looted[guid] = true end
  local items = {}
  for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
    local link = GetLootSlotLink(slot)
    local itemID = link and tonumber(link:match("item:(%d+)"))
    if itemID then
      local _, _, qty = GetLootSlotInfo(slot)
      items[itemID] = (items[itemID] or 0) + (qty or 1)
    end
  end
  Farm:RecordLoot(mapID, npcID, items)
  looting = { mapID = mapID, npcID = npcID, money = GetMoney() }
end)

-- Coin is counted as the change in your money while a mob's loot window is open: no parsing
-- of localized "You loot 3 Silver" messages, and party splits of your own loot still count.
local function creditCoin()
  if not looting then return end
  local now = GetMoney()
  Farm:RecordCoin(looting.mapID, looting.npcID, now - looting.money)
  looting.money = now
end
PP:RegisterEvent("PLAYER_MONEY", creditCoin)
PP:RegisterEvent("LOOT_CLOSED", function()
  creditCoin()
  looting = nil
end)

PP:On("ACTIVE_TICK", function(mapID, seconds) Farm:Tick(mapID, seconds) end)
