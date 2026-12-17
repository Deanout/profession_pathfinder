# Profit Pathfinder — product plan

## Positioning

OneForAll already offers a "cheapest route to target skill" helper. It's a list inside a large
all-in-one addon. We win by:
1. **Story-first UX.** Each screen answers one question.
2. **The account-wide Legacy view.** Which unclaimed milestones are cheapest, across all your
   characters?
3. **The Market view.** What makes money at each bracket?

## Scope

| Group | Professions | Leveling (Compare/Route) | Profit (Market) |
|---|---|---|---|
| Legacy crafting | Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring | Yes. Milestones at 150/225/300 | Yes |
| Secondary | Cooking, First Aid, Fishing | Route only. No Legacy value | Yes |
| Gathering | Mining, Herbalism, Skinning | No | Material source: what you'll gather while questing lowers out-of-pocket cost |

**Legacy rule:** 1 point per milestone, paid **once per account**. That makes the key metric
*gold per unclaimed Legacy Point*. A profession whose 150 milestone you already claimed on another
character shows that milestone as "claimed". Its route cost then counts only toward profit or utility.

## Screens (one question each)

1. **Briefing.** "What should I do right now?" *(built; the home screen)*
   - One recommendation, in priority order: scan the AH (no recent prices) → continue your route
     ("Make 14× X, skill 40 → 52") → cheapest unclaimed Legacy Point → with all points claimed, the
     best craft or farm.
   - Cards: Legacy progress, best craft you know right now, best proven farm for your level.
   - Footer: price freshness, linking to Data Health.
2. **Legacy Board.** "Which unclaimed points are cheapest?"
   - A 6×3 grid: profession × milestone (150/225/300).
   - Each cell is *claimed* (with the character who claimed it), *in progress*, or *available*,
     plus its cost.
   - Below the grid: the cheapest unclaimed points first, with gold per point.
3. **Route.** "How do I get from my skill to X?"
   - Segments: recipe, number of crafts, and cost per point. The probability model also produces a
     90%-confidence buffer.
   - One-time costs in their own column: trainer fee, recipe in gold, recipe in **Merchant's Favor**.
   - Money summary: out of pocket, and the result if you sell what you craft ("Profit if you sell +4g:
     spend 5g → sell for 9g", or "Net cost if you sell"), with a spend/sell/net tooltip.
   - Realistic selling: "Sell up to 1 / 2 / 5 / All" of each item on the AH; the rest is vendored.
     With "Sell what I craft" on, the route adds "SELL ON AH" batches (make exactly N of a valuable
     item) and levels on the cheapest recipe in between.
   - The route updates live from skill-up events.
   - You can lock or exclude recipes, and choose "Recipes I know only".
4. **Shopping.** "What do I need to buy, and where?" *(built)*
   - Reagents left to buy, after subtracting bags/bank and expected gathering.
   - Grouped as AH / vendor / craft-it-yourself / covered / unpriced. Intermediates you can craft cheaper
     (bolts) are expanded into raw materials.
   - Gathering card: zone and level range, "questing for 1/2/4/8h", the items you'll likely gather, how
     the estimate was made, a better zone for your level when one exists, or, with no gathering
     skill, how much Herbalism/Mining would cover.
   - Export to an Auctionator shopping list (updates the "Profit Pathfinder" list in place).
5. **Market.** "Which profession pays best at each skill level?" *(built)*
   - Every profession × "by 75/150/225/300": best profit per craft among recipes you could get by then.
     A hero card names the best profession at 300. Clicking a cell opens Profit for that profession.
6. **Profit.** "What can I craft for profit?" *(built)*
   - One profession: a bar chart of best profit per craft by 25-skill bracket, "best at your skill"
     and "next jump at N", then the crafts. Filters: Make now / Learnable / Any skill. Sorted by
     profit, margin or "sells well".
   - Profit after the 5% AH cut. Liquidity signal: TSM region sale rate if TSM is installed, otherwise
     how many days since Auctionator saw it listed.
7. **Data Health.** "Can I trust these numbers?" *(built)*
   - Checks with status, what each means, and the fix: price source + scan age, unpriced items
     (with an Auctionator search button while the AH is open), recipe data vs client build, known
     recipes and estimated learn levels per profession, vendor prices, gathering history.
   - The header's freshness badge links here.
8. **Farm.** "Where should I farm for gold?" *(built)*
   - Gold per hour from killing mobs, measured as you play: per zone and per mob type, from
     looted coin + items valued at AH (after cut) or vendor price, over active time in the zone.
   - Ranked list: "Best farms you've done", plus "Unproven" spots with too little data to trust.
   - Drops: gray and white items count at vendor price, except trade goods (cloth, leather, herbs,
     ore...), which count at their AH price. Green and better use AH price when it beats vendor.
   - Per spot: gold/hour, kills/hour, top drops by value, and how that splits between coin, vendor
     trash and AH items (AH items take time to sell, so show both "instant" and "if sold" gold/hour).
   - Skinning/gathering on the same mobs counts toward the spot. Uses the same per-zone activity
     log as gathering (State/Activity.lua), extended with mob kills, looted coin, and time in combat.
   - Level-aware: hide spots far below your level (gray mobs, low drops) or far above it.
   - As built: zones ranked by gold/hour (click one for its mob types), "If sold" / "Instant" switch,
     "All levels" toggle. Proven = 15 min and 20 kills. Farming time = active time within 2 min of your
     last kill in that zone. Coin = change in your money while a corpse's loot window is open.
     Kills: a mob seen dying as target/mouseover/nameplate without another player's tag, or a corpse
     you loot, counted once each (the combat log is off limits to addons on this client).

Settings live inside the screens where they matter, so there is no settings screen:
- "Working Overtime" rank (0–5). It feeds the skill-up chance.
- "Count bags & gathering" (Route and Shopping), plus questing hours (Shopping).
- "Sell what I craft" (resale value).
- Pattern sources: vendor & Favor patterns, AH patterns.

## In-game touches outside the main window

- A route panel docked beside the profession window (Classic TradeSkillFrame/CraftFrame or the new
  ProfessionsFrame): current step, reagents your bags cover, next steps. Read-only: it anchors to
  Blizzard's frame but never changes it (taint). `/pp overlay` toggles it. *(built)*
- Item tooltip line: "Your Alchemy route needs 14 · have 3", from the cached route only. `/pp tooltip`
  toggles it. *(built)*
- A minimap / data-broker button that shows the next step. *(built)*

## Engine

- **Skill-up chance** (Classic model; confirm in game):
  - orange = 1
  - yellow/green = (gray − skill) / (gray − yellow)
  - gray = 0
  - Working Overtime then multiplies by (1 + bonus) and caps at 1. Whether the bonus is additive or
    multiplicative is to be verified.
- **Solver:** dynamic programming over skill points 1..300. A step's cost is the expected reagent
  cost minus resale value (if enabled), plus one-time unlock costs.
  - Resale is limited: the AH takes `sellLimit` crafts of each recipe, the rest sell at vendor price.
    Ordinary steps are valued at vendor price; a "sell batch" (exactly `sellLimit` crafts of one recipe,
    advancing by their expected skill-ups) is an extra move, used at most once per recipe, and only when
    it beats vendoring by more than a 50s hassle overhead (`Solver.SELL_BATCH_OVERHEAD`).
- **Price of an item:** min(AH, vendor, craft-from-subcomponents).
- **Supply:** bags/bank + expected gathering. The route is solved at market prices, then re-solved
  with each reagent discounted by the share of its need you already cover, so it leans toward what
  you have. Out-of-pocket = patterns + what's still left to buy; market value is shown alongside.
- **Gathering estimate:** until you have history in a zone, it uses GatherMate2's node mix for that
  zone (filtered by your skill) at ~15 nodes/hour (shared 60/40 when you have Herbalism and Mining),
  times a per-node yield. Your own tracked rate (items/hour of active time there) takes over linearly
  over your first hour in the zone. Skinning has no prior; it comes only from history.
- Calculation runs in coroutines spread across frames.

## Data

- Recipe DB: generated from the Forever client's own tables (wago.tools), see CLAUDE.md. Thresholds are
  corrected at runtime from the profession window's colors (`State/Verify.lua`).
- Gathering: node table (skill, items, yields) and Classic zone level ranges, resolved against client
  data at generation time. Node density per zone comes from GatherMate2 at runtime.
- Account-wide save data: price cache, Legacy milestone claims, settings.
- Per-character save data: professions, route progress.

## UI kit (Tailwind-style, in WoW frames)

- **Tokens:** 4px spacing scale, slate neutrals, sky accent, emerald/rose for profit/loss.
  Bundle the Inter font.
- **Components:** Card, Stat, Badge, SortableTable, Tabs, Progress, EmptyState, Toast.
  Rounded corners via 9-slice.
- **Responsive:** resizable window. Under 640px: one column with tabs. Wider: list + detail.
  Respect UI scale. Esc closes.

## Milestones

1. **MVP (built, untested in game):** recipe data for all 8 professions from the Forever client, pricing
   adapters, solver + planner, UI kit, Legacy Board, Route.
2. **Shopping + gathering (built, untested in game):** bags/bank + expected-gathering supply, gathering
   tracker, zone/level suggestions, Auctionator export. Minimap button and broker launcher.
3. **Market, Profit and Data Health (built, untested in game).**
4. **Farm (built, untested in game):** kill/coin/loot logging per zone and mob, gold/hour screen (see screen 8).
5. **Briefing, profession-window panel, item tooltips (built, untested in game).**
6. **Verify against the game (built, untested in game):** every profession window scan compares each
   recipe's color with the data and moves the recipe's thresholds to fit what it saw (one shift for
   the whole band when possible). Crafts are logged by color with the model's chance and whether you
   got a point. `/pp verify` and Data Health report both. Known recipes are also read from the modern
   ProfessionsFrame (`C_TradeSkillUI`).

## Open questions

- In-game check: does Forever change skill-up colors or chances compared with Classic? `/pp verify`
  now answers this from your own windows and crafts.
- Can claimed Legacy milestones be read through an API, or must we track them ourselves?
- Gathering: confirm Classic skill requirements and per-node yields still hold in Forever, and whether
  Forever adds new nodes (unknown GatherMate2 node names are currently ignored).
- Farm: does `GetLootSourceInfo` exist? Without it, loot is matched to your targeted/moused-over corpse or
  your last kill. Are unit GUIDs/death state readable in combat, or "secret"?
- Bank counts: does `GetItemCount(id, true)` include the bank when you're away from it in this client?
