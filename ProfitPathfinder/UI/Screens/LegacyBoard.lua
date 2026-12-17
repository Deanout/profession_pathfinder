local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "Which Legacy Points are cheapest to claim?"
-- A hero card with the single best next point, account progress, and a profession x milestone grid.
local Screen = {
  id = "legacy",
  icon = "Interface\\Icons\\INV_Misc_Book_09",
  group = "Leveling",
  label = "Legacy Points",
  short = "Legacy",
  glyph = "★",
  question = "Which Legacy Points are cheapest to claim?",
}

local MILESTONE_NAMES = { [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }
local ROW_H = 58
local GRID_HEADER_H = 34

local function openRoute(profID, target)
  PP.Window:Open("route", { prof = profID, target = target })
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function Screen:Create(frame)
  self.scroll = Kit.ScrollArea(frame)
  self.scroll:SetAllPoints(frame)
  local content = self.scroll.content

  -- Summary: the cheapest unclaimed point ----------------------------------
  self.hero = Kit.Callout(content)

  -- Account progress -------------------------------------------------------
  self.progressLabel = Kit.Text(content, { size = "base", weight = "medium" })
  self.progressHint = Kit.Text(content, { size = "sm", color = C.textFaint, justify = "RIGHT",
    text = "Each milestone pays once per account" })
  self.progress = Kit.Progress(content, { height = 6, color = C.success })

  -- Grid -------------------------------------------------------------------
  local grid = Kit.Card(content, { radius = T.radius.xl })
  self.grid = grid
  grid.headers = {}
  grid.headers.name = Kit.Text(grid, { size = "sm", weight = "semibold", color = C.textMuted, text = "Profession" })
  for i, m in ipairs(PP.Data.LEGACY_MILESTONES) do
    grid.headers[i] = Kit.Text(grid, { size = "sm", weight = "semibold", color = C.textMuted,
      text = m .. " " .. MILESTONE_NAMES[m] })
  end

  self.rows = {}
  for _, prof in ipairs(PP.Data.LegacyProfessions()) do
    local row = { prof = prof, cells = {} }
    row.divider = Kit.Divider(grid)
    row.icon = Kit.Icon(grid, 28)
    row.icon:SetTexture(prof.icon)
    row.name = Kit.Text(grid, { size = "md", weight = "semibold", text = prof.name })
    row.sub = Kit.Text(grid, { size = "sm", color = C.textFaint })
    for i, m in ipairs(PP.Data.LEGACY_MILESTONES) do
      row.cells[i] = self:CreateCell(grid, prof, m)
    end
    table.insert(self.rows, row)
  end

  self.hint = Kit.Text(content, { size = "sm", color = C.textFaint, wrap = true,
    text = "Costs are reagents at today's prices, from this character's skill. Right-click a milestone to mark it"
      .. " claimed if you earned it on a character the addon hasn't seen." })

  self.empty = Kit.EmptyState(frame)
  self.empty:SetPoint("CENTER")
end

function Screen:CreateCell(parent, prof, milestone)
  local cell = CreateFrame("Button", nil, parent)
  cell:SetHeight(ROW_H - 12)
  cell.bg = Kit.RoundRect(cell, { radius = T.radius.md, color = C.surfaceHover })
  cell.bg:SetShown(false)
  cell.value = Kit.Text(cell, { size = "md", weight = "semibold" })
  cell.value:SetPoint("TOPLEFT", 10, -7)
  cell.value:SetPoint("RIGHT", -10, 0)
  cell.sub = Kit.Text(cell, { size = "sm", color = C.textFaint })
  cell.sub:SetPoint("TOPLEFT", cell.value, "BOTTOMLEFT", 0, -4)
  cell.sub:SetPoint("RIGHT", -10, 0)
  cell.best = Kit.Badge(cell, { text = "BEST", tone = "accent", height = 16 })
  cell.best:SetPoint("TOPRIGHT", -8, -7)
  cell.best:Hide()
  cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cell:SetScript("OnEnter", function(c) c.bg:SetShown(true) end)
  cell:SetScript("OnLeave", function(c) c.bg:SetShown(false) end)
  cell:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      PP.Legacy:SetClaimed(prof.id, milestone, not PP.Legacy:IsClaimed(prof.id, milestone))
    elseif not PP.Legacy:IsClaimed(prof.id, milestone) then
      openRoute(prof.id, milestone)
    end
  end)
  Kit.Tooltip(cell, function(tt)
    tt:SetText(prof.name .. " " .. milestone .. " (" .. MILESTONE_NAMES[milestone] .. ")", 1, 1, 1)
    local claim = PP.Legacy:Claim(prof.id, milestone)
    if claim then
      tt:AddLine("Claimed by " .. PP.Legacy.ShortName(claim.by) .. (claim.manual and " (marked by hand)" or ""), 0.2, 0.83, 0.6)
      tt:AddLine("Right-click to mark unclaimed.", 0.6, 0.6, 0.6)
    else
      local plan = cell.plan
      if plan and not plan.gapAt then
        tt:AddDoubleLine("Reagents", PP.FormatMoney(plan.spend), 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine("Crafts", plan.crafts, 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine("Legacy Points on the way", plan.points, 0.8, 0.8, 0.8, 1, 1, 1)
      elseif plan and plan.gapAt then
        tt:AddLine("No priced recipe covers skill " .. plan.gapAt .. "–" .. plan.gapEnd .. ".", 0.98, 0.75, 0.14, true)
      end
      tt:AddLine(" ")
      tt:AddLine("Click to plan the route. Right-click to mark claimed.", 0.6, 0.6, 0.6)
    end
  end)
  return cell
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow()
  self:Refresh()
end

function Screen:Refresh()
  if not PP.Pricing:HasAuctionSource() then
    self:ShowEmpty(Kit.NO_PRICE_SOURCE)
    return
  end
  self.empty:Hide()
  self.scroll:Show()

  local requests, slots = {}, {}
  for r, row in ipairs(self.rows) do
    local from = PP.Solver:StartSkill(row.prof.id)
    for i, m in ipairs(PP.Data.LEGACY_MILESTONES) do
      if not PP.Legacy:IsClaimed(row.prof.id, m) and from < m then
        requests[#requests + 1] = { prof = row.prof.id, from = from, target = m }
        slots[#slots + 1] = { r = r, i = i }
      end
      row.cells[i].plan = nil
    end
  end
  self.loading = true
  self:Render()
  PP.Planner:Request("legacy-board", requests, function(plans)
    for n, plan in ipairs(plans) do
      local slot = slots[n]
      self.rows[slot.r].cells[slot.i].plan = plan
    end
    self.loading = false
    self:Render()
  end)
end

function Screen:ShowEmpty(state)
  self.scroll:Hide()
  self.empty:Set(state)
  self.empty:Show()
end

-- Gold per Legacy Point for a plan, or nil when it can't be priced / earns nothing.
local function perPoint(plan)
  if not plan or plan.gapAt or plan.points <= 0 then return nil end
  return plan.spend / plan.points
end

function Screen:Render()
  local claimed, total = PP.Legacy:Counts()
  self.progressLabel:SetText(claimed .. " of " .. total .. " profession Legacy Points claimed")
  self.progress:SetProgress(total > 0 and claimed / total or 0)

  local bestCell, bestValue
  for _, row in ipairs(self.rows) do
    local skill = PP.State:Skill(row.prof.id)
    row.sub:SetText(skill and ("Your skill " .. skill.rank .. " / " .. skill.max) or "Not learned on this character")
    for i, m in ipairs(PP.Data.LEGACY_MILESTONES) do
      local cell = row.cells[i]
      local claim = PP.Legacy:Claim(row.prof.id, m)
      cell.best:Hide()
      if claim then
        cell.value:SetText("✓ Claimed")
        Kit.SetTextColor(cell.value, C.success)
        cell.sub:SetText("by " .. PP.Legacy.ShortName(claim.by))
      elseif skill and skill.rank >= m then
        cell.value:SetText("✓ Reached")
        Kit.SetTextColor(cell.value, C.success)
        cell.sub:SetText("")
      elseif not cell.plan then
        cell.value:SetText(self.loading and "…" or "—")
        Kit.SetTextColor(cell.value, C.textFaint)
        cell.sub:SetText("")
      elseif cell.plan.gapAt then
        cell.value:SetText("Needs prices")
        Kit.SetTextColor(cell.value, C.warning)
        cell.sub:SetText("no recipe for " .. cell.plan.gapAt .. "–" .. cell.plan.gapEnd)
      else
        cell.value:SetText(PP.FormatMoney(cell.plan.spend, { noCopper = true }))
        Kit.SetTextColor(cell.value, C.text)
        local pts = cell.plan.points
        cell.sub:SetText(pts > 1 and (pts .. " points from " .. cell.plan.from) or ("from " .. cell.plan.from))
        local v = perPoint(cell.plan)
        if v and (not bestValue or v < bestValue) then bestValue, bestCell = v, cell end
      end
    end
  end

  local hero = self.hero
  if bestCell then
    bestCell.best:Show()
    local plan = bestCell.plan
    local points = plan.points == 1 and "1 point" or (plan.points .. " points")
    hero:Set({ label = "Cheapest unclaimed", title = plan.prof.name .. " " .. plan.from .. " → " .. plan.target,
      body = points .. " for about " .. PP.FormatMoney(plan.spend, { noCopper = true }) .. " in reagents, "
        .. plan.crafts .. " crafts.",
      action = { label = "Plan route", onClick = function() openRoute(plan.prof.id, plan.target) end } })
  elseif self.loading then
    hero:Set({ label = "Cheapest unclaimed", title = "Working it out", body = "Pricing every route from your last scan." })
  elseif claimed == total then
    hero:Set({ label = "Legacy Points", title = "All " .. total .. " claimed", body = "Every profession milestone on this account is done." })
  else
    hero:Set({ label = "Cheapest unclaimed", title = "Not enough price data",
      body = "Scan the Auction House so routes can be priced." })
  end
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local content = self.scroll.content
  local y = 0
  local inner = w - 8 -- leave room for the scrollbar

  self.hero:ClearAllPoints()
  self.hero:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  y = y - self.hero:Fit(inner) - 20

  self.progressLabel:ClearAllPoints()
  self.progressLabel:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  self.progressHint:ClearAllPoints()
  self.progressHint:SetPoint("TOPRIGHT", content, "TOPLEFT", inner, y)
  self.progressHint:SetShown(not compact)
  y = y - 22
  self.progress:ClearAllPoints()
  self.progress:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  self.progress:SetWidth(inner)
  y = y - 24

  -- Grid columns: name column shrinks to the icon in compact mode.
  local grid = self.grid
  local nameW = compact and 52 or math.max(170, math.floor(inner * 0.26))
  local cellW = math.floor((inner - nameW - 16) / 3)
  grid:ClearAllPoints()
  grid:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  grid:SetSize(inner, GRID_HEADER_H + #self.rows * ROW_H + 8)

  grid.headers.name:ClearAllPoints()
  grid.headers.name:SetPoint("TOPLEFT", 16, -14)
  grid.headers.name:SetShown(not compact)
  for i = 1, 3 do
    local h = grid.headers[i]
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", nameW + 8 + (i - 1) * cellW + 10, -14)
    h:SetText(compact and tostring(PP.Data.LEGACY_MILESTONES[i]) or
      (PP.Data.LEGACY_MILESTONES[i] .. " " .. MILESTONE_NAMES[PP.Data.LEGACY_MILESTONES[i]]))
  end

  for r, row in ipairs(self.rows) do
    local top = -GRID_HEADER_H - (r - 1) * ROW_H
    row.divider:ClearAllPoints()
    row.divider:SetPoint("TOPLEFT", 1, top)
    row.divider:SetPoint("TOPRIGHT", -1, top)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPLEFT", 16, top - 15)
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, -1)
    row.name:SetWidth(nameW - 60)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.sub:SetWidth(nameW - 60)
    row.name:SetShown(not compact)
    row.sub:SetShown(not compact)
    for i, cell in ipairs(row.cells) do
      cell:ClearAllPoints()
      cell:SetPoint("TOPLEFT", grid, "TOPLEFT", nameW + 8 + (i - 1) * cellW, top - 6)
      cell:SetWidth(cellW - 6)
    end
  end
  y = y - grid:GetHeight() - 14

  self.hint:ClearAllPoints()
  self.hint:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y)
  self.hint:SetWidth(inner - 4)
  y = y - self.hint:GetStringHeight() - 8

  self.scroll:SetContentHeight(-y)
end

PP.Window:Register(Screen)
