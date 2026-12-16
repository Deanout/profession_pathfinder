local ELWYNN, WESTFALL, STORMWIND = 1429, 1436, 1453
local PEACEBLOOM, SILVERLEAF, EARTHROOT, MAGEROYAL, BRIARTHORN, COPPER_ORE, ROUGH_STONE, TIN_ORE =
  2447, 765, 2449, 785, 2450, 2770, 2835, 2771

Stub.skills = {
  { name = "Alchemy", rank = 40, max = 75 },
  { name = "Herbalism", rank = 60, max = 75 },
  { name = "Mining", rank = 1, max = 75 },
}
Stub.map = ELWYNN
Stub.UseGatherMate({
  ["Herb Gathering"] = { [ELWYNN] = { Peacebloom = 30, Silverleaf = 20, Earthroot = 10, Mageroyal = 5, Briarthorn = 5,
    ["Some New Forever Herb"] = 50 } },
  ["Mining"] = { [ELWYNN] = { ["Copper Vein"] = 20, ["Tin Vein"] = 5 } },
})
Boot()
Stub.PriceEverything(PP)

test("gathering skills are scanned alongside professions", function()
  eq(PP.Activity:GatherSkills().herbalism, 60)
  eq(PP.Activity:GatherSkills().mining, 1)
  eq(PP.Activity:GatherSkills().skinning, nil)
end)

test("prior rates follow node mix, your skill, and the shared pace", function()
  local rates = PP.Gathering:PriorRates(ELWYNN, PP.Activity:GatherSkills())
  local pace = PP.Gathering.NODES_PER_HOUR * PP.Gathering.SHARED_PACE -- herbalism and mining
  -- Herbs you can pick at 60: Peacebloom, Silverleaf, Earthroot, Mageroyal (65 nodes). Briarthorn
  -- needs 70; unknown Forever nodes are ignored.
  near(rates[PEACEBLOOM], pace * 30 / 65 * 1.7, 1e-9)
  near(rates[MAGEROYAL], pace * 5 / 65 * 1.7, 1e-9)
  eq(rates[BRIARTHORN], nil, "skill too low")
  -- Mining 1: copper only.
  near(rates[COPPER_ORE], pace * 1.8, 1e-9)
  near(rates[ROUGH_STONE], pace * 0.6, 1e-9)
  eq(rates[TIN_ORE], nil)
end)

test("zones without GatherMate2 data have no prior", function()
  eq(next(PP.Gathering:PriorRates(WESTFALL, PP.Activity:GatherSkills())), nil)
end)

test("a gathering cast followed by loot is recorded for the zone", function()
  Stub.Gather(2366, { { PEACEBLOOM, 2 } })
  local zone = PP.db.activity[ELWYNN]
  eq(zone.nodes.herbalism, 1)
  eq(zone.items.herbalism[PEACEBLOOM], 2)
end)

test("loot without a gathering cast, or too long after it, is ignored", function()
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 133) -- Fireball, then a mob's loot
  Stub.loot = { { PEACEBLOOM, 5 } }
  Stub.FireEvent("LOOT_READY")
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  Stub.now = Stub.now + 10
  Stub.FireEvent("LOOT_READY")
  Stub.loot = {}
  eq(PP.db.activity[ELWYNN].items.herbalism[PEACEBLOOM], 2, "unchanged")
end)

test("time counts out in the world, not while resting or AFK", function()
  Stub.resting = true
  Stub.RunTickers(6)
  eq(PP.db.activity[ELWYNN].time.herbalism, nil)
  Stub.resting, Stub.afk = false, true
  Stub.RunTickers(6)
  eq(PP.db.activity[ELWYNN].time.herbalism, nil)
  Stub.afk = false
  Stub.RunTickers(6)
  eq(PP.db.activity[ELWYNN].time.herbalism, 60)
  eq(PP.db.activity[ELWYNN].time.mining, 60)
  eq(PP.charDB.lastZone, ELWYNN, "remembers the questing zone")
end)

test("your own history takes over after an hour in the zone", function()
  local zone = PP.db.activity[ELWYNN]
  zone.time.herbalism, zone.items.herbalism = 3600, { [PEACEBLOOM] = 20 }
  local rates = PP.Gathering:Rates(ELWYNN)
  near(rates[PEACEBLOOM], 20, 1e-9, "observed rate only")
  eq(rates[SILVERLEAF], nil, "prior gone for herbs at full weight")
  truthy(rates[COPPER_ORE] > 0, "mining still uses the prior")
  -- Half an hour: half history, half prior.
  zone.time.herbalism = 1800
  local prior = PP.Gathering:PriorRates(ELWYNN, PP.Activity:GatherSkills())[PEACEBLOOM]
  near(PP.Gathering:Rates(ELWYNN)[PEACEBLOOM], 0.5 * prior + 0.5 * 40, 1e-9)
end)

test("expected gathering scales with hours", function()
  local one = PP.Gathering:Expected(ELWYNN, 1)
  local four = PP.Gathering:Expected(ELWYNN, 4)
  truthy(four[COPPER_ORE] >= one[COPPER_ORE] * 3, "more hours, more ore")
end)

test("in town, gathering plans for the last questing zone", function()
  Stub.map = STORMWIND
  eq(PP.Gathering:PlanningZone(), ELWYNN)
  Stub.map = ELWYNN
end)

test("zones are suggested by level and by what the route needs", function()
  local ranked = PP.Gathering:ZonesForLevel(8, { [PEACEBLOOM] = 50 }, 2)
  eq(ranked[1] and ranked[1].mapID, ELWYNN)
  eq(#PP.Gathering:ZonesForLevel(40, { [PEACEBLOOM] = 50 }, 2), 0, "Elwynn is out of range at 40")
end)

test("bags and gathering lower the out-of-pocket cost, not the market value", function()
  PP.db.settings.useSupply = false
  PP.Planner:Invalidate()
  local plain = SolveNow(171, 40, 150)
  eq(plain.spend, plain.market, "without supply, you pay market")
  eq(plain.supply, nil)

  PP.db.settings.useSupply = true
  for itemID in pairs(plain.needs) do Stub.bags[itemID] = 1000 end
  local opts = PP.Solver:DefaultOptions()
  local covered
  PP:RunAsync("t", function()
    PP.Pricing:BeginPass()
    return PP.Planner:SolveWithSupply(171, 40, 150, opts)
  end, function(p) covered = p end)
  Stub.Drain()
  truthy(covered.supply, "supply attached")
  truthy(covered.spend < plain.spend, "bags cover reagents")
  eq(covered.spend, covered.unlockCost, "everything covered: only patterns cost gold")
  Stub.bags = {}
end)

test("the supply pass never makes a route more expensive", function()
  Stub.bags[PEACEBLOOM] = 30
  local opts = PP.Solver:DefaultOptions()
  local first, best
  PP:RunAsync("t", function()
    PP.Pricing:BeginPass()
    first = PP.Solver:Solve(171, 40, 150, opts)
    return PP.Planner:SolveWithSupply(171, 40, 150, opts)
  end, function(p) best = p end)
  Stub.Drain()
  truthy(best.spend <= first.spend)
  Stub.bags = {}
end)
