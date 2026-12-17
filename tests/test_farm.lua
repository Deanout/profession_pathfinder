Stub.skills = { { name = "Skinning", rank = 100, max = 150 } }
Stub.level = 20
Boot()
Stub.PriceEverything(PP)

local WESTFALL, ELWYNN, DUSKWOOD = 1436, 1429, 1431
local LINEN = 2589        -- in the recipe data: priced on the AH
local JUNK = 999001       -- a gray drop, vendor only
local BOUND = 999002      -- a soulbound quest drop with a vendor price
local GREEN = 999003      -- an AH-able green the recipe data doesn't know
Stub.itemInfo[JUNK] = { name = "Broken Tooth", quality = 0, sell = 45 }
Stub.itemInfo[BOUND] = { name = "Gnoll Paw", quality = 1, sell = 10, bind = 1 }
Stub.itemInfo[GREEN] = { name = "Ranger Boots", quality = 2, sell = 200 }
Stub.prices[JUNK], Stub.prices[BOUND], Stub.prices[GREEN] = 5000, 5000, 3000

local spawn = 0
-- Kill one mob, loot it, and spend `seconds` farming (in 10s ticks).
local function farmOne(npcID, name, level, loot, coin, seconds)
  spawn = spawn + 1
  local guid = Stub.MobGUID(npcID, spawn)
  Stub.units.target = { guid = guid, name = name, level = level }
  Stub.FireEvent("PLAYER_TARGET_CHANGED")
  Stub.Kill(guid, name)
  Stub.units.target.dead = true
  Stub.LootCorpse(guid, loot, coin)
  for _ = 1, (seconds or 30) / 10 do
    Stub.now = Stub.now + 10
    Stub.RunTickers()
  end
  Stub.units.target = nil
  return guid
end

local function zone(mapID) return PP.db.farm.zones[mapID] end

local function spotsByMap()
  local out
  PP:RunAsync("test-farm", function()
    PP.Pricing:BeginPass()
    return PP.Farm:Spots(Stub.level)
  end, function(s) out = s end)
  Stub.Drain()
  local byMap = {}
  for _, s in ipairs(truthy(out)) do byMap[s.mapID] = s end
  return out, byMap
end

---------------------------------------------------------------------------
-- Logging
---------------------------------------------------------------------------
test("a kill and its loot are logged per zone and per mob", function()
  Stub.map = WESTFALL
  farmOne(117, "Riverpaw Gnoll", 15, { { LINEN, 2 }, { JUNK, 1 } }, 125)
  local z = truthy(zone(WESTFALL))
  eq(z.kills, 1)
  eq(z.loots, 1, "LOOT_READY twice counts once")
  eq(z.coin, 125)
  eq(z.items[LINEN], 2)
  eq(z.items[JUNK], 1)
  eq(z.mobs[117].kills, 1)
  eq(z.mobs[117].coin, 125)
  eq(z.time, 30, "farming time after the kill")
  eq(PP.db.farm.mobs[117].name, "Riverpaw Gnoll")
  eq(PP.db.farm.mobs[117].min, 15, "level seen on target")
  eq(PP.db.farm.items[JUNK].sell, 45, "item info cached")
end)

test("reopening a corpse doesn't count its loot again", function()
  local guid = farmOne(117, "Riverpaw Gnoll", 16, { { LINEN, 1 } }, 0, 0)
  Stub.LootCorpse(guid, { { LINEN, 1 } }, 0)
  eq(zone(WESTFALL).mobs[117].loots, 2)
  eq(PP.db.farm.mobs[117].max, 16)
end)

test("someone else's kills and corpses don't count", function()
  local before = zone(WESTFALL).kills
  local guid = Stub.MobGUID(117, 9999)
  Stub.Kill(guid, "Riverpaw Gnoll", { tapDenied = true })
  eq(zone(WESTFALL).kills, before, "another player's tag")
  Stub.units.target = nil
end)

test("a death is counted once however it's seen", function()
  local before = zone(WESTFALL).kills
  local guid = Stub.MobGUID(117, 8888)
  Stub.Kill(guid, "Riverpaw Gnoll")
  Stub.FireEvent("UNIT_FLAGS", "target")
  Stub.units.mouseover = Stub.units.target
  Stub.FireEvent("UPDATE_MOUSEOVER_UNIT")
  Stub.LootCorpse(guid, {}, 0)
  eq(zone(WESTFALL).kills, before + 1)
  Stub.units.target, Stub.units.mouseover = nil, nil
end)

test("nameplate deaths and looted corpses count as kills you didn't target", function()
  local before = zone(WESTFALL).kills
  Stub.Kill(Stub.MobGUID(117, 7001), "Riverpaw Gnoll", { unit = "nameplate3" })
  Stub.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate3")
  eq(zone(WESTFALL).kills, before + 1, "nameplate")
  Stub.LootCorpse(Stub.MobGUID(117, 7002), { { LINEN, 1 } }, 50)
  eq(zone(WESTFALL).kills, before + 2, "looted corpse")
  eq(zone(WESTFALL).mobs[117].coin >= 50, true, "its coin counts")
end)

test("no addon file registers the combat log (blocked on this client)", function()
  local toc = assert(io.open("ProfitPathfinder/ProfitPathfinder.toc"))
  for line in toc:lines() do
    local rel = line:match("^([%w_\\]+%.lua)")
    if rel then
      local f = assert(io.open("ProfitPathfinder/" .. (rel:gsub("\\", "/"))))
      local src = f:read("*a")
      f:close()
      eq(src:find("COMBAT_LOG_EVENT", 1, true), nil, rel)
    end
  end
  toc:close()
end)

test("chests, fishing and skinning aren't mob loot", function()
  local z = zone(WESTFALL)
  local loots, coin = z.loots, z.coin
  Stub.LootCorpse("GameObject-0-1-2-3-2843-1", { { LINEN, 3 } }, 300)
  Stub.fishing = true
  Stub.LootCorpse(nil, { { LINEN, 1 } }, 0)
  Stub.fishing = false
  -- Skin a corpse you killed: Activity logs it as skinning instead.
  local guid = farmOne(117, "Riverpaw Gnoll", 15, {}, 0, 0)
  loots = loots + 1
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8613)
  Stub.LootCorpse(guid, { { 2318, 1 } }, 0)
  eq(z.loots, loots)
  eq(z.coin, coin)
  eq(PP.db.activity[WESTFALL].items.skinning[2318], 1, "skinning logged by Activity")
end)

test("time stops counting after a while without kills, or while resting", function()
  local z = zone(WESTFALL)
  local t = z.time
  for _ = 1, 30 do Stub.now = Stub.now + 10 Stub.RunTickers() end
  truthy(z.time - t <= PP.FarmLog.FARM_WINDOW, "at most the farm window")
  t = z.time
  farmOne(117, "Riverpaw Gnoll", 15, {}, 0, 0)
  Stub.resting = true
  Stub.now = Stub.now + 10
  Stub.RunTickers()
  Stub.resting = false
  eq(z.time, t, "resting doesn't count")
end)

test("time in another zone isn't credited to the last kill's zone", function()
  local t = zone(WESTFALL).time
  Stub.map = ELWYNN
  Stub.now = Stub.now + 10
  Stub.RunTickers()
  eq(zone(WESTFALL).time, t)
  eq(zone(ELWYNN), nil)
  Stub.map = WESTFALL
end)

---------------------------------------------------------------------------
-- Engine
---------------------------------------------------------------------------
test("gray items and soulbound drops are worth only their vendor price", function()
  local vendor, best, channel = PP.Farm.ItemValue(JUNK)
  eq(vendor, 45) eq(best, 45) eq(channel, "Vendor")
  vendor, best, channel = PP.Farm.ItemValue(BOUND)
  eq(best, 10) eq(channel, "Vendor")
  vendor, best, channel = PP.Farm.ItemValue(GREEN)
  eq(vendor, 200) eq(best, 2850) eq(channel, "AH")
end)

test("white drops are vendored, except trade goods", function()
  Stub.itemInfo[999010] = { name = "Worn Shortsword", quality = 1, sell = 30 }
  Stub.itemInfo[999011] = { name = "Ruined Leather Scraps", quality = 1, sell = 4, class = 7 }
  Stub.prices[999010], Stub.prices[999011] = 9000, 900
  local _, best, channel = PP.Farm.ItemValue(999010)
  eq(best, 30) eq(channel, "Vendor")
  _, best, channel = PP.Farm.ItemValue(999011)
  eq(best, 855) eq(channel, "AH")
  _, best, channel = PP.Farm.ItemValue(LINEN) -- a recipe reagent the addon knows
  eq(channel, "AH")
end)

test("gray level follows the Classic formula", function()
  eq(PP.Farm.GrayLevel(5), 0)
  eq(PP.Farm.GrayLevel(20), 13)
  eq(PP.Farm.GrayLevel(45), 35)
  eq(PP.Farm.GrayLevel(60), 51)
  eq(PP.Farm.LevelFit(10, 13, 20), "gray")
  eq(PP.Farm.LevelFit(14, 18, 20), "ok")
  eq(PP.Farm.LevelFit(24, 26, 20), "high")
end)

test("gold per hour: coin plus drops over farming time, instant and if sold", function()
  PP.db.farm.zones = {}
  PP.db.activity = {}
  Stub.map = WESTFALL
  for _ = 1, 30 do farmOne(117, "Riverpaw Gnoll", 15, { { GREEN, 1 }, { JUNK, 1 } }, 100, 30) end
  local _, byMap = spotsByMap()
  local s = truthy(byMap[WESTFALL])
  eq(s.kills, 30)
  near(s.hours, 0.25, 1e-9)
  eq(s.coin, 3000)
  eq(s.instant, 3000 + 30 * 200 + 30 * 45)
  eq(s.ifSold, 3000 + 30 * 2850 + 30 * 45)
  near(s.perHour, s.ifSold * 4, 1e-6)
  near(s.killsPerHour, 120, 1e-6)
  eq(s.ah, 30 * 2850)
  eq(s.vendor, 30 * 45)
  eq(s.drops[1].itemID, GREEN, "top drop by value")
  eq(s.proven, true)
  eq(s.min, 15) eq(s.fit, "ok")
  eq(#s.mobs, 1)
  eq(s.mobs[1].name, "Riverpaw Gnoll")
end)

test("unproven spots rank below proven ones, and Best skips them", function()
  Stub.map = DUSKWOOD
  for _ = 1, 3 do farmOne(205, "Nightbane Worgen", 21, { { GREEN, 5 } }, 2000, 30) end
  local spots, byMap = spotsByMap()
  eq(byMap[DUSKWOOD].proven, false)
  truthy(byMap[DUSKWOOD].perHour > byMap[WESTFALL].perHour, "it looks better per hour")
  PP.Farm.Sort(spots, "ifSold")
  eq(spots[1].mapID, WESTFALL, "but proven comes first")
  eq(PP.Farm.Best(spots).mapID, WESTFALL)
end)

---------------------------------------------------------------------------
-- Screen
---------------------------------------------------------------------------
local function shownTexts(root)
  local out = {}
  for _, w in ipairs(Stub.frames) do
    if w._kind == "FontString" and w:IsVisible() and w._text ~= "" then
      local p = w._parent
      while p and p ~= root do p = p._parent end
      if p == root then out[#out + 1] = w._text end
    end
  end
  return table.concat(out, "\n")
end

test("Farm names the best proven spot and lists the rest", function()
  PP.Window:Open("farm")
  Stub.Drain()
  eq(PP.Window.current, "farm")
  local screen = PP.Window.screens.farm
  eq(screen.hero.title._text, "Westfall")
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("Where should I farm for gold?", 1, true), "question in header")
  truthy(text:find("Your farms", 1, true))
  truthy(text:find("Not enough data yet", 1, true))
  truthy(text:find("Duskwood", 1, true), "unproven spot listed")
end)

test("hovering spots builds tooltips, clicking one shows its mob types", function()
  local screen = PP.Window.screens.farm
  local row = screen.zoneRows[1]
  Stub.Hover(row)
  truthy(Stub.TooltipText():find("Top drops", 1, true))
  Stub.Click(row)
  local mob = truthy(screen.mobRows[1])
  truthy(mob:IsShown(), "mob row shown")
  eq(mob.name._text, "Riverpaw Gnoll")
  Stub.Hover(mob)
  Stub.Click(screen.zoneRows[1])
  eq(screen.mobRows[1]:IsShown(), false, "collapses again")
end)

test("instant mode re-ranks by vendor value", function()
  local screen = PP.Window.screens.farm
  Stub.Click(screen.mode.buttons[2])
  eq(PP.charDB.farm.mode, "instant")
  truthy(screen.zoneRows[1].other._text:find("if sold", 1, true), "the other number is labeled")
  Stub.Click(screen.mode.buttons[1])
end)

test("spots outside your level are hidden until you ask for all levels", function()
  Stub.level = 40 -- Westfall and Duskwood are now gray
  local screen = PP.Window.screens.farm
  screen:Refresh()
  Stub.Drain()
  eq(screen.hero.title._text, "No proven farm yet")
  truthy(screen.note._text:find("2 zones are hidden", 1, true))
  Stub.Click(screen.allLevels)
  local text = shownTexts(PP.Window.frame)
  truthy(text:find("Westfall", 1, true))
  truthy(text:find("TOO LOW", 1, true))
  Stub.Click(screen.allLevels)
  Stub.level = 20
end)

test("a kill while the screen is open refreshes it", function()
  local screen = PP.Window.screens.farm
  screen:Refresh()
  Stub.Drain()
  local before = screen.spots[1].kills + (screen.spots[2] and screen.spots[2].kills or 0)
  Stub.map = WESTFALL
  farmOne(117, "Riverpaw Gnoll", 15, {}, 10, 0)
  Stub.Drain()
  local after = screen.spots[1].kills + (screen.spots[2] and screen.spots[2].kills or 0)
  eq(after, before + 1)
end)

test("Data Health reports the farm log", function()
  PP.Window:Open("health")
  Stub.Drain()
  truthy(shownTexts(PP.Window.frame):find("Farm: %d+ kills over"), "farm totals shown")
end)

test("with no data the screen says how to get some", function()
  PP.Window:Open("farm")
  PP.db.farm.zones = {}
  local screen = PP.Window.screens.farm
  screen:Refresh()
  Stub.Drain()
  truthy(screen.empty:IsShown())
  truthy(shownTexts(PP.Window.frame):find("No farming data yet", 1, true))
end)
