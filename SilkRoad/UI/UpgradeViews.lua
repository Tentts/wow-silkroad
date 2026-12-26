--[[ SilkRoad - UI/UpgradeViews.lua
	What the Upgrades page (Modules/Upgrades.lua) and the auction house's
	Upgrades tab (UI/AuctionHouseUpgrades.lua) share:

	  CreateCategoryMenu(parent, onSelect)  the auction house's category list, for
	                                     gear: type first, then slot.
	                                     onSelect(category or nil for all gear,
	                                     folded: went back to it from inside)
	  CreateLevelRange(parent, onChange) "Level [45] - [60]"
	  CreateProfileDropdown(parent, width)
	  ShowRowTooltip(owner, row)         the item, and what it changes
	  FormatGain(rating)
	  DescribeEmpty(text)                why a list is empty: text, or no scores yet
	  NewUpdater(build)                  rebuilds a list, again until all is rated
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local Views = {}
SR.UpgradeViews = Views

Views.MENU_WIDTH = 168 -- Blizzard's category column
local ROW_HEIGHT = 21
local MENU_SCROLLBAR = 22

---------------------------------------------------------------------------
-- The category menu
---------------------------------------------------------------------------

local function BuildMenuRow(rowFrame)
	rowFrame.Line = rowFrame:CreateTexture(nil, "BACKGROUND")
	rowFrame.Line:SetAtlas("auctionhouse-nav-button-tertiary-filterline", true)
	rowFrame.Line:SetPoint("LEFT", 18, 3)
	rowFrame.Normal = rowFrame:CreateTexture(nil, "BACKGROUND")
	rowFrame.Selected = rowFrame:CreateTexture(nil, "BORDER")
	rowFrame.Highlight = rowFrame:CreateTexture(nil, "HIGHLIGHT")
	for _, texture in ipairs({ rowFrame.Line, rowFrame.Normal, rowFrame.Selected, rowFrame.Highlight }) do
		SR.Skin:Add("Art", texture)
	end
	rowFrame.Text = Widgets.CreateLabel(rowFrame, "", "GameFontNormalSmall")
	rowFrame.Text:SetWordWrap(false)
	rowFrame:SetScript("OnClick", function(self)
		self.entry.menu:OnRowClicked(self.entry.category)
	end)
	rowFrame.isBuilt = true
end

-- The art and sizes of Blizzard's category buttons, by depth
-- (Blizzard_AuctionHouseCategoriesList.lua).
local ROW_STYLES = {
	{ normal = "auctionhouse-nav-button", normalWidth = 136, normalX = -2, bar = "auctionhouse-nav-button", barWidth = 132, barHeight = 21, barX = 0, textX = 8, font = "GameFontNormalSmall" },
	{ normal = "auctionhouse-nav-button-secondary", normalWidth = 133, normalX = 1, bar = "auctionhouse-nav-button-secondary", barWidth = 122, barHeight = 21, barX = 10, textX = 18, font = "GameFontHighlightSmall" },
	{ bar = "auctionhouse-ui-row", barWidth = 116, barHeight = 18, barX = 16, textX = 26, font = "GameFontHighlightSmall" },
}
local ROW_WIDTH = 132

local function DressMenuRow(rowFrame, depth)
	local style = ROW_STYLES[depth]
	rowFrame.Line:SetShown(style.normal == nil)
	rowFrame.Normal:SetShown(style.normal ~= nil)
	if style.normal then
		rowFrame.Normal:SetAtlas(style.normal)
		rowFrame.Normal:SetSize(style.normalWidth, 32)
		rowFrame.Normal:ClearAllPoints()
		rowFrame.Normal:SetPoint("TOPLEFT", style.normalX, 0)
	end
	for texture, state in pairs({ [rowFrame.Selected] = "-select", [rowFrame.Highlight] = "-highlight" }) do
		texture:SetAtlas(style.bar .. state)
		texture:SetSize(style.barWidth, style.barHeight)
		texture:ClearAllPoints()
		texture:SetPoint("LEFT", style.barX, 0)
	end
	rowFrame.Text:ClearAllPoints()
	rowFrame.Text:SetPoint("LEFT", style.textX, 0)
	rowFrame.Text:SetWidth(ROW_WIDTH - style.textX - 6)
	rowFrame.Text:SetFontObject(style.font)
end

local CategoryMenuMixin = {}

function CategoryMenuMixin:Init(onSelect)
	self.onSelect = onSelect
	local scrollBox = CreateFrame("Frame", nil, self, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 6, -6)
	scrollBox:SetPoint("BOTTOMRIGHT", -MENU_SCROLLBAR, 6)
	self.ScrollBox = scrollBox

	local scrollBar = CreateFrame("EventFrame", nil, self, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)
	SR.Skin:Add("ScrollBar", scrollBar)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", function(rowFrame, entry)
		if not rowFrame.isBuilt then
			BuildMenuRow(rowFrame)
		end
		rowFrame.entry = entry
		DressMenuRow(rowFrame, entry.depth)
		rowFrame.Text:SetText(entry.label)
		rowFrame.Selected:SetShown(entry.selected)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
end

-- Whether a category is the one selected or holds it.
function CategoryMenuMixin:IsOpen(category)
	local current = self.selected
	while current do
		if current.key == category.key then
			return true
		end
		current = current.parent
	end
	return false
end

-- "All gear", the categories, and what's inside the open ones.
function CategoryMenuMixin:Refresh()
	local entries = { { menu = self, depth = 1, label = L["All gear"], selected = self.selected == nil } }
	local function Add(categories, depth)
		for _, category in ipairs(categories) do
			local open = self:IsOpen(category)
			entries[#entries + 1] = { menu = self, depth = depth, category = category, label = category.label, selected = open }
			if open and category.children then
				Add(category.children, depth + 1)
			end
		end
	end
	Add(SR.Upgrades:GetCategories(), 1)
	self.entries = entries
	self.ScrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
end

-- A click on the category selected goes back to the one it's in, as in the
-- auction house.
function CategoryMenuMixin:OnRowClicked(category)
	Widgets.PlaySoundKit("IG_MAINMENU_OPTION_CHECKBOX_ON")
	if category and self.selected and category.key == self.selected.key then
		self.selected = category.parent
		self:Refresh()
		self.onSelect(self.selected, true)
		return
	end
	self:Select(category)
end

function CategoryMenuMixin:Select(category)
	-- The first pick counts even when it's "All gear", where the menu starts.
	local changed = category ~= self.selected or not self.hasPicked
	self.hasPicked = true
	self.selected = category
	self:Refresh()
	if changed then
		self.onSelect(category)
	end
end

function Views.CreateCategoryMenu(parent, onSelect)
	local menu = Widgets.CreateInset(parent, "auctionhouse-background-categories", "sidebar")
	menu:SetWidth(Views.MENU_WIDTH)
	Mixin(menu, CategoryMenuMixin)
	menu:Init(onSelect)
	return menu
end

---------------------------------------------------------------------------
-- Filters
---------------------------------------------------------------------------

local LEVELS_BELOW = 15 -- the range starts this far under the character's level

-- Required levels: two boxes that start at the character's level and a bit
-- below. onChange() runs on Enter or when a box loses the focus.
function Views.CreateLevelRange(parent, onChange)
	local range = CreateFrame("Frame", nil, parent)
	range:SetHeight(22)
	local label = Widgets.CreateLabel(range, L["Level"], "GameFontNormalSmall")
	label:SetPoint("LEFT")

	local function CreateBox()
		local box = Widgets.CreateInput(range, 30, function() end)
		box:SetNumeric(true)
		box:SetMaxLetters(2)
		box:HookScript("OnEditFocusLost", function()
			local minLevel, maxLevel = range:GetLevels()
			if minLevel ~= range.lastMin or maxLevel ~= range.lastMax then
				range.lastMin, range.lastMax, range.touched = minLevel, maxLevel, true
				onChange()
			end
		end)
		Widgets.AttachTooltip(box, L["Required level"], L.UPGRADES_LEVEL_TOOLTIP)
		return box
	end
	range.Min = CreateBox()
	range.Min:SetPoint("LEFT", label, "RIGHT", 10, 0)
	local dash = Widgets.CreateLabel(range, "-", "GameFontNormalSmall")
	dash:SetPoint("LEFT", range.Min, "RIGHT", 4, 0)
	range.Max = CreateBox()
	range.Max:SetPoint("LEFT", dash, "RIGHT", 9, 0)
	range:SetWidth(label:GetStringWidth() + 100)

	-- nil for an empty box: no limit.
	function range:GetLevels()
		return tonumber(self.Min:GetText()), tonumber(self.Max:GetText())
	end

	-- Follows the character's level until the player sets another range.
	function range:Refresh()
		if self.touched then
			return
		end
		local level = SR.Game.GetPlayerLevel()
		self.Min:SetText(tostring(math.max(1, level - LEVELS_BELOW)))
		self.Max:SetText(tostring(level))
		self.lastMin, self.lastMax = self:GetLevels()
	end
	range:Refresh()
	return range
end

-- What gear is rated for: the scales of the addon in use.
function Views.CreateProfileDropdown(parent, width)
	local dropdown = Widgets.CreateDropdown(parent, width, function()
		local options = {}
		for _, profile in ipairs(SR.Upgrades:GetProfiles()) do
			options[#options + 1] = { value = profile.key, label = ("%s: %s"):format(profile.source.label, profile.label) }
		end
		return options
	end, function()
		local profile = SR.Upgrades:GetProfile()
		return profile and profile.key
	end, function(key)
		SR.Upgrades:SetProfile(key)
	end)
	Widgets.AttachTooltip(dropdown, L["Rate gear for"], L.UPGRADES_PROFILE_TOOLTIP)
	return dropdown
end

function Views.CreateOnlyUpgradesCheckbox(parent, onChange)
	return Widgets.CreateCheckbox(parent, L["Upgrades only"], L.UPGRADES_ONLY_TOOLTIP, function()
		return SR:GetSetting("upgrades.onlyUpgrades")
	end, function(checked)
		SR:SetSetting("upgrades.onlyUpgrades", checked)
		onChange()
	end)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local GREEN, RED, GREY = "ff40ff40", "ffff5050", "ff808080"

local function Signed(value)
	local text = ("%+.1f"):format(value):gsub("%.0$", "")
	return text
end

function Views.FormatGain(rating)
	if rating.worn then
		return Util.ColorText(L["worn"], GREY)
	end
	local text = Signed(rating.gain)
	if rating.percent then
		text = ("%s (%+d%%)"):format(text, Util.Round(rating.percent * 100))
	end
	return Util.ColorText(text, rating.gain > 0 and GREEN or RED)
end

function Views.FormatLevel(level)
	level = level or 0
	if level > SR.Game.GetPlayerLevel() then
		return Util.ColorText(tostring(level), RED)
	end
	return level > 1 and tostring(level) or Util.ColorText("-", GREY)
end

local MAX_CHANGES = 10

-- "Compared with X" and the stats that change.
function Views.AddComparison(row, addLine)
	local rating = row.rating
	if rating.worn then
		return
	end
	local names = {}
	for _, rival in ipairs(rating.rivals) do
		names[#names + 1] = Util.ColorByQuality(rival.name, rival.quality)
	end
	addLine(#names > 0 and L["Instead of %s:"]:format(table.concat(names, " + ")) or L["For an empty slot:"])
	if rating.moved then
		addLine(L["%s moves to the off hand"]:format(rating.moved))
	elseif rating.partner then
		addLine(L["Together with %s from your bags"]:format(rating.partner))
	end
	for index, change in ipairs(SR.Upgrades:Compare(row.gear, rating)) do
		if index > MAX_CHANGES then
			break
		end
		addLine(Util.ColorText(("%s %s"):format(Signed(change.value), change.name), change.value > 0 and GREEN or RED))
	end
end

function Views.ShowRowTooltip(owner, row)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	SR.Game.SetGearTooltip(GameTooltip, row.gear)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Score: %s, rated by %s"]:format(Views.FormatGain(row.rating), row.profile.source.label), 1, 0.82, 0)
	Views.AddComparison(row, function(text)
		GameTooltip:AddLine(text, 1, 1, 1)
	end)
	GameTooltip:Show()
end

function Views.DescribeEmpty(text)
	local source, profiles = SR.Scores:GetActive()
	if source and #profiles == 0 then
		return L.SCORE_SOURCE_NOT_READY:format(source.label)
	end
	return text
end

local RETRY_DELAY = 0.3
local MAX_RETRIES = 30 -- without any progress

-- updater:Request() runs build() a moment later (once for many requests), and
-- again while it returns items that can't be rated yet and that number drops.
function Views.NewUpdater(build)
	local updater = {}
	local lastUnrated, retries
	local run
	run = Util.Debounce(RETRY_DELAY, function()
		local unrated = build() or 0
		if unrated == 0 then
			return
		end
		retries = unrated == lastUnrated and retries + 1 or 0
		lastUnrated = unrated
		if retries < MAX_RETRIES then
			run()
		end
	end)
	function updater:Request()
		lastUnrated, retries = nil, 0
		run()
	end
	return updater
end
