local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "What can I craft for profit?"
-- One profession at a time: a bar chart of the best profit per craft at each skill level (where
-- the money jumps), then the crafts themselves, sortable, filtered to what you can make now.
local Screen = {
  id = "profit",
  label = "Profit",
  glyph = "↑",
  question = "What can I craft for profit?",
}

local CHART_H = 112
local ROW_H = 52
local MAX_ROWS = 60

local ACCESS_BADGE = {
  known = { "KNOWN", "success" },
  vendor = { "VENDOR PATTERN", "accent" },
  favor = { "FAVOR PATTERN", "accent" },
  ah = { "AH PATTERN", "accent" },
}

local function signedMoney(copper)
  return (copper >= 0 and "+" or "") .. PP.FormatMoney(copper, { noCopper = math.abs(copper) >= 10000 })
end

local function liquidityText(e)
  if e.channel ~= "AH" then return "to a vendor" end
  if e.saleRate then return math.floor(e.saleRate * 100 + 0.5) .. "% of listings sell" end
  local days = e.ageDays
  if not days then return "not seen lately" end
  if days == 0 then return "seen today" end
  return "seen " .. days .. "d ago"
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  local items = {}
  for _, prof in ipairs(PP.Data.Professions) do
    items[#items + 1] = { value = prof.id, label = prof.name, icon = prof.icon }
  end
  self.profSelect = Kit.Select(frame, { items = items, width = 190, onChange = function(id)
    PP.charDB.profit = PP.charDB.profit or {}
    PP.charDB.profit.prof = id
    self:Refresh()
  end })
  self.filter = Kit.Segmented(frame, {
    items = {
      { value = "now", label = "Make now", tooltip = "Recipes you know." },
      { value = "learnable", label = "Learnable", tooltip = "Recipes you know or can learn at your skill." },
      { value = "all", label = "Any skill", tooltip = "Everything you could get, at any skill." },
    },
    onChange = function(v) self:SetOption("filter", v) end,
  })
  self.sort = Kit.Segmented(frame, {
    items = {
      { value = "profit", label = "Profit" },
      { value = "margin", label = "Margin" },
      { value = "fresh", label = "Sells well", tooltip = "Likeliest to sell first: TSM's sale rate if you have TSM, otherwise the items Auctionator saw listed most recently." },
    },
    onChange = function(v) self:SetOption("sort", v) end,
  })

  -- Chart card -------------------------------------------------------------
  local card = Kit.Card(frame, { radius = T.radius.xl })
  self.chart = card
  card.title = Kit.Text(card, { size = "md", weight = "semibold", text = "Best profit per craft by skill" })
  card.title:SetPoint("TOPLEFT", 16, -14)
  card.subtitle = Kit.Text(card, { size = "sm", color = C.textMuted })
  card.subtitle:SetPoint("LEFT", card.title, "RIGHT", 10, 0)
  card.plot = CreateFrame("Frame", nil, card)
  card.baseline = Kit.Divider(card.plot)
  card.bars, card.labels = {}, {}
  for i = 1, PP.Data.MAX_SKILL / PP.Profit.BUCKET do
    local bar = CreateFrame("Button", nil, card.plot)
    -- 4px rounded data-end, square at the baseline: a rounded rect plus a square bottom half.
    bar.fill = CreateFrame("Frame", nil, bar)
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.fill:SetPoint("BOTTOMRIGHT")
    bar.round = Kit.RoundRect(bar.fill, { radius = 4, color = C.accent, layer = "ARTWORK" })
    bar.square = bar.fill:CreateTexture(nil, "ARTWORK")
    bar.square:SetTexture(T.media.white)
    bar.square:SetPoint("BOTTOMLEFT")
    bar.square:SetPoint("BOTTOMRIGHT")
    bar.hover = Kit.RoundRect(bar, { radius = 4, color = T.hex("94a3b8", 0.10) })
    bar.hover:SetShown(false)
    bar:SetScript("OnEnter", function(b) b.hover:SetShown(true) self:BarTooltip(b) end)
    bar:SetScript("OnLeave", function(b) b.hover:SetShown(false) GameTooltip:Hide() end)
    card.bars[i] = bar
    card.labels[i] = Kit.Text(card.plot, { size = "xs", color = C.textFaint, justify = "CENTER" })
  end
  card.jump = Kit.Text(card, { size = "base", wrap = true })

  self.scroll = Kit.ScrollArea(frame)
  self.rows = {}
  self.empty = Kit.EmptyState(frame)
end

function Screen:SetOption(key, value)
  PP.charDB.profit = PP.charDB.profit or {}
  PP.charDB.profit[key] = value
  self:Render()
end

function Screen:Options()
  local o = PP.charDB.profit or {}
  local profID = o.prof
  if not PP.Data.ProfByID[profID or 0] then
    -- The route's profession if you have it, else your first profession, else the route's.
    profID = PP.Planner:CurrentRoute()
    if not PP.State:Skill(profID) then
      for _, prof in ipairs(PP.Data.Professions) do
        if PP.State:Skill(prof.id) then profID = prof.id break end
      end
    end
  end
  return profID, o.filter or "learnable", o.sort or "profit"
end

function Screen:BarTooltip(bar)
  local bucket = bar.bucket
  if not bucket then return end
  local tt = GameTooltip
  tt:SetOwner(bar, "ANCHOR_TOP")
  tt:SetText("Skill " .. (bucket.skill - PP.Profit.BUCKET + 1) .. "–" .. bucket.skill, 1, 1, 1)
  local e = bucket.best
  if e and e.profit > 0 then
    tt:AddDoubleLine("Best craft", e.recipe.name, 0.8, 0.8, 0.8, 1, 1, 1)
    tt:AddDoubleLine("Profit per craft", signedMoney(e.profit), 0.8, 0.8, 0.8, 1, 1, 1)
    tt:AddDoubleLine("Learn at", (e.learnEstimated and "~" or "") .. e.learn, 0.8, 0.8, 0.8, 1, 1, 1)
  else
    tt:AddLine("Nothing profitable at current prices.", 0.8, 0.8, 0.8)
  end
  tt:Show()
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
function Screen:Row(i)
  local row = self.rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, self.scroll.content)
  row:SetHeight(ROW_H)
  Kit.Surface(row, { color = C.surface, border = C.border, radius = T.radius.lg })
  row.icon = Kit.Icon(row, 30)
  row.icon:SetPoint("LEFT", 12, 0)
  row.name = Kit.Text(row, { size = "base", weight = "semibold" })
  row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 0)
  row.sub = Kit.Text(row, { size = "sm", color = C.textMuted })
  row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 12, 0)
  row.profit = Kit.Text(row, { size = "md", weight = "semibold", justify = "RIGHT" })
  row.profit:SetPoint("TOPRIGHT", -14, -9)
  row.margin = Kit.Text(row, { size = "sm", color = C.textMuted, justify = "RIGHT" })
  row.margin:SetPoint("TOPRIGHT", row.profit, "BOTTOMRIGHT", 0, -4)
  row.sub:SetPoint("RIGHT", row.margin, "LEFT", -16, 0)
  row.badges = {}
  row:SetScript("OnEnter", function(r)
    r.bg:SetColor(C.surfaceHover)
    local e = r.eval
    if not e then return end
    local tt = GameTooltip
    tt:SetOwner(r, "ANCHOR_RIGHT")
    tt:SetHyperlink("item:" .. e.recipe.product)
    tt:AddLine(" ")
    tt:AddDoubleLine("Sells for", PP.FormatMoney(e.revenue) .. " (" .. (e.channel or "?") .. ")", 0.8, 0.8, 0.8, 1, 1, 1)
    for _, r2 in ipairs(e.recipe.reagents) do
      local price, source = PP.Pricing:BuyPrice(r2[1], e.recipe.prof)
      tt:AddDoubleLine("  " .. r2[2] .. "× " .. PP.Data.ItemName(r2[1]), PP.FormatMoney((price or 0) * r2[2])
        .. " |cff64748b" .. (source or "") .. "|r", 0.8, 0.8, 0.8, 1, 1, 1)
    end
    tt:AddDoubleLine("Profit", signedMoney(e.profit), 0.8, 0.8, 0.8, 1, 1, 1)
    if e.recipe.cooldown then tt:AddLine("Has a cooldown: profit per cooldown, not per minute.", 0.98, 0.75, 0.14, true) end
    if (e.unlockCost or 0) > 0 then
      tt:AddLine("Pattern costs " .. PP.FormatMoney(e.unlockCost) .. " once.", 0.8, 0.8, 0.8)
    end
    tt:Show()
  end)
  row:SetScript("OnLeave", function(r) r.bg:SetColor(C.surface) GameTooltip:Hide() end)
  self.rows[i] = row
  return row
end

function Screen:FillRow(row, e)
  row.eval = e
  local recipe = e.recipe
  row.icon:SetTexture(PP.Data.ItemIcon(recipe.product))
  local name = PP.Data.ItemName(recipe.product, true)
  if recipe.qty > 1 then name = name .. "  |cff94a3b8×" .. recipe.qty .. "|r" end
  row.name:SetText(name)
  row.name:SetWidth(0)
  row.name:SetWidth(math.min(row.name:GetStringWidth() + 2, math.max(80, (row:GetWidth() or 0) - 330)))

  local badges = {}
  local access = ACCESS_BADGE[e.access]
  if access then
    badges[#badges + 1] = access
  else
    badges[#badges + 1] = { "LEARN " .. (e.learnEstimated and "~" or "") .. e.learn, "neutral" }
  end
  if recipe.cooldown then badges[#badges + 1] = { "COOLDOWN", "warning" } end
  for _, b in ipairs(row.badges) do b:Hide() end
  local anchor = row.name
  for i, spec in ipairs(badges) do
    local b = row.badges[i] or Kit.Badge(row, { height = 16 })
    row.badges[i] = b
    b:Set(spec[1], spec[2])
    b:ClearAllPoints()
    b:SetPoint("LEFT", anchor, "RIGHT", i == 1 and 8 or 4, 0)
    b:Show()
    anchor = b
  end

  row.sub:SetText("costs " .. PP.FormatMoney(e.cost) .. "  →  sells " .. PP.FormatMoney(e.revenue)
    .. "  ·  " .. liquidityText(e))
  row.profit:SetText(signedMoney(e.profit))
  Kit.SetTextColor(row.profit, e.profit >= 0 and C.success or C.danger)
  row.margin:SetText(e.margin and (math.floor(e.margin * 100 + 0.5) .. "% margin") or "free to make")
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow(args)
  if args and args.prof then
    PP.charDB.profit = PP.charDB.profit or {}
    PP.charDB.profit.prof = args.prof
    if args.filter then PP.charDB.profit.filter = args.filter end
  end
  self.scroll:ScrollToTop()
  self:Refresh()
end

function Screen:Refresh()
  local profID = self:Options()
  self.profSelect:SetValue(profID)
  if not PP.Pricing:HasAuctionSource() then
    self.evals = nil
    return self:ShowEmpty({ glyph = "⚠", title = "No price source",
      body = "Install Auctionator or TradeSkillMaster and scan the Auction House to see what sells." })
  end
  self.loadingProf = profID
  -- Keep showing the last result for this profession while it re-prices (no flicker on loot).
  if self.evalProf ~= profID then
    self.evals = nil
    self:ShowEmpty({ glyph = "…", title = "Pricing every recipe", body = "Comparing reagent costs to sale prices." })
  end
  PP:RunAsync("profit", function()
    PP.Pricing:BeginPass()
    return PP.Profit:ForProfession(profID)
  end, function(evals)
    if self.loadingProf ~= profID then return end
    self.evals, self.evalProf = evals, profID
    self:Render()
  end)
end

function Screen:ShowEmpty(state)
  self.scroll:Hide()
  self.chart:Hide()
  self.empty:Set(state)
  self.empty:Show()
  self:Layout(self.w, self.h, self.compact)
end

function Screen:Render()
  local profID, filter, sort = self:Options()
  self.filter:SetValue(filter)
  self.sort:SetValue(sort)
  if not self.evals or self.evalProf ~= profID then return end
  local skillInfo = PP.State:Skill(profID)
  local skill = skillInfo and skillInfo.rank or 0

  -- Chart
  local card = self.chart
  card.subtitle:SetText(skillInfo and ("your skill " .. skill) or "not learned on this character")
  local buckets = PP.Profit.BestBySkill(self.evals)
  local maxProfit = 0
  for _, b in ipairs(buckets) do
    if b.best and b.best.profit > maxProfit then maxProfit = b.best.profit end
  end
  self.buckets, self.maxProfit = buckets, maxProfit
  for i, bar in ipairs(card.bars) do
    local b = buckets[i]
    bar.bucket = b
    local current = skill > b.skill - PP.Profit.BUCKET and skill <= b.skill
    local color = current and C.accent or T.Opaque(T.hex("38bdf8", 0.45))
    bar.round:SetColor(color)
    bar.square:SetVertexColor(color[1], color[2], color[3], 1)
    card.labels[i]:SetText(tostring(b.skill))
    Kit.SetTextColor(card.labels[i], current and C.text or C.textFaint)
  end

  -- Next jump above your skill (or the first one if you haven't started)
  local jumps = PP.Profit.Jumps(self.evals)
  local nextJump
  for _, j in ipairs(jumps) do
    if j.skill > skill then nextJump = j break end
  end
  local bestNow
  for _, e in ipairs(PP.Profit.Filter(self.evals, "learnable", skill)) do
    if not bestNow or e.profit > bestNow.profit then bestNow = e end
  end
  local parts = {}
  if bestNow and bestNow.profit > 0 and skillInfo then
    parts[#parts + 1] = "Best at your skill: " .. bestNow.recipe.name .. "  " .. signedMoney(bestNow.profit) .. " each."
  end
  if nextJump then
    parts[#parts + 1] = "Next jump at |cff38bdf8" .. nextJump.skill .. "|r: " .. nextJump.eval.recipe.name .. "  "
      .. signedMoney(nextJump.eval.profit) .. " each."
  elseif maxProfit <= 0 then
    parts[#parts + 1] = "Nothing in " .. PP.Data.ProfByID[profID].name .. " sells for more than its reagents right now."
  end
  card.jump:SetText(table.concat(parts, "   "))
  card:Show()

  -- List
  local list = PP.Profit.Sort(PP.Profit.Filter(self.evals, filter, skill), sort)
  local shown = 0
  for _, row in ipairs(self.rows) do row:Hide() end
  for _, e in ipairs(list) do
    if shown >= MAX_ROWS then break end
    shown = shown + 1
    local row = self:Row(shown)
    if self.w then row:SetWidth(self.w - 8) end
    self:FillRow(row, e)
    row:Show()
  end
  self.shown = shown
  if shown == 0 then
    local body = filter == "now"
      and "You don't know any priced recipes yet. Open your profession window once, or try \"Learnable\"."
      or "No recipe here has prices for both its reagents and its product."
    self.empty:Set({ glyph = "○", title = "Nothing to show", body = body })
    self.empty:Show()
    self.scroll:Hide()
  else
    self.empty:Hide()
    self.scroll:Show()
  end
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local frame = self.frame
  local y = 0

  self.profSelect:ClearAllPoints()
  self.profSelect:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  self.filter:ClearAllPoints()
  self.sort:ClearAllPoints()
  local rowW = self.profSelect:GetWidth() + 10 + self.filter:GetWidth() + 10 + self.sort:GetWidth()
  if rowW <= w then
    self.filter:SetPoint("LEFT", self.profSelect, "RIGHT", 10, 0)
    self.sort:SetPoint("LEFT", self.filter, "RIGHT", 10, 0)
    y = y - 30 - 14
  else
    self.filter:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y - 38)
    self.sort:SetPoint("LEFT", self.filter, "RIGHT", 10, 0)
    y = y - 68 - 14
  end

  local card = self.chart
  if card:IsShown() then
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
    card:SetWidth(w)
    local plotW = w - 32
    card.plot:ClearAllPoints()
    card.plot:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -42)
    card.plot:SetSize(plotW, CHART_H)
    local n = #card.bars
    local gap = 2
    local barW = (plotW - gap * (n - 1)) / n
    local plotH = CHART_H - 18 -- room for labels
    card.baseline:ClearAllPoints()
    card.baseline:SetPoint("TOPLEFT", card.plot, "TOPLEFT", 0, -plotH)
    card.baseline:SetPoint("TOPRIGHT", card.plot, "TOPRIGHT", 0, -plotH)
    for i, bar in ipairs(card.bars) do
      local x = (i - 1) * (barW + gap)
      bar:ClearAllPoints()
      bar:SetPoint("BOTTOMLEFT", card.plot, "TOPLEFT", x, -plotH)
      bar:SetSize(barW, plotH)
      local b = bar.bucket
      local value = b and b.best and math.max(0, b.best.profit) or 0
      local fillH = (self.maxProfit or 0) > 0 and math.floor(plotH * value / self.maxProfit) or 0
      bar.fill:SetHeight(math.max(fillH, 1))
      bar.fill:SetShown(fillH > 0)
      bar.square:SetHeight(math.min(4, math.max(fillH, 1)))
      local label = card.labels[i]
      label:ClearAllPoints()
      label:SetPoint("TOP", bar, "BOTTOM", 0, -4)
      label:SetShown(not compact or i % 2 == 0)
    end
    card.jump:ClearAllPoints()
    card.jump:SetPoint("TOPLEFT", card.plot, "BOTTOMLEFT", 0, -10)
    card.jump:SetWidth(plotW)
    local cardH = 42 + CHART_H + 10 + math.max(14, card.jump:GetStringHeight()) + 14
    card:SetHeight(cardH)
    y = y - cardH - 12
  end

  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  self.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 0)
  self.empty:ClearAllPoints()
  self.empty:SetPoint("TOP", frame, "TOPLEFT", w / 2, y - 20)

  local cy = 0
  for i = 1, self.shown or 0 do
    local row = self.rows[i]
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, cy)
    row:SetWidth(w - 8)
    cy = cy - ROW_H - 6
  end
  self.scroll:SetContentHeight(-cy)
end

PP.Window:Register(Screen)
