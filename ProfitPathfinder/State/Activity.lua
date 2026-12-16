local _, PP = ...

-- What you actually gather, per zone: time spent there with each gathering skill, nodes gathered,
-- and items looted from them. This turns the gathering estimate from "typical" into "yours".
--   PP.db.activity[uiMapID] = {
--     time  = { herbalism = seconds, mining = seconds, skinning = seconds },
--     nodes = { herbalism = n, ... },
--     items = { herbalism = { [itemID] = n }, ... },
--   }
-- Time only counts while out in the world: not AFK, not dead, not resting in a town or inn.
local Activity = {}
PP.Activity = Activity

local TICK = 10
local LOOT_WINDOW = 3 -- seconds between a gathering cast and its loot

-- Gathering spells by (English) name. Spell IDs differ per rank, names don't.
local GATHER_SPELLS = { ["Herb Gathering"] = "herbalism", ["Mining"] = "mining", ["Skinning"] = "skinning" }

local function spellName(spellID)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(spellID) end
  return GetSpellInfo and (GetSpellInfo(spellID))
end

-- The zone the player is in, walking up from subzones/micro-dungeons to a zone map.
function Activity:CurrentMap()
  local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local guard = 0
  while mapID and C_Map.GetMapInfo and guard < 5 do
    local info = C_Map.GetMapInfo(mapID)
    if not info or info.mapType == 3 or not info.parentMapID or info.parentMapID == 0 then break end
    if info.mapType and info.mapType < 3 then break end -- continent/world: stop
    mapID = info.parentMapID
    guard = guard + 1
  end
  return mapID
end

function Activity:Zone(mapID)
  local all = PP.db.activity
  all[mapID] = all[mapID] or { time = {}, nodes = {}, items = {} }
  return all[mapID]
end

-- Gathering skills this character has: { herbalism = rank, ... }
function Activity:GatherSkills()
  local out = {}
  for _, skill in ipairs(PP.Data.GatheringSkills) do
    local s = PP.State:Skill(skill.id)
    if s then out[skill.key] = s.rank end
  end
  return out
end

function Activity:Tick(seconds)
  if UnitIsAFK and UnitIsAFK("player") then return end
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  if IsResting and IsResting() then return end
  local mapID = self:CurrentMap()
  if not mapID then return end
  if PP.Data.Zones[mapID] then PP.charDB.lastZone = mapID end
  PP:Fire("ACTIVE_TICK", mapID, seconds) -- Farm counts its time from this
  local skills = self:GatherSkills()
  if not next(skills) then return end
  local zone = self:Zone(mapID)
  for key in pairs(skills) do
    zone.time[key] = (zone.time[key] or 0) + seconds
  end
end

-- Records the loot of one gathered node.
function Activity:RecordGather(prof, mapID, loot)
  local zone = self:Zone(mapID)
  zone.nodes[prof] = (zone.nodes[prof] or 0) + 1
  zone.items[prof] = zone.items[prof] or {}
  local bucket = zone.items[prof]
  for itemID, qty in pairs(loot) do
    bucket[itemID] = (bucket[itemID] or 0) + qty
  end
  PP:Fire("GATHERED", prof, mapID, loot)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local pending -- { prof, at }
-- Activity.gatherLoot: the gathering profession whose loot window is open (nil otherwise), so mob
-- loot tracking (State/Farm.lua) skips nodes and skinned corpses.

PP:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" then return end
  local prof = GATHER_SPELLS[spellName(spellID) or ""]
  if prof then pending = { prof = prof, at = GetTime() } end
end)

PP:RegisterEvent("LOOT_READY", function()
  if not pending or GetTime() - pending.at > LOOT_WINDOW then return end
  local prof = pending.prof
  pending = nil -- one node per cast; LOOT_READY can fire twice
  Activity.gatherLoot = prof
  local loot = {}
  for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
    local link = GetLootSlotLink(slot)
    local itemID = link and tonumber(link:match("item:(%d+)"))
    if itemID then
      local _, _, qty = GetLootSlotInfo(slot)
      loot[itemID] = (loot[itemID] or 0) + (qty or 1)
    end
  end
  local mapID = Activity:CurrentMap()
  if mapID and next(loot) then Activity:RecordGather(prof, mapID, loot) end
end)

PP:RegisterEvent("LOOT_CLOSED", function() Activity.gatherLoot = nil end)

PP:On("LOGIN", function()
  PP.db.activity = PP.db.activity or {}
  if C_Timer.NewTicker then
    Activity.ticker = C_Timer.NewTicker(TICK, function() Activity:Tick(TICK) end)
  end
end)
