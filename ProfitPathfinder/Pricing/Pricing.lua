local _, PP = ...

-- Prices in copper. A buy price is the cheapest way to get an item: AH, vendor, or crafting it
-- from its own reagents (same profession only). A sale value is what crafted output fetches.
local Pricing = {}
PP.Pricing = Pricing

local CALLER_ID = "ProfitPathfinder"
local AH_CUT = 0.05
local CRAFT_DEPTH = 2

local function auctionator()
  return Auctionator and Auctionator.API and Auctionator.API.v1
    and Auctionator.API.v1.GetAuctionPriceByItemID and Auctionator.API.v1
end

local function tsm()
  return TSM_API and TSM_API.GetCustomPriceValue and TSM_API
end

local AH_SOURCES = {
  {
    name = "TSM",
    available = function() return tsm() ~= nil end,
    get = function(itemID)
      local ok, value = pcall(TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemID)
      return ok and value or nil
    end,
  },
  {
    name = "Auctionator",
    available = function() return auctionator() ~= nil end,
    get = function(itemID)
      local ok, value = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, CALLER_ID, itemID)
      return ok and value or nil
    end,
  },
}

-- Memo for one calculation pass. Prices don't change mid-solve, and items repeat a lot.
local memo = {}
function Pricing:BeginPass()
  memo = {}
end

function Pricing:AuctionPrice(itemID)
  for _, source in ipairs(AH_SOURCES) do
    if source.available() then
      local value = source.get(itemID)
      if value and value > 0 then return value, source.name end
    end
  end
end

function Pricing:VendorPrice(itemID)
  local seen = PP.db and PP.db.vendor[itemID]
  if seen then return seen end
  local item = PP.Data.Items[itemID]
  if item and item.vendor and item.buy and item.buy > 0 then return item.buy end
end

local function craftCost(self, itemID, prof, depth)
  local producers = PP.Data.ProducedBy[itemID]
  if not producers or depth <= 0 then return nil end
  local best
  for _, spellID in ipairs(producers) do
    local recipe = PP.Data.Recipes[spellID]
    if recipe.prof == prof and not recipe.cooldown then
      local total = 0
      for _, r in ipairs(recipe.reagents) do
        local price = self:BuyPrice(r[1], prof, depth - 1)
        if not price then total = nil break end
        total = total + price * r[2]
      end
      if total then
        local unit = total / recipe.qty
        if not best or unit < best then best = unit end
      end
    end
  end
  return best
end

-- Returns copper, sourceName ("TSM" | "Auctionator" | "Vendor" | "Crafted") or nil if unpriced.
-- prof: profession being planned; allows "craft it yourself" for intermediates like bolts.
function Pricing:BuyPrice(itemID, prof, depth)
  depth = depth or CRAFT_DEPTH
  local key = itemID .. ":" .. (prof or 0) .. ":" .. depth
  local hit = memo[key]
  if hit then return hit[1], hit[2] end

  local best, source = self:AuctionPrice(itemID)
  local vendor = self:VendorPrice(itemID)
  if vendor and (not best or vendor <= best) then best, source = vendor, "Vendor" end
  if prof then
    local crafted = craftCost(self, itemID, prof, depth)
    if crafted and (not best or crafted < best) then best, source = crafted, "Crafted" end
  end

  memo[key] = { best, source }
  return best, source
end

-- What one unit of crafted output is worth to you: AH after cut, or vendor sell price.
function Pricing:SaleValue(itemID)
  local ah = self:AuctionPrice(itemID)
  local item = PP.Data.Items[itemID]
  local vendorSell = item and item.sell or 0
  local value = math.max((ah or 0) * (1 - AH_CUT), vendorSell)
  return value > 0 and value or nil, ah and "AH" or (vendorSell > 0 and "Vendor sell" or nil)
end

-- Days since Auctionator last saw the item (nil if never / older than 21 days).
function Pricing:AgeDays(itemID)
  local api = auctionator()
  if not api or not api.GetAuctionAgeByItemID then return nil end
  local ok, days = pcall(api.GetAuctionAgeByItemID, CALLER_ID, itemID)
  return ok and days or nil
end

-- TSM's region sale rate (0..1: share of listings that sell), or nil without TSM.
-- Custom prices come back as whole copper, so scale the rate up and back down.
function Pricing:SaleRate(itemID)
  if not tsm() then return nil end
  local ok, value = pcall(TSM_API.GetCustomPriceValue, "DBRegionSaleRate * 1000", "i:" .. itemID)
  return ok and value and value / 1000 or nil
end

function Pricing:HasAuctionSource()
  for _, source in ipairs(AH_SOURCES) do
    if source.available() then return true end
  end
  return false
end

-- Common low-level reagents: if none of them has a recent price, the user hasn't scanned lately.
local FRESHNESS_PROBES = { 2589, 2592, 4306, 2447, 765, 2318, 2770, 2835, 3355, 4338 }

-- { tone = "success"|"warning"|"danger", label = "...", days = n|nil, source = name|nil }
function Pricing:Freshness()
  local active
  for _, source in ipairs(AH_SOURCES) do
    if source.available() then active = source.name break end
  end
  if not active then
    return { tone = "danger", label = "No AH addon", detail = "Install Auctionator or TSM to price reagents." }
  end
  if active == "TSM" then
    return { tone = "success", label = "TSM", source = active }
  end
  local newest
  for _, itemID in ipairs(FRESHNESS_PROBES) do
    local days = self:AgeDays(itemID)
    if days and (not newest or days < newest) then newest = days end
  end
  if not newest then
    return { tone = "danger", label = "No recent scan", source = active,
      detail = "Open the Auction House and run a full scan with Auctionator." }
  end
  local label = newest == 0 and "Prices: today" or ("Prices: " .. newest .. "d old")
  local tone = newest <= 1 and "success" or (newest <= 4 and "warning" or "danger")
  return { tone = tone, label = label, days = newest, source = active,
    detail = newest > 1 and "Rescan the Auction House for current prices." or nil }
end

function Pricing:DescribeSources()
  local parts = {}
  for _, source in ipairs(AH_SOURCES) do
    parts[#parts + 1] = source.name .. (source.available() and " (on)" or " (off)")
  end
  return table.concat(parts, ", ")
end
