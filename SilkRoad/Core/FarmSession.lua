--[[ SilkRoad - Core/FarmSession.lua
	A farming session, started by the player: how long it has run, the gold
	earned and the items looted, with what they're worth.

	Counted as farmed: gold looted, from quests and from mail that isn't the
	auction house's, plus the value of the items looted. Everything else that
	moves gold meanwhile (auctions, vendors, repairs...) is kept apart in
	`others`: the items sold may be counted as loot already.

	The clock is the server's. It keeps running through a /reload, and pauses
	at logout or (settings.farm.pauseAFK) while the player is away. Nothing is
	counted while it's paused.

	The state is saved in SilkRoadCharDB.farm, the past sessions in farmHistory
	(see Core/Database.lua). Message: FARM_UPDATED ().
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local FarmSession = SR:NewComponent("FarmSession")

-- Where looted items come from, as SR.Game.WatchLoot reports it.
FarmSession.LOOT_LABELS = {
	creature = L["Creatures"],
	skinning = L["Skinning"],
	mining = L["Mining"],
	herbalism = L["Herbalism"],
	fishing = L["Fishing"],
	disenchant = L["Disenchanting"],
	container = L["Containers"],
	quest = L["Quests"],
	other = L["Other"],
}

FarmSession.MAX_HISTORY = 50

local FARMED = { loot = true, quest = true, mail = true } -- Income sources that count as farmed
local MIN_RATE_SECONDS = 60       -- gold per hour means nothing before
local MIN_SAVED_SECONDS = 60      -- shorter sessions without earnings aren't worth keeping
local DISENCHANT_CHECK_DELAY = 1.5 -- the item is gone from the bags by then

local Changed = Util.Debounce(0.2, function()
	SR:Fire("FARM_UPDATED")
end)

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

-- "none" (nothing yet), "running", "paused" or "finished"; and for a pause,
-- why: "player", "afk" or "logout".
function FarmSession:GetStatus()
	local farm = SR.DB.char.farm
	if not farm.started then
		return "none"
	elseif farm.summary then
		return "finished"
	elseif farm.resumedAt then
		return "running"
	end
	return "paused", farm.pausedBy
end

function FarmSession:GetElapsed()
	local farm = SR.DB.char.farm
	local elapsed = farm.elapsed or 0
	if farm.resumedAt then
		elapsed = elapsed + math.max(0, SR.Game.GetServerTime() - farm.resumedAt)
	end
	return elapsed
end

-- Gold changes waiting to be explained belong to the state before.
local function Update(self)
	SR.Game.SetLootWatching(self:GetStatus() == "running")
	SR:Fire("FARM_UPDATED")
end

function FarmSession:Resume()
	local status = self:GetStatus()
	if status == "none" or status == "finished" then
		return self:Start()
	elseif status == "paused" then
		SR.Income:Settle()
		local farm = SR.DB.char.farm
		farm.resumedAt, farm.pausedBy = SR.Game.GetServerTime(), nil
		Update(self)
	end
end

function FarmSession:Start()
	SR.Income:Settle()
	local now = SR.Game.GetServerTime()
	SR.DB.char.farm = {
		started = now, elapsed = 0, resumedAt = now,
		gold = { loot = 0, quest = 0, mail = 0 }, others = {}, items = {},
		zones = {}, zone = SR.Game.GetZoneName(),
	}
	Update(self)
end

function FarmSession:Pause(reason, at)
	if self:GetStatus() ~= "running" then
		return
	end
	SR.Income:Settle()
	local farm = SR.DB.char.farm
	farm.elapsed = farm.elapsed + math.max(0, (at or SR.Game.GetServerTime()) - farm.resumedAt)
	farm.resumedAt, farm.pausedBy = nil, reason or "player"
	Update(self)
end

-- Ends the session and files it with the past ones. Its totals stay as they
-- were at that moment, whatever prices do later.
function FarmSession:Stop()
	local status = self:GetStatus()
	if status ~= "running" and status ~= "paused" then
		return
	end
	self:Pause("player")
	local farm = SR.DB.char.farm
	local result = self:Evaluate()
	for _, row in ipairs(result.rows) do
		row.entry.value, row.entry.vendor, row.entry.auction, row.entry.bound = row.unitValue, row.vendor, row.auction, row.bound or nil
	end
	local zone, most = farm.zone, 0
	for name, count in pairs(farm.zones) do
		if count > most then
			zone, most = name, count
		end
	end
	farm.summary = {
		day = SR.Game.GetServerDay(), started = farm.started, elapsed = farm.elapsed, zone = zone,
		gold = result.gold, loot = farm.gold.loot, quest = farm.gold.quest, mail = farm.gold.mail,
		items = result.itemValue, itemCount = result.itemCount, unpriced = result.unpriced,
	}
	if farm.elapsed >= MIN_SAVED_SECONDS or result.gold > 0 or result.itemCount > 0 then
		local history = SR.DB.char.farmHistory
		table.insert(history, 1, farm.summary)
		while #history > self.MAX_HISTORY do
			table.remove(history)
		end
	end
	if SR:GetSetting("farm.chatSummary") then
		self:PrintSummary(result)
	end
	Update(self)
end

-- Forgets the current session without filing it.
function FarmSession:Reset()
	SR.Income:Settle()
	SR.DB.char.farm = {}
	Update(self)
end

function FarmSession:DeletePast(session)
	for index, other in ipairs(SR.DB.char.farmHistory) do
		if other == session then
			table.remove(SR.DB.char.farmHistory, index)
			SR:Fire("FARM_UPDATED")
			return
		end
	end
end

function FarmSession:PrintSummary(result)
	SR:Print(L["Farming session over: %s in %s."]:format(Util.FormatMoney(result.total), Util.FormatDuration(result.elapsed)))
	SR:Print(L["Gold: %s. Items: %s."]:format(Util.FormatMoney(result.gold), Util.FormatMoney(result.itemValue)))
	if result.perHour then
		SR:Print(L["Per hour: %s."]:format(Util.FormatMoney(result.perHour)))
	end
	if result.unpriced > 0 then
		SR:Print(L["Items without a known price, not counted: %d."]:format(result.unpriced))
	end
end

---------------------------------------------------------------------------
-- What it's worth
---------------------------------------------------------------------------

-- What one sells for: to a vendor (0 = they don't buy it), at the auction
-- house after its cut, and whether it's soulbound. nil = price unknown.
function FarmSession.GetUnitPrices(itemID, variant)
	local vendor = SR.Prices:GetVendorSellPrice(itemID)
	if SR.Prices:IsBound(itemID) then
		return vendor, nil, true
	end
	return vendor, (SR.Prices:GetNetAuctionPrice(itemID, variant)), false
end

-- What one is worth, and to whom: the better of a vendor and the auction
-- house (after its cut). Soulbound items only sell to vendors. nil when
-- nobody's price is known: unknown isn't 0.
function FarmSession.GetUnitValue(itemID, variant)
	local vendor, auction, bound = FarmSession.GetUnitPrices(itemID, variant)
	if bound then
		return vendor, "vendor"
	end
	if auction and auction > (vendor or 0) then
		return auction, "auction"
	elseif vendor and vendor > 0 then
		return vendor, "vendor"
	end
	return nil -- no vendor buys it and no auction price is known
end

-- Everything the interface shows about the session: { elapsed, gold,
-- itemValue, itemCount, unpriced (kinds of items), total, perHour | nil,
-- rows = { { entry, itemID, count, source, unitValue, value, vendor, auction (one's
-- prices, see GetUnitPrices), bound, variant }, ... } }.
function FarmSession:Evaluate()
	local farm = SR.DB.char.farm
	local result = { elapsed = self:GetElapsed(), gold = 0, itemValue = 0, itemCount = 0, unpriced = 0, rows = {} }
	for _, amount in pairs(farm.gold or {}) do
		result.gold = result.gold + amount
	end
	for _, entry in pairs(farm.items or {}) do
		local unit, vendor, auction, bound
		local variant = entry.suffix and { suffix = entry.suffix, link = entry.link }
		if farm.summary then
			unit, vendor, auction, bound = entry.value, entry.vendor, entry.auction, entry.bound
		else
			unit = self.GetUnitValue(entry.itemID, variant)
			vendor, auction, bound = self.GetUnitPrices(entry.itemID, variant)
		end
		local value = unit and unit * entry.count
		result.itemCount = result.itemCount + entry.count
		result.itemValue = result.itemValue + (value or 0)
		if not value then
			result.unpriced = result.unpriced + 1
		end
		result.rows[#result.rows + 1] = {
			entry = entry, itemID = entry.itemID, link = entry.link, count = entry.count, source = entry.source,
			unitValue = unit, value = value, vendor = vendor, auction = auction, bound = bound, variant = variant,
		}
	end
	result.total = result.gold + result.itemValue
	if result.elapsed >= MIN_RATE_SECONDS then
		result.perHour = math.floor(result.total * 3600 / result.elapsed)
	end
	return result
end

---------------------------------------------------------------------------
-- Goal
---------------------------------------------------------------------------

-- In copper, or nil for none. It stays for the next sessions.
function FarmSession:GetGoal()
	return SR.DB.char.farmGoal
end

function FarmSession:SetGoal(copper)
	SR.DB.char.farmGoal = copper and copper > 0 and copper or nil
	SR.DB.char.farm.goalReached = nil
	self:CheckGoal()
	SR:Fire("FARM_UPDATED")
end

-- How far the session is: share (0..1) and the seconds left at this rate
-- (nil when it can't be told). nil without a goal.
function FarmSession:GetProgress(result)
	local goal = self:GetGoal()
	if not goal then
		return nil
	end
	local left = goal - result.total
	local seconds = left <= 0 and 0 or result.perHour and result.perHour > 0 and left * 3600 / result.perHour or nil
	return Util.Clamp(result.total / goal, 0, 1), seconds
end

function FarmSession:CheckGoal()
	local farm, goal = SR.DB.char.farm, self:GetGoal()
	if goal and not farm.goalReached and self:GetStatus() == "running" and self:Evaluate().total >= goal then
		farm.goalReached = true
		SR:Print(L["Farming goal reached: %s."]:format(Util.FormatMoney(goal)))
		SR.Widgets.PlaySoundKit("UI_WORLDQUEST_COMPLETE")
	end
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------

local function CountZone(farm)
	local zone = SR.Game.GetZoneName()
	if zone then
		farm.zones[zone] = (farm.zones[zone] or 0) + 1
	end
end

function FarmSession:OnIncome(source, amount)
	if self:GetStatus() ~= "running" then
		return
	end
	local farm = SR.DB.char.farm
	if FARMED[source] and amount > 0 then
		farm.gold[source] = farm.gold[source] + amount
		CountZone(farm)
	else
		local entry = farm.others[source] or { income = 0, spent = 0 }
		farm.others[source] = entry
		if amount > 0 then
			entry.income = entry.income + amount
		else
			entry.spent = entry.spent - amount
		end
	end
	self.goalDirty = true
	Changed()
end

function FarmSession:OnLoot(item)
	if self:GetStatus() ~= "running" then
		return
	end
	local farm = SR.DB.char.farm
	local suffix = item.variant and item.variant.suffix
	local key = ("%d:%s:%s"):format(item.itemID, suffix or "", item.source)
	local entry = farm.items[key]
	if not entry then
		entry = { itemID = item.itemID, count = 0, source = item.source, suffix = suffix, link = item.variant and item.variant.link }
		farm.items[key] = entry
	end
	entry.count = entry.count + item.count
	CountZone(farm)
	if item.source == "disenchant" then
		self:DropDisenchanted()
	end
	self:CheckAlert(item)
	self.goalDirty = true
	Changed()
end

function FarmSession:CheckAlert(item)
	local limit = SR:GetSetting("farm.alertGold")
	if limit <= 0 then
		return
	end
	local unit = self.GetUnitValue(item.itemID, item.variant)
	if unit and unit * item.count >= limit * 10000 then
		local display = Util.GetItemDisplay(item.itemID)
		SR:Print(L["Valuable loot: %s x%d, worth %s."]:format(item.variant and item.variant.link or Util.ColorByQuality(display.name, display.quality),
			item.count, Util.FormatMoney(unit * item.count)))
		SR.Widgets.PlaySoundKit("UI_EPICLOOT_TOAST")
	end
end

-- An item looted and then disenchanted is worth its materials now. The game
-- doesn't tell addons which one it was, so the bags are counted before and
-- after: whichever of the session's items has fewer left.
function FarmSession:OnDisenchant()
	local before = {}
	for _, entry in pairs(SR.DB.char.farm.items or {}) do
		if SR.Game.IsGear(entry.itemID) then
			before[entry.itemID] = SR.Game.GetItemCount(entry.itemID)
		end
	end
	self.bagsBefore = before
end

function FarmSession:DropDisenchanted()
	local before = self.bagsBefore
	self.bagsBefore = nil -- once per disenchant, however many materials it gave
	if not before then
		return
	end
	C_Timer.After(DISENCHANT_CHECK_DELAY, function()
		if self:GetStatus() == "finished" then
			return -- its totals are filed already
		end
		local items = SR.DB.char.farm.items or {}
		for key, entry in pairs(items) do
			local count = before[entry.itemID]
			if count and SR.Game.GetItemCount(entry.itemID) < count then
				entry.count = entry.count - 1
				if entry.count <= 0 then
					items[key] = nil
				end
				Changed()
				return
			end
		end
	end)
end

---------------------------------------------------------------------------
-- Following the player
---------------------------------------------------------------------------

function FarmSession:CheckAFK()
	local afk = SR.Game.IsAFK()
	local status, pausedBy = self:GetStatus()
	if afk and status == "running" and SR:GetSetting("farm.pauseAFK") then
		self:Pause("afk")
	elseif afk == false and pausedBy == "afk" then
		self:Resume()
	end
end

-- Called by Income once the gold is known.
function FarmSession:OnEnterWorld(kind)
	local status, pausedBy = self:GetStatus()
	if kind == "login" and status == "running" then
		self:Pause("logout", SR.DB.char.farm.savedAt or SR.DB.char.farm.resumedAt)
	elseif kind == "login" and pausedBy == "afk" then
		-- Logged out for being away: being back in the game doesn't resume it.
		SR.DB.char.farm.pausedBy = "logout"
		Update(self)
	elseif kind ~= "zone" then
		Update(self)
	end
end

-- A logout or a /reload: which one shows only on the way back in.
function FarmSession:OnLeaveWorld()
	if self:GetStatus() == "running" then
		SR.DB.char.farm.savedAt = SR.Game.GetServerTime()
	end
end

function FarmSession:OnEnable()
	SR.Game.WatchLoot({
		OnLoot = function(item) self:OnLoot(item) end,
		OnDisenchant = function() self:OnDisenchant() end,
	})
	SR.Game.WatchAFK(function() self:CheckAFK() end)
	SR:RegisterCallback("INCOME_RECORDED", function(_, source, amount) self:OnIncome(source, amount) end)
	SR:RegisterCallback("PRICES_UPDATED", Changed)
	SR:RegisterCallback("ITEM_INFO_RECEIVED", function()
		if self:GetStatus() ~= "none" then
			Changed()
		end
	end)
	SR:RegisterCallback("FARM_UPDATED", function()
		if self.goalDirty then
			self.goalDirty = false
			self:CheckGoal()
		end
	end)
end
