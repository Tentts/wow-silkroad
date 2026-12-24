#!/usr/bin/env python3
"""Generates SilkRoad's static game data for one game version from Blizzard's
client tables (DB2), as exported by wago.tools.

    python tools/generate_data.py                      # Forever, default build
    python tools/generate_data.py --build 1.60.1.71619 --flavor forever

Output: SilkRoad/Data/<Flavor>/Recipes.lua, MapOverlays.lua and Gear.lua, loaded
only on that client.

What comes from where:
  SkillLine          professions (names, icons)
  SkillLineAbility   recipe spells per profession, skill-up colours, auto-learned flag
  TradeSkillCategory recipe categories: Season of Discovery recipes are in their own
  SpellName          recipe names
  SpellEffect        product item and quantity (effect 24 = create item)
  SpellReagents      reagents and counts
  ItemXItemEffect +  recipe items (patterns, plans, ...): item effects with
  ItemEffect         trigger type 6 teach the recipe spell
  ItemSparse + Item  item names, quality, icon, vendor buy/sell prices,
                     binding (soulbound items can't be traded), recipe items'
                     required skill and required specialization (Armorsmith,
                     Gnomish Engineer, Tribal Leatherworking...)

MapOverlays.lua, for SilkRoad's own zone maps:
  UiMapXMapArt       which map art each zone map uses
  WorldMapOverlay +  the painted areas of that art, each one a subzone: its
  WorldMapOverlayTile area ID, size, position and hit rectangle on the map, and
                     its texture tiles. The game only hands out the ones the
                     character has explored; SilkRoad draws all of them, and
                     names the subzone a spot is in from them.

Gear.lua, for finding upgrades:
  Item + ItemSparse  every weapon and piece of armour, by class, subclass and
                     inventory slot, with its required level when the tables have
                     it. Names and stats come from the client at runtime: most
                     of Forever's gear isn't in ItemSparse.
  Map + AreaTable    which areas are dungeons and which are raids

Suffixes.lua, for telling variants of a piece of gear apart in any language:
  ItemBonus +        the random suffixes ("of the Bear"): the bonus IDs item
  ItemNameDescription links carry, several for each name

Some items are in the Item table but not in ItemSparse: the client gets
their details from the server when it needs them (many of Forever's own
crafts, AQ and Naxxramas gear, Demon Forged Breastplate). Their recipes are
kept; those items get no row in `items` (SilkRoad asks the client for their
name, quality and prices) and are listed in `serverItems` instead.

Forever's client still has rows for content the game doesn't have, and
those are dropped:
  * Season of Discovery recipes: spell IDs 100000-999999, and later ones
    (IDs above 1,000,000, like Forever's own) filed under a "SEASON OF
    DISCOVERY" category;
  * recipes only items teach when none of those items is in ItemSparse
    (Thorium Greatsword: Forever removed the plans, so nothing teaches it).

Where recipes are obtained (vendors, drops, quests) is server-side data and
isn't in the client tables; SilkRoad reads it at runtime from QuestieDB.

Downloaded tables are cached in tools/.cache/<build>/ (git-ignored).
"""
import argparse
import csv
import pathlib
import re
import urllib.request
from collections import defaultdict

ROOT = pathlib.Path(__file__).resolve().parent.parent

FLAVORS = {
    # flavor: (default build, data folder, recipe spell IDs to drop)
    # Forever's client tables still contain Season of Discovery recipes (spell
    # IDs 100000-999999, and later ones above 1,000,000 under a Season of
    # Discovery category, see EXCLUDED_CATEGORY_NAME).
    "forever": ("1.60.1.71619", "Forever", range(100000, 1000000)),
}

# Primary professions are SkillLine category 11, secondary ones 9. Rogue
# poisons (category 9) are a class skill, not a profession.
PROFESSION_CATEGORIES = {"11": "primary", "9": "secondary"}
EXCLUDED_SKILL_LINES = {40}  # Poisons
# TradeSkillCategory name (any level) of the Season of Discovery recipes.
EXCLUDED_CATEGORY_NAME = "season of discovery"

CREATE_ITEM, ENCHANT_ITEM = "24", "53"
TEACHES_SPELL_TRIGGER = "6"
ACQUIRE_ON_LEARN = "1"  # learned together with the profession
# ItemSparse.Bonding values that make an item soulbound once looted, so it
# can't be traded or sold at the auction house: bind on pickup, quest item.
BOUND_ON_PICKUP = {"1", "4"}

MIN_RECIPES_PER_PROFESSION = 2


def is_placeholder(name):
    lowered = name.lower()
    return "[dnt]" in lowered or "[ph]" in lowered or lowered.startswith("test ")


TABLES = ["SkillLine", "SkillLineAbility", "SpellName", "SpellEffect", "SpellReagents",
          "ItemXItemEffect", "ItemEffect", "ItemSparse", "Item", "TradeSkillCategory"]
MAP_TABLES = ["UiMapXMapArt", "WorldMapOverlay", "WorldMapOverlayTile"]
GEAR_TABLES = ["Item", "ItemSparse", "Map", "AreaTable"]
OVERLAY_TILE_SIZE = 256

WEAPON, ARMOR = "2", "4"  # Item.ClassID
# Item.InventoryType that isn't gear with stats: none, shirt, bag, tabard, ammo, quiver.
NOT_GEAR_SLOTS = {"0", "4", "18", "19", "24", "27"}
FISHING_POLE = "20"
# Names of gear only NPCs wear, or that was never meant for players.
NOT_PLAYER_GEAR = re.compile(r"^(Monster\b|Test\b|TEST\b|OLD|Deprecated|Hidden )|\(DNT\)|\[DNT\]|\[PH\]|\(PH\)", re.I)
INSTANCE_KINDS = {"1": "dungeon", "2": "raid"}  # Map.InstanceType


def fetch(build, table, cache):
    path = cache / f"{table}.csv"
    if not path.exists():
        url = f"https://wago.tools/db2/{table}/csv?build={build}"
        print("downloading", url)
        cache.mkdir(parents=True, exist_ok=True)
        # wago.tools refuses urllib's default User-Agent.
        request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (compatible; data-export)"})
        with urllib.request.urlopen(request) as response:
            path.write_bytes(response.read())
    with path.open(encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def num(value):
    try:
        number = float(value)
    except (TypeError, ValueError):
        return 0
    return int(number) if number == int(number) else number


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def build_data(build, cache, excluded_spells):
    t = {name: fetch(build, name, cache) for name in TABLES}

    spell_names = {int(r["ID"]): r["Name_lang"] for r in t["SpellName"]}
    item_sparse = {int(r["ID"]): r for r in t["ItemSparse"]}
    item_icons = {int(r["ID"]): num(r["IconFileDataID"]) for r in t["Item"]}
    known_items = set(item_sparse) | set(item_icons)  # ItemSparse lacks the server-sent items

    effects = defaultdict(list)
    for r in t["SpellEffect"]:
        effects[int(r["SpellID"])].append(r)
    reagents = {int(r["SpellID"]): r for r in t["SpellReagents"]}

    item_effects = {int(r["ID"]): r for r in t["ItemEffect"]}
    recipe_items = defaultdict(list)  # spell -> items that teach it
    for r in t["ItemXItemEffect"]:
        effect = item_effects.get(int(r["ItemEffectID"]))
        item_id = int(r["ItemID"])
        if effect and effect["TriggerType"] == TEACHES_SPELL_TRIGGER and item_id in known_items:
            recipe_items[int(effect["SpellID"])].append(item_id)

    # Recipe categories that belong to Season of Discovery, at any level.
    category_rows = {int(r["ID"]): r for r in t["TradeSkillCategory"]}

    def excluded_category(category_id, depth=0):
        row = category_rows.get(category_id)
        if row is None or depth > 8:
            return False
        if EXCLUDED_CATEGORY_NAME in row["Name_lang"].lower():
            return True
        return excluded_category(int(row["ParentTradeSkillCategoryID"] or 0), depth + 1)

    professions = {}
    for r in t["SkillLine"]:
        skill_id = int(r["ID"])
        if r["CategoryID"] in PROFESSION_CATEGORIES and skill_id not in EXCLUDED_SKILL_LINES:
            professions[skill_id] = {
                "name": r["DisplayName_lang"],
                "icon": num(r["SpellIconFileID"]),
                "kind": PROFESSION_CATEGORIES[r["CategoryID"]],
            }

    recipes, used_items = {}, set()
    for ability in t["SkillLineAbility"]:
        skill_id, spell = int(ability["SkillLine"]), int(ability["Spell"])
        if skill_id not in professions or spell in excluded_spells or spell not in reagents:
            continue
        if excluded_category(int(ability["TradeSkillCategoryID"] or 0)):
            continue  # Season of Discovery
        taught_by = recipe_items.get(spell, [])
        if taught_by and not any(i in item_sparse for i in taught_by):
            continue  # only items Forever removed teach it: nothing can

        spell_effects = effects.get(spell, [])
        create = next((e for e in spell_effects if e["Effect"] == CREATE_ITEM), None)
        enchant = any(e["Effect"] == ENCHANT_ITEM for e in spell_effects)
        product = int(create["EffectItemType"]) if create else None
        if product is not None and product not in known_items:
            continue  # makes an item this client doesn't have (removed content)
        if product is None and not enchant:
            continue
        if is_placeholder(spell_names.get(spell, "")):
            continue

        row = reagents[spell]
        reagent_list = []
        for i in range(8):
            item_id, count = int(row[f"Reagent_{i}"]), int(row[f"ReagentCount_{i}"])
            if item_id > 0 and count > 0:
                if item_id not in known_items:
                    break
                reagent_list += [item_id, count]
        else:
            if not reagent_list:
                continue
            # Prefer recipe items with full data (name, price, required skill).
            taught_by = sorted(taught_by, key=lambda i: (i not in item_sparse, i))
            recipe_item = taught_by[0] if taught_by else None
            yellow, gray = int(ability["TrivialSkillLineRankLow"]), int(ability["TrivialSkillLineRankHigh"])
            if recipe_item in item_sparse and int(item_sparse[recipe_item]["RequiredSkillRank"]) > 0:
                learn, exact = int(item_sparse[recipe_item]["RequiredSkillRank"]), True
            elif ability["AcquireMethod"] == ACQUIRE_ON_LEARN:
                learn, exact = 1, True
            else:
                learn, exact = max(1, yellow), False  # trainer: the yellow threshold is the closest value
            # A specialization (its spell) the recipe item needs, e.g. Armorsmith.
            required = int(item_sparse[recipe_item]["RequiredAbility"] or 0) if recipe_item in item_sparse else 0
            quantity = max(1, num(create["EffectBasePointsF"])) if create else 0
            recipes[spell] = {
                "skill": skill_id, "name": spell_names.get(spell, f"Recipe {spell}"),
                "product": product, "quantity": quantity, "learn": learn, "yellow": yellow,
                "gray": gray, "exact": exact, "auto": ability["AcquireMethod"] == ACQUIRE_ON_LEARN,
                "recipeItem": recipe_item, "reagents": reagent_list, "requires": required,
            }
            used_items.update(i for i in (product, recipe_item) if i)
            used_items.update(reagent_list[0::2])

    items, server_items = {}, set()
    for item_id in used_items:
        r = item_sparse.get(item_id)
        if r is None:
            server_items.add(item_id)
            continue
        items[item_id] = (r["Display_lang"], num(r["OverallQualityID"]), item_icons.get(item_id, 0),
                          num(r["SellPrice"]), num(r["BuyPrice"]), max(1, num(r["VendorStackCount"])),
                          1 if r["Bonding"] in BOUND_ON_PICKUP else 0)

    counts = defaultdict(int)
    for recipe in recipes.values():
        counts[recipe["skill"]] += 1
    # Drop internal/test lines and skill lines with a single stray recipe.
    professions = {k: v for k, v in professions.items()
                   if counts[k] >= MIN_RECIPES_PER_PROFESSION and not is_placeholder(v["name"])}
    recipes = {k: v for k, v in recipes.items() if v["skill"] in professions}
    used = set()
    for r in recipes.values():
        used.update(i for i in (r["product"], r["recipeItem"]) if i)
        used.update(r["reagents"][0::2])
    items = {k: v for k, v in items.items() if k in used}
    server_items = sorted(server_items & used)
    return professions, recipes, items, server_items, counts


def write_lua(path, flavor, build, professions, recipes, items, server_items):
    out = []
    w = out.append
    w(f"-- SilkRoad static game data for {flavor.title()} (client build {build}).")
    w("-- GENERATED by tools/generate_data.py from Blizzard's client tables via wago.tools.")
    w("-- Do not edit by hand; regenerate instead.")
    w("local _, SR = ...")
    w(f'if SR.flavor ~= "{flavor}" then return end')
    w("")
    w("local data = {")
    w(f'\tbuild = "{build}",')
    w("")
    w("\t-- { id = skillLineID, name, icon, kind = primary|secondary }")
    w("\tprofessions = {")
    for skill_id, p in sorted(professions.items(), key=lambda kv: (kv[1]["kind"] != "primary", kv[1]["name"])):
        w(f'\t\t{{ id = {skill_id}, name = {lua_string(p["name"])}, icon = {p["icon"]}, kind = "{p["kind"]}" }},')
    w("\t},")
    w("")
    w("\t-- [recipeSpellID] = { skillLine, name, productItemID|false, quantity, learnSkill, yellowSkill,")
    w("\t--   graySkill, flags (1 = learnSkill exact, 2 = learned with the profession),")
    w("\t--   recipeItemID|false, { reagentItemID, count, reagentItemID, count, ... },")
    w("\t--   specialization spell the recipe item requires (only when it requires one) }")
    w("\trecipes = {")
    for spell, r in sorted(recipes.items()):
        flags = (1 if r["exact"] else 0) | (2 if r["auto"] else 0)
        reagent_text = ", ".join(str(v) for v in r["reagents"])
        w(f'\t\t[{spell}] = {{ {r["skill"]}, {lua_string(r["name"])}, {r["product"] or "false"}, {r["quantity"]}, '
          f'{r["learn"]}, {r["yellow"]}, {r["gray"]}, {flags}, {r["recipeItem"] or "false"}, {{ {reagent_text} }}'
          + (f', {r["requires"]}' if r["requires"] else "") + " },")
    w("\t},")
    w("")
    w("\t-- [itemID] = { name, quality, iconFileID, vendorSellPrice, vendorBuyPrice, vendorBuyStack,")
    w("\t--   bound (1 = soulbound on pickup: can't be traded or sold at the auction house) }")
    w("\titems = {")
    for item_id, (name, quality, icon, sell, buy, stack, bound) in sorted(items.items()):
        w(f"\t\t[{item_id}] = {{ {lua_string(name)}, {quality}, {icon}, {sell}, {buy}, {stack}, {bound} }},")
    w("\t},")
    w("")
    w("\t-- Items the recipes use that the client gets from the server (no row in items):")
    w("\t-- name, quality and prices come from the client at runtime.")
    w("\tserverItems = {")
    for start in range(0, len(server_items), 10):
        w("\t\t" + ", ".join(str(i) for i in server_items[start:start + 10]) + ",")
    w("\t},")
    w("}")
    w("")
    w("SR.StaticData = data")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")


def build_map_overlays(build, cache):
    """{ uiMapID: [ (areaID, width, height, offsetX, offsetY, hitRect, fileIDs), ... ] }
    for the default phase of every zone map that has overlays. hitRect is
    (left, top, right, bottom); fileIDs are the tiles row by row."""
    t = {name: fetch(build, name, cache) for name in MAP_TABLES}
    art_of_map = {}
    for row in t["UiMapXMapArt"]:
        if row["PhaseID"] == "0":
            art_of_map[int(row["UiMapID"])] = int(row["UiMapArtID"])
    tiles = defaultdict(list)
    for row in t["WorldMapOverlayTile"]:
        if row["LayerIndex"] == "0":
            tiles[int(row["WorldMapOverlayID"])].append(
                (int(row["RowIndex"]), int(row["ColIndex"]), int(row["FileDataID"])))
    overlays_of_art = defaultdict(list)
    for row in t["WorldMapOverlay"]:
        overlay_id = int(row["ID"])
        if row["PlayerConditionID"] != "0" or not tiles[overlay_id]:
            continue
        width, height = int(row["TextureWidth"]), int(row["TextureHeight"])
        cols = -(-width // OVERLAY_TILE_SIZE)
        rows = -(-height // OVERLAY_TILE_SIZE)
        grid = {(r, c): file_id for r, c, file_id in tiles[overlay_id]}
        if len(grid) != cols * rows:
            continue  # incomplete tiles: drawing it would leave holes
        file_ids = [grid[(r, c)] for r in range(rows) for c in range(cols)]
        hit = (int(row["HitRectLeft"]), int(row["HitRectTop"]), int(row["HitRectRight"]), int(row["HitRectBottom"]))
        overlays_of_art[int(row["UiMapArtID"])].append(
            (overlay_id, int(row["AreaID_0"]), width, height, int(row["OffsetX"]), int(row["OffsetY"]), hit, file_ids))
    result = {}
    for map_id, art_id in art_of_map.items():
        overlays = sorted(overlays_of_art.get(art_id, []))
        if overlays:
            result[map_id] = [overlay[1:] for overlay in overlays]
    return result


def write_map_overlays(path, flavor, build, overlays):
    lines = [
        f"-- SilkRoad zone map overlays for {flavor.capitalize()} (client build {build}).",
        "-- GENERATED by tools/generate_data.py from Blizzard's client tables via wago.tools.",
        "-- Do not edit by hand; regenerate instead.",
        "local _, SR = ...",
        f'if SR.flavor ~= "{flavor}" then return end',
        "",
        "-- [uiMapID] = { { areaID, width, height, offsetX, offsetY,",
        "--   { hitLeft, hitTop, hitRight, hitBottom }, { tile fileID, ... row by row } }, ... }",
        "-- Pixel positions on the map's art (its layer size, 1002 x 668 for zone maps);",
        "-- tiles are 256 x 256, the last column and row cut to the overlay's size.",
        "SR.MapOverlays = {",
    ]
    for map_id in sorted(overlays):
        lines.append(f"\t[{map_id}] = {{")
        for area_id, width, height, x, y, hit, file_ids in overlays[map_id]:
            hit_text = ", ".join(str(v) for v in hit)
            files = ", ".join(str(v) for v in file_ids)
            lines.append(f"\t\t{{ {area_id}, {width}, {height}, {x}, {y}, {{ {hit_text} }}, {{ {files} }} }},")
        lines.append("\t},")
    lines.append("}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def build_gear(build, cache):
    """{ "class.subclass.slot": [(itemID, required level or None), ...] } and
    { areaID: "dungeon" | "raid" }."""
    t = {name: fetch(build, name, cache) for name in GEAR_TABLES}
    sparse = {row["ID"]: row for row in t["ItemSparse"]}
    gear = defaultdict(list)
    for row in t["Item"]:
        class_id, slot = row["ClassID"], row["InventoryType"]
        if class_id not in (WEAPON, ARMOR) or slot in NOT_GEAR_SLOTS:
            continue
        if class_id == WEAPON and row["SubclassID"] == FISHING_POLE:
            continue
        details = sparse.get(row["ID"])
        if details and NOT_PLAYER_GEAR.search(details["Display_lang"]):
            continue
        level = int(details["RequiredLevel"]) if details else None
        gear[(int(class_id), int(row["SubclassID"]), int(slot))].append((int(row["ID"]), level))

    kinds = {row["ID"]: INSTANCE_KINDS[row["InstanceType"]] for row in t["Map"] if row["InstanceType"] in INSTANCE_KINDS}
    instances = {}
    for row in t["Map"]:
        if row["ID"] in kinds and row["AreaTableID"] != "0":
            instances[int(row["AreaTableID"])] = kinds[row["ID"]]
    for row in t["AreaTable"]:
        if row["ContinentID"] in kinds and row["ParentAreaID"] == "0":
            instances[int(row["ID"])] = kinds[row["ContinentID"]]
    return gear, instances


def write_gear(path, flavor, build, gear, instances):
    lines = [
        f"-- SilkRoad gear index for {flavor.capitalize()} (client build {build}).",
        "-- GENERATED by tools/generate_data.py from Blizzard's client tables via wago.tools.",
        "-- Do not edit by hand; regenerate instead.",
        "local _, SR = ...",
        f'if SR.flavor ~= "{flavor}" then return end',
        "",
        "SR.GearData = {",
        '\t-- ["class.subclass.inventoryType"] = "itemID:requiredLevel itemID ..." (no level:',
        "\t-- the client tables don't have the item, the server sends its details). One string",
        "\t-- per group, read when it's needed (Core/Upgrades.lua), so it costs little memory.",
        "\titems = {",
    ]
    for key in sorted(gear):
        text = " ".join(str(i) if level is None else f"{i}:{level}" for i, level in sorted(gear[key], key=lambda g: g[0]))
        lines.append(f'\t\t["{".".join(map(str, key))}"] = "{text}",')
    lines += ["\t},", "", "\t-- [areaID] = what kind of instance it is", "\tinstances = {"]
    lines += [f'\t\t[{area}] = "{kind}",' for area, kind in sorted(instances.items())]
    lines += ["\t},", "}"]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


SUFFIX_BONUS = "5"  # ItemBonus.Type: adds a suffix to the item's name


def build_suffixes(build, cache):
    """{ suffix name: [bonus IDs] }, English names."""
    names = {row["ID"]: row["Description_lang"] for row in fetch(build, "ItemNameDescription", cache)}
    suffixes = defaultdict(set)
    for row in fetch(build, "ItemBonus", cache):
        name = names.get(row["Value_0"])
        if row["Type"] == SUFFIX_BONUS and name and name != "Test":
            suffixes[name].add(int(row["ParentItemBonusListID"]))
    return suffixes


def write_suffixes(path, flavor, build, suffixes):
    lines = [
        f"-- SilkRoad random suffixes for {flavor.capitalize()} (client build {build}).",
        "-- GENERATED by tools/generate_data.py from Blizzard's client tables via wago.tools.",
        "-- Do not edit by hand; regenerate instead.",
        "local _, SR = ...",
        f'if SR.flavor ~= "{flavor}" then return end',
        "",
        "-- The bonus IDs in item links that add each suffix. A suffix's number, the same in",
        "-- every language, is the first of them. Saved prices use it: never renumber.",
        "SR.SuffixData = {",
    ]
    for ids, name in sorted((sorted(ids), name) for name, ids in suffixes.items()):
        lines.append(f"\t{{ {', '.join(map(str, ids))} }}, -- {name}")
    lines.append("}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--flavor", default="forever", choices=sorted(FLAVORS))
    parser.add_argument("--build", help="client build, e.g. 1.60.1.71309 (default: the flavor's pinned build)")
    args = parser.parse_args()

    default_build, folder, excluded = FLAVORS[args.flavor]
    build = args.build or default_build
    cache = ROOT / "tools" / ".cache" / build
    professions, recipes, items, server_items, counts = build_data(build, cache, excluded)

    path = ROOT / "SilkRoad" / "Data" / folder / "Recipes.lua"
    write_lua(path, args.flavor, build, professions, recipes, items, server_items)
    print(f"wrote {path.relative_to(ROOT)}: {len(recipes)} recipes, {len(items)} items "
          f"(+{len(server_items)} from the server), "
          f"{path.stat().st_size // 1024} KB")
    for skill_id, p in sorted(professions.items(), key=lambda kv: kv[1]["name"]):
        print(f"  {p['name']:<16} {counts[skill_id]:>4} recipes")

    overlays = build_map_overlays(build, cache)
    path = ROOT / "SilkRoad" / "Data" / folder / "MapOverlays.lua"
    write_map_overlays(path, args.flavor, build, overlays)
    print(f"wrote {path.relative_to(ROOT)}: {sum(len(v) for v in overlays.values())} overlays "
          f"on {len(overlays)} maps, {path.stat().st_size // 1024} KB")

    gear, instances = build_gear(build, cache)
    path = ROOT / "SilkRoad" / "Data" / folder / "Gear.lua"
    write_gear(path, args.flavor, build, gear, instances)
    print(f"wrote {path.relative_to(ROOT)}: {sum(len(v) for v in gear.values())} pieces of gear, "
          f"{len(instances)} instance areas, {path.stat().st_size // 1024} KB")

    suffixes = build_suffixes(build, cache)
    path = ROOT / "SilkRoad" / "Data" / folder / "Suffixes.lua"
    write_suffixes(path, args.flavor, build, suffixes)
    print(f"wrote {path.relative_to(ROOT)}: {len(suffixes)} suffixes")


if __name__ == "__main__":
    main()
