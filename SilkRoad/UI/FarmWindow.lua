--[[ SilkRoad - UI/FarmWindow.lua
	The farming session's own small window: its clock, the gold it gave, the
	items looted (hidden until asked for) and the buttons to run it. Opened from the Income page or
	with /silkroad track; it can stay open while playing.

	It never takes the keyboard, and it isn't in UISpecialFrames: Escape would
	close it all the time. The clock ticks once a second and only while the
	window is shown and the session runs; the rest redraws when something
	changed (Core/FarmSession.lua groups its messages).
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local FarmWindow = SR:NewComponent("FarmWindow")

local FRAME_NAME = "SilkRoadFarmFrame"
local WIDTH = 420 -- the same with the loot list open: it only grows downwards
local LINE_HEIGHT = 17
local BAR_HEIGHT = 14
local TOTALS_HEIGHT = 42 + 3 * LINE_HEIGHT + BAR_HEIGHT + 18
local COMPACT_HEIGHT = 26 + TOTALS_HEIGHT + 34 -- title, totals, buttons
local LIST_HEIGHT = 200                        -- more with the loot list open

-- What the window says about the session's state.
function FarmWindow.GetStatusText()
	local status, pausedBy = SR.FarmSession:GetStatus()
	if status == "running" then
		return "|cff55ff55" .. L["Running"] .. "|r"
	elseif status == "finished" then
		return L["Finished"]
	elseif status == "none" then
		return "|cff808080" .. L["Not started"] .. "|r"
	end
	return "|cffffd100" .. (pausedBy == "afk" and L["Paused (away)"] or pausedBy == "logout" and L["Paused (logged out)"] or L["Paused"]) .. "|r"
end

-- "Start", "Pause", "Resume": the same button here and on the Income page.
function FarmWindow.UpdateButtons(start, stop, reset)
	local status = SR.FarmSession:GetStatus()
	start:SetText(status == "running" and L["Pause"] or status == "paused" and L["Resume"] or status == "finished" and L["New session"] or L["Start"])
	stop:SetEnabled(status == "running" or status == "paused")
	reset:SetEnabled(status ~= "none")
end

function FarmWindow.OnStartClicked()
	if SR.FarmSession:GetStatus() == "running" then
		SR.FarmSession:Pause("player")
	else
		SR.FarmSession:Resume()
	end
end

function FarmWindow.OnResetClicked()
	if SR.FarmSession:GetStatus() == "finished" then
		SR.FarmSession:Reset() -- it's among the past sessions already
	else
		Widgets.Confirm(L.FARM_RESET_CONFIRM, function()
			SR.FarmSession:Reset()
		end)
	end
end

function FarmWindow.AskGoal()
	local goal = SR.FarmSession:GetGoal()
	Widgets.Prompt(L["Gold to earn in a farming session (0 for no goal):"], goal and math.floor(goal / 10000) or "", function(text)
		SR.FarmSession:SetGoal((tonumber(text) or 0) * 10000)
	end, true)
end

---------------------------------------------------------------------------
-- Building it
---------------------------------------------------------------------------

local function RestorePosition(frame)
	local point = SR:GetSetting("farm.point")
	frame:ClearAllPoints()
	if point then
		frame:SetPoint(point[1], UIParent, point[2], point[3], point[4])
	else
		frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 0)
	end
end

function FarmWindow:ResetPosition()
	SR.DB.settings.farm.point = nil
	if self.frame then
		RestorePosition(self.frame)
		self:UpdateSize() -- a settings reset closes the list too
	end
end

-- Opens or closes the loot list. The window grows downwards: its top stays put.
function FarmWindow:ShowItems(shown)
	local frame = self.frame
	SR.DB.settings.farm.showItems = shown
	local left, top = frame:GetLeft(), frame:GetTop()
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		SR.DB.settings.farm.point = { "TOPLEFT", "BOTTOMLEFT", left, top }
	end
	self:UpdateSize()
	self:Refresh()
end

function FarmWindow:UpdateSize()
	local shown = SR:GetSetting("farm.showItems")
	self.frame:SetSize(WIDTH, COMPACT_HEIGHT + (shown and LIST_HEIGHT or 0))
	self.frame.Inset:SetShown(shown)
	self.frame.ItemsButton:SetText(shown and L["Hide loot"] or L["Show loot"])
end

function FarmWindow:CreateLine(key, label, tooltip)
	local parent = self.frame.Totals
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(LINE_HEIGHT)
	line:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -(42 + #self.lines * LINE_HEIGHT))
	line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, -(42 + #self.lines * LINE_HEIGHT))
	line.Label = Widgets.CreateLabel(line, label, "GameFontNormalSmall")
	line.Label:SetPoint("LEFT")
	line.Value = Widgets.CreateLabel(line, "", "GameFontHighlightSmall", "RIGHT")
	line.Value:SetPoint("RIGHT")
	if tooltip then
		line:EnableMouse(true)
		line:SetScript("OnEnter", tooltip)
		line:SetScript("OnLeave", GameTooltip_Hide)
	end
	self.lines[#self.lines + 1] = line
	self.lines[key] = line
end

-- Where the gold came from, and where it went.
local function ShowGold(line)
	GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
	GameTooltip:SetText(L["Gold earned"], 1, 1, 1)
	GameTooltip:AddLine(L.FARM_GOLD_TOOLTIP, 1, 0.82, 0, true)
	SR.Income.AddSourceLines(GameTooltip, SR.DB.char.farm.sources, "income")
	GameTooltip:Show()
end

local function ShowSpent(line)
	GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
	GameTooltip:SetText(L["Spent"], 1, 1, 1)
	GameTooltip:AddLine(L.FARM_SPENT_TOOLTIP, 1, 0.82, 0, true)
	SR.Income.AddSourceLines(GameTooltip, SR.DB.char.farm.sources, "spent")
	GameTooltip:Show()
end

-- What everything looted of an item sells for. "?" is a price nobody knows,
-- "-" is somebody who doesn't buy it.
local function FormatVendor(value)
	if value == 0 then
		return "|cff808080-|r"
	end
	return value and Util.FormatMoney(value) or "|cff808080?|r"
end

local function FormatAuction(value, row)
	if row.bound then
		return "|cff808080-|r"
	end
	return value and SR.Prices:MarkPrice(Util.FormatMoney(value), row.supplyWarning) or "|cff808080?|r"
end

-- The item, where it came from, and one's prices.
local function ShowItem(rowFrame, row)
	GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	if row.link then
		GameTooltip:SetHyperlink(row.link)
	else
		GameTooltip:SetItemByID(row.itemID)
	end
	GameTooltip:AddLine(" ")
	for _, from in ipairs(row.from) do
		GameTooltip:AddDoubleLine(SR.FarmSession.LOOT_LABELS[from.source], "x" .. from.count, 1, 0.82, 0, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine(L["Vendor, each"], FormatVendor(row.vendor), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Auction house, each, after the cut"], FormatAuction(row.auction, row), 1, 0.82, 0, 1, 1, 1)
	SR.Prices:AddSupplyLine(GameTooltip, row.supplyWarning)
	GameTooltip:Show()
end

function FarmWindow:Create()
	local frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
	self.frame = frame
	ButtonFrameTemplate_HidePortrait(frame)
	Widgets.DressWindow(frame)
	frame:SetTitle(L["Farming session"])
	frame:SetSize(WIDTH, COMPACT_HEIGHT)
	frame:SetFrameStrata("MEDIUM")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(f)
		f:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(f)
		f:StopMovingOrSizing()
		local point, _, relativePoint, x, y = f:GetPoint(1)
		SR.DB.settings.farm.point = { point, relativePoint, x, y }
	end)
	RestorePosition(frame)
	frame:Hide()

	local totals = Widgets.CreateInset(frame)
	totals:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -26)
	totals:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -26)
	totals:SetHeight(TOTALS_HEIGHT)
	frame.Totals = totals
	frame.Timer = Widgets.CreateLabel(totals, "0:00", "GameFontHighlightLarge")
	frame.Timer:SetPoint("TOPLEFT", 12, -12)
	frame.Status = Widgets.CreateLabel(totals, "", "GameFontHighlightSmall", "RIGHT")
	frame.Status:SetPoint("TOPRIGHT", -12, -15)

	self.lines = {}
	self:CreateLine("gold", L["Gold earned"], ShowGold)
	self:CreateLine("perHour", L["Per hour"])
	self:CreateLine("spent", L["Spent"], ShowSpent)

	-- The goal: a bar, with the figures written over it.
	local goal = CreateFrame("Button", nil, totals)
	goal:SetHeight(BAR_HEIGHT)
	goal:SetPoint("BOTTOMLEFT", 12, 10)
	goal:SetPoint("BOTTOMRIGHT", -12, 10)
	goal.Back = goal:CreateTexture(nil, "BACKGROUND")
	goal.Back:SetAllPoints()
	goal.Back:SetColorTexture(1, 1, 1, 0.08)
	goal.Fill = goal:CreateTexture(nil, "ARTWORK")
	goal.Fill:SetPoint("TOPLEFT")
	goal.Fill:SetPoint("BOTTOMLEFT")
	goal.Fill:SetColorTexture(0.098, 0.620, 0.439, 0.9)
	goal.Text = Widgets.CreateLabel(goal, "", "GameFontHighlightSmall", "CENTER")
	goal.Text:SetPoint("CENTER")
	goal:SetScript("OnClick", self.AskGoal)
	Widgets.AttachTooltip(goal, L["Gold goal"], L.FARM_GOAL_TOOLTIP)
	frame.Goal = goal

	local start = Widgets.CreateButton(frame, L["Start"], 110, self.OnStartClicked)
	start:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 8, 6)
	local stop = Widgets.CreateButton(frame, L["Stop"], 90, function()
		SR.FarmSession:Stop()
	end)
	stop:SetPoint("LEFT", start, "RIGHT", 6, 0)
	Widgets.AttachTooltip(stop, L["Stop"], L.FARM_STOP_TOOLTIP)
	local reset = Widgets.CreateButton(frame, L["Reset"], 90, self.OnResetClicked)
	reset:SetPoint("LEFT", stop, "RIGHT", 6, 0)
	frame.ItemsButton = Widgets.CreateButton(frame, L["Show loot"], 96, function()
		self:ShowItems(not SR:GetSetting("farm.showItems"))
	end)
	frame.ItemsButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 6)
	frame.StartButton, frame.StopButton, frame.ResetButton = start, stop, reset

	-- The template's inset holds the list.
	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", totals, "BOTTOMLEFT", 0, -4)
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 32)
	Widgets.DressInset(frame.Inset)
	frame.Items = Widgets.CreateDataTable(frame.Inset, {
		columns = {
			{ key = "name", title = L["Item"], kind = "item" },
			{ key = "count", title = L["Amount"], width = 64, align = "RIGHT", sortDescFirst = true },
			{ key = "vendorValue", title = L["Vendor"], width = 86, align = "RIGHT", sortDescFirst = true, format = FormatVendor },
			{ key = "auctionValue", title = L["Auction house"], width = 104, align = "RIGHT", sortDescFirst = true, format = FormatAuction },
		},
		sortKey = "auctionValue", sortDesc = true, rowHeight = 20, fillWidth = true,
		onRowEnter = ShowItem,
		emptyIcon = "Interface\\Icons\\INV_Misc_Bag_10",
		emptyTitle = L["No loot yet"],
		emptyBody = "",
	})
	frame.Items:SetPoint("TOPLEFT", 6, -6)
	frame.Items:SetPoint("BOTTOMRIGHT", -6, 6)
	self:UpdateSize()

	frame:SetScript("OnShow", function()
		SR.DB.char.farmWindowShown = true
		self:Refresh()
		self:Tick()
	end)
	-- Closed by the player: a /reload or the interface being hidden isn't.
	frame.CloseButton:HookScript("OnClick", function()
		SR.DB.char.farmWindowShown = false
	end)
end

---------------------------------------------------------------------------
-- Updating it
---------------------------------------------------------------------------

function FarmWindow:IsShown()
	return self.frame ~= nil and self.frame:IsShown()
end

function FarmWindow:Refresh()
	if not self:IsShown() then
		return
	end
	local frame, lines = self.frame, self.lines
	local result = SR.FarmSession:Evaluate()
	frame.Timer:SetText(Util.FormatClock(result.elapsed))
	frame.Status:SetText(self.GetStatusText())
	lines.gold.Value:SetText(Util.FormatMoney(result.gold))
	lines.perHour.Value:SetText(Util.FormatMoney(result.perHour))
	lines.spent.Value:SetText(Util.FormatMoney(result.spent))
	self:RefreshGoal(result)
	self.UpdateButtons(frame.StartButton, frame.StopButton, frame.ResetButton)

	if not frame.Inset:IsShown() then
		return
	end
	local finished = SR.FarmSession:GetStatus() == "finished" -- its prices are those of the end
	-- A row per item, whatever it came from: the tooltip says where.
	local rows, byItem = {}, {}
	for _, item in ipairs(SR.FarmSession:GetItems()) do
		local key = ("%d:%s"):format(item.itemID, item.entry.suffix or "")
		local row = byItem[key]
		if not row then
			local display = Util.GetItemDisplay(item.itemID)
			local suffixed = item.link and item.link:match("%[(.-)%]") -- "of the Bear"
			row = {
				itemID = item.itemID, link = item.link, name = suffixed or display.name, icon = display.icon, quality = display.quality,
				count = 0, from = {}, vendor = item.vendor, auction = item.auction, bound = item.bound,
				supplyWarning = not finished and item.auction and SR.Prices:DescribeSupply(item.itemID, nil, item.variant) or nil,
			}
			byItem[key] = row
			rows[#rows + 1] = row
		end
		row.count = row.count + item.count
		row.from[#row.from + 1] = { source = item.source, count = item.count }
	end
	for _, row in ipairs(rows) do
		row.vendorValue = row.vendor and row.vendor * row.count
		row.auctionValue = row.auction and row.auction * row.count
		table.sort(row.from, function(a, b)
			if a.count ~= b.count then
				return a.count > b.count
			end
			return a.source < b.source
		end)
	end
	frame.Items:SetRows(rows)
end

function FarmWindow:RefreshGoal(result)
	local goal = self.frame.Goal
	local share, seconds = SR.FarmSession:GetProgress(result)
	goal.Fill:SetShown(share ~= nil and share > 0)
	if not share then
		goal.Text:SetText("|cff808080" .. L["Click to set a gold goal"] .. "|r")
		return
	end
	goal.Fill:SetWidth(math.max(1, goal:GetWidth() * share))
	local text = ("%d%% / %s"):format(math.floor(share * 100), Util.FormatMoney(SR.FarmSession:GetGoal()))
	if seconds and seconds > 0 then
		text = text .. "  " .. L["(%s left)"]:format(Util.FormatDuration(seconds))
	end
	goal.Text:SetText(text)
end

-- The clock, and what depends on it. One chain of timers at most.
function FarmWindow:Tick()
	if self.ticking or not self:IsShown() or SR.FarmSession:GetStatus() ~= "running" then
		return
	end
	self.ticking = true
	C_Timer.After(1, function()
		self.ticking = false
		if not self:IsShown() or SR.FarmSession:GetStatus() ~= "running" then
			return
		end
		self.seconds = (self.seconds or 0) + 1
		self.frame.Timer:SetText(Util.FormatClock(SR.FarmSession:GetElapsed()))
		if self.seconds % 5 == 0 then -- the rate moves slowly
			local result = SR.FarmSession:Evaluate()
			self.lines.perHour.Value:SetText(Util.FormatMoney(result.perHour))
			self:RefreshGoal(result)
		end
		self:Tick()
	end)
end

function FarmWindow:Show()
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
end

function FarmWindow:Toggle()
	if self:IsShown() then
		SR.DB.char.farmWindowShown = false
		self.frame:Hide()
	else
		self:Show()
	end
end

function FarmWindow:OnEnable()
	SR:RegisterCallback("FARM_UPDATED", function()
		self:Refresh()
		self:Tick()
	end)
	if SR.DB.char.farmWindowShown then
		self:Show()
	end
end

SR:RegisterSlashCommand("track", L["show or hide the farming session window"], function()
	FarmWindow:Toggle()
end)
