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
| Gathering | Mining, Herbalism, Skinning | No | As a material source only (self-gathered materials can cost 0) |

**Legacy rule:** 1 point per milestone, paid **once per account**. That makes the key metric
*gold per unclaimed Legacy Point*. A profession whose 150 milestone you already claimed on another
character shows that milestone as "claimed". Its route cost then counts only toward profit or utility.

## Screens (one question each)

1. **Briefing.** "What should I do right now?"
   - One recommendation, e.g. "Alchemy 1→150: ~38g, 1 unclaimed point".
   - A data-freshness badge.
   - A "Continue route" card.
2. **Legacy Board.** "Which unclaimed points are cheapest?"
   - A 6×3 grid: profession × milestone (150/225/300).
   - Each cell is *claimed* (with the character who claimed it), *in progress*, or *available*,
     plus its cost.
   - Below the grid: the cheapest unclaimed points first, with gold per point.
3. **Route.** "How do I get from my skill to X?"
   - Segments: recipe, number of crafts, and cost per point. The probability model also produces a
     90%-confidence buffer.
   - One-time costs in their own column: trainer fee, recipe in gold, recipe in **Merchant's Favor**.
   - The route updates live from skill-up events.
   - You can lock or exclude recipes, and choose "Recipes I know only".
4. **Shopping.** "What do I buy, and where?"
   - Reagents left to buy, after subtracting bags and bank.
   - Grouped as AH / vendor / gather / Favor.
   - Export to an Auctionator shopping list.
5. **Market.** "What can I make money on at this skill?"
   - Bracket filter.
   - Profit after AH cut. Liquidity signal from TSM sale rate if TSM is installed, otherwise from
     Auctionator's price history.
6. **Data Health.** "Can I trust these numbers?"
   - Source order, scan age, list of unpriced items, and an "Auctionator search these" button.
   - Warning badges in the other screens link here.

Settings live inside the screens where they matter, so there is no settings screen:
- "Working Overtime" rank (0–5). It feeds the skill-up chance.
- "Count gathered materials as free."
- "Count resale value."

## In-game touches outside the main window

- A route overlay on the profession window.
- Item tooltip line: "Your route needs N".
- A minimap / data-broker button that shows the next step.

## Engine

- **Skill-up chance** (Classic model; confirm in game):
  - orange = 1
  - yellow/green = (gray − skill) / (gray − yellow)
  - gray = 0
  - Working Overtime then multiplies by (1 + bonus) and caps at 1. Whether the bonus is additive or
    multiplicative is to be verified.
- **Solver:** dynamic programming over skill points 1..300. A step's cost is the expected reagent
  cost minus resale value (if enabled), plus one-time unlock costs.
- **Price of an item:** min(AH, vendor, craft-from-subcomponents, 0 if self-gathered and enabled).
- Calculation runs in coroutines spread across frames.

## Data

- Recipe DB: Forever has about 900 new recipes, so Classic data is not enough. Plan:
  1. Generate `Data/Recipes.lua` from ProfessionDB/LibProfessionDB (MIT). Contents: spellID, item,
     reagents, and the orange/yellow/green/gray thresholds.
  2. Check the data in game: scan the trade skill window, and diff it against the DB with a
     `/pp verify` command.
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
2. Shopping (bags/bank subtraction, Auctionator shopping-list export), live route progress polish.
3. Market and Data Health.
4. Briefing, profession-window overlay, tooltips, minimap button.

## Open questions

- In-game check: does Forever change skill-up colors or chances compared with Classic?
- Can claimed Legacy milestones be read through an API, or must we track them ourselves?
- Where is the ProfessionDB/LibProfessionDB source repo, and is its license MIT throughout?
