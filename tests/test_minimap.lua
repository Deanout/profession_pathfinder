Stub.skills = { { name = "Alchemy", rank = 40, max = 75 } }
Boot()
Stub.PriceEverything(PP)

local button = ProfitPathfinderMinimapButton

test("the button exists on the minimap after login", function()
  truthy(button, "button created")
  eq(button:GetParent(), Minimap)
  truthy(button:IsShown(), "shown by default")
end)

test("left-click toggles the Legacy Board, right-click the Route", function()
  Stub.Click(button, "LeftButton")
  Stub.Drain()
  truthy(PP.Window:IsShown())
  eq(PP.Window.current, "legacy")
  Stub.Click(button, "RightButton")
  Stub.Drain()
  eq(PP.Window.current, "route", "right-click switches to the route")
  Stub.Click(button, "RightButton")
  eq(PP.Window:IsShown(), false, "right-click again closes")
  Stub.Click(button, "LeftButton")
  Stub.Click(button, "LeftButton")
  eq(PP.Window:IsShown(), false, "left-click twice closes")
end)

test("tooltip previews the next step once the route is priced", function()
  PP.Window:Open("route")
  Stub.Drain()
  PP.Window:Hide()
  button._scripts.OnEnter(button)
  local text = Stub.TooltipText()
  truthy(text:find("Profit Pathfinder", 1, true))
  truthy(text:find("Legacy Points claimed", 1, true), "claim progress")
  truthy(text:find("Next | ", 1, true), "next craft shown: " .. text)
  button._scripts.OnLeave(button)
end)

test("tooltip still works before any route is priced", function()
  PP.Planner:Invalidate()
  button._scripts.OnEnter(button)
  truthy(Stub.TooltipText():find("Open the window to price your route.", 1, true))
end)

test("dragging moves the button around the edge and saves the angle", function()
  -- Cursor straight above the minimap center -> 90 degrees.
  Stub.cursor = { 1800, 1100 }
  button._scripts.OnDragStart(button)
  button._scripts.OnUpdate(button)
  button._scripts.OnDragStop(button)
  near(PP.db.minimap.angle, 90, 1e-6)
  eq(button._scripts.OnUpdate, nil, "stops following the cursor")
  local p = button._points[#button._points]
  eq(p[2], Minimap)
  near(p[4], 0, 1e-6, "x centered")
  truthy(p[5] > 70, "y above the minimap edge")
end)

test("square minimaps put the button on the edge, not the circle", function()
  local rx, ry = PP.MinimapButton.Offset(45, 70, 70, "ROUND")
  local sx, sy = PP.MinimapButton.Offset(45, 70, 70, "SQUARE")
  near(rx * rx + ry * ry, 80 * 80, 1e-6, "round: on the circle")
  truthy(sx > rx and sy > ry, "square: pushed into the corner")
  truthy(sx <= 80 and sy <= 80, "square: clamped to the edge")
end)

test("/pp minimap hides and shows it, and remembers", function()
  SlashCmdList.PROFITPATHFINDER("minimap")
  eq(button:IsShown(), false)
  eq(PP.db.minimap.hide, true)
  SlashCmdList.PROFITPATHFINDER("minimap")
  eq(button:IsShown(), true)
  eq(PP.db.minimap.hide, false)
end)

test("a LibDataBroker launcher is registered when LDB is loaded", function()
  local objects = {}
  LibStub = function(name, silent)
    if name == "LibDataBroker-1.1" then
      return {
        GetDataObjectByName = function(_, n) return objects[n] end,
        NewDataObject = function(_, n, obj) objects[n] = obj return obj end,
      }
    end
  end
  PP:Fire("LOGIN")
  local obj = truthy(objects.ProfitPathfinder, "launcher registered")
  eq(ProfitPathfinderMinimapButton, button, "a second LOGIN doesn't build another button")
  eq(obj.type, "launcher")
  LibStub = nil
end)
