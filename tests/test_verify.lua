Stub.skills = { { name = "Tailoring", rank = 40, max = 75 } }
Boot()

-- Bolt of Linen Cloth: data yellow 25, green 37, gray 50. Brown Linen Shirt: 35 / 47 / 60.
local BOLT, SHIRT = 2963, 3915

local function openWindow(rank, rows)
  GetTradeSkillLine = function() return "Tailoring", rank, 75 end
  GetNumTradeSkills = function() return #rows end
  GetTradeSkillInfo = function(i) return rows[i][1], rows[i][2] end
  GetTradeSkillRecipeLink = function() return nil end
  Stub.FireEvent("TRADE_SKILL_UPDATE")
end

test("matching colors change nothing", function()
  openWindow(40, { { "Bolt of Linen Cloth", "easy" }, { "Brown Linen Shirt", "medium" } })
  local s = PP.Verify:Summary()
  eq(s.checked, 2)
  eq(#s.differ, 0)
  local bolt = PP.Data.Recipes[BOLT]
  eq(bolt.yellow, 25) eq(bolt.green, 37) eq(bolt.gray, 50)
end)

test("a different color shifts the recipe's band to fit", function()
  -- At 40 the data says the shirt is yellow; the window shows orange, so yellow is above 40.
  openWindow(40, { { "Brown Linen Shirt", "optimal" } })
  local shirt = PP.Data.Recipes[SHIRT]
  eq(shirt.yellow, 41) eq(shirt.green, 53) eq(shirt.gray, 66)
  eq(shirt.base.yellow, 35, "original data kept")
  local s = PP.Verify:Summary()
  eq(#s.differ, 1)
  eq(s.differ[1].color, "orange")
  eq(s.differ[1].expected, "yellow")
end)

test("later sightings narrow the bounds", function()
  -- Still orange at 44, then yellow at 46: yellow is 45 or 46, the smallest shift is to 45.
  openWindow(44, { { "Brown Linen Shirt", "optimal" } })
  openWindow(46, { { "Brown Linen Shirt", "medium" } })
  local shirt = PP.Data.Recipes[SHIRT]
  eq(shirt.yellow, 45) eq(shirt.gray, 70)
end)

test("a contradiction starts over from the newest sighting", function()
  -- Gray at 50 contradicts "yellow above 44": the game changed, so only this sighting counts.
  openWindow(50, { { "Brown Linen Shirt", "trivial" } })
  local shirt = PP.Data.Recipes[SHIRT]
  truthy(shirt.gray <= 50, "gray at or below 50")
  truthy(shirt.yellow <= shirt.green and shirt.green <= shirt.gray, "ordered")
end)

test("corrections invalidate cached routes and survive a reload", function()
  local fired = false
  PP:On("THRESHOLDS_UPDATED", function() fired = true end)
  openWindow(20, { { "Bolt of Linen Cloth", "medium" } }) -- data says orange below 25
  truthy(fired, "planner told")
  eq(PP.Data.Recipes[BOLT].yellow, 20)
  -- Simulate a fresh load: restore the data, then apply what was saved.
  local bolt = PP.Data.Recipes[BOLT]
  bolt.yellow, bolt.green, bolt.gray = bolt.base.yellow, bolt.base.green, bolt.base.gray
  PP.Verify:ApplyAll()
  eq(bolt.yellow, 20)
end)

test("the modern profession window is read too", function()
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = 30 } end,
    GetAllRecipeIDs = function() return { BOLT, 999999 } end,
    GetRecipeInfo = function(id)
      if id == BOLT then return { recipeID = BOLT, name = "Bolt of Linen Cloth", learned = true, relativeDifficulty = 1 } end
      return { recipeID = id, name = "Unknown", learned = false }
    end,
  }
  Stub.FireEvent("TRADE_SKILL_LIST_UPDATE")
  C_TradeSkillUI = nil
  truthy(PP.State:Knows(BOLT))
  truthy(PP.Verify:Summary().checked >= 2)
end)

test("crafts are logged by color with the model's chance", function()
  PP.db.verify.crafts = {}
  local bolt = PP.Data.Recipes[BOLT]
  bolt.yellow, bolt.green, bolt.gray = 25, 37, 50
  Stub.skills[1].rank = 40 -- green for the bolt: chance (50 - 40) / (50 - 25) = 0.4
  PP.State:RefreshSkills()
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", BOLT)
  Stub.skills[1].rank = 41
  Stub.Drain()
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", BOLT)
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", BOLT) -- settles cast-2 with no point
  Stub.Drain()
  Stub.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "target", "cast-4", BOLT) -- not ours
  Stub.Drain()
  local green = PP.Verify:CraftStats().green
  eq(green.tries, 3)
  eq(green.ups, 1)
  near(green.expected, 0.4 + 0.36 + 0.36, 1e-6)
end)

test("Data Health reports the checks", function()
  local text = ""
  for _, c in ipairs(PP.Window.screens.health.Checks({})) do text = text .. c.title .. "\n" end
  truthy(text:find("Recipe colors", 1, true), text)
  truthy(text:find("Skill-up chances use the Classic formula", 1, true), "under 20 crafts: still the default")
end)

test("/pp verify prints a report", function()
  local lines = {}
  local old = print
  print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
  SlashCmdList.PROFITPATHFINDER("verify")
  print = old
  local text = table.concat(lines, "\n")
  truthy(text:find("differ", 1, true) or text:find("different color", 1, true), text)
  truthy(text:find("green: 1 point from 3 crafts", 1, true), text)
end)
