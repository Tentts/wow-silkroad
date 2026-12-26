--[[ SilkRoad - Core/Database.lua
	Saved variables, defaults, schema migrations and settings access.

	SilkRoadDB (account-wide)
	  schemaVersion  number
	  settings       see ACCOUNT_DEFAULTS.settings
	  markets        [marketKey] = {
	                   auction  = { [itemID] = { price = lowest unit buyout, quantity = n listed, seen = time(),
	                     variants = { [suffix number] = { price, quantity, seen } } | nil } },
	                   lastScan = time() | nil,
	                   lastScanStats = { items = n, listings = n, variants = n, seconds = n } | nil,
	                 }
	                 Auction prices are kept per market (realm) because every
	                 realm has its own auction house economy. quantity is 0
	                 for items that were missing from the latest completed scan.
	                 An item whose offers were read (Core/AuctionOffers.lua) also has
	                 average5, average10 (mean unit price of its cheapest offers),
	                 trimmed5, trimmed10 (the same without extreme offers) and
	                 averageSeen = time().
	                 An item's price is the lowest of all its variants and its
	                 quantity their total; variants has each random suffix ("of the
	                 Bear") of a piece of gear on its own, by its number in
	                 SR.SuffixData, the same in every language.
	                 lastScan is set only when a scan completes; lastScanStats.listings
	                 only for full scans (other addons'), not summary scans;
	                 lastScanStats.variants (rows per item level and suffix) only
	                 for summary scans (older saved scans don't have it).
	  lastMarketKey  the last auction house key the game reported (stands in while it can't)
	  recentLookups  { itemID, ... } most recent first, at most 20 (Price Database page)
	  vendorPrices   [itemID] = { price = copper per unit, seen = time() }
	                 What merchants charge. Vendor prices are the same everywhere.
	  recipes        [recipeID] = {
	                   recipeID, name, icon,
	                   skillLineID  = number,
	                   outputItemID = number | nil (enchants have no item),
	                   quantityMin, quantityMax,
	                   reagents     = { { itemID = n, count = n }, ... },
	                 }
	                 Recipes read from a profession window that the generated
	                 game data (Data/<Flavor>/Recipes.lua) doesn't have.
	                 Shared by all characters.
	  buyLists       { nextID = n, lists = { [id] = { id, name, created = time(),
	                   items = { { itemID, quantity }, ... } } } }
	                 Buy lists (Core/BuyLists.lua), shared by all characters.
	  recipeReagents [recipeID] = { build = client build number, reagents = { { itemID, count }, ... } }
	                 Materials the professions window showed that differ from the
	                 generated data's: Blizzard changes them between releases
	                 (Recipes:CheckReagents). Dropped once the data is newer.
	  recipeColors   [recipeID] = { yellowMin, yellowMax, greenMin, greenMax, grayMin, grayMax,
	                 skillUps }: what the professions window's colours proved about a
	                 recipe's skill-up thresholds (Recipes:GetSkillLevels)
	  favoriteRecipes [recipeID] = true, favorite recipes: the game's own favorites of
	                 learned recipes, mirrored, plus favorites of recipes not learned yet
	  income         { characters = { [character GUID] = {
	                   name,
	                   gold = copper it had last,
	                   days = { [server day number] = {
	                     gold      = copper at the end of the day,
	                     sources   = { [Income.SOURCES key] = { income, spent } },
	                     untracked = change seen at login that SilkRoad wasn't
	                       there to see (not income) | nil } },
	                 } } }
	                 The history of the character's gold (Core/Income.lua), the last
	                 Income.MAX_DAYS days. Days without playing have no entry. A day
	                 number is days since 1970 on the server's clock and time zone.
	  auctionatorNoticeHidden true once "Don't show this again" was ticked on the
	                 "scanner in alpha, Auctionator advised" login notice
	                 (Scanner:AdviseAuctionator)
	  translationNoticeHidden the same for the "only tested in English" login
	                 notice of other languages (Core/TranslationNotice.lua)

	SilkRoadCharDB (per character)
	  schemaVersion  number
	  knownRecipes   [recipeID] = true
	  scannedProfessions [skillLineID] = time() the profession window was last read
	  specializations [skillLineID] = key of the specialization chosen on the
	                 Leveling Guide (SR.ContentData.specializations), or "none";
	                 unset = the one the character knows (Recipes:GetSpecialization)
	  guideRoutes    [skillLineID] = {   choices made on the Leveling Guide (never prices)
	                   kept  = { { recipeID, from, to }, ... } | nil, the steps of the
	                     route being kept: a recipe for a range of skill (named fields)
	                   basis = { mode, availability, resale, specialization } | nil, what
	                     the kept route was planned with (specialization: a key or "none")
	                   swaps = { { recipeID, from, to }, ... } | nil, recipes picked instead
	                     of the suggested ones; they never overlap
	                   skill = highest skill seen, to notice a profession that was
	                     dropped and learned again (Recipes:ForgetDroppedRoutes)
	                 }
	  upgradeProfiles [score source id] = key of the profile gear is rated with
	  moneySession   { started = server time, sources = { [key] = { income, spent } } }
	                 the current gaming session; a login starts another
	  farm           the current farming session (Core/FarmSession.lua), {} for none: {
	                   started   = server time,
	                   elapsed   = seconds counted up to the last pause or resume,
	                   resumedAt = server time it runs since | nil while paused,
	                   pausedBy  = "player" | "afk" | "logout" | nil,
	                   savedAt   = server time of the last logout or /reload,
	                   sources   = { [Income.SOURCES key] = { income, spent } }, real gold only,
	                   items     = { ["itemID:suffix:source"] = { itemID, count, source,
	                     suffix | nil, link | nil (gear with a suffix), vendor,
	                     auction, bound = what one sold for when the session ended | nil } },
	                   zone, zones = { [zone name] = times something was looted or earned there },
	                   goalReached = true | nil,
	                   summary   = its entry in farmHistory once it ended | nil }
	  farmHistory    { { day, started, elapsed, zone, gold = received, spent (nil: not
	                   recorded then), sources, itemCount }, ... }
	                 past farming sessions, newest first, at most FarmSession.MAX_HISTORY
	  farmGoal       copper to earn in a farming session | nil
	  farmWindowShown true while the farming session window is open, to open it again
]]
local _, SR = ...
local Util = SR.Util

local DB = SR:NewComponent("DB")

local SCHEMA_VERSION = 1

DB.ACCOUNT_DEFAULTS = {
	settings = {
		debug = false,
		theme = "auto", -- the windows' look: "auto" (EllesmereUI's when installed, else the game's) or a key of SR.Themes.list
		minimap = {
			hide = false,
			angle = 200, -- degrees around the minimap, 0 = east
		},
		window = {
			width = 1180,
			height = 600,
			scale = 1,
			lastPage = "overview",
			-- point = { point, relativePoint, x, y } once the window is moved
		},
		auctionCutPercent = 5,
		priceSource = "auto", -- "auto" or a price provider id (see Core/Prices.lua)
		auctionPrice = "lowest", -- "lowest" | "average5" | "average10" (Core/AuctionOffers.lua)
		ignoreExtremeOffers = true, -- averages leave out offers far from the middle price
		autoScan = true,      -- full auction scan when the AH opens (at most every 15 minutes)
		tooltipMode = "single", -- prices in item tooltips: "off" | "single" | "stack" | "both"
		tooltipRecipes = "learned", -- recipes using the item in its tooltip: "off" | "favorites" | "learned" | "all"
		tooltipDataAge = false, -- a last tooltip line saying how old the auction price is
		tooltipQuantity = false, -- a tooltip line with how many were on sale in SilkRoad's last scan
		professionPrices = true, -- costs, prices and profits under the reagents in the professions window
		lootSpaceHelper = false, -- full bags while looting: glow the bag items worth less than the loot
		settingsTab = "general", -- last tab shown on the Settings page
		guide = {
			profession = nil,         -- skillLineID last shown on the Leveling Guide page
			availability = "trainer", -- see Planner.AVAILABILITY
			resale = "vendor",        -- see Planner.RESALE
			mode = "cheapest",        -- see Planner.MODES
			target = nil,             -- target skill; nil = the profession's current maximum
		},
		recipes = {
			profession = nil,  -- skillLineID last shown on the Recipes page
			knownOnly = false,
		},
		buyLists = {
			selected = nil,    -- id of the list last shown (Buy Lists page and auction house tab)
		},
		income = {
			tab = "gold",      -- last tab shown on the Income page
			chart = "total",   -- "total" | "daily"
			days = 30,         -- how far back the chart goes; 0 = everything
		},
		farm = {
			pauseAFK = true,   -- pause farming sessions while the player is away
			chatSummary = true, -- say in chat what a session gave when it ends
			alertGold = 0,     -- tell about loot worth this much gold or more; 0 = never
			showItems = false, -- the farming window's loot list is open
			-- point = { point, relativePoint, x, y } once the farming window is moved
		},
		upgrades = {
			scoreSource = "auto", -- "auto" or a score source id (see Core/Scores.lua)
			onlyUpgrades = true,
			-- where gear may come from on the Upgrades page (Upgrades.SOURCES)
			sources = {
				auction = true, crafted = true, vendor = true, quest = true,
				drop = true, dungeon = true, raid = true, unknown = false,
			},
		},
	},
	markets = {},
	recentLookups = {},
	vendorPrices = {},
	recipes = {},
	buyLists = {},
	favoriteRecipes = {},
	recipeColors = {},
	recipeReagents = {},
	income = { characters = {} },
}

DB.CHARACTER_DEFAULTS = {
	knownRecipes = {},
	scannedProfessions = {},
	specializations = {},
	guideRoutes = {},
	upgradeProfiles = {},
	moneySession = {},
	farm = {},
	farmHistory = {},
}

-- Schema upgrades: migrations[n] turns a version n-1 table into version n.
local accountMigrations = {}
local characterMigrations = {}

local function Migrate(db, migrations)
	local version = db.schemaVersion or SCHEMA_VERSION
	while version < SCHEMA_VERSION do
		version = version + 1
		if migrations[version] then
			migrations[version](db)
		end
	end
	db.schemaVersion = SCHEMA_VERSION
end

-- Farming sessions first counted what the items looted were worth, and kept
-- only looted, quest and mailed gold as earned. Now it's all the real gold.
local function MigrateFarming(char)
	local function Sources(gold, others)
		local sources = others or {}
		for _, key in ipairs({ "loot", "quest", "mail" }) do
			if (gold[key] or 0) > 0 then
				local entry = sources[key] or { income = 0, spent = 0 }
				entry.income = entry.income + gold[key]
				sources[key] = entry
			end
		end
		return sources
	end
	local farm = char.farm
	if type(farm) == "table" and farm.gold then
		farm.sources = Sources(farm.gold, farm.others)
		farm.gold, farm.others, farm.goalReached = nil, nil, nil
	end
	for _, session in ipairs(char.farmHistory or {}) do
		if not session.sources then
			session.sources = Sources(session)
			session.loot, session.quest, session.mail, session.items, session.unpriced = nil, nil, nil, nil, nil
		end
	end
end

function DB:OnInitialize()
	if type(SilkRoadDB) ~= "table" then
		SilkRoadDB = {}
	end
	if type(SilkRoadCharDB) ~= "table" then
		SilkRoadCharDB = {}
	end

	Migrate(SilkRoadDB, accountMigrations)
	-- 0.7.0 had an on/off switch for tooltip prices; it became a mode.
	local settings = SilkRoadDB.settings
	if type(settings) == "table" and settings.tooltipPrices ~= nil then
		settings.tooltipMode = settings.tooltipMode or (settings.tooltipPrices == false and "off" or "single")
		settings.tooltipPrices = nil
	end
	-- Up to 0.7.10 the scanner saved when it last requested a full scan (a
	-- 15-minute limit); summary scans have no limit.
	SilkRoadDB.scanner = nil
	Migrate(SilkRoadCharDB, characterMigrations)
	MigrateFarming(SilkRoadCharDB)
	Util.CopyDefaults(SilkRoadDB, self.ACCOUNT_DEFAULTS)
	Util.CopyDefaults(SilkRoadCharDB, self.CHARACTER_DEFAULTS)

	self.global = SilkRoadDB
	self.char = SilkRoadCharDB
	self.settings = SilkRoadDB.settings
end

---------------------------------------------------------------------------
-- Markets
---------------------------------------------------------------------------

-- Which auction house's prices to use: see SR.Game.GetAuctionHouseKey.
-- The last known key stands in while the game can't say (early on login).
function DB:GetMarketKey()
	local key = SR.Game.GetAuctionHouseKey()
	if key then
		self.global.lastMarketKey = key
		return key
	end
	return self.global.lastMarketKey or "Unknown"
end

-- Prices scanned before Forever's regional realms were filed under the
-- realm's name ("CAMWOW EU4 Realm 6 PvP"). The first time a regional
-- auction house ("PvP Horde") has no prices, the most recent realm with the
-- same ruleset passes its prices on, so they aren't lost.
function DB:AdoptRealmMarket(key)
	local ruleset = key:match("^(%S+) ")
	if not ruleset then
		return nil
	end
	local bestKey, best
	for otherKey, market in pairs(self.global.markets) do
		local lastWord = otherKey:match("(%S+)$")
		if otherKey ~= key and otherKey:find(" ", 1, true) and otherKey:find("%d") -- realm names, not "PvE Alliance"
			and lastWord and lastWord:lower() == ruleset:lower() and market.lastScan
			and (not best or market.lastScan > best.lastScan) then
			bestKey, best = otherKey, market
		end
	end
	if best then
		self.global.markets[bestKey] = nil
		SR:Print(SR.L["Auction prices scanned on %s now belong to %s, the auction house shared by your realm group."]:format(bestKey, key))
	end
	return best
end

function DB:GetMarket()
	local key = self:GetMarketKey()
	local market = self.global.markets[key]
	if not market then
		market = self:AdoptRealmMarket(key) or { auction = {} }
		self.global.markets[key] = market
	end
	return market
end

---------------------------------------------------------------------------
-- Settings, addressed by dotted path: "auctionCutPercent", "minimap.hide"
---------------------------------------------------------------------------

local function Resolve(path)
	local node = DB.settings
	local parentNode, lastKey
	for key in path:gmatch("[^%.]+") do
		if lastKey then
			node = node[lastKey]
			assert(type(node) == "table", "SilkRoad: invalid setting path " .. path)
		end
		parentNode, lastKey = node, key
	end
	return parentNode, lastKey
end

function SR:GetSetting(path)
	local node, key = Resolve(path)
	return node[key]
end

function SR:SetSetting(path, value)
	local node, key = Resolve(path)
	if node[key] == value then
		return
	end
	node[key] = value
	self:Fire("SETTING_CHANGED", path, value)
end

function DB:ResetWindowLayout()
	local window = self.settings.window
	local defaults = self.ACCOUNT_DEFAULTS.settings.window
	window.point = nil
	window.width = defaults.width
	window.height = defaults.height
	window.scale = defaults.scale
end

---------------------------------------------------------------------------
-- Wiping data (Settings > Data)
---------------------------------------------------------------------------

local function Clear(tbl)
	for key in pairs(tbl) do
		tbl[key] = nil
	end
end

-- What each wipe would remove, for the Settings page.
function DB:GetDataSummary()
	local auctionPrices, realms = 0, 0
	for _, market in pairs(self.global.markets) do
		local count = Util.CountKeys(market.auction)
		if count > 0 then
			realms = realms + 1
			auctionPrices = auctionPrices + count
		end
	end
	return {
		auctionPrices = auctionPrices,
		realms = realms,
		vendorPrices = Util.CountKeys(self.global.vendorPrices),
	}
end

-- Auction prices from every scan, on every auction house.
function DB:WipeAuctionData()
	Clear(self.global.markets)
	SR:Fire("PRICES_UPDATED")
end

-- Merchant prices recorded at vendors, which are also SilkRoad's list of
-- items sold by vendors. (What vendors pay for items comes from the game's
-- own item data and isn't stored.)
function DB:WipeMerchantData()
	Clear(self.global.vendorPrices)
	SR:Fire("PRICES_UPDATED")
end

-- Both of the above, and what this character chose on the Leveling Guide from
-- those prices (kept routes and swaps).
function DB:WipeMarketData()
	Clear(self.char.guideRoutes)
	self:WipeAuctionData()
	self:WipeMerchantData()
end

-- Every setting back to its default. Done in place, so code holding the
-- settings table keeps working; listeners are told about each setting.
local SETTING_PATHS = { "theme", "minimap.hide", "minimap.angle", "window.scale", "auctionCutPercent", "priceSource", "auctionPrice", "ignoreExtremeOffers", "autoScan", "tooltipMode", "tooltipRecipes", "tooltipDataAge", "tooltipQuantity", "professionPrices", "lootSpaceHelper", "upgrades.scoreSource", "farm.pauseAFK", "farm.chatSummary", "farm.alertGold", "debug" }

function DB:ResetSettings()
	Clear(self.settings)
	Util.CopyDefaults(self.settings, self.ACCOUNT_DEFAULTS.settings)
	for _, path in ipairs(SETTING_PATHS) do
		SR:Fire("SETTING_CHANGED", path, SR:GetSetting(path))
	end
end
