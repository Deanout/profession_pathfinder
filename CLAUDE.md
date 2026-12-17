# Profit Pathfinder — project reference

A WoW Forever addon. It uses Auctionator/TSM auction data to answer two questions:
1. Which **Legacy-Point professions** are cheapest to level, and by which route?
2. Which crafts are **most profitable** at each skill threshold?

**UX comes first.** Each screen answers one player question (a story), not a feature.
See `docs/PLAN.md`.

## Game install (Windows side)

- Windows path: `A:\World of Warcraft\_forever_`
- Same path from WSL: `/mnt/a/World of Warcraft/_forever_`
- AddOns folder: `A:\World of Warcraft\_forever_\Interface\AddOns`
- SavedVariables: `A:\World of Warcraft\_forever_\WTF\Account\<ACCOUNT>\SavedVariables`
- Client: product `wowf`, build **1.60.1.71427** (from `A:\World of Warcraft\.build.info`)

## TOC facts for WoW Forever

- `## Interface: 16001`
- `## AllowLoadGameType: camelot` — WoW Forever's game type. Other Forever addons use it
  (e.g. ForeverFishing).
- The client runs on the modern (12.x-era) engine. **Never register `COMBAT_LOG_EVENT_UNFILTERED`**: it
  raises "blocked from an action only available to the Blizzard UI", and `pcall` doesn't prevent it.
  Kills are detected from unit deaths (target/mouseover/nameplate) and looted corpses instead. A test enforces this.
  Unit values (GUIDs, health) may be "secret" in combat, so wrap unit reads in `pcall`.

## Code layout (load order is the .toc order)

```
ProfitPathfinder/
  Core.lua             namespace, PP:On/Fire messages, PP:RegisterEvent, saved vars, PP:RunAsync jobs, /pp
  Data/*.lua           GENERATED (Professions, Recipes, Items) + Index.lua (hand-written lookups)
  Pricing/Pricing.lua  TSM -> Auctionator -> vendor -> crafted-from-reagents; sale value; freshness
  State/               Legacy claims (account), character skills/known recipes, merchant + trainer capture,
                       Verify (recipe colors seen in game correct thresholds; skill-up log),
                       Activity (per-zone gathering time/nodes/items), Farm (mob kills/coin/loot per zone)
  Engine/              SkillUp (chance model), Solver (DP route), Planner (cache + async batches, supply
                       two-pass, CurrentRoute), Gathering (expected gathering), Supply (bags + gathering),
                       Profit (per-craft profit, best-by-skill, jumps), Farm (gold/hour spots)
  UI/Kit/              Theme tokens + components (RoundRect, Card, Button, Badge, Stat, Toggle, ...)
  UI/Window.lua        shell: sidebar or compact tabs, header shows the screen's question
  UI/RouteOverlay.lua  route panel beside the profession window;  UI/Tooltip.lua  "route needs N" on items
  UI/Screens/          one file per screen; each registers { id, label, glyph, question, Create, OnShow, Layout, Refresh }
tools/build_data.py    regenerate Data/ from wago.tools DB2 exports for a client build
tools/make_media.py    regenerate Media/*.tga (rounded corners, icon mask)
```

- Long work goes through `PP.Planner:Request` / `PP:RunAsync` and calls `PP:Yield()`, so the game never hitches.
- UI never hard-codes colors or sizes. Use `PP.Theme` tokens.
- UI style, so screens read as one app:
  - Only the Briefing uses the accent `Kit.Callout`; other screens summarize with a neutral one.
  - Labels and section headings are sentence case (`Kit.SectionLabel`). Only badges are ALL CAPS.
  - Buttons are plain verbs ("Open route", "View crafts"), with no trailing arrows. "→" means a skill range only.
  - Write sentences, not "·"-chained facts. Say "about" instead of "≈".
  - Use `Kit.NO_PRICE_SOURCE` for the missing-AH-addon state.
  - Screens declare `icon` (a game icon path, glyph fallback), `group` ("Leveling" / "Gold") or `pinned`.
- Fonts: Inter (OFL), bundled in `Media/Fonts`. Glyphs known to exist: — → × · ✓ ✗ ≈ ⌄ › ⚠ ★ ↑ ◇ ◆ ● ○ …. Check the font before
  using other symbols.

## Game data

- wago.tools exports the Forever client's DB2 tables (product `wowf`). Regenerate after a patch with
  `python3 -I tools/build_data.py --build <version>`. The live version is in `A:\World of Warcraft\.build.info`.
- Thresholds come from SkillLineAbility: `TrivialSkillLineRankLow` = yellow, `TrivialSkillLineRankHigh` = gray,
  green = midpoint.
- Learn level: recipe items carry `RequiredSkillRank`. Trainer learn levels are server-side, so they're estimated as
  `yellow - min(20, gray - yellow)` (this matches the client's item-taught recipes) and replaced by real values
  when the player opens a trainer (`PP.db.trainer`).
- Recipe items are classified by `recipeKind`: white Classic pattern = `vendor` (gold `recipeCost` = BuyPrice),
  white Forever pattern (item ID >= 200000) = `favor` (Merchant's Favor), green+ = `drop` (AH only).
  Forever moved most recipes above ~200 onto patterns, so routes depend on these.
- Not modeled yet: required tools/objects (anvil, rods), Merchant's Favor amounts and reputation requirements
  (server-side vendor lists).

## Testing

- `python3 tests/run.py [filter]` runs the Lua tests headless under Lua 5.1, the same version WoW uses, via
  `lupa` (installed in the user site-packages, so no `-I`).
- `tests/wow_stub.lua` stubs the WoW API. Widgets accept any Capitalized method call; plain fields stay nil.
  Use `Stub.FireEvent`, `Stub.Drain` (timers + OnUpdate jobs), `Stub.Click`, `Stub.Hover`, `Stub.PriceEverything`,
  and for farming `Stub.Kill`, `Stub.LootCorpse`, `Stub.MobGUID`, `Stub.units`, `Stub.itemInfo`.
- Each `tests/test_*.lua` gets a fresh Lua state with the addon loaded in .toc order. Helpers: `test`, `eq`,
  `near`, `truthy`, `Boot`, `SolveNow`.
- Run the tests before every deploy. In game, check with `/pp`, `/pp status`, `/pp verify` and `/console scriptErrors 1`.

## Dev loop

- Source lives in `ProfitPathfinder/`. Edit it here, never in the game folder.
- `scripts/deploy.sh` copies the source into the AddOns folder.
- `scripts/deploy.sh --watch` copies again on every change. Then type `/reload` in game.
- Changes to the `.toc` file, or adding new files, need a full client restart, not just `/reload`.
- Windows can't follow WSL symlinks into ext4, so we copy instead of symlinking.

## Domain rules (verified Dec 2026; recheck after each patch)

- Legacy Points come only from the six **crafting** professions: Alchemy, Blacksmithing,
  Enchanting, Engineering, Leatherworking, Tailoring.
  - 1 point each at skill 150, 225 and 300, so 3 per profession and 18 in total.
  - Each milestone pays **once per account**. Alts get nothing for repeating it.
- Gathering (Mining, Herbalism, Skinning) and secondary skills (Cooking, First Aid, Fishing) give
  **no** Legacy Points. Secondaries still count for profit.
- Skill cap is 300.
- Merchant's Favor is a currency earned from Waylaid Crates. It buys many new recipes.
  A recipe's cost can be gold **or** Favor.
- The Legacy talent "Working Overtime" adds +4–20% skill-up chance. The solver must take this
  as a parameter.

## Integrations

- Auctionator: `Auctionator.API.v1.GetAuctionPriceByItemID(callerID, itemID)` returns copper or nil.
- TSM: `TSM_API.GetCustomPriceValue(priceString, "i:<itemID>")`. TSM is not installed yet.
- Both are `OptionalDeps`. The addon must work with either one, both, or neither (vendor prices only).

## Data sources for Forever recipes (the client has ~900 new recipes)

- ProfessionDB / LibProfessionDB (MIT, by Pimptasty). OneForAll embeds an excerpt of it.
  This is our preferred source.
- Reference sites: wowcalc.net/en/forever, wowhandbook.com, wowforever.wiki.fextralife.com.
- OneForAll (GPL-3.0) has a similar Skill-Up Helper. Do **not** copy its code. That would force
  this addon under GPL.
