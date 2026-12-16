local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "What do I need to buy, and where?"
-- The current route's reagents, minus what's in your bags and what you'll likely gather while
-- questing, grouped by where to get the rest. Exports the AH part to an Auctionator list.
local Screen = {
  id = "shopping",
  label = "Shopping",
  glyph = "$",
  question = "What do I need to buy, and where?",
}

local CALLER_ID = "ProfitPathfinder"
local LIST_NAME = "Profit Pathfinder"
local ROW_H = 48
local SECTION_H = 34
local HOURS = { 1, 2, 4, 8 }

local SECTIONS = {
  { key = "ah", title = "Buy at the Auction House" },
  { key = "vendor", title = "Buy from a vendor" },
  { key = "craft", title = "Craft these yourself (cheaper than buying)" },
  { key = "covered", title = "Covered by your bags and gathering" },
  { key = "unpriced", title = "No price yet" },
}

local function settings() return PP.db.settings end

local function zoneLabel(mapID)
  local zone = mapID and PP.Data.Zones[mapID]
  if zone then return zone.name, zone end
  local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
  return info and info.name or "Unknown zone", nil
end

---------------------------------------------------------------------------
-- Shopping list from a plan
---------------------------------------------------------------------------
-- Returns { lines = { {itemID, need, have, gather, buy, price, source, section} ... }, totals }
function Screen.BuildList(plan)
  local supply = plan.supply
  local profID = plan.prof.id
  local needs, lines, order = {}, {}, {}
  for itemID, n in pairs(plan.needs) do needs[itemID] = n end

  -- Expand intermediates that are cheaper to craft into their reagents (bolts -> cloth).
  local queue = {}
  for itemID in pairs(needs) do queue[#queue + 1] = itemID end
  local i = 1
  while i <= #queue do
    local itemID = queue[i]
    i = i + 1
    local need = needs[itemID]
    local have = supply and supply:Have(itemID) or 0
    local gather = supply and supply:Gather(itemID) or 0
    local buy = math.max(0, need - have - gather)
    local price, source = PP.Pricing:BuyPrice(itemID, profID)
    local section
    if buy == 0 then
      section = "covered"
    elseif not price then
      section = "unpriced"
    elseif source == "Vendor" then
      section = "vendor"
    elseif source == "Crafted" then
      section = "craft"
      -- Find the recipe it's crafted from and add its reagents.
      for _, spellID in ipairs(PP.Data.ProducedBy[itemID] or {}) do
        local recipe = PP.Data.Recipes[spellID]
        if recipe.prof == profID then
          local crafts = math.ceil(buy / recipe.qty)
          for _, r in ipairs(recipe.reagents) do
            if not needs[r[1]] then queue[#queue + 1] = r[1] end
            needs[r[1]] = (needs[r[1]] or 0) + crafts * r[2]
          end
          break
        end
      end
    else
      section = "ah"
    end
    if not lines[itemID] then order[#order + 1] = itemID end
    lines[itemID] = { itemID = itemID, need = need, have = have, gather = gather, buy = buy,
      price = price, source = source, section = section }
  end

  -- Expanded items may have been listed before their need grew; recompute them.
  local totals = { buy = 0, fromBags = 0, fromGather = 0, ahItems = 0 }
  local list = {}
  for _, itemID in ipairs(order) do
    local line = lines[itemID]
    line.need = needs[itemID]
    line.buy = math.max(0, line.need - line.have - line.gather)
    if line.buy == 0 and line.section ~= "craft" then line.section = "covered" end
    local price = line.price or 0
    local usedHave = math.min(line.have, line.need)
    local usedGather = math.min(line.gather, line.need - usedHave)
    if line.section ~= "craft" then
      totals.fromBags = totals.fromBags + usedHave * price
      totals.fromGather = totals.fromGather + usedGather * price
      if line.section == "ah" or line.section == "vendor" then totals.buy = totals.buy + line.buy * price end
      if line.section == "ah" then totals.ahItems = totals.ahItems + 1 end
    end
    list[#list + 1] = line
  end
  table.sort(list, function(a, b)
    local ca, cb = a.buy * (a.price or 0), b.buy * (b.price or 0)
    if ca ~= cb then return ca > cb end
    return a.itemID < b.itemID
  end)
  totals.buy = totals.buy + plan.unlockCost
  return list, totals
end

-- Value of this route's gatherable reagents per gathering skill you don't have: an upsell.
local function missedGathering(plan)
  local skills = PP.Activity:GatherSkills()
  local value = {}
  for itemID, need in pairs(plan.needs) do
    local prof = PP.Data.Gatherable[itemID]
    if prof and not skills[prof] then
      value[prof] = (value[prof] or 0) + need * (PP.Pricing:BuyPrice(itemID) or 0)
    end
  end
  return value
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  self.context = Kit.Text(frame, { size = "md", weight = "semibold" })
  self.changeRoute = Kit.Button(frame, { variant = "ghost", size = "sm", height = 24, text = "Change route  →",
    onClick = function() PP.Window:Open("route") end })

  -- Gathering card ---------------------------------------------------------
  local card = Kit.Card(frame, { radius = T.radius.xl })
  self.gather = card
  card.title = Kit.Text(card, { size = "md", weight = "semibold", text = "Gathering while you quest" })
  card.title:SetPoint("TOPLEFT", 16, -14)
  card.zone = Kit.Text(card, { size = "sm", color = C.textMuted })
  card.zone:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -5)
  local items = {}
  for _, h in ipairs(HOURS) do items[#items + 1] = { value = h, label = h .. "h" } end
  card.hours = Kit.Segmented(card, { items = items, value = settings().gatherHours, onChange = function(h)
    settings().gatherHours = h
    PP:Fire("SETTINGS_CHANGED")
  end })
  card.hours:SetPoint("TOPRIGHT", -16, -14)
  card.hoursLabel = Kit.Text(card, { size = "sm", color = C.textMuted, text = "Questing for" })
  card.hoursLabel:SetPoint("RIGHT", card.hours, "LEFT", -8, 0)
  card.useSupply = Kit.Toggle(card, { label = "Count bags & gathering", value = settings().useSupply,
    tooltip = "Subtract what's in your bags and bank, and what you'll likely gather, from what you buy. Routes lean toward materials you have.",
    onChange = function(v) settings().useSupply = v PP:Fire("SETTINGS_CHANGED") end })
  card.body = Kit.Text(card, { size = "base", wrap = true, justifyV = "TOP" })
  card.body:SetPoint("TOPLEFT", card.zone, "BOTTOMLEFT", 0, -12)
  card.basis = Kit.Text(card, { size = "sm", color = C.textFaint, wrap = true })
  card.tip = Kit.Text(card, { size = "sm", color = C.accent, wrap = true })

  -- Stats ------------------------------------------------------------------
  self.stats = {
    buy = Kit.Stat(frame, { label = "To buy" }),
    bags = Kit.Stat(frame, { label = "From your bags" }),
    gather = Kit.Stat(frame, { label = "From gathering" }),
    market = Kit.Stat(frame, { label = "Route market value" }),
  }

  self.export = Kit.Button(frame, { variant = "primary", text = "Export to Auctionator", height = 30,
    onClick = function() self:Export() end })
  self.exportStatus = Kit.Text(frame, { size = "sm", color = C.textMuted })

  self.scroll = Kit.ScrollArea(frame)
  self.rows, self.headers = {}, {}
  self.empty = Kit.EmptyState(frame)
end

function Screen:Row(i)
  local row = self.rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, self.scroll.content)
  row:SetHeight(ROW_H)
  row.bg = Kit.RoundRect(row, { radius = T.radius.md, color = C.surfaceHover })
  row.bg:SetShown(false)
  row.icon = Kit.Icon(row, 28)
  row.icon:SetPoint("LEFT", 10, 0)
  row.name = Kit.Text(row, { size = "base", weight = "medium" })
  row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 0)
  row.sub = Kit.Text(row, { size = "sm", color = C.textMuted })
  row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 12, 0)
  row.qty = Kit.Text(row, { size = "md", weight = "semibold", justify = "RIGHT" })
  row.qty:SetPoint("TOPRIGHT", -12, -8)
  row.cost = Kit.Text(row, { size = "sm", color = C.textMuted, justify = "RIGHT" })
  row.cost:SetPoint("TOPRIGHT", row.qty, "BOTTOMRIGHT", 0, -4)
  row.name:SetPoint("RIGHT", row.qty, "LEFT", -12, 0)
  row.sub:SetPoint("RIGHT", row.cost, "LEFT", -12, 0)
  row:SetScript("OnEnter", function(r)
    r.bg:SetShown(true)
    if r.line then
      GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink("item:" .. r.line.itemID)
      GameTooltip:AddLine(" ")
      GameTooltip:AddDoubleLine("Price", PP.FormatMoney(r.line.price) .. " (" .. (r.line.source or "none") .. ")",
        0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:Show()
    end
  end)
  row:SetScript("OnLeave", function(r) r.bg:SetShown(false) GameTooltip:Hide() end)
  self.rows[i] = row
  return row
end

function Screen:Header(i)
  local h = self.headers[i]
  if h then return h end
  h = CreateFrame("Frame", nil, self.scroll.content)
  h:SetHeight(SECTION_H)
  h.text = Kit.Text(h, { size = "xs", weight = "semibold", color = C.textFaint })
  h.text:SetPoint("BOTTOMLEFT", 4, 8)
  h.total = Kit.Text(h, { size = "xs", weight = "semibold", color = C.textFaint, justify = "RIGHT" })
  h.total:SetPoint("BOTTOMRIGHT", -12, 8)
  self.headers[i] = h
  return h
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow()
  self.exportStatus:SetText("")
  self.scroll:ScrollToTop()
  self:Refresh()
end

function Screen:Refresh()
  local profID, from, target = PP.Planner:CurrentRoute()
  local prof = PP.Data.ProfByID[profID]
  self.context:SetText(prof.name .. "  " .. from .. " → " .. target)
  self.gather.hours:SetValue(settings().gatherHours)
  self.gather.useSupply:SetValue(settings().useSupply)

  if not PP.Pricing:HasAuctionSource() then
    return self:ShowEmpty({ glyph = "⚠", title = "No price source",
      body = "Install Auctionator or TradeSkillMaster and scan the Auction House to build a shopping list." })
  end
  if from >= target then
    return self:ShowEmpty({ glyph = "✓", title = "Nothing to buy", body = "You're already at " .. target .. "." })
  end
  local cached = PP.Planner:Cached(profID, from, target)
  if cached then
    self.plan = cached
    return self:Render()
  end
  self:ShowEmpty({ glyph = "…", title = "Building your list", body = "Planning the route first." })
  PP.Planner:Request("route", { { prof = profID, from = from, target = target } }, function(plans)
    self.plan = plans[1]
    self:Render()
  end)
end

function Screen:ShowEmpty(state)
  self.plan = nil
  self.scroll:Hide()
  self.export:Hide()
  for _, s in pairs(self.stats) do s:Set("—") end
  self.empty:Set(state)
  self.empty:Show()
  self:RenderGathering(nil)
  self:Layout(self.w, self.h, self.compact)
end

function Screen:RenderGathering(plan)
  local card = self.gather
  local mapID = PP.Gathering:PlanningZone()
  local name, zone = zoneLabel(mapID)
  local level = UnitLevel("player")
  local zoneText = name
  if zone then zoneText = zoneText .. "  ·  levels " .. zone.min .. "–" .. zone.max end
  zoneText = zoneText .. "  ·  you're " .. level
  card.zone:SetText(zoneText)
  card.tip:SetText("")
  card.basis:SetText("")

  local skills = PP.Activity:GatherSkills()
  if not next(skills) then
    local missed = plan and missedGathering(plan) or {}
    local parts = {}
    for prof, value in pairs(missed) do
      if value > 0 then
        parts[#parts + 1] = PP.Data.GatherByKey[prof].name .. " could cover ≈ "
          .. PP.FormatMoney(value, { noCopper = true }) .. " of this route"
      end
    end
    card.body:SetText(#parts > 0 and (table.concat(parts, ".  ") .. ".")
      or "You have no gathering skill, so everything comes from bags and buying.")
    return
  end

  local supply = plan and plan.supply
  local gathered = supply and supply.gather or {}
  local entries = {}
  for itemID, qty in pairs(gathered) do
    local need = plan.needs[itemID]
    entries[#entries + 1] = { itemID = itemID, qty = qty, need = need }
  end
  table.sort(entries, function(a, b)
    if (a.need ~= nil) ~= (b.need ~= nil) then return a.need ~= nil end
    return a.qty > b.qty
  end)
  local parts = {}
  for i = 1, math.min(6, #entries) do
    local e = entries[i]
    local text = "~" .. e.qty .. " " .. PP.Data.ItemName(e.itemID, true)
    if e.need then text = text .. " |cff34d399(route uses " .. e.need .. ")|r" end
    parts[#parts + 1] = text
  end
  if not settings().useSupply then
    card.body:SetText("Turn on \"Count bags & gathering\" to plan around what you gather.")
  elseif #parts == 0 then
    card.body:SetText("Nothing you can gather here is known yet. Gather a few nodes and this fills in.")
  else
    card.body:SetText("In " .. settings().gatherHours .. "h here you'll likely gather  " .. table.concat(parts, "  ·  "))
  end

  local basis = supply and supply.basis
  if basis and basis.historySeconds > 0 then
    card.basis:SetText(string.format("Based on %.1f h of your own gathering here%s.", basis.historySeconds / 3600,
      basis.historySeconds < 3600 and ", blended with typical node counts" or ""))
  elseif PP.Gathering:HasNodeData() then
    card.basis:SetText("Estimated from GatherMate2's node counts at a questing pace. Your own gathering refines it.")
  else
    card.basis:SetText("Install GatherMate2 for estimates before you've gathered here; until then it learns as you gather.")
  end

  -- Level-aware suggestion: a better zone for your level and this route.
  if zone and level > zone.max + 4 then
    card.tip:SetText("You've outleveled " .. name .. "; you'll likely move on soon.")
  end
  if plan and plan.needs then
    local ranked = PP.Gathering:ZonesForLevel(level, plan.needs, settings().gatherHours, skills)
    local best = ranked[1]
    local here
    for _, z in ipairs(ranked) do if z.mapID == mapID then here = z end end
    if best and best.mapID ~= mapID and best.value > (here and here.value or 0) * 1.25 then
      card.tip:SetText("Better for your level and this route: " .. best.zone.name .. " (levels " .. best.zone.min
        .. "–" .. best.zone.max .. "), ≈ " .. PP.FormatMoney(best.value, { noCopper = true }) .. " of reagents in "
        .. settings().gatherHours .. "h.")
    end
  end
end

function Screen:Render()
  local plan = self.plan
  if not plan then return end
  if plan.gapAt then
    return self:ShowEmpty({ glyph = "⚠", title = "This route can't be priced yet",
      body = "Open the Route screen to see what's missing." })
  end
  self.empty:Hide()
  self.scroll:Show()
  self.export:Show()
  self:RenderGathering(plan)

  local list, totals = Screen.BuildList(plan)
  self.list = list
  self.stats.buy:Set(PP.FormatMoney(totals.buy, { noCopper = true }),
    plan.unlockCost > 0 and ("incl. " .. PP.FormatMoney(plan.unlockCost, { noCopper = true }) .. " patterns") or nil)
  self.stats.bags:Set(PP.FormatMoney(totals.fromBags, { noCopper = true }), nil, totals.fromBags > 0 and C.success or nil)
  self.stats.gather:Set(PP.FormatMoney(totals.fromGather, { noCopper = true }), "estimate",
    totals.fromGather > 0 and C.success or nil)
  self.stats.market:Set(PP.FormatMoney(plan.market, { noCopper = true }))
  self.exportTotals = totals

  for _, r in ipairs(self.rows) do r:Hide() end
  for _, h in ipairs(self.headers) do h:Hide() end
  local rowN, headN = 0, 0
  self.layoutItems = {}
  for _, section in ipairs(SECTIONS) do
    local sectionLines, sectionTotal = {}, 0
    for _, line in ipairs(list) do
      if line.section == section.key then
        sectionLines[#sectionLines + 1] = line
        sectionTotal = sectionTotal + line.buy * (line.price or 0)
      end
    end
    if #sectionLines > 0 then
      headN = headN + 1
      local h = self:Header(headN)
      h.text:SetText(section.title:upper())
      h.total:SetText((section.key == "ah" or section.key == "vendor")
        and PP.FormatMoney(sectionTotal, { noCopper = true, plain = true }) or "")
      h:Show()
      table.insert(self.layoutItems, h)
      for _, line in ipairs(sectionLines) do
        rowN = rowN + 1
        local row = self:Row(rowN)
        row.line = line
        row.icon:SetTexture(PP.Data.ItemIcon(line.itemID))
        row.name:SetText(PP.Data.ItemName(line.itemID, true))
        local sub = { "need " .. line.need }
        if line.have > 0 then sub[#sub + 1] = "have " .. line.have end
        if line.gather > 0 then sub[#sub + 1] = "gather ~" .. line.gather end
        row.sub:SetText(table.concat(sub, "  ·  "))
        local covered = line.section == "covered"
        row.qty:SetText(covered and "✓" or ("×" .. line.buy))
        Kit.SetTextColor(row.qty, covered and C.success or C.text)
        local buying = line.section == "ah" or line.section == "vendor"
        row.cost:SetText(buying and PP.FormatMoney(line.buy * line.price) or "")
        row:SetAlpha(covered and 0.65 or 1)
        row:Show()
        table.insert(self.layoutItems, row)
      end
    end
  end

  local auctionator = Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.CreateShoppingList
  self.export:SetShown(auctionator ~= nil and totals.ahItems > 0)
  self:Layout(self.w, self.h, self.compact)
end

function Screen:Export()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.CreateShoppingList and self.list) then return end
  local terms = {}
  for _, line in ipairs(self.list) do
    if line.section == "ah" and line.buy > 0 then
      local ok, s = pcall(api.ConvertToSearchString, CALLER_ID, {
        searchString = PP.Data.ItemName(line.itemID), isExact = true, categoryKey = "", quantity = line.buy,
      })
      if ok and s then terms[#terms + 1] = s end
    end
  end
  local ok, err = pcall(api.CreateShoppingList, CALLER_ID, LIST_NAME, terms)
  if ok then
    self.exportStatus:SetText("✓ " .. #terms .. " items saved to Auctionator's \"" .. LIST_NAME .. "\" list")
    Kit.SetTextColor(self.exportStatus, C.success)
  else
    self.exportStatus:SetText("Export failed: " .. tostring(err))
    Kit.SetTextColor(self.exportStatus, C.danger)
  end
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local frame = self.frame
  local y = 0

  self.context:ClearAllPoints()
  self.context:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y - 4)
  self.changeRoute:ClearAllPoints()
  self.changeRoute:SetPoint("LEFT", self.context, "RIGHT", 10, 0)
  y = y - 34

  -- Gathering card: height follows its text.
  local card = self.gather
  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  card:SetWidth(w)
  card.hoursLabel:SetShown(not compact)
  card.body:SetWidth(w - 32)
  card.useSupply:ClearAllPoints()
  card.useSupply:SetPoint("TOPLEFT", card.body, "BOTTOMLEFT", 0, -12)
  card.basis:ClearAllPoints()
  card.basis:SetPoint("TOPLEFT", card.useSupply, "BOTTOMLEFT", 0, -10)
  card.basis:SetWidth(w - 32)
  card.tip:ClearAllPoints()
  card.tip:SetPoint("TOPLEFT", card.basis, "BOTTOMLEFT", 0, -6)
  card.tip:SetWidth(w - 32)
  local tipH = (card.tip:GetText() or "") ~= "" and (card.tip:GetStringHeight() + 6) or 0
  local cardH = 14 + 18 + 5 + 14 + 12 + card.body:GetStringHeight() + 12 + 20 + 10
    + card.basis:GetStringHeight() + tipH + 16
  card:SetHeight(cardH)
  y = y - cardH - 12

  local cols = compact and 2 or 4
  local gap = 10
  local statW = (w - gap * (cols - 1)) / cols
  local order = { self.stats.buy, self.stats.bags, self.stats.gather, self.stats.market }
  for i, stat in ipairs(order) do
    local col, line = (i - 1) % cols, math.floor((i - 1) / cols)
    stat:ClearAllPoints()
    stat:SetPoint("TOPLEFT", frame, "TOPLEFT", col * (statW + gap), y - line * (60 + gap))
    stat:SetWidth(statW)
  end
  y = y - (60 + gap) * math.ceil(4 / cols)

  if self.export:IsShown() then
    self.export:ClearAllPoints()
    self.export:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
    self.exportStatus:ClearAllPoints()
    self.exportStatus:SetPoint("LEFT", self.export, "RIGHT", 12, 0)
    y = y - 30 - 4
  end

  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  self.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 0)
  self.empty:ClearAllPoints()
  self.empty:SetPoint("TOP", frame, "TOPLEFT", w / 2, y - 20)

  local cy = 0
  for _, item in ipairs(self.layoutItems or {}) do
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, cy)
    item:SetWidth(w - 8)
    cy = cy - item:GetHeight() - 2
  end
  self.scroll:SetContentHeight(-cy)
end

PP.Window:Register(Screen)
