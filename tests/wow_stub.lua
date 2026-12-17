-- Minimal WoW API stub: enough for the addon to load, build its UI and run jobs headless.
-- Widgets accept any method call; the ones whose results matter (sizes, text, scripts,
-- visibility) keep state.

Stub = { frames = {}, timers = {}, errors = {}, skills = {}, prices = {}, ages = {} }

local Widget = {}
local widgetMeta = {}

local function noop() end

local function newWidget(kind, name, parent)
  local w = setmetatable({
    _kind = kind, _name = name, _parent = parent, _shown = true, _w = 0, _h = 0,
    _scripts = {}, _events = {}, _text = "", _points = {},
  }, widgetMeta)
  table.insert(Stub.frames, w)
  if name then _G[name] = w end
  return w
end
Stub.newWidget = newWidget

widgetMeta.__index = function(self, key)
  local m = Widget[key]
  if m then return m end
  -- WoW API methods are Capitalized: accept and ignore any we don't model. Other keys are
  -- plain fields, which are nil until set, as in the real client.
  if type(key) == "string" and key:match("^%u") then return noop end
  return nil
end

function Widget:GetName() return self._name end
function Widget:GetParent() return self._parent end
function Widget:SetWidth(w) self._w = w end
function Widget:SetHeight(h) self._h = h end
function Widget:SetSize(w, h) self._w, self._h = w, h end
function Widget:GetWidth() return self._w end
function Widget:GetHeight() return self._h end
function Widget:GetSize() return self._w, self._h end
function Widget:Show()
  local was = self._shown
  self._shown = true
  if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Widget:Hide()
  local was = self._shown
  self._shown = false
  if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:IsVisible()
  local w = self
  while w do
    if not w._shown then return false end
    w = w._parent
  end
  return true
end
function Widget:SetText(t) self._text = t == nil and "" or tostring(t) end
function Widget:GetText() return self._text end
function Widget:GetStringWidth() return #(self._text or "") * 6 end
function Widget:GetStringHeight() return 14 end
function Widget:SetFont() return true end
function Widget:SetPoint(...) table.insert(self._points, { ... }) end
function Widget:ClearAllPoints() self._points = {} end
function Widget:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function Widget:GetFrameLevel() return 1 end
function Widget:GetCenter() return self._cx or 0, self._cy or 0 end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetVerticalScroll() return self._scroll or 0 end
function Widget:SetVerticalScroll(v) self._scroll = v end
function Widget:GetNormalTexture()
  self._normal = self._normal or newWidget("Texture", nil, self)
  return self._normal
end
function Widget:CreateTexture() return newWidget("Texture", nil, self) end
function Widget:CreateFontString() return newWidget("FontString", nil, self) end
function Widget:CreateMaskTexture() return newWidget("MaskTexture", nil, self) end
function Widget:SetScript(name, fn) self._scripts[name] = fn end
function Widget:GetScript(name) return self._scripts[name] end
function Widget:HookScript(name, fn)
  local old = self._scripts[name]
  self._scripts[name] = old and function(...) old(...); fn(...) end or fn
end
function Widget:RegisterEvent(event) self._events[event] = true end
function Widget:UnregisterEvent(event) self._events[event] = nil end

-- Test helpers ----------------------------------------------------------------
function Stub.Click(widget, button)
  local fn = widget._scripts.OnClick
  if fn then fn(widget, button or "LeftButton") end
end

function Stub.Hover(widget)
  if widget._scripts.OnEnter then widget._scripts.OnEnter(widget) end
  if widget._scripts.OnLeave then widget._scripts.OnLeave(widget) end
end

function Stub.FireEvent(event, ...)
  for _, f in ipairs(Stub.frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

-- Run timers and OnUpdate handlers until nothing is pending (or a safety cap).
function Stub.Drain(maxFrames)
  for _ = 1, maxFrames or 100000 do
    local busy = false
    local timers = Stub.timers
    Stub.timers = {}
    for _, fn in ipairs(timers) do fn(); busy = true end
    for _, f in ipairs(Stub.frames) do
      if f._shown and f._scripts.OnUpdate then
        f._scripts.OnUpdate(f, 0.016)
        busy = true
      end
    end
    if not busy then return end
  end
  error("Stub.Drain: still busy after cap")
end

-- WoW globals -------------------------------------------------------------------
function CreateFrame(kind, name, parent) return newWidget(kind, name, parent) end
UIParent = newWidget("Frame", "UIParent")
UIParent._w, UIParent._h = 1920, 1080
GameTooltip = newWidget("GameTooltip", "GameTooltip")
Minimap = newWidget("Frame", "Minimap", UIParent)
Minimap._w, Minimap._h, Minimap._cx, Minimap._cy = 140, 140, 1800, 950
Stub.cursor = { 0, 0 }
function GetCursorPosition() return Stub.cursor[1], Stub.cursor[2] end

-- Tooltip lines are recorded so tests can read them.
Stub.tooltip = {}
function GameTooltip:SetText(t) Stub.tooltip = { tostring(t) } end
function GameTooltip:AddLine(t) table.insert(Stub.tooltip, tostring(t)) end
function GameTooltip:AddDoubleLine(l, r) table.insert(Stub.tooltip, tostring(l) .. " | " .. tostring(r)) end
function Stub.TooltipText() return table.concat(Stub.tooltip, "\n") end
UISpecialFrames = {}
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
SlashCmdList = {}

C_Timer = { After = function(_, fn) table.insert(Stub.timers, fn) end }
C_AddOns = { GetAddOnMetadata = function() return "test" end }

local clock = 0
function debugprofilestop()
  clock = clock + 0.01 -- deterministic: each call advances 10µs
  return clock
end
function geterrorhandler()
  return function(err) table.insert(Stub.errors, tostring(err)) end
end
function time() return 1700000000 end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove = table.insert, table.remove
function BreakUpLargeNumbers(n) return tostring(n) end
function IsModifiedClick() return false end
function GetRealmName() return "Realm" end
-- Stub.units[unit] = { guid, name, level, dead, controlled } for "target", "mouseover", ...
Stub.units = {}
function UnitName(unit)
  local u = unit and Stub.units[unit]
  if u then return u.name end
  return "Tester"
end
function UnitGUID(unit) return Stub.units[unit] and Stub.units[unit].guid end
function UnitIsDead(unit) return Stub.units[unit] and Stub.units[unit].dead or false end
function UnitPlayerControlled(unit) return Stub.units[unit] and Stub.units[unit].controlled or false end
Stub.inCombat = false
function UnitAffectingCombat() return Stub.inCombat end
function UnitClass() return "Mage", "MAGE" end
Stub.level = 60
function UnitLevel(unit)
  local u = unit and Stub.units[unit]
  if u then return u.level end
  return Stub.level
end
-- Stub.itemInfo[itemID] = { name, quality, sell, bind }
Stub.itemInfo = {}
function GetItemInfo(itemID)
  local i = Stub.itemInfo[itemID]
  if not i then return nil end
  return i.name, nil, i.quality, nil, nil, nil, nil, nil, nil, nil, i.sell, i.class, nil, i.bind
end

-- Skills: Stub.skills = { { name = "Tailoring", rank = 112, max = 150 }, ... }
function GetNumSkillLines() return #Stub.skills end
function GetSkillLineInfo(i)
  local s = Stub.skills[i]
  return s.name, false, false, s.rank, 0, 0, s.max
end

-- Fake Auctionator: Stub.prices[itemID] = copper, Stub.ages[itemID] = days
Auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(_, itemID) return Stub.prices[itemID] end,
  GetAuctionAgeByItemID = function(_, itemID) return Stub.ages[itemID] end,
} } }

-- Prices every item at 4x its vendor sell price (or 1s), so routes are fully priced.
function Stub.PriceEverything(pp)
  for itemID, item in pairs(pp.Data.Items) do
    Stub.prices[itemID] = (item.sell and item.sell > 0) and item.sell * 4 or 100
  end
  Stub.ages[2589] = 0
end

function Stub.ClearPrices()
  Stub.prices, Stub.ages = {}, {}
end

-- Maps, time, bags, loot ------------------------------------------------------
-- Stub.map: current uiMapID. Stub.mapInfo[id] = { mapType, parentMapID, name }.
Stub.map, Stub.mapInfo = 1429, {}
C_Map = {
  GetBestMapForUnit = function() return Stub.map end,
  GetMapInfo = function(id) return Stub.mapInfo[id] or { mapType = 3, parentMapID = 0, name = "Map " .. id } end,
}
Stub.now = 1000
function GetTime() return Stub.now end
Stub.bags = {}
function GetItemCount(itemID) return Stub.bags[itemID] or 0 end
Stub.resting, Stub.afk = false, false
function IsResting() return Stub.resting end
function UnitIsAFK() return Stub.afk end
function UnitIsDeadOrGhost() return false end
Stub.tickers = {}
C_Timer.NewTicker = function(_, fn) table.insert(Stub.tickers, fn) return {} end
function Stub.RunTickers(times)
  for _ = 1, times or 1 do
    for _, fn in ipairs(Stub.tickers) do fn() end
  end
end
Stub.spellNames = { [2366] = "Herb Gathering", [2575] = "Mining", [8613] = "Skinning", [133] = "Fireball" }
function GetSpellInfo(id) return Stub.spellNames[id] end
-- Stub.loot = { { itemID, qty }, ... } for the open loot window
Stub.loot = {}
function GetNumLootItems() return #Stub.loot end
function GetLootSlotLink(slot) return "|Hitem:" .. Stub.loot[slot][1] .. ":0|h" end
function GetLootSlotInfo(slot) return 0, "item", Stub.loot[slot][2] end
function Stub.Gather(spellID, loot)
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spellID)
  Stub.loot = loot
  Stub.FireEvent("LOOT_READY")
  Stub.loot = {}
end

-- Libraries: Stub.libs[name] is returned by LibStub(name).
Stub.libs = {}
LibStub = function(name) return Stub.libs[name] end
-- Fake GatherMate2: Stub.UseGatherMate({ ["Herb Gathering"] = { [mapID] = { [name] = count } } })
function Stub.UseGatherMate(zones)
  local gm = { gmdbs = {}, reverseNodeIDs = {} }
  local nextID = 1
  for dbName, byMap in pairs(zones) do
    gm.gmdbs[dbName], gm.reverseNodeIDs[dbName] = {}, {}
    local ids = {}
    for mapID, nodes in pairs(byMap) do
      local coords, coord = {}, 0
      for name, count in pairs(nodes) do
        if not ids[name] then
          ids[name] = nextID
          gm.reverseNodeIDs[dbName][nextID] = name
          nextID = nextID + 1
        end
        for _ = 1, count do coord = coord + 1; coords[coord] = ids[name] end
      end
      gm.gmdbs[dbName][mapID] = coords
    end
  end
  Stub.libs["AceAddon-3.0"] = { GetAddon = function(_, name) if name == "GatherMate2" then return gm end end }
end

-- Auctionator shopping lists
Stub.shoppingLists = {}
Auctionator.API.v1.ConvertToSearchString = function(_, term)
  return '"' .. term.searchString .. '";;;;;;;;;;;;;' .. tostring(term.quantity or "")
end
Auctionator.API.v1.CreateShoppingList = function(_, name, terms) Stub.shoppingLists[name] = terms end

-- Combat log, money and mob loot ---------------------------------------------
Stub.money = 0
function GetMoney() return Stub.money end
function UnitIsTapDenied(unit) return Stub.units[unit] and Stub.units[unit].tapDenied or false end
function IsFishingLoot() return Stub.fishing or false end
Stub.lootSource = nil -- guid returned by GetLootSourceInfo(1); nil = API missing info
function GetLootSourceInfo() return Stub.lootSource end

function Stub.MobGUID(npcID, spawn) return "Creature-0-1-2-3-" .. npcID .. "-" .. (spawn or 1) end

-- A mob dies as your target. opts.tapDenied: someone else had the tag. opts.unit: which unit token.
function Stub.Kill(guid, name, opts)
  opts = opts or {}
  local unit = opts.unit or "target"
  local u = Stub.units[unit] or {}
  Stub.units[unit] = u
  u.guid, u.name, u.dead, u.tapDenied = guid, name, true, opts.tapDenied
  Stub.FireEvent("UNIT_HEALTH", unit)
end

-- Loot a corpse: items { {itemID, qty} }, coin in copper. Fires LOOT_READY twice like the client.
function Stub.LootCorpse(guid, items, coin)
  Stub.lootSource = guid
  Stub.loot = items or {}
  Stub.FireEvent("LOOT_READY")
  Stub.FireEvent("LOOT_READY")
  if coin and coin > 0 then
    Stub.money = Stub.money + coin
    Stub.FireEvent("PLAYER_MONEY")
  end
  Stub.loot = {}
  Stub.FireEvent("LOOT_CLOSED")
  Stub.lootSource = nil
end
