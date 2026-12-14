--[[ SilkRoad - UI/SourcePopup.lua
	The window that opens from a recipe's "Obtained at" cell: every vendor,
	creature, quest or container that gives the recipe, with its zone and
	coordinates. It also shows where to farm an item (SourcePopup:ShowItem,
	from SR.Farming) and, for the Leveling Guide, where to train a rank.

	Beside the list, a small map of the selected row's zone (UI/MapView.lua)
	shows where it is: a creature's or object's spawn points, a gathering
	node's nodes (GatherMate2), with a dot for each camp (where they're
	together) and the largest one where the waypoint goes; the line under it
	names the camps (their subzones, from SR.Places).
	Clicking a row selects it; Set waypoint marks that dot (TomTom when
	installed, otherwise the game's own map pin). Clicking a recipe that
	makes the item shows where to learn it instead.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

local SourcePopup = SR:NewComponent("SourcePopup")

local MARKED_CAMPS = 3 -- camps with their own dot, the ones the caption names

local FRAME_NAME = "SilkRoadSourceFrame"
local MAP_WIDTH, MAP_HEIGHT = 312, 208
local KIND_LABELS = {
	vendor = L["Vendor"], drop = L["Drop"], quest = L["Quest"], container = L["Container"],
	trainer = L["Trainer"], auto = L["Profession"], item = L["Recipe item"],
	humanoids = L["Drop"], dropzone = L["Drop"], craft = L["Craft"],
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
	elseif source.points and #source.points > 1 then
		GameTooltip:AddLine(L["%d spawn points in this zone."]:format(#source.points), 0.8, 0.8, 0.8)
	end
	if source.creatures then
		GameTooltip:AddLine(table.concat(source.creatures, ", "), 1, 1, 1, true)
	end
	if source.kind == "craft" then
		GameTooltip:AddLine(L["Click to see where to get this recipe."], 0.4, 0.75, 1)
	elseif SR.Sources:GetMapID(source) then
		GameTooltip:AddLine(L["Click to show it on the map."], 0.4, 0.75, 1)
	end
	GameTooltip:Show()
end

-- The line under the map: where the camps are, what the dots are, or why
-- there are none.
local function CampsText(source, places)
	local camps = source.camps
	local named = {}
	for _, camp in ipairs(camps) do
		if camp.place then
			named[#named + 1] = L["%s (%d)"]:format(camp.place, camp.count)
		end
	end
	if #camps == 1 then
		return (source.kind == "node" and L["%d nodes, all in one camp: %s."] or L["%d spawns, all in one camp: %s."])
			:format(places, camps[1].place or "?")
	end
	local text = (source.kind == "node" and L["%d nodes in %d camps: %s."] or L["%d spawns in %d camps: %s."])
		:format(places, #camps, table.concat(named, ", "))
	return text .. " " .. L["The large dot is the biggest camp."]
end

local function MapCaption(source, pins)
	if pins > 1 and source.camps then
		return CampsText(source, pins)
	elseif pins > 1 then
		return source.kind == "node" and L["%d nodes; the large dot is where they're densest."]:format(pins)
			or L["%d places; the large dot is where the waypoint goes."]:format(pins)
	elseif pins == 1 then
		return L["At %.1f, %.1f."]:format(source.x or 0, source.y or 0)
	elseif source.kind == "node" then
		return L.MAP_NEEDS_GATHERMATE
	elseif source.kind == "skinning" or source.kind == "humanoids" then
		return L["Anywhere in the zone: look for creatures of those levels."]
	end
	return L["Somewhere in this zone."]
end

-- Shows the selected source on the map beside the list.
function SourcePopup:ShowLocation(source)
	local panel = self.frame.MapPanel
	self.selected = source
	panel.Zone:SetText(source and source.zone or "")
	panel.Waypoint:SetEnabled(source ~= nil and SR.Sources:CanWaypoint(source))
	local mapID = source and SR.Sources:GetMapID(source)
	if not mapID then
		panel.Map:Clear(L["No location known."])
		panel.Caption:SetText("")
		return
	end
	if not panel.Map:SetMap(mapID) then
		panel.Caption:SetText("")
		return
	end
	-- The waypoint and the named camps first, so the map's dot limit never
	-- drops them; draw layers keep them on top.
	local pins = {}
	if source.x and source.y then
		pins[#pins + 1] = { source.x / 100, source.y / 100, main = true }
	end
	for i, camp in ipairs(source.camps or {}) do
		if i > 1 and i <= MARKED_CAMPS and camp.count > 1 then
			pins[#pins + 1] = { camp.x / 100, camp.y / 100, camp = true }
		end
	end
	for _, point in ipairs(source.points or {}) do
		pins[#pins + 1] = { point[1] / 100, point[2] / 100 }
	end
	local shown = panel.Map:SetPins(pins)
	-- Camp and main dots repeat some of the points; count places, not dots.
	local places = #(source.points or {})
	if places == 0 and shown > 0 then
		places = 1
	end
	panel.Caption:SetText(MapCaption(source, places))
end

function SourcePopup:Select(row)
	self.frame.Table:SetSelected(function(other) return other == row end)
	self.frame.Table:Refresh(true)
	self:ShowLocation(row and row.source)
end

function SourcePopup:Create()
	local frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(frame)
	Widgets.DressWindow(frame)
	frame:SetSize(960, 400)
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
	frame.Inset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(MAP_WIDTH + 22), 26)
	Widgets.DressInset(frame.Inset)

	-- The selected row's zone, on a small map of its own.
	local panel = CreateFrame("Frame", nil, frame)
	panel:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -72)
	panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 26)
	panel:SetWidth(MAP_WIDTH)
	frame.MapPanel = panel
	panel.Zone = Widgets.CreateLabel(panel, "", "GameFontNormal")
	panel.Zone:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	panel.Zone:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
	panel.Map = Widgets.CreateMapView(panel, MAP_WIDTH, MAP_HEIGHT)
	panel.Map:SetPoint("TOPLEFT", panel.Zone, "BOTTOMLEFT", 0, -6)
	panel.Caption = Widgets.CreateLabel(panel, "", "GameFontHighlightSmall")
	panel.Caption:SetPoint("TOPLEFT", panel.Map, "BOTTOMLEFT", 0, -6)
	panel.Caption:SetPoint("TOPRIGHT", panel.Map, "BOTTOMRIGHT", 0, -6)
	panel.Caption:SetWordWrap(true)
	panel.Waypoint = Widgets.CreateButton(panel, L["Set waypoint"], 140, function()
		if self.selected then
			SR.Sources:SetWaypoint(self.selected)
		end
	end)
	panel.Waypoint:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 4)
	Widgets.AttachTooltip(panel.Waypoint, L["Set waypoint"], L.SET_WAYPOINT_TOOLTIP)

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
			if row.source.kind == "craft" then
				self:Show(row.source.recipe)
			else
				self:Select(row)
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
-- top. footer: the hint at the bottom (default: click a row for its map).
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
	-- Start on the first row with a map, so the map isn't empty.
	local first = rows[1]
	for _, row in ipairs(rows) do
		if SR.Sources:GetMapID(row.source) then
			first = row
			break
		end
	end
	self:Select(first)

	if needsQuestie then
		frame.Footer:SetText(L.NO_QUESTIE_HINT)
	else
		frame.Footer:SetText(footer or L.SOURCES_FOOTER)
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
