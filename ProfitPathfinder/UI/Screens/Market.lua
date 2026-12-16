local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "Which profession pays best at each skill level?"
-- Every profession side by side: the best profit per craft you could make by 75 / 150 / 225 / 300,
-- at current prices. For choosing what to level next (or on an alt). Click a cell for details.
local Screen = {
  id = "market",
  label = "Market",
  glyph = "◇",
  question = "Which profession pays best at each skill level?",
}

local THRESHOLDS = { 75, 150, 225, 300 }
local ROW_H = 52
local HEADER_H = 34
-- Sequential scale, one hue light -> dark (on a dark surface: faint -> strong). 4 steps by quantile.
local STEPS = { 0.06, 0.12, 0.20, 0.30 }

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  self.scroll = Kit.ScrollArea(frame)
  self.scroll:SetAllPoints(frame)
  local content = self.scroll.content

  local hero = Kit.Card(content, { color = C.accentSoft, border = T.hex("38bdf8", 0.35), radius = T.radius.xl })
  self.hero = hero
  hero:SetHeight(96)
  hero.eyebrow = Kit.Text(hero, { size = "xs", weight = "semibold", color = C.accent, text = "BEST PAYING AT 300" })
  hero.eyebrow:SetPoint("TOPLEFT", 20, -18)
  hero.title = Kit.Text(hero, { size = "xxl", weight = "bold" })
  hero.title:SetPoint("TOPLEFT", hero.eyebrow, "BOTTOMLEFT", 0, -8)
  hero.body = Kit.Text(hero, { size = "base", color = C.textMuted })
  hero.body:SetPoint("TOPLEFT", hero.title, "BOTTOMLEFT", 0, -8)
  hero.action = Kit.Button(hero, { variant = "primary", text = "See its crafts  →", height = 34 })
  hero.action:SetPoint("RIGHT", -20, 0)
  hero.title:SetPoint("RIGHT", hero.action, "LEFT", -16, 0)
  hero.body:SetPoint("RIGHT", hero.action, "LEFT", -16, 0)

  local grid = Kit.Card(content, { radius = T.radius.xl })
  self.grid = grid
  grid.headName = Kit.Text(grid, { size = "xs", weight = "semibold", color = C.textFaint, text = "PROFESSION" })
  grid.heads = {}
  for i, t in ipairs(THRESHOLDS) do
    grid.heads[i] = Kit.Text(grid, { size = "xs", weight = "semibold", color = C.textFaint, text = "BY " .. t })
  end
  self.rows = {}
  for _, prof in ipairs(PP.Data.Professions) do
    local row = { prof = prof, cells = {} }
    row.divider = Kit.Divider(grid)
    row.icon = Kit.Icon(grid, 26)
    row.icon:SetTexture(prof.icon)
    row.name = Kit.Text(grid, { size = "md", weight = "semibold", text = prof.name })
    row.yours = Kit.Badge(grid, { text = "YOURS", tone = "success", height = 16 })
    for i, t in ipairs(THRESHOLDS) do row.cells[i] = self:CreateCell(grid, prof, t) end
    table.insert(self.rows, row)
  end

  self.note = Kit.Text(content, { size = "sm", color = C.textFaint, wrap = true,
    text = "Best profit per craft among recipes you could get by that skill (trainer, vendor and Favor patterns; "
      .. "AH patterns if allowed on the Route screen), after the 5% AH cut. Darker cells pay more. "
      .. "Check \"seen\" ages on the Profit screen before crafting in bulk: a price that isn't being listed may not sell." })
  self.empty = Kit.EmptyState(frame)
  self.empty:SetPoint("CENTER")
end

function Screen:CreateCell(parent, prof, threshold)
  local cell = CreateFrame("Button", nil, parent)
  cell:SetHeight(ROW_H - 10)
  cell.bg = Kit.RoundRect(cell, { radius = T.radius.md, color = C.accent })
  cell.value = Kit.Text(cell, { size = "md", weight = "semibold" })
  cell.value:SetPoint("TOPLEFT", 10, -6)
  cell.value:SetPoint("RIGHT", -8, 0)
  cell.sub = Kit.Text(cell, { size = "sm", color = C.textMuted })
  cell.sub:SetPoint("TOPLEFT", cell.value, "BOTTOMLEFT", 0, -3)
  cell.sub:SetPoint("RIGHT", -8, 0)
  cell:SetScript("OnClick", function()
    PP.Window:Open("profit", { prof = prof.id, filter = "all" })
  end)
  Kit.Tooltip(cell, function(tt)
    local e = cell.best
    tt:SetText(prof.name .. " by " .. threshold, 1, 1, 1)
    if e then
      tt:AddDoubleLine("Best craft", e.recipe.name, 0.8, 0.8, 0.8, 1, 1, 1)
      tt:AddDoubleLine("Profit each", PP.FormatMoney(e.profit), 0.8, 0.8, 0.8, 1, 1, 1)
      tt:AddDoubleLine("Learn at", (e.learnEstimated and "~" or "") .. e.learn, 0.8, 0.8, 0.8, 1, 1, 1)
      if e.recipe.cooldown then tt:AddLine("Has a cooldown.", 0.98, 0.75, 0.14) end
    else
      tt:AddLine("Nothing profitable at current prices.", 0.8, 0.8, 0.8)
    end
    tt:AddLine(" ")
    tt:AddLine("Click to see every " .. prof.name .. " craft.", 0.6, 0.6, 0.6)
  end)
  return cell
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow()
  self:Refresh()
end

-- { [profID] = { [threshold] = eval|nil } } from per-profession evaluations.
function Screen.Table(evalsByProf)
  local out = {}
  for profID, evals in pairs(evalsByProf) do
    out[profID] = {}
    local buckets = PP.Profit.BestBySkill(evals)
    for _, t in ipairs(THRESHOLDS) do
      for _, b in ipairs(buckets) do
        if b.skill == t and b.best and b.best.profit > 0 then out[profID][t] = b.best end
      end
    end
  end
  return out
end

function Screen:Refresh()
  if not PP.Pricing:HasAuctionSource() then
    self.scroll:Hide()
    self.empty:Set({ glyph = "⚠", title = "No price source",
      body = "Install Auctionator or TradeSkillMaster and scan the Auction House to compare professions." })
    self.empty:Show()
    return
  end
  self.empty:Hide()
  self.scroll:Show()
  self.loading = true
  self:Render()
  PP:RunAsync("market", function()
    PP.Pricing:BeginPass()
    local byProf = {}
    for _, prof in ipairs(PP.Data.Professions) do
      byProf[prof.id] = PP.Profit:ForProfession(prof.id)
    end
    return byProf
  end, function(byProf)
    self.loading = false
    self.table = Screen.Table(byProf)
    self:Render()
  end)
end

function Screen:Render()
  local tbl = self.table or {}
  -- Quantile steps over every profitable cell.
  local values = {}
  for _, byT in pairs(tbl) do
    for _, e in pairs(byT) do values[#values + 1] = e.profit end
  end
  table.sort(values)
  local function step(v)
    if #values == 0 then return 1 end
    local rank = 0
    for i, x in ipairs(values) do if x <= v then rank = i end end
    return math.max(1, math.ceil(rank / #values * #STEPS))
  end

  local best, bestProf
  for _, row in ipairs(self.rows) do
    for i, t in ipairs(THRESHOLDS) do
      local cell = row.cells[i]
      local e = tbl[row.prof.id] and tbl[row.prof.id][t]
      cell.best = e
      if e then
        cell.bg:SetColor(T.hex("38bdf8", STEPS[step(e.profit)]))
        cell.value:SetText("+" .. PP.FormatMoney(e.profit, { noCopper = e.profit >= 10000 }))
        Kit.SetTextColor(cell.value, C.text)
        cell.sub:SetText(e.recipe.name)
        if t == 300 and (not best or e.profit > best.profit) then best, bestProf = e, row.prof end
      else
        cell.bg:SetColor(T.hex("94a3b8", 0.04))
        cell.value:SetText(self.loading and "…" or "—")
        Kit.SetTextColor(cell.value, C.textFaint)
        cell.sub:SetText(self.loading and "pricing" or "nothing profitable")
      end
    end
  end

  local hero = self.hero
  if best then
    hero.title:SetText(bestProf.name)
    hero.body:SetText(best.recipe.name .. "  ·  +" .. PP.FormatMoney(best.profit, { noCopper = true })
      .. " per craft  ·  learn at " .. (best.learnEstimated and "~" or "") .. best.learn)
    hero.action:Show()
    hero.action:SetScript("OnClick", function() PP.Window:Open("profit", { prof = bestProf.id, filter = "all" }) end)
  else
    hero.title:SetText(self.loading and "Comparing professions…" or "No profitable crafts found")
    hero.body:SetText(self.loading and "Pricing every recipe against your latest scan." or "Scan the Auction House for fresher prices.")
    hero.action:Hide()
  end
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, _, compact)
  if not w then return end
  self.w, self.compact = w, compact
  local content = self.scroll.content
  local inner = w - 8
  local y = 0

  self.hero:ClearAllPoints()
  self.hero:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  self.hero:SetWidth(inner)
  y = y - self.hero:GetHeight() - 16

  local grid = self.grid
  local nameW = compact and 48 or math.max(170, math.floor(inner * 0.24))
  local cellW = math.floor((inner - nameW - 16) / #THRESHOLDS)
  grid:ClearAllPoints()
  grid:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  grid:SetSize(inner, HEADER_H + #self.rows * ROW_H + 8)
  grid.headName:ClearAllPoints()
  grid.headName:SetPoint("TOPLEFT", 16, -14)
  grid.headName:SetShown(not compact)
  for i, head in ipairs(grid.heads) do
    head:ClearAllPoints()
    head:SetPoint("TOPLEFT", nameW + 8 + (i - 1) * cellW + 10, -14)
  end
  for r, row in ipairs(self.rows) do
    local top = -HEADER_H - (r - 1) * ROW_H
    row.divider:ClearAllPoints()
    row.divider:SetPoint("TOPLEFT", 1, top)
    row.divider:SetPoint("TOPRIGHT", -1, top)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPLEFT", 14, top - 13)
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.name:SetShown(not compact)
    row.yours:ClearAllPoints()
    row.yours:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.yours:SetShown(not compact and PP.State:Skill(row.prof.id) ~= nil)
    for i, cell in ipairs(row.cells) do
      cell:ClearAllPoints()
      cell:SetPoint("TOPLEFT", grid, "TOPLEFT", nameW + 8 + (i - 1) * cellW, top - 5)
      cell:SetWidth(cellW - 6)
    end
  end
  y = y - grid:GetHeight() - 12

  self.note:ClearAllPoints()
  self.note:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y)
  self.note:SetWidth(inner - 4)
  y = y - self.note:GetStringHeight() - 8
  self.scroll:SetContentHeight(-y)
end

PP.Window:Register(Screen)
