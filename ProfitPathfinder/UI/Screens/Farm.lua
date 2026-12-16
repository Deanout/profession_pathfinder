local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "Where should I farm for gold?"
-- Gold per hour from the mobs you've actually killed, per zone and per mob type: the best proven
-- spot for your level first, then everything else. Nothing here is estimated: no data, no spot.
local Screen = {
  id = "farm",
  label = "Farm",
  glyph = "◆",
  question = "Where should I farm for gold?",
}

local ZONE_H = 66
local MOB_H = 38
local SECTION_H = 30
local GAP = 6
local MOB_INDENT = 24
local SPLIT = { -- coin / vendor / AH parts of a spot's value
  { key = "coin", label = "coin", color = C.warning },
  { key = "vendor", label = "vendor", color = C.textFaint },
  { key = "ah", label = "AH", color = C.accent },
}

local function options()
  PP.charDB.farm = PP.charDB.farm or {}
  return PP.charDB.farm
end

local function perHour(copper)
  return PP.FormatMoney(copper, { noCopper = copper >= 10000 }) .. "/h"
end

local function hoursText(hours)
  if hours < 1 then return math.max(1, math.floor(hours * 60 + 0.5)) .. " min" end
  return string.format("%.1f h", hours)
end

local function levelText(spot)
  if not spot.min then return nil end
  if spot.min == spot.max then return "LVL " .. spot.min end
  return "LVL " .. spot.min .. "–" .. spot.max
end

-- Share of a spot's "if sold" value per part: { coin = 0..1, vendor = .., ah = .. }
local function shares(spot)
  local total = spot.coin + spot.vendor + spot.ah
  local out = {}
  for _, part in ipairs(SPLIT) do out[part.key] = total > 0 and spot[part.key] / total or 0 end
  return out
end

local function splitText(spot)
  local s, parts = shares(spot), {}
  for _, part in ipairs(SPLIT) do
    if s[part.key] >= 0.005 then parts[#parts + 1] = part.label .. " " .. math.floor(s[part.key] * 100 + 0.5) .. "%" end
  end
  return table.concat(parts, " · ")
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  self.mode = Kit.Segmented(frame, {
    items = {
      { value = "ifSold", label = "If sold", tooltip = "Coin, plus every drop at its best price: AH (after the 5% cut) when that beats the vendor. AH items take time to sell." },
      { value = "instant", label = "Instant", tooltip = "Coin, plus every drop sold to a vendor: the gold you have the moment you leave." },
    },
    onChange = function(v) options().mode = v self:Render() end,
  })
  self.allLevels = Kit.Toggle(frame, { label = "All levels", value = false,
    tooltip = "Also show spots whose mobs are gray for you (poor drops, no XP) or well above your level.",
    onChange = function(v) options().allLevels = v self:Render() end })

  self.scroll = Kit.ScrollArea(frame)
  local content = self.scroll.content

  local hero = Kit.Card(content, { color = C.accentSoft, border = T.hex("38bdf8", 0.35), radius = T.radius.xl })
  self.hero = hero
  hero:SetHeight(96)
  hero.eyebrow = Kit.Text(hero, { size = "xs", weight = "semibold", color = C.accent, text = "BEST FARM AT YOUR LEVEL" })
  hero.eyebrow:SetPoint("TOPLEFT", 20, -18)
  hero.title = Kit.Text(hero, { size = "xxl", weight = "bold" })
  hero.title:SetPoint("TOPLEFT", hero.eyebrow, "BOTTOMLEFT", 0, -8)
  hero.value = Kit.Text(hero, { size = "xxl", weight = "bold", justify = "RIGHT" })
  hero.value:SetPoint("TOPRIGHT", -20, -34)
  hero.body = Kit.Text(hero, { size = "base", color = C.textMuted })
  hero.body:SetPoint("TOPLEFT", hero.title, "BOTTOMLEFT", 0, -8)
  hero.body:SetPoint("RIGHT", -20, 0)
  hero.title:SetPoint("RIGHT", hero.value, "LEFT", -16, 0)

  self.sections, self.zoneRows, self.mobRows = {}, {}, {}
  self.note = Kit.Text(content, { size = "sm", color = C.textFaint, wrap = true })
  self.expanded = {}
  self.empty = Kit.EmptyState(frame)
end

function Screen:Section(i)
  local s = self.sections[i]
  if s then return s end
  s = Kit.Text(self.scroll.content, { size = "xs", weight = "semibold", color = C.textFaint })
  self.sections[i] = s
  return s
end

local function splitBar(parent)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(4)
  bar.track = Kit.RoundRect(bar, { radius = 2, color = C.raised })
  bar.parts = {}
  for i, part in ipairs(SPLIT) do
    local t = bar:CreateTexture(nil, "ARTWORK")
    t:SetTexture(T.media.white)
    t:SetVertexColor(part.color[1], part.color[2], part.color[3], 1)
    bar.parts[i] = t
  end
  function bar:Set(spot, width)
    local s = shares(spot)
    local x = 0
    for i, part in ipairs(SPLIT) do
      local t = self.parts[i]
      local w = math.floor(width * s[part.key] + 0.5)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
      t:SetSize(math.max(w, 1), 4)
      t:SetShown(w > 0)
      x = x + w
    end
  end
  return bar
end

function Screen:ZoneRow(i)
  local row = self.zoneRows[i]
  if row then return row end
  row = CreateFrame("Button", nil, self.scroll.content)
  row:SetHeight(ZONE_H)
  Kit.Surface(row, { color = C.surface, border = C.border, radius = T.radius.lg })
  row.chevron = Kit.Text(row, { size = "base", color = C.textFaint, text = "⌄" })
  row.chevron:SetPoint("TOPLEFT", 14, -14)
  row.name = Kit.Text(row, { size = "md", weight = "semibold" })
  row.name:SetPoint("TOPLEFT", 32, -12)
  row.level = Kit.Badge(row, { height = 16 })
  row.level:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
  row.proof = Kit.Badge(row, { height = 16 })
  row.proof:SetPoint("LEFT", row.level, "RIGHT", 4, 0)
  row.value = Kit.Text(row, { size = "lg", weight = "semibold", justify = "RIGHT" })
  row.value:SetPoint("TOPRIGHT", -14, -11)
  row.other = Kit.Text(row, { size = "sm", color = C.textMuted, justify = "RIGHT" })
  row.other:SetPoint("TOPRIGHT", row.value, "BOTTOMRIGHT", 0, -4)
  row.sub = Kit.Text(row, { size = "sm", color = C.textMuted })
  row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -6)
  row.sub:SetPoint("RIGHT", row.other, "LEFT", -16, 0)
  row.split = splitBar(row)
  row.split:SetPoint("BOTTOMLEFT", 32, 12)
  row:SetScript("OnClick", function(r)
    self.expanded[r.spot.mapID] = not self.expanded[r.spot.mapID]
    self:Render()
  end)
  row:SetScript("OnEnter", function(r)
    r.bg:SetColor(C.surfaceHover)
    self:SpotTooltip(r, r.spot, true)
  end)
  row:SetScript("OnLeave", function(r) r.bg:SetColor(C.surface) GameTooltip:Hide() end)
  self.zoneRows[i] = row
  return row
end

function Screen:MobRow(i)
  local row = self.mobRows[i]
  if row then return row end
  row = CreateFrame("Button", nil, self.scroll.content)
  row:SetHeight(MOB_H)
  Kit.Surface(row, { color = C.surface, border = C.border, radius = T.radius.md })
  row.name = Kit.Text(row, { size = "base", weight = "medium" })
  row.name:SetPoint("LEFT", 14, 0)
  row.level = Kit.Text(row, { size = "sm", color = C.textFaint })
  row.level:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
  row.value = Kit.Text(row, { size = "base", weight = "semibold", justify = "RIGHT" })
  row.value:SetPoint("RIGHT", -14, 0)
  row.sub = Kit.Text(row, { size = "sm", color = C.textMuted, justify = "RIGHT" })
  row.sub:SetPoint("RIGHT", row.value, "LEFT", -16, 0)
  row:SetScript("OnEnter", function(r)
    r.bg:SetColor(C.surfaceHover)
    self:SpotTooltip(r, r.spot, false)
  end)
  row:SetScript("OnLeave", function(r) r.bg:SetColor(C.surface) GameTooltip:Hide() end)
  self.mobRows[i] = row
  return row
end

function Screen:SpotTooltip(owner, spot, isZone)
  local tt = GameTooltip
  tt:SetOwner(owner, "ANCHOR_RIGHT")
  tt:SetText(spot.name, 1, 1, 1)
  local function line(label, value) tt:AddDoubleLine(label, value, 0.8, 0.8, 0.8, 1, 1, 1) end
  line("If sold", perHour(spot.perHour))
  line("Instant (vendor everything)", perHour(spot.instantPerHour))
  line("Kills", spot.kills .. "  (" .. math.floor(spot.killsPerHour + 0.5) .. "/h)")
  line("Tracked", hoursText(spot.hours))
  tt:AddLine(" ")
  line("Coin", PP.FormatMoney(spot.coin))
  line("Vendor items", PP.FormatMoney(spot.vendor))
  line("AH items (after cut)", PP.FormatMoney(spot.ah))
  if spot.skinned and spot.skinned > 0 then line("  of which skinning", PP.FormatMoney(spot.skinned)) end
  if #spot.drops > 0 then
    tt:AddLine(" ")
    tt:AddLine("Top drops", 0.6, 0.6, 0.6)
    for _, d in ipairs(spot.drops) do
      line(d.count .. "× " .. PP.Data.ItemName(d.itemID), PP.FormatMoney(d.value) .. " |cff64748b" .. (d.channel or "") .. "|r")
    end
  end
  if not spot.proven then
    tt:AddLine(" ")
    tt:AddLine("Unproven: needs " .. math.floor(PP.Farm.MIN_HOURS * 60) .. " min and " .. PP.Farm.MIN_KILLS
      .. " kills before it's ranked.", 0.98, 0.75, 0.14, true)
  end
  if isZone and #spot.mobs > 0 then
    tt:AddLine(" ")
    tt:AddLine("Click to " .. (self.expanded[spot.mapID] and "hide" or "see") .. " mob types.", 0.6, 0.6, 0.6)
  end
  tt:Show()
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow()
  self.scroll:ScrollToTop()
  self:Refresh()
end

function Screen:Refresh()
  PP:RunAsync("farm", function()
    PP.Pricing:BeginPass()
    return PP.Farm:Spots(UnitLevel("player"))
  end, function(spots)
    self.spots = spots
    self:Render()
  end)
end

function Screen:FillZone(row, spot, mode)
  row.spot = spot
  row.name:SetText(spot.name)
  row.chevron:SetText(#spot.mobs > 0 and (self.expanded[spot.mapID] and "⌄" or "→") or "")
  local level = levelText(spot)
  if spot.fit == "gray" then
    row.level:Set("GRAY FOR YOU", "neutral")
  elseif spot.fit == "high" then
    row.level:Set("HIGH LEVEL", "danger")
  else
    row.level:Set(level or "", "neutral")
  end
  row.level:SetShown(spot.fit ~= "ok" or level ~= nil)
  row.proof:Set("UNPROVEN", "warning")
  row.proof:SetShown(not spot.proven)
  row.proof:ClearAllPoints()
  row.proof:SetPoint("LEFT", row.level:IsShown() and row.level or row.name, "RIGHT", row.level:IsShown() and 4 or 8, 0)

  local main = mode == "instant" and spot.instantPerHour or spot.perHour
  local other = mode == "instant" and spot.perHour or spot.instantPerHour
  row.value:SetText(perHour(main))
  Kit.SetTextColor(row.value, spot.proven and C.success or C.textMuted)
  row.other:SetText(perHour(other) .. (mode == "instant" and " if sold" or " instant"))
  local split = splitText(spot)
  row.sub:SetText(math.floor(spot.killsPerHour + 0.5) .. " kills/h  ·  " .. hoursText(spot.hours) .. " tracked"
    .. (split ~= "" and ("  ·  " .. split) or ""))
end

function Screen:FillMob(row, spot, mode)
  row.spot = spot
  row.name:SetText(spot.name)
  row.level:SetText(spot.min and (spot.min == spot.max and ("lvl " .. spot.min) or ("lvl " .. spot.min .. "–" .. spot.max)) or "")
  local main = mode == "instant" and spot.instantPerHour or spot.perHour
  row.value:SetText(spot.hours > 0 and perHour(main) or "—")
  Kit.SetTextColor(row.value, spot.proven and C.text or C.textMuted)
  local top = spot.drops[1]
  row.sub:SetText(spot.kills .. " kills" .. (top and ("  ·  best drop " .. PP.Data.ItemName(top.itemID)) or ""))
end

function Screen:Render()
  local o = options()
  local mode = o.mode or "ifSold"
  self.mode:SetValue(mode)
  self.allLevels:SetValue(o.allLevels or false)
  local spots = self.spots
  if not spots then return end

  if #spots == 0 then
    self.scroll:Hide()
    self.empty:Set({ glyph = "◆", title = "No farming data yet",
      body = "Kill and loot mobs as you play. Gold per hour shows up here after a few minutes in a zone." })
    self.empty:Show()
    self.items = {}
    return self:Layout(self.w, self.h, self.compact)
  end
  self.empty:Hide()
  self.scroll:Show()

  local level = UnitLevel("player")
  local shown, hidden = {}, 0
  for _, s in ipairs(spots) do
    if o.allLevels or s.fit == "ok" then shown[#shown + 1] = s else hidden = hidden + 1 end
  end
  PP.Farm.Sort(shown, mode)

  -- Hero
  local hero = self.hero
  local best = PP.Farm.Best(shown, mode)
  if best then
    hero.title:SetText(best.name)
    hero.value:SetText(perHour(mode == "instant" and best.instantPerHour or best.perHour))
    Kit.SetTextColor(hero.value, C.success)
    local top = best.drops[1]
    hero.body:SetText(math.floor(best.killsPerHour + 0.5) .. " kills/h  ·  " .. hoursText(best.hours) .. " tracked"
      .. (top and ("  ·  best drop " .. PP.Data.ItemName(top.itemID)) or ""))
  else
    hero.title:SetText("No proven farm yet")
    hero.value:SetText("")
    hero.body:SetText("A spot is ranked after " .. math.floor(PP.Farm.MIN_HOURS * 60) .. " minutes and "
      .. PP.Farm.MIN_KILLS .. " kills there at your level.")
  end

  -- Flat list of what to draw: sections, zone rows, and expanded mob rows.
  local items = {}
  local proven, unproven = {}, {}
  for _, s in ipairs(shown) do
    if s.proven then proven[#proven + 1] = s else unproven[#unproven + 1] = s end
  end
  local function addGroup(title, list)
    if #list == 0 then return end
    items[#items + 1] = { kind = "section", text = title }
    for _, s in ipairs(list) do
      items[#items + 1] = { kind = "zone", spot = s }
      if self.expanded[s.mapID] then
        for _, m in ipairs(s.mobs) do items[#items + 1] = { kind = "mob", spot = m } end
      end
    end
  end
  addGroup("BEST FARMS YOU'VE DONE", proven)
  addGroup("UNPROVEN: NOT ENOUGH DATA YET", unproven)

  local zi, mi, si = 0, 0, 0
  for _, r in ipairs(self.zoneRows) do r:Hide() end
  for _, r in ipairs(self.mobRows) do r:Hide() end
  for _, s in ipairs(self.sections) do s:Hide() end
  for _, item in ipairs(items) do
    if item.kind == "section" then
      si = si + 1
      item.widget = self:Section(si)
      item.widget:SetText(item.text)
    elseif item.kind == "zone" then
      zi = zi + 1
      item.widget = self:ZoneRow(zi)
      self:FillZone(item.widget, item.spot, mode)
    else
      mi = mi + 1
      item.widget = self:MobRow(mi)
      self:FillMob(item.widget, item.spot, mode)
    end
    item.widget:Show()
  end
  self.items = items

  local note = "Measured from your own kills: coin looted, plus drops at "
    .. (mode == "instant" and "vendor price" or "AH price after the cut (or vendor, if higher)")
    .. ", over the time you spent fighting there. Skinning in the zone counts too."
  if hidden > 0 then
    note = hidden .. (hidden == 1 and " spot is" or " spots are") .. " hidden: the mobs are gray or too high for level "
      .. level .. ". Turn on \"All levels\" to see " .. (hidden == 1 and "it" or "them") .. ".\n" .. note
  end
  self.note:SetText(note)
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local frame = self.frame

  self.mode:ClearAllPoints()
  self.mode:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  self.allLevels:ClearAllPoints()
  self.allLevels:SetPoint("LEFT", self.mode, "RIGHT", 16, 0)
  local top = -30 - 14

  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, top)
  self.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  self.empty:ClearAllPoints()
  self.empty:SetPoint("TOP", frame, "TOPLEFT", w / 2, top - 40)

  local content = self.scroll.content
  local inner = w - 8
  local y = 0
  self.hero:ClearAllPoints()
  self.hero:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  self.hero:SetWidth(inner)
  y = y - self.hero:GetHeight() - 12

  for _, item in ipairs(self.items or {}) do
    local wdg = item.widget
    wdg:ClearAllPoints()
    if item.kind == "section" then
      y = y - 8
      wdg:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y - 8)
      y = y - SECTION_H + 8
    elseif item.kind == "zone" then
      wdg:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
      wdg:SetWidth(inner)
      local splitW = math.max(40, math.min(240, inner - 32 - 200))
      wdg.split:SetWidth(splitW)
      wdg.split:Set(wdg.spot, splitW)
      wdg.name:SetWidth(0)
      wdg.name:SetWidth(math.min(wdg.name:GetStringWidth() + 2, math.max(80, inner - 380)))
      y = y - ZONE_H - GAP
    else
      wdg:SetPoint("TOPLEFT", content, "TOPLEFT", MOB_INDENT, y)
      wdg:SetWidth(inner - MOB_INDENT)
      wdg.sub:SetShown(not compact)
      y = y - MOB_H - GAP
    end
  end

  self.note:ClearAllPoints()
  self.note:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y - 6)
  self.note:SetWidth(inner - 4)
  y = y - 6 - self.note:GetStringHeight() - 8
  self.scroll:SetContentHeight(-y)
end

-- Keep the open screen current as you farm.
local function refreshIfOpen()
  if PP.Window:IsShown() and PP.Window.current == "farm" then Screen:Refresh() end
end
PP:On("FARM_KILL", refreshIfOpen)
PP:RegisterEvent("LOOT_CLOSED", refreshIfOpen)

PP.Window:Register(Screen)
