--[[ SilkRoad - UI/AuctionHouseBuyLists.lua
	The "Buy Lists" tab of the auction house window: pick a list, then buy
	what's left of it item by item. Each purchase takes two clicks (Buy,
	then Confirm at the price the server quotes); the game doesn't let
	addons buy without a click.

	Lists can be made, renamed, copied, deleted and edited here too. The
	temporary list (see Core/BuyLists.lua) is filled by the professions
	window's "Search materials" button and can be saved as a new list.
	Items a merchant was seen selling are marked, so they aren't bought here
	by mistake.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets
local AuctionFrames = SR.AuctionFrames

local Tab = SR:NewComponent("BuyListsTab")

local TAB_ID = "SilkRoadBuyLists"
local CARD_WIDTH = 300
local VENDOR_COLOR = "ffff8040"

function Tab:OnEnable()
	SR:RegisterCallback("BUYLISTS_UPDATED", function()
		self:Refresh()
	end)
	SR:RegisterCallback("AUCTION_BUYER_UPDATED", function()
		self:UpdateCard()
	end)
	SR:RegisterCallback("PRICES_UPDATED", function()
		self:Refresh()
	end)
	local bagsChanged = Util.Debounce(0.5, function()
		self:Refresh()
	end)
	for _, event in ipairs(SR.Game.events.bagsChanged) do
		SR:RegisterEvent(event, bagsChanged)
	end
end

-- Called by AuctionHouseTab once Blizzard's auction house UI exists.
function Tab:Create(LibAHTab)
	if self.panel or LibAHTab:DoesIDExist(TAB_ID) then
		return
	end
	local panel = AuctionFrames.CreateTabPanel("SilkRoadBuyListsPanel")
	self.panel = panel

	-- Top row: which list, and what can be done with it.
	self.ListDropdown = Widgets.CreateDropdown(panel, 180, function()
		local options = {}
		local temporary = SR.BuyLists:GetList(SR.BuyLists.TEMP_ID)
		if temporary then
			options[1] = { value = temporary.id, label = L["%s (temporary)"]:format(temporary.name) }
		end
		for _, list in ipairs(SR.BuyLists:GetLists()) do
			options[#options + 1] = { value = list.id, label = list.name }
		end
		return options
	end, function()
		local list = self:CurrentList()
		return list and list.id
	end, function(id)
		self:ShowList(id)
	end)
	self.ListDropdown:SetPoint("TOPLEFT", AuctionFrames.TOOLBAR_LEFT, AuctionFrames.TOOLBAR_Y)

	local previous = self.ListDropdown
	local function ListButton(label, width, run)
		local button = Widgets.CreateButton(panel, label, width, run)
		button:SetPoint("LEFT", previous, "RIGHT", previous == self.ListDropdown and 8 or 4, 0)
		previous = button
		return button
	end
	self.NewButton = ListButton(L["New"], 60, function() self:NewList() end)
	self.RenameButton = ListButton(L["Rename"], 80, function() self:RenameList() end)
	self.CopyButton = ListButton(L["Copy"], 120, function() self:CopyList() end)
	self.DeleteButton = ListButton(L["Delete"], 70, function() self:DeleteList() end)

	local manage = Widgets.CreateButton(panel, L["Manage lists"], 120, function()
		SR.UI:OpenPage("buylists")
	end)
	manage:SetPoint("TOPRIGHT", -8, AuctionFrames.TOOLBAR_Y)

	self:CreateCard(panel)

	-- Left: the list's items, their total and the add row, in one box.
	local box = AuctionFrames.CreateInset(panel, "auctionhouse-background-index")
	box:SetPoint("TOPLEFT", 0, AuctionFrames.CONTENT_TOP)
	box:SetPoint("BOTTOMRIGHT", self.Card, "BOTTOMLEFT", -4, 0)
	self.ListBox = box
	self:CreateAddRow(box)

	self.Items = Widgets.CreateDataTable(box, {
		columns = {
			{
				key = "name", title = L["Item"], kind = "item",
				format = function(value, row)
					local name = Util.ColorByQuality(value, row.quality)
					if row.vendorSold then
						name = name .. " " .. Util.ColorText(L["(vendor)"], VENDOR_COLOR)
					end
					return name
				end,
			},
			{
				key = "remaining", title = L["Left"], width = 56, align = "RIGHT", sortDescFirst = true,
				format = function(value)
					return value == 0 and Util.ColorText(L["done"], "ff55ff55") or tostring(value)
				end,
			},
			{ key = "unitPrice", title = L["Each (AH)"], width = 96, kind = "money", align = "RIGHT", sortDescFirst = true },
			{ key = "cost", title = L["Total"], width = 104, kind = "money", align = "RIGHT", sortDescFirst = true },
		},
		sortKey = "name",
		emptyIcon = "Interface\\Icons\\INV_Misc_Note_01",
		emptyTitle = L["No buy lists"],
		emptyBody = L.AH_BUYLISTS_EMPTY_BODY,
		onRowClick = function(row, mouseButton, rowFrame)
			if mouseButton == "RightButton" then
				self:ShowItemMenu(row, rowFrame)
			else
				self:SelectItem(row.itemID)
			end
		end,
	})
	self.Items:SetPoint("TOPLEFT", 8, -8)
	self.Items:SetPoint("BOTTOMRIGHT", -8, 58)

	-- Progress of the list, between its items and the add row.
	self.Summary = Widgets.CreateLabel(box, "", "GameFontHighlightSmall")
	self.Summary:SetPoint("TOPLEFT", self.Items, "BOTTOMLEFT", 2, -6)

	panel:SetScript("OnShow", function()
		self:Refresh()
	end)

	LibAHTab:CreateTab(TAB_ID, panel, L["Buy Lists"], L["Buy Lists"])
	AuctionFrames.SkinTab(LibAHTab, TAB_ID, panel)

	local card = self.Card
	SR.Skin:Widgets("Button", self.NewButton, self.RenameButton, self.CopyButton, self.DeleteButton,
		manage, self.AddButton, card.BuyButton, card.CancelButton, card.NextButton)
	SR.Skin:Widgets("Dropdown", self.ListDropdown)
	SR.Skin:Widgets("EditBox", self.ItemInput, self.AmountInput, card.Quantity)
	SR.Skin:Widgets("ScrollBar", self.Items.ScrollBar)
end

-- Bottom left: put another item on the list.
function Tab:CreateAddRow(panel)
	local itemLabel = Widgets.CreateLabel(panel, L["Add item"], "GameFontNormal")
	itemLabel:SetPoint("BOTTOMLEFT", 14, 14)

	self.ItemInput = Widgets.CreateInput(panel, 160, function()
		self:AddFromInput()
	end)
	self.ItemInput:SetPoint("LEFT", itemLabel, "RIGHT", 12, 0)
	self.Suggestions = Widgets.AttachItemSuggestions(self.ItemInput, function()
		self.AmountInput:SetFocus()
		self.AmountInput:HighlightText()
	end, true) -- upwards: the row is at the bottom of the window
	Widgets.AttachTooltip(self.ItemInput, L["Add item"], L.ITEM_SUGGEST_HINT)

	local amountLabel = Widgets.CreateLabel(panel, L["Amount"], "GameFontNormal")
	amountLabel:SetPoint("LEFT", self.ItemInput, "RIGHT", 12, 0)

	self.AmountInput = Widgets.CreateInput(panel, 44, function()
		self:AddFromInput()
	end)
	self.AmountInput:SetNumeric(true)
	self.AmountInput:SetText("1")
	self.AmountInput:SetPoint("LEFT", amountLabel, "RIGHT", 10, 0)

	self.AddButton = Widgets.CreateButton(panel, L["Add"], 70, function()
		self:AddFromInput()
	end)
	self.AddButton:SetPoint("LEFT", self.AmountInput, "RIGHT", 8, 0)

	-- Shift-clicking an item while the box has focus drops its link in.
	if ChatFrameUtil and ChatFrameUtil.InsertLink then
		hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
			if link and self.ItemInput:HasFocus() then
				self.ItemInput:SetText(link)
			end
		end)
	end
end

function Tab:CreateCard(panel)
	local card = AuctionFrames.CreateInset(panel, "auctionhouse-background-index")
	card:SetPoint("TOPRIGHT", 0, AuctionFrames.CONTENT_TOP)
	card:SetPoint("BOTTOMRIGHT")
	card:SetWidth(CARD_WIDTH)
	self.Card = card

	card.Icon = card:CreateTexture(nil, "ARTWORK")
	card.Icon:SetSize(36, 36)
	card.Icon:SetPoint("TOPLEFT", 12, -12)

	card.Name = Widgets.CreateLabel(card, "", "GameFontNormalLarge")
	card.Name:SetPoint("TOPLEFT", card.Icon, "TOPRIGHT", 10, -2)
	card.Name:SetWidth(CARD_WIDTH - 70)
	card.Name:SetWordWrap(false)

	card.Need = Widgets.CreateLabel(card, "", "GameFontHighlightSmall")
	card.Need:SetPoint("TOPLEFT", card.Name, "BOTTOMLEFT", 0, -4)

	card.Market = Widgets.CreateLabel(card, "", "GameFontHighlight")
	card.Market:SetPoint("TOPLEFT", card.Icon, "BOTTOMLEFT", 0, -14)
	card.Market:SetWidth(CARD_WIDTH - 24)
	card.Market:SetSpacing(3)

	local quantityLabel = Widgets.CreateLabel(card, L["Quantity"], "GameFontNormal")
	quantityLabel:SetPoint("TOPLEFT", card.Market, "BOTTOMLEFT", 0, -16)

	card.Quantity = Widgets.CreateInput(card, 70, function()
		self:UpdateCard()
	end)
	card.Quantity:SetNumeric(true)
	card.Quantity:SetPoint("LEFT", quantityLabel, "RIGHT", 12, 0)
	card.Quantity:HookScript("OnTextChanged", function()
		-- A quote is only good for the quantity it was asked for.
		local quote = SR.AuctionBuyer.quote
		if quote and not quote.auctionID and quote.quantity ~= self:GetQuantity() then
			SR.AuctionBuyer:Cancel()
		end
		self:UpdateCard()
	end)

	card.Cost = Widgets.CreateLabel(card, "", "GameFontHighlightSmall")
	card.Cost:SetPoint("TOPLEFT", quantityLabel, "BOTTOMLEFT", 0, -12)
	card.Cost:SetWidth(CARD_WIDTH - 24)

	card.BuyButton = Widgets.CreateButton(card, L["Buy"], CARD_WIDTH - 24, function()
		self:OnBuyClicked()
	end)
	card.BuyButton:SetPoint("TOPLEFT", card.Cost, "BOTTOMLEFT", 0, -14)

	card.CancelButton = Widgets.CreateButton(card, L["Cancel"], (CARD_WIDTH - 30) / 2, function()
		SR.AuctionBuyer:Cancel()
	end)
	card.CancelButton:SetPoint("TOPLEFT", card.BuyButton, "BOTTOMLEFT", 0, -6)

	card.NextButton = Widgets.CreateButton(card, L["Next item"], (CARD_WIDTH - 30) / 2, function()
		self:SelectNext()
	end)
	card.NextButton:SetPoint("TOPRIGHT", card.BuyButton, "BOTTOMRIGHT", 0, -6)

	card.Message = Widgets.CreateLabel(card, "", "GameFontDisableSmall")
	card.Message:SetPoint("TOPLEFT", card.CancelButton, "BOTTOMLEFT", 0, -12)
	card.Message:SetWidth(CARD_WIDTH - 24)
	card.Message:SetSpacing(2)

	card.Vendor = Widgets.CreateLabel(card, "", "GameFontNormal")
	card.Vendor:SetPoint("BOTTOMLEFT", 12, 12)
	card.Vendor:SetWidth(CARD_WIDTH - 24)
	card.Vendor:SetSpacing(2)

	card.Hint = Widgets.CreateLabel(card, L.AH_BUYLISTS_HINT, "GameFontDisable", "CENTER")
	card.Hint:SetPoint("CENTER")
	card.Hint:SetWidth(CARD_WIDTH - 40)
end

---------------------------------------------------------------------------
-- Selection
---------------------------------------------------------------------------

function Tab:CurrentList()
	if self.temporary then
		local temporary = SR.BuyLists:GetList(SR.BuyLists.TEMP_ID)
		if temporary then
			return temporary
		end
		self.temporary = false -- saved or discarded
	end
	local settings = SR.DB.settings.buyLists
	local list = SR.BuyLists:GetList(settings.selected)
	if not list then
		list = SR.BuyLists:GetLists()[1]
		settings.selected = list and list.id or nil
	end
	return list
end

-- Shows another list, dropping the selected item and any quote for it.
function Tab:ShowList(id)
	self.temporary = id == SR.BuyLists.TEMP_ID
	if not self.temporary then
		SR.DB.settings.buyLists.selected = id
	end
	self.itemID = nil
	SR.AuctionBuyer:Reset()
	self:Refresh()
end

function Tab:EntryFor(itemID)
	for _, entry in ipairs(self.entries or {}) do
		if entry.itemID == itemID then
			return entry
		end
	end
end

function Tab:SelectItem(itemID)
	self.itemID = itemID
	local entry = self:EntryFor(itemID)
	self.Card.Quantity:SetText(tostring(entry and math.max(entry.remaining, 1) or 1))
	SR.AuctionBuyer:Select(itemID)
	self:Refresh()
end

-- The next item still to buy, after the selected one (in list order),
-- leaving out those a vendor sells.
function Tab:SelectNext()
	local entries = self.entries or {}
	local start = 0
	for index, entry in ipairs(entries) do
		if entry.itemID == self.itemID then
			start = index
		end
	end
	for offset = 1, #entries do
		local entry = entries[(start + offset - 1) % #entries + 1]
		if entry.remaining > 0 and not entry.vendorSold and entry.itemID ~= self.itemID then
			self:SelectItem(entry.itemID)
			return
		end
	end
end

---------------------------------------------------------------------------
-- Searching a recipe's materials
---------------------------------------------------------------------------

-- From the professions window: the recipe's reagents become the temporary
-- list, shown here, and the first one worth buying here is searched.
function Tab:SearchRecipe(recipe)
	local list, vendorSold, bound = SR.BuyLists:SetTemporaryFromRecipe(recipe)
	local boundNames = {}
	for _, itemID in ipairs(bound) do
		boundNames[#boundNames + 1] = Util.GetItemDisplay(itemID).name
	end
	if not list then
		SR:Print(L["Nothing to buy for %s: its reagents are soulbound (%s)."]:format(
			recipe.name or L["Recipe"], table.concat(boundNames, ", ")))
		return
	end
	if #bound > 0 then
		SR:Print(L["Left out, soulbound: get them yourself (%s)."]:format(table.concat(boundNames, ", ")))
	end
	LibStub("LibAHTab-1-0"):SetSelected(TAB_ID)
	self:ShowList(list.id)
	self:SelectNext()
	SR.UI:ShowVendorNotice(vendorSold)
end

---------------------------------------------------------------------------
-- Managing lists
---------------------------------------------------------------------------

function Tab:NewList()
	Widgets.Prompt(L["Name of the new buy list:"], SR.BuyLists:UniqueName(L["Buy list"]), function(name)
		self:ShowList(SR.BuyLists:Create(name).id)
	end)
end

function Tab:RenameList()
	local list = self:CurrentList()
	if not list or list.id == SR.BuyLists.TEMP_ID then
		return
	end
	Widgets.Prompt(L["New name for %s:"]:format(list.name), list.name, function(name)
		SR.BuyLists:Rename(list.id, name)
	end)
end

-- A saved list is duplicated; the temporary one is saved under a name.
function Tab:CopyList()
	local list = self:CurrentList()
	if not list then
		return
	end
	if list.id ~= SR.BuyLists.TEMP_ID then
		self:ShowList(SR.BuyLists:Duplicate(list.id).id)
		return
	end
	Widgets.Prompt(L["Name of the new buy list:"], SR.BuyLists:UniqueName(list.name), function(name)
		local saved = SR.BuyLists:SaveTemporary(name)
		if saved then
			self:ShowList(saved.id)
		end
	end)
end

function Tab:DeleteList()
	local list = self:CurrentList()
	if not list then
		return
	end
	if list.id == SR.BuyLists.TEMP_ID then
		SR.BuyLists:Delete(list.id) -- nothing saved to lose: no question
		return
	end
	Widgets.Confirm(L["Delete the buy list %s?"]:format(list.name), function()
		SR.BuyLists:Delete(list.id)
	end)
end

-- After the amount wanted changed: the card asks for what's left now.
function Tab:SyncQuantity(itemID)
	local entry = itemID == self.itemID and self:EntryFor(itemID)
	if entry then
		self.Card.Quantity:SetText(tostring(math.max(entry.remaining, 1)))
	end
end

function Tab:AddFromInput()
	local list = self:CurrentList()
	if not list then
		return
	end
	local text = self.ItemInput:GetText()
	local itemID = self.Suggestions:GetPicked() or Util.ParseItemID(text) or SR.ItemSearch:FindByName(text)
	if not itemID then
		SR:Print(L.LOOKUP_NOT_FOUND)
		return
	end
	local amount = tonumber(self.AmountInput:GetText()) or 1
	SR.BuyLists:AddItem(list.id, itemID, math.max(1, amount))
	self:SyncQuantity(itemID)
	self.ItemInput:SetText("")
	self.ItemInput:ClearFocus()
	self.Suggestions:Hide()
end

function Tab:ShowItemMenu(row, rowFrame)
	local list = self:CurrentList()
	if not list then
		return
	end
	SR.Game.ShowMenu(rowFrame, row.name, {
		{ label = L["Change amount"], action = "amount" },
		{ label = L["Where to farm it"], action = "farm" },
		{ label = L["Remove"], action = "remove" },
	}, function(option)
		if option.action == "amount" then
			Widgets.Prompt(L["How many %s? (0 removes it)"]:format(row.name), row.quantity, function(text)
				SR.BuyLists:SetQuantity(list.id, row.itemID, tonumber(text) or row.quantity)
				self:SyncQuantity(row.itemID)
			end, true)
		elseif option.action == "farm" then
			SR.SourcePopup:ShowItem(row.itemID)
		else
			SR.BuyLists:RemoveItem(list.id, row.itemID)
		end
	end)
end

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------

function Tab:GetQuantity()
	return math.max(0, math.floor(tonumber(self.Card.Quantity:GetText()) or 0))
end

function Tab:OnBuyClicked()
	local buyer = SR.AuctionBuyer
	if buyer.state == "confirm" then
		buyer:Confirm(self:GetQuantity())
	elseif buyer.state == "ready" then
		buyer:Buy(self:GetQuantity())
	end
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------

function Tab:Refresh()
	if not self.panel or not self.panel:IsVisible() then
		return
	end
	local list = self:CurrentList()
	local rows, totals = SR.BuyLists:BuildItemRows(list)
	self.entries = rows
	self.Summary:SetText(list and SR.BuyLists:DescribeTotals(totals) or "")
	self.Items:SetSelected(function(row) return row.itemID == self.itemID end)
	self.Items.config.emptyTitle = list and L["This list is empty"] or L["No buy lists"]
	self.Items.config.emptyBody = list and L.AH_BUYLIST_ITEMS_EMPTY_BODY or L.AH_BUYLISTS_EMPTY_BODY
	self.Items:SetRows(rows)
	self.ListDropdown:Refresh()

	local temporary = list ~= nil and list.id == SR.BuyLists.TEMP_ID
	self.RenameButton:SetEnabled(list ~= nil and not temporary)
	self.CopyButton:SetText(temporary and L["Save as list"] or L["Copy"])
	self.CopyButton:SetEnabled(list ~= nil)
	self.DeleteButton:SetEnabled(list ~= nil)
	self.ItemInput:SetEnabled(list ~= nil)
	self.AmountInput:SetEnabled(list ~= nil)
	self.AddButton:SetEnabled(list ~= nil)
	if self.itemID and not self:EntryFor(self.itemID) then
		self.itemID = nil
		SR.AuctionBuyer:Reset()
	end
	self:UpdateCard()
end

local STATE_LABELS = {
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
	local buyer = SR.AuctionBuyer
	local entry = self.itemID and self:EntryFor(self.itemID)
	local selected = entry ~= nil
	for _, region in ipairs({ card.Icon, card.Name, card.Need, card.Market, card.Quantity, card.Cost,
		card.BuyButton, card.CancelButton, card.NextButton, card.Message }) do
		region:SetShown(selected)
	end
	card.Vendor:SetShown(selected and entry.vendorSold)
	card.Hint:SetShown(not selected)
	if not selected then
		return
	end

	if entry.vendorSold then
		card.Vendor:SetText(Util.ColorText(L["Vendors sell this for %s each: buy it from one instead."]:format(
			Util.FormatMoney(SR.Prices:GetVendorBuyPrice(entry.itemID))), VENDOR_COLOR))
	end
	card.Icon:SetTexture(entry.icon)
	card.Name:SetText(Util.ColorByQuality(entry.name, entry.quality))
	if entry.remaining > 0 then
		card.Need:SetText(L["%d more to buy (you have %d of %d)"]:format(entry.remaining, entry.have, entry.quantity))
	else
		card.Need:SetText(Util.ColorText(L["Done: you have %d of %d"]:format(entry.have, entry.quantity), "ff55ff55"))
	end

	local quantity = self:GetQuantity()
	local state = buyer.state
	local hasResults = buyer.itemID == entry.itemID and (state == "ready" or state == "quoting" or state == "confirm" or state == "buying")
	if not hasResults then
		card.Market:SetText(STATE_LABELS[state] or STATE_LABELS.searching)
		card.Cost:SetText("")
	elseif #buyer.listings == 0 then
		card.Market:SetText(Util.ColorText(L["None for sale right now."], "ffff4040"))
		card.Cost:SetText("")
	else
		card.Market:SetText(L["%s for sale, from %s each"]:format(Util.FormatNumber(buyer:GetAvailable()),
			Util.FormatMoney(buyer.listings[1].unitPrice)))
		if buyer.commodity then
			local total, count = buyer:Estimate(quantity)
			local text = L["%d cost about %s"]:format(count, Util.FormatMoney(total))
			if count < quantity then
				text = text .. " " .. Util.ColorText(L["(only %d for sale)"]:format(count), "ffff8040")
			end
			card.Cost:SetText(quantity > 0 and text or "")
		else
			local listing = buyer.listings[1]
			card.Cost:SetText(L["Cheapest auction: %d for %s"]:format(listing.quantity, Util.FormatMoney(listing.buyout)))
		end
	end

	local button = card.BuyButton
	if state == "confirm" and buyer.quote then
		button:SetText(L["Confirm: %d for %s"]:format(buyer.quote.quantity, Util.FormatMoney(buyer.quote.total or 0)))
		button:SetEnabled(true)
	elseif state == "ready" and hasResults and #buyer.listings > 0 then
		if buyer.commodity then
			local _, count = buyer:Estimate(quantity)
			button:SetText(L["Buy %d"]:format(count))
			button:SetEnabled(count > 0)
		else
			button:SetText(L["Buy %d"]:format(buyer.listings[1].quantity))
			button:SetEnabled(true)
		end
	else
		button:SetText(STATE_LABELS[state] or L["Buy"])
		button:SetEnabled(false)
	end
	card.CancelButton:SetEnabled(state == "confirm" or state == "quoting")
	card.Message:SetText(buyer.message or "")
end
