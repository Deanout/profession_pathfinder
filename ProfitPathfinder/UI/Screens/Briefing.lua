local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "What should I do right now?"
-- One recommendation (continue your route, or the cheapest unclaimed Legacy Point), then one card
-- per other question: Legacy progress, the best craft you can make now, the best farm for your level.
local Screen = {
  id = "briefing",
  label = "Briefing",
  short = "Home",
  glyph = "●",
  question = "What should I do right now?",
}

local HERO_H = 116
local CARD_H = 132

local function money(c) return PP.FormatMoney(c, { noCopper = c >= 10000 }) end

---------------------------------------------------------------------------
-- Recommendation (pure: easy to test)
---------------------------------------------------------------------------
-- state = { fresh, route = { plan, active }, legacyBest = plan|nil, claimed, total, bestCraft, bestFarm }
-- Returns { kind, eyebrow, title, body, action = { label, screen, args } }
function Screen.Recommend(state)
  local fresh = state.fresh
  if fresh and fresh.tone == "danger" then
    return { kind = "scan", eyebrow = "FIRST, FRESH PRICES", title = "Scan the Auction House",
      body = (fresh.detail or fresh.label) .. " Every cost here comes from your last scan.",
      action = { label = "Check data", screen = "health" } }
  end

  local route = state.route
  local plan = route and route.plan
  if route and route.active and plan and not plan.gapAt then
    local seg = plan.segments[1]
    local prof = plan.prof.name
    local body = prof .. " " .. plan.from .. " → " .. plan.target .. "  ·  ≈ " .. money(plan.spend) .. " in reagents"
    if plan.points > 0 then body = body .. "  ·  +" .. plan.points .. " Legacy" end
    if seg and seg.kind == "train" then
      return { kind = "train", eyebrow = "CONTINUE YOUR ROUTE", title = "Train " .. seg.rank.name .. " " .. prof,
        body = "Visit a " .. prof .. " trainer to raise your cap to " .. seg.rank.cap .. ".  " .. body,
        action = { label = "Open route  →", screen = "route" } }
    end
    if seg then
      local name = seg.cand.recipe.product and PP.Data.ItemName(seg.cand.recipe.product) or seg.cand.recipe.name
      return { kind = "route", eyebrow = "CONTINUE YOUR ROUTE",
        title = "Make " .. seg.craftCount .. "× " .. name .. (seg.batch and " to sell" or ""),
        body = "Skill " .. seg.from .. " → " .. seg.to .. " of " .. plan.target .. "  ·  " .. body,
        action = { label = "Open route  →", screen = "route" } }
    end
  end

  local best = state.legacyBest
  if best then
    local points = best.points == 1 and "1 unclaimed Legacy Point" or (best.points .. " unclaimed Legacy Points")
    return { kind = "legacy", eyebrow = "CHEAPEST LEGACY POINT",
      title = "Level " .. best.prof.name .. " to " .. best.target,
      body = "≈ " .. money(best.spend) .. " in reagents  ·  " .. points .. "  ·  from " .. best.from,
      action = { label = "See route  →", screen = "route", args = { prof = best.prof.id, target = best.target } } }
  end

  if state.total and state.claimed == state.total then
    local craft, farm = state.bestCraft, state.bestFarm
    if craft and (not farm or craft.profit * 20 >= farm.perHour) then
      return { kind = "profit", eyebrow = "ALL LEGACY POINTS CLAIMED", title = "Craft " .. craft.recipe.name .. " for profit",
        body = "+" .. money(craft.profit) .. " each at today's prices.",
        action = { label = "See crafts  →", screen = "profit", args = { prof = craft.recipe.prof, filter = "now" } } }
    elseif farm then
      return { kind = "farm", eyebrow = "ALL LEGACY POINTS CLAIMED", title = "Farm " .. farm.name,
        body = "≈ " .. money(farm.perHour) .. "/h if you sell the drops.", action = { label = "See farms  →", screen = "farm" } }
    end
    return { kind = "done", eyebrow = "ALL LEGACY POINTS CLAIMED", title = "Nothing urgent",
      body = "Every profession Legacy Point is claimed. Check Market for what pays." ,
      action = { label = "Open Market  →", screen = "market" } }
  end

  return { kind = "wait", eyebrow = "DO THIS NEXT", title = state.loading and "Working it out…" or "Not enough price data",
    body = state.loading and "Pricing routes against your latest scan."
      or "Scan the Auction House so routes can be priced.", action = nil }
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function makeCard(parent, eyebrow, link, onClick)
  local card = Kit.Card(parent, { radius = T.radius.xl })
  card:SetHeight(CARD_H)
  card.eyebrow = Kit.Text(card, { size = "xs", weight = "semibold", color = C.textFaint, text = eyebrow })
  card.eyebrow:SetPoint("TOPLEFT", 16, -14)
  card.title = Kit.Text(card, { size = "lg", weight = "semibold" })
  card.title:SetPoint("TOPLEFT", card.eyebrow, "BOTTOMLEFT", 0, -8)
  card.title:SetPoint("RIGHT", -16, 0)
  card.body = Kit.Text(card, { size = "sm", color = C.textMuted, wrap = true, justifyV = "TOP" })
  card.body:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6)
  card.body:SetPoint("RIGHT", -16, 0)
  card.link = Kit.Button(card, { variant = "ghost", size = "sm", height = 24, text = link, onClick = onClick })
  card.link:SetPoint("BOTTOMLEFT", 10, 10)
  return card
end

function Screen:Create(frame)
  self.scroll = Kit.ScrollArea(frame)
  self.scroll:SetAllPoints(frame)
  local content = self.scroll.content

  local hero = Kit.Card(content, { color = C.accentSoft, border = T.hex("38bdf8", 0.35), radius = T.radius.xl })
  self.hero = hero
  hero:SetHeight(HERO_H)
  hero.eyebrow = Kit.Text(hero, { size = "xs", weight = "semibold", color = C.accent })
  hero.eyebrow:SetPoint("TOPLEFT", 20, -20)
  hero.title = Kit.Text(hero, { size = "xxl", weight = "bold" })
  hero.title:SetPoint("TOPLEFT", hero.eyebrow, "BOTTOMLEFT", 0, -10)
  hero.body = Kit.Text(hero, { size = "base", color = C.textMuted, wrap = true, justifyV = "TOP" })
  hero.body:SetPoint("TOPLEFT", hero.title, "BOTTOMLEFT", 0, -10)
  hero.action = Kit.Button(hero, { variant = "primary", height = 34 })
  hero.action:SetPoint("RIGHT", -20, 0)

  self.cards = {
    legacy = makeCard(content, "LEGACY POINTS", "Legacy Board  →", function() PP.Window:Open("legacy") end),
    money = makeCard(content, "MAKE MONEY NOW", "All crafts  →", function()
      PP.Window:Open("profit", self.bestCraft and { prof = self.bestCraft.recipe.prof, filter = "now" } or nil)
    end),
    farm = makeCard(content, "FARM FOR GOLD", "All farms  →", function() PP.Window:Open("farm") end),
  }
  self.cards.legacy.progress = Kit.Progress(self.cards.legacy, { height = 6 })
  self.cardOrder = { self.cards.legacy, self.cards.money, self.cards.farm }

  self.footer = Kit.Button(content, { variant = "ghost", size = "sm", height = 24,
    onClick = function() PP.Window:Open("health") end })
  self.empty = Kit.EmptyState(frame)
  self.empty:SetPoint("CENTER")
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
function Screen:OnShow()
  self.scroll:ScrollToTop()
  self:Refresh()
end

function Screen:Refresh()
  if not PP.Pricing:HasAuctionSource() then
    self.scroll:Hide()
    self.empty:Set({ glyph = "⚠", title = "No price source",
      body = "Profit Pathfinder prices everything with Auctionator or TradeSkillMaster. Install one, scan the Auction House, then come back." })
    self.empty:Show()
    return
  end
  self.empty:Hide()
  self.scroll:Show()
  self.loading = true

  -- The route you're on, plus every unclaimed milestone (same plans the Legacy Board uses).
  local profID, from, target = PP.Planner:CurrentRoute()
  local requests = { { prof = profID, from = from, target = target } }
  self.routeActive = PP.State:Skill(profID) ~= nil -- you're leveling it on this character
  for _, prof in ipairs(PP.Data.LegacyProfessions()) do
    local start = PP.Solver:StartSkill(prof.id)
    for _, m in ipairs(PP.Data.LEGACY_MILESTONES) do
      if not PP.Legacy:IsClaimed(prof.id, m) and start < m then
        requests[#requests + 1] = { prof = prof.id, from = start, target = m }
      end
    end
  end
  self:Render()
  PP.Planner:Request("briefing", requests, function(plans)
    self.routePlan = plans[1]
    local best, bestValue
    for i = 2, #plans do
      local plan = plans[i]
      if not plan.gapAt and plan.points > 0 then
        local v = plan.spend / plan.points
        if not bestValue or v < bestValue then best, bestValue = plan, v end
      end
    end
    self.legacyBest = best
    self:Render()
    -- Then the money questions, which need their own pricing pass.
    PP:RunAsync("briefing-money", function()
      PP.Pricing:BeginPass()
      local bestCraft
      for _, prof in ipairs(PP.Data.Professions) do
        local skill = PP.State:Skill(prof.id)
        if skill then
          for _, e in ipairs(PP.Profit.Filter(PP.Profit:ForProfession(prof.id), "now", skill.rank)) do
            if e.profit > 0 and (not bestCraft or e.profit > bestCraft.profit) then bestCraft = e end
          end
        end
      end
      local farm = PP.Farm.Best(PP.Farm:Spots(UnitLevel("player")))
      return { craft = bestCraft, farm = farm }
    end, function(result)
      self.bestCraft, self.bestFarm = result.craft, result.farm
      self.loading = false
      self:Render()
    end)
  end)
end

function Screen:State()
  local claimed, total = PP.Legacy:Counts()
  return {
    fresh = PP.Pricing:Freshness(),
    route = { plan = self.routePlan, active = self.routeActive },
    legacyBest = self.legacyBest, claimed = claimed, total = total,
    bestCraft = self.bestCraft, bestFarm = self.bestFarm, loading = self.loading,
  }
end

function Screen:Render()
  local state = self:State()
  local rec = Screen.Recommend(state)
  self.recommendation = rec
  local hero = self.hero
  hero.eyebrow:SetText(rec.eyebrow)
  hero.title:SetText(rec.title)
  hero.body:SetText(rec.body)
  if rec.action then
    hero.action:SetText(rec.action.label)
    hero.action:SetScript("OnClick", function() PP.Window:Open(rec.action.screen, rec.action.args) end)
    hero.action:Show()
  else
    hero.action:Hide()
  end

  -- Legacy card
  local card = self.cards.legacy
  card.title:SetText(state.claimed .. " of " .. state.total .. " claimed")
  card.progress:SetProgress(state.total > 0 and state.claimed / state.total or 0)
  local best = self.legacyBest
  if best then
    card.body:SetText("Cheapest next: " .. best.prof.name .. " " .. best.target .. ", ≈ "
      .. money(best.spend / best.points) .. " per point.")
  elseif state.claimed == state.total then
    card.body:SetText("Every profession point is claimed on this account.")
  else
    card.body:SetText(self.loading and "Pricing routes…" or "No priced route yet.")
  end

  -- Money card
  card = self.cards.money
  local craft = self.bestCraft
  if craft then
    card.title:SetText("+" .. money(craft.profit) .. " each")
    Kit.SetTextColor(card.title, C.success)
    card.body:SetText(craft.recipe.name .. " (" .. PP.Data.ProfByID[craft.recipe.prof].name .. "), a recipe you know.")
  else
    card.title:SetText(self.loading and "…" or "Nothing yet")
    Kit.SetTextColor(card.title, C.text)
    card.body:SetText(self.loading and "Comparing reagent costs to sale prices."
      or "No recipe you know sells for more than its reagents. Market shows what would.")
  end

  -- Farm card
  card = self.cards.farm
  local farm = self.bestFarm
  if farm then
    card.title:SetText("≈ " .. money(farm.perHour) .. "/h")
    Kit.SetTextColor(card.title, C.success)
    card.body:SetText(farm.name .. ", from " .. math.floor(farm.kills) .. " kills you've logged there.")
  else
    card.title:SetText(self.loading and "…" or "No proven spot yet")
    Kit.SetTextColor(card.title, C.text)
    card.body:SetText(self.loading and "" or "Kill and loot as you play. A spot is ranked after 15 minutes there.")
  end

  local fresh = state.fresh
  self.footer:SetText("Prices: " .. (fresh.source and (fresh.source .. ", ") or "") .. fresh.label:lower() .. "  ·  Data Health  →")
  self:Layout(self.w, self.h, self.compact)
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local content = self.scroll.content
  local inner = w - 8
  local y = 0

  local hero = self.hero
  hero:ClearAllPoints()
  hero:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
  hero:SetWidth(inner)
  local textW = inner - 40 - (hero.action:IsShown() and (hero.action:GetWidth() + 20) or 0)
  hero.title:SetWidth(textW)
  hero.body:SetWidth(textW)
  local heroH = math.max(HERO_H, 20 + 12 + 10 + 28 + 10 + hero.body:GetStringHeight() + 20)
  hero:SetHeight(heroH)
  y = y - heroH - 16

  local cols = compact and 1 or 3
  local gap = 12
  local cardW = (inner - gap * (cols - 1)) / cols
  for i, card in ipairs(self.cardOrder) do
    local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", content, "TOPLEFT", col * (cardW + gap), y - row * (CARD_H + gap))
    card:SetWidth(cardW)
  end
  local progress = self.cards.legacy.progress
  progress:ClearAllPoints()
  progress:SetPoint("BOTTOMLEFT", self.cards.legacy, "BOTTOMLEFT", 16, 44)
  progress:SetWidth(cardW - 32)
  progress:SetProgress(progress.progress)
  y = y - math.ceil(#self.cardOrder / cols) * (CARD_H + gap) - 4

  self.footer:ClearAllPoints()
  self.footer:SetPoint("TOPLEFT", content, "TOPLEFT", -4, y)
  y = y - 28
  self.scroll:SetContentHeight(-y)
end

-- Kills and loot change the farm card; refresh only while it's the open screen.
PP:On("FARM_KILL", function()
  if PP.Window:IsShown() and PP.Window.current == "briefing" then PP.Window:RequestRefresh() end
end)

PP.Window:Register(Screen)
