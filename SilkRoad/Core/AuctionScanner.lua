--[[ SilkRoad - Core/AuctionScanner.lua
	A basic scan of the auction house: a fallback for players without
	Auctionator, whose prices are more reliable (see Scanner:AdviseAuctionator).

	SilkRoad's own scan is a summary scan, like Auctionator's default one: an
	empty browse search (every item on the auction house), read page by page
	until the server says it has sent everything. It has no 15-minute limit,
	so it can be retried at any time. It fails when the auction house says so
	(the browse failure event), when another search replaces its results (the
	auction house keeps one list of browse results), when the auction house
	closes, or, as a last resort, when the server stops answering. Only a
	completed scan is saved and counts as a scan (markets[key].lastScan).

	For each item SilkRoad keeps the lowest unit buyout and the total quantity
	listed, in markets[key].auction (see Core/Database.lua). Items missing from
	a completed scan keep their last price with quantity 0.

	Gear with random suffixes ("of the Bear") shares one item ID, so each
	variant is also saved on its own, by its suffix's number. The auction house
	only gives their names, sent by the server on request: the variants are
	filled in just after the scan is saved.

	Full scans (C_AuctionHouse.ReplicateItems) that another addon starts, such
	as Auctionator's replicate mode, are recorded too: SilkRoad sees the
	request through a hook and reads the listings, a batch per frame.

	Callbacks fired: SCAN_STATUS (state, progress) whenever the state or
	progress changes, and PRICES_UPDATED when a scan has been saved.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local Scanner = SR:NewComponent("Scanner")

Scanner.AUTO_SCAN_INTERVAL = 15 * 60 -- automatic scans: when the last completed one is this old
local AUTO_SCAN_DELAY = 3     -- seconds after the AH opens, so Blizzard's first query goes first
local RESPONSE_TIMEOUT = 60   -- seconds without any answer before giving up (a last resort)
local BATCH_SIZE = 1000       -- replicate listings read per frame

Scanner.state = "idle" -- "idle" | "waiting" (request sent) | "processing" (reading results)
Scanner.kind = nil     -- while scanning: "summary" (SilkRoad's own) | "replicate" (another addon's)
Scanner.progress = 0   -- 0..1 while processing
Scanner.isAuctionHouseOpen = false

-- Scan in progress. scanID changes whenever a scan starts or stops, so
-- timers and batches left over from an earlier scan know to do nothing.
local scanID = 0
local answerID = 0             -- changes with every request, for the answer timeout
local minPrice, quantity       -- [itemID] = lowest unit buyout / total quantity
local gearRows                 -- [itemID] = { { itemKey or index, price, quantity }, ... } for gear, to name its variants
local offerPrices              -- [itemID] = its cheapest unit prices, for averages (replicate scans only)
local itemCount, listingCount  -- distinct items / listings (replicate scans only)
local variantCount             -- browse rows kept: items per item level and suffix (summary scans only)
local nextIndex, totalListings -- replicate indices are 0-based
local startedAt                -- GetTime() when the scan started
local pendingQuery             -- summary: "all" or "more", waiting for the search throttle
local sendingQuery = false     -- true while SilkRoad sends its own browse search

local function SetState(state, progress)
	Scanner.state = state
	Scanner.progress = progress or 0
	SR:Fire("SCAN_STATUS", state, Scanner.progress)
end

local function Reset()
	scanID = scanID + 1
	minPrice, quantity, gearRows, offerPrices = nil, nil, nil, nil
	pendingQuery = nil
	Scanner.kind = nil
	SetState("idle")
end

function Scanner:CanScan()
	if not self.isAuctionHouseOpen then
		return false, L["Open the auction house to scan it."]
	elseif self.state ~= "idle" then
		return false, L["A scan is already running."]
	end
	return true
end

function Scanner:Fail(message)
	Reset()
	SR:Print(message)
end

---------------------------------------------------------------------------
-- Saving a completed scan
---------------------------------------------------------------------------

local NAME_BATCH = 200         -- pieces of gear named per frame
local NAME_RETRY = 0.5         -- seconds between tries for names not sent yet
local MAX_NAME_RETRIES = 20    -- tries in a row that bring nothing before giving up
local namingID = 0             -- changes whenever naming starts or is dropped
local namingReplicate = false  -- the names being read are another addon's full scan's

local function RoundPrice(unitPrice)
	return math.max(1, math.floor(unitPrice + 0.5))
end

local function AddGearRow(itemID, row)
	if SR.Game.IsGear(itemID) then
		gearRows[itemID] = gearRows[itemID] or {}
		table.insert(gearRows[itemID], row)
	end
end

-- The suffix numbers of a row (none for a plain item), nil while its name or link loads.
local function RowSuffixes(itemID, row)
	if row.itemKey then
		local name = SR.Game.GetItemKeyName(row.itemKey)
		return name and SR.Game.GetSuffixesByName(itemID, name)
	end
	local link = C_AuctionHouse.GetReplicateItemLink(row.index)
	return link and { SR.Game.GetSuffixFromLink(link) }
end

-- Reads the suffixes still missing, asking for all of them at once. Returns
-- whether every row has them, and whether any arrived.
local function NameRows(itemID, rows)
	local complete, progress = true, false
	for _, row in ipairs(rows) do
		if not row.suffixes then
			row.suffixes = RowSuffixes(itemID, row)
			if row.suffixes then
				progress = true
			else
				complete = false
			end
		end
	end
	return complete, progress
end

-- Replaces an item's variants with those of a scan. The ones missing from it
-- keep their last price with quantity 0, as items do.
local function SaveVariants(entry, rows, seen)
	local found = {}
	for _, row in ipairs(rows) do
		for _, suffix in ipairs(row.suffixes) do
			local variant = found[suffix]
			if variant then
				variant.price = math.min(variant.price, RoundPrice(row.price))
				variant.quantity = variant.quantity + row.quantity
			else
				found[suffix] = { price = RoundPrice(row.price), quantity = row.quantity, seen = seen }
			end
		end
	end
	for suffix, old in pairs(entry.variants or {}) do
		if not found[suffix] then
			old.quantity = 0
			found[suffix] = old
		end
	end
	entry.variants = next(found) and found or nil
end

-- Names the gear of a saved scan and saves its variants, a batch per frame.
-- An item is saved once all its rows are read, so a variant is never
-- given an incomplete price.
local function StartNaming(rowsByItem, auction, seen, isReplicate)
	namingID = namingID + 1
	namingReplicate = isReplicate
	local id = namingID
	local waiting, retries, changed, progress = {}, 0, false, false
	for itemID in pairs(rowsByItem) do
		waiting[#waiting + 1] = itemID
	end
	local function Step(first, left)
		if id ~= namingID then
			return
		end
		local last = math.min(first + NAME_BATCH - 1, #waiting)
		for i = first, last do
			local itemID = waiting[i]
			local complete, arrived = NameRows(itemID, rowsByItem[itemID])
			progress = progress or arrived
			if complete then
				SaveVariants(auction[itemID], rowsByItem[itemID], seen)
				changed = true
			else
				left[#left + 1] = itemID
			end
		end
		if last < #waiting then
			C_Timer.After(0, function() Step(last + 1, left) end)
			return
		end
		retries = progress and 0 or retries + 1
		waiting, progress = left, false
		if #left > 0 and retries < MAX_NAME_RETRIES then
			C_Timer.After(NAME_RETRY, function() Step(1, {}) end)
		else
			SR:Debug(("Variants saved; %d pieces of gear without names."):format(#left))
			if changed then
				SR:Fire("PRICES_UPDATED")
			end
		end
	end
	if #waiting > 0 then
		C_Timer.After(0, function() Step(1, {}) end)
	end
end

local gearKeys = {} -- [itemID] = itemKey of gear the last summary scan listed in one variant only

function Scanner:GetGearKey(itemID)
	return gearKeys[itemID]
end

local function SaveResults()
	local market = SR.DB:GetMarket()
	local now = time()

	for itemID, stored in pairs(market.auction) do
		if not minPrice[itemID] then
			stored.quantity = 0
			for _, variant in pairs(stored.variants or {}) do
				variant.quantity = 0
			end
		end
	end
	for itemID, unitPrice in pairs(minPrice) do
		local price = RoundPrice(unitPrice)
		local stored = market.auction[itemID]
		if stored then
			stored.price, stored.quantity, stored.seen = price, quantity[itemID], now
		else
			market.auction[itemID] = { price = price, quantity = quantity[itemID], seen = now }
		end
	end

	local seconds = Util.Round(GetTime() - startedAt, 1)
	market.lastScan = now
	market.lastScanStats = { items = itemCount, listings = listingCount, variants = variantCount, seconds = seconds }
	gearKeys = {}
	for itemID, rows in pairs(gearRows) do
		gearKeys[itemID] = #rows == 1 and rows[1].itemKey or nil
	end
	StartNaming(gearRows, market.auction, now, Scanner.kind == "replicate")
	if offerPrices then
		SR.AuctionOffers:SaveScan(offerPrices, market.auction)
	end
	return seconds
end

local function Finish()
	local seconds = SaveResults()
	local items, listings, variants = itemCount, listingCount, variantCount
	Reset()
	if listings then
		SR:Print(L["Auction scan complete: %s items from %s auctions (%.1f s)."]:format(
			Util.FormatNumber(items), Util.FormatNumber(listings), seconds))
	else
		SR:Print(L["Auction scan complete: %s items, %s variants (%.1f s)."]:format(
			Util.FormatNumber(items), Util.FormatNumber(variants), seconds))
		SR.AuctionOffers:Start() -- a summary scan only has lowest prices
	end
	SR:Fire("PRICES_UPDATED")
end

-- Gives up when the server sends nothing for a while after a request. For
-- another addon's request, quietly: that addon reports its own failure.
local function ExpectAnswer()
	answerID = answerID + 1
	local id, expected = scanID, answerID
	C_Timer.After(RESPONSE_TIMEOUT, function()
		if id ~= scanID or expected ~= answerID or Scanner.state == "idle" then
			return
		end
		if Scanner.kind == "replicate" then
			Reset()
		else
			Scanner:Fail(L.SCAN_NO_RESPONSE)
		end
	end)
end

---------------------------------------------------------------------------
-- Summary scan (SilkRoad's own): an empty browse search, page by page
---------------------------------------------------------------------------

local function SendQuery(which)
	if not SR.Game.AuctionCanSearch() then
		pendingQuery = which -- sent when the throttle is ready
		return
	end
	pendingQuery = nil
	if which == "all" then
		sendingQuery = true
		SR.Game.AuctionBrowseAll()
		sendingQuery = false
	else
		SR.Game.AuctionBrowseMore()
	end
	ExpectAnswer()
end

local function IsSummaryScanning()
	return Scanner.kind == "summary" and Scanner.state ~= "idle"
end

-- The server sent everything: keep the lowest price and the total quantity
-- of every item (an item can come in several rows: item levels, suffixes).
-- The rows kept are counted as variants: Auctionator keeps a price for each
-- suffix of a piece of gear as well as the item, so its count is higher.
local function ReadSummary()
	minPrice, quantity, gearRows = {}, {}, {}
	itemCount, listingCount, variantCount = 0, nil, 0
	for _, result in ipairs(SR.Game.AuctionReadBrowseResults()) do
		local itemID, price, count = result.itemID, result.price, result.quantity
		if price and price > 0 and count and count > 0 then
			if minPrice[itemID] then
				minPrice[itemID] = math.min(minPrice[itemID], price)
				quantity[itemID] = quantity[itemID] + count
				variantCount = variantCount + 1
			elseif C_Item.DoesItemExistByID(itemID) then
				minPrice[itemID], quantity[itemID] = price, count
				itemCount = itemCount + 1
				variantCount = variantCount + 1
			end
			if minPrice[itemID] then
				AddGearRow(itemID, { itemKey = result.itemKey, price = price, quantity = count })
			end
		end
	end
	Finish()
end

-- A page of results arrived: read them all once complete, else ask for more.
local function OnBrowseResults()
	if not IsSummaryScanning() then
		return
	end
	answerID = answerID + 1 -- answered
	if SR.Game.AuctionHasAllBrowseResults() then
		ReadSummary()
		return
	end
	-- Progress against the last completed scan's item count, when there is one.
	local stats = SR.DB:GetMarket().lastScanStats
	local received = #SR.Game.AuctionReadBrowseResults()
	local progress = stats and stats.items and stats.items > 0 and math.min(0.95, received / stats.items) or 0.5
	SetState("processing", progress)
	SendQuery("more")
end

local function OnBrowseFailed()
	if IsSummaryScanning() then
		Scanner:Fail(L.SCAN_BROWSE_FAILED)
	end
end

-- Any browse search replaces the results: one not sent by SilkRoad (the
-- player searching in Blizzard's window, another addon) ends the scan.
local function OnAnyBrowseQuery()
	if not sendingQuery and IsSummaryScanning() then
		Scanner:Fail(L.SCAN_INTERRUPTED)
	end
end

local function OnThrottleReady()
	if pendingQuery and IsSummaryScanning() then
		SendQuery(pendingQuery)
	end
end

-- Starts a summary scan. Automatic scans stay quiet when they can't run;
-- manual ones explain why. A scan can be retried any time no scan is running.
function Scanner:StartScan(isAutomatic)
	local ok, reason = self:CanScan()
	if not ok then
		if not isAutomatic then
			SR:Print(reason)
		end
		return false
	end

	SR:Print(isAutomatic and L["Scanning the auction house (automatic)..."] or L["Scanning the auction house..."])
	scanID = scanID + 1
	self.kind = "summary"
	startedAt = GetTime()
	SetState("waiting")
	SendQuery("all")
	return true
end

---------------------------------------------------------------------------
-- Full scans started by other addons (ReplicateItems)
---------------------------------------------------------------------------

local function ProcessBatch(id)
	if id ~= scanID or Scanner.state ~= "processing" then
		return
	end
	local lastIndex = math.min(nextIndex + BATCH_SIZE, totalListings) - 1
	local playerName = UnitName("player")
	for index = nextIndex, lastIndex do
		local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, owner, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(index)
		-- Skip bid-only auctions (no buyout) and listings with no quantity.
		if itemID and count and count > 0 and buyoutPrice and buyoutPrice > 0 then
			local unitPrice = buyoutPrice / count
			local lowest = minPrice[itemID]
			if lowest then
				if unitPrice < lowest then
					minPrice[itemID] = unitPrice
				end
				quantity[itemID] = quantity[itemID] + count
				listingCount = listingCount + 1
			elseif C_Item.DoesItemExistByID(itemID) then
				-- The server occasionally lists items that don't exist; ignore those.
				minPrice[itemID] = unitPrice
				quantity[itemID] = count
				itemCount = itemCount + 1
				listingCount = listingCount + 1
			end
			if minPrice[itemID] then
				AddGearRow(itemID, { index = index, price = unitPrice, quantity = count })
				-- Gear's variants share the item ID: their offers aren't comparable.
				if offerPrices and not gearRows[itemID] and owner ~= playerName then
					offerPrices[itemID] = offerPrices[itemID] or {}
					SR.AuctionOffers:Insert(offerPrices[itemID], unitPrice)
				end
			end
		end
	end
	nextIndex = lastIndex + 1

	if nextIndex >= totalListings then
		Finish()
	else
		SetState("processing", nextIndex / totalListings)
		C_Timer.After(0, function()
			ProcessBatch(id)
		end)
	end
end

-- REPLICATE_ITEM_LIST_UPDATE fires several times per request (again as item
-- data for the listings arrives), so only the first one with listings is
-- read; the rest are ignored.
local function OnReplicateListUpdate()
	if Scanner.kind ~= "replicate" or Scanner.state ~= "waiting" then
		return
	end
	local total = C_AuctionHouse.GetNumReplicateItems()
	if total == 0 then
		return -- listings not in yet: the event fires again as they arrive (or the wait times out)
	end

	answerID = answerID + 1
	scanID = scanID + 1
	local id = scanID
	minPrice, quantity, gearRows = {}, {}, {}
	offerPrices = SR.Prices:UsesAverage() and {} or nil
	itemCount, listingCount, variantCount = 0, 0, nil
	nextIndex, totalListings = 0, total
	SetState("processing", 0)
	C_Timer.After(0, function()
		ProcessBatch(id)
	end)
end

-- Another addon just asked for a full scan: record its results too.
function Scanner:RecordReplicateScan()
	scanID = scanID + 1
	self.kind = "replicate"
	startedAt = GetTime()
	SetState("waiting")
	ExpectAnswer()
end

-- Every ReplicateItems call goes through this hook. SilkRoad never sends
-- one itself, so a call means another addon's full scan is coming.
local function OnAnyReplicateRequest()
	if namingReplicate then
		namingID = namingID + 1 -- the listings being named are about to be replaced
		namingReplicate = false
	end
	if Scanner.state == "idle" and Scanner.isAuctionHouseOpen then
		SR:Print(L["Recording prices from a full scan started by another addon."])
		Scanner:RecordReplicateScan()
	end
end

if C_AuctionHouse and type(C_AuctionHouse.ReplicateItems) == "function" then
	hooksecurefunc(C_AuctionHouse, "ReplicateItems", OnAnyReplicateRequest)
end
SR.Game.HookAuctionBrowse(OnAnyBrowseQuery)

---------------------------------------------------------------------------
-- Auction house open / close
---------------------------------------------------------------------------

-- Whether the last completed scan here is old enough for an automatic one.
function Scanner:IsAutoScanDue()
	local lastScan = SR.DB:GetMarket().lastScan
	return not lastScan or time() - lastScan >= self.AUTO_SCAN_INTERVAL
end

local function SetAuctionEvents(register)
	local method = register and SR.RegisterEvent or SR.UnregisterEvent
	method(SR, "REPLICATE_ITEM_LIST_UPDATE", OnReplicateListUpdate)
	for _, event in ipairs(SR.Game.browseEvents.results) do
		method(SR, event, OnBrowseResults)
	end
	method(SR, SR.Game.browseEvents.failed, OnBrowseFailed)
	method(SR, SR.Game.auctionEvents.ready, OnThrottleReady)
end

local function OnAuctionHouseShow()
	Scanner.isAuctionHouseOpen = true
	SetAuctionEvents(true)
	SR:Fire("SCAN_STATUS", Scanner.state, Scanner.progress)

	if SR:GetSetting("autoScan") and Scanner:IsAutoScanDue() then
		C_Timer.After(AUTO_SCAN_DELAY, function()
			if Scanner.isAuctionHouseOpen and SR:GetSetting("autoScan") and Scanner:IsAutoScanDue() then
				Scanner:StartScan(true)
			end
		end)
	elseif SR:GetSetting("autoScan") then
		C_Timer.After(AUTO_SCAN_DELAY, function()
			SR.AuctionOffers:Resume() -- what was left when the auction house closed
		end)
	end
end

local function OnAuctionHouseClosed()
	Scanner.isAuctionHouseOpen = false
	SetAuctionEvents(false)
	if Scanner.state ~= "idle" then
		Scanner:Fail(L["Auction scan cancelled because the auction house was closed."])
	else
		SR:Fire("SCAN_STATUS", Scanner.state, Scanner.progress)
	end
end

---------------------------------------------------------------------------
-- How old the saved scan data is, said once after logging in
---------------------------------------------------------------------------

local STALE_AFTER = 3 * 60 * 60 -- seconds
local LOGIN_REPORT_DELAY = 8    -- after the login chat messages

-- Scan data is kept per realm (SilkRoadDB.markets, saved by the game on
-- logout or /reload). Says when this realm's data is more than 3 hours
-- old, or, when this realm has none, which realms do have scans: the
-- realm name the game reports is what files the data.
function Scanner:ReportDataAge()
	local key = SR.DB:GetMarketKey()
	local markets = SR.DB.global.markets
	local market = SR.DB:GetMarket()
	if market.lastScan then
		if time() - market.lastScan > STALE_AFTER then
			SR:Print(L["Auction prices for %s are from %s. Open the auction house to scan again."]:format(
				key, Util.TimeAgo(market.lastScan)))
		end
		return
	end
	local others = {}
	for otherKey, other in pairs(markets) do
		if otherKey ~= key and other.lastScan then
			others[#others + 1] = otherKey
		end
	end
	if #others > 0 then
		table.sort(others)
		SR:Print(L["No auction scans for %s yet; SilkRoad has scans for %s."]:format(key, table.concat(others, ", ")))
	end
end

-- SilkRoad's scanner is a fallback for players without Auctionator. A login
-- that finds Auctionator missing shows a notice: the scanner is in alpha and
-- Auctionator is advised. "Don't show this again" turns it off for the account.
function Scanner:AdviseAuctionator()
	local auctionator = SR.Prices:GetProvider("auctionator")
	if SR.DB.global.auctionatorNoticeHidden or (auctionator and auctionator:IsAvailable()) then
		return
	end
	return SR.Widgets.Advice(L.SCANNER_ALPHA_NOTICE, function(dontShowAgain)
		if dontShowAgain then
			SR.DB.global.auctionatorNoticeHidden = true
		end
	end)
end

-- Shown as soon as the game world appears after a login or /reload (the
-- loading screen is gone), once per session.
local ADVICE_DELAY = 1 -- seconds

local function OnEnteringWorld()
	SR:UnregisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	C_Timer.After(ADVICE_DELAY, function()
		local function Advise()
			Scanner:AdviseAuctionator()
		end
		if not SR.TranslationNotice:Show(Advise) then -- one at a time
			Advise()
		end
	end)
end

function Scanner:OnEnable()
	SR:RegisterEvent("AUCTION_HOUSE_SHOW", OnAuctionHouseShow)
	SR:RegisterEvent("AUCTION_HOUSE_CLOSED", OnAuctionHouseClosed)
	SR:RegisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	C_Timer.After(LOGIN_REPORT_DELAY, function()
		self:ReportDataAge()
	end)
end

SR:RegisterSlashCommand("scan", L["scan the auction house (it must be open)"], function()
	Scanner:StartScan(false)
end)
