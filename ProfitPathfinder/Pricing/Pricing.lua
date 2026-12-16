local _, PP = ...

-- Price source adapters, tried in order. Each returns copper or nil.
local Pricing = { sources = {} }
PP.Pricing = Pricing

local CALLER_ID = "ProfitPathfinder"

table.insert(Pricing.sources, {
  name = "TSM",
  available = function() return TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil end,
  get = function(itemID)
    local ok, value = pcall(TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. itemID)
    return ok and value or nil
  end,
})

table.insert(Pricing.sources, {
  name = "Auctionator",
  available = function()
    return Auctionator and Auctionator.API and Auctionator.API.v1
      and Auctionator.API.v1.GetAuctionPriceByItemID ~= nil
  end,
  get = function(itemID)
    local ok, value = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, CALLER_ID, itemID)
    return ok and value or nil
  end,
})

function Pricing:GetPrice(itemID)
  for _, source in ipairs(self.sources) do
    if source.available() then
      local value = source.get(itemID)
      if value and value > 0 then return value, source.name end
    end
  end
  return nil
end

function Pricing:DescribeSources()
  local parts = {}
  for _, source in ipairs(self.sources) do
    parts[#parts + 1] = source.name .. (source.available() and " (on)" or " (off)")
  end
  return table.concat(parts, ", ")
end
