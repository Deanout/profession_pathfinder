local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- A small route panel docked to the right of the profession window: what to craft now, whether your
-- bags cover it, and what comes next. It only reads; it never touches Blizzard's frames beyond
-- anchoring to them (changing their state from addon code can taint them).
local Overlay = {}
PP.RouteOverlay = Overlay

local WIDTH = 270
local NEXT_STEPS = 2
local MAX_REAGENTS = 6
-- Profession windows this client may show, in the order to prefer them.
local HOSTS = { "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }

local function enabled() return PP.db.settings.overlay ~= false end

local function hostFrame()
  for _, name in ipairs(HOSTS) do
    local f = _G[name]
    if f and f.IsShown and f:IsShown() then return f end
  end
end

-- The profession whose window is open, from the trade skill or craft API.
local function openProfession()
  local name = GetTradeSkillLine and GetTradeSkillLine()
  if (not name or name == "UNKNOWN") and GetCraftDisplaySkillLine then name = GetCraftDisplaySkillLine() end
  if (not name or name == "UNKNOWN") and C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    name = ok and info and info.professionName or name
  end
  return name and PP.Data.ProfByName[name]
end

-- How many crafts of a recipe your bags cover, and what's missing for `count` crafts.
-- Returns canMake, { { itemID, have, need } ... }
function Overlay.Reagents(recipe, count)
  local canMake, lines = math.huge, {}
  for _, r in ipairs(recipe.reagents) do
    local have = GetItemCount(r[1]) or 0
    canMake = math.min(canMake, math.floor(have / r[2]))
    lines[#lines + 1] = { itemID = r[1], have = have, need = r[2] * count }
  end
  return canMake == math.huge and 0 or canMake, lines
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Overlay:Build()
  local f = Kit.Card(UIParent, { radius = T.radius.xl, color = T.Opaque(C.bg) })
  f:SetWidth(WIDTH)
  f:Hide()
  self.frame = f

  f.eyebrow = Kit.Text(f, { size = "xs", weight = "semibold", color = C.accent, text = "PROFIT PATHFINDER" })
  f.eyebrow:SetPoint("TOPLEFT", 14, -12)
  f.close = Kit.Button(f, { variant = "ghost", size = "sm", height = 20, text = "×",
    tooltip = "Hide this panel. /pp overlay brings it back.",
    onClick = function()
      PP.db.settings.overlay = false
      f:Hide()
      PP:Print("Route panel hidden. /pp overlay to show it again.")
    end })
  f.close:SetPoint("TOPRIGHT", -6, -6)
  f.title = Kit.Text(f, { size = "md", weight = "semibold" })
  f.title:SetPoint("TOPLEFT", f.eyebrow, "BOTTOMLEFT", 0, -6)
  f.title:SetPoint("RIGHT", -14, 0)

  f.nowLabel = Kit.Text(f, { size = "xs", weight = "semibold", color = C.textFaint, text = "NOW" })
  f.icon = Kit.Icon(f, 28)
  f.step = Kit.Text(f, { size = "base", weight = "semibold", wrap = true })
  f.stepSub = Kit.Text(f, { size = "sm", color = C.textMuted })
  f.reagents = {}
  for i = 1, MAX_REAGENTS do
    local line = CreateFrame("Frame", nil, f)
    line:SetHeight(16)
    line.name = Kit.Text(line, { size = "sm", color = C.textMuted })
    line.name:SetPoint("LEFT")
    line.count = Kit.Text(line, { size = "sm", weight = "medium", justify = "RIGHT" })
    line.count:SetPoint("RIGHT")
    line.name:SetPoint("RIGHT", line.count, "LEFT", -8, 0)
    f.reagents[i] = line
  end
  f.cover = Kit.Text(f, { size = "sm", wrap = true })
  f.nextLabel = Kit.Text(f, { size = "xs", weight = "semibold", color = C.textFaint, text = "THEN" })
  f.next = {}
  for i = 1, NEXT_STEPS do f.next[i] = Kit.Text(f, { size = "sm", color = C.textMuted }) end
  f.message = Kit.Text(f, { size = "sm", color = C.textMuted, wrap = true })
  f.open = Kit.Button(f, { variant = "secondary", size = "sm", height = 26, text = "Open route  →",
    onClick = function()
      local prof = self.prof
      PP.Window:Open("route", prof and { prof = prof.id, target = self.target } or nil)
    end })
end

---------------------------------------------------------------------------
-- Show / update
---------------------------------------------------------------------------
function Overlay:Update()
  if not enabled() then if self.frame then self.frame:Hide() end return end
  local host = hostFrame()
  local prof = host and openProfession()
  if not prof then if self.frame then self.frame:Hide() end return end
  if not self.frame then self:Build() end
  local f = self.frame
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
  f:SetFrameStrata(host:GetFrameStrata() or "HIGH")
  f:SetFrameLevel((host:GetFrameLevel() or 0) + 10)
  if not self.hooked then self.hooked = {} end
  if not self.hooked[host] then
    -- Hide with the window (a hook only listens; it doesn't change Blizzard's frame).
    self.hooked[host] = true
    host:HookScript("OnHide", function() if f:IsShown() and not hostFrame() then f:Hide() end end)
  end
  self.prof = prof

  local _, from, target = PP.Planner:RouteFor(prof.id)
  self.from, self.target = from, target
  f.title:SetText(prof.name .. "  " .. from .. " → " .. target)
  local plan = PP.Planner:Cached(prof.id, from, target)
  if plan then
    self:Render(plan)
  elseif PP.Pricing:HasAuctionSource() then
    self:Render(nil, "Planning your route…")
    PP.Planner:Request("overlay", { { prof = prof.id, from = from, target = target } }, function(plans)
      if self.prof == prof then self:Render(plans[1]) end
    end)
  else
    self:Render(nil, "Install Auctionator or TSM and scan the Auction House to plan a route.")
  end
  f:Show()
end

function Overlay:Render(plan, message)
  local f = self.frame
  local seg, rest = nil, {}
  if plan and not plan.gapAt then
    for _, s in ipairs(plan.segments) do
      if not seg then seg = s elseif #rest < NEXT_STEPS then rest[#rest + 1] = s end
    end
    if not seg then message = "You're at " .. plan.target .. ". Pick a higher target on the Route screen." end
  elseif plan and plan.gapAt then
    message = "No priced recipe covers skill " .. plan.gapAt .. "–" .. plan.gapEnd .. ". See Data Health."
  end
  self.segment = seg

  local showStep = seg ~= nil and not message
  for _, w in ipairs({ f.nowLabel, f.icon, f.step, f.stepSub, f.cover }) do w:SetShown(showStep) end
  for _, line in ipairs(f.reagents) do line:Hide() end
  f.message:SetShown(message ~= nil)
  f.message:SetText(message or "")

  if showStep then
    if seg.kind == "train" then
      f.icon:SetTexture(self.prof.icon)
      f.step:SetText("Train " .. seg.rank.name)
      f.stepSub:SetText("Visit a trainer to raise your cap to " .. seg.rank.cap .. ".")
      f.cover:SetText("")
      self.reagentCount = 0
    else
      local recipe = seg.cand.recipe
      local name = recipe.product and PP.Data.ItemName(recipe.product) or recipe.name
      f.icon:SetTexture(recipe.product and PP.Data.ItemIcon(recipe.product) or self.prof.icon)
      f.step:SetText(seg.craftCount .. "× " .. name .. (seg.batch and "  |cff34d399SELL ON AH|r" or ""))
      f.stepSub:SetText("Skill " .. seg.from .. " → " .. seg.to)
      local canMake, lines = Overlay.Reagents(recipe, seg.craftCount)
      self.reagentCount = math.min(#lines, MAX_REAGENTS)
      local short = 0
      for i = 1, self.reagentCount do
        local l, line = lines[i], f.reagents[i]
        line.name:SetText(PP.Data.ItemName(l.itemID))
        line.count:SetText(math.min(l.have, l.need) .. " / " .. l.need)
        Kit.SetTextColor(line.count, l.have >= l.need and C.success or C.warning)
        if l.have < l.need then short = short + 1 end
        line:Show()
      end
      self.canMake = canMake
      if short == 0 then
        f.cover:SetText("|cff34d399✓|r Your bags cover all " .. seg.craftCount .. ".")
      else
        f.cover:SetText("You can make " .. canMake .. " now. Shopping lists the rest.")
      end
    end
  end

  f.nextLabel:SetShown(#rest > 0 and not message)
  for i, text in ipairs(f.next) do
    local s = rest[i]
    if s and not message then
      if s.kind == "train" then
        text:SetText(s.at .. "  Train " .. s.rank.name)
      else
        text:SetText(s.from .. " → " .. s.to .. "   " .. s.craftCount .. "× " .. s.cand.recipe.name)
      end
      text:Show()
    else
      text:Hide()
    end
  end
  self:Layout(#rest)
end

function Overlay:Layout(nextCount)
  local f = self.frame
  local inner = WIDTH - 28
  local y = -12 - 12 - 6 - 16 - 12
  local function place(w, h, x)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + (x or 0), y)
    y = y - h
  end
  if f.message:IsShown() then
    f.message:SetWidth(inner)
    place(f.message, f.message:GetStringHeight() + 10)
  end
  if f.step:IsShown() then
    place(f.nowLabel, 16)
    f.icon:ClearAllPoints()
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
    f.step:ClearAllPoints()
    f.step:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
    f.step:SetWidth(inner - 38)
    f.stepSub:ClearAllPoints()
    f.stepSub:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -3)
    y = y - math.max(32, f.step:GetStringHeight() + 3 + 14) - 8
    for i = 1, self.reagentCount or 0 do
      local line = f.reagents[i]
      line:SetWidth(inner)
      place(line, 18)
    end
    f.cover:SetWidth(inner)
    y = y - 4
    place(f.cover, f.cover:GetStringHeight() + 10)
  end
  if nextCount > 0 and f.nextLabel:IsShown() then
    y = y - 4
    place(f.nextLabel, 16)
    for i = 1, nextCount do place(f.next[i], 17) end
  end
  y = y - 8
  f.open:ClearAllPoints()
  f.open:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y)
  y = y - 26 - 12
  f:SetHeight(-y)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- The window's frame is shown a moment after the event; check again shortly after.
local function soon() C_Timer.After(0.15, function() Overlay:Update() end) end
for _, event in ipairs({ "TRADE_SKILL_SHOW", "CRAFT_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
  PP:RegisterEvent(event, soon)
end
for _, event in ipairs({ "TRADE_SKILL_CLOSE", "CRAFT_CLOSE" }) do
  PP:RegisterEvent(event, function() if Overlay.frame then Overlay.frame:Hide() end end)
end
-- Skill-ups, looted reagents and re-planned routes change what the panel says.
local function refresh()
  if Overlay.frame and Overlay.frame:IsShown() then Overlay:Update() end
end
for _, msg in ipairs({ "SKILLS_UPDATED", "SETTINGS_CHANGED", "KNOWN_UPDATED", "SUPPLY_CHANGED" }) do PP:On(msg, refresh) end
PP:RegisterEvent("BAG_UPDATE_DELAYED", refresh)

function Overlay:Toggle()
  PP.db.settings.overlay = not enabled()
  PP:Print("Route panel " .. (enabled() and "shown with your profession window." or "hidden."))
  if enabled() then self:Update() elseif self.frame then self.frame:Hide() end
end
