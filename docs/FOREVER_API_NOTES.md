# WoW Forever addon API notes

Research notes for building SilkRoad on **World of Warcraft: Forever** (Blizzard's
"Classic+", launched 4 November 2026). Everything marked *verified* was checked
against Blizzard's own UI code for the Forever client (build `1.60.1.70938`) via
the community mirrors listed under [Sources](#sources).

## The client

| | |
|---|---|
| TOC interface | `16001` (also used by the Auctionator, Baganator and DBM builds installed in `_forever_`) |
| Game type | `camelot` internally; `Forever` is accepted as an alias in TOC suffixes and `[Game]` |
| Game family | `mainline`: Forever runs the **modern (Midnight 12.x) UI engine** with Classic content |
| Install folder | `World of Warcraft\_forever_\Interface\AddOns` |
| TOC file suffix | `MyAddon_Forever.toc` (optional; a plain `MyAddon.toc` works too) |

Practical meaning: **write retail-style code**. The legacy Classic APIs are gone
from this client. Blizzard's own Forever code is the retail code plus `Camelot/`
overrides.

## Addon restrictions

Forever ships with Midnight's addon "disarmament" rules, and Blizzard keeps the
two in sync:

- Combat information (health, names, creature IDs, cast and aura data in many
  contexts) arrives as **secret values** that addon code can display but not
  read or compute with.
- Addons may change how information is shown, not decide for the player.
- Creature and game-object GUIDs have obfuscated server and spawn IDs.
- Trial accounts can't send addon messages.

None of this touches SilkRoad's area: professions, the auction house, merchants
and our own out-of-combat UI work normally.

## APIs SilkRoad uses or will use

### Already used (verified)

- `C_AddOns.GetAddOnMetadata` (the global `GetAddOnMetadata` is gone)
- `C_Item.GetItemInfo` returns `sellPrice` as the 11th value (what a vendor pays you);
  `C_Item.GetItemInfoInstant`, `GetItemIconByID`, `GetItemNameByID`,
  `GetItemQualityByID`, `GetItemQualityColor`, `RequestLoadItemDataByID`;
  event `GET_ITEM_INFO_RECEIVED`. That event fires for **every** item anything
  loads (bags, tooltips, auction scans: thousands at a time), so only react to
  items you requested yourself (SilkRoad's `Util.RequestItem`).
- `GetProfessions`, `GetProfessionInfo`
- `GetMoneyString`, `WrapTextInColorCode`, `HandleModifiedItemClick`, `IsModifiedClick`
- `ChatFrameUtil.InsertLink` (replaces `ChatEdit_InsertLink`, which no longer exists)
- Item tooltips: `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)`
  (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua); `fn(tooltip, data)` gets
  `data.id` (item ID) and `data.lines` (each with `leftText`), e.g. to spot "Soulbound"
- Names in the client's language: `C_Spell.GetSpellName(recipeID)`,
  `C_Item.GetItemNameByID(itemID)` (nil until cached),
  `C_TradeSkillUI.GetTradeSkillDisplayName(skillLineID)`; `GetLocale()`
- `Settings.RegisterCanvasLayoutCategory`, `Settings.RegisterAddOnCategory`
- Addon compartment: `AddonCompartmentFrame` exists in Forever
  (`Blizzard_Minimap/Camelot/AddonCompartment.xml`), so the TOC
  `AddonCompartmentFunc*` directives work
- UI templates: `ButtonFrameTemplate`, `InsetFrameTemplate`, `BackdropTemplate`,
  `UIPanelButtonTemplate`, `UICheckButtonTemplate`, `InputBoxTemplate`,
  `SearchBoxTemplate`, `WowStyle1DropdownTemplate` (Blizzard_Menu; `UIDropDownMenu`
  is deprecated), `MinimalSliderWithSteppersTemplate`, `WowScrollBoxList` +
  `MinimalScrollBar` with `CreateScrollBoxListLinearView`,
  `ScrollUtil.InitScrollBoxListWithScrollBar` and `CreateDataProvider`
- `UISpecialFrames` (close with Escape), atlas `auctionhouse-ui-sortarrow`

### Auction house (used by the scanner, `Core/AuctionScanner.lua`)

Forever uses the **retail auction house** (`AuctionHouseFrame`, commodities and
items), not the Classic one. `GetAuctionItemInfo`, `QueryAuctionItems` and
`PlaceAuctionBid` don't exist.

- Full scan: `C_AuctionHouse.ReplicateItems()` → event `REPLICATE_ITEM_LIST_UPDATE` →
  `C_AuctionHouse.GetNumReplicateItems()` and `C_AuctionHouse.GetReplicateItemInfo(index)`.
  - Indices are **0-based** (the documented type is `number`, not `luaIndex`).
  - Returns, in order: `name, texture, count, qualityID, usable, level, levelType,
    minBid, minIncrement, buyoutPrice, bidAmount, highBidder, bidderFullName, owner,
    ownerFullName, saleStatus, itemID, hasAllInfo`. `count`, `buyoutPrice` and
    `itemID` are never nil; `name`/`texture` can be until the item is cached
    (`hasAllInfo`). The unit price is `buyoutPrice / count`.
  - Skip `buyoutPrice == 0` (bid-only) and `count == 0`. The server sometimes lists
    items that don't exist: filter with `C_Item.DoesItemExistByID`.
  - The server allows one `ReplicateItems` request per **15 minutes**; extra requests
    get no answer. It has no `HasRestrictions` flag, so it doesn't need a click and
    can run when the AH opens (Auctionator's auto-scan does the same).
  - `REPLICATE_ITEM_LIST_UPDATE` fires **several times per request** (again as item
    data for the listings arrives). Read only the first one after a request and
    ignore the rest; treating every event as a new scan loops forever.
  - It fires for any addon's request, so one addon's full scan can be recorded by
    every listening addon. To know when another addon sent one, hook it:
    `hooksecurefunc(C_AuctionHouse, "ReplicateItems", ...)`. Auctionator saves the time
    of its last one in `Auctionator.SavedState.TimeOfLastReplicateScan`.
  - The data is gone once the AH closes: abort a scan on `AUCTION_HOUSE_CLOSED`.
- Summary scan (what Auctionator's Scan button does by default, and SilkRoad's own scan):
  `C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {},
  itemClassFilters = {} })` → `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, then
  `RequestMoreBrowseResults()` → `AUCTION_HOUSE_BROWSE_RESULTS_ADDED (addedResults)` until
  `HasFullBrowseResults()`. `GetBrowseResults()` returns everything so far:
  `{ itemKey = { itemID, itemLevel, itemSuffix, battlePetSpeciesID }, totalQuantity, minPrice,
  containsOwnerItem }`, so an item can appear in several rows. No 15-minute limit (only the
  search throttle); a refusal comes as `AUCTION_HOUSE_BROWSE_FAILURE`. The AH keeps one list
  of browse results: any later browse search (the player's, another addon's) replaces it.
  - Auctionator's "Finished processing N items" counts database keys, not items: on Forever
    each suffix of a piece of gear ("of the Bear") gets its own key (`gr:itemID:suffix`)
    besides the plain item ID, so its count runs about twice SilkRoad's item count (about
    10,000 against 5,000 in December 2026). SilkRoad reports both: item IDs and variants
    (the browse rows it kept).
- Targeted queries: `C_AuctionHouse.SendBrowseQuery`, `GetBrowseResults`,
  `SendSearchQuery`, `GetCommoditySearchResultInfo`, `GetItemSearchResultInfo`;
  events `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`, `COMMODITY_SEARCH_RESULTS_UPDATED`,
  `ITEM_SEARCH_RESULTS_UPDATED`
- A row of either search result can stand for several sellers with the same price
  (`totalNumberOfOwners`, in Blizzard's API documentation), so rows aren't offers:
  `AuctionReadResults` gives `offers` per listing. Browse results only have the lowest price.
- Throttling: `C_AuctionHouse.IsThrottledMessageSystemReady()`
- Open / close: `AUCTION_HOUSE_SHOW`, `AUCTION_HOUSE_CLOSED`

#### Adding a tab to the auction house window

`Blizzard_AuctionHouseUI` loads on demand, the first time an auctioneer is
opened (watch `ADDON_LOADED`). Its tabs switch through
`AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.X)`, which shows
and hides subframes by name.

Don't add tabs with `PanelTemplates_SetNumTabs` / `AuctionHouseFrame.Tabs`:
that taints the AH and, through it, the player's bags (blocked actions even in
combat after leaving the AH). [LibAHTab](https://github.com/Auctionator/LibAHTab)
(MIT, by plusmouse, used by Auctionator) adds tabs on a separate row parented to
the AH, hooks `SetDisplayMode` with `hooksecurefunc`, and selects its own tabs
with `SetDisplayMode({})`. Because it's shared through LibStub, every addon using it
gets one tidy tab row. SilkRoad bundles it in `SilkRoad/Libs/`.

### Recipe data from the client tables (DB2)

wago.tools publishes Forever's client tables as product `wowf`
(`https://wago.tools/db2/<Table>/csv?build=1.60.1.71619`; newest builds:
`https://wago.tools/api/builds`, key `wowf`). wago.tools refuses Python's default
User-Agent. `tools/generate_data.py` uses them; findings:

- Professions are `SkillLine` rows with `CategoryID` 11 (primary) or 9 (secondary).
  Skip Poisons (40, a rogue skill), "Test Profession [DNT]" and "Comprehension".
- `SkillLineAbility` links recipe spells to professions. `MinSkillLineRank` is always
  1; `TrivialSkillLineRankLow` is the yellow threshold and `TrivialSkillLineRankHigh`
  the grey one. `AcquireMethod` 1 = learned together with the profession.
- The skill needed to **learn** a recipe is only in the data for recipe items
  (`ItemSparse.RequiredSkillRank` of the pattern/plan). Trainer requirements are
  server-side; the yellow threshold is the closest value (often equal, not always).
- Recipe items teach their spell through an `ItemEffect` with `TriggerType` 6, linked
  to the item via `ItemXItemEffect` (`ItemEffect` has no item column in this build).
- `SpellEffect` effect 24 = create item (`EffectItemType`, quantity in
  `EffectBasePointsF`); effect 53 = enchant item. Reagents: `SpellReagents`.
- **Materials change between releases.** The December 2026 hotfixes changed 217 recipes between
  builds 71309 and 71619 (Flask of the Titans: 30 Gromsblood to 20). The professions window has
  the current ones (`C_TradeSkillUI.GetRecipeSchematic`); see `Recipes:CheckReagents`.
- The tables still contain Season of Discovery recipes: spell IDs 100000-999999, and
  later ones above 1,000,000 filed under a `TradeSkillCategory` named "SEASON OF
  DISCOVERY" (one per profession: Obsidian, Scarlet, Tinkerbox, Librams...; 159
  recipes). Forever's own new recipes also have IDs above 1,000,000 but sit in the normal
  categories. Drop both, and recipes whose product isn't in the `Item` table.
- The tables also keep Classic recipes Forever removed. Their teaching items (plans,
  patterns) are missing from `ItemSparse`: Thorium Greatsword, the Gnomish and Goblin
  engineering schematics, Onyxia, AQ and Naxxramas patterns (66 recipes in build 71309).
  A recipe only items teach, none of them in `ItemSparse`, can't be learned in Forever.
- **`ItemSparse` doesn't have every item.** Items in `Item` but not in `ItemSparse` are
  either removed from Forever (see above) or sent by the server when the client needs
  them: Demon Forged Breastplate's product, whose plans are in `ItemSparse`. Checking
  products against `ItemSparse` dropped real recipes (up to 0.7.8). Their names, quality and prices come from `C_Item.GetItemInfo` at
  runtime (after `GET_ITEM_INFO_RECEIVED`); `C_Item.GetItemIconByID` works at once.
- `ItemSparse.BuyPrice` is the merchant price for `VendorStackCount` items; every item
  has one, so it only means something for items vendors actually sell.
- Where items are sold or dropped is not in the client tables.

### QuestieDB (optional runtime source)

The QuestieDB addon (Questie's data, with a Forever build) has a public API:
`LibQuestieDB.RequireContract(4)`, then `LibQuestieDB.Item.Get(itemID, key)`,
`.Npc.Get`, `.Object.Get`, `.Quest.Get`. Item keys used: `vendors`, `npcDrops`,
`objectDrops`, `questRewards`; NPC keys: `name`, `subName`, `spawns`
(`{ [areaID] = { { x, y }, ... } }`, percent), `zoneID`, `friendlyToFaction`
(`"A"`, `"H"`, `"AH"`). Area → map ID for waypoints is Questie's internal
`QuestieLoader:ImportModule("ZoneDB"):GetUiMapIdByAreaId(areaID)`. Zone names:
`C_Map.GetAreaInfo(areaID)`.

Which trainer teaches which recipe is server-side (Wowhead collects it); the client has
no trainer tables. In Forever, as in Classic, every trainer of a profession teaches its
recipes up to the rank it trains, and that rank isn't in any data either. Questie keeps
the trainers per profession, with a Forever list (`Questie_Forever.toc` loads
`Modules/QuestieMenu/ProfessionTrainers/*.lua`, `Questie.IsForever` branch, including
Forever's new trainers): `QuestieLoader:ImportModule("Townsfolk").professionTrainers[skillLineID]`,
NPC IDs, filled on login (empty before). It's internal to Questie, so SilkRoad reads it in
a `pcall` and falls back to "Trainer".

The Forever build (`QuestieDB_Forever.toc`: `X-Flavor: Forever`, contract 5, which still
accepts consumers back to contract 1) is Classic Era data plus Forever corrections
(`src/corrections/Forever/`). Questie treats Forever as Era content
(`Expansions.lua`: project 18 → Era) and applies no content phase to it, so item drops
still list Zul'Gurub (area 1977), Ruins and Temple of Ahn'Qiraj (3429, 3428) and
Naxxramas (3456) creatures. Forever's client still has those maps (`Map` table) and their
items, so nothing in the game data says they're missing: SilkRoad keeps the list by hand
(`Data/Forever/Content.lua`). Instance creatures spawn at `{ -1, -1 }` in their instance's
area. Coordinates are Era's: `LibQuestieDB.EraToForever(areaID, x, y)` converts them for
the zones Forever redrew (Mulgore, Eastern Plaguelands, Redridge Mountains, Stormwind
City); it's never applied to reads automatically.

### Known recipes

- **The spellbook knows them.** Recipes are spells, and in Forever
  `C_SpellBook.IsSpellKnown(recipeSpellID)` returns true for learned recipes (confirmed
  in game). SilkRoad checks every recipe of the character's professions at login and
  on `LEARNED_SPELL_IN_SKILL_LINE` / `SKILL_LINES_CHANGED`; no window needed. (The old
  globals `IsSpellKnown` / `IsPlayerSpell` don't exist in this client.)
- **Profession windows don't always say which profession they show.** For some
  (Leatherworking, in testing) both `GetChildProfessionInfo()` and
  `GetBaseProfessionInfo()` come back with no ID or name. It doesn't matter: record
  `GetAllRecipeIDs()` + `GetRecipeInfo(id).learned` per recipe ID, and take each
  recipe's profession from the game data or `C_TradeSkillUI.GetProfessionInfoByRecipeID`.
  Addons that key on the window's profession name (DoesMyAltKnowThat, for one) can't
  record such windows.

### Professions (the profession window, used by `Core/Recipes.lua`)

Forever uses the **retail professions UI** (`ProfessionsFrame`, `C_TradeSkillUI`).
`GetTradeSkillInfo`, `GetNumTradeSkills`, `GetCraftInfo` and `TradeSkillFrame` don't exist.

- Events: `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGED`, `TRADE_SKILL_CLOSE`
- `C_TradeSkillUI.IsTradeSkillReady()`, `GetAllRecipeIDs()`, `GetFilteredRecipeIDs()`,
  `GetRecipeInfo(recipeID)`, `GetBaseProfessionInfo()`, `GetChildProfessionInfo()`,
  `GetProfessionInfoBySkillLineID(skillLineID)`, `GetRecipeOutputItemData`
- `C_TradeSkillUI.GetRecipeSchematic(recipeID, isRecraft)` returns
  `outputItemID`, `quantityMin`, `quantityMax`, `name`, `icon` and
  `reagentSlotSchematics`; each slot has `quantityRequired`, `required`,
  `reagentType` and `reagents = { { itemID } }`. That maps directly onto the
  recipe record documented in `SilkRoad/Core/Database.lua`.
- Most of these need the profession window open (opening it takes a hardware event).

### Merchants (used by `Core/Merchants.lua`)

- Events `MERCHANT_SHOW`, `MERCHANT_UPDATE`, `MERCHANT_CLOSED`
- `GetMerchantNumItems()`, `GetMerchantItemID(index)`, `GetMerchantItemLink(index)`
- `C_MerchantFrame.GetItemInfo(index)` returns a table with `price`, `stackCount`,
  `numAvailable`, `isPurchasable`, `hasExtendedCost` (the global
  `GetMerchantItemInfo` is gone). Price per item = `price / stackCount`; skip
  `hasExtendedCost` items (bought with currency or tokens) and limited-stock offers
  (`numAvailable` is -1 for unlimited stock, a count otherwise).
- QuestieDB's vendor lists include limited-stock offers, so SilkRoad uses them for vendor
  prices only, never to say an item is "sold by vendors".

### Auctionator (optional price source, already wired up)

`Auctionator.API.v1.GetAuctionPriceByItemID(callerID, itemID)` and
`GetAuctionAgeByItemID(callerID, itemID)` (whole days since last seen, `nil` after
21 days). SilkRoad calls them through `pcall`.

### Regional realms (November 2026 patch)

- `RegionalUniqueNamesEnabled()` returns true; `GetRealmName()` and
  `GetNormalizedRealmName()` are blank.
- One auction house is shared by every character of a ruleset and faction. The ruleset
  comes from `C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset / RPRuleset /
  HardcoreRuleset)`; SilkRoad files prices under "<ruleset> <faction>" ("PvP Horde"), as
  Auctionator does (`Auctionator.Variables.GetRegionalRulesetName`).
- After a full scan request, the first `REPLICATE_ITEM_LIST_UPDATE` can arrive with
  `GetNumReplicateItems() == 0`; the listings come with a later one.

### Recipe colours, skill-ups and favorites

- `C_TradeSkillUI.GetRecipeInfo(recipeID)` (recipes listed in the open window) has
  `relativeDifficulty` (`Enum.TradeskillRelativeDifficulty`: 0 Optimal = orange, 1 Medium
  = yellow, 2 Easy = green, 3 Trivial = grey) at the current skill, `numSkillUps`, and
  `favorite`. The skill levels where the colour changes aren't exposed.
- Favorites: `C_TradeSkillUI.IsRecipeFavorite(recipeID)`, `SetRecipeFavorite(recipeID,
  bool)`, event `TRADE_SKILL_FAVORITES_CHANGED (isFavorite, recipeID)`. Blizzard's UI only
  offers the star for learned recipes.
- Trainers teach Journeyman, Expert and Artisan only once the skill reaches the current
  cap (75, 150, 225), not 25 points earlier as in Classic.

### The professions window layout

- Forever loads its own files (`Blizzard_Professions/Camelot`,
  `Blizzard_ProfessionsTemplates/Camelot`): the recipe view
  (`ProfessionsFrame.CraftingPage.SchematicForm`) is 360 px wide, reagents in two columns
  of 160 px slots.
- `SchematicForm:Init(recipeInfo)` runs on every recipe shown and lays out `Reagents`,
  `OptionalReagents` and `FinishingReagents` inside it; a `hooksecurefunc` post-hook sees
  the finished layout.

### Tooltips, bags and loot

- `GameTooltip:GetPrimaryTooltipInfo()` gives `getterName` / `getterArgs`; for bag items
  `getterName == "GetBagItem"`, args `(bag, slot)`, and
  `C_Container.GetContainerItemInfo(bag, slot).stackCount` is the stack.
  `RebuildFromTooltipInfo()` reruns the post-calls (used when Shift changes).
- "Inventory is full" arrives as `UI_ERROR_MESSAGE (errorType, message)` with
  `message == ERR_INV_FULL`. The loot window: `GetNumLootItems`, `GetLootSlotType`
  (`Enum.LootSlotType`), `GetLootSlotLink`, `GetLootSlotInfo` (count is the third value).
- Bag slot buttons, Blizzard's and Baganator's, answer `GetBagID()` and `GetID()`.

### Gear (used by `Core/Upgrades.lua`)

- The client tables have about 7,800 pieces of gear in `ItemSparse`; some 11,000 more are only in
  `Item`, with names and stats sent by the server (most dungeon loot). They load like any uncached item.
- `C_Item.GetItemStats(link)` gives `{ [global string name] = value }`. Hit and crit are stored as
  ratings (at level 60, 10 is 1% hit and 14 is 1% crit): *not checked in game yet.*
  A variant's link gives its suffix's stats too, so the tooltip needn't be read (seen in game:
  "Ribsplitter of Power" gives `ITEM_MOD_ATTACK_POWER_SHORT = 32`).
- Gear browse searches: `itemClassFilters = { { classID, subClassID, inventoryType } }`; `minLevel`
  and `maxLevel` are required levels. Results are per item key (item level and `itemSuffix`), and
  `SendSearchQuery` needs that same key.
- `C_TooltipInfo.GetItemKey(itemID, itemLevel, itemSuffix)` shows the plain item, without a random suffix's stats (seen in game).
- Score addons: `Poise.Stats:Get(link)` with `Poise.Scales:Score(info, "main"|"off")`;
  `PawnGetItemData(link)` with `PawnGetSingleValueFromItem(item, scaleName)`;
  `ZygorGuidesViewer.ItemScore:GetItemScore(link)` (score, scored). RestedXP keeps its scores private.

### Things that don't work for addons

- `RegisterGameMenuEscHandler` is Blizzard-only: calling it from an addon raises errors on
  every Escape press. Use `UISpecialFrames`.
- A frame with an `OnKeyDown` script gets keyboard input turned on and swallows every key;
  `SetPropagateKeyboardInput` workarounds blocked movement keys in testing.

## Forever-specific details worth knowing

- Two primary professions plus Cooking, First Aid and Fishing. New recipes are
  sold by faction suppliers; high-end recipes cost Merchant's Favor and reputation.
- Reagent bags exist (dedicated slot), as in retail.
- Camping gives tradeskill buffs, and some camps act as crafting stations.

## Gold, loot and time (used by `Game/ForeverIncome.lua`)

From Blizzard's API documentation for Forever, not yet checked in game:

- `PLAYER_MONEY` has no payload: the new total is `GetMoney()`. `QUEST_TURNED_IN` gives
  `questID, xpReward, moneyReward`.
- `CHAT_MSG_LOOT` and `CHAT_MSG_MONEY` can carry secret text: check `issecretvalue` before
  reading it. Their texts are the global strings `LOOT_ITEM_SELF`, `YOU_LOOT_MONEY`,
  `LOOT_MONEY_SPLIT`... in the client's language.
- Gold from containers and some quests comes with a system message instead
  (`CHAT_MSG_SYSTEM`, `ERR_QUEST_REWARD_MONEY_S`: "Received %s."). In a first real session most
  looted gold had no usable `CHAT_MSG_MONEY` in time, so coins in the loot window count as a sign too.
- `UNIT_SPELLCAST_SUCCEEDED` can hide its spell and `UnitIsAFK` can return a secret value while
  chat is locked down.
- `PLAYER_ENTERING_WORLD(isInitialLogin, isReloadingUi)` is the only way to tell a login from a
  `/reload` or a loading screen. `PLAYER_LOGOUT` fires for both of the first two.
- `C_DateAndTime.GetServerTimeLocal()` is the server's clock in its own time zone: format it with
  `date("!...")`. `GetServerTime()` is a plain UTC timestamp.
- `GetInboxInvoiceInfo(index)` answers for auction sales ("seller"); refunds have only a subject
  (`AUCTION_OUTBID_MAIL_SUBJECT`...) and can't be replied to.

## Zone map art (sources window map)

The sources window draws a zone's map itself, the way Blizzard's world map does
(`MapCanvasDetailLayerMixin`): `C_Map.GetMapArtLayers(uiMapID)[1]` gives `layerWidth`,
`layerHeight`, `tileWidth`, `tileHeight`, and `C_Map.GetMapArtLayerTextures(uiMapID, 1)` the
tiles' file IDs, row by row (`ceil(layerWidth / tileWidth)` per row). Classic zone maps are
1002 x 668 in 256-pixel tiles, so edge tiles reach past the map and the canvas clips them.
Dots are the `CircleMask` atlas (a white disc) tinted with `SetVertexColor`, checked with `C_Texture.GetAtlasInfo` and drawn as squares if it's missing. The first version masked a colour texture with a file path that Forever doesn't seem to have, so no dot showed at all: a masked texture with a missing mask is invisible. Prefer atlases, which the tests check against Forever's atlas list (`AtlasInfo.lua`), over texture paths, which nothing checks.

Those tiles are the unexplored map: on Classic-style zone maps the painted terrain is in
overlays, which the world map adds only for explored areas
(`C_MapExplorationInfo.GetExploredMapTextures`: the game hands out no others). Every overlay
is in the client tables (`UiMapXMapArt` → `WorldMapOverlay` + `WorldMapOverlayTile`), so the
generator writes them all to `Data/Forever/MapOverlays.lua` (572 overlays on 45 zone maps in
1.60.1.71309; city maps have none and need none). They're drawn the way
`MapExplorationPinMixin` does: 256-pixel tiles, the last column and row cut from a
power-of-two file with `SetTexCoord`. Each overlay is one subzone (`AreaID_0`) with a hit
rectangle in the map's pixels, which `Core/Places.lua` uses to name where a camp is.
Not yet checked in game: that Forever's zone maps (and its redrawn ones) come out this way.

## Window art (used by `UI/Themes.lua`)

- Forever draws the standard templates with art of its own (files ending in `c60`), behind the same
  atlas names as retail: `UI-Frame-Metal-*` is a thin **bronze** frame with a brown leather title
  bar (retail: plain grey metal), with other corner offsets (`Camelot/NineSliceLayoutOverrides.lua`) and a
  28-pixel close button; red buttons and dropdowns have bronze edges (`128redbuttonc60`,
  `commondropdownc60`). Backgrounds (`UI-Background-Rock`, `-Marble`) are the shared ones.
- Vanilla's windows were grey stone with silver bevels and a thicker gold ring around the portrait.
  That art is still on the client: `UI-Frame-Portrait`, `UI-Frame-TopCornerRight`, `_UI-Frame-TitleTile`...,
  and `UIPanelButtonTemplate` and `UICheckButtonTemplate` still use the original files.
- Wrath's death knight talent art (`Interface\TalentFrame\DeathKnightFrost-*`) and later ice art
  (`Artifacts-DeathKnightFrost-BG`) are there too.
- `https://wago.tools/api/casc/<file ID>?version=<build>` gives a file of a build, or a few bytes
  when that build doesn't have it.

## Sources

- Blizzard UI source mirror, `forever` branch: <https://github.com/Gethe/wow-ui-source/tree/forever>
- Generated API lists, `forever` branch: <https://github.com/Ketho/BlizzardInterfaceResources/tree/forever>
- TOC format and interface numbers: <https://warcraft.wiki.gg/wiki/TOC_format>
- Patch 1.60.1 API changes: <https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes/notes>
- Forever overview: <https://warcraft.wiki.gg/wiki/Forever>
- Addon restrictions write-up: <https://kami-labs.fr/en/wow-classic/wow-forever-addons-restreints-comme-sur-midnight/>
- Removed legacy calls in Forever (Everloot PR): <https://github.com/Everloot/everloot/pull/49>
