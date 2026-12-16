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
