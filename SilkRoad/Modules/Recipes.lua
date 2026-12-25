--[[ SilkRoad - Modules/Recipes.lua
	Every recipe of the selected profession, learned or not, with where it's
	obtained, what its materials cost and what the result sells for.

	Columns: recipe, skill level (coloured like the profession window for
	this character), obtained at (click for locations), material cost
	(cheapest of vendor and auction house per reagent), auction price,
	vendor price and profit (best sale after the auction cut, minus cost).
	Hovering a row breaks the cost down per reagent. Soulbound reagents
	nobody sells count as 0, and a lock before the cost says so.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local Page = SR.UI:RegisterPage({
	id = "recipes",
	order = 20,
	title = L["Recipes"],
	description = L.RECIPES_DESC,
	icon = "Interface\\Icons\\INV_Scroll_03",
})

local COLORS = {
	red = "ffff4040", orange = "ffff8040", yellow = "ffffff00",
	green = "ff40c040", gray = "ff808080", link = "ff66bbff",
}
local SOURCE_TAGS = { vendor = L["vendor"], auction = L["AH"] }

-- A material's price in the tooltip: total and where it's bought, or that
-- it's soulbound (counted as 0), or that it has no price.
local function MaterialPrice(entry)
	if entry.source == "bound" then
		return SR.Recipes.BOUND_ICON .. " " .. Util.ColorText(L["soulbound"], COLORS.orange)
	elseif entry.unitCost then
		local tag = SOURCE_TAGS[entry.source] or ""
		if entry.source == "auction" then
			local _, provider = SR.Prices:GetAuctionPrice(entry.itemID)
			local basis = SR.Prices:DescribeAuctionPrice(entry.itemID, provider)
			tag = basis and tag .. ", " .. basis or tag
		end
		return Util.FormatMoney(entry.unitCost * entry.count) .. " |cff808080" .. tag .. "|r"
	end
	return Util.ColorText(L["no price"], COLORS.red)
end

-- Too few of a material on sale for one craft, in words, or nil.
local function MaterialWarning(entry)
	return entry.source == "auction" and SR.Prices:DescribeSupply(entry.itemID, entry.count) or nil
end

-- Whether that goes for any of the materials.
local function AnyWarning(entries)
	for _, entry in ipairs(entries or {}) do
		if MaterialWarning(entry) then
			return true
		end
	end
	return false
end

-- A cost, with the lock when it leaves out soulbound materials.
local function FormatCost(value, bound)
	local text = Util.FormatMoney(value)
	if bound and value then
		text = SR.Recipes.BOUND_ICON .. " " .. text
	end
	return text
end

-- Skill-up colour of a recipe for a character at `rank`, like the game shows it.
local function DifficultyColor(recipe, rank)
	if not rank then
		return nil
	elseif recipe.learn and rank < recipe.learn then
		return COLORS.red
	end
	local yellow, gray = SR.Recipes:GetSkillLevels(recipe)
	if not yellow then
		return nil
	elseif rank < yellow then
		return COLORS.orange
	elseif rank < SR.Recipes:GetGreenLevel(recipe) then
		return COLORS.yellow
	elseif rank < gray then
		return COLORS.green
	end
	return COLORS.gray
end

local function RecipeIcon(recipe, profession)
	local static = SR.StaticData and SR.StaticData.items
	local item = recipe.product or recipe.recipeItem
	return recipe.icon or (item and static and static[item] and static[item][3])
		or (item and C_Item.GetItemIconByID(item)) or (profession and profession.icon)
end

function Page:BuildRow(recipe, profession)
	local evaluation = SR.Recipes:Evaluate(recipe)
	local known = SR.Recipes:IsKnown(recipe)
	local display = recipe.product and Util.GetItemDisplay(recipe.product)
	local name = recipe.name or (display and display.name) or "?"
	local levelText = recipe.learn and ((recipe.learnExact and "" or "~") .. recipe.learn) or "-"
	local color = DifficultyColor(recipe, profession.learned and profession.rank)
	return {
		recipe = recipe, evaluation = evaluation, known = known,
		itemID = recipe.product, icon = RecipeIcon(recipe, profession),
		quality = display and display.quality, name = name, searchText = Util.Lower(name),
		learn = recipe.learn or 0,
		levelText = color and Util.ColorText(levelText, color) or levelText,
		source = SR.Sources:Summarize(recipe),
		cost = evaluation.cost, rawCost = evaluation.rawCost, hasSteps = evaluation.steps ~= nil,
		bound = evaluation.bound, rawBound = evaluation.rawBound,
		auctionPrice = evaluation.auctionPrice,
		vendorPrice = evaluation.vendorPrice, profit = evaluation.profit,
		auctionProfit = evaluation.auctionProfit, vendorProfit = evaluation.vendorProfit,
		bestSale = evaluation.bestSale,
	}
end

local function FormatSellTo(_, row)
	if row.bestSale == "auction" then
		return Util.ColorText(L["Auction"], COLORS.link)
	elseif row.bestSale == "vendor" then
		return Util.ColorText(L["Vendor"], COLORS.yellow)
	end
	return Util.ColorText("-", COLORS.gray)
end

local function FormatName(_, row)
	local text = row.name
	if row.known == false then
		text = Util.ColorText(text, COLORS.gray)
	else
		text = Util.ColorByQuality(text, row.quality)
	end
	if SR.Recipes:IsFavorite(row.recipe) then
		text = SR.Recipes.FAVORITE_ICON .. " " .. text
	end
	if SR.Recipes:IsTracked(row.recipe) then
		text = text .. " " .. Util.ColorText(L["(tracked)"], COLORS.gray)
	end
	return text
end

local function ShowRecipeTooltip(rowFrame, row)
	local tooltip = GameTooltip
	tooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	if row.itemID then
		tooltip:SetItemByID(row.itemID)
	else
		tooltip:SetText(row.name, 1, 1, 1)
	end
	local evaluation = row.evaluation
	tooltip:AddLine(" ")
	tooltip:AddLine(L["Materials"], 1, 0.82, 0)
	for _, reagent in ipairs(evaluation.reagents) do
		local reagentName = Util.GetItemDisplay(reagent.itemID).name
		tooltip:AddDoubleLine(("%d x %s"):format(reagent.count, reagentName), MaterialPrice(reagent), 1, 1, 1, 1, 1, 1)
		SR.Prices:AddSupplyLine(tooltip, MaterialWarning(reagent))
	end
	tooltip:AddDoubleLine(L["Total"], evaluation.cost and FormatCost(evaluation.cost, evaluation.bound)
		or (Util.FormatMoney(evaluation.partialCost) .. " +?"), 1, 0.82, 0, 1, 1, 1)
	if evaluation.steps then
		tooltip:AddLine(" ")
		tooltip:AddLine(L["Crafting every step yourself"], 1, 0.82, 0)
		for _, step in ipairs(evaluation.steps) do
			tooltip:AddLine(L["Craft %s x%s"]:format(step.recipe.name, Util.Round(step.crafts, 2)), 0.4, 0.75, 1)
		end
		for _, entry in ipairs(evaluation.raw) do
			local entryName = Util.GetItemDisplay(entry.itemID).name
			tooltip:AddDoubleLine(("%s x %s"):format(Util.Round(entry.count, 2), entryName), MaterialPrice(entry), 1, 1, 1, 1, 1, 1)
			SR.Prices:AddSupplyLine(tooltip, MaterialWarning(entry))
		end
		tooltip:AddDoubleLine(L["Raw cost"], evaluation.rawCost and FormatCost(evaluation.rawCost, evaluation.rawBound) or "?",
			1, 0.82, 0, 1, 1, 1)
	end
	if evaluation.bound or evaluation.rawBound then
		tooltip:AddLine(" ")
		tooltip:AddLine(SR.Recipes.BOUND_ICON .. " " .. L.BOUND_REAGENTS_HINT, 1, 0.5, 0.25, true)
	end
	if evaluation.auctionNet then
		tooltip:AddDoubleLine(L["Auction house, after the %d%% cut"]:format(SR:GetSetting("auctionCutPercent")),
			Util.FormatMoney(evaluation.auctionNet), 1, 0.82, 0, 1, 1, 1)
		SR.Prices:AddSupplyLine(tooltip, SR.Prices:DescribeSupply(row.recipe.product))
	end
	if row.known == false then
		tooltip:AddLine(" ")
		tooltip:AddLine(L["You haven't learned this recipe."], 1, 0.25, 0.25)
	end
	if row.known then
		tooltip:AddLine(L["Shift-click to open it in the professions window."], 0.4, 0.75, 1)
	end
	tooltip:AddLine(L["Right-click to track it in the objectives."], 0.4, 0.75, 1)
	tooltip:Show()
end

local function ShowSourceTooltip(row, tooltip)
	tooltip:SetText(row.source, 1, 1, 1)
	local sources = SR.Sources:GetRecipeSources(row.recipe)
	local kind = sources[1].kind
	if kind == "trainer" then
		tooltip:AddLine(L.SOURCE_TRAINER_HINT, 1, 0.82, 0, true)
		if sources[1].name then
			tooltip:AddLine(L["Click to see every trainer and set waypoints."], 0.4, 0.75, 1, true)
		end
	elseif kind == "auto" then
		tooltip:AddLine(L.SOURCE_AUTO_HINT, 1, 0.82, 0, true)
	else
		tooltip:AddLine(L["Click to see every source and set waypoints."], 0.4, 0.75, 1, true)
		if not SR.Sources:HasQuestie() then
			tooltip:AddLine(L.NO_QUESTIE_HINT, 1, 0.82, 0, true)
		end
	end
end

function Page:OnCreate(frame)
	-- Settings are looked up each time: resetting them replaces the table.
	self.search = ""

	self.ProfessionDropdown = Widgets.CreateDropdown(frame, 210, function()
		return self:GetProfessionOptions()
	end, function()
		return self.skillLine
	end, function(value)
		self.skillLine = value
		SR.DB.settings.recipes.profession = value
		self:Refresh()
	end)
	self.ProfessionDropdown:SetPoint("TOPLEFT", 0, 0)

	self.Search = Widgets.CreateSearchBox(frame, 200, function(text)
		self.search = Util.Lower(text)
		self.Table:Refresh()
	end)
	self.Search:SetPoint("LEFT", self.ProfessionDropdown, "RIGHT", 16, 0)

	self.KnownOnly = Widgets.CreateCheckbox(frame, L["Known only"], L.KNOWN_ONLY_TOOLTIP,
		function()
			return SR.DB.settings.recipes.knownOnly
		end,
		function(checked)
			SR.DB.settings.recipes.knownOnly = checked
			self.Table:Refresh()
		end)
	self.KnownOnly:SetPoint("LEFT", self.Search, "RIGHT", 12, 0)
	-- Keep the tooltip working while disabled, so it can say why.
	self.KnownOnly:SetMotionScriptsWhileDisabled(true)

	self.Count = Widgets.CreateLabel(frame, "", "GameFontDisableSmall", "RIGHT")
	self.Count:SetPoint("RIGHT", frame, "TOPRIGHT", -4, -12)

	-- One line about the profession: not learned / not read yet / skill and known count.
	self.Status = Widgets.CreateLabel(frame, "", "GameFontHighlight")
	self.Status:SetPoint("TOPLEFT", self.ProfessionDropdown, "BOTTOMLEFT", 2, -8)

	self.Table = Widgets.CreateDataTable(frame, {
		columns = {
			{ key = "name", title = L["Recipe"], kind = "item", format = FormatName },
			{ key = "learn", title = L["Level"], width = 46, align = "RIGHT", format = function(_, row) return row.levelText end },
			{
				key = "source", title = L["Obtained at"], width = 150,
				format = function(value) return Util.ColorText(value, COLORS.link) end,
				onClick = function(row) SR.SourcePopup:Show(row.recipe) end,
				tooltip = ShowSourceTooltip,
			},
			{
				key = "cost", title = L["Cost"], width = 88, align = "RIGHT", sortDescFirst = true,
				format = function(value, row)
					return SR.Prices:MarkPrice(FormatCost(value, row.bound), value and AnyWarning(row.evaluation.reagents))
				end,
			},
			-- Crafting every intermediate yourself; "-" when nothing can be crafted.
			{
				key = "rawCost", title = L["Raw cost"], width = 88, align = "RIGHT", sortDescFirst = true,
				format = function(value, row)
					if not row.hasSteps then
						return Util.ColorText("-", COLORS.gray)
					end
					return SR.Prices:MarkPrice(FormatCost(value, row.rawBound), value and AnyWarning(row.evaluation.raw))
				end,
			},
			{
				key = "auctionPrice", title = L["AH price"], width = 88, align = "RIGHT", sortDescFirst = true,
				format = function(value, row)
					return SR.Prices:MarkPrice(Util.FormatMoney(value), value and SR.Prices:DescribeSupply(row.recipe.product))
				end,
			},
			{ key = "vendorPrice", title = L["Vendor price"], width = 82, kind = "money", align = "RIGHT", sortDescFirst = true },
			{ key = "auctionProfit", title = L["AH profit"], width = 92, kind = "profit", align = "RIGHT", sortDescFirst = true },
			{ key = "vendorProfit", title = L["Vendor profit"], width = 92, kind = "profit", align = "RIGHT", sortDescFirst = true },
			-- Where to sell; sorting by it sorts by the better of the two profits.
			{ key = "profit", title = L["Sell to"], width = 66, align = "CENTER", sortDescFirst = true, format = FormatSellTo },
		},
		sortKey = "profit",
		sortDesc = true,
		emptyIcon = "Interface\\Icons\\INV_Scroll_03",
		emptyTitle = L.RECIPES_EMPTY_TITLE,
		emptyBody = L.RECIPES_EMPTY_BODY,
		onRowEnter = ShowRecipeTooltip,
		onRowClick = function(row, mouseButton, rowFrame)
			if mouseButton == "RightButton" then
				SR.UI:ShowRecipeMenu(row.recipe, rowFrame)
			elseif IsShiftKeyDown() then
				SR.UI:OpenInProfession(row.recipe)
			end
		end,
		onRefresh = function(_, shown, total)
			self.Count:SetText(L["%d of %d recipes"]:format(shown, total))
		end,
	})
	self.Table:SetPoint("TOPLEFT", self.ProfessionDropdown, "BOTTOMLEFT", 0, -30)
	self.Table:SetPoint("BOTTOMRIGHT")
	self.Table:SetFilter(function(row)
		return self:MatchesFilter(row)
	end)
end

function Page:MatchesFilter(row)
	if SR.DB.settings.recipes.knownOnly and self.KnownOnly:IsEnabled() and row.known == false then
		return false
	end
	if self.search ~= "" and not row.searchText:find(self.search, 1, true) then
		return false
	end
	return true
end

function Page:GetProfessionOptions()
	local options = {}
	for _, profession in ipairs(SR.Recipes:GetProfessions()) do
		local label = profession.name
		if profession.learned then
			label = ("%s |cff808080(%d/%d)|r"):format(label, profession.rank or 0, profession.maxRank or 0)
		else
			label = label .. " " .. Util.ColorText(L["(not learned)"], COLORS.gray)
		end
		options[#options + 1] = { value = profession.id, label = label }
	end
	return options
end

-- The profession to show: the last one picked, else this character's first.
function Page:CurrentProfession()
	local professions = SR.Recipes:GetProfessions()
	local wanted = self.skillLine or SR.DB.settings.recipes.profession
	local firstLearned
	for _, profession in ipairs(professions) do
		if profession.id == wanted then
			return profession
		end
		firstLearned = firstLearned or (profession.learned and profession)
	end
	return firstLearned or professions[1]
end

function Page:UpdateStatus(profession, knownCount, total)
	if not profession.learned then
		self.Status:SetText(Util.ColorText(L["You don't have this profession."], COLORS.red))
	elseif not SR.Recipes:HasRead(profession.id) then
		self.Status:SetText(Util.ColorText(L["Open your %s window once so SilkRoad can mark the recipes you know."]:format(profession.name), COLORS.gray))
	else
		self.Status:SetText(L["%s %d/%d: you know %d of %d recipes."]:format(
			profession.name, profession.rank or 0, profession.maxRank or 0, knownCount, total))
	end
	local canFilter = profession.learned and SR.Recipes:HasRead(profession.id)
	self.KnownOnly:SetEnabled(canFilter)
	local shade = canFilter and 1 or 0.5
	self.KnownOnly.Text:SetTextColor(shade, shade, shade)
end

function Page:Refresh()
	local profession = self:CurrentProfession()
	if not profession then
		self.Table:SetRows({})
		return
	end
	self.skillLine = profession.id

	local rows, knownCount = {}, 0
	for _, recipe in ipairs(SR.Recipes:GetRecipes(profession.id)) do
		local row = self:BuildRow(recipe, profession)
		if row.known then
			knownCount = knownCount + 1
		end
		rows[#rows + 1] = row
	end
	self:UpdateStatus(profession, knownCount, #rows)
	self.Table:SetRows(rows)
	self.KnownOnly:Refresh()
	self.ProfessionDropdown:Refresh()
end
