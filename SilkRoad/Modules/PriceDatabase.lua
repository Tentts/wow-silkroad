--[[ SilkRoad - Modules/PriceDatabase.lua
	Item price lookup (vendor, merchant and every auction source side by
	side, and how many SilkRoad's scans saw on sale), a one-line summary of SilkRoad's scan data, and the last items
	looked up. The scan data itself is never listed in full: it can hold
	tens of thousands of items.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local LINE_HEIGHT = 18
local LABEL_WIDTH = 230

local Page = SR.UI:RegisterPage({
	id = "prices",
	order = 40,
	title = L["Price Database"],
	description = L.PRICES_DESC,
	icon = "Interface\\Icons\\INV_Misc_Book_09",
})

local function CreatePriceLine(parent, anchor, offsetY)
	local line = {}
	line.Label = Widgets.CreateLabel(parent, "", "GameFontNormal")
	line.Label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, offsetY)
	line.Label:SetWidth(LABEL_WIDTH)
	line.Value = Widgets.CreateLabel(parent, "", "GameFontHighlight")
	line.Value:SetPoint("LEFT", line.Label, "RIGHT", 8, 0)
	return line
end

function Page:OnCreate(frame)
	-- Lookup row
	local inputLabel = Widgets.CreateLabel(frame, L["Item"], "GameFontNormal")
	inputLabel:SetPoint("TOPLEFT", 0, -6)

	self.Input = Widgets.CreateInput(frame, 300, function(text)
		self:Lookup(text)
	end)
	self.Input:SetPoint("LEFT", inputLabel, "RIGHT", 14, 0)

	-- Typing part of a name lists matching items; picking one looks it up.
	self.Suggestions = Widgets.AttachItemSuggestions(self.Input, function(itemID)
		self:Lookup(itemID)
	end)
	Widgets.AttachTooltip(self.Input, L["Item"], L.ITEM_SUGGEST_HINT)

	local lookupButton = Widgets.CreateButton(frame, L["Look up"], 100, function()
		self.Input:ClearFocus()
		self:Lookup(self.Suggestions:GetPicked() or self.Input:GetText())
	end)
	lookupButton:SetPoint("LEFT", self.Input, "RIGHT", 8, 0)

	-- Shift-clicking an item while the box has focus drops its link in.
	if ChatFrameUtil and ChatFrameUtil.InsertLink then
		hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
			if link and self.Input:HasFocus() then
				self.Input:SetText(link)
				self:Lookup(link)
			end
		end)
	end

	-- Result panel
	local providers = SR.Prices:GetProviders()
	local panel = Widgets.CreateInset(frame)
	panel:SetPoint("TOPLEFT", 0, -34)
	panel:SetPoint("TOPRIGHT", 0, -34)
	panel:SetHeight(12 + 40 + 12 + (4 + #providers) * LINE_HEIGHT + 10)
	self.Panel = panel

	panel.Icon = panel:CreateTexture(nil, "ARTWORK")
	panel.Icon:SetSize(40, 40)
	panel.Icon:SetPoint("TOPLEFT", 12, -12)

	panel.Name = Widgets.CreateLabel(panel, "", "GameFontNormalLarge")
	panel.Name:SetPoint("TOPLEFT", panel.Icon, "TOPRIGHT", 10, -3)

	panel.ItemID = Widgets.CreateLabel(panel, "", "GameFontDisableSmall")
	panel.ItemID:SetPoint("TOPLEFT", panel.Name, "BOTTOMLEFT", 0, -4)

	panel.Farm = Widgets.CreateButton(panel, L["Where to farm"], 130, function()
		if self.itemID then
			SR.SourcePopup:ShowItem(self.itemID)
		end
	end)
	panel.Farm:SetPoint("TOPRIGHT", -12, -12)

	panel.Hint = Widgets.CreateLabel(panel, L.LOOKUP_HINT, "GameFontDisable", "CENTER")
	panel.Hint:SetPoint("CENTER")
	panel.Hint:SetWidth(460)

	self.lines = {}
	local anchor = panel.Icon
	local offsetY = -12
	local function addLine(key)
		local line = CreatePriceLine(panel, anchor, offsetY)
		self.lines[key] = line
		anchor, offsetY = line.Label, -(LINE_HEIGHT - 12)
		return line
	end
	addLine("vendorSell").Label:SetText(L["Vendors pay you"])
	addLine("vendorBuy").Label:SetText(L["Merchants charge (recorded)"])
	for _, provider in ipairs(providers) do
		addLine("provider:" .. provider.id).Label:SetText(L["Auction: %s"]:format(provider.label))
	end
	addLine("net")
	addLine("onSale").Label:SetText(L["On sale (SilkRoad scans)"])

	-- Scan data summary. The full index can hold tens of thousands of items,
	-- so it is never listed here; look items up instead.
	self.Summary = Widgets.CreateLabel(frame, "", "GameFontDisableSmall")
	self.Summary:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 2, -8)

	-- Recent lookups
	local header = Widgets.CreateHeader(frame, L["Recent lookups"])
	header:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -28)
	header:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", 0, -28)

	self.Table = Widgets.CreateDataTable(frame, {
		columns = {
			{ key = "name", title = L["Item"], kind = "item" },
			{ key = "price", title = L["Lowest buyout"], width = 120, kind = "money", align = "RIGHT", sortDescFirst = true },
			{ key = "quantity", title = L["Available"], width = 90, align = "RIGHT", sortDescFirst = true },
			{
				key = "seen", title = L["Seen"], width = 110, align = "RIGHT", sortDescFirst = true,
				format = function(value) return Util.TimeAgo(value) end,
			},
		},
		-- No sort key: rows stay in lookup order, most recent first.
		emptyIcon = "Interface\\Icons\\INV_Misc_Book_09",
		emptyTitle = L.RECENT_EMPTY_TITLE,
		emptyBody = L.RECENT_EMPTY_BODY,
		onRowClick = function(row)
			self.Input:SetText(row.link or tostring(row.itemID))
			self:Lookup(row.itemID)
		end,
	})
	self.Table:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -8)
	self.Table:SetPoint("BOTTOMRIGHT")
end

local MAX_RECENT_LOOKUPS = 20

local function RememberLookup(itemID)
	local recent = SR.DB.global.recentLookups
	for i = #recent, 1, -1 do
		if recent[i] == itemID then
			table.remove(recent, i)
		end
	end
	table.insert(recent, 1, itemID)
	for i = #recent, MAX_RECENT_LOOKUPS + 1, -1 do
		recent[i] = nil
	end
end

function Page:Lookup(input)
	self.itemID = Util.ParseItemID(input) or SR.ItemSearch:FindByName(type(input) == "string" and input or nil)
	self.Suggestions:Hide()
	self.lookupFailed = input ~= nil and input ~= "" and self.itemID == nil
	if self.itemID and C_Item.DoesItemExistByID(self.itemID) then
		RememberLookup(self.itemID)
		self:RefreshRecent()
	end
	self:RefreshResult()
end

function Page:RefreshResult()
	local panel = self.Panel
	local itemID = self.itemID
	local hasItem = itemID ~= nil

	panel.Icon:SetShown(hasItem)
	panel.Name:SetShown(hasItem)
	panel.ItemID:SetShown(hasItem)
	panel.Farm:SetShown(hasItem)
	for _, line in pairs(self.lines) do
		line.Label:SetShown(hasItem)
		line.Value:SetShown(hasItem)
	end
	panel.Hint:SetShown(not hasItem)
	panel.Hint:SetText(self.lookupFailed and L.LOOKUP_NOT_FOUND or L.LOOKUP_HINT)
	if not hasItem then
		return
	end

	local item = Util.GetItemDisplay(itemID)
	panel.Icon:SetTexture(item.icon or 134400)
	panel.Name:SetText(item.loading and L["Loading item data..."] or Util.ColorByQuality(item.name, item.quality))
	panel.ItemID:SetText(L["Item ID %d"]:format(itemID))

	local sellPrice = SR.Prices:GetVendorSellPrice(itemID)
	if sellPrice == 0 then
		self.lines.vendorSell.Value:SetText("|cff808080" .. L["Can't be sold to vendors"] .. "|r")
	else
		self.lines.vendorSell.Value:SetText(Util.FormatMoney(sellPrice))
	end

	self.lines.vendorBuy.Value:SetText(Util.FormatMoney(SR.Prices:GetVendorBuyPrice(itemID)))

	for _, provider in ipairs(SR.Prices:GetProviders()) do
		local line = self.lines["provider:" .. provider.id]
		if not provider:IsAvailable() then
			line.Value:SetText("|cff808080" .. (provider.GetStatus and provider:GetStatus() or L["Unavailable"]) .. "|r")
		else
			local price = provider:GetPrice(itemID)
			local text = Util.FormatMoney(price)
			local age = provider.GetAgeText and provider:GetAgeText(itemID)
			local basis = price and SR.Prices:DescribeAuctionPrice(itemID, provider.id)
			if basis then
				age = age and basis .. ", " .. age or basis
			end
			if age then
				text = text .. "  |cff808080(" .. age .. ")|r"
			end
			line.Value:SetText(text)
		end
	end

	local net, source = SR.Prices:GetNetAuctionPrice(itemID)
	self.lines.net.Label:SetText(L["You'd receive after the %d%% cut"]:format(SR:GetSetting("auctionCutPercent")))
	local netText = Util.FormatMoney(net)
	if source then
		netText = netText .. "  |cff808080(" .. SR.Prices:GetProvider(source).label .. ")|r"
	end
	self.lines.net.Value:SetText(netText)

	-- Units listed in SilkRoad's last scan that saw the item.
	local onSale, seen = SR.Prices:GetAuctionQuantity(itemID)
	local onSaleText
	if not onSale then
		onSaleText = "|cff808080" .. L["no data"] .. "|r"
	elseif onSale == 0 then
		onSaleText = "|cff808080" .. L["None in the last scan"] .. "|r"
	else
		onSaleText = Util.FormatNumber(onSale)
	end
	local supply = SR.Prices:GetSupply(itemID)
	if supply == "few" then
		onSaleText = Util.ColorText(SR.Prices:DescribeSupply(itemID), SR.Prices.SUPPLY_COLOR)
	end
	onSaleText = SR.Prices:MarkPrice(onSaleText, supply)
	if onSale and seen then
		onSaleText = onSaleText .. "  |cff808080(" .. L["seen %s"]:format(Util.TimeAgo(seen)) .. ")|r"
	end
	self.lines.onSale.Value:SetText(onSaleText)
end

-- At most MAX_RECENT_LOOKUPS rows, so this stays cheap however big the scan data gets.
function Page:RefreshRecent()
	local auction = SR.DB:GetMarket().auction
	local rows = {}
	for _, itemID in ipairs(SR.DB.global.recentLookups) do
		local row = Util.GetItemDisplay(itemID)
		local entry = auction[itemID]
		if entry then
			row.price, row.quantity, row.seen = entry.price, entry.quantity, entry.seen
		end
		rows[#rows + 1] = row
	end
	self.Table:SetRows(rows)
end

function Page:Refresh()
	self:RefreshResult()

	local stats = SR.Prices:GetStats()
	if stats.auctionItems > 0 then
		self.Summary:SetText(L["SilkRoad scan data on %s: %s items, last scan %s."]:format(
			stats.marketKey, Util.FormatNumber(stats.auctionItems), Util.TimeAgo(stats.lastScan)))
	else
		self.Summary:SetText(L.NO_SCAN_DATA)
	end
	self:RefreshRecent()
end
