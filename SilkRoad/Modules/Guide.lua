--[[ SilkRoad - Modules/Guide.lua
	Levelling guide: a route from the character's skill to a target, worked
	out by Core/Planner.lua (cheapest or most profitable from current prices
	and recipe availability, or a static crafting order), with the current
	step highlighted and a shopping list.
	The plan is redone whenever skill, prices, known recipes or bags change.
	"Keep this route" holds its recipes through that (prices, crafts left and
	the shopping list still update), and a step's menu swaps its recipe for
	another. Both are saved per character and profession, in
	SilkRoadCharDB.guideRoutes.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local Page = SR.UI:RegisterPage({
	id = "guide",
	order = 25,
	title = L["Leveling Guide"],
	description = L.GUIDE_DESC,
	icon = "Interface\\Icons\\INV_Misc_Book_07",
})

local COLORS = { current = "ff40ff40", done = "ff808080", gap = "ffff4040", link = "ff66bbff", gain = "ff55ff55", train = "ffffd100", swap = "ffffa040" }
local SHOPPING_HEIGHT = 160

local MODE_LABELS = {
	cheapest = L["Cheapest"],
	profitable = L["Profitable"],
	static = L["Static guide"],
}
local AVAILABILITY_LABELS = {
	known = L["Known recipes only"],
	trainer = L["+ Trainer recipes"],
	vendor = L["+ Vendor recipes"],
	auction = L["+ Auction house recipes"],
	drop = L["+ Dropped recipes"],
}
local RESALE_LABELS = {
	none = L["Don't count resale"],
	vendor = L["Sell results to vendors"],
	best = L["Sell results where they earn most"],
}
local SOURCE_TAGS = { vendor = L["Vendor"], auction = L["AH"] }
local RANK_NAMES = { Journeyman = L["Journeyman"], Expert = L["Expert"], Artisan = L["Artisan"] }

-- What a kept route was planned with. While a route is kept these stand in for
-- the settings, which other professions and characters share.
local BASIS_SETTINGS = { "mode", "availability", "resale" }

local function FormatNetCost(cost)
	if cost == nil then
		return "|cff808080--|r"
	elseif cost < 0 then
		return Util.ColorText("+", COLORS.gain) .. Util.FormatMoney(-cost)
	end
	return Util.FormatMoney(cost)
end

local function LearnText(step, static)
	local learn = step.learn
	if step.gap then
		return Util.ColorText(static and L["not in the guide"] or L["widen availability"], COLORS.gap)
	elseif not learn then
		return L["Known"]
	elseif learn.kind == "trainer" then
		return L["Learn: trainer"]
	elseif learn.kind == "vendor" then
		return L["Buy: %s"]:format(learn.source and learn.source.name or L["vendor"])
	elseif learn.kind == "auction" then
		return L["Buy on AH: %s"]:format(Util.FormatMoney(learn.cost))
	end
	return L["Drop"]
end

local function ShowMilestoneTooltip(rowFrame, row)
	local requirement = row.step.requirement
	GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	GameTooltip:SetText(row.name, 1, 0.82, 0)
	GameTooltip:AddLine(row.note, 1, 1, 1, true)
	if requirement and requirement.items then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["The quest asks for:"], 1, 0.82, 0)
		for _, entry in ipairs(requirement.items) do
			local itemID, need = entry[1], entry[2]
			local have = SR.Game.GetItemCount(itemID)
			GameTooltip:AddDoubleLine(Util.GetItemDisplay(itemID).name,
				Util.ColorText(("%d / %d"):format(math.min(have, need), need), have >= need and "ff55ff55" or "ffffffff"), 1, 1, 1)
		end
	end
	if row.step.findable then
		GameTooltip:AddLine(L["Click to see where to go."], 0.4, 0.75, 1)
	end
	GameTooltip:Show()
end

-- The vendors, quest givers or trainers of a rank with special training.
local function ShowTrainingSources(row)
	local step = row.step
	if step.findable then
		SR.SourcePopup:ShowSources(row.name, row.note, SR.Sources:GetTrainingSources(step.skillLine, step.requirement),
			not SR.Sources:HasQuestie())
	end
end

local function ShowStepTooltip(rowFrame, row)
	local step = row.step
	if step.milestone then
		ShowMilestoneTooltip(rowFrame, row)
		return
	end
	GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	if step.gap then
		GameTooltip:SetText(L["No recipe for these points"], 1, 0.25, 0.25)
		GameTooltip:AddLine(Page:Option("mode") == "static" and L.GUIDE_STATIC_GAP_HINT or L.GUIDE_GAP_HINT, 1, 0.82, 0, true)
		GameTooltip:Show()
		return
	end
	GameTooltip:SetText(step.recipe.name, 1, 1, 1)
	GameTooltip:AddLine(L["Craft about %d times for skill %d to %d."]:format(step.crafts, step.from, step.to), 1, 0.82, 0)
	if step.swap then
		GameTooltip:AddLine(L["You chose this recipe instead of the suggested one."], 1, 0.63, 0.25, true)
	end
	for _, intermediate in ipairs(step.intermediates or {}) do
		GameTooltip:AddLine(L["First craft %d x %s (cheaper than buying)."]:format(intermediate.crafts, intermediate.recipe.name),
			0.4, 0.75, 1, true)
	end
	GameTooltip:AddLine(" ")
	for _, reagent in ipairs(step.recipe.reagents) do
		local need = reagent.count * step.crafts
		local have = SR.Game.GetItemCount(reagent.itemID)
		local color = have >= need and "ff55ff55" or "ffffffff"
		GameTooltip:AddDoubleLine(Util.GetItemDisplay(reagent.itemID).name,
			Util.ColorText(("%d / %d"):format(math.min(have, need), need), color), 1, 1, 1)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine(L["Materials"], Util.FormatMoney(step.materialCost), 1, 0.82, 0, 1, 1, 1)
	if step.resale > 0 then
		GameTooltip:AddDoubleLine(L["Selling the results"], "-" .. Util.FormatMoney(step.resale), 1, 0.82, 0, 1, 1, 1)
	end
	if step.green then
		GameTooltip:AddLine(L["Green gear for some of these points: no better recipe gives them."], 1, 0.82, 0, true)
	end
	if step.unpriced then
		GameTooltip:AddLine(L["Some materials have no known price; the cost is incomplete."], 1, 0.25, 0.25, true)
	end
	if SR.Recipes:IsKnown(step.recipe) then
		GameTooltip:AddLine(L["Shift-click to open it in the professions window."], 0.4, 0.75, 1)
	end
	GameTooltip:AddLine(L["Right-click to track it, use another recipe and more."], 0.4, 0.75, 1)
	GameTooltip:Show()
end

-- What a dropdown chooses, above it. A part of the dropdown, so they show and
-- hide together.
local function AddTitle(dropdown, text)
	dropdown.Title = Widgets.CreateLabel(dropdown, text, "GameFontNormalSmall")
	dropdown.Title:SetPoint("BOTTOMLEFT", dropdown, "TOPLEFT", 2, 2)
end

function Page:OnCreate(frame)
	self.ProfessionDropdown = Widgets.CreateDropdown(frame, 180, function()
		local options = {}
		for _, profession in ipairs(SR.Recipes:GetProfessions()) do
			local label = profession.learned and ("%s |cff808080(%d)|r"):format(profession.name, profession.rank or 0)
				or (profession.name .. " " .. Util.ColorText(L["(not learned)"], "ff808080"))
			options[#options + 1] = { value = profession.id, label = label }
		end
		return options
	end, function()
		return self.skillLine
	end, function(value)
		self.skillLine = value
		local settings = SR.DB.settings.guide -- not kept: resetting the settings replaces the table
		settings.profession = value
		settings.target = nil
		self:Refresh()
	end)
	self.ProfessionDropdown:SetPoint("TOPLEFT", 0, -14)
	AddTitle(self.ProfessionDropdown, L["Profession"])

	local modeOptions = {}
	for _, mode in ipairs(SR.Planner.MODES) do
		modeOptions[#modeOptions + 1] = { value = mode, label = MODE_LABELS[mode] }
	end
	self.ModeDropdown = Widgets.CreateDropdown(frame, 130, modeOptions, function()
		return self:Option("mode")
	end, function(value)
		self:ChangeOption("mode", value)
	end)
	self.ModeDropdown:SetPoint("LEFT", self.ProfessionDropdown, "RIGHT", 10, 0)
	Widgets.AttachTooltip(self.ModeDropdown, L["Leveling mode"], L.GUIDE_MODE_TOOLTIP)
	AddTitle(self.ModeDropdown, L["Mode"])

	local availabilityOptions = {}
	for _, level in ipairs(SR.Planner.AVAILABILITY) do
		availabilityOptions[#availabilityOptions + 1] = { value = level, label = AVAILABILITY_LABELS[level] }
	end
	self.AvailabilityDropdown = Widgets.CreateDropdown(frame, 185, availabilityOptions, function()
		return self:Option("availability")
	end, function(value)
		self:ChangeOption("availability", value)
	end)
	self.AvailabilityDropdown:SetPoint("LEFT", self.ModeDropdown, "RIGHT", 10, 0)
	AddTitle(self.AvailabilityDropdown, L["Recipes to use"])

	local resaleOptions = {}
	for _, mode in ipairs(SR.Planner.RESALE) do
		resaleOptions[#resaleOptions + 1] = { value = mode, label = RESALE_LABELS[mode] }
	end
	self.ResaleDropdown = Widgets.CreateDropdown(frame, 230, resaleOptions, function()
		return self:Resale()
	end, function(value)
		self:ChangeOption("resale", value)
	end)
	self.ResaleDropdown:SetPoint("LEFT", self.AvailabilityDropdown, "RIGHT", 10, 0)
	AddTitle(self.ResaleDropdown, L["Resale"])

	-- Specialization to plan with (Blacksmithing, Engineering, Leatherworking).
	self.SpecDropdown = Widgets.CreateDropdown(frame, 160, function()
		local options = { { value = "none", label = L["No specialization"] } }
		for _, spec in ipairs(SR.Recipes:GetSpecializations(self.skillLine)) do
			local label = spec.displayName
			if SR.Game.IsSpellKnown(spec.spell) then
				label = label .. " " .. Util.ColorText(L["(yours)"], COLORS.done)
			end
			options[#options + 1] = { value = spec.key, label = label }
		end
		return options
	end, function()
		local spec = self:Specialization()
		return spec and spec.key or "none"
	end, function(value)
		self:ChangeOption("specialization", value)
	end)
	-- On the second row: the first is full at the window's smallest width.
	self.SpecDropdown:SetPoint("TOPRIGHT", 0, -44)
	-- Its title goes beside it: the first row is right above.
	AddTitle(self.SpecDropdown, L["Specialization"])
	self.SpecDropdown.Title:ClearAllPoints()
	self.SpecDropdown.Title:SetPoint("RIGHT", self.SpecDropdown, "LEFT", -6, 0)
	Widgets.AttachTooltip(self.SpecDropdown, L["Specialization"], L.SPECIALIZATION_DROPDOWN_TOOLTIP)
	self.SpecDropdown:Hide()

	-- Second row: skill range and the plan's summary.
	self.SkillLabel = Widgets.CreateLabel(frame, "", "GameFontHighlight")
	self.SkillLabel:SetPoint("TOPLEFT", self.ProfessionDropdown, "BOTTOMLEFT", 2, -12)

	self.TargetInput = Widgets.CreateInput(frame, 44, function(text)
		local value = tonumber(text)
		if value then
			SR.DB.settings.guide.target = math.max(2, math.floor(value))
		end
		self:Refresh()
	end)
	self.TargetInput:SetNumeric(true)
	self.TargetInput:SetMaxLetters(3)
	self.TargetInput:SetPoint("LEFT", self.SkillLabel, "RIGHT", 10, 0)

	self.Summary = Widgets.CreateLabel(frame, "", "GameFontHighlightSmall")
	self.Summary:SetPoint("LEFT", self.TargetInput, "RIGHT", 16, 0)
	self.Summary:SetPoint("RIGHT", self.SpecDropdown.Title, "LEFT", -8, 0)
	self.Summary:SetJustifyH("LEFT")
	self.Summary:SetWordWrap(false)

	-- Third row: keeping the route, how it's going, and undoing swaps.
	self.KeepCheck = Widgets.CreateCheckbox(frame, L["Keep this route"], L.GUIDE_KEEP_TOOLTIP, function()
		return self:IsKept()
	end, function(checked)
		self:SetKept(checked)
	end)
	self.KeepCheck:SetPoint("TOPLEFT", self.SkillLabel, "BOTTOMLEFT", -4, -5)

	self.UndoSwapsButton = Widgets.CreateButton(frame, L["Undo all swaps"], 170, function()
		self:SetSwaps(nil)
	end)
	self.UndoSwapsButton:SetPoint("TOPRIGHT", self.SpecDropdown, "BOTTOMRIGHT", 0, -2)
	Widgets.AttachTooltip(self.UndoSwapsButton, L["Undo all swaps"], L.GUIDE_UNDO_SWAPS_TOOLTIP)
	self.UndoSwapsButton:Hide()

	self.Status = Widgets.CreateLabel(frame, "", "GameFontHighlightSmall")
	self.Status:SetWordWrap(false)

	-- About the kept route and swaps; a row of its own, only when needed.
	self.RouteNotice = Widgets.CreateLabel(frame, "", "GameFontHighlightSmall")
	self.RouteNotice:SetPoint("TOPLEFT", self.KeepCheck, "BOTTOMLEFT", 4, -2)
	self.RouteNotice:SetSpacing(2)
	self.RouteNotice:Hide()

	-- Shopping list at the bottom.
	self.Shopping = Widgets.CreateDataTable(frame, {
		columns = {
			{ key = "name", title = L["Shopping list"], kind = "item" },
			{ key = "need", title = L["Need"], width = 60, align = "RIGHT", sortDescFirst = true },
			{ key = "have", title = L["Have"], width = 60, align = "RIGHT", sortDescFirst = true },
			{ key = "buy", title = L["Buy"], width = 60, align = "RIGHT", sortDescFirst = true },
			{ key = "unitCost", title = L["Each"], width = 90, kind = "price", align = "RIGHT", sortDescFirst = true },
			{ key = "sourceText", title = L["From"], width = 70, align = "CENTER" },
			{ key = "total", title = L["Total"], width = 100, kind = "money", align = "RIGHT", sortDescFirst = true },
		},
		sortKey = "total",
		sortDesc = true,
		rowHeight = 20,
		emptyTitle = L["Nothing to buy"],
		emptyBody = "",
		onRowEnter = function(rowFrame, row)
			GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(row.itemID)
			SR.Prices:AddSupplyLine(GameTooltip, row.supplyWarning)
			GameTooltip:AddLine(L["Click to see where to farm it."], 0.4, 0.75, 1)
			GameTooltip:Show()
		end,
		onRowClick = function(row)
			SR.SourcePopup:ShowItem(row.itemID)
		end,
	})
	self.Shopping:SetPoint("BOTTOMLEFT")
	self.Shopping:SetPoint("BOTTOMRIGHT")
	self.Shopping:SetHeight(SHOPPING_HEIGHT)

	-- The steps.
	self.Steps = Widgets.CreateDataTable(frame, {
		columns = {
			{ key = "from", title = L["Skill"], width = 74, format = function(_, row) return row.skillText end },
			{ key = "name", title = L["Craft"], kind = "item", sortable = false, format = function(_, row) return row.nameText end },
			{ key = "crafts", title = L["Crafts"], width = 60, align = "RIGHT", sortable = false },
			{
				key = "learnText", title = L["How to get it"], width = 170, sortable = false,
				onClick = function(row)
					if row.step.recipe and row.step.learn then
						SR.SourcePopup:Show(row.step.recipe)
					elseif row.step.findable then
						ShowTrainingSources(row)
					end
				end,
				tooltip = function(row, tooltip)
					tooltip:SetText(row.learnText, 1, 1, 1)
					if row.step.findable then
						tooltip:AddLine(L["Click to see where to go."], 0.4, 0.75, 1)
					elseif row.step.learn then
						tooltip:AddLine(L["Click to see where to get this recipe."], 0.4, 0.75, 1)
					end
				end,
			},
			{
				key = "cost", title = L["Cost (net)"], width = 110, align = "RIGHT", sortable = false,
				format = function(value, row)
					if row.step.unpriced then
						return Util.ColorText("?", COLORS.gap)
					end
					return FormatNetCost(value)
				end,
			},
		},
		sortKey = "from",
		emptyTitle = L["No plan"],
		emptyBody = L.GUIDE_EMPTY_BODY,
		onRowEnter = ShowStepTooltip,
		onRowClick = function(row, mouseButton, rowFrame)
			if not row.step.recipe then
				return
			end
			if mouseButton == "RightButton" then
				SR.UI:ShowRecipeMenu(row.step.recipe, rowFrame, row.step.crafts, self:SwapMenuOptions(row.step, rowFrame))
			elseif IsShiftKeyDown() then
				SR.UI:OpenInProfession(row.step.recipe)
			end
		end,
	})
	self:SetRouteNotice("")

	-- Gathering professions: what to gather at each skill, and where.
	self.GatherSteps = Widgets.CreateDataTable(frame, {
		columns = {
			{ key = "from", title = L["Skill"], width = 74, format = function(_, row) return row.skillText end },
			{ key = "targets", title = L["Gather"], sortable = false },
			{ key = "zones", title = L["Where"], sortable = false },
			{ key = "note", title = L["Note"], width = 230, sortable = false },
		},
		sortKey = "from",
		emptyTitle = L["No plan"],
		emptyBody = L.GUIDE_EMPTY_BODY,
		onRowEnter = function(rowFrame, row)
			if row.step.milestone then
				ShowMilestoneTooltip(rowFrame, row)
				return
			end
			GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
			GameTooltip:SetText(row.targets, 1, 1, 1, 1, true)
			GameTooltip:AddLine(row.zones, 1, 0.82, 0, true)
			GameTooltip:AddLine(row.note, 0.8, 0.8, 0.8, true)
			if #row.step.zoneIDs > 0 then
				GameTooltip:AddLine(row.step.nodeID and L["Click to show it on the map, with a waypoint."]
					or L["Click to show it on the map."], 0.4, 0.75, 1, true)
			end
			GameTooltip:Show()
		end,
		onRowClick = function(row, _, rowFrame)
			if row.step.milestone then
				ShowTrainingSources(row)
			else
				self:ShowStepOnMap(row.step, rowFrame)
			end
		end,
	})
	self.GatherSteps:SetPoint("TOPLEFT", self.SkillLabel, "BOTTOMLEFT", -2, -30)
	self.GatherSteps:SetPoint("BOTTOMRIGHT")
	self.GatherSteps:Hide()

	SR:RegisterCallback("SKILL_CHANGED", function()
		if frame:IsVisible() then
			self:Refresh()
		end
	end)
	local bagsChanged = Util.Debounce(1, function()
		if frame:IsVisible() then
			self:Refresh()
		end
	end)
	for _, event in ipairs(SR.Game.events.bagsChanged) do
		SR:RegisterEvent(event, bagsChanged)
	end
end

---------------------------------------------------------------------------
-- Kept routes and swaps (SilkRoadCharDB.guideRoutes)
---------------------------------------------------------------------------

-- What's saved for the profession shown, or nil. create: makes it if missing.
function Page:SavedRoute(create)
	local routes = SR.DB.char.guideRoutes
	if create and self.skillLine and not routes[self.skillLine] then
		routes[self.skillLine] = {}
	end
	return routes[self.skillLine]
end

function Page:IsKept()
	local saved = self:SavedRoute()
	return saved ~= nil and saved.kept ~= nil
end

-- "mode", "availability" or "resale": the kept route's, else the setting.
function Page:Option(name)
	local saved = self:SavedRoute()
	return saved and saved.kept and saved.basis and saved.basis[name] or SR.DB.settings.guide[name]
end

-- Where results are sold. The profitable mode needs somewhere to sell them.
function Page:Resale()
	local resale = self:Option("resale")
	if resale == "none" and self:Option("mode") == "profitable" then
		return "best"
	end
	return resale
end

-- The specialization to plan with: the kept route's, else the character's choice.
function Page:Specialization()
	local saved = self:SavedRoute()
	local key = saved and saved.kept and saved.basis and saved.basis.specialization
	if not key then
		return SR.Recipes:GetSpecialization(self.skillLine)
	end
	for _, spec in ipairs(SR.Recipes:GetSpecializations(self.skillLine)) do
		if spec.key == key then
			return spec
		end
	end
end

-- Changes one of the choices a plan is made with. It replaces a kept route, so
-- that asks first; the new route is kept instead.
function Page:ChangeOption(name, value)
	local skillLine = self.skillLine
	local function Set()
		if name == "specialization" then
			SR.Recipes:SetSpecialization(skillLine, value)
		else
			SR.DB.settings.guide[name] = value
		end
	end
	if not self:IsKept() then
		Set()
		self:Refresh()
		return
	end
	local spec = self:Specialization()
	local current = name == "specialization" and (spec and spec.key or "none")
		or name == "resale" and self:Resale() or self:Option(name)
	if value == current then
		return
	end
	Widgets.Confirm(L.GUIDE_KEEP_CHANGE_CONFIRM, function()
		if self.skillLine ~= skillLine or not self:IsKept() then
			return -- another profession is shown by now
		end
		-- The other choices stay as they were shown.
		for _, key in ipairs(BASIS_SETTINGS) do
			SR.DB.settings.guide[key] = self:Option(key)
		end
		local own = SR.Recipes:GetSpecialization(skillLine)
		if own ~= spec then
			SR.Recipes:SetSpecialization(skillLine, spec and spec.key or "none")
		end
		Set()
		self:SetKept(false)
		self:SetKept(true)
	end)
	self:Refresh() -- the dropdown shows the choice that still holds
end

-- Keeps the route shown, or forgets it and plans again.
function Page:SetKept(keep)
	local saved = self:SavedRoute(true)
	if keep and self.plan and self.planOptions then
		local spec = self:Specialization()
		local basis = { specialization = spec and spec.key or "none" }
		for _, key in ipairs(BASIS_SETTINGS) do
			basis[key] = SR.DB.settings.guide[key]
		end
		saved.kept = SR.Planner:RouteToKeep(self.skillLine, self.plan, nil, self.planOptions)
		saved.basis = basis
	else
		saved.kept, saved.basis = nil, nil
	end
	self:Refresh()
end

function Page:SetSwaps(swaps)
	self:SavedRoute(true).swaps = swaps and #swaps > 0 and swaps or nil
	self:Refresh()
end

function Page:UndoSwap(swap)
	local saved, left = self:SavedRoute(), {}
	for _, other in ipairs(saved and saved.swaps or {}) do
		if other.recipeID ~= swap.recipeID or other.from ~= swap.from or other.to ~= swap.to then
			left[#left + 1] = other
		end
	end
	self:SetSwaps(left)
end

-- "Linen Belt: 1g 20s (+45s), up to 118"
local function AlternativeLabel(alternative, step)
	local cost = alternative.cost
	local text = cost == nil and L["no price"]
		or cost < 0 and L["earns %s"]:format(Util.FormatMoney(-cost)) or Util.FormatMoney(cost)
	local difference = alternative.difference
	if difference then
		local dearer = difference >= 0
		text = ("%s (%s%s)"):format(text, Util.ColorText(dearer and "+" or "-", dearer and COLORS.gap or COLORS.gain),
			Util.FormatMoney(math.abs(difference)))
	end
	text = ("%s: %s"):format(alternative.recipe.name, text)
	if alternative.to < step.to then
		text = text .. ", " .. L["up to %d"]:format(alternative.to)
	end
	return text
end

function Page:ShowAlternatives(step, owner)
	local skillLine = self.skillLine
	local alternatives = SR.Planner:Alternatives(skillLine, step, self.planOptions, self.plan)
	if #alternatives == 0 then
		SR:Print(L["No other recipe you allow gives points at skill %d."]:format(step.from))
		return
	end
	local options = {}
	for index, alternative in ipairs(alternatives) do
		options[index] = { label = AlternativeLabel(alternative, step), alternative = alternative }
	end
	SR.Game.ShowMenu(owner, L["Use another recipe"], options, function(option)
		if self.skillLine == skillLine then
			local saved, chosen = self:SavedRoute(), option.alternative
			self:SetSwaps(SR.Planner.AddSwap(saved and saved.swaps,
				{ recipeID = chosen.recipe.id, from = chosen.from, to = chosen.to }))
		end
	end)
end

-- What a step's menu has besides the recipe's own options.
function Page:SwapMenuOptions(step, owner)
	local options = { { label = L["Use another recipe..."], onPick = function() self:ShowAlternatives(step, owner) end } }
	if step.swap then
		options[2] = { label = L["Back to the suggested recipe"], onPick = function() self:UndoSwap(step.swap) end }
	end
	return options
end

-- The notice under the plan's summary, which pushes the steps down.
function Page:SetRouteNotice(text)
	local shown = text ~= ""
	self.RouteNotice:SetText(text)
	self.RouteNotice:SetShown(shown)
	self.Steps:ClearAllPoints()
	if shown then
		self.Steps:SetPoint("TOPLEFT", self.RouteNotice, "BOTTOMLEFT", -2, -6)
	else
		self.Steps:SetPoint("TOPLEFT", self.KeepCheck, "BOTTOMLEFT", 2, -4)
	end
	self.Steps:SetPoint("BOTTOMRIGHT", self.Shopping, "TOPRIGHT", 0, 12)
end

-- Choices that can't be used any more, and what a new route would save.
local function RouteNoticeText(plan)
	local lines = {}
	for _, change in ipairs(plan.changes) do
		local recipe = SR.Recipes:GetRecipe(change.recipeID)
		local name = recipe and recipe.name or SR.Game.GetSpellName(change.recipeID) or ("#" .. change.recipeID)
		local text = change.swap and L["Your swap to %s can't be used for skill %d to %d: planned again."]
			or L["Your kept step %s can't be used for skill %d to %d: planned again."]
		lines[#lines + 1] = Util.ColorText(text:format(name, change.from, change.to), COLORS.gap)
	end
	if plan.saving then
		-- "About": no coppers once it's gold.
		local saving = plan.saving >= 10000 and math.floor(plan.saving / 100 + 0.5) * 100 or plan.saving
		lines[#lines + 1] = L["A new route would save about %s."]:format(Util.FormatMoney(saving))
	end
	return table.concat(lines, "\n")
end

-- Keeps the plan's steps for points the kept route doesn't have yet (a higher
-- target), and shows the state of kept routes and swaps.
function Page:RefreshRoute(plan)
	local saved = self:SavedRoute()
	if saved and saved.kept then
		saved.kept = SR.Planner:RouteToKeep(self.skillLine, plan, saved.kept, self.planOptions)
	end
	local swapped = false
	for _, swap in ipairs(saved and saved.swaps or {}) do
		swapped = swapped or (swap.to > plan.from and swap.from < plan.to)
	end
	self.UndoSwapsButton:SetShown(swapped)
	self.KeepCheck:Refresh()
	self:SetRouteNotice(RouteNoticeText(plan))
end

function Page:CurrentProfession()
	local professions = SR.Recipes:GetProfessions()
	local wanted = self.skillLine or SR.DB.settings.guide.profession
	local firstLearned
	for _, profession in ipairs(professions) do
		if profession.id == wanted then
			return profession
		end
		firstLearned = firstLearned or (profession.learned and profession)
	end
	return firstLearned or professions[1]
end

function Page:BuildStepRows(plan, skill)
	local currentIndex = skill and SR.Planner.CurrentStep(plan, skill)
	local rows = {}
	for index, step in ipairs(plan.steps) do
		local row = { step = step, from = step.from, crafts = step.crafts or "-", cost = step.cost }
		row.skillText = ("%d - %d"):format(step.from, step.to)
		if step.gap then
			row.name = L["No recipe for these points"]
			row.nameText = Util.ColorText(row.name, COLORS.gap)
		else
			local recipe = step.recipe
			local display = recipe.product and Util.GetItemDisplay(recipe.product)
			row.itemID = recipe.product
			row.icon = display and display.icon or recipe.icon
			row.name = recipe.name
			row.nameText = Util.ColorByQuality(recipe.name, display and display.quality)
		end
		if index == currentIndex then
			row.current = true
			row.skillText = Util.ColorText("> " .. row.skillText, COLORS.current)
			row.nameText = Util.ColorText(row.name, COLORS.current)
		elseif skill and step.to <= skill then
			row.skillText = Util.ColorText(row.skillText, COLORS.done)
			row.nameText = Util.ColorText(row.name, COLORS.done)
		end
		if step.swap then
			row.nameText = row.nameText .. " " .. Util.ColorText(L["(swapped)"], COLORS.swap)
		end
		if step.recipe and SR.Recipes:IsTracked(step.recipe) then
			row.nameText = row.nameText .. " " .. Util.ColorText(L["(tracked)"], COLORS.done)
		end
		row.learnText = LearnText(step, plan.mode == "static")
		rows[#rows + 1] = row
	end
	return rows, currentIndex
end

function Page:BuildShoppingRows(plan)
	local rows = {}
	for _, entry in ipairs(plan.shopping) do
		local display = Util.GetItemDisplay(entry.itemID)
		rows[#rows + 1] = {
			itemID = entry.itemID, name = display.name, icon = display.icon, quality = display.quality,
			need = entry.need, have = entry.have, buy = entry.buy, unitCost = entry.unitCost,
			total = entry.total, sourceText = SOURCE_TAGS[entry.source] or "-",
			supplyWarning = entry.source == "auction" and entry.buy > 0
				and SR.Prices:DescribeSupply(entry.itemID, entry.buy) or nil,
		}
	end
	return rows
end

-- "Train <rank>" rows: every rank between the plan's start and target that
-- the character hasn't trained yet (its current cap is profession.maxRank).
-- Sorted just before the steps at the skill where it can be learned. A skill
-- exactly at the cap still needs the row: that's when the trainer teaches it.
--
-- Ranks with special training (SR.ContentData.training, through Sources) say
-- so: a book, a quest, only some trainers, a character level.
local function TrainingTexts(requirement)
	if requirement.book then
		local book = Util.GetItemDisplay(requirement.book).name
		return L["Book: %s"]:format(book), L.TRAINING_BOOK_NOTE:format(book)
	elseif requirement.quests then
		local quest = requirement.quest or "?"
		return L["Quest: %s"]:format(quest), L.TRAINING_QUEST_NOTE:format(quest)
	elseif requirement.trainers then
		local names = table.concat(requirement.trainers, ", ")
		if requirement.where then
			names = names .. " (" .. requirement.where .. ")"
		end
		local text = L["Trainer: %s"]:format(requirement.trainers[1])
		if #requirement.trainers > 1 then
			text = text .. " " .. L["(+%d)"]:format(#requirement.trainers - 1)
		end
		return text, L.TRAINING_TRAINERS_NOTE:format(names)
	end
	return L["Trainer"], nil
end

-- One training row. notes: the lines that explain it; requirement: the
-- content data entry (level, items, sources to show), or nil.
local function TrainingRow(skillLine, name, learnAt, from, notes, learnText, requirement, findable)
	local tooLow = requirement and requirement.level and (UnitLevel("player") or 0) < requirement.level
	if requirement and requirement.level then
		local text = L["Requires character level %d."]:format(requirement.level)
		notes[#notes + 1] = tooLow and Util.ColorText(text, COLORS.gap) or text
	end
	local learnLabel = Util.ColorText(learnText, tooLow and COLORS.gap or COLORS.train)
	local label = Util.ColorText(name, COLORS.train)
	return {
		step = { milestone = true, zoneIDs = {}, requirement = requirement, skillLine = skillLine, findable = findable },
		from = math.max(learnAt, from) - 0.01, name = name, note = table.concat(notes, " "),
		skillText = Util.ColorText(tostring(learnAt), COLORS.train), nameText = label, targets = label,
		zones = learnLabel, crafts = "", learnText = learnLabel, cost = nil,
	}
end

function Page:MilestoneRows(profession, from, to, specialization)
	local ranks = SR.GatheringData and SR.GatheringData.ranks or {}
	local rows = {}
	for _, rank in ipairs(ranks) do
		local trained = profession.learned and (profession.maxRank or 0) > rank.cap
		if not trained and rank.cap >= from and rank.cap < to then
			local requirement = SR.Sources:GetTrainingRequirement(profession.id, rank.name)
			local learnAt = requirement and requirement.skill or rank.learnAt
			local notes = {}
			if learnAt < rank.cap then
				notes[1] = L["Learnable at skill %d; needed to go past %d."]:format(learnAt, rank.cap)
			elseif requirement and requirement.quests then
				notes[1] = L["Available once your skill reaches %d; needed to go past it."]:format(rank.cap)
			else
				notes[1] = L["The trainer teaches it once your skill reaches %d; needed to go past it."]:format(rank.cap)
			end
			local learnText, special = TrainingTexts(requirement or {})
			notes[#notes + 1] = special
			if rank.cap == 75 then
				notes[#notes + 1] = L.TRAINER_STARTING_ZONE_NOTE
			end
			local name = L["Train %s %s"]:format(RANK_NAMES[rank.name] or rank.name, profession.name)
			rows[#rows + 1] = TrainingRow(profession.id, name, learnAt, from, notes, learnText, requirement, special ~= nil)
		end
	end
	-- The specialization chosen for the plan, until the character has it.
	local spec = specialization
	if spec and spec.skill < to and not SR.Game.IsSpellKnown(spec.spell) then
		local notes = { L.SPECIALIZATION_NOTE:format(spec.skill, spec.quest) }
		if spec.before then
			notes[#notes + 1] = L["Before it: the quest chain that starts with %s."]:format(spec.before.quest)
		end
		notes[#notes + 1] = L.SPECIALIZATION_PERMANENT_NOTE
		rows[#rows + 1] = TrainingRow(profession.id, L["Specialization: %s"]:format(spec.displayName), spec.skill, from,
			notes, L["Quest: %s"]:format(spec.quest), spec, true)
	end
	return rows
end

-- One zone: straight to the map. Several: pick one from a small menu.
function Page:ShowStepOnMap(step, owner)
	local zoneIDs = step.zoneIDs or {}
	if #zoneIDs == 1 then
		SR.Gathering:ShowOnMap(step, zoneIDs[1])
	elseif #zoneIDs > 1 then
		local options = {}
		for index, mapID in ipairs(zoneIDs) do
			options[index] = { label = step.zones[index], mapID = mapID }
		end
		SR.Game.ShowMenu(owner, L["Show on the map"], options, function(option)
			SR.Gathering:ShowOnMap(step, option.mapID)
		end)
	end
end

-- Crafting and gathering professions show different controls and tables.
function Page:SetMode(gathering)
	-- A static route doesn't depend on what recipes may be used.
	local static = self:Option("mode") == "static"
	self.ModeDropdown:SetShown(not gathering)
	self.AvailabilityDropdown:SetShown(not gathering and not static)
	self.ResaleDropdown:SetShown(not gathering)
	self.ResaleDropdown:ClearAllPoints()
	self.ResaleDropdown:SetPoint("LEFT", static and self.ModeDropdown or self.AvailabilityDropdown, "RIGHT", 10, 0)
	self.SpecDropdown:SetShown(not gathering and not static and #SR.Recipes:GetSpecializations(self.skillLine) > 0)
	self.Steps:SetShown(not gathering)
	self.Shopping:SetShown(not gathering)
	self.GatherSteps:SetShown(gathering)
	self.KeepCheck:SetShown(not gathering)
	self.Status:ClearAllPoints()
	if gathering then
		self.UndoSwapsButton:Hide()
		self.RouteNotice:Hide()
		self.Status:SetPoint("TOPLEFT", self.SkillLabel, "BOTTOMLEFT", 0, -10)
	else
		self.Status:SetPoint("LEFT", self.KeepCheck.Text, "RIGHT", 16, 0)
		self.Status:SetPoint("RIGHT", self.UndoSwapsButton, "LEFT", -8, 0)
	end
end

function Page:RefreshGathering(profession, kind)
	local settings = SR.DB.settings.guide
	local skill = profession.learned and profession.rank or nil
	local from = skill or 1
	local maxSkill = SR.Gathering:MaxSkill()
	local target = settings.target or maxSkill
	target = math.min(math.max(target, from + 1), math.max(maxSkill, from + 1))

	local plan = SR.Gathering:Plan(kind, from, target)
	self.plan = plan
	local currentIndex
	local rows = {}
	for index, step in ipairs(plan.steps) do
		local isCurrent = skill and skill >= step.from and skill < step.to
		if isCurrent then
			currentIndex = index
		end
		local skillText = ("%d - %d"):format(step.from, step.to)
		local targets = table.concat(step.targets, ", ")
		local zones = #step.zones > 0 and table.concat(step.zones, ", ") or Util.ColorText(L["unknown"], COLORS.done)
		if isCurrent then
			skillText = Util.ColorText("> " .. skillText, COLORS.current)
			targets = Util.ColorText(targets, COLORS.current)
		elseif skill and step.to <= skill then
			skillText = Util.ColorText(skillText, COLORS.done)
			targets = Util.ColorText(targets, COLORS.done)
		end
		rows[#rows + 1] = { step = step, from = step.from, skillText = skillText, targets = targets, zones = zones, note = step.note }
	end
	for _, milestone in ipairs(self:MilestoneRows(profession, from, target)) do
		rows[#rows + 1] = milestone
	end
	self.GatherSteps:SetRows(rows)

	self.SkillLabel:SetText(L["Skill %d, plan up to"]:format(from))
	self.TargetInput:SetText(tostring(target))
	if plan.hasNodeData then
		self.Summary:SetText(L["%d steps"]:format(#plan.steps))
	else
		self.Summary:SetText(L["%d steps"]:format(#plan.steps) .. "  " .. Util.ColorText(L.GATHER_NO_NODE_DATA, COLORS.done))
	end
	if not profession.learned then
		self.Status:SetText(Util.ColorText(L["You don't have this profession; the plan starts at skill 1."], COLORS.gap))
	elseif currentIndex then
		self.Status:SetText(L["You're on step %d of %d."]:format(currentIndex, #plan.steps))
	else
		self.Status:SetText(L["You've reached the target."])
	end
	self.ProfessionDropdown:Refresh()
end

function Page:Refresh()
	local profession = self:CurrentProfession()
	if not profession then
		return
	end
	local settings = SR.DB.settings.guide
	self.skillLine = profession.id
	local saved = self:SavedRoute()
	if saved and saved.skill and not profession.learned then
		SR.DB.char.guideRoutes[profession.id], saved = nil, nil -- the profession was dropped
	elseif saved and profession.learned then
		saved.skill = math.max(saved.skill or 0, profession.rank or 0)
	end

	local gatheringKind = SR.Gathering:KindOf(profession.id)
	self:SetMode(gatheringKind ~= nil)
	if gatheringKind then
		self:RefreshGathering(profession, gatheringKind)
		return
	end

	local maxSkill = SR.Planner:MaxSkill(profession.id)
	local skill = profession.learned and profession.rank or nil
	local from = skill or 1
	local target = settings.target or maxSkill
	target = math.min(math.max(target, from + 1), math.max(maxSkill, from + 1))

	local specialization = self:Specialization()
	self.planOptions = {
		from = from, to = target, availability = self:Option("availability"), resale = self:Resale(), mode = self:Option("mode"),
		specialization = specialization and specialization.spell,
		fixed = saved and saved.kept, swaps = saved and saved.swaps,
	}
	local plan = SR.Planner:Plan(profession.id, self.planOptions)
	self.plan = plan
	SR.Planner.current = plan -- its materials are the first whose offers are read (Core/AuctionOffers.lua)
	self.SpecDropdown:Refresh()
	self:RefreshRoute(plan)

	local rows, currentIndex = self:BuildStepRows(plan, skill)
	for _, milestone in ipairs(self:MilestoneRows(profession, from, target, specialization)) do
		rows[#rows + 1] = milestone
	end
	self.Steps:SetRows(rows)
	self.Shopping:SetRows(self:BuildShoppingRows(plan))

	self.SkillLabel:SetText(L["Skill %d, plan up to"]:format(from))
	self.TargetInput:SetText(tostring(target))
	local craftSteps = 0
	for _, step in ipairs(plan.steps) do
		if not step.gap then
			craftSteps = craftSteps + 1
		end
	end
	local summary = L["%d steps · materials %s · learning %s"]:format(craftSteps,
		FormatNetCost(plan.totalCost), Util.FormatMoney(plan.learningCost))
	if plan.unpriced then
		summary = summary .. " " .. Util.ColorText(L["(some materials have no price)"], COLORS.gap)
	end
	self.Summary:SetText(summary)

	if not profession.learned then
		self.Status:SetText(Util.ColorText(L["You don't have this profession; the plan starts at skill 1."], COLORS.gap))
	elseif plan.gaps > 0 then
		local text = plan.mode == "static" and L["The guide has no recipe for %d points."]
			or L["%d points have no usable recipe with this availability."]
		self.Status:SetText(Util.ColorText(text:format(plan.gaps), COLORS.gap))
	elseif currentIndex then
		self.Status:SetText(L["You're on step %d of %d."]:format(currentIndex, #plan.steps))
	else
		self.Status:SetText(L["You've reached the target."])
	end
	if plan.mode == "static" then
		self.Status:SetText(self.Status:GetText() .. "  "
			.. Util.ColorText(L["Crafting order from wow-professions.com."], COLORS.done))
	end

	self.ProfessionDropdown:Refresh()
	self.ModeDropdown:Refresh()
	self.AvailabilityDropdown:Refresh()
	self.ResaleDropdown:Refresh()
end
