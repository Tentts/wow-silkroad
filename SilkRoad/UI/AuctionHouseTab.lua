--[[ SilkRoad - UI/AuctionHouseTab.lua
	A "SilkRoad" tab in Blizzard's auction house window: scan status, a
	manual scan button, the automatic-scan toggle and shortcuts into
	SilkRoad. Deliberately small; new auction house helpers get their own
	card here.

	The tab is created with LibAHTab (Libs/LibAHTab), which adds tabs without
	tainting the auction house. Adding them with Blizzard's PanelTemplates
	functions taints the player's bags. Addons that use LibAHTab (Auctionator
	does) share one tab row.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets
local AuctionFrames = SR.AuctionFrames

local AuctionHouseTab = SR:NewComponent("AuctionHouseTab")

local TAB_ID = "SilkRoad"
local AUCTION_HOUSE_ADDON = "Blizzard_AuctionHouseUI"
local SIDEBAR_WIDTH = 168 -- Blizzard's category column
local TEXT_WIDTH = 430
local UPDATE_INTERVAL = 0.5

function AuctionHouseTab:OnEnable()
	-- Blizzard's auction house UI loads the first time an auctioneer is opened.
	if C_AddOns.IsAddOnLoaded(AUCTION_HOUSE_ADDON) then
		self:CreateTab()
	else
		local function OnAddonLoaded(_, name)
			if name == AUCTION_HOUSE_ADDON then
				SR:UnregisterEvent("ADDON_LOADED", OnAddonLoaded)
				self:CreateTab()
			end
		end
		SR:RegisterEvent("ADDON_LOADED", OnAddonLoaded)
	end

	SR:RegisterCallback("SCAN_STATUS", function()
		self:Update()
	end)
	SR:RegisterCallback("PRICES_UPDATED", function()
		self:Update()
	end)
	SR:RegisterCallback("SETTING_CHANGED", function(_, path)
		if path == "autoScan" then
			self:Update()
		end
	end)
end

function AuctionHouseTab:CreateTab()
	local LibAHTab = LibStub and LibStub("LibAHTab-1-0", true)
	if self.panel or not AuctionHouseFrame or not LibAHTab or LibAHTab:DoesIDExist(TAB_ID) then
		return
	end

	local panel = AuctionFrames.CreateTabPanel("SilkRoadAuctionHousePanel")
	self.panel = panel

	self:CreateSidebar(panel)
	self:CreateScanCard(panel)

	panel:SetScript("OnShow", function()
		self:Update()
	end)
	-- Keeps "Last scan: x min ago" current while the tab is open.
	local elapsedSinceUpdate = 0
	panel:SetScript("OnUpdate", function(_, elapsed)
		elapsedSinceUpdate = elapsedSinceUpdate + elapsed
		if elapsedSinceUpdate >= UPDATE_INTERVAL then
			elapsedSinceUpdate = 0
			self:Update()
		end
	end)

	LibAHTab:CreateTab(TAB_ID, panel, SR.title, SR.title)
	AuctionFrames.SkinTab(LibAHTab, TAB_ID, panel)
	SR.BuyListsTab:Create(LibAHTab)
	SR.UpgradesTab:Create(LibAHTab)
end

-- Left, where Blizzard lists categories: into SilkRoad's pages.
function AuctionHouseTab:CreateSidebar(panel)
	local sidebar = Widgets.CreateInset(panel, "auctionhouse-background-categories", "sidebar")
	sidebar:SetPoint("TOPLEFT", 0, AuctionFrames.CONTENT_TOP)
	sidebar:SetPoint("BOTTOMLEFT")
	sidebar:SetWidth(SIDEBAR_WIDTH)
	panel.Sidebar = sidebar

	local shortcuts = {
		{ label = L["Open SilkRoad"], page = nil },
		{ label = L["Recipes"], page = "recipes" },
		{ label = L["Buy Lists"], page = "buylists" },
		{ label = L["Price Database"], page = "prices" },
	}
	for index, shortcut in ipairs(shortcuts) do
		local button = Widgets.CreateButton(sidebar, shortcut.label, SIDEBAR_WIDTH - 16, function()
			if shortcut.page then
				SR.UI:OpenPage(shortcut.page)
			else
				SR.UI:Show()
			end
		end)
		button:SetPoint("TOPLEFT", 8, -8 - (index - 1) * 26)
	end
end

-- The last scan and Scan now on the top bar; the details below.
function AuctionHouseTab:CreateScanCard(panel)
	panel.LastScan = Widgets.CreateLabel(panel, "", "GameFontHighlight")
	panel.LastScan:SetPoint("TOPLEFT", AuctionFrames.TOOLBAR_LEFT, AuctionFrames.TOOLBAR_Y - 5)

	panel.ScanButton = Widgets.CreateButton(panel, L["Scan now"], 140, function()
		SR.Scanner:StartScan(false)
	end)
	panel.ScanButton:SetPoint("TOPRIGHT", -8, AuctionFrames.TOOLBAR_Y)

	panel.Cooldown = Widgets.CreateLabel(panel, "", "GameFontHighlightSmall")
	panel.Cooldown:SetPoint("RIGHT", panel.ScanButton, "LEFT", -12, 0)

	local card = Widgets.CreateInset(panel, "auctionhouse-background-index")
	card:SetPoint("TOPLEFT", panel.Sidebar, "TOPRIGHT", 4, 0)
	card:SetPoint("BOTTOMRIGHT")
	panel.ScanCard = card

	local header = Widgets.CreateHeader(card, L["Auction scan"])
	header:SetPoint("TOPLEFT", 16, -16)
	header:SetPoint("TOPRIGHT", -16, -16)

	panel.ScanDetail = Widgets.CreateLabel(card, "", "GameFontHighlight")
	panel.ScanDetail:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -10)

	local progress = CreateFrame("StatusBar", nil, card)
	progress:SetSize(TEXT_WIDTH, 14)
	progress:SetPoint("TOPLEFT", panel.ScanDetail, "BOTTOMLEFT", 0, -12)
	progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	progress:SetStatusBarColor(1, 0.82, 0)
	progress:SetMinMaxValues(0, 1)
	local background = progress:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0, 0, 0, 0.5)
	progress.Text = Widgets.CreateLabel(progress, "", "GameFontHighlightSmall", "CENTER")
	progress.Text:SetPoint("CENTER")
	progress:Hide()
	panel.Progress = progress

	panel.AutoScan = Widgets.CreateCheckbox(card, L["Scan automatically when the auction house opens"], L.AUTO_SCAN_TOOLTIP,
		function()
			return SR:GetSetting("autoScan")
		end,
		function(checked)
			SR:SetSetting("autoScan", checked)
		end)
	panel.AutoScan:SetPoint("TOPLEFT", panel.ScanDetail, "BOTTOMLEFT", -2, -38)

	local note = Widgets.CreateLabel(card, L.AH_SCAN_NOTE, "GameFontDisableSmall")
	note:SetPoint("TOPLEFT", panel.AutoScan, "BOTTOMLEFT", 2, -8)
	note:SetWidth(TEXT_WIDTH)
	note:SetSpacing(2)

	local aboutHeader = Widgets.CreateHeader(card, SR.title)
	aboutHeader:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -26)
	aboutHeader:SetWidth(TEXT_WIDTH)

	local about = Widgets.CreateLabel(card, L.AH_ABOUT, "GameFontHighlightSmall")
	about:SetPoint("TOPLEFT", aboutHeader, "BOTTOMLEFT", 0, -10)
	about:SetWidth(TEXT_WIDTH)
	about:SetSpacing(2)
end

function AuctionHouseTab:Update()
	local panel = self.panel
	if not panel or not panel:IsVisible() then
		return
	end
	local scanner = SR.Scanner
	local market = SR.DB:GetMarket()
	local stats = market.lastScanStats

	panel.LastScan:SetText(L["Last scan: %s"]:format(Util.TimeAgo(market.lastScan)))
	if stats and stats.listings then
		panel.ScanDetail:SetText(L["%s items from %s auctions on %s"]:format(
			Util.FormatNumber(stats.items), Util.FormatNumber(stats.listings), SR.DB:GetMarketKey()))
	elseif stats and stats.variants then
		panel.ScanDetail:SetText(L["%s items, %s variants on %s"]:format(
			Util.FormatNumber(stats.items), Util.FormatNumber(stats.variants), SR.DB:GetMarketKey()))
	elseif stats then
		panel.ScanDetail:SetText(L["%s items on %s"]:format(Util.FormatNumber(stats.items), SR.DB:GetMarketKey()))
	else
		panel.ScanDetail:SetText(L["No scans on %s yet."]:format(SR.DB:GetMarketKey()))
	end

	local state = scanner.state
	local offers = SR.AuctionOffers
	panel.Progress:SetShown(state ~= "idle" or offers.state ~= "idle")
	if state == "waiting" then
		panel.Progress:SetValue(0)
		panel.Progress.Text:SetText(L["Waiting for the auction house..."])
	elseif state == "processing" then
		panel.Progress:SetValue(scanner.progress)
		panel.Progress.Text:SetText(L["Reading auctions... %d%%"]:format(math.floor(scanner.progress * 100)))
	elseif offers.state ~= "idle" then
		-- After a scan, with average prices: one search per item.
		panel.Progress:SetValue(offers.total > 0 and offers.done / offers.total or 0)
		panel.Progress.Text:SetText((offers.state == "paused" and L["Average prices: %d of %d (waiting)"]
			or L["Average prices: %d of %d"]):format(offers.done, offers.total))
	end

	-- A scan can be started (or retried) whenever none is running.
	panel.ScanButton:SetEnabled(state == "idle")
	if state ~= "idle" then
		panel.Cooldown:SetText(L["Scanning..."])
	else
		panel.Cooldown:SetText("|cff55ff55" .. L["Ready to scan"] .. "|r")
	end

	panel.AutoScan:Refresh()
end
