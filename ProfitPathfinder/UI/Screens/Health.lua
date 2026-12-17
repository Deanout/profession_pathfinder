local _, PP = ...
local T, Kit = PP.Theme, PP.Kit
local C = T.color

-- "Can I trust these numbers?"
-- One row per thing the numbers depend on: status, what it means, and the action that fixes it.
local Screen = {
  id = "health",
  icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
  pinned = true,
  label = "Data Health",
  short = "Data",
  glyph = "✓",
  question = "Can I trust these numbers?",
}

local CALLER_ID = "ProfitPathfinder"
local STATUS = {
  ok = { glyph = "✓", color = C.success, tone = "success", label = "OK" },
  warn = { glyph = "⚠", color = C.warning, tone = "warning", label = "CHECK" },
  bad = { glyph = "✗", color = C.danger, tone = "danger", label = "FIX" },
  info = { glyph = "●", color = C.textFaint, tone = "neutral", label = "INFO" },
}
local ROW_MIN_H = 64

-- Is the Auction House open? (Searches only work there.)
local ahOpen = false
PP:RegisterEvent("AUCTION_HOUSE_SHOW", function() ahOpen = true PP:Fire("AH_STATE") end)
PP:RegisterEvent("AUCTION_HOUSE_CLOSED", function() ahOpen = false PP:Fire("AH_STATE") end)

local function yourCraftingProfessions()
  local out = {}
  for _, prof in ipairs(PP.Data.Professions) do
    if PP.State:Skill(prof.id) then out[#out + 1] = prof end
  end
  return out
end

local function names(itemIDs, max)
  local out = {}
  for i = 1, math.min(max, #itemIDs) do out[i] = PP.Data.ItemName(itemIDs[i]) end
  local text = table.concat(out, ", ")
  if #itemIDs > max then text = text .. " and " .. (#itemIDs - max) .. " more" end
  return text
end

---------------------------------------------------------------------------
-- Checks: each returns { status, title, detail, action = { label, run, enabled } }
-- unpriced: { itemID, ... } gathered from your professions and route (computed async).
---------------------------------------------------------------------------
function Screen.Checks(unpriced)
  local checks = {}
  local function add(c) checks[#checks + 1] = c end

  -- Price source and freshness
  local fresh = PP.Pricing:Freshness()
  if not PP.Pricing:HasAuctionSource() then
    add({ status = "bad", title = "No price source",
      detail = "Install Auctionator or TradeSkillMaster. Without one, nothing can be priced." })
  else
    local status = fresh.tone == "success" and "ok" or (fresh.tone == "warning" and "warn" or "bad")
    add({ status = status, title = (fresh.source or "AH") .. " prices: " .. fresh.label:lower(),
      detail = fresh.detail or "Recent enough to plan with. Rescan before big purchases." })
  end

  -- Unpriced items
  if unpriced then
    if #unpriced == 0 then
      add({ status = "ok", title = "Every reagent and product in your professions has a price", detail = "" })
    else
      add({ status = "warn", title = #unpriced .. " items have no price",
        detail = "Recipes that need them are skipped: " .. names(unpriced, 8) .. ".",
        action = {
          label = ahOpen and "Search them at the AH" or "Open the AH to search",
          enabled = ahOpen,
          run = function()
            local api = Auctionator and Auctionator.API and Auctionator.API.v1
            if api and api.MultiSearchExact then
              local terms = {}
              for i = 1, math.min(50, #unpriced) do terms[i] = PP.Data.ItemName(unpriced[i]) end
              pcall(api.MultiSearchExact, CALLER_ID, terms)
            end
          end,
        } })
    end
  else
    add({ status = "info", title = "Checking prices for your professions…", detail = "" })
  end

  -- Recipe data vs client build
  local version, build = GetBuildInfo and GetBuildInfo()
  local client = version and build and (version .. "." .. build)
  if client and client ~= PP.Data.build then
    add({ status = "warn", title = "Recipe data is from build " .. PP.Data.build,
      detail = "Your client is " .. client .. ". New or changed recipes may be missing until the addon updates." })
  else
    add({ status = "ok", title = "Recipe data matches your client (" .. PP.Data.build .. ")", detail = "" })
  end

  -- Known recipes and learn levels, per profession you have
  local profs = yourCraftingProfessions()
  if #profs == 0 then
    add({ status = "info", title = "No crafting profession on this character",
      detail = "Routes start from skill 1 and assume you'd learn recipes as you go." })
  end
  local known = PP.State:KnownSet()
  for _, prof in ipairs(profs) do
    local skill = PP.State:Skill(prof.id).rank
    local knownCount, estimated = 0, 0
    for _, r in ipairs(prof.recipes) do
      if known[r.id] then
        knownCount = knownCount + 1
      else
        local learn, est = PP.State:LearnInfo(r)
        if est and learn <= skill + 25 then estimated = estimated + 1 end
      end
    end
    if knownCount == 0 then
      add({ status = "warn", title = prof.name .. ": known recipes not read yet",
        detail = "Open your " .. prof.name .. " window once so \"Make now\" and \"Only recipes I know\" work." })
    else
      add({ status = "ok", title = prof.name .. ": " .. knownCount .. " known recipes", detail = "" })
    end
    if estimated > 0 then
      add({ status = "warn", title = prof.name .. ": " .. estimated .. " learn levels near your skill are estimated",
        detail = "Trainers don't share these with the client. Open a " .. prof.name
          .. " trainer once and they become exact." })
    end
  end

  -- Vendor prices
  local vendorSeen = 0
  for _ in pairs(PP.db.vendor) do vendorSeen = vendorSeen + 1 end
  add({ status = vendorSeen > 0 and "ok" or "info",
    title = vendorSeen > 0 and (vendorSeen .. " vendor prices recorded") or "No vendor visited yet",
    detail = vendorSeen > 0 and "" or "Vials, threads and flux use standard prices until you open a vendor that sells them." })

  -- Gathering data
  local seconds = 0
  for _, zone in pairs(PP.db.activity or {}) do
    local most = 0
    for _, s in pairs(zone.time or {}) do most = math.max(most, s) end
    seconds = seconds + most
  end
  local hasGather = next(PP.Activity:GatherSkills()) ~= nil
  if hasGather then
    local nodeData = PP.Gathering:HasNodeData()
    add({ status = nodeData and "ok" or "info",
      title = string.format("Gathering: %.1f h of your own history", seconds / 3600),
      detail = nodeData and "Estimates use GatherMate2's node counts until your own history takes over."
        or "Install GatherMate2 for estimates in zones you haven't gathered in yet." })
  end

  -- Farm log
  local farmSeconds, kills, zones = PP.Farm:Totals()
  if kills == 0 then
    add({ status = "info", title = "Farm: no kills logged yet",
      detail = "Kills, coin and loot are logged as you play. The Farm screen ranks spots once you have a few minutes in a zone." })
  else
    add({ status = "ok", title = string.format("Farm: %d kills over %.1f h in %d zone%s", kills, farmSeconds / 3600,
      zones, zones == 1 and "" or "s"), detail = "Drops are valued at today's prices, so gold per hour follows the market." })
  end

  -- Recipe colors, checked against the profession window
  local verify = PP.Verify:Summary()
  if verify.checked == 0 then
    add({ status = "info", title = "Recipe colors: not checked yet",
      detail = "Open a profession window and each recipe's color is compared with the data." })
  elseif #verify.differ == 0 then
    add({ status = "ok", title = "Recipe colors: " .. verify.checked .. " checked, all match",
      detail = "The profession window shows the colors the data predicts." })
  else
    local names = {}
    for i = 1, math.min(3, #verify.differ) do names[i] = verify.differ[i].recipe.name end
    add({ status = "warn", title = "Recipe colors: " .. #verify.differ .. " of " .. verify.checked .. " differ",
      detail = "Routes use what the window showed for " .. table.concat(names, ", ")
        .. (#verify.differ > 3 and " and others" or "") .. ". Type /pp verify for the list." })
  end

  -- Skill-up chances: the Classic formula against your own crafts
  local tries, ups, expected = 0, 0, 0
  for _, r in ipairs(PP.Verify:CraftRows()) do
    if r.color ~= "orange" then
      tries, ups, expected = tries + r.tries, ups + r.ups, expected + r.expectedRate * r.tries
    end
  end
  if tries < 20 then
    add({ status = "info", title = "Skill-up chances use the Classic formula",
      detail = "Orange always gives a point. Yellow and green get less likely toward gray. Your yellow and green crafts"
        .. " are logged to check this (" .. tries .. " so far, 20 needed)." })
  else
    local off = math.abs(ups - expected) / tries
    add({ status = off <= 0.1 and "ok" or "warn",
      title = "Skill-ups: " .. ups .. " from " .. tries .. " yellow and green crafts",
      detail = "The Classic formula expects about " .. math.floor(expected + 0.5) .. ". "
        .. (off <= 0.1 and "Close enough to trust the routes." or "Routes may be off. Type /pp verify for each color.") })
  end
  return checks
end

-- Items without a price among your professions' recipes and your current route.
local function collectUnpriced()
  local set, list = {}, {}
  local function add(itemID)
    if not set[itemID] then set[itemID] = true list[#list + 1] = itemID end
  end
  local profs = yourCraftingProfessions()
  if #profs == 0 then
    local profID = PP.Planner:CurrentRoute()
    profs = { PP.Data.ProfByID[profID] }
  end
  for _, prof in ipairs(profs) do
    local skill = (PP.State:Skill(prof.id) or { rank = 1 }).rank
    for _, e in ipairs(PP.Profit:ForProfession(prof.id)) do
      if e.access and e.learn <= skill + 25 then
        for _, itemID in ipairs(e.unpriced or {}) do add(itemID) end
        if e.unpricedProduct then add(e.recipe.product) end
      end
    end
  end
  local route = PP.Planner:Cached(PP.Planner:CurrentRoute())
  for _, itemID in ipairs(route and route.missing or {}) do add(itemID) end
  return list
end

---------------------------------------------------------------------------
-- Build / render
---------------------------------------------------------------------------
function Screen:Create(frame)
  self.scroll = Kit.ScrollArea(frame)
  self.scroll:SetAllPoints(frame)
  self.rows = {}
end

function Screen:Row(i)
  local row = self.rows[i]
  if row then return row end
  row = Kit.Card(self.scroll.content, { radius = T.radius.lg })
  row.glyph = Kit.Text(row, { size = "lg", weight = "semibold", justify = "CENTER" })
  row.glyph:SetPoint("TOPLEFT", 14, -14)
  row.glyph:SetWidth(20)
  row.title = Kit.Text(row, { size = "md", weight = "semibold" })
  row.title:SetPoint("TOPLEFT", row.glyph, "TOPRIGHT", 10, 0)
  row.badge = Kit.Badge(row, { height = 16 })
  row.badge:SetPoint("TOPRIGHT", -14, -14)
  row.detail = Kit.Text(row, { size = "sm", color = C.textMuted, wrap = true, justifyV = "TOP" })
  row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -6)
  row.action = Kit.Button(row, { variant = "secondary", size = "sm", height = 26 })
  self.rows[i] = row
  return row
end

function Screen:OnShow()
  self.unpriced = nil
  self:Refresh()
end

function Screen:Refresh()
  self:Render()
  if not PP.Pricing:HasAuctionSource() then return end
  PP:RunAsync("health", function()
    PP.Pricing:BeginPass()
    return collectUnpriced()
  end, function(list)
    self.unpriced = list
    self:Render()
  end)
end

function Screen:Render()
  local checks = Screen.Checks(self.unpriced)
  self.checks = checks
  for _, row in ipairs(self.rows) do row:Hide() end
  -- Problems first, then OK, then info.
  local order = { bad = 1, warn = 2, ok = 3, info = 4 }
  table.sort(checks, function(a, b) return order[a.status] < order[b.status] end)
  for i, check in ipairs(checks) do
    local row = self:Row(i)
    local s = STATUS[check.status]
    row.check = check
    row.glyph:SetText(s.glyph)
    Kit.SetTextColor(row.glyph, s.color)
    row.title:SetText(check.title)
    row.badge:Set(s.label, s.tone)
    row.detail:SetText(check.detail or "")
    row.action:SetShown(check.action ~= nil)
    if check.action then
      row.action:SetText(check.action.label)
      row.action:SetAlpha(check.action.enabled == false and 0.5 or 1)
      row.action:SetScript("OnClick", function()
        if check.action.enabled ~= false then check.action.run() end
      end)
    end
    row:Show()
  end
  self:Layout(self.w, self.h, self.compact)
end

function Screen:Layout(w, h, compact)
  if not w then return end
  self.w, self.h, self.compact = w, h, compact
  local y = 0
  for i = 1, #(self.checks or {}) do
    local row = self.rows[i]
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, y)
    row:SetWidth(w - 8)
    row.title:SetWidth(w - 8 - 14 - 20 - 10 - 90)
    row.detail:SetWidth(w - 8 - 14 - 20 - 10 - 16)
    local detailH = (row.detail:GetText() or "") ~= "" and row.detail:GetStringHeight() or 0
    local hgt = 14 + 18 + (detailH > 0 and (6 + detailH) or 0) + 14
    if row.action:IsShown() then
      row.action:ClearAllPoints()
      row.action:SetPoint("TOPLEFT", row.detail, "BOTTOMLEFT", 0, -10)
      hgt = hgt + 10 + 26
    end
    row:SetHeight(math.max(ROW_MIN_H - (detailH > 0 and 0 or 18), hgt))
    y = y - row:GetHeight() - 8
  end
  self.scroll:SetContentHeight(-y)
end

PP:On("AH_STATE", function()
  if PP.Window:IsShown() and PP.Window.current == "health" then Screen:Render() end
end)

PP.Window:Register(Screen)
