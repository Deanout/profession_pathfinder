local _, PP = ...

-- Checks the recipe data against the game, and learns from what it sees.
--
-- Colors: the profession window shows each known recipe's color at your current skill. That bounds
-- the recipe's thresholds:
--   orange at s: s < yellow            yellow at s: yellow <= s < green
--   green at s:  green <= s < gray     gray at s:   gray <= s
-- Routes then use the data's thresholds, moved (together, if one shift fits) into those bounds.
--
-- Skill-ups: every craft is logged with its color and the model's chance, and whether your skill
-- went up. Data Health compares the two, to check the Classic formula against Forever.
local Verify = {}
PP.Verify = Verify

Verify.COLORS = { "orange", "yellow", "green", "gray" }
local THRESHOLDS = { "yellow", "green", "gray" }

local CLASSIC_KIND = { optimal = "orange", medium = "yellow", easy = "green", trivial = "gray" }
local MODERN_DIFFICULTY = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "gray" }

-- "optimal"/"medium"/"easy"/"trivial" (Classic windows) or 0-3 (C_TradeSkillUI) -> color name.
function Verify.ColorOf(kind)
  if type(kind) == "number" then return MODERN_DIFFICULTY[kind] end
  return CLASSIC_KIND[kind]
end

local function db()
  local d = PP.db.verify
  d.colors = d.colors or {}   -- [spellID] = { lo = {..}, hi = {..}, color, skill, match }
  d.crafts = d.crafts or {}   -- [color] = { tries, ups, expected }
  return d
end

---------------------------------------------------------------------------
-- Thresholds
---------------------------------------------------------------------------
local function base(recipe)
  if not recipe.base then
    recipe.base = { yellow = recipe.yellow, green = recipe.green, gray = recipe.gray }
  end
  return recipe.base
end

-- The color the data predicts at skill s (ignoring learn level).
function Verify.DataColor(recipe, s)
  local b = base(recipe)
  if s < b.yellow then return "orange" end
  if s < b.green then return "yellow" end
  if s < b.gray then return "green" end
  return "gray"
end

local function clamp(v, lo, hi)
  if lo and v < lo then v = lo end
  if hi and v > hi then v = hi end
  return v
end

-- Move the recipe's thresholds into the observed bounds. Prefer one shift for all three (Forever
-- tends to move a recipe's whole band); clamp each one when no single shift fits.
local function apply(recipe, obs)
  local b = base(recipe)
  local dLo, dHi = -math.huge, math.huge
  for _, t in ipairs(THRESHOLDS) do
    if obs.lo[t] then dLo = math.max(dLo, obs.lo[t] - b[t]) end
    if obs.hi[t] then dHi = math.min(dHi, obs.hi[t] - b[t]) end
  end
  local y, g, x
  if dLo <= dHi then
    local d = clamp(0, dLo, dHi)
    y, g, x = b.yellow + d, b.green + d, b.gray + d
  else
    y = clamp(b.yellow, obs.lo.yellow, obs.hi.yellow)
    g = math.max(y, clamp(b.green, obs.lo.green, obs.hi.green))
    x = math.max(g, clamp(b.gray, obs.lo.gray, obs.hi.gray))
  end
  local changed = y ~= recipe.yellow or g ~= recipe.green or x ~= recipe.gray
  recipe.yellow, recipe.green, recipe.gray = y, g, x
  return changed
end

local function bound(obs, color, s)
  local lo, hi = obs.lo, obs.hi
  local function atLeast(t, v) lo[t] = math.max(lo[t] or v, v) end
  local function atMost(t, v) hi[t] = math.min(hi[t] or v, v) end
  if color == "orange" then
    atLeast("yellow", s + 1) atLeast("green", s + 1) atLeast("gray", s + 1)
  elseif color == "yellow" then
    atMost("yellow", s) atLeast("green", s + 1) atLeast("gray", s + 1)
  elseif color == "green" then
    atMost("yellow", s) atMost("green", s) atLeast("gray", s + 1)
  else
    atMost("yellow", s) atMost("green", s) atMost("gray", s)
  end
end

local function consistent(obs)
  for _, t in ipairs(THRESHOLDS) do
    if obs.lo[t] and obs.hi[t] and obs.lo[t] > obs.hi[t] then return false end
  end
  return true
end

-- entries: { { spellID, color }, ... } from one profession window at skill `skill`.
function Verify:Observe(skill, entries)
  if not skill or skill < 1 then return end
  local colors = db().colors
  local changed = false
  for _, e in ipairs(entries) do
    local recipe = e.spellID and PP.Data.Recipes[e.spellID]
    if recipe and e.color then
      local obs = colors[e.spellID] or { lo = {}, hi = {} }
      colors[e.spellID] = obs
      bound(obs, e.color, skill)
      if not consistent(obs) then
        -- The game changed under us (a patch): start over from this sighting.
        obs.lo, obs.hi = {}, {}
        bound(obs, e.color, skill)
      end
      obs.color, obs.skill = e.color, skill
      obs.match = Verify.DataColor(recipe, skill) == e.color
      if apply(recipe, obs) then changed = true end
    end
  end
  if changed then PP:Fire("THRESHOLDS_UPDATED") end
end

-- Apply everything seen so far (on login).
function Verify:ApplyAll()
  for spellID, obs in pairs(db().colors) do
    local recipe = PP.Data.Recipes[spellID]
    if recipe and obs.lo then apply(recipe, obs) end
  end
end

-- { checked = n, differ = { { recipe, color, expected, skill }, ... } } sorted by profession, skill.
function Verify:Summary()
  local out = { checked = 0, differ = {} }
  for spellID, obs in pairs(db().colors) do
    local recipe = PP.Data.Recipes[spellID]
    if recipe and obs.color then
      out.checked = out.checked + 1
      if not obs.match then
        out.differ[#out.differ + 1] = { recipe = recipe, color = obs.color, skill = obs.skill,
          expected = Verify.DataColor(recipe, obs.skill) }
      end
    end
  end
  table.sort(out.differ, function(a, b)
    if a.recipe.prof ~= b.recipe.prof then return a.recipe.prof < b.recipe.prof end
    if a.skill ~= b.skill then return a.skill < b.skill end
    return a.recipe.name < b.recipe.name
  end)
  return out
end

---------------------------------------------------------------------------
-- Skill-up log
---------------------------------------------------------------------------
local pending
local RESOLVE_AFTER = 1.5

local function resolve()
  local p = pending
  if not p then return end
  pending = nil
  PP.State:RefreshSkills()
  local now = PP.State:Skill(p.prof)
  if not now then return end
  local stat = db().crafts[p.color] or { tries = 0, ups = 0, expected = 0 }
  db().crafts[p.color] = stat
  stat.tries = stat.tries + 1
  stat.expected = stat.expected + p.chance
  if now.rank > p.rank then stat.ups = stat.ups + 1 end
end

function Verify:OnCraft(spellID)
  local recipe = PP.Data.Recipes[spellID]
  if not recipe then return end
  resolve() -- a craft still waiting is settled before the next one starts counting
  local skill = PP.State:Skill(recipe.prof)
  if not skill or skill.rank >= (skill.max or 300) then return end -- capped: no point is possible
  local color = PP.SkillUp.Color(recipe, skill.rank, 0)
  if not color then return end
  pending = { prof = recipe.prof, rank = skill.rank, color = color,
    chance = PP.SkillUp.Chance(recipe, skill.rank, 0, PP.SkillUp.Bonus()) }
  local mine = pending
  C_Timer.After(RESOLVE_AFTER, function()
    if pending == mine then resolve() end
  end)
end

-- [color] = { tries, ups, expected } with expected = the model's expected number of skill-ups.
function Verify:CraftStats()
  return db().crafts
end

-- How often each color gave a point, against the model. Returns rows sorted orange..gray:
-- { color, tries, ups, rate, expectedRate }
function Verify:CraftRows()
  local rows = {}
  for _, color in ipairs(Verify.COLORS) do
    local st = db().crafts[color]
    if st and st.tries > 0 then
      rows[#rows + 1] = { color = color, tries = st.tries, ups = st.ups, rate = st.ups / st.tries,
        expectedRate = st.expected / st.tries }
    end
  end
  return rows
end

local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end

-- /pp verify
function Verify:Report()
  local summary = self:Summary()
  if summary.checked == 0 then
    PP:Print("Nothing checked yet. Open a profession window and the recipe colors are compared with the data.")
  elseif #summary.differ == 0 then
    PP:Print("All " .. summary.checked .. " recipes you've opened show the colors the data predicts.")
  else
    PP:Print(#summary.differ .. " of " .. summary.checked .. " recipes show a different color than the data predicts."
      .. " Routes use what the window showed.")
    for i = 1, math.min(8, #summary.differ) do
      local d = summary.differ[i]
      PP:Print("  " .. d.recipe.name .. " at " .. d.skill .. ": " .. d.color .. ", data says " .. d.expected
        .. " (now " .. d.recipe.yellow .. "/" .. d.recipe.green .. "/" .. d.recipe.gray .. ")")
    end
    if #summary.differ > 8 then PP:Print("  and " .. (#summary.differ - 8) .. " more") end
  end
  local rows = self:CraftRows()
  if #rows == 0 then
    PP:Print("No crafts logged yet. Each craft is logged with its color and whether it gave a point.")
  end
  for _, r in ipairs(rows) do
    PP:Print("  " .. r.color .. ": " .. r.ups .. (r.ups == 1 and " point" or " points") .. " from " .. r.tries
      .. (r.tries == 1 and " craft (" or " crafts (") .. pct(r.rate)
      .. "), the model expects " .. pct(r.expectedRate))
  end
end

PP:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  -- Spell IDs can be secret values in combat; crafting never happens there, so skip what we can't read.
  local ok, id = pcall(function()
    if unit ~= "player" then return nil end
    return tonumber(spellID)
  end)
  if ok and id then Verify:OnCraft(id) end
end)

PP:On("DB_READY", function() Verify:ApplyAll() end)
