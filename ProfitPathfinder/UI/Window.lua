local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- The main window. Each screen answers one question; the header always shows that question.
--   Wide (>= COMPACT_W): sidebar navigation + content.
--   Compact: sidebar collapses into tabs under the header.
local Window = { screens = {}, order = {} }
PP.Window = Window

local SIDEBAR_W = 196
local HEADER_H = 64
-- Sidebar groups, in order. Screens name their group; screens without one sit at the top, except
-- `pinned` screens, which sit at the bottom of the sidebar.
local GROUPS = { "Leveling", "Gold" }
local COMPACT_W = 700
local PAD = T.space(5)

-- screen = { id, label, short, icon, glyph, group, pinned, question, Create(self, frame),
--            OnShow(self, args), Layout(self, w, h, compact), Refresh(self) }
function Window:Register(screen)
  self.screens[screen.id] = screen
  table.insert(self.order, screen.id)
end

function Window:IsShown()
  return self.frame and self.frame:IsShown()
end

function Window:Hide()
  if self.frame then self.frame:Hide() end
end

local function savePosition(f)
  local db = PP.db.window
  local point, _, relPoint, x, y = f:GetPoint(1)
  db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
  db.w, db.h = f:GetWidth(), f:GetHeight()
end

local function navButton(parent, screen, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(32)
  b.bg = Kit.RoundRect(b, { radius = T.radius.md, color = C.raised })
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetTexture(T.media.white)
  b.bar:SetVertexColor(unpack(C.accent))
  b.bar:SetSize(3, 18)
  b.bar:SetPoint("LEFT", 0, 0)
  -- A game icon when the client has it; the screen's glyph otherwise.
  local hasIcon = screen.icon and (not GetFileIDFromPath or GetFileIDFromPath(screen.icon) ~= nil)
  if hasIcon then
    b.icon = Kit.Icon(b, 18)
    b.icon:SetTexture(screen.icon)
    b.icon:SetPoint("LEFT", 12, 0)
  else
    b.glyph = Kit.Text(b, { size = "md", color = C.textMuted, justify = "CENTER", text = screen.glyph })
    b.glyph:SetPoint("LEFT", 12, 0)
    b.glyph:SetWidth(18)
  end
  b.label = Kit.Text(b, { size = "base", weight = "medium", color = C.textMuted, text = screen.label })
  b.label:SetPoint("LEFT", b.icon or b.glyph, "RIGHT", 10, 0)
  function b:SetSelected(selected)
    self.selected = selected
    self.bg:SetShown(selected)
    self.bar:SetShown(selected)
    Kit.SetTextColor(self.label, selected and C.text or C.textMuted)
    if self.icon then
      self.icon:SetDesaturated(not selected)
      self.icon:SetAlpha(selected and 1 or 0.6)
    else
      Kit.SetTextColor(self.glyph, selected and C.accent or C.textFaint)
    end
  end
  b:SetScript("OnEnter", function(self) if not self.selected then Kit.SetTextColor(self.label, C.text) end end)
  b:SetScript("OnLeave", function(self) if not self.selected then Kit.SetTextColor(self.label, C.textMuted) end end)
  b:SetScript("OnClick", onClick)
  b:SetSelected(false)
  return b
end

function Window:Build()
  local f = CreateFrame("Frame", "ProfitPathfinderFrame", UIParent)
  self.frame = f
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:SetResizable(true)
  f:EnableMouse(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(520, 480, 1400, 1000)
  else
    f:SetMinResize(520, 480)
    f:SetMaxResize(1400, 1000)
  end
  Kit.Surface(f, { color = C.bg, border = C.borderStrong, radius = T.radius.xl })
  f.bg.opaque = false
  f.bg:SetColor(C.bg)

  local db = PP.db.window
  f:SetSize(db.w or 900, db.h or 620)
  if db.point then
    f:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
  else
    f:SetPoint("CENTER")
  end
  tinsert(UISpecialFrames, "ProfitPathfinderFrame")

  -- Sidebar --------------------------------------------------------------
  local sidebar = CreateFrame("Frame", nil, f)
  self.sidebar = sidebar
  sidebar:SetPoint("TOPLEFT", 1, -1)
  sidebar:SetPoint("BOTTOMLEFT", 1, 1)
  sidebar:SetWidth(SIDEBAR_W)
  Kit.RoundRect(sidebar, { radius = T.radius.xl - 1, color = C.surface, sublevel = -6 })
  local edge = sidebar:CreateTexture(nil, "ARTWORK")
  edge:SetTexture(T.media.white)
  edge:SetVertexColor(unpack(C.border))
  edge:SetWidth(1)
  edge:SetPoint("TOPRIGHT")
  edge:SetPoint("BOTTOMRIGHT")

  local dot = sidebar:CreateTexture(nil, "ARTWORK")
  dot:SetTexture(T.media.circle)
  dot:SetVertexColor(unpack(C.accent))
  dot:SetSize(10, 10)
  dot:SetPoint("TOPLEFT", 18, -26)
  local brand = Kit.Text(sidebar, { size = "md", weight = "bold", text = "Profit Pathfinder" })
  brand:SetPoint("LEFT", dot, "RIGHT", 8, 0)

  self.nav = {}
  local y = -56
  local function addButton(id)
    local b = navButton(sidebar, self.screens[id], function() self:Open(id) end)
    b:SetPoint("TOPLEFT", 10, y)
    b:SetPoint("TOPRIGHT", -10, y)
    self.nav[id] = b
    y = y - 35
  end
  for _, id in ipairs(self.order) do
    local screen = self.screens[id]
    if not screen.group and not screen.pinned then addButton(id) end
  end
  for _, group in ipairs(GROUPS) do
    y = y - 10
    local label = Kit.Text(sidebar, { size = "xs", weight = "semibold", color = C.textFaint, text = group })
    label:SetPoint("TOPLEFT", 22, y)
    y = y - 18
    for _, id in ipairs(self.order) do
      if self.screens[id].group == group then addButton(id) end
    end
  end

  local footer = Kit.Text(sidebar, { size = "xs", color = C.textFaint, wrap = true })
  footer:SetPoint("BOTTOMLEFT", 18, 16)
  footer:SetPoint("BOTTOMRIGHT", -18, 16)
  footer:SetText("v" .. PP.version)
  local pinnedY = 40
  for _, id in ipairs(self.order) do
    if self.screens[id].pinned then
      local b = navButton(sidebar, self.screens[id], function() self:Open(id) end)
      b:SetPoint("BOTTOMLEFT", 10, pinnedY)
      b:SetPoint("BOTTOMRIGHT", -10, pinnedY)
      self.nav[id] = b
      pinnedY = pinnedY + 35
    end
  end

  -- Header ---------------------------------------------------------------
  local header = CreateFrame("Frame", nil, f)
  self.header = header
  header:SetHeight(HEADER_H)
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() f:StartMoving() end)
  header:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    savePosition(f)
  end)

  self.question = Kit.Text(header, { size = "xl", weight = "semibold" })
  self.question:SetPoint("TOPLEFT", PAD, -24)

  local close = Kit.IconButton(header, "×", function() f:Hide() end)
  close:SetPoint("TOPRIGHT", -12, -14)
  self.status = Kit.Badge(header, { height = 22 })
  self.status:SetPoint("RIGHT", close, "LEFT", -8, 0)
  Kit.Tooltip(self.status, function(tt)
    local s = PP.Pricing:Freshness()
    tt:SetText(s.label, 1, 1, 1)
    if s.source then tt:AddLine("Source: " .. s.source, 0.8, 0.8, 0.8) end
    if s.detail then tt:AddLine(s.detail, 0.8, 0.8, 0.8, true) end
    tt:AddLine("Click to open Data Health.", 0.6, 0.6, 0.6)
  end)
  self.status:SetScript("OnMouseUp", function() self:Open("health") end)
  self.question:SetPoint("RIGHT", self.status, "LEFT", -12, 0)

  -- Compact tabs (replace the sidebar on narrow windows)
  local items = {}
  for _, id in ipairs(self.order) do
    items[#items + 1] = { value = id, label = self.screens[id].short or self.screens[id].label }
  end
  self.tabs = Kit.Segmented(header, { items = items, onChange = function(id) self:Open(id) end })

  -- Body -----------------------------------------------------------------
  self.body = CreateFrame("Frame", nil, f)

  -- Resize grip ----------------------------------------------------------
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:GetNormalTexture():SetVertexColor(0.6, 0.65, 0.75, 0.6)
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    savePosition(f)
  end)

  f:SetScript("OnSizeChanged", function() self:Layout() end)
  f:SetScript("OnShow", function()
    PP.Planner:Invalidate() -- prices may have changed while we were closed
    self:UpdateStatus()
  end)
end

function Window:Layout()
  local f = self.frame
  local w, h = f:GetWidth(), f:GetHeight()
  local compact = w < COMPACT_W
  self.compact = compact
  local left = compact and 1 or SIDEBAR_W + 1

  self.sidebar:SetShown(not compact)
  self.tabs:SetShown(compact)
  self.header:ClearAllPoints()
  self.header:SetPoint("TOPLEFT", left, -1)
  self.header:SetPoint("TOPRIGHT", -1, -1)
  local headerH = HEADER_H
  if compact then
    self.tabs:ClearAllPoints()
    self.tabs:SetPoint("TOPLEFT", self.question, "BOTTOMLEFT", 0, -12)
    headerH = HEADER_H + 40
  end
  self.header:SetHeight(headerH)

  self.body:ClearAllPoints()
  self.body:SetPoint("TOPLEFT", f, "TOPLEFT", left + PAD, -headerH - 4)
  self.body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)

  local screen = self.current and self.screens[self.current]
  if screen and screen.Layout then
    screen:Layout(w - left - PAD * 2, h - headerH - 4 - PAD, compact)
  end
end

function Window:UpdateStatus()
  if not self.frame then return end
  local s = PP.Pricing:Freshness()
  self.status:Set(s.label, s.tone)
end

function Window:Open(id, args)
  if not self.frame then self:Build() end
  id = id or self.current or self.order[1]
  local screen = self.screens[id]
  for otherID, other in pairs(self.screens) do
    if other.frame and otherID ~= id then other.frame:Hide() end
    if self.nav[otherID] then self.nav[otherID]:SetSelected(otherID == id) end
  end
  self.tabs:SetValue(id)
  if not screen.frame then
    screen.frame = CreateFrame("Frame", nil, self.body)
    screen.frame:SetAllPoints(self.body)
    screen:Create(screen.frame)
  end
  self.current = id
  self.question:SetText(screen.question)
  self.frame:Show()
  screen.frame:Show()
  self:Layout()
  if screen.OnShow then screen:OnShow(args) end
end

-- Coalesce bursts of updates (a skill-up fires several events) into one refresh.
local refreshQueued
function Window:RequestRefresh()
  if refreshQueued or not self:IsShown() then return end
  refreshQueued = true
  C_Timer.After(0.25, function()
    refreshQueued = nil
    if not self:IsShown() then return end
    self:UpdateStatus()
    local screen = self.screens[self.current]
    if screen and screen.Refresh then screen:Refresh() end
  end)
end

for _, msg in ipairs({ "SKILLS_UPDATED", "KNOWN_UPDATED", "TRAINER_UPDATED", "LEGACY_UPDATED", "SETTINGS_CHANGED",
  "SUPPLY_CHANGED", "GATHERED" }) do
  PP:On(msg, function() Window:RequestRefresh() end)
end
PP:RegisterEvent("AUCTION_HOUSE_CLOSED", function() Window:RequestRefresh() end)
