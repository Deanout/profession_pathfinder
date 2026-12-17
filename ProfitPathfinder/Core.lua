local ADDON, PP = ...
_G.ProfitPathfinder = PP

PP.name = ADDON
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
PP.version = (GetMeta and GetMeta(ADDON, "Version")) or "dev"

---------------------------------------------------------------------------
-- Messaging: internal callbacks (PP:On / PP:Fire) and WoW events.
---------------------------------------------------------------------------
local callbacks = {}

function PP:On(message, fn)
  callbacks[message] = callbacks[message] or {}
  table.insert(callbacks[message], fn)
end

function PP:Fire(message, ...)
  local list = callbacks[message]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end

local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

function PP:RegisterEvent(event, fn)
  if not eventHandlers[event] then
    eventHandlers[event] = {}
    -- Some events don't exist on every client; never fail to load because of one.
    pcall(eventFrame.RegisterEvent, eventFrame, event)
  end
  table.insert(eventHandlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(eventHandlers[event]) do
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end)

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------
local ACCOUNT_DEFAULTS = {
  settings = {
    countResale = false,         -- subtract crafted output's AH value from route cost
    sellLimit = 2,               -- crafts of each recipe the AH realistically takes (0 = no limit)
    overlay = true,              -- route panel next to the profession window
    tooltip = true,              -- "your route needs N" on item tooltips
    onlyKnown = false,           -- route only through recipes this character knows
    vendorRecipes = true,        -- allow patterns sold by vendors (gold or Merchant's Favor)
    includeBuyableRecipes = false, -- allow drop recipes bought on the AH
    workingOvertime = 0,         -- Legacy talent rank 0-5 (+4% skill-up chance per rank)
    useSupply = true,            -- count bags/bank and expected gathering toward routes
    gatherHours = 2,             -- hours of questing to expect gathering from
    excluded = {},               -- [spellID] = true
  },
  legacy = {},      -- [profID] = { [150] = { by = "Name-Realm", at = time(), manual = bool } }
  vendor = {},      -- [itemID] = copper per unit, seen at a merchant
  trainer = {},     -- [spellID] = { learn = skill, cost = copper }, seen at a trainer
  verify = {},      -- recipe colors seen in the profession window, and the skill-up log (State/Verify.lua)
  activity = {},    -- [uiMapID] = gathering time/nodes/items (State/Activity.lua)
  farm = { zones = {}, mobs = {}, items = {} }, -- mob kills, coin and loot per zone (State/Farm.lua)
  characters = {},  -- ["Name-Realm"] = { class, skills = { [profID] = { rank, max } }, known = { [spellID] = true } }
  window = {},
  minimap = { angle = 200, hide = false },
}

local CHAR_DEFAULTS = {
  route = {},       -- { prof = profID, target = 150 }
  lastZone = nil,   -- last questing zone (uiMapID), for gathering estimates while in town
}

local function applyDefaults(db, defaults)
  for k, v in pairs(defaults) do
    if db[k] == nil then
      db[k] = type(v) == "table" and applyDefaults({}, v) or v
    elseif type(v) == "table" and type(db[k]) == "table" then
      applyDefaults(db[k], v)
    end
  end
  return db
end

---------------------------------------------------------------------------
-- Async jobs: long calculations run as coroutines with a per-frame budget.
---------------------------------------------------------------------------
local jobs, jobOrder = {}, {}
local runner = CreateFrame("Frame")
runner:Hide()
local FRAME_BUDGET_MS = 6

-- Start (or restart) the job `key`. fn runs inside a coroutine and may call PP:Yield().
-- onDone(result) is called when it returns; a restarted job's old onDone is dropped.
function PP:RunAsync(key, fn, onDone)
  if not jobs[key] then table.insert(jobOrder, key) end
  jobs[key] = { co = coroutine.create(fn), done = onDone }
  runner:Show()
end

function PP:CancelAsync(key)
  jobs[key] = nil
end

local yieldCounter = 0
-- Cheap to call often: only actually yields every `every` calls (default 50).
function PP:Yield(every)
  yieldCounter = yieldCounter + 1
  if yieldCounter >= (every or 50) and coroutine.running() then
    yieldCounter = 0
    coroutine.yield()
  end
end

runner:SetScript("OnUpdate", function(self)
  local deadline = debugprofilestop() + FRAME_BUDGET_MS
  local finished = {}
  local i = 1
  while i <= #jobOrder do
    local key = jobOrder[i]
    local job = jobs[key]
    if not job then
      table.remove(jobOrder, i)
    else
      while debugprofilestop() < deadline and coroutine.status(job.co) ~= "dead" do
        local ok, result = coroutine.resume(job.co)
        if not ok then
          geterrorhandler()(result)
          break
        elseif coroutine.status(job.co) == "dead" then
          table.insert(finished, { job = job, result = result })
        end
      end
      if coroutine.status(job.co) == "dead" then
        if jobs[key] == job then jobs[key] = nil end
        table.remove(jobOrder, i)
      else
        i = i + 1
      end
    end
    if debugprofilestop() >= deadline then break end
  end
  if #jobOrder == 0 then self:Hide() end
  for _, f in ipairs(finished) do
    if f.job.done then
      local ok, err = pcall(f.job.done, f.result)
      if not ok then geterrorhandler()(err) end
    end
  end
end)

---------------------------------------------------------------------------
-- Formatting helpers
---------------------------------------------------------------------------
local GOLD, SILVER, COPPER = "|cfffbbf24", "|cffcbd5e1", "|cfffb923c"

-- 123456 -> "12g 34s" (drops copper above 10g, drops zero parts).
function PP.FormatMoney(copper, opts)
  if not copper then return "—" end
  local negative = copper < 0
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = (g >= 1000 and BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g) .. GOLD .. "g|r" end
  if s > 0 and g < 1000 then parts[#parts + 1] = s .. SILVER .. "s|r" end
  if c > 0 and g < 10 and not (opts and opts.noCopper) then parts[#parts + 1] = c .. COPPER .. "c|r" end
  if #parts == 0 then parts[1] = "0" .. COPPER .. "c|r" end
  local text = (negative and "-" or "") .. table.concat(parts, " ")
  if opts and opts.plain then text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  return text
end

function PP.CharacterKey()
  return UnitName("player") .. "-" .. (GetRealmName() or "")
end

function PP:Print(...)
  print("|cff38bdf8Profit Pathfinder|r:", ...)
end

---------------------------------------------------------------------------
-- Boot
---------------------------------------------------------------------------
PP:RegisterEvent("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  ProfitPathfinderDB = applyDefaults(ProfitPathfinderDB or {}, ACCOUNT_DEFAULTS)
  ProfitPathfinderCharDB = applyDefaults(ProfitPathfinderCharDB or {}, CHAR_DEFAULTS)
  PP.db, PP.charDB = ProfitPathfinderDB, ProfitPathfinderCharDB
  PP:Fire("DB_READY")
end)

PP:RegisterEvent("PLAYER_LOGIN", function()
  PP:Fire("LOGIN")
end)

function PP:Toggle(screen, args)
  if not PP.Window then return end
  if PP.Window:IsShown() and not screen then PP.Window:Hide() else PP.Window:Open(screen, args) end
end

-- Addon compartment (minimap addon menu) on clients that have one.
function ProfitPathfinder_OnCompartmentClick()
  PP:Toggle()
end

SLASH_PROFITPATHFINDER1 = "/pp"
SLASH_PROFITPATHFINDER2 = "/pathfinder"
SlashCmdList.PROFITPATHFINDER = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "status" then
    PP:Print("v" .. PP.version .. ", data build " .. (PP.Data.build or "?"))
    PP:Print("Price sources: " .. PP.Pricing:DescribeSources())
    local status = PP.Pricing:Freshness()
    PP:Print("Price data: " .. status.label)
  elseif msg == "route" then
    PP:Toggle("route")
  elseif msg == "minimap" then
    local hide = not PP.db.minimap.hide
    PP.MinimapButton:SetHidden(hide)
    PP:Print(hide and "Minimap button hidden. /pp minimap to show it again." or "Minimap button shown.")
  elseif msg == "overlay" then
    PP.RouteOverlay:Toggle()
  elseif msg == "tooltip" then
    PP.Tooltip:Toggle()
  elseif msg == "verify" then
    PP.Verify:Report()
  elseif msg == "help" then
    PP:Print("/pp: open or close the window")
    PP:Print("/pp route: open your route")
    PP:Print("/pp status: price sources and data version")
    PP:Print("/pp verify: compare recipe colors and skill-ups with the data")
    PP:Print("/pp minimap: show or hide the minimap button")
    PP:Print("/pp overlay: show or hide the route panel by the profession window")
    PP:Print("/pp tooltip: show or hide route needs on item tooltips")
  else
    PP:Toggle()
  end
end
