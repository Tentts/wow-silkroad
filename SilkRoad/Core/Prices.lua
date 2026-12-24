--[[ SilkRoad - Core/Prices.lua
	The price layer every page reads from.

	Vendor sell prices come straight from the game client. Vendor buy prices
	and SilkRoad's own auction data come from the saved variables. Auction
	prices are served by "providers" so new sources (SilkRoad's scanner,
	other addons, imported data) can be plugged in without touching the UI.

	Provider interface:
	  id                     unique string, also stored in settings.priceSource
	  label                  display name
	  IsAvailable(self)      -> boolean
	  GetPrice(self, itemID, variant) -> copper per unit before the auction house cut, or nil
	  GetAgeText(self, itemID, variant) -> "seen 2 days ago" style text, or nil (optional)
	  GetStatus(self)        -> short human-readable status line (optional)

	variant (optional everywhere): which random suffix of a piece of gear, from
	SR.Game.GetVariant. Its price is that variant's only, nil when unknown: never
	another variant's. Without it, prices are the lowest of all the variants.
]]
local addonName, SR = ...
local L = SR.L
local Util = SR.Util

local Prices = SR:NewComponent("Prices")

local providers = {}
local providerOrder = {}

function Prices:OnInitialize()
	SR:RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
		if Util.TakeRequestedItem(itemID) and success then
			SR:Fire("ITEM_INFO_RECEIVED", itemID)
		end
	end)
end

---------------------------------------------------------------------------
-- Providers
---------------------------------------------------------------------------

function Prices:RegisterProvider(provider)
	assert(type(provider.id) == "string" and provider.GetPrice, "SilkRoad: invalid price provider")
	if not providers[provider.id] then
		providerOrder[#providerOrder + 1] = provider.id
	end
	providers[provider.id] = provider
end

function Prices:GetProvider(id)
	return providers[id]
end

-- Providers in priority order (the order used by the "auto" setting).
function Prices:GetProviders()
	local list = {}
	for i, id in ipairs(providerOrder) do
		list[i] = providers[id]
	end
	return list
end

local function QueryProvider(provider, itemID, variant)
	if provider and provider:IsAvailable() then
		return provider:GetPrice(itemID, variant)
	end
end

---------------------------------------------------------------------------
-- Price queries (all prices are copper per single item)
---------------------------------------------------------------------------

-- What SilkRoad's scans of this auction house saved for an item, or for one
-- of its variants: { price, quantity, seen }, or nil.
local function ScanEntry(itemID, variant)
	local entry = itemID and SR.DB:GetMarket().auction[itemID]
	if entry and variant then
		return entry.variants and variant.suffix and entry.variants[variant.suffix]
	end
	return entry
end

-- settings.auctionPrice: how many of the cheapest offers are averaged.
local AVERAGED = { average5 = 5, average10 = 10 }
local TRIMMED = { average5 = "trimmed5", average10 = "trimmed10" }
local MAX_AGE = 3 * 60 * 60 -- seconds; older scans say little about now (the login warning's limit)

function Prices:UsesAverage()
	return AVERAGED[SR:GetSetting("auctionPrice")] ~= nil
end

-- The average the settings ask for and when its offers were read. nil with
-- the cheapest offer chosen, for variants (they rarely have several offers),
-- without offers read, or when a later scan has a much newer lowest price.
local function AveragePrice(itemID, variant)
	local field = SR:GetSetting("auctionPrice")
	if variant or not AVERAGED[field] then
		return nil
	end
	local entry = ScanEntry(itemID)
	if not (entry and entry.averageSeen) or (entry.seen or 0) - entry.averageSeen > MAX_AGE then
		return nil
	end
	if SR:GetSetting("ignoreExtremeOffers") then
		field = TRIMMED[field]
	end
	return entry[field], entry.averageSeen
end

-- "average of 5" or "cheapest offer": what the auction price from a provider
-- is. nil while the setting is the cheapest offer: then they all are.
function Prices:DescribeAuctionPrice(itemID, providerID)
	local count = AVERAGED[SR:GetSetting("auctionPrice")]
	if not count then
		return nil
	end
	return providerID == "silkroad" and AveragePrice(itemID) and L["average of %d"]:format(count) or L["cheapest offer"]
end

-- Auction price from the preferred provider, falling back to the others in
-- priority order. Returns price, providerID. A recent average goes before
-- every provider: the others only have lowest prices.
function Prices:GetAuctionPrice(itemID, variant)
	if not itemID then
		return nil
	end
	local average, averageSeen = AveragePrice(itemID, variant)
	if average and time() - averageSeen <= MAX_AGE then
		return average, "silkroad"
	end
	local preferredID = SR:GetSetting("priceSource")
	local price = QueryProvider(providers[preferredID], itemID, variant)
	if price then
		return price, preferredID
	end
	for _, id in ipairs(providerOrder) do
		if id ~= preferredID then
			price = QueryProvider(providers[id], itemID, variant)
			if price then
				return price, id
			end
		end
	end
	return nil
end

-- How old the auction price GetAuctionPrice gives is: the time it was seen
-- when the source knows it (SilkRoad's scans), else the source's own text
-- (Auctionator only says how many days). Returns seenTime, ageText.
function Prices:GetAuctionPriceAge(itemID, variant)
	local price, providerID = self:GetAuctionPrice(itemID, variant)
	local provider = price and providers[providerID]
	if not provider then
		return nil
	end
	if provider.GetSeenTime then
		local seen = provider:GetSeenTime(itemID, variant)
		if seen then
			return seen
		end
	end
	if provider.GetAgeText then
		return nil, provider:GetAgeText(itemID, variant)
	end
end

-- How many were on sale (units listed) in SilkRoad's own scans of this
-- auction house, and when: returns quantity, seenTime. 0 means the item was
-- missing from the last completed scan; nil means SilkRoad never saw it.
-- For a variant, 0 also when the item was scanned but never that variant, and
-- nil when the scan is older than the prices per variant.
-- Other sources (Auctionator) don't share this through their public API.
function Prices:GetAuctionQuantity(itemID, variant)
	local entry = ScanEntry(itemID, variant)
	if entry then
		return entry.quantity or 0, entry.seen
	end
	local item = variant and variant.suffix and ScanEntry(itemID)
	if item and item.variants then
		return 0, item.seen
	end
	return nil
end

---------------------------------------------------------------------------
-- Few on sale: when an auction price can't be counted on
---------------------------------------------------------------------------

local FEW_ON_SALE = 5 -- units
Prices.SUPPLY_ICON = "|A:Professions_Icon_Warning:12:12|a"
Prices.SUPPLY_COLOR = "ffff8040"

-- Whether too few of an item are on sale. Returns a state and the units on sale:
--   "none"   none in the last scan: its price is an old one
--   "short"  fewer than needed (optional: how many the player has to buy)
--   "few"    FEW_ON_SALE or fewer; not for gear, where that's normal
-- nil when there are enough, vendors sell it for less, or nobody knows: never
-- scanned by SilkRoad, or not in the last 3 hours. No data is no warning.
function Prices:GetSupply(itemID, needed, variant)
	local lastScan = SR.DB:GetMarket().lastScan
	if not lastScan or time() - lastScan > MAX_AGE then
		return nil
	end
	local onSale = self:GetAuctionQuantity(itemID, variant)
	local state
	if not onSale then
		return nil
	elseif onSale == 0 then
		state = "none"
	elseif needed and onSale < needed then
		state = "short"
	elseif onSale <= FEW_ON_SALE and not SR.Game.IsGear(itemID) then
		state = "few"
	end
	if not state or (not variant and select(2, self:GetAcquireCost(itemID)) == "vendor") then
		return nil
	end
	return state, onSale
end

-- The same in words, or nil: "Only 12 on sale, you need 40".
function Prices:DescribeSupply(itemID, needed, variant)
	needed = needed and math.ceil(needed)
	local state, onSale = self:GetSupply(itemID, needed, variant)
	if state == "none" then
		return L["None on sale in the last scan"]
	elseif state == "short" then
		return L["Only %d on sale, you need %d"]:format(onSale, needed)
	elseif state == "few" then
		return L["Few on sale: %d"]:format(onSale)
	end
end

-- A price as shown, with the mark in front when there's a warning about it.
function Prices:MarkPrice(text, warning)
	return warning and self.SUPPLY_ICON .. " " .. text or text
end

-- The warning as a tooltip line; nothing without one.
function Prices:AddSupplyLine(tooltip, warning)
	if warning then
		tooltip:AddLine(self.SUPPLY_ICON .. " " .. warning, 1, 0.5, 0.25, true)
	end
end

function Prices:GetAuctionCut()
	return (SR:GetSetting("auctionCutPercent") or 0) / 100
end

-- What you actually receive when an auction sells, after the auction house cut.
function Prices:GetNetAuctionPrice(itemID, variant)
	local price, source = self:GetAuctionPrice(itemID, variant)
	if not price then
		return nil
	end
	return math.floor(price * (1 - self:GetAuctionCut())), source
end

local function StaticItem(itemID)
	return SR.StaticData and SR.StaticData.items[itemID]
end

-- What a vendor pays you for the item. 0 means vendors won't buy it, nil
-- means unknown: not in the generated data and not loaded by the client yet
-- (it is requested here).
function Prices:GetVendorSellPrice(itemID)
	if not itemID then
		return nil
	end
	local static = StaticItem(itemID)
	if static then
		return static[4]
	end
	local sellPrice = select(11, C_Item.GetItemInfo(itemID))
	if sellPrice == nil then
		Util.RequestItem(itemID)
	end
	return sellPrice
end

-- What a merchant charges for one item, and where that price comes from:
--   "recorded"    SilkRoad saw it at a merchant (exact, incl. reputation discounts)
--   "auctionator" Auctionator saw it at a merchant
--   "data"        the client's item data, for items vendors are known to sell
--                 (QuestieDB's vendor lists or a merchant SilkRoad has visited)
function Prices:GetVendorBuyPrice(itemID)
	if not itemID then
		return nil
	end
	local entry = SR.DB.global.vendorPrices[itemID]
	if entry then
		return entry.price, "recorded"
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.GetVendorPriceByItemID then
		local ok, price = pcall(api.GetVendorPriceByItemID, addonName, itemID)
		if ok and type(price) == "number" and price > 0 then
			return price, "auctionator"
		end
	end
	local static = StaticItem(itemID)
	if static and static[5] > 0 and SR.Sources:IsSoldByVendor(itemID) then
		return static[5] / static[6], "data"
	end
	return nil
end

-- Whether a merchant was seen selling the item (by SilkRoad or Auctionator),
-- for telling the player "vendors sell this". QuestieDB's vendor lists only
-- give prices (GetVendorBuyPrice's "data"): they can list a merchant's
-- limited-stock offers, which don't make an item a vendor item.
function Prices:IsSoldByVendor(itemID)
	local price, source = self:GetVendorBuyPrice(itemID)
	return price ~= nil and source ~= "data"
end

-- Bind types (C_Item.GetItemInfo's 14th return) that make an item soulbound
-- on pickup: bind on pickup, quest item.
local BOUND_ON_PICKUP = { [1] = true, [4] = true }

-- Whether the item is soulbound on pickup, so nobody can sell it at the
-- auction house or trade it: the player has to get it themselves (Skin of
-- Shadow, Blood of Heroes). From the generated data, else from the client.
function Prices:IsBound(itemID)
	if not itemID then
		return false
	end
	local static = StaticItem(itemID)
	if static then
		return static[7] == 1
	end
	local bindType = select(14, C_Item.GetItemInfo(itemID))
	return BOUND_ON_PICKUP[bindType] == true
end

-- QuestieDB vendors needed before its price counts for costs: trade goods
-- (thread, vials, flux) are sold by dozens of vendors, limited-stock offers
-- usually by one or two.
local MIN_LISTED_VENDORS = 3

-- A vendor price that can be counted on for recipe costs: a merchant seen
-- selling the item with unlimited stock (SilkRoad's records or
-- Auctionator's), or one QuestieDB lists at enough regular vendors. Event
-- vendors and limited-stock offers aren't always there to buy from.
function Prices:GetStandingVendorPrice(itemID)
	local price, source = self:GetVendorBuyPrice(itemID)
	if price and (source ~= "data" or SR.Sources:CountVendors(itemID) >= MIN_LISTED_VENDORS) then
		return price, source
	end
	return nil
end

-- Cheapest known way to get one unit: returns price, "vendor" | "auction".
-- Vendor prices only count when vendors always sell the item
-- (GetStandingVendorPrice).
function Prices:GetAcquireCost(itemID)
	local vendor = self:GetStandingVendorPrice(itemID)
	local auction = self:GetAuctionPrice(itemID)
	if vendor and (not auction or vendor <= auction) then
		return vendor, "vendor"
	elseif auction then
		return auction, "auction"
	end
	return nil
end

function Prices:GetStats()
	local market = SR.DB:GetMarket()
	return {
		marketKey = SR.DB:GetMarketKey(),
		auctionItems = Util.CountKeys(market.auction),
		lastScan = market.lastScan,
		vendorItems = Util.CountKeys(SR.DB.global.vendorPrices),
	}
end

---------------------------------------------------------------------------
-- Built-in providers
---------------------------------------------------------------------------

-- SilkRoad's own auction scans for the current realm.
Prices:RegisterProvider({
	id = "silkroad",
	label = L["SilkRoad scans"],
	IsAvailable = function()
		return true
	end,
	GetPrice = function(_, itemID, variant)
		local entry = ScanEntry(itemID, variant)
		return AveragePrice(itemID, variant) or (entry and entry.price) or nil
	end,
	GetSeenTime = function(_, itemID, variant)
		local entry = ScanEntry(itemID, variant)
		local _, averageSeen = AveragePrice(itemID, variant)
		return averageSeen or (entry and entry.seen)
	end,
	GetAgeText = function(self, itemID, variant)
		local seen = self:GetSeenTime(itemID, variant)
		if seen then
			return L["seen %s"]:format(Util.TimeAgo(seen))
		end
	end,
	GetStatus = function()
		local stats = Prices:GetStats()
		if stats.auctionItems == 0 then
			return L["No scans yet"]
		end
		return L["%d items, last scan %s"]:format(stats.auctionItems, Util.TimeAgo(stats.lastScan))
	end,
})

-- Auctionator's public API (Auctionator.API.v1). Calls are wrapped in pcall
-- so a change in another addon can never break SilkRoad.
local function AuctionatorAPI()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.GetAuctionPriceByItemID then
		return api
	end
end

Prices:RegisterProvider({
	id = "auctionator",
	label = "Auctionator",
	IsAvailable = function()
		return AuctionatorAPI() ~= nil
	end,
	GetPrice = function(_, itemID, variant)
		local api, ok, price = AuctionatorAPI(), nil, nil
		if variant then
			-- By link, Auctionator gives the item's price when it doesn't have
			-- the variant's; IsAuctionDataExact tells which one it would be.
			if not (variant.link and api.GetAuctionPriceByItemLink and api.IsAuctionDataExactByItemLink) then
				return nil
			end
			local checked, exact = pcall(api.IsAuctionDataExactByItemLink, addonName, variant.link)
			if not (checked and exact) then
				return nil
			end
			ok, price = pcall(api.GetAuctionPriceByItemLink, addonName, variant.link)
		else
			ok, price = pcall(api.GetAuctionPriceByItemID, addonName, itemID)
		end
		if ok then
			return price
		end
	end,
	GetAgeText = function(_, itemID, variant)
		local api = AuctionatorAPI()
		local item = itemID
		local getAge = api and api.GetAuctionAgeByItemID
		if variant then
			item, getAge = variant.link, api and api.GetAuctionAgeByItemLink
		end
		if not (item and getAge) then
			return nil
		end
		-- Auctionator reports whole days since the item was last seen (nil after 21 days).
		local ok, days = pcall(getAge, addonName, item)
		if not (ok and days) then
			return nil
		elseif days == 0 then
			return L["seen today"]
		elseif days == 1 then
			return L["seen yesterday"]
		end
		return L["seen %d days ago"]:format(days)
	end,
	GetStatus = function(self)
		return self:IsAvailable() and L["Detected"] or L["Not installed"]
	end,
})
