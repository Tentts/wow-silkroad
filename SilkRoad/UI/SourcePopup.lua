--[[ SilkRoad - UI/SourcePopup.lua
	The window that opens from a recipe's "Obtained at" cell: every vendor,
	creature, quest or container that gives the recipe, with its zone and
	coordinates. Clicking one sets a waypoint (TomTom when installed,
	otherwise the game's own map pin).

	It also shows where to farm an item (SourcePopup:ShowItem, from
	SR.Farming): clicking a gathering zone opens the map there, with a
	waypoint where its nodes are densest, and clicking a recipe that makes
	the item shows where to learn it.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local SourcePopup = SR:NewComponent("SourcePopup")

local FRAME_NAME = "SilkRoadSourceFrame"
local KIND_LABELS = {
	vendor = L["Vendor"], drop = L["Drop"], quest = L["Quest"], container = L["Container"],
	trainer = L["Trainer"], auto = L["Profession"], item = L["Recipe item"],
	humanoids = L["Drop"], craft = L["Craft"],
}

local function Location(source)
	if source.location then
		return source.location
	end
	if not source.zone then
		return source.kind == "trainer" and not source.name and L["Any profession trainer"] or ""
	end
	if source.x and source.y then
		return ("%s (%.1f, %.1f)"):format(source.zone, source.x, source.y)
	end
	return source.zone
end

local function ShowSourceTooltip(rowFrame, row)
	local source = row.source
	GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
	GameTooltip:SetText(source.name or KIND_LABELS[source.kind], 1, 1, 1)
	if source.detail then
		GameTooltip:AddLine("<" .. source.detail .. ">", 0.8, 0.8, 0.8)
	end
	if source.zone then
		GameTooltip:AddLine(Location(source), 1, 0.82, 0)
	end
	if source.hostile then
		GameTooltip:AddLine(L["Belongs to the other faction."], 1, 0.25, 0.25)
	end
	if source.note then
		local color = source.noteColor or { 0.8, 0.8, 0.8 }
		GameTooltip:AddLine(source.note, color[1], color[2], color[3], true)
	end
	if source.secondary then
		GameTooltip:AddLine(L["Only some nodes give it."], 0.8, 0.8, 0.8)
	end
	if source.nodes then
		GameTooltip:AddLine(L["%d nodes in this zone (GatherMate2)."]:format(source.nodes), 0.8, 0.8, 0.8)
	end
	if source.kind == "craft" then
		GameTooltip:AddLine(L["Click to see where to get this recipe."], 0.4, 0.75, 1)
	elseif source.mapID then
		GameTooltip:AddLine(source.x and L["Click to show it on the map, with a waypoint."]
			or L["Click to show it on the map."], 0.4, 0.75, 1)
	elseif SR.Sources:CanWaypoint(source) then
		GameTooltip:AddLine(L["Click to set a waypoint."], 0.4, 0.75, 1)
	end
	GameTooltip:Show()
end

function SourcePopup:Create()
	local frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(frame)
	frame:SetSize(620, 360)
	frame:SetFrameStrata("DIALOG")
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
	end)
	frame:Hide()
	tinsert(UISpecialFrames, FRAME_NAME)

	frame.Info = Widgets.CreateLabel(frame, "", "GameFontHighlight")
	frame.Info:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -32)
	frame.Info:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -32)
	frame.Info:SetSpacing(2)

	frame.Inset:ClearAllPoints()
	frame.Inset:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -72)
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26)

	frame.Table = Widgets.CreateDataTable(frame.Inset, {
		columns = {
			{ key = "kindLabel", title = L["Source"], width = 90 },
			{ key = "name", title = L["Name"] },
			{ key = "location", title = L["Location"], width = 220 },
		},
		emptyTitle = L["No sources known"],
		emptyBody = L.NO_QUESTIE_HINT,
		onRowEnter = ShowSourceTooltip,
		onRowClick = function(row)
			local source = row.source
			if source.kind == "craft" then
				self:Show(source.recipe)
			elseif source.mapID then
				SR.Farming:ShowOnMap(source)
			elseif SR.Sources:CanWaypoint(source) then
				SR.Sources:SetWaypoint(source)
			end
		end,
	})
	frame.Table:SetPoint("TOPLEFT", 8, -8)
	frame.Table:SetPoint("BOTTOMRIGHT", -8, 8)

	frame.Footer = Widgets.CreateLabel(frame, "", "GameFontDisableSmall")
	frame.Footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 8)
	frame.Footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 8)

	self.frame = frame
	return frame
end

local function InfoText(recipe, sources)
	local lines = {}
	if recipe.recipeItem then
		local item = Util.GetItemDisplay(recipe.recipeItem)
		lines[#lines + 1] = L["Taught by %s"]:format(Util.ColorByQuality(item.name, item.quality))
	elseif sources[1].kind == "auto" then
		lines[#lines + 1] = L.SOURCE_AUTO_HINT
	elseif sources[1].name then
		lines[#lines + 1] = L.SOURCE_TRAINERS_HINT
	else
		lines[#lines + 1] = L.SOURCE_TRAINER_HINT
	end
	if recipe.learn then
		lines[#lines + 1] = (recipe.learnExact and L["Requires skill %d."] or L["Requires about skill %d (trainer requirements aren't in the game data)."]):format(recipe.learn)
	end
	return table.concat(lines, "\n")
end

function SourcePopup:Show(recipe)
	local sources = SR.Sources:GetRecipeSources(recipe)
	self:ShowSources(recipe.name, InfoText(recipe, sources), sources,
		not SR.Sources:HasQuestie() and recipe.recipeItem ~= nil)
end

-- Where to farm an item (SR.Farming), with what buying it would take on top.
function SourcePopup:ShowItem(itemID)
	local item = Util.GetItemDisplay(itemID)
	self:ShowSources(L["Where to farm %s"]:format(item.name or ("#" .. itemID)), SR.Farming:Describe(itemID),
		SR.Farming:GetSources(itemID), false, SR.Sources:HasQuestie() and L.FARM_FOOTER or L.FARM_NO_QUESTIE)
	self.itemID = itemID
end

-- Any list of sources (from SR.Sources), with a title and a line or two on
-- top. footer: the hint at the bottom (default: click to set a waypoint).
function SourcePopup:ShowSources(title, info, sources, needsQuestie, footer)
	self.itemID = nil
	local frame = self.frame or self:Create()
	frame:SetTitle(title or "?")
	frame.Info:SetText(info or "")

	local rows = {}
	for _, source in ipairs(sources) do
		local name = source.name or KIND_LABELS[source.kind]
		if source.detail then
			name = name .. " |cff999999<" .. source.detail .. ">|r"
		end
		if source.hostile then
			name = Util.ColorText(name, "ffff6060")
		end
		rows[#rows + 1] = {
			source = source, kindLabel = source.label or KIND_LABELS[source.kind] or source.kind,
			name = name, location = Location(source),
		}
	end
	frame.Table:SetRows(rows)

	if needsQuestie then
		frame.Footer:SetText(L.NO_QUESTIE_HINT)
	else
		frame.Footer:SetText(footer or L["Click a source with coordinates to set a waypoint."])
	end

	frame:ClearAllPoints()
	local main = SR.UI.frame
	if main and main:IsShown() then
		frame:SetPoint("TOPLEFT", main, "TOPRIGHT", 4, 0)
	else
		frame:SetPoint("CENTER")
	end
	frame:Show()
end
