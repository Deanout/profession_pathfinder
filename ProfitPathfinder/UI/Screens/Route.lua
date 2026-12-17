local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "How do I get there for the least gold?"
-- Pick a profession and a target; get the cheapest step-by-step route from your current skill.
local Screen = {
  id = "route",
  label = "Route",
  glyph = "→",
  question = "What's the cheapest way to level this?",
}

local CRAFT_ROW_H = 60
local TRAIN_ROW_H = 44
local ROW_GAP = 6
local ENCHANT_ICON = 136244

local function settings() return PP.db.settings end

local function changeSetting(key, value)
  settings()[key] = value
  PP:Fire("SETTINGS_CHANGED")
end

local function pct(p)
  return math.floor(p * 100 + 0.5) .. "%"
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  local profItems = {}
  for _, prof in ipairs(PP.Data.Professions) do
    profItems[#profItems + 1] = {
      value = prof.id, label = prof.name, icon = prof.icon,
      hint = prof.legacy and "Legacy" or "Secondary",
    }
  end

  -- Toolbar: what and where to ------------------------------------------
  self.profSelect = Kit.Select(frame, { items = profItems, width = 190, onChange = function(id)
    PP.charDB.route.prof = id
    PP.charDB.route.target = nil
    self:Refresh()
  end })
  self.targets = Kit.Segmented(frame, {
    items = {
      { value = 75, label = "75" }, { value = 150, label = "150" },
      { value = 225, label = "225" }, { value = 300, label = "300" },
    },
    onChange = function(target)
      PP.charDB.route.target = target
      self:Refresh()
    end,
  })
  self.fromLabel = Kit.Text(frame, { size = "sm", color = C.textMuted })

  -- Options --------------------------------------------------------------
  self.toggles = {
    Kit.Toggle(frame, { label = "Only recipes I know", value = settings().onlyKnown,
      tooltip = "Route only through recipes this character has learned. Open your profession window once so the addon can see them.",
      onChange = function(v) changeSetting("onlyKnown", v) end }),
    Kit.Toggle(frame, { label = "Vendor & Favor patterns", value = settings().vendorRecipes,
      tooltip = "Allow patterns sold by vendors, for gold or Merchant's Favor. Most of Forever's high-level recipes are taught this way.",
      onChange = function(v) changeSetting("vendorRecipes", v) end }),
    Kit.Toggle(frame, { label = "AH patterns", value = settings().includeBuyableRecipes,
      tooltip = "Allow drop patterns you'd buy on the Auction House. Their current price is added to the route.",
      onChange = function(v) changeSetting("includeBuyableRecipes", v) end }),
    Kit.Toggle(frame, { label = "Count bags & gathering", value = settings().useSupply,
      tooltip = "Subtract what's in your bags and bank, and what you'll likely gather while questing (see Shopping), from the cost.",
      onChange = function(v) changeSetting("useSupply", v) end }),
    Kit.Toggle(frame, { label = "Sell what I craft", value = settings().countResale,
      tooltip = "Choose recipes by cost after selling the results: a few on the AH (see \"Sell up to\"), the rest to a vendor. Off: pure reagent cost.",
      onChange = function(v) changeSetting("countResale", v) end }),
  }
  self.overtimeLabel = Kit.Text(frame, { size = "sm", color = C.textMuted, text = "Working Overtime" })
  local ranks = {}
  for r = 0, 5 do ranks[#ranks + 1] = { value = r, label = tostring(r), tooltip = "+" .. (r * 4) .. "% skill-up chance" } end
  self.overtime = Kit.Segmented(frame, { items = ranks, value = settings().workingOvertime,
    onChange = function(v) changeSetting("workingOvertime", v) end })
  Kit.Tooltip(self.overtime, function(tt)
    tt:SetText("Working Overtime (Legacy talent)", 1, 1, 1)
    tt:AddLine("Your rank in the Professions tree. Each rank adds 4% skill-up chance.", 0.8, 0.8, 0.8, true)
  end)
  self.sellLabel = Kit.Text(frame, { size = "sm", color = C.textMuted, text = "Sell up to" })
  self.sellLimit = Kit.Segmented(frame, {
    items = {
      { value = 1, label = "1" }, { value = 2, label = "2" }, { value = 5, label = "5" },
      { value = 0, label = "All", tooltip = "Assume the AH buys every craft at today's price. Rarely true for more than a few." },
    },
    value = settings().sellLimit,
    onChange = function(v) changeSetting("sellLimit", v) end,
  })
  Kit.Tooltip(self.sellLabel, function(tt)
    tt:SetText("How many of each item the AH will buy", 1, 1, 1)
    tt:AddLine("The first crafts of each recipe sell at the AH price (after the 5% cut); the rest go to a vendor."
      .. " With \"Sell what I craft\" on, the route makes a small batch of a valuable item to sell, then"
      .. " levels on the cheapest recipe.", 0.8, 0.8, 0.8, true)
  end)
  self.resetExcluded = Kit.Button(frame, { variant = "ghost", size = "sm", height = 22, onClick = function()
    wipe(settings().excluded)
    PP:Fire("SETTINGS_CHANGED")
  end })

  -- Summary --------------------------------------------------------------
  self.stats = {
    spend = Kit.Stat(frame, { label = "Reagent cost" }),
    crafts = Kit.Stat(frame, { label = "Crafts" }),
    points = Kit.Stat(frame, { label = "Legacy points" }),
    resale = Kit.Stat(frame, { label = "If you sell" }),
  }
  Kit.Tooltip(self.stats.resale, function(tt) return self:ResaleTooltip(tt) end)

  -- Notice banner (warnings that change how much to trust the route) -----
  local banner = Kit.Card(frame, { color = C.warningSoft, border = T.hex("fbbf24", 0.35), radius = T.radius.lg })
  self.banner = banner
  banner.glyph = Kit.Text(banner, { size = "md", color = C.warning, text = "⚠" })
  banner.glyph:SetPoint("TOPLEFT", 14, -12)
  banner.text = Kit.Text(banner, { size = "sm", color = C.text, wrap = true, justifyV = "TOP" })
  banner.text:SetPoint("TOPLEFT", banner.glyph, "TOPRIGHT", 10, -1)
  banner.text:SetPoint("RIGHT", -14, 0)

  -- Steps ----------------------------------------------------------------
  self.scroll = Kit.ScrollArea(frame)
  self.rows = {}
  self.empty = Kit.EmptyState(frame)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function reagentLine(recipe)
  local parts = {}
  for _, r in ipairs(recipe.reagents) do
    parts[#parts + 1] = r[2] .. "× " .. PP.Data.ItemName(r[1])
  end
  return table.concat(parts, "  ·  ")
end

function Screen:CreateRow(parent)
  local row = CreateFrame("Button", nil, parent)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  Kit.Surface(row, { color = C.surface, border = C.border, radius = T.radius.lg })
  row.accent = row:CreateTexture(nil, "ARTWORK")
  row.accent:SetTexture(T.media.white)
  row.accent:SetVertexColor(unpack(C.accent))
  row.accent:SetWidth(3)
  row.accent:SetPoint("TOPLEFT", 0, -10)
  row.accent:SetPoint("BOTTOMLEFT", 0, 10)

  row.range = Kit.Text(row, { size = "md", weight = "semibold" })
  row.range:SetPoint("TOPLEFT", 16, -14)
  row.range:SetWidth(78)
  row.dotStart = row:CreateTexture(nil, "ARTWORK")
  row.dotEnd = row:CreateTexture(nil, "ARTWORK")
  for _, d in ipairs({ row.dotStart, row.dotEnd }) do
    d:SetTexture(T.media.circle)
    d:SetSize(8, 8)
  end
  row.dotStart:SetPoint("TOPLEFT", row.range, "BOTTOMLEFT", 1, -8)
  row.dotArrow = Kit.Text(row, { size = "xs", color = C.textFaint, text = "→" })
  row.dotArrow:SetPoint("LEFT", row.dotStart, "RIGHT", 4, 0)
  row.dotEnd:SetPoint("LEFT", row.dotArrow, "RIGHT", 4, 0)

  row.icon = Kit.Icon(row, 34)
  row.icon:SetPoint("LEFT", 100, 0)
  row.name = Kit.Text(row, { size = "md", weight = "semibold" })
  row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 0)
  row.badges = {}
  row.detail = Kit.Text(row, { size = "sm", color = C.textMuted })
  row.detail:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 12, 1)

  row.crafts = Kit.Text(row, { size = "lg", weight = "semibold", justify = "RIGHT" })
  row.crafts:SetPoint("TOPRIGHT", -16, -12)
  row.cost = Kit.Text(row, { size = "sm", color = C.textMuted, justify = "RIGHT" })
  row.cost:SetPoint("TOPRIGHT", row.crafts, "BOTTOMRIGHT", 0, -5)

  row.progress = Kit.Progress(row, { height = 3 })
  row.progress:SetPoint("BOTTOMLEFT", 16, 8)
  row.progress:SetPoint("BOTTOMRIGHT", -16, 8)

  row.name:SetPoint("RIGHT", row.crafts, "LEFT", -90, 0)
  row.detail:SetPoint("RIGHT", row.cost, "LEFT", -16, 0)

  row:SetScript("OnEnter", function(r)
    r.bg:SetColor(r.current and T.hex("38bdf8", 0.12) or C.surfaceHover)
    self:ShowRowTooltip(r)
  end)
  row:SetScript("OnLeave", function(r)
    r.bg:SetColor(r.current and T.hex("38bdf8", 0.08) or C.surface)
    GameTooltip:Hide()
  end)
  row:SetScript("OnClick", function(r, button)
    local seg = r.segment
    if not seg or seg.kind ~= "craft" then return end
    if button == "RightButton" then
      settings().excluded[seg.cand.recipe.id] = true
      PP:Fire("SETTINGS_CHANGED")
    elseif IsModifiedClick and IsModifiedClick("CHATLINK") and seg.cand.recipe.product then
      local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
      local _, link = getInfo(seg.cand.recipe.product)
      if link then ChatEdit_InsertLink(link) end
    end
  end)
  return row
end

function Screen:SetBadges(row, list)
  for _, b in ipairs(row.badges) do b:Hide() end
  local anchor = row.name
  for i, spec in ipairs(list) do
    local b = row.badges[i]
    if not b then
      b = Kit.Badge(row, { height = 16 })
      row.badges[i] = b
    end
    b:Set(spec[1], spec[2])
    b:ClearAllPoints()
    b:SetPoint("LEFT", anchor, i == 1 and "RIGHT" or "RIGHT", i == 1 and 8 or 4, 0)
    b:Show()
    anchor = b
  end
end

function Screen:FillCraftRow(row, seg, skill)
  local cand, recipe = seg.cand, seg.cand.recipe
  row:SetHeight(CRAFT_ROW_H)
  row.range:SetText(seg.from .. " → " .. seg.to)
  local c1 = PP.SkillUp.COLORS[PP.SkillUp.Color(recipe, seg.from, cand.learn) or "gray"]
  local c2 = PP.SkillUp.COLORS[PP.SkillUp.Color(recipe, seg.to - 1, cand.learn) or "gray"]
  row.dotStart:SetVertexColor(c1[1], c1[2], c1[3])
  row.dotEnd:SetVertexColor(c2[1], c2[2], c2[3])
  for _, r in ipairs({ row.dotStart, row.dotEnd, row.dotArrow }) do r:Show() end

  row.icon:SetTexture(recipe.product and PP.Data.ItemIcon(recipe.product) or ENCHANT_ICON)
  local name = recipe.product and PP.Data.ItemName(recipe.product, true) or recipe.name
  if recipe.qty > 1 then name = name .. "  |cff94a3b8×" .. recipe.qty .. "|r" end
  row.name:SetText(name)
  row.name:SetWidth(0)
  row.name:SetWidth(math.min(row.name:GetStringWidth() + 2, math.max(80, row:GetWidth() - 360)))

  local badges = {}
  local unlockLabel = { vendor = "VENDOR PATTERN", favor = "FAVOR PATTERN", ah = "AH PATTERN" }
  if cand.known then
    badges[#badges + 1] = { "KNOWN", "success" }
  elseif cand.unlockKind and unlockLabel[cand.unlockKind] then
    badges[#badges + 1] = { unlockLabel[cand.unlockKind], "accent" }
  elseif cand.learnEstimated then
    badges[#badges + 1] = { "LEARN ~" .. cand.learn, "neutral" }
  else
    badges[#badges + 1] = { "LEARN " .. cand.learn, "neutral" }
  end
  if (seg.unlockCost or 0) > 0 then
    badges[#badges + 1] = { "+" .. PP.FormatMoney(seg.unlockCost, { noCopper = true, plain = true }), "warning" }
  end
  if seg.batch then badges[#badges + 1] = { "SELL ON AH", "success" } end
  self:SetBadges(row, badges)

  row.detail:SetText(reagentLine(recipe))
  row.crafts:SetText("×" .. seg.craftCount)
  row.cost:SetText(PP.FormatMoney(seg.spend))

  local current = skill >= seg.from and skill < seg.to
  row.current = current
  row.accent:SetShown(current)
  row.bg:SetColor(current and T.hex("38bdf8", 0.08) or C.surface)
  row.progress:SetShown(current)
  if current then row.progress:SetProgress((skill - seg.from) / math.max(1, seg.to - seg.from)) end
  row.icon:Show()
  row.crafts:Show()
  row.cost:Show()
end

function Screen:FillTrainRow(row, seg)
  row:SetHeight(TRAIN_ROW_H)
  row.current = false
  row.accent:Hide()
  row.progress:Hide()
  row.bg:SetColor(T.hex("38bdf8", 0.05))
  for _, r in ipairs({ row.dotStart, row.dotEnd, row.dotArrow, row.icon, row.crafts, row.cost }) do r:Hide() end
  self:SetBadges(row, {})
  row.range:SetText("|cff38bdf8↑|r  " .. seg.at)
  row.name:SetWidth(0)
  row.name:SetText("Train " .. seg.rank.name)
  row.detail:SetText("Visit a trainer at skill " .. seg.rank.learnAt .. "+ (character level " .. seg.rank.level
    .. ") to raise your cap to " .. seg.rank.cap .. ". Classic requirements; Forever may differ.")
end

function Screen:ShowRowTooltip(row)
  local seg = row.segment
  if not seg or seg.kind ~= "craft" then return end
  local cand, recipe = seg.cand, seg.cand.recipe
  local tt = GameTooltip
  tt:SetOwner(row, "ANCHOR_RIGHT")
  tt:SetText(recipe.name, 1, 1, 1)
  tt:AddDoubleLine("Skill-up chance", pct(seg.chanceStart) .. " → " .. pct(seg.chanceEnd), 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddDoubleLine("Expected crafts", string.format("%.1f", seg.crafts), 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddDoubleLine("Colors", "orange <" .. recipe.yellow .. "  yellow <" .. recipe.green .. "  green <" .. recipe.gray,
    0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
  tt:AddLine(" ")
  tt:AddDoubleLine("Per craft", PP.FormatMoney(cand.cost), 0.8, 0.8, 0.8, 1, 1, 1)
  for _, r in ipairs(recipe.reagents) do
    local price, source = PP.Pricing:BuyPrice(r[1], recipe.prof)
    tt:AddDoubleLine("  " .. r[2] .. "× " .. PP.Data.ItemName(r[1], true),
      PP.FormatMoney(price) .. " |cff64748b" .. (source or "") .. "|r", 1, 1, 1, 1, 1, 1)
  end
  if recipe.product and cand.resale > 0 then
    tt:AddDoubleLine("Sells for", PP.FormatMoney(cand.resale) .. (cand.resale > cand.vendorResale
      and (" AH, " .. PP.FormatMoney(cand.vendorResale) .. " vendor") or " vendor"), 0.8, 0.8, 0.8, 1, 1, 1)
    local vendored = seg.craftCount - (seg.sold or 0)
    if seg.batch then
      tt:AddLine("Make " .. seg.craftCount .. " and sell them on the AH: they're worth more there than the"
        .. " skill-ups cost.", 0.2, 0.83, 0.6, true)
    elseif (seg.sold or 0) > 0 then
      tt:AddLine("Sell " .. seg.sold .. " on the AH" .. (vendored > 0 and (", vendor the other " .. vendored) or "")
        .. ".", 0.8, 0.8, 0.8, true)
    elseif vendored > 0 and cand.resale > cand.vendorResale then
      tt:AddLine("Vendor these: the route already sells " .. self.plan.sellLimit .. " of this item on the AH.",
        0.8, 0.8, 0.8, true)
    end
  end
  tt:AddLine(" ")
  if cand.known then
    tt:AddLine("You know this recipe.", 0.2, 0.83, 0.6)
  elseif cand.unlockKind == "vendor" then
    tt:AddLine("Taught by " .. PP.Data.ItemName(recipe.recipeItem, true) .. ", sold by vendors for "
      .. PP.FormatMoney(cand.unlockCost) .. ".", 0.8, 0.8, 0.8, true)
  elseif cand.unlockKind == "favor" then
    tt:AddLine("Taught by " .. PP.Data.ItemName(recipe.recipeItem, true) .. ", sold for Merchant's Favor at the "
      .. "Waylaid Crate hubs (Marcy Baker, Redridge / Dokimi, The Barrens).", 0.8, 0.8, 0.8, true)
  elseif cand.unlockKind == "ah" then
    tt:AddLine("Taught by " .. PP.Data.ItemName(recipe.recipeItem, true) .. ", bought on the AH for "
      .. PP.FormatMoney(cand.unlockCost) .. ".", 0.8, 0.8, 0.8, true)
  elseif cand.learnEstimated then
    tt:AddLine("Learn level ~" .. cand.learn .. " is estimated. Open your trainer to confirm it.", 0.98, 0.75, 0.14, true)
  else
    tt:AddLine("Learn from a trainer at skill " .. cand.learn .. ".", 0.8, 0.8, 0.8)
  end
  tt:AddLine("Right-click to leave this recipe out.", 0.6, 0.6, 0.6)
  tt:Show()
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:Selection()
  return PP.Planner:CurrentRoute()
end

function Screen:OnShow(args)
  if args and args.prof then
    PP.charDB.route.prof = args.prof
    PP.charDB.route.target = args.target
  end
  self.scroll:ScrollToTop()
  self:Refresh()
end

function Screen:Refresh()
  for i, key in ipairs({ "onlyKnown", "vendorRecipes", "includeBuyableRecipes", "useSupply", "countResale" }) do
    self.toggles[i]:SetValue(settings()[key])
  end
  self.sellLimit:SetValue(settings().sellLimit or 0)
  local profID, from, target = self:Selection()
  self.profSelect:SetValue(profID)
  self.targets:SetValue(target)
  local skill = PP.State:Skill(profID)
  self.fromLabel:SetText(skill and ("from your skill " .. from) or "from 1 (not learned)")
  local excludedCount = 0
  for _ in pairs(settings().excluded) do excludedCount = excludedCount + 1 end
  self.resetExcluded:SetText(excludedCount .. " left out  ·  reset")
  self.resetExcluded:SetShown(excludedCount > 0)

  if not PP.Pricing:HasAuctionSource() then
    self.plan = nil
    self:ShowEmpty({ glyph = "⚠", title = "No price source",
      body = "Install Auctionator or TradeSkillMaster, scan the Auction House, and your route appears here." })
    return
  end
  if from >= target then
    self.plan = nil
    self:ShowEmpty({ glyph = "✓", title = "You're already at " .. target,
      body = "Pick a higher target to keep going." })
    return
  end

  local cached = PP.Planner:Cached(profID, from, target)
  if cached then
    self.plan = cached
    self:Render()
    return
  end
  self.plan = nil
  self:ShowEmpty({ glyph = "…", title = "Finding the cheapest route", body = "Pricing every recipe against your latest scan." })
  PP.Planner:Request("route", { { prof = profID, from = from, target = target } }, function(plans)
    self.plan = plans[1]
    self:Render()
  end)
end

function Screen:ShowEmpty(state)
  self.scroll:Hide()
  self.banner:Hide()
  for _, s in pairs(self.stats) do s:Set("—") end
  self.empty:Set(state)
  self.empty:Show()
  self:Layout(self.w, self.h, self.compact)
end

function Screen:Render()
  local plan = self.plan
  if not plan then return end
  self.empty:Hide()

  if plan.gapAt then
    local names = {}
    for i = 1, math.min(4, #plan.missing) do names[i] = PP.Data.ItemName(plan.missing[i]) end
    self:ShowEmpty({
      glyph = "⚠",
      title = "Can't price skill " .. plan.gapAt .. "–" .. plan.gapEnd,
      body = "No recipe you can use there has prices for all its reagents."
        .. (#names > 0 and ("\nMissing prices: " .. table.concat(names, ", ") .. ".") or "")
        .. "\nSearch for them at the Auction House, or loosen the options above.",
    })
    return
  end

  self.scroll:Show()
  if plan.supply then
    self.stats.spend:SetLabel("Out of pocket")
    self.stats.spend:Set(PP.FormatMoney(plan.spend, { noCopper = true }),
      plan.covered > 0 and ("of " .. PP.FormatMoney(plan.market, { noCopper = true })) or nil)
  else
    self.stats.spend:SetLabel("Reagent cost")
    self.stats.spend:Set(PP.FormatMoney(plan.spend, { noCopper = true }),
      plan.unlockCost > 0 and ("incl. " .. PP.FormatMoney(plan.unlockCost, { noCopper = true }) .. " patterns") or nil)
  end
  self.stats.crafts:Set(tostring(plan.crafts), plan.from .. " → " .. plan.target)
  local isLegacy = plan.prof.legacy
  self.stats.points:Set(isLegacy and ("+" .. plan.points) or "—",
    isLegacy and (plan.points == 0 and "already claimed" or "unclaimed") or "secondary skill",
    plan.points > 0 and C.success or C.textMuted)
  -- What leveling does to your gold if you sell what you craft: spend, sell, the difference.
  local money = function(c) return PP.FormatMoney(c, { noCopper = true }) end
  if plan.resale <= 0 then
    self.stats.resale:SetLabel("If you sell")
    self.stats.resale:Set("—", "nothing to sell", C.textMuted)
  elseif plan.profit >= 0 then
    self.stats.resale:SetLabel("Profit if you sell")
    self.stats.resale:Set("+" .. money(plan.profit), "spend " .. money(plan.spend) .. " → sell for " .. money(plan.resale), C.success)
  else
    self.stats.resale:SetLabel("Net cost if you sell")
    self.stats.resale:Set(money(-plan.profit), "spend " .. money(plan.spend) .. " → sell for " .. money(plan.resale))
  end

  -- Warnings worth reading before spending gold.
  local notes = {}
  local fresh = PP.Pricing:Freshness()
  if fresh.tone ~= "success" then notes[#notes + 1] = fresh.label .. ". " .. (fresh.detail or "") end
  local estimated = 0
  for _, seg in ipairs(plan.segments) do
    if seg.kind == "craft" and seg.cand.learnEstimated then estimated = estimated + 1 end
  end
  if estimated > 0 then
    notes[#notes + 1] = estimated .. (estimated == 1 and " step uses a recipe whose" or " steps use recipes whose")
      .. " learn level is estimated (~). Visiting your trainer once makes them exact."
  end
  if (plan.favorRecipes or 0) > 0 then
    notes[#notes + 1] = plan.favorRecipes .. (plan.favorRecipes == 1 and " pattern costs" or " patterns cost")
      .. " Merchant's Favor, which isn't counted in the gold total."
  end
  if #plan.missing > 0 then
    notes[#notes + 1] = #plan.missing .. " reagents have no price, so recipes that need them were skipped."
  end
  self.banner.text:SetText(table.concat(notes, "\n"))
  self.banner:SetShown(#notes > 0)

  local skill = (PP.State:Skill(plan.prof.id) or { rank = 1 }).rank
  local content = self.scroll.content
  for _, row in ipairs(self.rows) do row:Hide() end
  for i, seg in ipairs(plan.segments) do
    local row = self.rows[i] or self:CreateRow(content)
    self.rows[i] = row
    row.segment = seg
    if self.w then row:SetWidth(self.w - 8) end -- before filling: name truncation uses it
    if seg.kind == "craft" then
      self:FillCraftRow(row, seg, skill)
    else
      self:FillTrainRow(row, seg)
    end
    row:Show()
  end
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:ResaleTooltip(tt)
  local plan = self.plan
  if not plan or plan.gapAt then return false end
  tt:SetText("What leveling does to your gold", 1, 1, 1)
  tt:AddDoubleLine(plan.supply and "You spend (out of pocket)" or "You spend",
    "-" .. PP.FormatMoney(plan.spend), 0.8, 0.8, 0.8, 0.98, 0.44, 0.52)
  tt:AddDoubleLine("You sell what you craft", "+" .. PP.FormatMoney(plan.resale), 0.8, 0.8, 0.8, 0.2, 0.83, 0.6)
  local r, g, b = 0.2, 0.83, 0.6
  if plan.profit < 0 then r, g, b = 0.98, 0.44, 0.52 end
  tt:AddDoubleLine(plan.profit >= 0 and "You end up with" or "Leveling costs you",
    (plan.profit >= 0 and "+" or "") .. PP.FormatMoney(math.abs(plan.profit)), 1, 1, 1, r, g, b)
  tt:AddLine(" ")
  if plan.sellLimit < math.huge then
    tt:AddLine("Assumes the AH buys up to " .. plan.sellLimit .. " of each item at today's price (after the 5% cut);"
      .. " the rest are sold to a vendor.", 0.6, 0.6, 0.6, true)
  else
    tt:AddLine("Assumes the AH buys every craft at today's price (after the 5% cut). Selling many takes time"
      .. " and lowers the price.", 0.6, 0.6, 0.6, true)
  end
  if plan.supply and plan.covered > 0 then
    tt:AddLine("Materials from your bags and gathering (" .. PP.FormatMoney(plan.covered, { noCopper = true })
      .. " at market) aren't counted as spent.", 0.6, 0.6, 0.6, true)
  end
end

function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local frame = self.frame
  local y = 0

  -- Toolbar row 1: profession, target, from-skill
  self.profSelect:ClearAllPoints()
  self.profSelect:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  self.targets:ClearAllPoints()
  self.targets:SetPoint("LEFT", self.profSelect, "RIGHT", 10, 0)
  self.fromLabel:ClearAllPoints()
  self.fromLabel:SetPoint("LEFT", self.targets, "RIGHT", 12, 0)
  self.fromLabel:SetShown(w > 520)
  y = y - 30 - 12

  -- Toolbar row 2: options (wrap to as many lines as needed)
  local x, lineH = 0, 20
  local controls = self.toggles
  for _, ctl in ipairs(controls) do
    if x > 0 and x + ctl:GetWidth() > w then
      x, y = 0, y - lineH - 8
    end
    ctl:ClearAllPoints()
    ctl:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
    x = x + ctl:GetWidth() + 20
  end
  local overtimeW = self.overtimeLabel:GetStringWidth() + 8 + self.overtime:GetWidth()
  if x > 0 and x + overtimeW > w then x, y = 0, y - lineH - 8 end
  self.overtimeLabel:ClearAllPoints()
  self.overtimeLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y - 4)
  self.overtime:ClearAllPoints()
  self.overtime:SetPoint("LEFT", self.overtimeLabel, "RIGHT", 8, 0)
  self.overtime:SetHeight(26)
  x = x + overtimeW + 20
  local sellW = self.sellLabel:GetStringWidth() + 8 + self.sellLimit:GetWidth()
  if x > 0 and x + sellW > w then x, y = 0, y - lineH - 8 end
  self.sellLabel:ClearAllPoints()
  self.sellLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y - 4)
  self.sellLimit:ClearAllPoints()
  self.sellLimit:SetPoint("LEFT", self.sellLabel, "RIGHT", 8, 0)
  self.sellLimit:SetHeight(26)
  x = x + sellW + 20
  if self.resetExcluded:IsShown() then
    if x + self.resetExcluded:GetWidth() > w then x, y = 0, y - lineH - 8 end
    self.resetExcluded:ClearAllPoints()
    self.resetExcluded:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y + 1)
  end
  y = y - 26 - 14

  -- Stats: 4 across, or 2x2 when compact
  local cols = compact and 2 or 4
  local gap = 10
  local statW = (w - gap * (cols - 1)) / cols
  local order = { self.stats.spend, self.stats.crafts, self.stats.points, self.stats.resale }
  for i, stat in ipairs(order) do
    local col, line = (i - 1) % cols, math.floor((i - 1) / cols)
    stat:ClearAllPoints()
    stat:SetPoint("TOPLEFT", frame, "TOPLEFT", col * (statW + gap), y - line * (stat:GetHeight() + gap))
    stat:SetWidth(statW)
  end
  y = y - (60 + gap) * math.ceil(4 / cols) - 4

  if self.banner:IsShown() then
    self.banner:ClearAllPoints()
    self.banner:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
    self.banner:SetWidth(w)
    self.banner.text:SetWidth(w - 52)
    local bh = math.max(40, self.banner.text:GetStringHeight() + 24)
    self.banner:SetHeight(bh)
    y = y - bh - 12
  end

  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  self.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 0)
  self.empty:ClearAllPoints()
  self.empty:SetPoint("TOP", frame, "TOPLEFT", w / 2, y - 30)

  local cy = 0
  local rowW = w - 8
  for _, row in ipairs(self.rows) do
    if row:IsShown() then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, cy)
      row:SetWidth(rowW)
      cy = cy - row:GetHeight() - ROW_GAP
    end
  end
  self.scroll:SetContentHeight(-cy)
end

PP.Window:Register(Screen)
