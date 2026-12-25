--[[ SilkRoad - Core/Income.lua
	The character's gold: what came in and went out, by source, in the current
	gaming session and day by day.

	The game only says that the gold changed. SilkRoad compares it with what
	it was and looks for what explains the difference (SR.Game.WatchMoney's
	hints, then the window that was open, then the coins seen in a loot window).
	What nothing explains is "other": never guessed.

	A gaming session starts at login; a /reload goes on with it. Days are the
	server's. The history of every character is account-wide (SilkRoadDB.income),
	so the Income page can show them together; see Core/Database.lua.

	Messages: INCOME_RECORDED (source, amount) for each change of gold, once
	explained; INCOME_UPDATED () when there's something new to show.
]]
local _, SR = ...
local L = SR.L

local Income = SR:NewComponent("Income")

-- In the order they're listed. A change of gold belongs to exactly one.
Income.SOURCES = {
	{ key = "loot", label = L["Looted gold"] },
	{ key = "quest", label = L["Quests"] },
	{ key = "mail", label = L["Mail"] },
	{ key = "auction", label = L["Auction house"] },
	{ key = "vendor", label = L["Vendors"] },
	{ key = "repair", label = L["Repairs"] },
	{ key = "trade", label = L["Trades"] },
	{ key = "trainer", label = L["Trainers"] },
	{ key = "travel", label = L["Flights"] },
	{ key = "other", label = L["Other"] },
}
Income.SOURCE_LABELS = {}
for _, source in ipairs(Income.SOURCES) do
	Income.SOURCE_LABELS[source.key] = source.label
end

Income.MAX_DAYS = 365

-- How long a change waits for the event that explains it, which may come after it.
local SETTLE_DELAY = 0.5

local changes = {} -- { amount, context }, waiting to be explained
local hints = {}   -- { source, amount | nil, sign, expires }

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

-- This character's history, or nil before the game says who it is.
function Income:GetCharacter()
	return self.characterKey and SR.DB.global.income.characters[self.characterKey] or nil
end

-- Every character with a history, by name: { { key, name, gold }, ... }.
function Income:GetCharacters()
	local list = {}
	for key, character in pairs(SR.DB.global.income.characters) do
		list[#list + 1] = { key = key, name = character.name or "?", gold = character.gold }
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

local function Prune(days, today)
	for day in pairs(days) do
		if day <= today - Income.MAX_DAYS then
			days[day] = nil
		end
	end
end

local function Today(character)
	local today = SR.Game.GetServerDay()
	local day = character.days[today]
	if not day then
		day = { gold = character.gold, sources = {} }
		character.days[today] = day
		Prune(character.days, today)
	end
	return day
end

-- Files an amount (negative: spent) in a table of sources.
function Income.Add(sources, source, amount)
	local entry = sources[source]
	if not entry then
		entry = { income = 0, spent = 0 }
		sources[source] = entry
	end
	if amount > 0 then
		entry.income = entry.income + amount
	else
		entry.spent = entry.spent - amount
	end
end
local Add = Income.Add

-- { income, spent, net } of a table of sources.
function Income.Sum(sources)
	local income, spent = 0, 0
	for _, entry in pairs(sources or {}) do
		income, spent = income + entry.income, spent + entry.spent
	end
	return { income = income, spent = spent, net = income - spent }
end

---------------------------------------------------------------------------
-- Following the gold
---------------------------------------------------------------------------

function Income:Record(source, amount)
	local character = self:GetCharacter()
	character.gold = character.gold + amount
	local day = Today(character)
	day.gold = character.gold
	Add(day.sources, source, amount)
	Add(SR.DB.char.moneySession.sources, source, amount)
	SR:Fire("INCOME_RECORDED", source, amount)
end

local function TakeHint(index)
	return table.remove(hints, index)
end

-- One change of gold. Exact amounts first, then hints that only know the
-- direction, then the window that was open.
function Income:Explain(change)
	local left = change.amount
	local sign = left > 0 and 1 or -1
	for index, hint in ipairs(hints) do
		if hint.amount == left then
			self:Record(TakeHint(index).source, left)
			return
		end
	end
	-- Several things in one change: a quest and loot at the same moment.
	local index = 1
	while hints[index] and left ~= 0 do
		local hint = hints[index]
		if hint.amount and hint.sign == sign and math.abs(hint.amount) <= math.abs(left) then
			self:Record(TakeHint(index).source, hint.amount)
			left = left - hint.amount
		else
			index = index + 1
		end
	end
	if left == 0 then
		return
	end
	for i, hint in ipairs(hints) do
		if not hint.amount and hint.sign == sign then
			self:Record(TakeHint(i).source, left)
			return
		end
	end
	local source = change.context or left > 0 and SR.Game.GetGainSource() or nil
	if not source then
		SR:Debug(("income: nothing explains %d copper (%d hints waiting)"):format(left, #hints))
	end
	self:Record(source or "other", left)
end

-- Explains every change still waiting. Runs on its own a moment after the
-- first; call it before reading or starting something that needs the total.
function Income:Settle()
	self.settling = false
	local now = GetTime()
	for index = #hints, 1, -1 do
		if hints[index].expires < now then
			table.remove(hints, index)
		end
	end
	if #changes == 0 then
		return
	end
	-- The game can report two changes as one: when the hints add up to the
	-- whole difference, they explain it.
	local total, hinted, exact = 0, 0, #hints > 0
	for _, change in ipairs(changes) do
		total = total + change.amount
	end
	for _, hint in ipairs(hints) do
		hinted = hinted + (hint.amount or 0)
		exact = exact and hint.amount ~= nil
	end
	local waiting = changes
	changes = {}
	if exact and hinted == total then
		local explained = hints
		hints = {}
		for _, hint in ipairs(explained) do
			self:Record(hint.source, hint.amount)
		end
	else
		for _, change in ipairs(waiting) do
			self:Explain(change)
		end
	end
	SR:Fire("INCOME_UPDATED")
end

function Income:OnMoneyChanged()
	local gold = SR.Game.GetMoney()
	if not self.gold or not gold then
		return -- not in the world yet
	end
	local amount = gold - self.gold
	if amount == 0 then
		return
	end
	self.gold = gold
	changes[#changes + 1] = { amount = amount, context = SR.Game.GetMoneyContext(amount) }
	if not self.settling then
		self.settling = true
		C_Timer.After(SETTLE_DELAY, function()
			if self.settling then
				self:Settle()
			end
		end)
	end
end

function Income:StartSession()
	SR.DB.char.moneySession = { started = SR.Game.GetServerTime(), sources = {} }
end

function Income:OnEnterWorld(kind)
	local gold = SR.Game.GetMoney()
	local key, name = SR.Game.GetCharacterKey()
	if not gold or not key then
		return
	end
	self.characterKey = key
	local characters = SR.DB.global.income.characters
	local character = characters[key]
	if not character then
		character = { gold = gold, days = {} }
		characters[key] = character
	end
	character.name = name or character.name

	if kind == "login" or not SR.DB.char.moneySession.started then
		self:StartSession()
	end
	if kind == "login" or not self.gold then
		self.gold = character.gold
		if kind == "reload" then
			self:OnMoneyChanged() -- while the interface was reloading
			self:Settle()
		elseif gold ~= character.gold then
			-- Without SilkRoad, or lost in a crash: not income, just a correction.
			local day = Today(character)
			day.untracked = (day.untracked or 0) + gold - character.gold
			character.gold, day.gold = gold, gold
		end
		self.gold = gold
	end
	Today(character)
	SR:Fire("INCOME_UPDATED")
end

function Income:OnEnable()
	SR.Game.WatchMoney(function()
		self:OnMoneyChanged()
	end, function(source, amount, sign, seconds)
		hints[#hints + 1] = { source = source, amount = amount, sign = sign, expires = GetTime() + seconds }
	end)
	SR.Game.WatchWorld(function(kind)
		self:OnEnterWorld(kind)
		SR.FarmSession:OnEnterWorld(kind)
	end, function()
		if self.gold then
			self:Settle()
		end
		SR.FarmSession:OnLeaveWorld()
	end)
end

---------------------------------------------------------------------------
-- What the interface shows
---------------------------------------------------------------------------

-- The current gaming session: { started, sources, income, spent, net }.
function Income:GetSession()
	local session = SR.DB.char.moneySession
	local sum = Income.Sum(session.sources)
	sum.started, sum.sources = session.started, session.sources or {}
	return sum
end

-- The histories asked for: one character's, or everyone's (key "all").
local function Histories(key)
	local characters = SR.DB.global.income.characters
	if key == "all" then
		local list = {}
		for _, character in pairs(characters) do
			list[#list + 1] = character
		end
		return list
	end
	return { characters[key] }
end

function Income:GetGold(key)
	local total
	for _, character in ipairs(Histories(key)) do
		total = (total or 0) + character.gold
	end
	return total
end

-- The last days of a history, oldest first, one entry per day even when
-- nobody played: { { day, gold, income, spent, net, untracked }, ... }.
-- It starts at the first day known; days = nil gives everything.
function Income:GetDays(key, days)
	local today = SR.Game.GetServerDay()
	local histories = Histories(key)
	local first
	for _, character in ipairs(histories) do
		for day in pairs(character.days) do
			first = math.min(first or day, day)
		end
	end
	local list = {}
	if not first then
		return list
	end
	local from = math.max(today - self.MAX_DAYS + 1, first, days and today - days + 1 or first)
	for day = from, today do
		list[#list + 1] = { day = day, gold = 0, income = 0, spent = 0, net = 0, untracked = 0 }
	end
	for _, character in ipairs(histories) do
		-- The gold at the end of the last day before the ones listed.
		local gold, latest
		for day, entry in pairs(character.days) do
			if day < from and (not latest or day > latest) then
				latest, gold = day, entry.gold
			end
		end
		for _, item in ipairs(list) do
			local entry = character.days[item.day]
			if entry then
				gold = entry.gold
				local sum = Income.Sum(entry.sources)
				item.income, item.spent, item.net = item.income + sum.income, item.spent + sum.spent, item.net + sum.net
				item.untracked = item.untracked + (entry.untracked or 0)
			end
			item.gold = item.gold + (gold or 0)
		end
	end
	return list
end

-- Income and spending by source over those days.
function Income:GetSources(key, days)
	local today = SR.Game.GetServerDay()
	local total = {}
	for _, character in ipairs(Histories(key)) do
		for day, entry in pairs(character.days) do
			if day <= today and (not days or day > today - days) then
				for source, amounts in pairs(entry.sources) do
					Add(total, source, amounts.income)
					Add(total, source, -amounts.spent)
				end
			end
		end
	end
	return total
end

-- A tooltip line per source with anything in it: its result, or only what
-- it gave ("income") or took ("spent").
function Income.AddSourceLines(tooltip, sources, only)
	for _, source in ipairs(Income.SOURCES) do
		local entry = sources and sources[source.key]
		if entry and only then
			if entry[only] > 0 then
				tooltip:AddDoubleLine(source.label, SR.Util.FormatMoney(entry[only]), 1, 0.82, 0, 1, 1, 1)
			end
		elseif entry then
			tooltip:AddDoubleLine(source.label, SR.Util.FormatProfit(entry.income - entry.spent), 1, 0.82, 0, 1, 1, 1)
		end
	end
end

-- Forgets the history of one character, or of all of them (key "all"). The
-- one playing starts over from its gold now.
function Income:Wipe(key)
	self:Settle()
	local characters = SR.DB.global.income.characters
	for other in pairs(characters) do
		if key == "all" or key == other then
			characters[other] = nil
		end
	end
	if self.gold and not self:GetCharacter() then
		characters[self.characterKey] = { name = select(2, SR.Game.GetCharacterKey()), gold = self.gold, days = {} }
		Today(self:GetCharacter())
	end
	SR:Fire("INCOME_UPDATED")
end
