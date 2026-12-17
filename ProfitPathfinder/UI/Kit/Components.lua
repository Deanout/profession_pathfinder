local _, PP = ...
local T = PP.Theme
local C = T.color

-- Small component library. Every component is a plain WoW frame with a few helper methods.
local Kit = {}
PP.Kit = Kit

local function setColor(region, c)
  region:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
end

local function setTextColor(fs, c)
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end
Kit.SetTextColor = setTextColor

---------------------------------------------------------------------------
-- RoundRect: a rounded rectangle from 9 textures (4 circle quadrants + 5 solid fills).
---------------------------------------------------------------------------
local RoundRect = {}
RoundRect.__index = RoundRect

function Kit.RoundRect(frame, opts)
  opts = opts or {}
  local r = opts.radius or T.radius.lg
  local inset = opts.inset or 0
  local self = setmetatable({ textures = {}, opaque = opts.opaque }, RoundRect)
  local function tex(file)
    local t = frame:CreateTexture(nil, opts.layer or "BACKGROUND", nil, opts.sublevel or 0)
    t:SetTexture(file)
    if t.SetSnapToPixelGrid then
      t:SetSnapToPixelGrid(false)
      t:SetTexelSnappingBias(0)
    end
    table.insert(self.textures, t)
    return t
  end
  local tl, tr, bl, br = tex(T.media.circle), tex(T.media.circle), tex(T.media.circle), tex(T.media.circle)
  tl:SetTexCoord(0, 0.5, 0, 0.5)
  tr:SetTexCoord(0.5, 1, 0, 0.5)
  bl:SetTexCoord(0, 0.5, 0.5, 1)
  br:SetTexCoord(0.5, 1, 0.5, 1)
  for _, t in ipairs({ tl, tr, bl, br }) do t:SetSize(r, r) end
  tl:SetPoint("TOPLEFT", inset, -inset)
  tr:SetPoint("TOPRIGHT", -inset, -inset)
  bl:SetPoint("BOTTOMLEFT", inset, inset)
  br:SetPoint("BOTTOMRIGHT", -inset, inset)
  local top, bottom, mid = tex(T.media.white), tex(T.media.white), tex(T.media.white)
  top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
  top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
  bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
  bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
  mid:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
  mid:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
  self:SetColor(opts.color or C.surface)
  return self
end

function RoundRect:SetColor(c, alpha)
  if self.opaque then c, alpha = T.Opaque(c), nil end
  for _, t in ipairs(self.textures) do t:SetVertexColor(c[1], c[2], c[3], alpha or c[4] or 1) end
end

function RoundRect:SetShown(shown)
  for _, t in ipairs(self.textures) do t:SetShown(shown) end
end

-- Background (+ optional 1px border) on an existing frame. Sets frame.bg / frame.border.
function Kit.Surface(frame, opts)
  opts = opts or {}
  local r = opts.radius or T.radius.lg
  if opts.border then
    frame.border = Kit.RoundRect(frame, { radius = r, color = opts.border, sublevel = -8 })
  end
  frame.bg = Kit.RoundRect(frame, {
    radius = opts.border and math.max(1, r - 1) or r, inset = opts.border and 1 or 0,
    color = opts.color or C.surface, sublevel = -7, opaque = opts.border ~= nil,
  })
  return frame
end

function Kit.Card(parent, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, parent)
  Kit.Surface(f, { color = opts.color or C.surface, border = opts.border or C.border, radius = opts.radius })
  return f
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
function Kit.Text(parent, opts)
  opts = opts or {}
  local fs = parent:CreateFontString(nil, opts.layer or "OVERLAY")
  T.SetFont(fs, opts.size or "base", opts.weight)
  setTextColor(fs, opts.color or C.text)
  fs:SetJustifyH(opts.justify or "LEFT")
  fs:SetJustifyV(opts.justifyV or "MIDDLE")
  fs:SetWordWrap(opts.wrap or false)
  if opts.wrap and fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
  if opts.text then fs:SetText(opts.text) end
  return fs
end

function Kit.Divider(parent)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture(T.media.white)
  setColor(t, C.border)
  t:SetHeight(1)
  return t
end

---------------------------------------------------------------------------
-- Icon with rounded corners (mask where the client supports it)
---------------------------------------------------------------------------
function Kit.Icon(parent, size)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetSize(size, size)
  if parent.CreateMaskTexture then
    local mask = parent:CreateMaskTexture()
    mask:SetTexture("Interface\\AddOns\\ProfitPathfinder\\Media\\RoundSquare", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t)
    t:AddMaskTexture(mask)
    t:SetTexCoord(0.06, 0.94, 0.06, 0.94)
  else
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  return t
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
function Kit.Tooltip(frame, fill)
  if frame.SetMouseMotionEnabled then frame:SetMouseMotionEnabled(true) else frame:EnableMouse(true) end
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if fill(GameTooltip, self) ~= false then GameTooltip:Show() end
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Button
---------------------------------------------------------------------------
local VARIANTS = {
  primary = { bg = C.accentStrong, hover = C.accent, text = T.hex("0b1120") },
  secondary = { bg = C.raised, hover = C.raisedHover, text = C.text },
  ghost = { bg = { 0, 0, 0, 0 }, hover = C.raised, text = C.textMuted, hoverText = C.text },
}

function Kit.Button(parent, opts)
  opts = opts or {}
  local v = VARIANTS[opts.variant or "secondary"]
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(opts.height or 28)
  b.bg = Kit.RoundRect(b, { radius = T.radius.md, color = v.bg })
  b.label = Kit.Text(b, { size = opts.size or "base", weight = "medium", color = v.text, justify = "CENTER" })
  b.label:SetPoint("CENTER")
  b.variant = v

  function b:SetText(text)
    self.label:SetText(text)
    if not opts.width then self:SetWidth(math.ceil(self.label:GetStringWidth()) + T.space(3) * 2) end
  end
  b:SetText(opts.text or "")
  if opts.width then b:SetWidth(opts.width) end

  b:SetScript("OnEnter", function(self)
    self.bg:SetColor(v.hover)
    if v.hoverText then setTextColor(self.label, v.hoverText) end
  end)
  b:SetScript("OnLeave", function(self)
    self.bg:SetColor(v.bg)
    setTextColor(self.label, v.text)
  end)
  b:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 0, -1) end)
  b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", 0, 0) end)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, button)
    if opts.onClick then opts.onClick(self, button) end
  end)
  if opts.tooltip then
    Kit.Tooltip(b, function(tt)
      tt:SetText(opts.tooltip, 1, 1, 1, 1, true)
    end)
  end
  return b
end

-- Square icon-only ghost button, e.g. the window's close "×".
function Kit.IconButton(parent, glyph, onClick, size)
  local b = Kit.Button(parent, { variant = "ghost", text = glyph, width = size or 28, height = size or 28, size = "lg", onClick = onClick })
  return b
end

---------------------------------------------------------------------------
-- Badge (pill)
---------------------------------------------------------------------------
function Kit.Badge(parent, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, parent)
  local h = opts.height or 18
  f:SetHeight(h)
  f.bg = Kit.RoundRect(f, { radius = h / 2 })
  f.label = Kit.Text(f, { size = "xs", weight = "semibold" })
  f.label:SetPoint("CENTER")
  function f:Set(text, tone)
    local t = T.tone[tone or "neutral"]
    self.bg:SetColor(t[2])
    setTextColor(self.label, t[1])
    self.label:SetText(text)
    self:SetWidth(math.ceil(self.label:GetStringWidth()) + 16)
  end
  f:Set(opts.text or "", opts.tone)
  return f
end

---------------------------------------------------------------------------
-- Stat card: LABEL / big value / hint
---------------------------------------------------------------------------
function Kit.Stat(parent, opts)
  local f = Kit.Card(parent)
  f:SetHeight(60)
  f.label = Kit.Text(f, { size = "sm", weight = "medium", color = C.textMuted, text = opts.label or "" })
  f.label:SetPoint("TOPLEFT", 12, -11)
  f.label:SetPoint("RIGHT", -12, 0)
  f.value = Kit.Text(f, { size = "xl", weight = "semibold" })
  f.value:SetPoint("TOPLEFT", f.label, "BOTTOMLEFT", 0, -6)
  f.hint = Kit.Text(f, { size = "sm", color = C.textFaint })
  f.hint:SetPoint("BOTTOMLEFT", f.value, "BOTTOMRIGHT", 6, 2)
  f.hint:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  function f:SetLabel(text)
    self.label:SetText(text)
  end
  function f:Set(value, hint, color)
    self.value:SetText(value or "—")
    setTextColor(self.value, color or C.text)
    self.hint:SetText(hint or "")
  end
  f:Set(opts.value, opts.hint)
  return f
end

---------------------------------------------------------------------------
-- Segmented control (chips)
---------------------------------------------------------------------------
function Kit.Segmented(parent, opts)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(30)
  Kit.Surface(f, { color = C.raised, radius = T.radius.md })
  f.buttons = {}
  local x = 3
  for _, item in ipairs(opts.items) do
    local b = CreateFrame("Button", nil, f)
    b.value = item.value
    b.bg = Kit.RoundRect(b, { radius = T.radius.sm, color = C.surface })
    b.label = Kit.Text(b, { size = "sm", weight = "medium", justify = "CENTER", text = item.label })
    b.label:SetPoint("CENTER")
    local w = math.ceil(b.label:GetStringWidth()) + T.space(3) * 2
    b:SetSize(w, 24)
    b:SetPoint("LEFT", x, 0)
    x = x + w + 2
    b:SetScript("OnClick", function() f:SetValue(item.value, true) end)
    b:SetScript("OnEnter", function(self) if f.value ~= self.value then setTextColor(self.label, C.text) end end)
    b:SetScript("OnLeave", function(self) if f.value ~= self.value then setTextColor(self.label, C.textMuted) end end)
    if item.tooltip then Kit.Tooltip(b, function(tt) tt:SetText(item.tooltip, 1, 1, 1, 1, true) end) end
    table.insert(f.buttons, b)
  end
  f:SetWidth(x + 1)
  function f:SetValue(value, byUser)
    self.value = value
    for _, b in ipairs(self.buttons) do
      local selected = b.value == value
      b.bg:SetShown(selected)
      setTextColor(b.label, selected and C.text or C.textMuted)
    end
    if byUser and opts.onChange then opts.onChange(value) end
  end
  f:SetValue(opts.value)
  return f
end

---------------------------------------------------------------------------
-- Toggle switch with label
---------------------------------------------------------------------------
function Kit.Toggle(parent, opts)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(20)
  local track = CreateFrame("Frame", nil, b)
  track:SetSize(28, 16)
  track:SetPoint("LEFT")
  track.bg = Kit.RoundRect(track, { radius = 8 })
  local knob = track:CreateTexture(nil, "ARTWORK")
  knob:SetTexture(T.media.circle)
  knob:SetSize(12, 12)
  b.label = Kit.Text(b, { size = "sm", color = C.textMuted, text = opts.label })
  b.label:SetPoint("LEFT", track, "RIGHT", 8, 0)
  b:SetWidth(28 + 8 + math.ceil(b.label:GetStringWidth()))
  function b:SetValue(value, byUser)
    self.value = value and true or false
    track.bg:SetColor(self.value and C.accentStrong or C.borderStrong)
    knob:ClearAllPoints()
    knob:SetPoint(self.value and "RIGHT" or "LEFT", track, self.value and -2 or 2, 0)
    if byUser and opts.onChange then opts.onChange(self.value) end
  end
  b:SetScript("OnClick", function(self) self:SetValue(not self.value, true) end)
  b:SetScript("OnEnter", function(self) setTextColor(self.label, C.text) end)
  b:SetScript("OnLeave", function(self) setTextColor(self.label, C.textMuted) end)
  if opts.tooltip then Kit.Tooltip(b, function(tt) tt:SetText(opts.tooltip, 1, 1, 1, 1, true) end) end
  b:SetValue(opts.value)
  return b
end

---------------------------------------------------------------------------
-- Progress bar
---------------------------------------------------------------------------
function Kit.Progress(parent, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, parent)
  local h = opts.height or 4
  f:SetHeight(h)
  f.track = Kit.RoundRect(f, { radius = h / 2, color = opts.trackColor or C.raised })
  f.fillFrame = CreateFrame("Frame", nil, f)
  f.fillFrame:SetPoint("TOPLEFT")
  f.fillFrame:SetPoint("BOTTOMLEFT")
  f.fill = Kit.RoundRect(f.fillFrame, { radius = h / 2, color = opts.color or C.accent, sublevel = 1 })
  function f:SetProgress(value)
    value = math.max(0, math.min(1, value or 0))
    self.progress = value
    local w = (self:GetWidth() or 0) * value
    self.fillFrame:SetWidth(math.max(h, w))
    self.fillFrame:SetShown(value > 0)
  end
  function f:SetFillColor(c) self.fill:SetColor(c) end
  f:SetScript("OnSizeChanged", function(self) self:SetProgress(self.progress) end)
  f:SetProgress(0)
  return f
end

---------------------------------------------------------------------------
-- Scroll area with a slim scrollbar. Put children on area.content.
---------------------------------------------------------------------------
function Kit.ScrollArea(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(1, 1)
  sf:SetScrollChild(content)
  sf.content = content

  local bar = CreateFrame("Frame", nil, parent) -- not on sf: scroll frames clip their children
  bar:SetWidth(4)
  bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 6, 0)
  bar:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 6, 0)
  local thumb = CreateFrame("Frame", nil, bar)
  thumb:SetWidth(4)
  Kit.RoundRect(thumb, { radius = 2, color = C.borderStrong })

  local function maxScroll()
    return math.max(0, content:GetHeight() - sf:GetHeight())
  end
  local function update()
    local max = maxScroll()
    local cur = math.min(sf:GetVerticalScroll(), max)
    sf:SetVerticalScroll(cur)
    bar:SetShown(max > 1)
    if max > 1 then
      local viewH = sf:GetHeight()
      local th = math.max(24, viewH * viewH / content:GetHeight())
      thumb:SetHeight(th)
      thumb:ClearAllPoints()
      thumb:SetPoint("TOP", bar, "TOP", 0, -(viewH - th) * (cur / max))
    end
  end
  sf.Update = update

  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local target = self:GetVerticalScroll() - delta * 48
    self:SetVerticalScroll(math.max(0, math.min(maxScroll(), target)))
    update()
  end)
  sf:SetScript("OnSizeChanged", function(_, w)
    content:SetWidth(w)
    update()
  end)
  function sf:SetContentHeight(h)
    content:SetHeight(math.max(1, h))
    update()
  end
  function sf:ScrollToTop()
    self:SetVerticalScroll(0)
    update()
  end
  return sf
end

---------------------------------------------------------------------------
-- Select: a button that opens a menu of options
---------------------------------------------------------------------------
local menu, blocker
local function getMenu()
  if menu then return menu end
  blocker = CreateFrame("Button", nil, UIParent)
  blocker:SetAllPoints(UIParent)
  blocker:SetFrameStrata("FULLSCREEN_DIALOG")
  blocker:Hide()
  blocker:SetScript("OnClick", function() menu:Hide() end)
  menu = CreateFrame("Frame", nil, UIParent)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetFrameLevel(blocker:GetFrameLevel() + 10)
  menu:EnableMouse(true)
  Kit.Surface(menu, { color = C.raised, border = C.borderStrong, radius = T.radius.lg })
  menu.rows = {}
  menu:Hide()
  menu:SetScript("OnHide", function() blocker:Hide() end)
  menu:SetScript("OnShow", function() blocker:Show() end)
  return menu
end

function Kit.Select(parent, opts)
  local b = Kit.Button(parent, { variant = "secondary", width = opts.width or 180, height = 30 })
  b.icon = Kit.Icon(b, 18)
  b.icon:SetPoint("LEFT", 8, 0)
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
  b.label:SetPoint("RIGHT", -24, 0)
  b.label:SetJustifyH("LEFT")
  local chevron = Kit.Text(b, { size = "md", color = C.textMuted, text = "⌄" })
  chevron:SetPoint("RIGHT", -10, 3)

  function b:SetValue(value, byUser)
    self.value = value
    for _, item in ipairs(opts.items) do
      if item.value == value then
        self.label:SetText(item.label)
        self.icon:SetTexture(item.icon)
        self.icon:SetShown(item.icon ~= nil)
      end
    end
    if byUser and opts.onChange then opts.onChange(value) end
  end

  b:SetScript("OnClick", function(self)
    local m = getMenu()
    if m:IsShown() and m.owner == self then m:Hide() return end
    m.owner = self
    for _, row in ipairs(m.rows) do row:Hide() end
    local y = -4
    for i, item in ipairs(opts.items) do
      local row = m.rows[i]
      if not row then
        row = CreateFrame("Button", nil, m)
        row:SetHeight(28)
        row.bg = Kit.RoundRect(row, { radius = T.radius.sm, color = C.raisedHover })
        row.icon = Kit.Icon(row, 18)
        row.icon:SetPoint("LEFT", 8, 0)
        row.label = Kit.Text(row, { size = "base" })
        row.label:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.hint = Kit.Text(row, { size = "sm", color = C.textFaint, justify = "RIGHT" })
        row.hint:SetPoint("RIGHT", -10, 0)
        row:SetScript("OnEnter", function(r) r.bg:SetShown(true) end)
        row:SetScript("OnLeave", function(r) r.bg:SetShown(r.selected) end)
        m.rows[i] = row
      end
      row:SetPoint("TOPLEFT", 4, y)
      row:SetPoint("TOPRIGHT", -4, y)
      row.icon:SetTexture(item.icon)
      row.label:SetText(item.label)
      row.hint:SetText(item.hint or "")
      row.selected = item.value == self.value
      row.bg:SetShown(row.selected)
      row:SetScript("OnClick", function()
        m:Hide()
        self:SetValue(item.value, true)
      end)
      row:Show()
      y = y - 28
    end
    m:SetSize(math.max(self:GetWidth(), 220), -y + 4)
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -4)
    m:Show()
  end)

  b:SetValue(opts.value)
  return b
end

---------------------------------------------------------------------------
-- Empty / error state: icon glyph, title, body, optional action
---------------------------------------------------------------------------
function Kit.EmptyState(parent)
  local f = CreateFrame("Frame", nil, parent)
  f.glyph = Kit.Text(f, { size = "xxl", color = C.textFaint, justify = "CENTER" })
  f.glyph:SetPoint("TOP", 0, 0)
  f.title = Kit.Text(f, { size = "lg", weight = "semibold", justify = "CENTER" })
  f.title:SetPoint("TOP", f.glyph, "BOTTOM", 0, -10)
  f.body = Kit.Text(f, { size = "base", color = C.textMuted, justify = "CENTER", wrap = true })
  f.body:SetPoint("TOP", f.title, "BOTTOM", 0, -8)
  f.body:SetWidth(360)
  f.action = Kit.Button(f, { variant = "primary" })
  f.action:SetPoint("TOP", f.body, "BOTTOM", 0, -16)
  f:SetSize(380, 180)
  function f:Set(o)
    self.glyph:SetText(o.glyph or "")
    self.title:SetText(o.title or "")
    self.body:SetText(o.body or "")
    self.action:SetShown(o.action ~= nil)
    if o.action then
      self.action:SetText(o.action)
      self.action:SetScript("OnClick", o.onAction)
    end
  end
  return f
end

-- A summary card: a short label, a title, a line of detail, an optional value on the right and an
-- optional action. tone "accent" is for the one recommendation on the Briefing; every other screen
-- uses "neutral", so only one thing in the app shouts.
--   c:Set({ label, title, body, value, valueColor, action = { label, onClick } })
--   c:Fit(width) lays it out and returns its height.
function Kit.Callout(parent, opts)
  opts = opts or {}
  local accent = opts.tone == "accent"
  local f = Kit.Card(parent, {
    color = accent and C.accentSoft or C.surface,
    border = accent and T.hex("38bdf8", 0.35) or C.border,
    radius = T.radius.xl,
  })
  f.accent = accent
  f.label = Kit.Text(f, { size = "sm", weight = "medium", color = accent and C.accent or C.textMuted })
  f.title = Kit.Text(f, { size = accent and "xxl" or "xl", weight = accent and "bold" or "semibold" })
  f.body = Kit.Text(f, { size = "base", color = C.textMuted, wrap = true, justifyV = "TOP" })
  f.value = Kit.Text(f, { size = "xl", weight = "semibold", justify = "RIGHT" })
  f.action = Kit.Button(f, { variant = accent and "primary" or "secondary", height = accent and 34 or 30 })
  function f:Set(o)
    self.label:SetText(o.label or "")
    self.title:SetText(o.title or "")
    self.body:SetText(o.body or "")
    self.value:SetText(o.value or "")
    setTextColor(self.value, o.valueColor or C.text)
    self.action:SetShown(o.action ~= nil)
    if o.action then
      self.action:SetText(o.action.label)
      self.action:SetScript("OnClick", o.action.onClick)
    end
  end
  function f:Fit(width)
    local pad = accent and 20 or 16
    self:SetWidth(width)
    local right = pad
    if self.action:IsShown() then right = right + self.action:GetWidth() + 16 end
    local valueW = (self.value:GetText() or "") ~= "" and (self.value:GetStringWidth() + 16) or 0
    local textW = math.max(120, width - pad - right - valueW)
    local y = -pad
    local function place(t, gap)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y)
      t:SetWidth(textW)
      local h = (t:GetText() or "") ~= "" and t:GetStringHeight() or 0
      if h > 0 then y = y - h - gap end
    end
    place(self.label, 6)
    place(self.title, 6)
    place(self.body, 0)
    local h = math.max(-y + pad, accent and 112 or 84)
    self:SetHeight(h)
    self.action:ClearAllPoints()
    self.action:SetPoint("RIGHT", self, "RIGHT", -pad, 0)
    self.value:ClearAllPoints()
    if self.action:IsShown() then
      self.value:SetPoint("RIGHT", self.action, "LEFT", -16, 0)
    else
      self.value:SetPoint("RIGHT", self, "RIGHT", -pad, 0)
    end
    return h
  end
  return f
end

-- A heading for a group of rows: sentence case, quiet.
function Kit.SectionLabel(parent, text)
  return Kit.Text(parent, { size = "sm", weight = "semibold", color = C.textMuted, text = text })
end

-- The empty state every screen shows when no AH addon is installed.
Kit.NO_PRICE_SOURCE = { glyph = "⚠", title = "No price source",
  body = "Install Auctionator or TradeSkillMaster, then scan the Auction House." }
