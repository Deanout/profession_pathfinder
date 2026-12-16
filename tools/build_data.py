#!/usr/bin/env python3
"""Generate ProfitPathfinder/Data/*.lua from WoW Forever client tables (wago.tools DB2 exports).

Usage:  python3 -I tools/build_data.py [--build 1.60.1.71427] [--refresh]

Downloads go to tools/.cache/wago/<build>/ (gitignored). The CSVs are only parsed as data.
"""
import argparse
import csv
import json
import os
import sys
import urllib.request
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "ProfitPathfinder", "Data")
DEFAULT_BUILD = "1.60.1.71427"
TABLES = ["SkillLine", "SkillLineAbility", "SpellName", "SpellEffect", "SpellReagents",
          "SpellCooldowns", "ItemSparse", "Item", "ItemEffect", "ItemXItemEffect", "UiMap"]

# Skill lines we model. legacy=True: awards Legacy Points at 150/225/300 (once per account).
PROFESSIONS = [
    (171, "alchemy", True, "crafting"),
    (164, "blacksmithing", True, "crafting"),
    (333, "enchanting", True, "crafting"),
    (202, "engineering", True, "crafting"),
    (165, "leatherworking", True, "crafting"),
    (197, "tailoring", True, "crafting"),
    (185, "cooking", False, "secondary"),
    (129, "firstaid", False, "secondary"),
]

# Gathering skills: their materials can lower route costs. (skill line, key)
GATHERING_SKILLS = [(182, "herbalism"), (186, "mining"), (393, "skinning")]

# Gathering nodes, keyed by the node name GatherMate2 uses. (skill needed, [(item name, avg per node)])
# Skill requirements are Classic's; average yields are estimates. Both are refined by what the
# player actually gathers (State/Activity.lua).
HERB_NODES = {
    "Peacebloom": (1, [("Peacebloom", 1.7)]),
    "Silverleaf": (1, [("Silverleaf", 1.7)]),
    "Earthroot": (15, [("Earthroot", 1.7)]),
    "Mageroyal": (50, [("Mageroyal", 1.7)]),
    "Briarthorn": (70, [("Briarthorn", 1.7)]),
    "Stranglekelp": (85, [("Stranglekelp", 1.7)]),
    "Bruiseweed": (100, [("Bruiseweed", 1.7)]),
    "Wild Steelbloom": (115, [("Wild Steelbloom", 1.7)]),
    "Grave Moss": (120, [("Grave Moss", 1.7)]),
    "Kingsblood": (125, [("Kingsblood", 1.7)]),
    "Liferoot": (150, [("Liferoot", 1.7)]),
    "Fadeleaf": (160, [("Fadeleaf", 1.7)]),
    "Goldthorn": (170, [("Goldthorn", 1.7)]),
    "Khadgar's Whisker": (185, [("Khadgar's Whisker", 1.7)]),
    "Wintersbite": (195, [("Wintersbite", 1.7)]),
    "Firebloom": (205, [("Firebloom", 1.7)]),
    "Purple Lotus": (210, [("Purple Lotus", 1.7)]),
    "Arthas' Tears": (220, [("Arthas' Tears", 1.7)]),
    "Sungrass": (230, [("Sungrass", 1.7)]),
    "Blindweed": (235, [("Blindweed", 1.7)]),
    "Ghost Mushroom": (245, [("Ghost Mushroom", 1.7)]),
    "Gromsblood": (250, [("Gromsblood", 1.7)]),
    "Golden Sansam": (260, [("Golden Sansam", 1.7)]),
    "Dreamfoil": (270, [("Dreamfoil", 1.7)]),
    "Mountain Silversage": (280, [("Mountain Silversage", 1.7)]),
    "Plaguebloom": (285, [("Plaguebloom", 1.7)]),
    "Icecap": (290, [("Icecap", 1.7)]),
    "Black Lotus": (300, [("Black Lotus", 1.0)]),
}
MINE_NODES = {
    "Copper Vein": (1, [("Copper Ore", 1.8), ("Rough Stone", 0.6)]),
    "Tin Vein": (65, [("Tin Ore", 1.8), ("Coarse Stone", 0.6)]),
    "Silver Vein": (75, [("Silver Ore", 1.5)]),
    "Iron Deposit": (125, [("Iron Ore", 1.8), ("Heavy Stone", 0.6)]),
    "Gold Vein": (155, [("Gold Ore", 1.5)]),
    "Mithril Deposit": (175, [("Mithril Ore", 1.8), ("Solid Stone", 0.6)]),
    "Ooze Covered Mithril Deposit": (175, [("Mithril Ore", 1.8)]),
    "Truesilver Deposit": (230, [("Truesilver Ore", 1.5)]),
    "Ooze Covered Truesilver Deposit": (230, [("Truesilver Ore", 1.5)]),
    "Dark Iron Deposit": (230, [("Dark Iron Ore", 1.8)]),
    "Small Thorium Vein": (245, [("Thorium Ore", 1.8), ("Dense Stone", 0.6)]),
    "Ooze Covered Thorium Vein": (245, [("Thorium Ore", 1.8)]),
    "Rich Thorium Vein": (275, [("Thorium Ore", 3.0), ("Dense Stone", 1.0)]),
    "Ooze Covered Rich Thorium Vein": (275, [("Thorium Ore", 3.0)]),
}

# Classic zone level ranges (the client data has none for the old world). Keyed by map name.
ZONE_LEVELS = {
    "Elwynn Forest": (1, 10), "Dun Morogh": (1, 10), "Teldrassil": (1, 10), "Durotar": (1, 10),
    "Mulgore": (1, 10), "Tirisfal Glades": (1, 10), "Westfall": (10, 20), "Loch Modan": (10, 20),
    "Darkshore": (10, 20), "Silverpine Forest": (10, 20), "The Barrens": (10, 25),
    "Redridge Mountains": (15, 25), "Stonetalon Mountains": (15, 27), "Ashenvale": (18, 30),
    "Duskwood": (18, 30), "Wetlands": (20, 30), "Hillsbrad Foothills": (20, 30),
    "Thousand Needles": (25, 35), "Alterac Mountains": (30, 40), "Arathi Highlands": (30, 40),
    "Desolace": (30, 40), "Stranglethorn Vale": (30, 45), "Dustwallow Marsh": (35, 45),
    "Swamp of Sorrows": (35, 45), "Badlands": (35, 45), "Feralas": (40, 50), "Tanaris": (40, 50),
    "The Hinterlands": (40, 50), "Searing Gorge": (43, 50), "Azshara": (45, 55),
    "Blasted Lands": (45, 55), "Un'Goro Crater": (48, 55), "Felwood": (48, 55),
    "Burning Steppes": (50, 58), "Western Plaguelands": (51, 58), "Eastern Plaguelands": (53, 60),
    "Winterspring": (53, 60), "Silithus": (55, 60), "Deadwind Pass": (55, 60),
}

# Reagents sold by vendors in Classic (seed list; the addon also learns from merchants it sees).
VENDOR_SEED = [3371, 3372, 8925, 18256, 2320, 2321, 4291, 8343, 14341, 2880, 3466, 4289, 4340,
               2604, 6260, 2324, 2605, 4341, 2325, 4342, 6261, 10290, 4470, 6217, 2678, 2692, 159,
               1179, 3713, 2596, 4399, 4400, 11291, 10647, 10648, 2894, 4536]

# Recipe items new in Forever start around here; white ones are the Merchant's Favor patterns.
FOREVER_ITEM_ID_START = 200000

EFFECT_CREATE_ITEM = 24
TRIGGER_LEARN = 6


def fetch(build, table, refresh):
    cache = os.path.join(ROOT, "tools", ".cache", "wago", build)
    os.makedirs(cache, exist_ok=True)
    path = os.path.join(cache, table + ".csv")
    if refresh or not os.path.exists(path):
        url = f"https://wago.tools/db2/{table}/csv?build={build}"
        req = urllib.request.Request(url, headers={"User-Agent": "ProfitPathfinder-datagen"})
        with urllib.request.urlopen(req, timeout=120) as resp, open(path, "wb") as f:
            f.write(resp.read())
        print(f"  fetched {table}", file=sys.stderr)
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def lua_str(s):
    return json.dumps(s, ensure_ascii=False)  # JSON string escaping is valid Lua for our text


def i(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", default=DEFAULT_BUILD)
    ap.add_argument("--refresh", action="store_true")
    args = ap.parse_args()

    t = {name: fetch(args.build, name, args.refresh) for name in TABLES}

    spell_names = {r["ID"]: r["Name_lang"] for r in t["SpellName"]}
    skill_lines = {r["ID"]: r for r in t["SkillLine"]}
    items = {r["ID"]: r for r in t["ItemSparse"]}
    item_base = {r["ID"]: r for r in t["Item"]}

    creates = {}  # spellID -> (itemID, qty)
    for e in t["SpellEffect"]:
        if i(e["Effect"]) == EFFECT_CREATE_ITEM and i(e["EffectItemType"]) > 0:
            creates.setdefault(e["SpellID"], (i(e["EffectItemType"]), max(1, i(e["EffectBasePointsF"]))))

    reagents = {}
    for r in t["SpellReagents"]:
        lst = []
        for n in range(8):
            item_id, count = i(r[f"Reagent_{n}"]), i(r[f"ReagentCount_{n}"])
            if item_id > 0 and count > 0:
                lst.append((item_id, count))
        if lst:
            reagents[r["SpellID"]] = lst

    cooldown = {r["SpellID"] for r in t["SpellCooldowns"]
                if i(r["RecoveryTime"]) > 0 or i(r["CategoryRecoveryTime"]) > 0}

    item_effects = {r["ID"]: r for r in t["ItemEffect"]}
    taught_by = {}  # craft spellID -> recipe itemID
    for r in t["ItemXItemEffect"]:
        e = item_effects.get(r["ItemEffectID"])
        if e and i(e["TriggerType"]) == TRIGGER_LEARN:
            taught_by.setdefault(e["SpellID"], i(r["ItemID"]))

    prof_ids = {str(p[0]) for p in PROFESSIONS}
    recipes = {}
    used_items = set(VENDOR_SEED)
    for r in t["SkillLineAbility"]:
        spell, line = r["Spell"], r["SkillLine"]
        if line not in prof_ids or spell in recipes:
            continue
        gray, yellow = i(r["TrivialSkillLineRankHigh"]), i(r["TrivialSkillLineRankLow"])
        if gray <= 0 or spell not in reagents or i(r["NumSkillUps"]) <= 0:
            continue
        rec = {
            "id": i(spell), "prof": i(line), "name": spell_names.get(spell, f"Spell {spell}"),
            "yellow": yellow, "gray": gray, "green": (yellow + gray) // 2,
            "skillups": i(r["NumSkillUps"]), "reagents": reagents[spell],
            "cooldown": spell in cooldown,
        }
        recipe_item = taught_by.get(spell)
        if recipe_item:
            rec["source"] = "item"
            rec["recipeItem"] = recipe_item
            sparse = items.get(str(recipe_item))
            # Where the recipe item comes from, by its quality (vendor lists are server-side):
            #   vendor: white Classic pattern, sold for gold (BuyPrice)
            #   favor:  white Forever pattern, sold for Merchant's Favor
            #   drop:   green or better; buy it on the AH
            #   unknown: item not in the client's item table (likely unobtainable)
            if not sparse:
                rec["recipeKind"] = "unknown"
            elif i(sparse["OverallQualityID"]) <= 1:
                if recipe_item >= FOREVER_ITEM_ID_START:
                    rec["recipeKind"] = "favor"
                else:
                    rec["recipeKind"] = "vendor"
                    rec["recipeCost"] = i(sparse["BuyPrice"])
            else:
                rec["recipeKind"] = "drop"
            req = i(items.get(str(recipe_item), {}).get("RequiredSkillRank"))
            rec["learn"], rec["learnEstimated"] = (req, False) if req > 0 else (None, True)
            used_items.add(recipe_item)
        else:
            rec["source"] = "auto" if i(r["AcquireMethod"]) == 1 else "trainer"
            rec["learn"], rec["learnEstimated"] = (1, False) if rec["source"] == "auto" else (None, True)
        if rec["learn"] is None:
            # Observed in the client's item-taught recipes: learn ~= yellow - min(20, gray - yellow).
            rec["learn"] = max(1, yellow - min(20, gray - yellow))
        rec["learn"] = min(rec["learn"], yellow) if yellow > 0 else rec["learn"]
        if spell in creates:
            rec["product"], rec["qty"] = creates[spell]
            used_items.add(rec["product"])
        for item_id, _ in rec["reagents"]:
            used_items.add(item_id)
        recipes[spell] = rec

    os.makedirs(OUT_DIR, exist_ok=True)
    header = f"-- GENERATED by tools/build_data.py from WoW Forever build {args.build}. Do not edit.\n"

    with open(os.path.join(OUT_DIR, "Professions.lua"), "w", encoding="utf-8") as f:
        f.write(header + "local _, PP = ...\nPP.Data = PP.Data or {}\n")
        f.write(f"PP.Data.build = {lua_str(args.build)}\n")
        f.write("PP.Data.Professions = {\n")
        for line_id, key, legacy, kind in PROFESSIONS:
            sl = skill_lines[str(line_id)]
            f.write(f'  {{ id = {line_id}, key = "{key}", name = {lua_str(sl["DisplayName_lang"])}, '
                    f'icon = {i(sl["SpellIconFileID"])}, legacy = {str(legacy).lower()}, kind = "{kind}" }},\n')
        f.write("}\n")

    with open(os.path.join(OUT_DIR, "Recipes.lua"), "w", encoding="utf-8") as f:
        f.write(header + "local _, PP = ...\nPP.Data = PP.Data or {}\n")
        f.write("-- learn/yellow/green/gray: orange from learn, yellow at yellow, green at green, gray at gray.\n")
        f.write("-- source: trainer | auto | item.  learnEstimated: trainer learn level not in client data.\n")
        f.write("-- recipeKind (item recipes): vendor (recipeCost gold) | favor (Merchant's Favor) | drop (AH) | unknown\n")
        f.write("PP.Data.Recipes = {\n")
        for spell in sorted(recipes, key=lambda s: (recipes[s]["prof"], recipes[s]["yellow"], int(s))):
            r = recipes[spell]
            parts = [f"prof={r['prof']}", f"name={lua_str(r['name'])}", f"learn={r['learn']}",
                     f"yellow={r['yellow']}", f"green={r['green']}", f"gray={r['gray']}",
                     f"source=\"{r['source']}\""]
            if r["learnEstimated"]:
                parts.append("learnEstimated=true")
            if r["skillups"] != 1:
                parts.append(f"skillups={r['skillups']}")
            if r.get("recipeItem"):
                parts.append(f"recipeItem={r['recipeItem']}")
                parts.append(f"recipeKind=\"{r['recipeKind']}\"")
                if r.get("recipeCost"):
                    parts.append(f"recipeCost={r['recipeCost']}")
            if r.get("product"):
                parts.append(f"product={r['product']}")
                if r["qty"] != 1:
                    parts.append(f"qty={r['qty']}")
            if r["cooldown"]:
                parts.append("cooldown=true")
            reag = ",".join(f"{{{iid},{cnt}}}" for iid, cnt in r["reagents"])
            parts.append(f"reagents={{{reag}}}")
            f.write(f"  [{spell}] = {{{', '.join(parts)}}},\n")
        f.write("}\n")

    # Gathering ----------------------------------------------------------------
    item_by_name = {}
    for item_id, row in items.items():
        item_by_name.setdefault(row["Display_lang"], int(item_id))  # lowest ID wins: the original item
    zone_by_name = {}
    for row in t["UiMap"]:
        if i(row["Type"]) == 3:
            zone_by_name.setdefault(row["Name_lang"], i(row["ID"]))
    problems = []
    with open(os.path.join(OUT_DIR, "Gathering.lua"), "w", encoding="utf-8") as f:
        f.write(header + "local _, PP = ...\nPP.Data = PP.Data or {}\n")
        f.write("PP.Data.GatheringSkills = {\n")
        for line_id, key in GATHERING_SKILLS:
            sl = skill_lines[str(line_id)]
            f.write(f'  {{ id = {line_id}, key = "{key}", name = {lua_str(sl["DisplayName_lang"])}, '
                    f'icon = {i(sl["SpellIconFileID"])} }},\n')
        f.write("}\n")
        f.write("-- [GatherMate2 database][node name] = { skill = needed, items = { {itemID, avg per node}, ... } }\n")
        f.write("PP.Data.GatherNodes = {\n")
        for db_name, nodes, prof in (("Herb Gathering", HERB_NODES, "herbalism"), ("Mining", MINE_NODES, "mining")):
            f.write(f'  [{lua_str(db_name)}] = {{\n')
            for node, (skill, drops) in sorted(nodes.items()):
                parts = []
                for item_name, avg in drops:
                    item_id = item_by_name.get(item_name)
                    if not item_id:
                        problems.append(f"unknown item {item_name!r} for node {node!r}")
                        continue
                    used_items.add(item_id)
                    parts.append(f"{{{item_id}, {avg}}}")
                f.write(f'    [{lua_str(node)}] = {{ prof = "{prof}", skill = {skill}, items = {{ {", ".join(parts)} }} }},\n')
            f.write("  },\n")
        f.write("}\n")
        f.write("-- [uiMapID] = { name, min, max } character level range (Classic)\n")
        f.write("PP.Data.Zones = {\n")
        for name, (lo, hi) in sorted(ZONE_LEVELS.items(), key=lambda kv: kv[1]):
            map_id = zone_by_name.get(name)
            if not map_id:
                problems.append(f"unknown zone {name!r}")
                continue
            f.write(f"  [{map_id}] = {{ name = {lua_str(name)}, min = {lo}, max = {hi} }},\n")
        f.write("}\n")
    if problems:
        sys.exit("Data problems:\n  " + "\n  ".join(problems))

    with open(os.path.join(OUT_DIR, "Items.lua"), "w", encoding="utf-8") as f:
        f.write(header + "local _, PP = ...\nPP.Data = PP.Data or {}\n")
        f.write("-- name, quality, icon (fileID), sell (vendor sell copper), buy (vendor buy copper; only\n")
        f.write("-- meaningful when vendor=true).\n")
        f.write("PP.Data.Items = {\n")
        seed = set(VENDOR_SEED)
        for item_id in sorted(used_items):
            s = items.get(str(item_id))
            if not s:
                continue
            base = item_base.get(str(item_id), {})
            parts = [f"name={lua_str(s['Display_lang'])}", f"quality={i(s['OverallQualityID'])}",
                     f"icon={i(base.get('IconFileDataID'))}", f"sell={i(s['SellPrice'])}"]
            if item_id in seed:
                parts += [f"buy={i(s['BuyPrice'])}", "vendor=true"]
            f.write(f"  [{item_id}] = {{{', '.join(parts)}}},\n")
        f.write("}\n")

    by_prof = defaultdict(int)
    for r in recipes.values():
        by_prof[r["prof"]] += 1
    print(f"Generated {len(recipes)} recipes, {len(used_items)} items for build {args.build}")
    for line_id, key, *_ in PROFESSIONS:
        print(f"  {key:15} {by_prof[line_id]}")


if __name__ == "__main__":
    main()
