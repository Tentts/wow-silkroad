# AGENTS.md

Guidance for anyone, human or coding agent, working on SilkRoad. The
[README](README.md) is for players: what the addon does and how to use it.
[DEV.md](DEV.md) is for developers: setup, layout, architecture, tests, game data and
releases. This file covers the rules the code follows, the patterns to reuse, the
mistakes not to repeat and how to work on the repository.

## Picking the project up

1. Read this file, then [DEV.md](DEV.md) ("Setting up" and "Research sources").
2. Run the tests once (`scripts/test.ps1`): the first run sets up everything they need.
   They must pass before and after every change.
3. Check where things stand: `git log --oneline -15 dev`, `git branch` (unmerged work),
   and [State and next steps](#state-and-next-steps) below.
4. Work on a branch from `dev`, following [Workflow](#workflow).

## The project

SilkRoad is a crafting and trading addon for **World of Warcraft: Forever**
(game type "camelot", interface `16001`, Midnight 12.x UI APIs with Classic
content). Current version: **0.10.2** (`SilkRoad/SilkRoad.toc`). Repository:
<https://github.com/Tentts/wow-silkroad>, released on CurseForge as "silkroad".

Pages in the SilkRoad window, in sidebar order:

| Page | File | What it does |
|---|---|---|
| Overview | `Modules/Overview.lua` | Dashboard |
| Recipes | `Modules/Recipes.lua` | Every recipe of every profession: sources, Cost, Raw cost, prices, profits, Sell to; Known only filter; favorites starred; right-click menu |
| Leveling Guide | `Modules/Guide.lua` | Crafting planner with three modes (Cheapest, Profitable, Static guide), gathering guides with map waypoints, training milestones (Forever: Journeyman 75, Expert 150, Artisan 225; books, quests, specific trainers and levels from `ContentData.training`), specialization selector (`ContentData.specializations`), keeping the route and swapping steps, shopping list |
| Upgrades | `Modules/Upgrades.lua` | Gear better than what's worn, for a type and slot picked in the auction house's menu; filters by level, source and name; only with an addon that scores gear |
| Buy Lists | `Modules/BuyLists.lua` | Create, rename, copy and delete buy lists and their items (managing only, no buying); item name suggestions |
| Income | `Modules/Income.lua` | Gold tab: cards, chart (total or daily income, by range and character), income and spending by source. Farming sessions tab: the current one and the last 50 |
| Price Database | `Modules/PriceDatabase.lua` | Item price lookups (with name suggestions, and how many were on sale) and recent lookups |
| Settings | `Modules/Settings.lua` | General, Prices, Upgrades, Income, Key bindings and Data tabs (pinned to the bottom) |
| About | `Modules/About.lua` | Version, project links (copyable boxes), how to open an issue; pinned under Settings |

In the auction house window (tabs added with LibAHTab). Each tab is built with
`SR.AuctionFrames` (`UI/AuctionFrames.lua`): `CreateTabPanel` covers the window from the
title to the money bar with its own background (else the previous Blizzard tab's boxes and a
skin's dividers show through), then a top bar at Blizzard's search bar height and
`Widgets.CreateInset` boxes from `CONTENT_TOP` down.

- **SilkRoad** tab (`UI/AuctionHouseTab.lua`): scan status, Scan now, auto-scan, shortcuts.
- **Buy Lists** tab (`UI/AuctionHouseBuyLists.lua`): buys a list item by item through
  `Core/AuctionBuyer.lua`, and manages lists (new, rename, copy, delete, add items, amounts).
  Vendor-sold items are tagged, warned about on the card and skipped by Next item. It also
  shows the **temporary list** (`BuyLists.TEMP_ID`, memory only, not in `GetLists()`), filled
  by `Tab:SearchRecipe` and kept with `BuyLists:SaveTemporary`.

- **Upgrades** tab (`UI/AuctionHouseUpgrades.lua`): searches the auction house for upgrades by
  type, slot and level (`Core/AuctionUpgrades.lua`) and buys the selected one. It shares
  `SR.AuctionBuyer` with Buy Lists: each tab selects its item again when shown.

Gear upgrades: `SR.GearData` (generated) says which gear exists, `Sources:GetKinds(itemID)` where
it comes from, and `Core/Upgrades.lua` loads its stats from the client and rates it. Scores come
from `SR.Scores` (`Core/Scores.lua`): Poise, Pawn or Zygor, never SilkRoad's own weights (Poise's own comparison too, `Verdict`: weapons as a pair),
chosen with `upgrades.scoreSource` ("auto" = the one installed; several and none chosen: a dialog
at login, `Widgets.Choose`). Calls into those addons go through `pcall`, a score of nil means "ask
again later" (`Views.NewUpdater`), and `SetBudget` limits how many they work out at a time. With none installed (`Scores:IsAvailable`)
the page (`IsAvailable` and `unavailableText` in its registration) and the auction house tab are
greyed out, with a tooltip saying why. The menu
(`Upgrades:GetCategories`) follows Blizzard's `Camelot/Blizzard_AuctionData.lua`: type, then slot,
less what the class can't use (`SR.GearRules`).

Shift-click on a learned recipe's row (Recipes and Leveling Guide) opens it in the
professions window (`SR.UI:OpenInProfession`, `SR.Game.OpenRecipe`) and closes SilkRoad's.

The recipe right-click menu (`UI/RecipeMenu.lua`), shared by Recipes and Leveling Guide:
Track in objectives / Stop tracking, Add to / Remove from favorites, Add to a buy list...,
Add raw materials to a buy list... (only when something can be crafted), Where to farm the
materials... (a reagent or raw material), Where to get it. The Leveling Guide adds its own
through `ShowRecipeMenu`'s `extra`: Use another recipe..., Back to the suggested recipe.
Adding to a buy list adds every reagent; a notice (`Widgets.Notice`) lists the ones a
merchant was seen selling.

Where to farm an item (`Core/Farming.lua`, shown by `SourcePopup:ShowItem`): nodes that give
it (`GatheringData.yields`, GatherMate2 zones and spots), skinning and cloth tiers by creature
level (`leather`, `cloth`; skinning rows start with the zones of `skinnable`'s beasts, their
QuestieDB spawns grouped by `Farming:BeastZones`), QuestieDB creatures (`Sources:GetItemSources` with `perZone`: a row
per creature and zone, every spawn there, and a row for all of a zone's creatures together),
containers, quests and vendors, and recipes that make it, with what buying it would take on
top. Rows with spots get camps (`SR.Places:Camps`) named by subzone (`Places:Describe`, from the
map overlays' area IDs and hit rectangles); the waypoint goes to the biggest camp.
Opened from the recipe menu, buy list item menus, the Guide's shopping list, the Price
Database (**Where to farm**) and `/silkroad farm <item>`.

Item tooltips (`UI/Tooltip.lua`): vendor and auction prices (mode: off, single, stack,
both; Shift swaps single and stack) and the recipes that use the item (mode: off,
favorites, learned, all), plus an optional last line with the auction price's age
(`tooltipDataAge`, off by default; `Prices:GetAuctionPriceAge`, `Util.TimeAgo(t, true)`
shows minutes between 1 and 2 hours), and an optional line under the auction price with
how many were on sale in SilkRoad's last scan (`tooltipQuantity`, off by default;
`Prices:GetAuctionQuantity`, SilkRoad's scans only, since Auctionator's API doesn't give it;
the Price Database shows it too). Favorites are the game's own profession favorites
(`C_TradeSkillUI.IsRecipeFavorite`, learned recipes only), kept in step both ways, plus
SilkRoad's own for unlearned recipes, in `SilkRoadDB.favoriteRecipes`.

Full bags while looting (`Core/BagSpace.lua`, `UI/BagGlow.lua`, off by default): on the
"Inventory is full" UI error with a loot window open, the cheapest bag stacks worth less
than the best loot glow red. Slot buttons are found with `SR.Game.ForEachBagButton`
(any frame answering `GetBagID`, so bag addons work too); glows are kept in a weak table,
never stored on the buttons.

Gold (`Core/Income.lua`): `PLAYER_MONEY` says the gold changed, not why. `SR.Game.WatchMoney`
(`Game/ForeverIncome.lua`) gives hints (source, exact amount or nil) and `GetMoneyContext` the window
open; `Income` matches them half a second later (`Settle`), exact amounts first, and files the rest as
"other", after `GetGainSource` (coins in a loot window, "Received..." messages). `/silkroad debug` prints what
nothing explained. Never add a guess: a change made without SilkRoad is `untracked`, not income. Days are the
server's (`SR.Game.GetServerDay`), never the PC's. A login starts a gaming session, a `/reload` or a
loading screen doesn't. The footer of the main window shows the session's result.

Farming sessions (`Core/FarmSession.lua`, window in `UI/FarmWindow.lua`, `/silkroad track`): only real gold
counts: everything received, by source (`farm.sources`), with what was spent beside it, never taken off. Looted
items never add to it: their prices are only listed (`GetItems`), nil when unknown: shown as "?", never 0.
The clock is made of server times (`resumedAt`), so it survives a `/reload`; `savedAt` is where a logout stops
it. Loot is watched (`SetLootWatching`) only while a session runs. The window isn't in `UISpecialFrames`,
on purpose, and ticks only while shown. Its loot list is hidden until asked for (`farm.showItems`) and shows
vendor and net auction prices apart (`GetUnitPrices`), marked with `DescribeSupply` when few are on sale.

Blizzard's professions window (`UI/ProfessionPrices.lua`): a panel under the reagents of
the recipe shown, with materials, raw cost, auction and vendor prices and profits. It
post-hooks the schematic form's `Init` through `SR.Game.HookRecipeView` (which hooks a
form only once, so this component owns it). While the auction house is open it also shows
**Search materials** (the recipe's reagents on the temporary list), even with prices off.

On login (`Core/AuctionScanner.lua`, `Scanner:ReportDataAge`): a chat warning when the
auction house's prices are more than 3 hours old, or when it has none but others do. Logins
without Auctionator (`Scanner:AdviseAuctionator`) show a notice (`Widgets.Advice`): SilkRoad's
scanner is in alpha and Auctionator is advised; "Don't show this again" turns it off.
Clients in any other language than English first get `Core/TranslationNotice.lua`'s: only English has
been tested, feedback is welcome. One notice at a time: the second opens when the first is closed.

## Layout

```
SilkRoad/          the addon (copied or linked into Interface\AddOns)
  Core/            version-agnostic services (components)
  Game/Forever.lua SR.Game adapter: every Forever-specific API call (list in its header)
  Game/ForeverIncome.lua  the adapter's gold, mail, loot, server clock and away functions
  Data/Forever/    Recipes.lua, MapOverlays.lua, Gear.lua, Suffixes.lua and GuideRoutes.lua (generated, don't edit by hand), Gathering.lua (nodes, yields, leather, cloth), Content.lua and GearRules.lua (hand-kept)
  UI/              window, DataTable, Widgets, Themes (the looks, as data), Skin (draws them), tooltips, AH tabs, menus, suggestions, glows
  Modules/         one file per page
  Locales/         enUS.lua (base) and one file per translation (deDE, esES, frFR, koKR, ptBR, ruRU, zhCN, zhTW)
  Libs/            LibStub, LibAHTab (unmodified)
tools/             generate_data.py (game data from wago.tools), fetch_guides.py (static
                   levelling routes), locales.py (translation audit)
tests/             wow_mock.lua (mock client), scenario.lua (the test run), gear_text.lua (gear tooltips in every language), themes.lua (switching themes), smoke_test.py (runner)
scripts/           link-addon.ps1, test.ps1
docs/              FOREVER_API_NOTES.md (API research), TRANSLATING.md, PROJECT_DESCRIPTION.md (texts for the CurseForge and GitHub pages)
media/             artwork and branding (icon.png); not shipped in the addon folder
CHANGELOG.md       release notes of the version being released (uploaded as-is)
.pkgmeta           packager config: the release zip holds only SilkRoad/
.github/workflows/ release.yml: packages tagged versions for CurseForge and GitHub
```

Load order is the TOC: Locales, `Core/Init.lua`, the Game and Data layers, Core services,
UI, then Modules. New files must be added to `SilkRoad/SilkRoad.toc`.

## Rules

1. **Version-agnostic core.** `Core/`, `UI/` and `Modules/` must not call
   version-specific game APIs directly. They go through `SR.Game` (`Game/<Flavor>.lua`)
   and read game data from `Data/<Flavor>/`. Both return early unless they match
   `SR.flavor`, which `Core/Init.lua` detects from the interface number. To support
   another game version, add a flavor, an adapter and a data folder. (The auction
   scanner still reads other addons' `C_AuctionHouse.ReplicateItems` scans directly;
   don't add more of that.)
2. **Every visible string goes through `L`.** Short text uses its English text as the
   key (`L["Buy Lists"]`). Long text uses a symbolic key defined in `Locales/enUS.lua`
   (`L.BUYLISTS_DESC`). Add the translation to **every** file in `Locales/` (every
   language the game has) in the same change; the test fails on undefined symbolic keys, unused or
   repeated translations and mismatched placeholders or colour codes, and reports missing ones. Use `L[...]` with a literal key so `tools/locales.py` can see
   it (for a table of labels, look them up when building it: `{ x = L["..."] }`). Game
   names (recipes, items, zones) come from the game and are never translated.
3. **Purchases only from clicks.** Buying (`StartCommoditiesPurchase`, `PlaceBid`) is
   restricted to hardware events. Code never buys on its own: Buy asks for a quote,
   Confirm buys exactly the quoted quantity, and any change drops the quote.
4. **Don't taint Blizzard UI.** Add auction house tabs with LibAHTab, not PanelTemplates.
   Prefer our own frames over calling methods on Blizzard frames; post-hook
   (`hooksecurefunc`) rather than replace; keep per-frame state in our own (weak) tables,
   not as fields on Blizzard frames; never call Blizzard-only functions (see Pitfalls).
5. **Copyright.** Use facts only from guide sites (wow-professions.com, wow.gg): numbers,
   zones, requirements, and the crafting order of a levelling guide (recipes, skill ranges,
   counts). Never copy their text, comments or pages. Credit sources in the README.
6. **Keep spellbook recipe detection.** Known recipes come from `C_SpellBook.IsSpellKnown`
   and from profession windows, by recipe ID. Forever's windows don't reliably say which
   profession they show, so don't rely on that.
7. **Never take the keyboard on SilkRoad's windows.** Escape closes them through
   `UISpecialFrames` only (as Questie, Baganator and Auctionator do). See Pitfalls.

## Patterns

- **Components:** `SR:NewComponent("Name")` with optional `OnInitialize` (saved
  variables ready) and `OnEnable` (player in the world). Reached as `SR.Name`.
- **Events:** `SR:RegisterEvent(event, function(event, ...) end)`. Event names by purpose
  are in `SR.Game.events` and `SR.Game.auctionEvents`.
- **Messages:** `SR:Fire(name, ...)` / `SR:RegisterCallback(name, fn)`: `SETTING_CHANGED`,
  `PRICES_UPDATED`, `RECIPES_UPDATED`, `SKILL_CHANGED`, `SCAN_STATUS`, `ITEM_INFO_RECEIVED`,
  `BUYLISTS_UPDATED`, `AUCTION_BUYER_UPDATED`, `UPGRADES_CHANGED`, `AUCTION_UPGRADES_UPDATED`,
  `INCOME_RECORDED`, `INCOME_UPDATED`, `FARM_UPDATED`. The main window refreshes its page on
  settings, prices, recipes and buy list changes (debounced).
- **Pages:** `SR.UI:RegisterPage{ id, order, title, description, icon, placement, IsAvailable, unavailableText }`, then
  `Page:OnCreate(frame)` (built on first open) and `Page:Refresh()`. Pages with
  `placement = "bottom"` stack upwards from the bottom in `order` (About 990 sits under
  Settings 1000).
- **Tables:** `Widgets.CreateDataTable(parent, config)`. Columns can have `format`,
  `kind` (money, price, profit, item...), `onClick` and `tooltip`. Config can have `onRowClick(row,
  mouseButton, rowFrame)`, `onRowEnter`, `onRefresh`. `tbl:SetSelected(predicate)` before
  `SetRows` highlights rows. `fillWidth = true` keeps no space for the scroll bar while every row fits. Right-clicking a clickable cell goes to the row's menu.
- **Look:** windows built on `ButtonFrameTemplate` call `Widgets.DressWindow(frame)`; boxes come
  from `Widgets.CreateInset(parent, atlas, role)` / `DressInset(inset, atlas, role)`; controls from the
  `Widgets` factories and DataTable. All of them hand what they make to
  `SR.Skin:Add(kind, object, options)` (`UI/Skin.lua`), which draws the theme on it, now and when it
  changes: call it for a hand-made control too. Colour your own textures with
  `SR.Skin:Color(texture, role)` (roles in `Themes.COLORS`), never `SetColorTexture` with a fixed
  colour that should follow the theme; titles in gold get `Add("Title", label)`.
- **Themes** (`settings.theme`, `UI/Themes.lua`) are data only; `Themes.COLORS` and "forever" are the
  look with nothing drawn over the game's art, and `tests/themes.lua` checks it comes back whole. "auto",
  the default, is EllesmereUI's look when that addon hands over its skinning functions, else
  "forever". EllesmereUI's can't be taken off, so leaving it needs a reload (`Skin:NeedsReload`); an
  unknown or unavailable theme shows the default and keeps the setting. A theme covers SilkRoad's own
  frames only: its tabs inside the auction house (`panel`, always opaque: Blizzard's boxes are behind)
  and its box in the professions window (`embedded`), but not the tab buttons, which match Blizzard's
  row (`Skin:WithEllesmere`), nor the game's dialogs and tooltips. A new theme: a table in
  `Themes.list`, its id in `Themes.ORDER`, only art the Forever client has.
- **Charts:** `Widgets.CreateChart(parent)`, then `chart:SetData(points, "line" | "bars")` (`UI/Chart.lua`).
- **Widgets:** `CreateButton`, `CreateCheckbox`, `CreateDropdown`, `CreateMultiDropdown`, `CreateInput`,
  `CreateSearchBox`, `CreateHeader` (set text with `header.Text`), `CreateTabBar`,
  `Confirm(text, onAccept)`, `Prompt(text, default, onAccept, numeric)`, `Notice(text)`
  (OK only), `Advice(text, onClose)` (Okay plus "Don't show this again",
  `onClose(dontShowAgain)`), `Choose(text, options, onPick)` (a button per answer), `AttachTooltip(frame, title, body)`,
  `AttachItemSuggestions(editBox, onPick)`
  (item name suggestions while typing, from `SR.ItemSearch:Find(text, limit)`;
  `SR.ItemSearch:FindByName(text)` for a full name typed without picking).
- **Settings page controls** go through `self:Track(control)` so Refresh updates them; the
  scenario unpacks `settingsPage.controls` in order, so a new control there means
  updating that `unpack` line in `tests/scenario.lua`. New settings need a default in
  `DB.ACCOUNT_DEFAULTS.settings` and an entry in `SETTING_PATHS` (reset notifies them).
- **Key bindings** all go in Settings' own Key bindings tab, grouped by purpose (`KEY_GROUPS`), never in the
  tab of the feature they're for. A new one needs an entry in `Bindings.xml`, an action and a
  `BINDING_NAME_` in `Core/Bindings.lua`, and a line in `KEY_GROUPS`.
- **Menus:** `SR.Game.ShowMenu(owner, title, options, onPick)` for flat context menus.
- **Sources windows:** `SR.SourcePopup:ShowSources(title, info, sources, needsQuestie, footer)`
  for any list of sources; `ShowItem(itemID)` for where to farm an item. Clicking a row
  selects it and draws its zone on the map beside the list (`Widgets.CreateMapView`, tiles
  from `SR.Game.GetMapArt`): `points` (percent) as dots, `x`, `y` as the large waypoint dot.
  The zone is `mapID`, else `Sources:GetMapID` (Questie's zone table for `areaID`). **Set
  waypoint** is the only thing that sets one; `kind = "craft"` shows its recipe's sources.
- **Average prices:** `settings.auctionPrice` ("lowest", "average5", "average10") and
  `ignoreExtremeOffers`. `Core/AuctionOffers.lua` reads offers after a summary scan, one search per
  item (plan and buy list, favorites and tracked, known recipes), and saves all four averages in the
  item's market entry; other addons' full scans give them for everything but gear. It must never
  search while the player uses the auction house (`IsPlayerBusy`), and buying never uses averages.
  `Prices:GetAuctionPrice` applies them, `Prices:DescribeAuctionPrice` says which price it is.
- **Few on sale:** `Prices:GetSupply(itemID, needed, variant)` ("none", "short", "few" or nil) and
  `DescribeSupply` for the words. Show it with `MarkPrice` and `AddSupplyLine`; a table row's
  `supplyWarning` marks its `kind = "price"` columns and explains itself in the default item
  tooltip. `needed` is what's left to buy. It only warns: costs and plans don't change. SilkRoad
  counts units, not listings, so never write "few listings".
- **Prices:** always through `SR.Prices` (`GetAuctionPrice`, `GetNetAuctionPrice`,
  `GetVendorBuyPrice`, `GetVendorSellPrice`, `GetAcquireCost`). QuestieDB vendor lists are
  trusted for vendor *prices* only; "sold by vendors" (`Prices:IsSoldByVendor`) needs a
  merchant actually seen selling the item with unlimited stock (SilkRoad's records or
  Auctionator's). Costs (`GetAcquireCost`) only use `Prices:GetStandingVendorPrice`: a
  merchant seen with unlimited stock, or at least 3 regular vendors in QuestieDB
  (`Sources:CountVendors`, which leaves out `ContentData.eventVendors`, the Darkmoon Faire and
  holiday merchants; `Merchants` doesn't record those either). `Prices:IsBound` tells soulbound items (generated data, else the client).
- **Recipes:** `Recipes:Evaluate(recipe)` gives cost, rawCost, steps, raw materials, sale
  prices and profits. Soulbound reagents nobody sells count as 0 (source `"bound"`,
  `bound` / `rawBound` set, shown with `Recipes.BOUND_ICON`); buy lists leave them out.
  The planner still treats them as unpriced, since they can't be bought. `Recipes:Breakdown(recipe, crafts, exact)` breaks a recipe down to raw
  materials. Skill-up thresholds come from `Recipes:GetSkillLevels(recipe)` (yellow, grey,
  points per skill-up): the game data corrected by the colours the professions window
  showed (`relativeDifficulty`, `SilkRoadDB.recipeColors`); never read `recipe.yellow` /
  `recipe.gray` directly. The planner ranks recipes with `RankingCost` (resale wins back at
  most 75% of the materials), so a profitable craft never counts as free. That is the cheapest mode: the profitable
  mode drops the limit (a profit counts for at most 4 crafts per point), and the static
  mode follows `SR.GuideRoutes` instead of choosing (`settings.guide.mode`). In both
  price-based modes green gear (`SR.Game.IsGear`, `Recipes:GetGreenLevel`: halfway from
  yellow to grey, rounded down, as colours seen in game confirm) only
  fills points nothing else gives: nobody can sell that many copies. Bulk goods count.
  Recipes needing a specialization (`recipe.requires`, its spell) only count with that
  specialization (`Recipes:GetSpecialization(skillLine)`: the Guide's choice, else the one
  the character knows; `Recipes:SpecializationAllows`).
- **Kept routes and swaps:** the Guide page saves them in `SilkRoadCharDB.guideRoutes` (choices
  only, never prices) and passes them to `Planner:Plan` as `options.fixed` and `options.swaps`; the
  planner never reads saved data. At each skill point a swap goes first, then a kept step, then the
  best recipe. Both hold whatever the availability; points where one can't be used are planned
  again and listed in `plan.changes`. `plan.saving` is what a new route would save of what's left
  to pay. While a route is kept its `basis` stands in for the settings: read them with
  `Page:Option`, `Page:Resale` and `Page:Specialization`, never `settings.guide` directly.
  `Planner:Alternatives` offers the swaps, `Planner:RouteToKeep` makes the list to save, and
  `Recipes:ForgetDroppedRoutes` clears a profession that was dropped.
- **Comparing text:** `Util.Lower(text)` for names and anything typed; `string.lower` only knows A-Z,
  so keep it for text that is always English (slash commands, keys). `strlenutf8` counts characters.
- **Items:** `Util.GetItemDisplay(itemID)` for name, icon and quality (it asks the client
  for uncached items). Only react to `GET_ITEM_INFO_RECEIVED` for items requested through
  `Util.RequestItem`, because the client sends thousands of these.
- **Saved data:** defaults and the documented schema are in `Core/Database.lua`.
  Account-wide `SilkRoadDB`: settings, `markets[auctionHouseKey]` (auction prices per
  regional auction house, "PvP Horde"), `lastMarketKey`, `scanner`, `vendorPrices`
  (merchant prices = items sold by vendors), `recipes` (live recipes missing from the
  data), `recipeReagents` (materials that differ from the data's), `buyLists`, `favoriteRecipes`,
  `recipeColors`, `recentLookups`, `income` (each character's gold per day, by GUID). Per character
  `SilkRoadCharDB`: `knownRecipes`, `scannedProfessions`, `specializations`, `guideRoutes`, `upgradeProfiles`,
  `moneySession`, `farm`, `farmHistory`, `farmGoal`. Migrations of old saved data go
  in `DB:OnInitialize` (see the tooltip-setting and realm-market examples).

## Pitfalls (learned the hard way)

- **Lua multiple returns:** `local item, index = list and self:GetItem(list, id)` keeps only
  the first value (`index` is nil, and `table.remove(t, nil)` removes the **last** element).
  Call the function on its own line when you need more than one return value.
- **`SetScript("OnKeyDown")` turns keyboard input on** for that frame, which then swallows
  every key (Escape, movement) while visible. Call `frame:EnableKeyboard(false)` right after
  and enable it only while really capturing a key (Settings' key binding buttons, `Page:CreateKeyButton`).
- **Escape:** keyboard capture plus `SetPropagateKeyboardInput` broke W/A/S/D in game, and
  `RegisterGameMenuEscHandler` is Blizzard-only (errors on every Escape press). Use
  `UISpecialFrames` and nothing else.
- **Realm names:** with Forever's regional realms `GetRealmName()` is blank; always file
  per auction house through `SR.Game.GetAuctionHouseKey()` / `SR.DB:GetMarketKey()`.
- **Merchants and QuestieDB:** limited-stock offers (`numAvailable >= 0`) and event vendors
  (Darkmoon Faire) aren't vendor items; QuestieDB lists them as vendors anyway, so it can't
  decide "sold by vendors", and its price only counts for costs with 3 or more regular vendors.
- **`ItemSparse` lacks some items:** items only in the `Item` table are either sent by the
  server (Demon Forged Breastplate's product) or removed from Forever (Thorium Greatsword's
  plans). A recipe is kept when a trainer or an `ItemSparse` item teaches it, whatever its
  product; products and reagents without a row are in `serverItems`, so always allow for a
  missing `SR.StaticData.items` row and fall back to the client (`Util.GetItemDisplay`,
  `Prices`).
- **Forever data only:** Forever's client tables still carry Classic and Season of
  Discovery rows (the generator drops Season of Discovery categories and recipes only
  removed items teach). QuestieDB's Forever build is Classic Era data with Forever
  corrections: its drops still list Zul'Gurub and Ahn'Qiraj creatures, and the client keeps
  those maps, so `Data/Forever/Content.lua` lists the instances Forever doesn't have and
  `Sources` skips them; coordinates go through `LibQuestieDB.EraToForever`.
- **Materials go stale:** Blizzard's hotfixes change recipes' reagents between releases (217 of them
  in December 2026). Opening a profession compares each recipe with the game (`Recipes:CheckReagents`,
  a few per frame, once per session) and saves the differences until the data is newer. Always read
  `recipe.reagents`, never the data's rows, and regenerate the data before a release.
- **Gear variants:** a random suffix ("of the Bear") is part of the item link and of the auction
  house's item key, not of the item ID. Its stats aren't in `C_Item.GetItemStats` of the plain
  item, nor in a tooltip made from the item key (`SetItemKey` shows the plain item):
  `SR.Game.ReadGear(itemID, itemKey)` and `SetGearTooltip` use a listing's link
  (`C_AuctionHouse.GetItemKeySampleLink`), as Blizzard does. Never compare gear by ID alone.
- **Tooltip text isn't English with other words:** order, spaces, commas and class names (one for men,
  another for women) change with the language: "체력 +7", "+7耐力", "+7 p. de aguante". Build patterns from
  the client's global strings (`ClassAllowed` in `Game/Forever.lua`), never from what English looks like,
  and read no text when the game gives the number: `C_Item.GetItemStats` of a variant's link has its suffix's stats. `tests/gear_text.lua` runs with Blizzard's strings for all ten languages.
- **Variant prices:** suffixes share the item ID, so an auction price by ID is the lowest of all
  variants. Pass `SR.Game.GetVariant(itemID, link, title)` to the `SR.Prices` auction functions for
  the exact one (nil when unknown; never show another variant's). Variants are filed by suffix
  number (`SR.SuffixData`: the first of a suffix's bonus IDs, the same in every language) in
  `markets[key].auction[itemID].variants`. Links carry a bonus ID; item keys only lead to a name, which
  the server sends, so the scanner matches names (`GetSuffixesByName`) just after a scan. Auctionator's by-link price falls back to the item's: ask
  `IsAuctionDataExactByItemLink` first.
- **Class rules aren't Classic's:** Forever's rogues use one-handed axes and its druids polearms. Check
  `SkillLineAbility` and `SpellEquippedItems` on wago.tools before changing `Data/Forever/GearRules.lua`.
- **200 locals:** `tests/scenario.lua` is at Lua's limit of local variables for one function; new
  steps go in a `do ... end` block or, when long, in a function of their own.
- **Settings tables get replaced:** `DB:ResetSettings` makes new sub-tables, so a control that kept
  `local settings = SR.DB.settings.guide` writes to a dead one until a reload. Look it up inside
  each function.
- **Local tables in tests:** `local market = SR.DB:GetMarket()` captured early goes stale
  after a data wipe replaces the table; fetch it again inside each test step.
- **Writing Python edit scripts in bash heredocs:** long heredocs with quotes can break the
  shell; write the script to a file and run it, and use raw strings or `\\` for `\` in TOC
  paths (`Core\\Foo.lua`).

## Testing

Run before every commit:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/test.ps1
```

or, once set up, `tests/.venv/Scripts/python -I tests/smoke_test.py --api tests/.api/Resources`.

The runner loads the addon in real Lua 5.1 (lupa) against `tests/wow_mock.lua` and runs
`tests/scenario.lua` (about 3,200 checks, and 200 more in `tests/themes.lua`), first as an English client and then as a Spanish one,
then opens every page on a client of each other language.
It also:

- checks every global, widget method, template and atlas (`SetAtlas`) used against Ketho's
  BlizzardInterfaceResources for the Forever branch. Names that exist in the game but are
  missing from those lists, and were checked in Blizzard's UI source, go in
  `VERIFIED_BY_SOURCE` in `tests/smoke_test.py` (with the source file in a comment);
- runs the translation audit (`tools/locales.py`);
- rejects anchor mistakes (for example `TOPLEFT` plus `RIGHT` on one region: use
  `SetWidth` or `TOPRIGHT` instead) and accidental globals.

When you add a feature, extend the mock with any new API it needs (assert the argument
types the real API expects) and add scenario steps for it. A bug fix gets a test that
fails on the old code: check it does (`git stash` the fix, run, `git stash pop`).

Mock helpers (`M` in the scenario): `M.Click(widget, button)`, `M.RunScript(widget, script,
...)`, `M.RunTimers()` (timers due within a short wait), `M.Advance(seconds)` (moves the
clock and runs timers), `M.FireEvent`, `M.AcceptPopup(text)` (types `text` into a prompt
first), `M.PickContextMenu(index or label)` (prefer labels), `M.PickDropdown(dropdown,
index)`, `M.Type(editBox, text)` (typing with userInput), `M.PressKey(editBox, key)`
("UP", "DOWN", "ENTER", "ESCAPE"), `M.LoadAuctionHouseUI` / `M.OpenAuctionHouse` /
`M.CloseAuctionHouse`, `M.LoadProfessionsUI`, `M.CreateBagButton(bag, slot, hidden)`.
State to set: `M.bags`, `M.containerItems`, `M.loot`, `M.merchant`, `M.npcID` (the open
merchant), `M.browse` (browse
searches; `M.browseQuery`, `M.browseFails`, `M.browseSilent`), `M.gear`, `M.equipped`, `M.suffixes`, `M.class`, `M.replicate` (other addons' full scans),
`M.ahListings`, `M.ahNotCommodity`, `M.tradeSkill` (with `colors`), `M.professions`,
`M.nativeFavorites`, `M.regionalRealms`, `M.gameRules`, `M.faction`, `M.modifiers`,
`M.inCombat`, `M.mouseOver`, `M.tooltipInfo`, `M.money`, `M.mail`, `M.repairCost`, `M.repairMode`,
`M.lootFrom`, `M.fishing`, `M.zone`, `M.afk`, `M.serverOffset`, `M.secret` (values the game hides).

Debugging a test: the runner prints the addon's chat output only when a check fails, so
to see values, `check(false, "DEBUG" .. string.char(10) .. text)` temporarily. The scenario
ends with `return checks`; new steps go before it (usually before an existing `step(...)`).
Visual layout still needs a `/reload` in game.

## Workflow

- **Branches:** `dev` is the development branch; `master` holds released code.
  - One **feature branch** per change (`feature/...`, `fix/...`, `docs/...`, `chore/...`),
    created from `dev`.
  - Feature branches merge into **`dev`**, only when the maintainer asks, as a fast-forward
    (`git merge --ff-only`; rebase the branch on `dev` first if needed). Delete the branch
    after merging.
  - `master` only receives `dev`, from time to time, when the maintainer asks. Never merge a
    feature branch straight into `master`.
  - **Push only when asked.** "Merge it" means into `dev`; pushing is a separate request.
- Commit messages: a short summary line and a body explaining the change. No
  co-author or "generated with" lines for coding agents, in commits, tags, pull
  requests or release notes: the changelog on CurseForge is built from commit messages.
- Keep the README (features, commands, roadmap), `docs/PROJECT_DESCRIPTION.md` (the CurseForge and
  GitHub texts, pasted there by hand; CurseForge's in Markdown, never HTML), DEV.md (layout, architecture, testing)
  and this file current when features change. The README is for players: keep code
  details, tooling and release mechanics out of it.
- **Versions:** don't bump on your own initiative. When a bump is asked for, raise only
  the last number (0.7.6 → 0.7.7) unless the maintainer says otherwise. A bump touches
  `## Version` in the TOC, the README badge, the version here and the version checks in
  `tests/scenario.lua`.
- **Releases:** only when the maintainer asks. On a `chore/release-<version>` branch from
  `dev`: bump the version and rewrite `CHANGELOG.md` with the notes for that version only
  (the packager uploads the whole file as the release notes; write it for players, what's
  new, changed and fixed, never commit hashes or internal details). Merge it into `dev`,
  then `dev` into `master`, push both, and push an annotated tag `v<version>` (matching
  `## Version`) on `master`: `.github/workflows/release.yml` builds the zip and uploads it
  to CurseForge and GitHub Releases. `-beta1` / `-alpha1` suffixes make beta / alpha files.
  Check the build: <https://github.com/Tentts/wow-silkroad/actions> (or the public API,
  `api.github.com/repos/Tentts/wow-silkroad/actions/runs`). New top-level development
  files or folders must be added to the `ignore` list in `.pkgmeta`.
- `tools/fetch_guides.py --refresh` regenerates `Data/Forever/GuideRoutes.lua` when
  wow-professions.com updates its guides; check what it reports.
- `tools/generate_data.py` regenerates `Data/Forever/Recipes.lua`, `Gear.lua`, `Suffixes.lua` and `MapOverlays.lua`
  (every zone map's painted areas: drawn by the sources window's map with no fog, and the
  subzone names of its camps) after a game patch; never edit those files by hand.

## Forever quirks worth knowing

Details are in `docs/FOREVER_API_NOTES.md`.

- SilkRoad's own scan is a summary scan, like Auctionator's default: an empty
  `SendBrowseQuery`, then `RequestMoreBrowseResults` until `HasFullBrowseResults`. No
  15-minute limit, so it can be retried any time; it fails on `AUCTION_HOUSE_BROWSE_FAILURE`,
  when any other browse search replaces its results (hooked), when the AH closes, or after
  60 s without an answer. Only completed scans set `lastScan`. Automatic scans run when the
  last completed one is 15 minutes old.
- Full scans (`ReplicateItems`) are only recorded when another addon sends one (hooked):
  their `REPLICATE_ITEM_LIST_UPDATE` fires several times, and the first can come with no
  listings yet. Extra replicate requests within 15 minutes get no answer at all.
- Regional realms (`RegionalUniqueNamesEnabled()`, since the November 2026 patch):
  `GetRealmName()` is blank and an auction house is shared per ruleset and faction. Prices
  are filed under `SR.Game.GetAuctionHouseKey()` ("PvP Horde", as Auctionator does); older
  realm-named data is carried over once (`DB:AdoptRealmMarket`).
- Profession windows don't always report their profession (child profession ID 0), so
  known recipes are recorded by recipe ID. `C_TradeSkillUI.GetRecipeInfo` gives each
  listed recipe's colour at the current skill (`relativeDifficulty`: 0 orange, 1 yellow,
  2 green, 3 grey) and `numSkillUps`, but not the skill levels where colours change.
- Trainer recipes have no learn level in the client data; it's estimated and shown with `~`:
  the yellow level (often too high), or lower when a guide in `SR.GuideRoutes` crafts the
  recipe earlier. With the yellow level the planner never saw them orange, and priced far
  dearer routes than the static one.
  Forever's trainers teach a rank only once the skill reaches the current cap (75, 150, 225).
- Recipe tracking is `C_TradeSkillUI.SetRecipeTracked(recipeID, tracked, isRecraft)`, with
  `TRACKED_RECIPE_UPDATE`. The game may refuse recipes the character can't craft;
  SilkRoad checks one second later and says so.
- Opening a recipe: `C_TradeSkillUI.OpenRecipe` alone opens nothing when the professions
  window is closed (seen in game). `ProfessionsUtil.OpenProfessionFrameToRecipe` (the
  game's own helper) loads the window, opens the profession and selects the recipe.
- Profession favorites: `C_TradeSkillUI.IsRecipeFavorite` / `SetRecipeFavorite`, learned
  recipes only, `TRADE_SKILL_FAVORITES_CHANGED (isFavorite, recipeID)`.
- Forever loads its own professions layout (`Blizzard_Professions/Camelot`,
  `Blizzard_ProfessionsTemplates/Camelot`): the recipe view is 360 px wide, reagents in two
  columns.
- Auction house buying: commodities use Start, then `COMMODITY_PRICE_UPDATED`, then Confirm;
  other items use `PlaceBid` at the buyout. `SendSearchQuery` is throttled
  (`IsThrottledMessageSystemReady`, `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`).
- Merchants: `C_MerchantFrame.GetItemInfo(index).numAvailable` is -1 for unlimited stock.
- Full bags: `UI_ERROR_MESSAGE` with `ERR_INV_FULL`; loot through `GetNumLootItems`,
  `GetLootSlotType`, `GetLootSlotLink`, `GetLootSlotInfo`.

## State and next steps

Done (released up to 0.10.0):

- recipe index for every profession (Forever recipes only), with sources (trainers, vendors,
  drops, quests), waypoints, Cost and Raw cost
- average of the 5 or 10 cheapest offers as the auction price, ignoring extreme ones
- warnings when too few of an item are on sale to count on its price
- auction scanning per regional auction house (summary scans that can be retried, other
  addons' full scans recorded), a login warning for old data, an Auctionator notice
- spellbook-known recipes, recipe tracking, favorites shared with the game
- tooltips (price modes, stack prices, recipes using the item, price age, number on sale), key binding, settings,
  separate data wipes, About page
- translations (every language the game has)
- dynamic levelling planner following the game's recipe colours, with cheapest,
  profitable and static (wow-professions.com's order) modes, gathering guides,
  Forever training levels, ranks needing books, quests or specific trainers,
  specialization selector
- keeping a levelling route and swapping its steps
- buy lists with auction house buying, item name suggestions, raw-material lists
- prices panel in Blizzard's professions window
- full-bags helper (optional)
- where to farm any item, and a zone map in the sources windows
- searching a recipe's materials from the professions window, and list management in the
  auction house's Buy Lists tab
- income tracking and farming sessions (real gold only; loot prices are information)
- one look across the addon, with six themes to choose from (Vanilla WoW, EllesmereUI, WoW Forever,
  Crystal, Greyz, Icy)
- gear upgrades: the Upgrades page and the auction house's Upgrades tab, scored by Poise, Pawn
  or Zygor

Roadmap (README): crafting queue, other game versions through the version
layer. No price history: SilkRoad's scanner is a basic fallback for players without
Auctionator (a login notice says so and recommends Auctionator).

Not yet verified in game: the themes (real rendering of each, layering of backgrounds and borders,
whether the sizes of vanilla's frame pieces fit, switching to and from EllesmereUI, the General tab's height),
the texts of every translation but Spanish (whether buttons, tabs and column
headers fit), all of income and farming sessions (whether gold and its cause always arrive
within half a second of each other, `GetMoney` at login, mail read just after the hooked calls, also with
Auctionator or a mail addon, the gathering spells' IDs and loot GUIDs, disenchanting, whether being away
can be read, the server's midnight, the chart's lines and labels, long names and amounts in the farming window's loot list, the footer and the
Income page at the smallest width, in Spanish too), keeping a route and swapping steps (whether the checkbox row and the
line under it fit at the smallest width, in Spanish too; the menu's labels; a kept route through a
scan, skill-ups and a reload), the few on sale mark (how often it shows on a normal shopping list, whether
long prices still fit their columns with it), average prices (how long reading the offers takes, whether it ever gets in
the way of searching or buying, whether the averages match a count by hand), the sources window's zone map (tiles, overlays and dot positions,
subzone names of camps), where to farm's node yields, leather and cloth levels and the
zones they pick, the rank training requirements (from wow-professions.com's
Forever guides) and their quest givers, vendors and trainers found in QuestieDB,
variant prices after a scan (how fast the names of every piece of gear arrive),
the Buy Lists tab's purchase flow end to end, whether the professions window stays open
next to the auction house, the layout of the Search materials button and of the Buy Lists
tab's list and add-item rows, both auction house tabs' backgrounds with and without
EllesmereUI, the same style in the main and sources windows and the professions
prices box, the Raw cost
numbers for multi-step recipes, and the planner's colour corrections over a long levelling
session, the Leveling Guide's mode dropdown and second-row layout, and all of gear upgrades: the
category menu's look and both layouts, the stats `C_Item.GetItemStats` gives (ratings, dps, armour),
links from auction house item keys, the scores Poise, Pawn and Zygor answer with, how
many filters a browse search takes ("All gear").
