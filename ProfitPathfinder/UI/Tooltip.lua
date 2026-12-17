local _, PP = ...

-- One line on item tooltips: how many of this item your current route needs, and how many you have.
-- Reads the already-planned route only (never solves from a tooltip).
local Tooltip = {}
PP.Tooltip = Tooltip

local function enabled() return PP.db and PP.db.settings.tooltip ~= false end

-- The text to add for an item, or nil. Returns left, right.
function Tooltip.Line(itemID)
  if not itemID or not enabled() or not PP.Planner then return nil end
  local profID, from, target = PP.Planner:CurrentRoute()
  local plan = PP.Planner:Cached(profID, from, target)
  local need = plan and not plan.gapAt and plan.needs and plan.needs[itemID]
  if not need or need <= 0 then return nil end
  local have = GetItemCount(itemID, true) or 0
  local left = "Your " .. plan.prof.name .. " route needs " .. need
  local right = have >= need and ("|cff34d399have " .. have .. "|r") or ("have " .. have)
  return left, right
end

function Tooltip.Add(tooltip, itemID)
  local ok, left, right = pcall(Tooltip.Line, itemID)
  if not ok or not left then return end
  tooltip:AddDoubleLine(left, right, 0.22, 0.74, 0.97, 0.8, 0.8, 0.8)
end

local function itemIDFromLink(link)
  return link and tonumber(link:match("item:(%d+)"))
end

-- Modern clients: TooltipDataProcessor. Older: OnTooltipSetItem on the common tooltips.
function Tooltip:Install()
  if self.installed then return end
  self.installed = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip == GameTooltip or tooltip == ItemRefTooltip then
        Tooltip.Add(tooltip, data and data.id)
      end
    end)
    return
  end
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tt and tt.HookScript then
      tt:HookScript("OnTooltipSetItem", function(self)
        local _, link = self:GetItem()
        Tooltip.Add(self, itemIDFromLink(link))
      end)
    end
  end
end

function Tooltip:Toggle()
  PP.db.settings.tooltip = not enabled()
  PP:Print("Route needs on item tooltips " .. (enabled() and "on." or "off."))
end

PP:On("LOGIN", function() Tooltip:Install() end)
