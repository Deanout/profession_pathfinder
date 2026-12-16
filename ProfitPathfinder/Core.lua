local ADDON, PP = ...
_G.ProfitPathfinder = PP

PP.name = ADDON
PP.version = C_AddOns and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"

local ACCENT = "|cff38bdf8" -- sky-400

function PP:Print(...)
  print(ACCENT .. "Profit Pathfinder|r:", ...)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    ProfitPathfinderDB = ProfitPathfinderDB or {}
    ProfitPathfinderCharDB = ProfitPathfinderCharDB or {}
    PP.db, PP.charDB = ProfitPathfinderDB, ProfitPathfinderCharDB
  elseif event == "PLAYER_LOGIN" then
    PP:Print("v" .. PP.version .. " loaded. Type /pp for status.")
  end
end)

SLASH_PROFITPATHFINDER1 = "/pp"
SLASH_PROFITPATHFINDER2 = "/pathfinder"
SlashCmdList.PROFITPATHFINDER = function()
  PP:Print("Price sources: " .. PP.Pricing:DescribeSources())
  -- Smoke test: Linen Cloth (2589).
  local copper, source = PP.Pricing:GetPrice(2589)
  PP:Print("Linen Cloth: " .. (copper and GetCoinTextureString(copper) or "no price") ..
    (source and (" (" .. source .. ")") or ""))
end
