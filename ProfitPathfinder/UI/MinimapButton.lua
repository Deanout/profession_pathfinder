local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- Minimap button: left-click opens the window, right-click jumps to your route, drag to move it
-- around the minimap edge. The tooltip previews your next step so it's useful without opening.
-- Also registers a LibDataBroker launcher when a broker display (Titan, ElvUI, ...) is loaded.
local MinimapButton = {}
PP.MinimapButton = MinimapButton

local ICON = "Interface\\Icons\\INV_Misc_Coin_02"
local SIZE = 32

-- Which quadrants of each minimap shape are round (true) or square (false): the button follows
-- the circle in round quadrants and the edge in square ones (shapes reported by minimap addons
-- via GetMinimapShape). Quadrant q = 1 + (x < 0) + 2 * (y > 0):
-- 1 bottom-right, 2 bottom-left, 3 top-right, 4 top-left.
local SHAPES = {
  ROUND = { true, true, true, true },
  SQUARE = { false, false, false, false },
  ["CORNER-TOPLEFT"] = { false, false, false, true },
  ["CORNER-TOPRIGHT"] = { false, false, true, false },
  ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
  ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
  ["SIDE-LEFT"] = { false, true, false, true },
  ["SIDE-RIGHT"] = { true, false, true, false },
  ["SIDE-TOP"] = { false, false, true, true },
  ["SIDE-BOTTOM"] = { true, true, false, false },
  ["TRICORNER-TOPLEFT"] = { false, true, true, true },
  ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
  ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
  ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function db()
  PP.db.minimap = PP.db.minimap or { angle = 200, hide = false }
  return PP.db.minimap
end

-- Offset from the minimap's center for an angle in degrees.
function MinimapButton.Offset(angleDeg, halfW, halfH, shape)
  local a = math.rad(angleDeg)
  local x, y = math.cos(a), math.sin(a)
  local q = 1
  if x < 0 then q = q + 1 end
  if y > 0 then q = q + 2 end
  local round = (SHAPES[shape or "ROUND"] or SHAPES.ROUND)[q]
  local w, h = halfW + 10, halfH + 10
  if round then
    return x * w, y * h
  end
  -- Square quadrant: push out along the diagonal, then clamp to the edge.
  local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
  return math.max(-w, math.min(x * dw, w)), math.max(-h, math.min(y * dh, h))
end

function MinimapButton:UpdatePosition()
  local b = self.button
  if not b then return end
  local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
  local x, y = self.Offset(db().angle, Minimap:GetWidth() / 2, Minimap:GetHeight() / 2, shape)
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- Cursor angle around the minimap center, in degrees [0, 360).
local function cursorAngle()
  local mx, my = Minimap:GetCenter()
  local px, py = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  return math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360
end

-- The tooltip's "what's next": the route the Route screen would show, if it's been priced.
local function nextStepLines(tt)
  local route = PP.Window.screens.route
  if not (route and route.Selection) then return end
  local profID, from, target = route:Selection()
  local prof = PP.Data.ProfByID[profID]
  local plan = PP.Planner:Cached(profID, from, target)
  tt:AddLine(" ")
  tt:AddLine(prof.name .. "  " .. from .. " → " .. target, 1, 1, 1)
  if plan and not plan.gapAt then
    tt:AddDoubleLine("Reagents", PP.FormatMoney(plan.spend, { noCopper = true }), 0.6, 0.65, 0.72, 1, 1, 1)
    for _, seg in ipairs(plan.segments) do
      if seg.kind == "craft" then
        tt:AddDoubleLine("Next", seg.craftCount .. "× " .. seg.cand.recipe.name, 0.6, 0.65, 0.72, 1, 1, 1)
        break
      end
    end
  else
    tt:AddLine("Open the window to price your route.", 0.6, 0.65, 0.72)
  end
end

function MinimapButton.FillTooltip(tt)
  tt:SetText("Profit Pathfinder", 0.22, 0.74, 0.97)
  local claimed, total = PP.Legacy:Counts()
  tt:AddLine(claimed .. " of " .. total .. " profession Legacy Points claimed", 0.8, 0.8, 0.8)
  nextStepLines(tt)
  tt:AddLine(" ")
  tt:AddLine("Click: Legacy Board   Right-click: Route", 0.6, 0.65, 0.72)
  tt:AddLine("Drag to move   /pp minimap to hide", 0.45, 0.5, 0.58)
end

local function onClick(_, button)
  if button == "RightButton" then
    if PP.Window:IsShown() and PP.Window.current == "route" then PP.Window:Hide() else PP.Window:Open("route") end
  else
    if PP.Window:IsShown() and PP.Window.current == "legacy" then PP.Window:Hide() else PP.Window:Open("legacy") end
  end
end

function MinimapButton:Build()
  if self.button then return end
  local b = CreateFrame("Button", "ProfitPathfinderMinimapButton", Minimap)
  self.button = b
  b:SetSize(SIZE, SIZE)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")

  -- Ring (border) under a dark disc, Tailwind-style; the ring lights up on hover.
  b.ring = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  b.ring:SetTexture(T.media.circle)
  b.ring:SetAllPoints()
  b.ring:SetVertexColor(unpack(C.borderStrong))
  b.disc = b:CreateTexture(nil, "BACKGROUND", nil, 0)
  b.disc:SetTexture(T.media.circle)
  b.disc:SetPoint("TOPLEFT", 2, -2)
  b.disc:SetPoint("BOTTOMRIGHT", -2, 2)
  b.disc:SetVertexColor(unpack(T.Opaque(C.bg)))

  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture(ICON)
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("CENTER")
  if b.CreateMaskTexture then
    local mask = b:CreateMaskTexture()
    mask:SetTexture(T.media.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(b.icon)
    b.icon:AddMaskTexture(mask)
  else
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end

  b:SetScript("OnEnter", function(self)
    self.ring:SetVertexColor(unpack(C.accent))
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    MinimapButton.FillTooltip(GameTooltip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self.ring:SetVertexColor(unpack(C.borderStrong))
    GameTooltip:Hide()
  end)
  b:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", 1, -1) end)
  b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    GameTooltip:Hide()
    self:SetScript("OnUpdate", function()
      db().angle = cursorAngle()
      MinimapButton:UpdatePosition()
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self.dragging = false
    self:SetScript("OnUpdate", nil)
    self.icon:SetPoint("CENTER", 0, 0)
  end)

  self:UpdatePosition()
  b:SetShown(not db().hide)
end

function MinimapButton:SetHidden(hidden)
  db().hide = hidden and true or false
  if self.button then self.button:SetShown(not hidden) end
end

-- LibDataBroker launcher, for broker bars. Uses the library only if another addon loaded it.
local function registerBroker()
  local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
  if not ldb or ldb:GetDataObjectByName("ProfitPathfinder") then return end
  ldb:NewDataObject("ProfitPathfinder", {
    type = "launcher",
    label = "Profit Pathfinder",
    icon = ICON,
    OnClick = onClick,
    OnTooltipShow = MinimapButton.FillTooltip,
  })
end

PP:On("LOGIN", function()
  if Minimap then MinimapButton:Build() end
  registerBroker()
end)
