--[[ SilkRoad - Modules/Settings.lua
	SilkRoad's settings page, pinned to the bottom of the sidebar, split into
	tabs by purpose:
	  General  theme, minimap button, tooltips, window
	  Prices   auction house cut, preferred price source, cheapest or average price, automatic scans
	  Upgrades which addon scores gear
	  Income   farming sessions: pausing, chat summary, valuable loot
	  Keys     every key binding, grouped by purpose
	  Data     wiping market data and the gold history, resetting settings
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local Page = SR.UI:RegisterPage({
	id = "settings",
	order = 1000,
	placement = "bottom",
	title = L["Settings"],
	description = L.SETTINGS_DESC,
	icon = "Interface\\Icons\\INV_Misc_Gear_01",
	-- The controls update themselves; refreshing on every setting change
	-- would fight with a slider while it is being dragged.
	autoRefresh = false,
})

local SECTION_WIDTH = 560
local TABS = {
	{ id = "general", label = L["General"] },
	{ id = "prices", label = L["Prices"] },
	{ id = "upgrades", label = L["Upgrades"] },
	{ id = "income", label = L["Income"] },
	{ id = "keys", label = L["Key bindings"] },
	{ id = "data", label = L["Data"] },
}

local function Section(parent, title, anchor, offsetY)
	local header = Widgets.CreateHeader(parent, title)
	if anchor then
		header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, offsetY or -24)
	else
		header:SetPoint("TOPLEFT")
	end
	header:SetWidth(SECTION_WIDTH)
	return header
end

local function Note(parent, text, anchor)
	local note = Widgets.CreateLabel(parent, text, "GameFontDisableSmall")
	note:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	note:SetWidth(SECTION_WIDTH)
	note:SetSpacing(2)
	return note
end

function Page:OnCreate(frame)
	self.controls = {}
	self.keyButtons = {}
	self.tabs = {}

	self.TabBar = Widgets.CreateTabBar(frame, TABS, function(id)
		self:SelectTab(id)
	end)
	self.TabBar:SetPoint("TOPLEFT")
	self.TabBar:SetPoint("TOPRIGHT")

	for _, tab in ipairs(TABS) do
		local content = CreateFrame("Frame", nil, frame)
		content:SetPoint("TOPLEFT", self.TabBar, "BOTTOMLEFT", 0, -14)
		content:SetPoint("BOTTOMRIGHT")
		content:Hide()
		self.tabs[tab.id] = content
	end

	self:BuildGeneral(self.tabs.general)
	self:BuildPrices(self.tabs.prices)
	self:BuildUpgrades(self.tabs.upgrades)
	self:BuildIncome(self.tabs.income)
	self:BuildKeys(self.tabs.keys)
	self:BuildData(self.tabs.data)
	self:SelectTab(SR.DB.settings.settingsTab or "general")
end

function Page:Track(control)
	self.controls[#self.controls + 1] = control
	return control
end

function Page:SelectTab(id)
	if not self.tabs[id] then
		id = "general"
	end
	SR.DB.settings.settingsTab = id
	for tabID, content in pairs(self.tabs) do
		content:SetShown(tabID == id)
	end
	self.TabBar:Select(id)
	self.currentTab = id
	self:Refresh()
end

---------------------------------------------------------------------------
-- General
---------------------------------------------------------------------------

-- "Automatic" and every theme; the ones that can't be used now say why.
local function ThemeOptions()
	local options = { { value = SR.Themes.DEFAULT, label = L["Automatic"] } }
	for _, id in ipairs(SR.Themes.ORDER) do
		local option = { value = id, label = SR.Themes.list[id].name }
		if not SR.Skin:IsAvailable(id) then
			option.label = L["%s (not available)"]:format(option.label)
			option.disabled = true
			option.tooltip = L.THEME_ELLESMERE_TOOLTIP
		end
		options[#options + 1] = option
	end
	return options
end

function Page:BuildGeneral(parent)
	local general = Section(parent, L["General"])

	local themeLabel = Widgets.CreateLabel(parent, L["Theme"], "GameFontHighlight")
	themeLabel:SetPoint("TOPLEFT", general, "BOTTOMLEFT", 2, -14)
	local theme = self:Track(Widgets.CreateDropdown(parent, 220, ThemeOptions, function()
		return SR:GetSetting("theme")
	end, function(value)
		SR:SetSetting("theme", value)
		self:UpdateThemeReload()
	end))
	theme:SetPoint("LEFT", themeLabel, "RIGHT", 12, 0)
	Widgets.AttachTooltip(theme, L["Theme"], L.THEME_TOOLTIP)
	-- Only while the chosen theme waits for a reload.
	self.ThemeReload = Widgets.CreateButton(parent, L["Reload now"], 150, function()
		SR.Game.ReloadUI()
	end)
	self.ThemeReload:SetPoint("LEFT", theme, "RIGHT", 8, 0)

	local minimap = self:Track(Widgets.CreateCheckbox(parent, L["Show minimap button"],
		L["The addon compartment menu by the minimap always lists SilkRoad, even with the button hidden."],
		function()
			return not SR:GetSetting("minimap.hide")
		end,
		function(checked)
			SR:SetSetting("minimap.hide", not checked)
		end))
	minimap:SetPoint("TOPLEFT", themeLabel, "BOTTOMLEFT", -4, -10)

	local tooltipLabel = Widgets.CreateLabel(parent, L["Prices in item tooltips"], "GameFontHighlight")
	tooltipLabel:SetPoint("TOPLEFT", minimap, "BOTTOMLEFT", 4, -8)
	local tooltipMode = self:Track(Widgets.CreateDropdown(parent, 220, {
		{ value = "off", label = L["Off"] },
		{ value = "single", label = L["Single item"] },
		{ value = "stack", label = L["Whole stack"] },
		{ value = "both", label = L["Single and stack"] },
	}, function()
		return SR:GetSetting("tooltipMode")
	end, function(value)
		SR:SetSetting("tooltipMode", value)
	end))
	tooltipMode:SetPoint("LEFT", tooltipLabel, "RIGHT", 12, 0)
	Widgets.AttachTooltip(tooltipMode, L["Prices in item tooltips"], L.TOOLTIP_MODE_TOOLTIP)
	local tooltipNote = Note(parent, L.TOOLTIP_MODE_NOTE, tooltipLabel)
	tooltipNote:SetPoint("TOPLEFT", tooltipLabel, "BOTTOMLEFT", 0, -12)

	local dataAge = self:Track(Widgets.CreateCheckbox(parent, L["Show how old tooltip prices are"],
		L.TOOLTIP_DATA_AGE_TOOLTIP,
		function()
			return SR:GetSetting("tooltipDataAge")
		end,
		function(checked)
			SR:SetSetting("tooltipDataAge", checked)
		end))
	dataAge:SetPoint("TOPLEFT", tooltipNote, "BOTTOMLEFT", -6, -6)

	local quantity = self:Track(Widgets.CreateCheckbox(parent, L["Show how many are on sale in tooltips"],
		L.TOOLTIP_QUANTITY_TOOLTIP,
		function()
			return SR:GetSetting("tooltipQuantity")
		end,
		function(checked)
			SR:SetSetting("tooltipQuantity", checked)
		end))
	quantity:SetPoint("TOPLEFT", dataAge, "BOTTOMLEFT", 0, -2)

	local recipesLabel = Widgets.CreateLabel(parent, L["Recipes in item tooltips"], "GameFontHighlight")
	recipesLabel:SetPoint("TOPLEFT", quantity, "BOTTOMLEFT", 6, -8)
	local tooltipRecipes = self:Track(Widgets.CreateDropdown(parent, 220, {
		{ value = "off", label = L["Off"] },
		{ value = "favorites", label = L["Favorites only"] },
		{ value = "learned", label = L["Learned and favorites"] },
		{ value = "all", label = L["All recipes"] },
	}, function()
		return SR:GetSetting("tooltipRecipes")
	end, function(value)
		SR:SetSetting("tooltipRecipes", value)
	end))
	tooltipRecipes:SetPoint("LEFT", recipesLabel, "RIGHT", 12, 0)
	Widgets.AttachTooltip(tooltipRecipes, L["Recipes in item tooltips"], L.TOOLTIP_RECIPES_TOOLTIP)

	local professionPrices = self:Track(Widgets.CreateCheckbox(parent, L["Prices in the professions window"],
		L.PROFESSION_PRICES_TOOLTIP,
		function()
			return SR:GetSetting("professionPrices")
		end,
		function(checked)
			SR:SetSetting("professionPrices", checked)
		end))
	professionPrices:SetPoint("TOPLEFT", recipesLabel, "BOTTOMLEFT", -6, -14)

	local lootSpace = self:Track(Widgets.CreateCheckbox(parent, L["Show what to throw away when bags are full"],
		L.LOOT_SPACE_TOOLTIP,
		function()
			return SR:GetSetting("lootSpaceHelper")
		end,
		function(checked)
			SR:SetSetting("lootSpaceHelper", checked)
		end))
	lootSpace:SetPoint("TOPLEFT", professionPrices, "BOTTOMLEFT", 0, -2)

	local scale = self:Track(Widgets.CreateSlider(parent, L["Window scale"], 0.7, 1.5, 0.05,
		function()
			return SR:GetSetting("window.scale")
		end,
		function(value)
			SR:SetSetting("window.scale", Util.Round(value, 2))
		end,
		function(value)
			return ("%d%%"):format(Util.Round(value * 100))
		end))
	scale:SetPoint("TOPLEFT", lootSpace, "BOTTOMLEFT", 6, -12)

	local reset = Widgets.CreateButton(parent, L["Reset window position"], 180, function()
		SR.UI:ResetLayout()
		self:Refresh()
	end)
	reset:SetPoint("TOPLEFT", scale, "BOTTOMLEFT", 0, -8)
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------

function Page:BuildPrices(parent)
	local pricing = Section(parent, L["Pricing"])

	local cut = self:Track(Widgets.CreateSlider(parent, L["Auction house cut"], 0, 15, 1,
		function()
			return SR:GetSetting("auctionCutPercent")
		end,
		function(value)
			SR:SetSetting("auctionCutPercent", Util.Round(value))
		end,
		function(value)
			return ("%d%%"):format(Util.Round(value))
		end))
	cut:SetPoint("TOPLEFT", pricing, "BOTTOMLEFT", 2, -10)

	local sourceLabel = Widgets.CreateLabel(parent, L["Preferred auction price source"], "GameFontHighlight")
	sourceLabel:SetPoint("TOPLEFT", cut, "BOTTOMLEFT", 0, -10)

	local source = self:Track(Widgets.CreateDropdown(parent, 220, function()
		local options = { { value = "auto", label = L["Automatic (first with data)"] } }
		for _, provider in ipairs(SR.Prices:GetProviders()) do
			options[#options + 1] = { value = provider.id, label = provider.label }
		end
		return options
	end, function()
		return SR:GetSetting("priceSource")
	end, function(value)
		SR:SetSetting("priceSource", value)
	end))
	source:SetPoint("TOPLEFT", sourceLabel, "BOTTOMLEFT", 0, -6)

	local sourceHelp = Note(parent, L["If the preferred source has no price for an item, the other sources are tried in order."], source)

	local priceLabel = Widgets.CreateLabel(parent, L["Auction price"], "GameFontHighlight")
	priceLabel:SetPoint("TOPLEFT", sourceHelp, "BOTTOMLEFT", 0, -12)
	local auctionPrice = self:Track(Widgets.CreateDropdown(parent, 220, {
		{ value = "lowest", label = L["Cheapest offer"] },
		{ value = "average5", label = L["Average of the 5 cheapest"] },
		{ value = "average10", label = L["Average of the 10 cheapest"] },
	}, function()
		return SR:GetSetting("auctionPrice")
	end, function(value)
		SR:SetSetting("auctionPrice", value)
		self:Refresh() -- the checkbox below goes with it
	end))
	auctionPrice:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", 0, -6)
	Widgets.AttachTooltip(auctionPrice, L["Auction price"], L.AUCTION_PRICE_TOOLTIP)

	local extremes = self:Track(Widgets.CreateCheckbox(parent, L["Ignore extreme offers"], L.IGNORE_EXTREMES_TOOLTIP,
		function()
			return SR:GetSetting("ignoreExtremeOffers")
		end,
		function(checked)
			SR:SetSetting("ignoreExtremeOffers", checked)
		end))
	extremes:SetPoint("TOPLEFT", auctionPrice, "BOTTOMLEFT", -2, -6)
	extremes:SetMotionScriptsWhileDisabled(true) -- the tooltip also says why it's greyed out
	local refreshExtremes = extremes.Refresh
	function extremes:Refresh()
		refreshExtremes(self)
		local enabled = SR.Prices:UsesAverage()
		self:SetEnabled(enabled)
		self.Text:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
	end
	extremes:Refresh()

	local auctionHouse = Section(parent, L["Auction house"], extremes, -18)
	local autoScan = self:Track(Widgets.CreateCheckbox(parent, L["Scan automatically when the auction house opens"], L.AUTO_SCAN_TOOLTIP,
		function()
			return SR:GetSetting("autoScan")
		end,
		function(checked)
			SR:SetSetting("autoScan", checked)
		end))
	autoScan:SetPoint("TOPLEFT", auctionHouse, "BOTTOMLEFT", -2, -8)
	local autoScanHelp = Note(parent, L.AH_SCAN_NOTE, autoScan)
	autoScanHelp:SetPoint("TOPLEFT", autoScan, "BOTTOMLEFT", 2, -4)
end

---------------------------------------------------------------------------
-- Upgrades
---------------------------------------------------------------------------

function Page:BuildUpgrades(parent)
	local scores = Section(parent, L["Gear scores"])
	local label = Widgets.CreateLabel(parent, L["Score gear with"], "GameFontHighlight")
	label:SetPoint("TOPLEFT", scores, "BOTTOMLEFT", 0, -10)

	local source = self:Track(Widgets.CreateDropdown(parent, 240, function()
		local active = not SR.Scores:GetChosen() and SR.Scores:GetActive()
		local options = { { value = "auto", label = active and L["Automatic (%s)"]:format(active.label) or L["Automatic"] } }
		for _, installed in ipairs(SR.Scores:GetInstalled()) do
			options[#options + 1] = { value = installed.id, label = installed.label }
		end
		return options
	end, function()
		-- An addon chosen once and removed since counts as not chosen.
		local chosen = SR.Scores:GetChosen()
		return chosen and chosen.id or "auto"
	end, function(value)
		SR.Scores:Choose(value)
		self:Refresh()
	end))
	source:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
	Note(parent, L.SCORE_SOURCE_NOTE, source)
end

---------------------------------------------------------------------------
-- Income
---------------------------------------------------------------------------

function Page:BuildIncome(parent)
	local farming = Section(parent, L["Farming sessions"])

	local pause = self:Track(Widgets.CreateCheckbox(parent, L["Pause while you're away"], L.FARM_PAUSE_TOOLTIP,
		function()
			return SR:GetSetting("farm.pauseAFK")
		end,
		function(checked)
			SR:SetSetting("farm.pauseAFK", checked)
		end))
	pause:SetPoint("TOPLEFT", farming, "BOTTOMLEFT", -2, -8)

	local summary = self:Track(Widgets.CreateCheckbox(parent, L["Chat summary when a session ends"], nil,
		function()
			return SR:GetSetting("farm.chatSummary")
		end,
		function(checked)
			SR:SetSetting("farm.chatSummary", checked)
		end))
	summary:SetPoint("TOPLEFT", pause, "BOTTOMLEFT", 0, -2)

	local alertLabel = Widgets.CreateLabel(parent, L["Tell me about loot worth at least (gold):"], "GameFontHighlight")
	alertLabel:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 6, -10)
	local alert = self:Track(Widgets.CreateInput(parent, 70, function(text)
		SR:SetSetting("farm.alertGold", tonumber(text) or 0)
		self:Refresh()
	end))
	alert:SetNumeric(true)
	alert:SetPoint("LEFT", alertLabel, "RIGHT", 14, 0)
	-- Leaving the box counts too; Escape puts the old amount back first.
	alert:SetScript("OnEscapePressed", function(box)
		box:Refresh()
		box:ClearFocus()
	end)
	alert:HookScript("OnEditFocusLost", function(box)
		SR:SetSetting("farm.alertGold", tonumber(box:GetText()) or 0)
	end)
	function alert:Refresh()
		self:SetText(tostring(SR:GetSetting("farm.alertGold")))
	end
	self.AlertInput = alert
	local note = Note(parent, L.FARM_ALERT_NOTE, alertLabel)
	note:SetPoint("TOPLEFT", alertLabel, "BOTTOMLEFT", 0, -12)
end

---------------------------------------------------------------------------
-- Key bindings
---------------------------------------------------------------------------

-- Every key binding of SilkRoad, grouped by what it's for. field: where the
-- page keeps its button.
local KEY_GROUPS = {
	{ title = L["General"], keys = {
		{ field = "KeyButton", action = SR.Bindings.TOGGLE, label = L["Open / close SilkRoad"], tooltip = L.KEY_BINDING_TOOLTIP,
			boundText = L["%s now opens SilkRoad."] },
	} },
	{ title = L["Farming sessions"], keys = {
		{ field = "TrackKeyButton", action = SR.Bindings.TRACK, label = L["Show / hide the farming session"], tooltip = L.TRACK_BINDING_TOOLTIP,
			boundText = L["%s now shows and hides the farming session."] },
	} },
}
local KEY_BUTTON_X = 300 -- the buttons line up, whatever their labels' width

function Page:BuildKeys(parent)
	local previous
	for _, group in ipairs(KEY_GROUPS) do
		previous = Section(parent, group.title, previous, -24)
		for index, key in ipairs(group.keys) do
			local label = Widgets.CreateLabel(parent, key.label, "GameFontHighlight")
			label:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, index == 1 and -12 or -18)
			local button = self:CreateKeyButton(parent, key.action, key.label, key.tooltip, key.boundText)
			button:SetPoint("LEFT", label, "LEFT", KEY_BUTTON_X, 0)
			self[key.field] = button
			previous = label
		end
	end
	local note = Note(parent, L.KEY_BINDING_NOTE, previous)
	note:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -24)
end

-- A button that shows an action's key and, once clicked, waits for another;
-- with a Clear button beside it. boundText: said when a key is set, "%s now...".
function Page:CreateKeyButton(parent, action, title, tooltip, boundText)
	local keyButton = Widgets.CreateButton(parent, "", 160)
	keyButton.action, keyButton.boundText = action, boundText
	keyButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	keyButton:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			self:ClearKey(keyButton)
		else
			self:StartKeyCapture(keyButton)
		end
	end)
	keyButton:SetScript("OnKeyDown", function(_, key)
		self:OnCapturedKey(key)
	end)
	-- Setting OnKeyDown turns keyboard input on, and the button would then
	-- swallow every key (Escape, movement) while the page is visible. It only
	-- takes keys while waiting for one.
	keyButton:EnableKeyboard(false)
	keyButton:HookScript("OnHide", function()
		if self.capturingKey == keyButton then
			self:StopKeyCapture() -- page or window closed while waiting for a key
		end
	end)
	Widgets.AttachTooltip(keyButton, title, tooltip)
	keyButton.ClearButton = Widgets.CreateButton(parent, L["Clear"], 80, function()
		self:ClearKey(keyButton)
	end)
	keyButton.ClearButton:SetPoint("LEFT", keyButton, "RIGHT", 6, 0)
	self.keyButtons[#self.keyButtons + 1] = keyButton
	return keyButton
end

function Page:UpdateKeyButtons()
	for _, button in ipairs(self.keyButtons) do
		button:SetText(self.capturingKey == button and L["Press a key..."] or SR.Bindings:GetKeyText(button.action))
	end
end

-- capturingKey: the button waiting for a key, if any.
function Page:StartKeyCapture(button)
	self:StopKeyCapture()
	self.capturingKey = button
	button:EnableKeyboard(true) -- keys stop at the button until one is pressed
	self:UpdateKeyButtons()
end

function Page:StopKeyCapture()
	if self.capturingKey then
		self.capturingKey:EnableKeyboard(false)
		self.capturingKey = nil
	end
	self:UpdateKeyButtons()
end

function Page:OnCapturedKey(key)
	local button = self.capturingKey
	if not button then
		return
	end
	if key == "ESCAPE" then
		self:StopKeyCapture()
		return
	end
	local combo = SR.Bindings:ComboFor(key)
	if not combo then
		return -- a modifier on its own: keep waiting for the actual key
	end
	local ok, detail = SR.Bindings:SetKey(button.action, combo)
	self:StopKeyCapture()
	if not ok then
		SR:Print(detail)
		return
	end
	SR:Print(button.boundText:format(GetBindingText(combo)))
	if detail then
		SR:Print(L["That key was bound to: %s."]:format(detail))
	end
end

function Page:ClearKey(button)
	local ok, problem = SR.Bindings:ClearKeys(button.action)
	if not ok then
		SR:Print(problem)
	end
	self:StopKeyCapture()
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------

function Page:BuildData(parent)
	-- Market data
	local market = Section(parent, L["Market data"])
	local marketText = Widgets.CreateLabel(parent, L.WIPE_MARKET_DESC, "GameFontHighlight")
	marketText:SetPoint("TOPLEFT", market, "BOTTOMLEFT", 0, -8)
	marketText:SetWidth(SECTION_WIDTH)
	marketText:SetSpacing(2)
	self.MarketSummary = Note(parent, "", marketText)
	local function Wipe(confirmText, wipe, doneText)
		Widgets.Confirm(confirmText, function()
			wipe()
			SR.Sources:ResetCache()
			SR:Print(doneText)
			self:Refresh()
		end)
	end
	local wipeAuction = Widgets.CreateButton(parent, L["Wipe auction prices"], 176, function()
		Wipe(L.WIPE_AUCTION_CONFIRM, function() SR.DB:WipeAuctionData() end, L["Auction prices were wiped."])
	end)
	wipeAuction:SetPoint("TOPLEFT", self.MarketSummary, "BOTTOMLEFT", 0, -10)
	Widgets.AttachTooltip(wipeAuction, L["Wipe auction prices"], L.WIPE_AUCTION_DESC)
	self.WipeAuctionButton = wipeAuction

	local wipeMerchant = Widgets.CreateButton(parent, L["Wipe merchant prices"], 176, function()
		Wipe(L.WIPE_MERCHANT_CONFIRM, function() SR.DB:WipeMerchantData() end, L["Merchant prices were wiped."])
	end)
	wipeMerchant:SetPoint("LEFT", wipeAuction, "RIGHT", 8, 0)
	Widgets.AttachTooltip(wipeMerchant, L["Wipe merchant prices"], L.WIPE_MERCHANT_DESC)
	self.WipeMerchantButton = wipeMerchant

	local wipeMarket = Widgets.CreateButton(parent, L["Wipe all market data"], 176, function()
		Wipe(L.WIPE_MARKET_CONFIRM, function() SR.DB:WipeMarketData() end, L["Market data was wiped."])
	end)
	wipeMarket:SetPoint("LEFT", wipeMerchant, "RIGHT", 8, 0)
	self.WipeMarketButton = wipeMarket

	-- Gold history
	local income = Section(parent, L["Gold history"], wipeAuction, -24)
	local incomeText = Widgets.CreateLabel(parent, L.WIPE_INCOME_DESC, "GameFontHighlight")
	incomeText:SetPoint("TOPLEFT", income, "BOTTOMLEFT", 0, -8)
	incomeText:SetWidth(SECTION_WIDTH)
	local wipeMine = Widgets.CreateButton(parent, L["This character"], 176, function()
		Widgets.Confirm(L.WIPE_INCOME_CONFIRM, function()
			SR.Income:Wipe(SR.Income.characterKey)
			SR:Print(L["The gold history was deleted."])
		end)
	end)
	wipeMine:SetPoint("TOPLEFT", incomeText, "BOTTOMLEFT", 0, -10)
	self.WipeIncomeButton = wipeMine
	local wipeAll = Widgets.CreateButton(parent, L["All characters"], 176, function()
		Widgets.Confirm(L.WIPE_ALL_INCOME_CONFIRM, function()
			SR.Income:Wipe("all")
			SR:Print(L["The gold history was deleted."])
		end)
	end)
	wipeAll:SetPoint("LEFT", wipeMine, "RIGHT", 8, 0)
	self.WipeAllIncomeButton = wipeAll

	-- Settings
	local settings = Section(parent, L["Settings"], wipeMine, -24)
	local settingsText = Widgets.CreateLabel(parent, L.RESET_SETTINGS_DESC, "GameFontHighlight")
	settingsText:SetPoint("TOPLEFT", settings, "BOTTOMLEFT", 0, -8)
	settingsText:SetWidth(SECTION_WIDTH)
	local resetSettings = Widgets.CreateButton(parent, L["Reset settings"], 180, function()
		Widgets.Confirm(L.RESET_SETTINGS_CONFIRM, function()
			SR.DB:ResetSettings()
			SR.UI:ResetLayout()
			SR:Print(L["Settings were reset."])
			self:SelectTab("data")
		end)
	end)
	resetSettings:SetPoint("TOPLEFT", settingsText, "BOTTOMLEFT", 0, -10)
	self.ResetSettingsButton = resetSettings
end

function Page:UpdateThemeReload()
	self.ThemeReload:SetShown(SR.Skin:NeedsReload())
end

function Page:UpdateDataSummary()
	local summary = SR.DB:GetDataSummary()
	self.MarketSummary:SetText(L["%s auction prices on %d auction house(s), %s merchant prices (items sold by vendors)."]:format(
		Util.FormatNumber(summary.auctionPrices), summary.realms, Util.FormatNumber(summary.vendorPrices)))
end

function Page:Refresh()
	if not self.controls then
		return
	end
	for _, control in ipairs(self.controls) do
		control:Refresh()
	end
	self:UpdateThemeReload()
	self:UpdateKeyButtons()
	self:UpdateDataSummary()
end
