--[[ SilkRoad - UI/AuctionHouseUpgrades.lua
	The "Upgrades" tab of the auction house window: pick a type of gear and a
	slot on the left, and the auction house is searched for pieces better than
	what's worn there. Without an addon that scores gear
	(Core/Scores.lua) the tab is greyed out. The one selected can be bought on the right, with two
	clicks (Buy, then Confirm) like on the Buy Lists tab.

	Searching is Core/AuctionUpgrades.lua's, buying Core/AuctionBuyer.lua's.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets
local AuctionFrames = SR.AuctionFrames
local Views = SR.UpgradeViews

local Tab = SR:NewComponent("UpgradesTab")

local TAB_ID = "SilkRoadUpgrades"
local CARD_WIDTH = 214
local TEXT_WIDTH = CARD_WIDTH - 24

function Tab:OnEnable()
	SR:RegisterEvent(SR.Game.auctionEvents.opened, function()
		self:UpdateTabButton()
	end)
	SR:RegisterCallback("AUCTION_UPGRADES_UPDATED", function()
		if self.panel then
			if self.entry and SR.AuctionUpgrades.state == "idle" then
				self.entry = nil
			end
			self:UpdateStatus()
			self.updater:Request()
		end
	end)
	SR:RegisterCallback("AUCTION_BUYER_UPDATED", function()
		self:UpdateCard()
	end)
	SR:RegisterCallback("UPGRADES_CHANGED", function()
		if self.panel and self.panel:IsVisible() then
			self.Profile:Refresh()
			self.updater:Request()
		end
	end)
end

-- Called by AuctionHouseTab once Blizzard's auction house UI exists.
function Tab:Create(LibAHTab)
	if self.panel or LibAHTab:DoesIDExist(TAB_ID) then
		return
	end
	local panel = AuctionFrames.CreateTabPanel("SilkRoadUpgradesPanel")
	self.panel = panel
	self.updater = Views.NewUpdater(function()
		return self:UpdateRows()
	end)

	self:CreateToolbar(panel)

	-- A category that opens into others waits for the choice in it, or for Search.
	self.Menu = Views.CreateCategoryMenu(panel, function(category, folded)
		if not folded and not (category and category.children) then
			self:Search()
		end
	end)
	self.Menu:SetPoint("TOPLEFT", 0, AuctionFrames.CONTENT_TOP)
	self.Menu:SetPoint("BOTTOMLEFT")

	self:CreateCard(panel)

	local box = Widgets.CreateInset(panel, "auctionhouse-background-index")
	box:SetPoint("TOPLEFT", self.Menu, "TOPRIGHT", 2, 0)
	box:SetPoint("BOTTOMRIGHT", self.Card, "BOTTOMLEFT", -2, 0)
	self.Table = Widgets.CreateDataTable(box, {
		columns = {
			{ key = "name", title = L["Item"], kind = "item" },
			{ key = "level", title = L["Level"], width = 46, align = "RIGHT", sortDescFirst = true, format = Views.FormatLevel },
			{
				key = "gain", title = L["Upgrade"], width = 92, align = "RIGHT", sortDescFirst = true,
				format = function(_, row) return Views.FormatGain(row.rating) end,
			},
			{ key = "price", title = L["Price"], width = 88, kind = "money", align = "RIGHT" },
		},
		sortKey = "gain", sortDesc = true,
		emptyIcon = "Interface\\Icons\\INV_Chest_Plate16",
		onRowEnter = Views.ShowRowTooltip,
		onRowClick = function(row, mouseButton, rowFrame)
			if mouseButton == "RightButton" then
				self:ShowRowMenu(row, rowFrame)
			else
				self:SelectRow(row)
			end
		end,
	})
	self.Table:SetPoint("TOPLEFT", 6, -6)
	self.Table:SetPoint("BOTTOMRIGHT", -6, 24)
	self.Table.Empty:SetWidth(320)
	self.Table.Empty.Body:SetWidth(300)

	self.Status = Widgets.CreateLabel(box, "", "GameFontHighlightSmall")
	self.Status:SetPoint("BOTTOMLEFT", 10, 8)

	panel:SetScript("OnShow", function()
		self:OnShow()
	end)

	LibAHTab:CreateTab(TAB_ID, panel, L["Upgrades"], L["Upgrades"])
	AuctionFrames.SkinTab(LibAHTab, TAB_ID, panel)

	local button = LibAHTab:GetButton(TAB_ID)
	self.TabButton = button
	button:SetScript("OnClick", function()
		if SR.Scores:IsAvailable() then
			LibAHTab:SetSelected(TAB_ID)
		end
	end)
	button:HookScript("OnEnter", function()
		if not SR.Scores:IsAvailable() then
			Widgets.ShowTooltip(button, L["Upgrades"], L.SCORE_SOURCE_NONE)
		end
	end)
	button:HookScript("OnLeave", GameTooltip_Hide)
	self:UpdateTabButton()
end

-- Greyed out when nothing can score gear. Not with Disable: switching tabs
-- enables every tab button again (PanelTemplates_DeselectTab).
function Tab:UpdateTabButton()
	local button = self.TabButton
	if button then
		local available = SR.Scores:IsAvailable()
		button:SetAlpha(available and 1 or 0.6)
		button:SetNormalFontObject(available and "GameFontNormalSmall" or "GameFontDisableSmall")
		button:SetHighlightFontObject(available and "GameFontHighlightSmall" or "GameFontDisableSmall")
	end
end

function Tab:CreateToolbar(panel)
	self.SearchBox = Widgets.CreateSearchBox(panel, 130, function() end)
	self.SearchBox:SetPoint("TOPLEFT", AuctionFrames.TOOLBAR_LEFT + 6, AuctionFrames.TOOLBAR_Y - 1)
	self.SearchBox:HookScript("OnEnterPressed", function(box)
		box:ClearFocus()
		self:Search()
	end)

	self.Levels = Views.CreateLevelRange(panel, function()
		self:Search()
	end)
	self.Levels:SetPoint("LEFT", self.SearchBox, "RIGHT", 12, 0)

	self.Profile = Views.CreateProfileDropdown(panel, 160)
	self.Profile:SetPoint("LEFT", self.Levels, "RIGHT", 2, 0)

	self.OnlyUpgrades = Views.CreateOnlyUpgradesCheckbox(panel, function()
		self.updater:Request()
	end)
	self.OnlyUpgrades:SetPoint("LEFT", self.Profile, "RIGHT", 6, 0)

	self.SearchButton = Widgets.CreateButton(panel, L["Search"], 90, function()
		self:Search()
	end)
	self.SearchButton:SetPoint("TOPRIGHT", -8, AuctionFrames.TOOLBAR_Y)
end

function Tab:CreateCard(panel)
	local card = Widgets.CreateInset(panel, "auctionhouse-background-index")
	card:SetPoint("TOPRIGHT", 0, AuctionFrames.CONTENT_TOP)
	card:SetPoint("BOTTOMRIGHT")
	card:SetWidth(CARD_WIDTH)
	self.Card = card

	card.Icon = card:CreateTexture(nil, "ARTWORK")
	card.Icon:SetSize(32, 32)
	card.Icon:SetPoint("TOPLEFT", 12, -12)

	card.Name = Widgets.CreateLabel(card, "", "GameFontNormal")
	card.Name:SetPoint("TOPLEFT", card.Icon, "TOPRIGHT", 8, 0)
	card.Name:SetWidth(TEXT_WIDTH - 40)
	card.Name:SetMaxLines(2)

	card.Gain = Widgets.CreateLabel(card, "", "GameFontHighlight")
	card.Gain:SetPoint("TOPLEFT", card.Icon, "BOTTOMLEFT", 0, -12)
	card.Gain:SetWidth(TEXT_WIDTH)

	card.Changes = Widgets.CreateLabel(card, "", "GameFontHighlightSmall")
	card.Changes:SetPoint("TOPLEFT", card.Gain, "BOTTOMLEFT", 0, -6)
	card.Changes:SetWidth(TEXT_WIDTH)
	card.Changes:SetSpacing(3)

	card.Message = Widgets.CreateLabel(card, "", "GameFontDisableSmall")
	card.Message:SetPoint("BOTTOMLEFT", 12, 10)
	card.Message:SetWidth(TEXT_WIDTH)

	card.CancelButton = Widgets.CreateButton(card, L["Cancel"], TEXT_WIDTH, function()
		SR.AuctionBuyer:Cancel()
	end)
	card.CancelButton:SetPoint("BOTTOMLEFT", 12, 48)

	card.BuyButton = Widgets.CreateButton(card, L["Buy"], TEXT_WIDTH, function()
		self:OnBuyClicked()
	end)
	card.BuyButton:SetPoint("BOTTOMLEFT", card.CancelButton, "TOPLEFT", 0, 6)

	card.Market = Widgets.CreateLabel(card, "", "GameFontHighlight")
	card.Market:SetPoint("BOTTOMLEFT", card.BuyButton, "TOPLEFT", 0, 10)
	card.Market:SetWidth(TEXT_WIDTH)

	card.Hint = Widgets.CreateLabel(card, L.AH_UPGRADES_HINT, "GameFontDisable", "CENTER")
	card.Hint:SetPoint("CENTER")
	card.Hint:SetWidth(CARD_WIDTH - 40)
end

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------

function Tab:OnShow()
	SR.Scores:Invalidate() -- another addon's scale may have changed meanwhile
	self.Menu:Refresh()
	self.Levels:Refresh()
	self.Profile:Refresh()
	self.OnlyUpgrades:Refresh()
	-- The Buy Lists tab uses the same buyer: take it back.
	if self.entry and SR.AuctionBuyer.itemKey ~= self.entry.itemKey then
		SR.AuctionBuyer:Select(self.entry.itemID, self.entry.itemKey)
	end
	self:UpdateStatus()
	self:UpdateRows()
	self.updater:Request()
end

function Tab:Search()
	local minLevel, maxLevel = self.Levels:GetLevels()
	if self.entry then
		self.entry = nil
		SR.AuctionBuyer:Reset()
	end
	SR.AuctionUpgrades:Search({
		category = self.Menu.selected, minLevel = minLevel, maxLevel = maxLevel,
		text = self.SearchBox:GetText() or "",
	})
end

function Tab:SelectRow(row)
	self.entry, self.row = row.entry, row
	SR.AuctionBuyer:Select(row.itemID, row.entry.itemKey)
	self:UpdateRows()
end

function Tab:ShowRowMenu(row, rowFrame)
	SR.Game.ShowMenu(rowFrame, row.name, {
		{ label = L["Where to get it"], action = "source" },
		{ label = L["Add to a buy list..."], action = "list" },
	}, function(option)
		if option.action == "source" then
			SR.SourcePopup:ShowItem(row.itemID)
		else
			SR.UI:ShowItemBuyListMenu(row.itemID, rowFrame)
		end
	end)
end

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------

function Tab:OnBuyClicked()
	local buyer = SR.AuctionBuyer
	if not self.entry or buyer.itemKey ~= self.entry.itemKey then
		return
	end
	if buyer.state == "confirm" then
		buyer:Confirm(1)
	elseif buyer.state == "ready" then
		buyer:Buy(1)
	end
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------

local SEARCH_LABELS = {
	scanning = L["Waiting for the price scan to finish..."],
	throttled = L["Waiting for the auction house..."],
	searching = L["Searching..."],
}

function Tab:UpdateStatus()
	if not self.panel:IsVisible() then
		return
	end
	local search = SR.AuctionUpgrades
	local text = SEARCH_LABELS[search.state] or search.message or ""
	if search.state == "loading" then
		text = L["Loading items... %d left"]:format(search.left)
	elseif search.state == "ready" then
		text = L["%d of %d items"]:format(#self.Table.rows, #search.entries)
	end
	self.Status:SetText(text)
end

-- Returns how many items can't be rated yet.
function Tab:UpdateRows()
	if not self.panel:IsVisible() then
		return 0
	end
	local search = SR.AuctionUpgrades
	local rows, unrated = SR.Upgrades:BuildRows(search.entries, {
		onlyUpgrades = SR:GetSetting("upgrades.onlyUpgrades"),
	})
	for _, row in ipairs(rows) do
		row.price = row.entry.price
		if row.entry == self.entry then
			self.row = row
		end
	end
	local config = self.Table.config
	if search.state == "idle" then
		config.emptyTitle, config.emptyBody = L["Choose what to look for"], L.AH_UPGRADES_IDLE_BODY
	elseif search.state == "ready" then
		config.emptyTitle, config.emptyBody = L["No upgrades found"], Views.DescribeEmpty(L.AH_UPGRADES_EMPTY_BODY)
	elseif search.state == "failed" then
		config.emptyTitle, config.emptyBody = L["The search failed"], search.message
	else
		config.emptyTitle, config.emptyBody = L["Looking for gear..."], ""
	end
	self.Table:SetSelected(function(row) return row.entry == self.entry end)
	self.Table:SetRows(rows)
	self:UpdateStatus()
	self:UpdateCard()
	return unrated
end

local BUYER_LABELS = {
	throttled = L["Waiting for the auction house..."],
	searching = L["Searching..."],
	quoting = L["Getting the price..."],
	buying = L["Buying..."],
}

function Tab:UpdateCard()
	local card = self.Card
	if not card or not self.panel:IsVisible() then
		return
	end
	local row = self.entry and self.row
	local selected = row ~= nil
	for _, region in ipairs({ card.Icon, card.Name, card.Gain, card.Changes, card.Market, card.BuyButton, card.CancelButton, card.Message }) do
		region:SetShown(selected)
	end
	card.Hint:SetShown(not selected)
	if not selected then
		return
	end

	card.Icon:SetTexture(row.icon)
	card.Name:SetText(Util.ColorByQuality(row.name, row.quality))
	card.Gain:SetText(Views.FormatGain(row.rating))
	local lines = {}
	Views.AddComparison(row, function(text)
		lines[#lines + 1] = text
	end)
	card.Changes:SetText(table.concat(lines, "\n"))

	local buyer = SR.AuctionBuyer
	local state = buyer.state
	local mine = buyer.itemKey == self.entry.itemKey
	local listing = mine and (state == "ready" or state == "confirm" or state == "quoting" or state == "buying") and buyer.listings[1]
	if listing then
		card.Market:SetText(L["%d for sale, from %s"]:format(buyer:GetAvailable(), Util.FormatMoney(listing.unitPrice)))
	elseif mine and state == "ready" then
		card.Market:SetText(Util.ColorText(L["None for sale right now."], "ffff4040"))
	else
		card.Market:SetText(BUYER_LABELS[state] or "")
	end

	local button = card.BuyButton
	if listing and state == "confirm" and buyer.quote then
		button:SetText(L["Confirm: %d for %s"]:format(buyer.quote.quantity, Util.FormatMoney(buyer.quote.total or 0)))
		button:SetEnabled(true)
	elseif listing and state == "ready" then
		button:SetText(L["Buy"])
		button:SetEnabled(true)
	else
		button:SetText(L["Buy"])
		button:SetEnabled(false)
	end
	card.CancelButton:SetEnabled(mine and (state == "confirm" or state == "quoting"))
	card.Message:SetText(mine and buyer.message or "")
end
