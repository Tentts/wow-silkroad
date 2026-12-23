--[[ SilkRoad - Core/AuctionUpgrades.lua
	Searches the auction house for gear, for the Upgrades tab
	(UI/AuctionHouseUpgrades.lua): a browse search for a category
	of gear, read page by page like the scanner's.

	The auction house keeps one list of browse results, and any other browse
	search replaces it. So a search waits for a running price scan to end, and
	starts again when a scan takes its place; another addon's (or the player's
	own) search ends it.

	  Search(query)   { category (Upgrades:GetCategories; nil: all gear), minLevel, maxLevel, text }
	  Cancel()

	state: "idle" (nothing searched yet) | "scanning" (waiting for the price
	       scan) | "throttled" | "searching" | "loading" (reading the items'
	       stats) | "ready" | "failed" (message says why)
	entries: { { itemID, itemKey, price, quantity, gear }, ... }, growing while loading
	Fires AUCTION_UPGRADES_UPDATED whenever something of this changes.
]]
local _, SR = ...
local L = SR.L

local Search = SR:NewComponent("AuctionUpgrades")

local RESPONSE_TIMEOUT = 30 -- seconds without an answer before giving up

Search.state = "idle"
Search.entries = {}

local answerID = 0            -- goes up with every request and answer
local sendingQuery = false    -- true while this file sends its own browse search
local pending                 -- "first" or "more": what to send when the throttle is ready

local function SetState(state, message)
	Search.state, Search.message = state, message
	SR:Fire("AUCTION_UPGRADES_UPDATED")
end

local function IsBrowsing()
	return Search.state == "throttled" or Search.state == "searching"
end

local function StopLoading()
	if Search.load then
		Search.load.cancelled = true
		Search.load = nil
	end
end

-- The auction house's filters for a query: a slot's only when the whole type
-- isn't asked for anyway.
local function BrowseKinds(query)
	local parts = SR.Upgrades:GetParts(query.category)
	local whole, kinds = {}, {}
	for _, part in ipairs(parts) do
		if not part.slots then
			whole[part.classID .. "." .. part.subclassID] = true
		end
	end
	for _, part in ipairs(parts) do
		if not part.slots then
			kinds[#kinds + 1] = { classID = part.classID, subclassID = part.subclassID }
		elseif not whole[part.classID .. "." .. part.subclassID] then
			for _, slot in ipairs(part.slots) do
				kinds[#kinds + 1] = { classID = part.classID, subclassID = part.subclassID, slot = slot }
			end
		end
	end
	return kinds
end

local function Send(which)
	if not SR.Game.AuctionCanSearch() then
		pending = which
		SetState("throttled")
		return
	end
	pending = nil
	answerID = answerID + 1
	local expected = answerID
	if which == "first" then
		local query = Search.query
		sendingQuery = true
		SR.Game.AuctionBrowseGear({
			text = query.text, minLevel = query.minLevel, maxLevel = query.maxLevel, kinds = BrowseKinds(query),
		})
		sendingQuery = false
	else
		SR.Game.AuctionBrowseMore()
	end
	C_Timer.After(RESPONSE_TIMEOUT, function()
		if expected == answerID and IsBrowsing() then
			SetState("failed", L["The auction house didn't answer. Try again."])
		end
	end)
	SetState("searching")
end

local function IsScanRunning()
	return SR.Scanner.state ~= "idle" and SR.Scanner.kind == "summary"
end

function Search:Search(query)
	StopLoading()
	answerID = answerID + 1
	self.query = query
	self.entries, self.left = {}, 0
	if #BrowseKinds(query) == 0 then
		SetState("ready") -- nothing of this class's: an empty filter would list everything
	elseif IsScanRunning() then
		SetState("scanning")
	else
		Send("first")
	end
end

function Search:Cancel()
	StopLoading()
	answerID = answerID + 1
	pending = nil
	self.query = nil
	self.entries, self.left = {}, 0
	SetState("idle")
end

local function ReadResults()
	local found = {}
	for _, result in ipairs(SR.Game.AuctionReadBrowseResults()) do
		if result.price and result.price > 0 and (result.quantity or 0) > 0 then
			found[#found + 1] = result
		end
	end
	Search.left = #found
	SetState("loading")
	Search.load = SR.Upgrades:Load(found, function(entry, gear)
		if gear.allowed and SR.Upgrades:CanUse(gear) then
			entry.gear = gear
			Search.entries[#Search.entries + 1] = entry
		end
	end, function(left, done)
		Search.left = left
		if done then
			Search.load = nil
		end
		SetState(done and "ready" or "loading")
	end)
end

local function OnResults()
	if Search.state ~= "searching" then
		return
	end
	answerID = answerID + 1 -- answered
	if SR.Game.AuctionHasAllBrowseResults() then
		ReadResults()
	else
		Send("more")
	end
end

-- After any browse search: one that isn't from here replaced the results.
local function OnAnyBrowseQuery()
	if sendingQuery or not IsBrowsing() then
		return
	end
	answerID = answerID + 1
	pending = nil
	if IsScanRunning() then
		SetState("scanning") -- SilkRoad's own scan: carry on after it
	else
		SetState("failed", L["Another auction house search replaced this one. Search again."])
	end
end
SR.Game.HookAuctionBrowse(OnAnyBrowseQuery)

function Search:OnEnable()
	local events = SR.Game.auctionEvents
	if not events then
		return
	end
	for _, event in ipairs(SR.Game.browseEvents.results) do
		SR:RegisterEvent(event, OnResults)
	end
	SR:RegisterEvent(SR.Game.browseEvents.failed, function()
		if Search.state == "searching" then
			answerID = answerID + 1
			SetState("failed", L["The auction house couldn't do this search. Try again."])
		end
	end)
	SR:RegisterEvent(events.ready, function()
		if pending and Search.state == "throttled" then
			Send(pending)
		end
	end)
	SR:RegisterEvent(events.closed, function()
		Search:Cancel()
	end)
	SR:RegisterCallback("SCAN_STATUS", function(_, state)
		if state == "idle" and Search.state == "scanning" then
			-- Not from inside the scanner's own event: it's still finishing.
			C_Timer.After(0, function()
				if Search.state == "scanning" and not IsScanRunning() then
					Send("first")
				end
			end)
		end
	end)
end
