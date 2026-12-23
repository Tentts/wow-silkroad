--[[ SilkRoad - Modules/Upgrades.lua
	Better gear for every slot, wherever it comes from: dungeons, raids, world
	drops, quests, vendors, crafting and the auction house. The menu on the left
	works like the auction house's categories; the row above the list narrows it
	by name, level and source. Rating and searching are in Core/Upgrades.lua.
	Without an addon that scores gear (Core/Scores.lua) it's greyed out.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets
local Views = SR.UpgradeViews

local Page = SR.UI:RegisterPage({
	id = "upgrades",
	order = 27,
	title = L["Upgrades"],
	description = L.UPGRADES_DESC,
	icon = "Interface\\Icons\\INV_Chest_Plate16",
	IsAvailable = function() return SR.Scores:IsAvailable() end,
	unavailableText = L.SCORE_SOURCE_NONE,
	-- Items arrive by the hundred while a search loads: the page follows its
	-- own search instead of every item event.
	autoRefresh = false,
})

local SOURCE_COLORS = { raid = "ffff8000", dungeon = "ff70b0ff" }

local function SourceLabel(key)
	for _, source in ipairs(SR.Upgrades.SOURCES) do
		if source.key == key then
			return source.label
		end
	end
end

-- "Dungeon: Deadmines, Crafted"
local function DescribeSources(entry)
	local parts = {}
	for _, source in ipairs(SR.Upgrades.SOURCES) do
		if entry.kinds[source.key] then
			local text = source.label
			if entry.kinds.place and SOURCE_COLORS[source.key] then
				text = ("%s: %s"):format(text, entry.kinds.place)
			end
			parts[#parts + 1] = SOURCE_COLORS[source.key] and Util.ColorText(text, SOURCE_COLORS[source.key]) or text
		end
	end
	if #parts == 0 then
		parts[1] = SourceLabel(entry.auctionPrice and "auction" or "unknown")
	end
	return table.concat(parts, ", ")
end

function Page:OnCreate(frame)
	self.frame = frame
	self.updater = Views.NewUpdater(function()
		return self:UpdateRows()
	end)

	self.Menu = Views.CreateCategoryMenu(frame, function()
		self:StartSearch()
	end)
	self.Menu:SetPoint("TOPLEFT")
	self.Menu:SetPoint("BOTTOMLEFT")

	self.SearchBox = Widgets.CreateSearchBox(frame, 150, function()
		self.updater:Request()
	end)
	self.SearchBox:SetPoint("TOPLEFT", self.Menu, "TOPRIGHT", 14, -2)

	self.Levels = Views.CreateLevelRange(frame, function()
		self:StartSearch()
	end)
	self.Levels:SetPoint("LEFT", self.SearchBox, "RIGHT", 14, 0)

	self.Sources = Widgets.CreateMultiDropdown(frame, 150, function()
		local options = {}
		for _, source in ipairs(SR.Upgrades.SOURCES) do
			options[#options + 1] = { value = source.key, label = source.label }
		end
		return options
	end, function(key)
		return SR:GetSetting("upgrades.sources." .. key)
	end, function(key, checked)
		SR:SetSetting("upgrades.sources." .. key, checked)
		self:StartSearch()
	end, function(count, total)
		return count == total and L["All sources"] or L["Sources: %d of %d"]:format(count, total)
	end)
	self.Sources:SetPoint("LEFT", self.Levels, "RIGHT", 6, 0)
	Widgets.AttachTooltip(self.Sources, L["Sources"], L.UPGRADES_SOURCES_TOOLTIP)

	self.Profile = Views.CreateProfileDropdown(frame, 200)
	self.Profile:SetPoint("LEFT", self.Sources, "RIGHT", 8, 0)

	self.OnlyUpgrades = Views.CreateOnlyUpgradesCheckbox(frame, function()
		self.updater:Request()
	end)
	self.OnlyUpgrades:SetPoint("TOPLEFT", self.SearchBox, "BOTTOMLEFT", -8, -6)

	self.Status = Widgets.CreateLabel(frame, "", "GameFontDisableSmall", "RIGHT")
	self.Status:SetPoint("TOPRIGHT", 0, -36)

	local box = Widgets.CreateInset(frame)
	box:SetPoint("TOPLEFT", self.Menu, "TOPRIGHT", 4, -56)
	box:SetPoint("BOTTOMRIGHT")
	self.Table = Widgets.CreateDataTable(box, {
		columns = {
			{ key = "name", title = L["Item"], kind = "item" },
			{ key = "slotName", title = L["Slot"], width = 90 },
			{ key = "level", title = L["Level"], width = 54, align = "RIGHT", sortDescFirst = true, format = Views.FormatLevel },
			{
				key = "gain", title = L["Upgrade"], width = 112, align = "RIGHT", sortDescFirst = true,
				format = function(_, row) return Views.FormatGain(row.rating) end,
			},
			{
				key = "source", title = L["Source"], width = 210,
				onClick = function(row) SR.SourcePopup:ShowItem(row.itemID) end,
				tooltip = function(row, tooltip)
					tooltip:SetText(row.source, 1, 1, 1, 1, true)
					tooltip:AddLine(L["Click to see where to get it."], 1, 0.82, 0, true)
				end,
			},
			{ key = "auctionPrice", title = L["Auction price"], width = 104, kind = "money", align = "RIGHT" },
		},
		sortKey = "gain", sortDesc = true,
		emptyIcon = "Interface\\Icons\\INV_Chest_Plate16",
		onRowEnter = Views.ShowRowTooltip,
		onRowClick = function(row, mouseButton, rowFrame)
			if mouseButton == "RightButton" then
				self:ShowRowMenu(row, rowFrame)
			else
				SR.SourcePopup:ShowItem(row.itemID)
			end
		end,
	})
	self.Table:SetPoint("TOPLEFT", 8, -8)
	self.Table:SetPoint("BOTTOMRIGHT", -8, 8)

	SR:RegisterCallback("UPGRADES_CHANGED", function()
		if frame:IsVisible() then
			self.Profile:Refresh()
			self.updater:Request()
		end
	end)
	SR:RegisterCallback("PRICES_UPDATED", function()
		if frame:IsVisible() then
			self:StartSearch() -- another set of items can be bought now
		end
	end)
	frame:HookScript("OnHide", function()
		-- Nothing left loading behind a closed window; it starts again on show.
		if self.search and not self.search.done then
			self.search:Cancel()
			self.search = nil
		end
	end)
	self.Menu:Refresh()
end

function Page:ShowRowMenu(row, rowFrame)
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

function Page:StartSearch()
	if self.search then
		self.search:Cancel()
	end
	local minLevel, maxLevel = self.Levels:GetLevels()
	self.searchLevel = SR.Game.GetPlayerLevel()
	self.search = SR.Upgrades:Search({
		category = self.Menu.selected, minLevel = minLevel, maxLevel = maxLevel,
		sources = SR.DB.settings.upgrades.sources,
	}, function()
		self.updater:Request()
	end)
	self:UpdateRows()
end

-- Builds the table from what has loaded so far. Returns how many items can't
-- be rated yet.
function Page:UpdateRows()
	local search = self.search
	if not search or not self.frame:IsVisible() then
		return 0
	end
	local rows, unrated = SR.Upgrades:BuildRows(search.entries, {
		onlyUpgrades = SR:GetSetting("upgrades.onlyUpgrades"), text = self.SearchBox:GetText(),
	})
	for _, row in ipairs(rows) do
		row.auctionPrice = row.entry.auctionPrice
		row.source = DescribeSources(row.entry)
	end
	local loading = not search.done
	local config = self.Table.config
	config.emptyTitle = loading and L["Looking for gear..."] or L["No upgrades found"]
	config.emptyBody = loading and L.UPGRADES_LOADING_BODY or Views.DescribeEmpty(L.UPGRADES_EMPTY_BODY)
	self.Table:SetRows(rows)

	if loading then
		self.Status:SetText(search.left > 0 and L["Loading items... %d left"]:format(search.left) or L["Looking for gear..."])
	elseif not SR.Sources:HasQuestie() and not SR.Sources:HasJournal() then
		self.Status:SetText(L.UPGRADES_NO_SOURCES)
	else
		self.Status:SetText(L["%d of %d items"]:format(#rows, #search.entries))
	end
	return unrated
end

function Page:Refresh()
	SR.Scores:Invalidate() -- another addon's scale may have changed meanwhile
	self.Menu:Refresh()
	self.Levels:Refresh()
	self.Sources:Refresh()
	self.Profile:Refresh()
	self.OnlyUpgrades:Refresh()
	if not self.search or self.searchLevel ~= SR.Game.GetPlayerLevel() then
		self:StartSearch()
	else
		self:UpdateRows()
		self.updater:Request()
	end
end

SR:RegisterSlashCommand("upgrades", L["find better gear for every slot"], function()
	if SR.Scores:IsAvailable() then
		SR.UI:OpenPage("upgrades")
	else
		SR:Print(L.SCORE_SOURCE_NONE)
	end
end)
