-- Test helpers. PP_TEST is the addon namespace (the `...` table every addon file received).
PP = PP_TEST
local results = {}

function TestResults() return results end

function test(name, fn)
  Stub.errors = {}
  local ok, err = xpcall(fn, debug.traceback)
  if ok and #Stub.errors > 0 then
    ok, err = false, "error handler caught: " .. table.concat(Stub.errors, "\n")
  end
  table.insert(results, { name = name, ok = ok, err = err })
end

function eq(actual, expected, msg)
  if actual ~= expected then
    error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function near(actual, expected, tolerance, msg)
  if math.abs(actual - expected) > (tolerance or 1e-9) then
    error((msg and (msg .. ": ") or "") .. "expected ~" .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function truthy(v, msg)
  if not v then error(msg or "expected a truthy value", 2) end
  return v
end

-- Simulate logging in: saved variables load, then the player enters the world.
function Boot()
  Stub.FireEvent("ADDON_LOADED", "ProfitPathfinder")
  Stub.FireEvent("PLAYER_LOGIN")
  Stub.Drain()
end

-- Solve synchronously (the solver yields, so run it as an async job and drain).
function SolveNow(profID, from, target, overrides)
  local plan
  PP:RunAsync("test-solve", function()
    PP.Pricing:BeginPass()
    local opts = PP.Solver:DefaultOptions()
    for k, v in pairs(overrides or {}) do opts[k] = v end
    return PP.Solver:Solve(profID, from, target, opts)
  end, function(result) plan = result end)
  Stub.Drain()
  return truthy(plan, "solve did not finish")
end
