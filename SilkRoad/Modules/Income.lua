--[[ SilkRoad - Modules/Income.lua
	The character's gold (Core/Income.lua) and farming sessions
	(Core/FarmSession.lua), in two tabs:
	  Gold              headline numbers, a chart of the total or of each day's
	                    income, and income and spending by source
	  Farming sessions  the current one, and the past ones to compare
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local CARD_GAP = 10
local SOURCES_WIDTH = 330
local WEEKLY_FROM = 120 -- more days than this: a bar per week, or they'd be hairlines
local TABS = {
	{ id = "gold", label = L["Gold"] },
	{ id = "farming", label = L["Farming sessions"] },
}

local Page = SR.UI:RegisterPage({
	id = "income",
	order = 35,
	title = L["Income"],
	description = L.INCOME_DESC,
	icon = "Interface\\Icons\\INV_Misc_Coin_01",
})

function Page:OnCreate(frame)
	self.TabBar = Widgets.CreateTabBar(frame, TABS, function(id)
		self:SelectTab(id)
	end)
	self.TabBar:SetPoint("TOPLEFT")
	self.TabBar:SetPoint("TOPRIGHT")
	self.tabs = {}
	for _, tab in ipairs(TABS) do
		local content = CreateFrame("Frame", nil, frame)
		content:SetPoint("TOPLEFT", self.TabBar, "BOTTOMLEFT", 0, -10)
		content:SetPoint("BOTTOMRIGHT")
		content:Hide()
		self.tabs[tab.id] = content
	end
	self.TrackButton = Widgets.CreateButton(frame, "", 210, function()
		if SR.FarmSession:GetStatus() == "none" or SR.FarmSession:GetStatus() == "finished" then
			SR.FarmSession:Start()
		end
		SR.FarmWindow:Show()
	end)
	self.TrackButton:SetPoint("TOPRIGHT", 0, 1)

	self:BuildGold(self.tabs.gold)
	self:BuildFarming(self.tabs.farming)

	local refresh = Util.Debounce(0.2, function()
		if self.frame:IsVisible() then
			self:Refresh()
		end
	end)
	SR:RegisterCallback("INCOME_UPDATED", refresh)
	SR:RegisterCallback("FARM_UPDATED", refresh)
	self:SelectTab(SR:GetSetting("income.tab"))
end

function Page:SelectTab(id)
	if not self.tabs[id] then
		id = "gold"
	end
	SR.DB.settings.income.tab = id
	for tabID, content in pairs(self.tabs) do
		content:SetShown(tabID == id)
	end
	self.TabBar:Select(id)
	self.currentTab = id
	self:Refresh()
end

---------------------------------------------------------------------------
-- Gold
---------------------------------------------------------------------------

function Page:BuildGold(parent)
	self.cards = {
		gold = Widgets.CreateStatCard(parent, L["Gold now"]),
		session = Widgets.CreateStatCard(parent, L["This gaming session"]),
		today = Widgets.CreateStatCard(parent, L["Today"]),
		week = Widgets.CreateStatCard(parent, L["Last 7 days"]),
	}
	self.cardOrder = { self.cards.gold, self.cards.session, self.cards.today, self.cards.week }
	for index, card in ipairs(self.cardOrder) do
		if index == 1 then
			card:SetPoint("TOPLEFT")
		else
			card:SetPoint("TOPLEFT", self.cardOrder[index - 1], "TOPRIGHT", CARD_GAP, 0)
		end
	end
	local function LayOut(_, width)
		for _, card in ipairs(self.cardOrder) do
			card:SetWidth(math.max(1, (width - 3 * CARD_GAP) / 4))
		end
	end
	parent:SetScript("OnSizeChanged", LayOut)
	LayOut(parent, parent:GetWidth())

	self.KindDropdown = Widgets.CreateDropdown(parent, 150, {
		{ value = "total", label = L["Total gold"] },
		{ value = "daily", label = L["Daily income"] },
	}, function()
		return SR:GetSetting("income.chart")
	end, function(value)
		SR.DB.settings.income.chart = value
		self:Refresh()
	end)
	self.KindDropdown:SetPoint("TOPLEFT", self.cards.gold, "BOTTOMLEFT", 0, -10)

	self.RangeDropdown = Widgets.CreateDropdown(parent, 150, {
		{ value = 7, label = L["Last 7 days"] },
		{ value = 30, label = L["Last 30 days"] },
		{ value = 90, label = L["Last 90 days"] },
		{ value = 0, label = L["Everything"] },
	}, function()
		return SR:GetSetting("income.days")
	end, function(value)
		SR.DB.settings.income.days = value
		self:Refresh()
	end)
	self.RangeDropdown:SetPoint("LEFT", self.KindDropdown, "RIGHT", 8, 0)

	-- Not saved: the page opens on the character playing.
	self.CharacterDropdown = Widgets.CreateDropdown(parent, 170, function()
		local options = {}
		for _, character in ipairs(SR.Income:GetCharacters()) do
			options[#options + 1] = { value = character.key, label = character.name }
		end
		options[#options + 1] = { value = "all", label = L["All characters"] }
		return options
	end, function()
		return self:GetKey()
	end, function(value)
		self.characterKey = value
		self:Refresh()
	end)
	self.CharacterDropdown:SetPoint("LEFT", self.RangeDropdown, "RIGHT", 8, 0)
	Widgets.AttachTooltip(self.CharacterDropdown, L["Characters"], L.INCOME_CHARACTERS_TOOLTIP)

	local sources = Widgets.CreateInset(parent)
	sources:SetPoint("TOPRIGHT", self.cards.week, "BOTTOMRIGHT", 0, -44)
	sources:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
	sources:SetWidth(SOURCES_WIDTH)
	self.Sources = Widgets.CreateDataTable(sources, {
		columns = {
			{ key = "name", title = L["Source"] },
			{ key = "income", title = L["Income"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
			{ key = "spent", title = L["Spent"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
		},
		sortKey = "income", sortDesc = true,
		emptyIcon = "Interface\\Icons\\INV_Misc_Coin_01",
		emptyTitle = "", emptyBody = "",
	})
	self.Sources:SetPoint("TOPLEFT", 6, -6)
	self.Sources:SetPoint("BOTTOMRIGHT", -6, 6)
	self.Sources.Empty:SetWidth(SOURCES_WIDTH - 40)

	local box = Widgets.CreateInset(parent)
	box:SetPoint("TOPLEFT", self.cards.gold, "BOTTOMLEFT", 0, -44)
	box:SetPoint("BOTTOMRIGHT", sources, "BOTTOMLEFT", -CARD_GAP, 0)
	self.Chart = Widgets.CreateChart(box)
	self.Chart:SetPoint("TOPLEFT", 6, -6)
	self.Chart:SetPoint("BOTTOMRIGHT", -6, 26)
	self.ChartNote = Widgets.CreateLabel(box, "", "GameFontDisableSmall", "CENTER")
	self.ChartNote:SetPoint("BOTTOMLEFT", 10, 9)
	self.ChartNote:SetPoint("BOTTOMRIGHT", -10, 9)
	self.ChartNote:SetWordWrap(false)
	self.ChartEmpty = Widgets.CreateEmptyState(box)
	self.ChartEmpty:SetPoint("CENTER")
	self.ChartEmpty:SetContent("Interface\\Icons\\INV_Misc_Coin_01", L["No history yet"], L.INCOME_EMPTY_BODY)
end

function Page:GetKey()
	local characters = SR.DB.global.income.characters
	if self.characterKey == "all" or characters[self.characterKey or ""] then
		return self.characterKey
	end
	return SR.Income.characterKey or "all"
end

local function DayTooltip(tooltip, day)
	tooltip:AddDoubleLine(L["Gold"], Util.FormatMoney(day.gold), 1, 0.82, 0, 1, 1, 1)
	tooltip:AddDoubleLine(L["Income"], Util.FormatMoney(day.income), 1, 0.82, 0, 1, 1, 1)
	tooltip:AddDoubleLine(L["Spent"], Util.FormatMoney(day.spent), 1, 0.82, 0, 1, 1, 1)
	tooltip:AddDoubleLine(L["Result"], Util.FormatProfit(day.net), 1, 0.82, 0, 1, 1, 1)
	if day.untracked ~= 0 then
		tooltip:AddDoubleLine(L["Changed without SilkRoad"], Util.FormatProfit(day.untracked), 0.7, 0.7, 0.7, 1, 1, 1)
	end
end

-- Seven days as one, counted back from today so the last week is whole.
local function GroupWeeks(days)
	local weeks = {}
	for index = #days, 1, -7 do
		local last = days[index]
		local week = { day = days[math.max(1, index - 6)].day, gold = last.gold, income = 0, spent = 0, net = 0, untracked = 0 }
		for i = math.max(1, index - 6), index do
			for _, key in ipairs({ "income", "spent", "net", "untracked" }) do
				week[key] = week[key] + days[i][key]
			end
		end
		table.insert(weeks, 1, week)
	end
	return weeks
end

function Page:RefreshGold()
	local key, range = self:GetKey(), SR:GetSetting("income.days")
	local days = SR.Income:GetDays(key, range > 0 and range or nil)

	local session = SR.Income:GetSession()
	self.cards.gold:SetData(Util.FormatMoney(SR.Income:GetGold(key)), key == "all" and L["All characters"] or "")
	local function Detail(sum)
		return L["%s in, %s out"]:format(Util.FormatMoney(sum.income), Util.FormatMoney(sum.spent))
	end
	self.cards.session:SetData(Util.FormatProfit(session.net), Detail(session))
	local today = SR.Income.Sum(SR.Income:GetSources(key, 1))
	self.cards.today:SetData(Util.FormatProfit(today.net), Detail(today))
	local week = SR.Income.Sum(SR.Income:GetSources(key, 7))
	self.cards.week:SetData(Util.FormatProfit(week.net), Detail(week))

	local daily = SR:GetSetting("income.chart") == "daily"
	local weekly = daily and #days > WEEKLY_FROM
	local points = {}
	for index, day in ipairs(weekly and GroupWeeks(days) or days) do
		local label = SR.Game.FormatDay(day.day)
		points[index] = {
			label = weekly and L["Week of %s"]:format(label) or label,
			value = daily and day.net or day.gold,
			tooltip = function(tooltip)
				DayTooltip(tooltip, day)
			end,
		}
	end
	self.Chart:SetData(points, daily and "bars" or "line")
	self.ChartEmpty:SetShown(#points == 0)
	self.ChartNote:SetText(#points == 1 and L.INCOME_FIRST_DAY or weekly and L["Each bar is a week."] or daily and L["Income minus spending, day by day."]
		or L["Gold at the end of each day."])

	local sources, rows = SR.Income:GetSources(key, range > 0 and range or nil), {}
	for _, source in ipairs(SR.Income.SOURCES) do
		local entry = sources[source.key]
		if entry then
			rows[#rows + 1] = { name = source.label, income = entry.income, spent = entry.spent }
		end
	end
	self.Sources:SetRows(rows)
	self.KindDropdown:Refresh()
	self.RangeDropdown:Refresh()
	self.CharacterDropdown:Refresh()
end

---------------------------------------------------------------------------
-- Farming sessions
---------------------------------------------------------------------------

function Page:BuildFarming(parent)
	local current = Widgets.CreateInset(parent)
	current:SetPoint("TOPLEFT")
	current:SetPoint("TOPRIGHT")
	current:SetHeight(74)
	self.Current = current
	current.Title = Widgets.CreateLabel(current, L["Current session"], "GameFontNormalSmall")
	current.Title:SetPoint("TOPLEFT", 12, -10)
	current.Value = Widgets.CreateLabel(current, "", "GameFontHighlightLarge")
	current.Value:SetPoint("TOPLEFT", current.Title, "BOTTOMLEFT", 0, -6)
	current.Detail = Widgets.CreateLabel(current, "", "GameFontDisableSmall")
	current.Detail:SetPoint("BOTTOMLEFT", 12, 10)

	current.ResetButton = Widgets.CreateButton(current, L["Reset"], 90, SR.FarmWindow.OnResetClicked)
	current.ResetButton:SetPoint("RIGHT", -12, 0)
	current.StopButton = Widgets.CreateButton(current, L["Stop"], 90, function()
		SR.FarmSession:Stop()
	end)
	current.StopButton:SetPoint("RIGHT", current.ResetButton, "LEFT", -6, 0)
	Widgets.AttachTooltip(current.StopButton, L["Stop"], L.FARM_STOP_TOOLTIP)
	current.StartButton = Widgets.CreateButton(current, L["Start"], 120, SR.FarmWindow.OnStartClicked)
	current.StartButton:SetPoint("RIGHT", current.StopButton, "LEFT", -6, 0)
	current.GoalButton = Widgets.CreateButton(current, L["Gold goal"], 110, SR.FarmWindow.AskGoal)
	current.GoalButton:SetPoint("RIGHT", current.StartButton, "LEFT", -6, 0)
	Widgets.AttachTooltip(current.GoalButton, L["Gold goal"], L.FARM_GOAL_TOOLTIP)

	local box = Widgets.CreateInset(parent)
	box:SetPoint("TOPLEFT", current, "BOTTOMLEFT", 0, -CARD_GAP)
	box:SetPoint("BOTTOMRIGHT")
	self.Past = Widgets.CreateDataTable(box, {
		columns = {
			{ key = "started", title = L["Day"], width = 90, sortDescFirst = true, format = function(_, row)
				return SR.Game.FormatDay(row.day)
			end },
			{ key = "name", title = L["Zone"] },
			{ key = "elapsed", title = L["Time"], width = 80, align = "RIGHT", sortDescFirst = true, format = function(value)
				return Util.FormatDuration(value)
			end },
			{ key = "gold", title = L["Gold"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
			{ key = "items", title = L["Items"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
			{ key = "total", title = L["Total"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
			{ key = "perHour", title = L["Per hour"], width = 110, align = "RIGHT", kind = "money", sortDescFirst = true },
		},
		sortKey = "started", sortDesc = true,
		emptyIcon = "Interface\\Icons\\INV_Misc_Bag_10",
		emptyTitle = L["No past sessions"],
		emptyBody = L.FARM_PAST_EMPTY,
		onRowClick = function(row, mouseButton, rowFrame)
			if mouseButton == "RightButton" then
				SR.Game.ShowMenu(rowFrame, row.name, { { value = "delete", label = L["Delete"] } }, function()
					SR.FarmSession:DeletePast(row.session)
				end)
			end
		end,
		onRowEnter = function(rowFrame, row)
			local session = row.session
			GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
			GameTooltip:SetText(row.name, 1, 1, 1)
			for _, key in ipairs({ "loot", "quest", "mail" }) do
				GameTooltip:AddDoubleLine(SR.Income.SOURCE_LABELS[key], Util.FormatMoney(session[key]), 1, 0.82, 0, 1, 1, 1)
			end
			GameTooltip:AddDoubleLine(L["Items looted"], tostring(session.itemCount), 1, 0.82, 0, 1, 1, 1)
			if session.unpriced > 0 then
				GameTooltip:AddLine(L["Items without a known price, not counted: %d."]:format(session.unpriced), 0.7, 0.7, 0.7, true)
			end
			GameTooltip:AddLine(L["Right-click to delete it."], 0.7, 0.7, 0.7)
			GameTooltip:Show()
		end,
	})
	self.Past:SetPoint("TOPLEFT", 6, -6)
	self.Past:SetPoint("BOTTOMRIGHT", -6, 6)
end

function Page:RefreshFarming()
	local current = self.Current
	local result = SR.FarmSession:Evaluate()
	current.Value:SetText(Util.FormatMoney(result.total))
	local detail = SR.FarmWindow.GetStatusText() .. "   " .. Util.FormatDuration(result.elapsed)
	if result.perHour then
		detail = detail .. "   " .. L["Per hour: %s."]:format(Util.FormatMoney(result.perHour))
	end
	current.Detail:SetText(detail)
	SR.FarmWindow.UpdateButtons(current.StartButton, current.StopButton, current.ResetButton)

	local rows = {}
	for index, session in ipairs(SR.DB.char.farmHistory) do
		local total = session.gold + session.items
		rows[index] = {
			session = session, day = session.day, started = session.started, name = session.zone or UNKNOWN, elapsed = session.elapsed,
			gold = session.gold, items = session.items, total = total,
			perHour = session.elapsed >= 60 and math.floor(total * 3600 / session.elapsed) or nil,
		}
	end
	self.Past:SetRows(rows)
end

function Page:Refresh()
	if not self.currentTab then
		return -- still being built
	end
	local status = SR.FarmSession:GetStatus()
	self.TrackButton:SetText((status == "none" or status == "finished") and L["Start a farming session"] or L["Show the farming session"])
	if self.currentTab == "gold" then
		self:RefreshGold()
	else
		self:RefreshFarming()
	end
end
