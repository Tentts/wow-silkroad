<div align="center">

<img src="media/icon.png" alt="SilkRoad" width="128">

# SilkRoad

**A crafting, trading and gear companion for World of Warcraft: Forever.**

Find out which recipes make gold, where to sell what you craft, where to get the recipes you're missing, the cheapest way to level a profession, where to farm any material and which gear is an upgrade, and buy what you need in a few clicks.

![Game](https://img.shields.io/badge/WoW-Forever-c79c6e)
![Version](https://img.shields.io/badge/version-0.10.2-informational)
![Languages](https://img.shields.io/badge/languages-English%20%7C%20Deutsch%20%7C%20Espa%C3%B1ol%20%7C%20Fran%C3%A7ais%20%7C%20Portugu%C3%AAs%20%7C%20%D0%A0%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9%20%7C%20%ED%95%9C%EA%B5%AD%EC%96%B4%20%7C%20%E4%B8%AD%E6%96%87-lightgrey)
![License](https://img.shields.io/badge/license-MIT-green)

</div>

---

SilkRoad lists **every recipe of every profession** and works out, for each one,
what its materials cost and what the result sells for, on the auction house and to
a vendor, whether you buy the reagents or craft every step yourself. It scans the
auction house on its own, knows which reagents vendors sell and for how much, tells
you where each recipe is obtained and where to farm its materials, and marks the recipes your
character already knows. Turn any recipe into a **buy list** and buy it item by item from the
auction house.

It also plans how to **level your professions**, for the least gold or the most profit, and
finds **gear upgrades** for every slot, from dungeons and quests to what's on the auction house
right now, using the scores of Poise, Pawn or Zygor. And it keeps track of **your gold** and times
your **farming sessions**, so you know what an hour of farming really gives.

## Contents

- [Features](#features)
  - [Recipes for every profession](#recipes-for-every-profession)
  - [Where to farm it](#where-to-farm-it)
  - [Buy lists](#buy-lists)
  - [Gear upgrades](#gear-upgrades)
  - [Leveling guide](#leveling-guide)
  - [Auction house](#auction-house)
  - [Gold and farming sessions](#gold-and-farming-sessions)
  - [Prices everywhere](#prices-everywhere)
  - [Comfort](#comfort)
- [Requirements](#requirements)
- [Installation](#installation)
- [Getting started](#getting-started)
- [How prices are worked out](#how-prices-are-worked-out)
- [Commands](#commands)
- [Languages](#languages)
- [Roadmap](#roadmap)
- [Feedback](#feedback)
- [Contributing](#contributing)
- [Credits](#credits)
- [License](#license)

## Features

### Recipes for every profession

- **All 12 professions**, from Alchemy to Tailoring, including Mining smelts, Cooking,
  First Aid and Forever's new crafts. That's **2,143 recipes**, generated from WoW
  Forever's own game data, and only what Forever has: no Classic or Season of Discovery
  leftovers.
- Browse professions your character **doesn't have** as well as the ones it does.
- **Known recipes** are read from your spellbook automatically. A **Known only** filter
  hides the rest.
- One sortable, searchable table:

  | Column | Shows |
  |---|---|
  | **Recipe** | The item made. Recipes you haven't learned are greyed out. |
  | **Level** | Skill needed to learn it, coloured like the profession window for your character (red: not yet, orange, yellow, green, grey). |
  | **Obtained at** | The profession's trainers, learned with the profession, or the vendor, drop, quest or container that gives the recipe. **Click** for every source (every trainer of the profession, for trainer recipes) with zone and coordinates. |
  | **Cost** | Materials at the cheapest price per reagent, vendor or auction house. Only vendors that always sell the reagent count: not limited-stock offers or event vendors such as the Darkmoon Faire. A lock before it means some reagents are soulbound (Skin of Shadow for the Persuader): nobody can sell them, so they count as 0 and you get them yourself. |
  | **Raw cost** | The same craft made from raw materials, crafting every intermediate yourself (a Medium Armor Kit for a Forceful one, Medium Leather from Light Leather). `-` when nothing in the recipe can be crafted. |
  | **AH price** / **Vendor price** | What the result sells for. |
  | **AH profit** / **Vendor profit** | Earnings after the material cost (the AH one after the auction house cut). |
  | **Sell to** | *Auction* or *Vendor*, whichever earns more. Sorting by it sorts by the better profit. |

- Hover a recipe for a **per-reagent cost breakdown** showing where each price comes from,
  and, when reagents can be crafted, the **intermediate crafts and raw materials** behind
  the Raw cost.
- The sources window has a **map of the zone beside the list**, fully drawn (no fog over the
  parts you haven't explored): click a source to see where it is, with a dot for every spawn
  point of a creature or every node of a gathering spot, a dot for each camp where they're
  together, and a larger one on the biggest camp, where the waypoint goes. The line under the
  map names the camps by their subzone (*Razor Hill*, *Jasperlode Mine*), or by a direction
  where no subzone covers them. **Set waypoint** marks it, through
  [TomTom](https://www.curseforge.com/wow/addons/tomtom) if installed, otherwise the game's own
  map pin. The same map is in [where to farm it](#where-to-farm-it) and in the Leveling Guide's
  training rows.
- **Shift-click** a recipe you know (here or in a Leveling Guide step) to open it in the
  game's professions window. SilkRoad's window closes so you can see it.
- **Right-click** a recipe (here or in a Leveling Guide step) for its menu:
  - **Track in objectives**: the game's objective tracker lists it under your quests and
    counts its reagents as you gather them.
  - **Add to favorites**: starred in the list and in item tooltips (see below). For learned
    recipes these are the same favorites as the star in the game's professions window.
  - **Add to a buy list...**: its reagents, times the crafts you ask for (a guide step
    suggests its own count). All reagents go in; if vendors also sell some, a notice lists
    them with their vendor price so you can buy those from a vendor instead. Soulbound
    reagents are left out, since they can't be bought.
  - **Add raw materials to a buy list...**: the raw materials for crafting every step
    yourself, shown when something in the recipe can be crafted.
  - **Where to farm the materials...**: pick a reagent or raw material to see
    [where to farm it](#where-to-farm-it).
  - **Where to get it**: every source of the recipe.
  - **Use another recipe...** (Leveling Guide only): [swap the step's recipe](#leveling-guide).

### Where to farm it

Every way to get a material, gathering first, in one window. Open it from a recipe's
right-click menu (**Where to farm the materials...**), a buy list item's right-click menu,
the Leveling Guide's shopping list (click an item), the Price Database (**Where to farm**)
or with `/silkroad farm <item>`.

- **Ore, stone and gems**: the veins that give them, and **herbs** (Swiftthistle and Wildvine
  too): the nodes, the skill they need against yours, and the best zones for your faction.
  With GatherMate2's node database, zones are ranked by node count and **clicking a zone**
  shows every node there on the map beside the list, the densest spot marked for a waypoint.
- **Leather and hides**: beasts of the levels that give them, the Skinning skill to skin
  them and zones of those levels. With Questie installed, the zones of the beasts best worth
  skinning come first, with every spawn on the map, which beasts they are, and the biggest
  camp for the waypoint. **Cloth**: humanoids of the levels that drop it, and where.
- **Anything else** (elemental drops, rare reagents...), with Questie installed: the creatures
  that drop it, zone by zone (the zone with most spawns first). Each zone where several drop
  it starts with a row for all of them together, then one row per creature with its levels
  and every spawn point it has in that zone, and where its biggest camp is. Then the
  containers, the quests and the vendors.
- **Crafted materials**: the recipes that make them; click one to see where to learn it.
- On top, what buying it instead would take: the auction price and how many are on sale, a
  vendor that always sells it, or that it's soulbound.

### Buy lists

Named shopping lists for the auction house, shared by all your characters.

- **Manage them** on the Buy Lists page: create, rename, copy and delete lists, add items
  and set how many of each you want. Type part of a name (`light`) and pick the item from
  the **suggestions** (Light Leather, Light Hide...), or use an item ID or a shift-clicked link.
- **Fill them from recipes**: right-click a recipe for its reagents, or its raw materials
  (lists named like *Medium Armor Kit x2 (raw)*).
- **Search a recipe's materials**: with the auction house and a profession open, press
  **Search materials** on the recipe you're looking at. Its reagents (for one craft) go on a
  **temporary list** in the Buy Lists tab and the first one is searched. The temporary list is
  replaced by your next search and forgotten when you log out, unless you **save** it.
- Each item shows how many you **have**, how many are **left** to buy, and the cost at the
  latest scan prices. Items you have enough of are marked done, and so are finished lists.
- **Buy them** from the **Buy Lists tab** in the auction house: pick a list, click an item
  to search it, set the quantity (what's left, by default), then **Buy** and **Confirm** at
  the price the auction house quotes. **Next item** moves on to the next thing to buy.
  The game needs a click for every purchase, so nothing is ever bought automatically.
- **Change lists without leaving the auction house**: the tab can create, rename, copy,
  delete and save lists, add items, and (right-click an item) change amounts or remove them.
- Items a merchant was seen selling are marked **(vendor)**, with their vendor price when
  picked, and **Next item** skips them, so you don't pay auction prices for them.
- Stackable reagents are bought by **quantity**; other items one **whole auction** at a time,
  cheapest per item first. Your own auctions are skipped, and changing the quantity after
  **Buy** drops the quote, so you always confirm the amount you see.

### Gear upgrades

- **Needs Poise, Pawn or Zygor**, whose scores decide what's better. With one installed SilkRoad
  uses it; with several it asks once which one, and you can change it in Settings. Without any,
  the Upgrades page and tab are greyed out.
- **Pick a type and a slot** in a menu like the auction house's (Armor, Plate, Head), or a whole
  type, showing only what your class can use, and see the gear that beats what you're wearing, the best first, with how much better it is
  and the stats that change.
- The **Upgrades page** looks everywhere: dungeons, raids, world drops, quests, vendors,
  crafting and the auction house. Filter by **level**, **source** and name; click a row to see
  where to get it, or right-click it to add it to a [buy list](#buy-lists). Questie (with QuestieDB) provides most of the sources, and the Dungeon
  Journal addon adds to them.
- The **Upgrades tab** in the auction house searches only what's for sale now, random suffixes
  ("of the Bear") included, and buys it in two clicks: **Buy**, then **Confirm**.

### Leveling guide

A **levelling planner**: a route from your current skill to a target, in the mode you choose:

- **Cheapest** (the default): spends the least per skill point, worked out from current prices.
- **Profitable**: earns the most (or loses the least) per skill point, counting everything you
  sell, even when that means many crafts of a recipe that rarely gives a point.
- **Static guide**: a fixed crafting order (recipes, skill ranges and counts) from
  [wow-professions.com](https://www.wow-professions.com/forever/tailoring-leveling-guide)'s
  Forever guides, whatever the prices. Where a step offers several recipes, the cheapest is
  taken. Visit their guides for the explanations and advice that go with it.

How the planner works:

- **Green gear is left out** of Cheapest and Profitable: a weapon or armour that's turned
  green takes so many crafts that you couldn't sell them all. It's only used where nothing
  else gives a skill point. Consumables and materials sell in bulk, so those still count.

- **Cheapest** picks, for every skill point, the craft with the **lowest cost per expected
  skill-up**, using each recipe's skill-up chance (orange, yellow, green, grey). Each time you open a
  profession window, SilkRoad notes the colour the game shows for every recipe (and recipes
  giving more than one point per skill-up), so plans follow what you see in game.
- Costs come from live prices. Intermediates such as bolts of cloth are **crafted when
  that's cheaper than buying them**, and you can count **resale** (to vendors, or wherever
  the result earns most). Even a craft that sells at a profit counts as costing something,
  so recipes that need fewer crafts (orange ones) win over dozens of low-chance ones.
- In the price-based modes, choose which recipes may be used: **known only**, + trainer,
  + vendor, + auction house, + drops. Recipes to learn are marked; click to see where to get them.
- **Progress tracking**: the current step is highlighted and the plan **re-calculates** when
  your skill goes up, prices change or you learn a recipe.
- **Keep this route**: tick it once you've bought materials, and the recipes stay the same when
  prices move. Prices, crafts left and the shopping list still update. A line tells you when a
  new route would save at least 10%. Changing the mode, recipes to use, resale or
  specialization asks first, since that replaces the route.
- **Use another recipe...**: right-click a step you don't like to pick from up to three other
  recipes, each with its cost and the difference. One that turns grey before the step ends says
  how far it goes, and the plan fills the rest. Go back to the suggested recipe from the same
  menu, or use **Undo all swaps**. Kept routes and swaps are saved per character and profession.
- A **shopping list** with what you need, what's already in your bags and bank, and the
  cheapest source for the rest.
- **Training reminders**: rows marking when to train Journeyman (at 75), Expert (150) and
  Artisan (225), Forever's trainer requirements, for ranks you haven't trained yet. Ranks
  that take more than a trainer say so, with the character level they need: Expert Cooking,
  Fishing and First Aid come from books, Artisan Cooking (Clamlette Surprise), Fishing (Nat
  Pagle, Angler Extreme) and First Aid (Triage) from quests, and some ranks only from certain
  trainers (Artisan Enchanting only from Annora in Uldaman). Click the row to see the
  vendors, quest givers or trainers, with waypoints when Questie is installed.
- **Specializations**: Blacksmithing, Engineering and Leatherworking get a selector for the
  specialization to plan with (Armorsmith or Weaponsmith; Gnomish or Goblin; Dragonscale,
  Elemental or Tribal). Its recipes may be used and the other specializations' are left
  out; a step shows when its quest can be done, what it asks for and where to go. It starts
  with the specialization your character has.
- **Gathering professions** (Mining, Herbalism, Skinning, Fishing) get a simple route: what to
  gather at each skill and where. Mining and Herbalism list the best node for each bracket and
  the zones it's found in, ranked by node count when GatherMate2's node database is enabled;
  Skinning suggests creature levels and zones; Fishing suggests zones where fish don't get away.
  **Click a step** to open the world map on its zone (pick one if there are several); for ore
  and herbs a waypoint marks where those nodes are densest.

### Auction house

- **A basic price scanner**, in alpha, for players without Auctionator (Auctionator's scans
  are more reliable, and SilkRoad uses its prices when it's installed). A few seconds after
  you open the auction house, SilkRoad scans it (at most once every 15 minutes) and saves
  each item's lowest buyout and the quantity listed.
- **Kept between sessions**: scan data is saved with your other addon data when you log out
  or `/reload`, per auction house: since Forever's regional realms, that's one per ruleset and
  faction (for example *PvP Horde*), shared by all your characters there. After logging in,
  SilkRoad tells you when those prices are more than 3 hours old.
- **Retry any time.** A scan that fails (the auction house doesn't answer, you search
  while it runs, or you close the auction house) saves nothing, and **Scan now** tries again
  straight away. Only completed scans count.
- **Shares data with other addons.** When Auctionator or another addon runs a full scan,
  SilkRoad records the results too, without a request of its own.
- **Few on sale warnings**: a small mark on auction prices you can't count on, because none were
  on sale in the last scan, there are fewer than you still have to buy, or only 5 or fewer are
  listed. You'll see it in recipes, buy lists, the shopping list, the Price Database and the
  number on sale in item tooltips; hover to see why. It needs one of SilkRoad's own scans from
  the last 3 hours, and never changes costs or plans.
- **Average prices** (optional, in Settings, Prices): use the average of the 5 or 10 cheapest
  offers instead of the cheapest one, so a single absurdly low offer doesn't set the price.
  **Ignore extreme offers** also leaves out the ones far from the rest. After a scan, SilkRoad
  searches the materials and products of your plan, buy list, favorites and known recipes to
  read their offers, and waits while you use the auction house. Buying always shows the real offers.
- A small **SilkRoad tab** in the auction house window shows the last scan and its progress,
  and has a **Scan now** button, the auto-scan toggle and shortcuts into SilkRoad.
- A **Buy Lists tab** buys your [buy lists](#buy-lists) item by item, and manages them.
- An **Upgrades tab** finds and buys [better gear](#gear-upgrades) among what's for sale.
- The tabs and SilkRoad's panel in the professions window take on the [theme](#comfort) you choose.

### Gold and farming sessions

- The **Income page** shows your gold now, and what you made this gaming session, today and in the
  last 7 days. A chart shows your **total gold** or your **daily income** over 7, 30 or 90 days or
  everything (hover it for a day's details), next to what you earned and spent by **source**: loot,
  quests, mail, auction house, vendors, repairs, trainers and more.
- Pick another **character**, or all of them together. The history starts the first time you log in
  with this version and keeps a year. Days change at the server's midnight.
- The bottom of the window always shows this gaming session's result, green or red. It starts over
  when you log in, not when you reload the interface.
- **Farming sessions**: start one from the Income page and a small window times it and adds up the
  **real gold you receive**: loot, quests, mail, trades, sales and anything else, with your **gold per
  hour**. Hover the gold to see where it came from. What you spend is shown apart, not taken off.
  **Show loot** opens the list of what you looted (hover an item to see where it came from) and
  what it sells for, **to a vendor** and at the **auction house** (after the cut). A mark warns when
  very few are on sale, because one seller's price says little.
  These values are only a guide: items don't count as gold until you sell them.
- **Pause**, **stop** or **reset** it any time. It goes on through a `/reload`, waits for you after
  a logout, and pauses by itself while you're away (you can turn that off).
- Set a **gold goal** to see how far you are and how long is left, be told about **valuable loot**
  above a price you choose, and get a summary in chat at the end. Your last 50 sessions are kept
  with their zone, time and gold per hour, so you can compare places.
- **`/silkroad track`** shows or hides the window, or a **key** of your choice
  (**Settings > Key bindings**). Closing it doesn't stop the session.

### Prices everywhere

- **Item tooltips** get two lines, like Auctionator's: what a vendor pays, and the lowest
  auction price (only for items that can be sold there). For stacks in your bags, choose in
  Settings whether they show the price of **one item**, the **whole stack**, or **both** on one
  line (the stack's total in brackets), or turn the lines off. Holding **Shift** over a stack swaps between one item
  and the stack.
- **Which recipes use an item**: tooltips list the recipes that need it as a reagent, with
  their profession. Choose in Settings: your **favorites** only, **learned** recipes and
  favorites (the default), **all** recipes, or off. Favorites are starred and listed first.
- **How old the auction price is** (optional, in Settings): a last tooltip line such as
  *25 min ago*, *1 h 20 min ago* or *3 h ago* (minutes only up to 2 hours). With
  Auctionator's prices it shows the day Auctionator saw them.
- **How many are on sale** (optional, in Settings): a tooltip line under the auction price
  with the number listed in SilkRoad's last scan, whichever addon gives the price.
- **In the game's professions window**, under the reagents of the recipe you open: what the
  materials cost at the cheapest price, the raw cost of crafting every step, what the result
  sells for on the auction house (after the cut) and to a vendor, and both profits. Can be
  turned off in Settings. While the auction house is open, it also has the
  [Search materials](#buy-lists) button.
- **Full bags while looting** (optional, off by default): when looting fails because your bags
  are full, the cheapest stacks in your bags worth less than the loot glow red for a few
  seconds, and chat lists them, so you know what to throw away. Works with Blizzard's bags and
  with Baganator.
- **Merchant prices are recorded** every time you open a vendor (except limited-stock offers
  and event vendors such as the Darkmoon Faire), but you never have to visit vendors: common
  reagent prices come from the game data.
- **Price Database** page: look up any item by ID, name or shift-clicked link to see every
  known price side by side, and how many were on sale in SilkRoad's last scan. Typing part
  of a name suggests matching items. Your last 20 lookups stay one click away.

### Comfort

- Open the window with **`/silkroad`**, a **key binding**, the **minimap button** or the
  **addon compartment** menu.
- An **Overview** page with your professions, the last scan and the price sources in use.
- Movable, resizable and scalable window that closes with **Escape**.
- Six **themes** (Settings > General) for SilkRoad's windows, changed on the spot:
  - **Vanilla WoW**: dark stone and silver edges, like the original game's windows
  - **EllesmereUI**: that addon's look, in your own colours (needs EllesmereUI)
  - **WoW Forever**: the game's own bronze frames
  - **Crystal**: see-through dark glass
  - **Greyz**: flat dark greys and thin lines
  - **Icy**: ice and the glaciers of Northrend

  **Automatic**, the default, is EllesmereUI's look if you have that addon and WoW Forever's if not.
  Leaving EllesmereUI's look needs a reload of the interface, which SilkRoad offers.
- **Settings** in six tabs (General, Prices, Upgrades, Income, Key bindings, Data), including wiping auction
  prices, merchant prices or both (which also clears this character's kept routes and swaps),
  deleting the gold history, and a settings reset.
- An **About** page with the version, links to SilkRoad on GitHub and CurseForge, and where
  to report problems or suggest ideas (click a link, then Ctrl+C to copy it).

## Requirements

| | |
|---|---|
| **Game** | World of Warcraft: Forever |
| **Recommended** | [Questie](https://www.curseforge.com/wow/addons/questie) with its QuestieDB data addon. It provides where recipes are sold or dropped, and which reagents vendors sell (its Forever build; sources in instances Forever doesn't have, such as Zul'Gurub and Ahn'Qiraj, are left out). |
| **Optional** | [Auctionator](https://www.curseforge.com/wow/addons/auctionator), recommended: its prices are used as an extra source, and its scans are more reliable than SilkRoad's own scanner, which is in alpha. [TomTom](https://www.curseforge.com/wow/addons/tomtom): waypoints with an arrow. [GatherMate2](https://www.curseforge.com/wow/addons/gathermate2) with GatherMate2_Data (both enabled): node counts per zone and waypoints to nodes in the gathering guides and in where to farm. Poise, Pawn or Zygor: needed for gear upgrades, which use their scores. Dungeon Journal: more dungeon loot in upgrades. EllesmereUI: SilkRoad takes on its look. |

SilkRoad works on its own; the optional addons only add to it.

## Installation

### With the CurseForge app (recommended)

1. In the [CurseForge app](https://www.curseforge.com/download/app), open
   **World of Warcraft** and choose your **Forever** installation.
2. Search for **SilkRoad** and click **Install**. Or open the
   [SilkRoad project page](https://www.curseforge.com/projects/1806315) and click **Install**.
3. Start the game, or type `/reload` if it's already running.

The app keeps SilkRoad up to date; there's nothing to copy by hand.

### Manual download

1. Download the latest zip from the
   [SilkRoad project page](https://www.curseforge.com/projects/1806315) (**Files**) or from
   [GitHub Releases](https://github.com/Tentts/wow-silkroad/releases).
2. Extract it into the AddOns folder, so you end up with `AddOns\SilkRoad\SilkRoad.toc`:

   ```
   World of Warcraft\_forever_\Interface\AddOns\
   ```

3. Start the game, or type `/reload` if it's already running, and check that SilkRoad is
   enabled in the AddOns list on the character screen.

## Getting started

1. Type **`/silkroad`** (or **`/silk`**), or click the minimap button.
2. Open the **auction house** once. SilkRoad scans it automatically and fills in auction prices.
3. Go to **Recipes**, pick a profession and sort by **Sell to** to see the most profitable
   crafts first.
4. Want to level up? Open **Leveling Guide**, pick the profession and follow the steps.
5. Right-click a recipe and choose **Add to a buy list...**, then buy the list from the
   **Buy Lists** tab of the auction house. Or, with the auction house and a profession open,
   press **Search materials** on the recipe you're looking at.
6. Looking for better gear? With Poise, Pawn or Zygor installed, open **Upgrades** and pick a
   type and a slot, or use the **Upgrades** tab of the auction house.
7. Going farming? Open **Income** and press **Start a farming session** to see how much gold it gives.
8. Optional: set a key in **Settings > Key bindings** to open SilkRoad instantly.

## How prices are worked out

All prices are per item, in copper, shown in gold, silver and copper.

| Price | Where it comes from |
|---|---|
| **Auction price** | Lowest buyout from SilkRoad's latest scan of your auction house, or Auctionator's price if it has one and SilkRoad doesn't. You can prefer one source in Settings, or use the average of the 5 or 10 cheapest offers. |
| **Vendor sell price** (what a vendor pays you) | The game's item data. |
| **Vendor buy price** (what a merchant charges) | In order: a price SilkRoad recorded at a merchant, one Auctionator recorded, or the game's item data for items vendors are known to sell (via QuestieDB). |
| **Material cost** | Per reagent, the cheaper of its vendor buy price and auction price. The vendor price only counts when vendors always sell the reagent: a merchant seen selling it with unlimited stock, or at least 3 regular vendors listed in QuestieDB (it can't tell limited-stock offers apart, and event vendors such as the Darkmoon Faire's don't count). Soulbound reagents nobody sells count as 0 (marked with a lock). Left empty when another reagent has no price at all. |
| **Raw cost** | Material cost with every craftable reagent crafted instead: by a recipe of the same profession, or of another profession your character knows. A reagent that has a price is bought when its own materials can't be priced (Light Leather rather than Ruined Leather Scraps nobody sells). |
| **AH profit** | Auction price × quantity made, minus the auction house cut (5% by default, adjustable), minus material cost. |
| **Vendor profit** | Vendor sell price × quantity made, minus material cost. |

> [!NOTE]
> The skill needed to learn a recipe is exact for recipes taught by a pattern, plan or
> formula. For trainer recipes the game data doesn't contain the requirement, so SilkRoad
> shows the closest value, marked with `~`.

## Commands

| Command | Does |
|---|---|
| `/silkroad` or `/silk` | Opens or closes the window |
| `/silkroad recipes` · `guide` · `upgrades` · `buylists` · `income` · `overview` · `prices` · `settings` · `about` | Opens a page directly |
| `/silkroad scan` | Scans the auction house (it must be open) |
| `/silkroad farm <item>` | Where to farm an item (a name, link or item ID) |
| `/silkroad track` | Shows or hides the farming session window |
| `/silkroad minimap` | Shows or hides the minimap button |
| `/silkroad reset` | Resets the window position and size |
| `/silkroad debug` | Toggles debug messages |
| `/silkroad version` | Prints the version |
| `/silkroad help` | Lists all commands |

## Languages

SilkRoad follows the game's language. **English**, **Brazilian Portuguese**, **Chinese**
(simplified and traditional), **French**, **German**, **Korean**, **Russian** and **Spanish**
(esES/esMX) are included; anything untranslated falls back to English. Recipe, item, profession and zone
names always come from the game in its own language.

> [!WARNING]
> **SilkRoad has only been tested in English.** In any other language, both the addon and its
> translation are untested, so something may be wrong or not work. Any feedback that helps fix or
> improve them is very much appreciated:
> [open an issue](https://github.com/Tentts/wow-silkroad/issues).

Something reads wrong in your language? See **[docs/TRANSLATING.md](docs/TRANSLATING.md)** for
how to correct it.

## Roadmap

- [x] Recipe list for every profession with costs, profits and where to sell
- [x] Recipe sources with waypoints and a zone map
- [x] Automatic auction house scanning
- [x] Known recipes from the spellbook
- [x] Tooltip prices, key binding, translations
- [x] Dynamic levelling planner with progress tracking and a shopping list
- [x] Cheapest, profitable and static levelling modes
- [x] Simple levelling guides for gathering professions
- [x] Recipe tracking in the objective tracker
- [x] Buy lists, bought from the auction house
- [x] Gear upgrades for each slot, from every source and at the auction house
- [x] Raw materials: Raw cost and raw buy lists for crafting every step
- [x] Where to farm any material: nodes, skinning, cloth, creatures and vendors
- [x] Income tracking, by day and by source
- [x] Farming sessions, timed, with the gold received and the loot
- [ ] What to farm, from auction house prices
- [ ] Farming routes
- [ ] Crafting queue
- [x] Every language the game comes in
- [ ] Other game versions, through the version layer

## Feedback

Suggestions and bug reports are welcome: [open an issue](https://github.com/Tentts/wow-silkroad/issues).

## Contributing

Bug fixes, features and translations are welcome. **[DEV.md](DEV.md)** explains how to run
SilkRoad from source, how the code is organised and how to test a change.

## Credits

- Recipe and item data: Blizzard's client tables, via [wago.tools](https://wago.tools).
- Recipe sources and vendor lists: [Questie](https://github.com/Questie/Questie)'s QuestieDB, read at runtime.
- Ore and herb node locations: [GatherMate2](https://www.curseforge.com/wow/addons/gathermate2)'s GatherMate2_Data, read at runtime.
- Herbalism requirements, training ranks and Forever's zone notes cross-checked against
  [wow-professions.com](https://www.wow-professions.com/forever/herbalism-leveling-guide)'s Forever guide (facts only).
- The static levelling mode's crafting order (recipes, skill ranges and counts) from
  wow-professions.com's Forever profession guides:
  [Alchemy](https://www.wow-professions.com/forever/alchemy-leveling-guide),
  [Blacksmithing](https://www.wow-professions.com/forever/blacksmithing-leveling-guide),
  [Cooking](https://www.wow-professions.com/forever/cooking-leveling-guide),
  [Enchanting](https://www.wow-professions.com/forever/enchanting-leveling-guide),
  [Engineering](https://www.wow-professions.com/forever/engineering-leveling-guide),
  [First Aid](https://www.wow-professions.com/forever/first-aid-leveling-guide),
  [Leatherworking](https://www.wow-professions.com/forever/leatherworking-leveling-guide) and
  [Tailoring](https://www.wow-professions.com/forever/tailoring-leveling-guide).
- Rank training requirements (books, quests, trainers, character levels) from
  [wow-professions.com](https://www.wow-professions.com/forever/cooking-leveling-guide)'s Forever profession guides (facts only).
- The beasts worth skinning in each zone, from [timesaver.gg](https://timesaver.gg/tools/wow-forever/professions/skinning)'s
  Forever skinning maps (facts only: which creatures, their levels).
- Ore, herb and skinning zones cross-checked against [wow.gg](https://wow.gg/professions/forever/mining)'s Forever
  gathering guides (facts only).
- Bundled libraries, unmodified, in `SilkRoad/Libs/`:
  - [LibStub](https://www.wowace.com/projects/libstub): public domain.
  - [LibAHTab](https://github.com/Auctionator/LibAHTab) by plusmouse: MIT (`Libs/LibAHTab/LICENSE`).
    Adds SilkRoad's tabs to the auction house window.

World of Warcraft is a trademark of Blizzard Entertainment, Inc. SilkRoad is a fan-made addon
and isn't affiliated with or endorsed by Blizzard.

## License

Released under the [MIT License](LICENSE). Bundled libraries keep their own licenses (see [Credits](#credits)).

The MIT License covers SilkRoad's own code and artwork. Game data such as recipe and item
names, IDs and icons comes from World of Warcraft and belongs to Blizzard Entertainment; it
isn't covered by this license.
