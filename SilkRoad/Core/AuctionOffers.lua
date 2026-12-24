--[[ SilkRoad - Core/AuctionOffers.lua
	Average prices: what an item costs going by its 5 or 10 cheapest offers
	instead of the single cheapest one (settings.auctionPrice), so one absurdly
	low offer doesn't set the price.

	A summary scan only gives each item's lowest price, so after one the offers
	of the items that matter are read with a search each, in this order:
	  1. materials and products of the current plan, and the selected buy list
	  2. those of favorite and tracked recipes
	  3. those of the character's known recipes
	Full scans started by other addons list every offer, so they give the
	averages of everything without searching.

	It only runs with an average chosen. The player comes first: it waits while
	they search, buy, sell or look at an item, and stops when the auction house
	closes, keeping what it read.

	An offer is one seller at one price, whatever the amount, per unit; the
	player's own are left out. Buying never uses averages (Core/AuctionBuyer.lua).

	  Start()             reads what's due, dropping a read in progress
	  Stop()
	  Compute(offers)     { average5, average10, trimmed5, trimmed10 }
	state: "idle" | "reading" | "paused"; done, total: how far it is
	Fires PRICES_UPDATED when it ends with something read.
]]
local _, SR = ...

local Offers = SR:NewComponent("AuctionOffers")

local READ_AGAIN = 15 * 60  -- seconds: items read more recently are skipped
local ANSWER_TIMEOUT = 10   -- seconds without an answer before skipping an item
local MAX_UNANSWERED = 3    -- items in a row without an answer before giving up
local QUIET_TIME = 30       -- seconds to wait after the player (or another addon) uses the auction house
local PAUSE_CHECK = 1       -- seconds between looks at whether it can go on
local SEARCH_DELAY = 0.1    -- seconds between an answer and the next search
local THROTTLE_CHECK = 0.25 -- seconds between looks at the search throttle
local SAVES_PER_FRAME = 500 -- items of a full scan averaged per frame

-- Extreme offers: under or over this many times the middle price.
local EXTREME_LOW, EXTREME_HIGH = 0.5, 2
local MIN_FOR_MIDDLE = 3 -- offers needed for the middle price to mean something
Offers.KEEP = 20         -- offers worth keeping: twice the largest average

Offers.state = "idle"
Offers.done, Offers.total = 0, 0

---------------------------------------------------------------------------
-- Averages
---------------------------------------------------------------------------

-- The mean of the first `count` prices, or of those there are.
local function Mean(prices, count)
	local total, used = 0, math.min(count, #prices)
	for i = 1, used do
		total = total + prices[i]
	end
	return math.max(1, math.floor(total / used + 0.5))
end

-- The cheapest prices without the extreme ones, judged by the middle price of
-- twice as many offers as the average uses.
local function WithoutExtremes(prices, count)
	local pool = math.min(count * 2, #prices)
	if pool < MIN_FOR_MIDDLE then
		return prices
	end
	local half = math.floor(pool / 2)
	local middle = pool % 2 == 1 and prices[half + 1] or (prices[half] + prices[half + 1]) / 2
	local kept = {}
	for i = 1, pool do
		if prices[i] >= middle * EXTREME_LOW and prices[i] <= middle * EXTREME_HIGH then
			kept[#kept + 1] = prices[i]
		end
	end
	return kept
end

-- prices: unit prices, one per offer, in any order (sorted here). nil without any.
function Offers:Compute(prices)
	if #prices == 0 then
		return nil
	end
	table.sort(prices)
	return {
		average5 = Mean(prices, 5), average10 = Mean(prices, 10),
		trimmed5 = Mean(WithoutExtremes(prices, 5), 5), trimmed10 = Mean(WithoutExtremes(prices, 10), 10),
	}
end

local function Save(entry, prices)
	local averages = entry and Offers:Compute(prices)
	if not averages then
		return false
	end
	for field, price in pairs(averages) do
		entry[field] = price
	end
	entry.averageSeen = time()
	return true
end

-- Adds an offer to a sorted list, keeping only the cheapest KEEP.
function Offers:Insert(prices, price)
	local last = #prices
	if last >= self.KEEP then
		if price >= prices[last] then
			return
		end
		prices[last] = nil
		last = last - 1
	end
	while last > 0 and prices[last] > price do
		prices[last + 1] = prices[last]
		last = last - 1
	end
	prices[last + 1] = price
end

-- Saves the averages of a full scan: pricesByItem[itemID] = { unit price, ... }.
function Offers:SaveScan(pricesByItem, auction)
	local itemID, prices
	local function Step()
		for _ = 1, SAVES_PER_FRAME do
			itemID, prices = next(pricesByItem, itemID)
			if not itemID then
				SR:Fire("PRICES_UPDATED")
				return
			end
			Save(auction[itemID], prices)
		end
		C_Timer.After(0, Step)
	end
	Step()
end

---------------------------------------------------------------------------
-- What to read
---------------------------------------------------------------------------

local function AddRecipe(add, recipe)
	for _, reagent in ipairs(recipe.reagents) do
		add(reagent.itemID)
	end
	add(recipe.product)
end

-- Items worth reading, most useful first, each once.
local function WantedItems()
	local list, listed = {}, {}
	local function Add(itemID)
		if itemID and not listed[itemID] then
			listed[itemID] = true
			list[#list + 1] = itemID
		end
	end

	local plan = SR.Planner.current
	if plan then
		for _, item in ipairs(plan.shopping) do
			Add(item.itemID)
		end
		for _, step in ipairs(plan.steps) do
			if step.recipe then
				AddRecipe(Add, step.recipe)
			end
		end
	end
	local buyList = SR.BuyLists:GetList(SR.DB.settings.buyLists.selected)
	for _, item in ipairs(buyList and buyList.items or {}) do
		Add(item.itemID)
	end

	local known = {}
	for id in pairs(SR.DB.char.knownRecipes) do
		known[#known + 1] = id
	end
	table.sort(known) -- the same order every time
	local favorites = {}
	for id in pairs(SR.DB.global.favoriteRecipes) do
		favorites[#favorites + 1] = id
	end
	table.sort(favorites)
	for _, id in ipairs(SR.Game.GetTrackedRecipes()) do
		favorites[#favorites + 1] = id
	end
	for _, ids in ipairs({ favorites, known }) do
		for _, id in ipairs(ids) do
			local recipe = SR.Recipes:GetRecipe(id)
			if recipe then
				AddRecipe(Add, recipe)
			end
		end
	end
	return list
end

-- The searches due: { { itemID, itemKey }, ... }. Only items on sale in the
-- last scan. One unit for sale is one offer: no need to search.
local function BuildQueue(market)
	local queue, saved = {}, false
	for _, itemID in ipairs(WantedItems()) do
		local entry = market.auction[itemID]
		local due = entry and (entry.quantity or 0) > 0 and time() - (entry.averageSeen or 0) >= READ_AGAIN
		local gear = due and SR.Game.IsGear(itemID)
		local itemKey = gear and SR.Scanner:GetGearKey(itemID) or nil
		if due and entry.quantity == 1 then
			saved = Save(entry, { entry.price }) or saved
		elseif due and (itemKey or not gear) then -- gear in several variants keeps its lowest price
			queue[#queue + 1] = { itemID = itemID, itemKey = itemKey }
		end
	end
	return queue, saved
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------

local runID = 0        -- changes with every start and stop, so old timers do nothing
local queue, market    -- the searches due and where they're saved
local waitingFor       -- itemID of the search sent, nil when none is
local unanswered = 0   -- in a row
local changed = false  -- something was saved in this run
local sending = false  -- true while this file sends its own search
local lastUse          -- GetTime() of the last use of the auction house by anyone else

-- Whether the auction house is the player's right now.
local function IsPlayerBusy()
	if SR.Scanner.state ~= "idle" or (lastUse and GetTime() - lastUse < QUIET_TIME) then
		return true
	end
	local search = SR.AuctionUpgrades.state
	if search == "throttled" or search == "searching" then
		return true
	end
	-- SilkRoad's own buying tabs: they search again when shown.
	local buying = SR.AuctionBuyer.state
	if buying == "quoting" or buying == "confirm" or buying == "buying" then
		return true
	end
	for _, tab in ipairs({ SR.BuyListsTab, SR.UpgradesTab }) do
		if tab.panel and tab.panel:IsVisible() then
			return true
		end
	end
	return SR.Game.IsAuctionItemShown()
end

local function End()
	runID = runID + 1
	queue, waitingFor = nil, nil
	Offers.state = "idle"
	if changed then
		changed = false
		SR:Fire("PRICES_UPDATED")
	end
end

local Step

local function StepAfter(delay)
	local id = runID
	C_Timer.After(delay, function()
		if id == runID then
			Step()
		end
	end)
end

function Step()
	if waitingFor then
		return
	end
	local item = queue[Offers.done + 1]
	if not item then
		SR:Debug("Offers read:", Offers.done, "items")
		End()
	elseif IsPlayerBusy() then
		Offers.state = "paused"
		StepAfter(PAUSE_CHECK)
	elseif not SR.Game.AuctionCanSearch() then
		Offers.state = "reading"
		StepAfter(THROTTLE_CHECK)
	else
		Offers.state = "reading"
		waitingFor = item.itemID
		local id, position = runID, Offers.done
		sending = true
		SR.Game.AuctionSearch(item.itemID, item.itemKey)
		sending = false
		C_Timer.After(ANSWER_TIMEOUT, function()
			if id ~= runID or position ~= Offers.done then
				return
			end
			waitingFor = nil
			Offers.done = position + 1
			unanswered = unanswered + 1
			if unanswered >= MAX_UNANSWERED then
				End()
			else
				Step()
			end
		end)
	end
end

local function OnResults(_, key)
	local itemID = type(key) == "table" and key.itemID or key
	if not waitingFor or itemID ~= waitingFor then
		return
	end
	local item = queue[Offers.done + 1]
	if SR.Game.AuctionIsCommodity(itemID, item.itemKey) == nil then
		return -- how it's sold isn't known yet: skipped unless another answer comes
	end
	local prices = {}
	for _, listing in ipairs(SR.Game.AuctionReadResults(itemID, item.itemKey)) do
		for _ = 1, math.min(listing.offers, Offers.KEEP) do
			Offers:Insert(prices, listing.unitPrice)
		end
	end
	changed = Save(market.auction[itemID], prices) or changed
	waitingFor, unanswered = nil, 0
	Offers.done = Offers.done + 1
	StepAfter(SEARCH_DELAY)
end

function Offers:Start()
	self:Stop()
	if not SR.Scanner.isAuctionHouseOpen or not SR.Prices:UsesAverage() then
		return
	end
	market = SR.DB:GetMarket()
	queue, changed = BuildQueue(market)
	self.done, self.total, unanswered = 0, #queue, 0
	runID = runID + 1
	self.state = "reading"
	Step()
end

function Offers:Stop()
	if self.state ~= "idle" then
		End()
	end
end

-- For when no scan is about to run: carries on with the last one's items, if
-- it's recent enough that an automatic scan isn't due.
function Offers:Resume()
	if SR.Scanner.isAuctionHouseOpen and SR.Scanner.state == "idle" and not SR.Scanner:IsAutoScanDue() then
		self:Start()
	end
end

SR.Game.HookAuctionUse(function()
	if not sending then
		lastUse = GetTime()
	end
end)

function Offers:OnEnable()
	local events = SR.Game.auctionEvents
	if not events then
		return
	end
	for _, event in ipairs(events.results) do
		SR:RegisterEvent(event, OnResults)
	end
	SR:RegisterEvent(events.closed, function()
		lastUse = nil
		self:Stop()
	end)
	SR:RegisterCallback("SETTING_CHANGED", function(_, path)
		if path == "auctionPrice" then
			if not SR.Prices:UsesAverage() then
				self:Stop()
			elseif self.state == "idle" then
				self:Resume()
			end
		end
	end)
end
