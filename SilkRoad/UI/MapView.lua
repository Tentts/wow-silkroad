--[[ SilkRoad - UI/MapView.lua
	A small, static zone map drawn in SilkRoad's own frames (no world map
	window): the zone's map tiles scaled to fit a box, with every painted
	area on top (no fog over what the character hasn't explored), and dots
	for places on it. Used by the sources window to show where the selected
	source is.

	local view = SR.Widgets.CreateMapView(parent, width, height)
	view:SetMap(uiMapID)   draws the zone; false when the game has no map art for it
	view:SetPins(points)   points = { { x, y, main = true|nil, camp = true|nil }, ... },
	                       x and y in 0..1; main points (the waypoint) are drawn largest,
	                       camps (where several are together) a little smaller, both on top
	view:Clear(text)       no map, with a line of text instead

	The tiles are laid out the way the world map does (Blizzard's
	MapCanvasDetailLayerMixin), the painted areas the way it draws explored
	ones (MapExplorationPinMixin); both come from SR.Game (GetMapArt,
	GetMapOverlays).
]]
local _, SR = ...
local L = SR.L
local Widgets = SR.Widgets

local MAX_PINS = 310 -- a zone row's 300 spawns, its camps and the waypoint
local PIN_SIZE = 6
local MAIN_PIN_SIZE = 11
local CAMP_PIN_SIZE = 8
local OVERLAY_TILE = 256
local RING = 2 -- dark edge around each dot, in pixels
local DOT_ATLAS = "CircleMask" -- a white disc; tinted for each kind of dot
local COLORS = { pin = { 1, 0.82, 0 }, camp = { 1, 0.5, 0.1 }, main = { 0.25, 1, 0.35 }, ring = { 0, 0, 0 } }

local MapViewMixin = {}

-- A round dot: the white disc atlas, tinted; a square if the client lacks it
-- (a dot that shows beats a round one that doesn't).
local function CreateDot(canvas, sublevel, color)
	local dot = canvas:CreateTexture(nil, "OVERLAY", nil, sublevel)
	if SR.Game.HasAtlas(DOT_ATLAS) then
		dot:SetAtlas(DOT_ATLAS)
	else
		dot:SetColorTexture(1, 1, 1, 1)
	end
	dot:SetVertexColor(color[1], color[2], color[3], 1)
	return dot
end

function MapViewMixin:HideAll()
	for _, tile in ipairs(self.tiles) do
		tile:Hide()
	end
	for _, texture in ipairs(self.overlayTextures) do
		texture:Hide()
	end
	self:SetPins(nil)
end

-- Overlay textures are cut from power-of-two files: the last column and row
-- use only part of theirs.
local function FileSize(pixels)
	local size = 16
	while size < pixels do
		size = size * 2
	end
	return size
end

-- Every painted area of the zone, over the base tiles.
function MapViewMixin:DrawOverlays(uiMapID, scale)
	local used = 0
	for _, overlay in ipairs(SR.Game.GetMapOverlays(uiMapID)) do
		local width, height, offsetX, offsetY, files = overlay[2], overlay[3], overlay[4], overlay[5], overlay[7]
		local cols, rows = math.ceil(width / OVERLAY_TILE), math.ceil(height / OVERLAY_TILE)
		for row = 1, rows do
			local pixelHeight = row < rows and OVERLAY_TILE or height - OVERLAY_TILE * (rows - 1)
			local fileHeight = row < rows and OVERLAY_TILE or FileSize(pixelHeight)
			for col = 1, cols do
				local file = files[(row - 1) * cols + col]
				if file then
					local pixelWidth = col < cols and OVERLAY_TILE or width - OVERLAY_TILE * (cols - 1)
					local fileWidth = col < cols and OVERLAY_TILE or FileSize(pixelWidth)
					used = used + 1
					local texture = self.overlayTextures[used]
					if not texture then
						texture = self.Canvas:CreateTexture(nil, "ARTWORK", nil, 1)
						self.overlayTextures[used] = texture
					end
					texture:SetSize(pixelWidth * scale, pixelHeight * scale)
					texture:SetTexCoord(0, pixelWidth / fileWidth, 0, pixelHeight / fileHeight)
					texture:ClearAllPoints()
					texture:SetPoint("TOPLEFT", self.Canvas, "TOPLEFT",
						(offsetX + OVERLAY_TILE * (col - 1)) * scale, -(offsetY + OVERLAY_TILE * (row - 1)) * scale)
					texture:SetTexture(file)
					texture:Show()
				end
			end
		end
	end
	self.shownOverlays = used
end

function MapViewMixin:Clear(text)
	self:HideAll()
	self.mapID = nil
	self.Canvas:Hide()
	self.Empty:SetText(text or "")
	self.Empty:Show()
end

function MapViewMixin:SetMap(uiMapID)
	local art = SR.Game.GetMapArt(uiMapID)
	if not art then
		self:Clear(L["No map of this place."])
		return false
	end
	self:HideAll()
	self.mapID = uiMapID
	self.Empty:Hide()

	-- Fit the whole zone in the box, keeping its proportions.
	local scale = math.min(self.boxWidth / art.width, self.boxHeight / art.height)
	local canvas = self.Canvas
	self.canvasWidth, self.canvasHeight = art.width * scale, art.height * scale
	canvas:SetSize(self.canvasWidth, self.canvasHeight)
	canvas:Show()
	local tileWidth, tileHeight = art.tileWidth * scale, art.tileHeight * scale
	for row = 1, art.rows do
		for col = 1, art.cols do
			local index = (row - 1) * art.cols + col
			local tile = self.tiles[index]
			if not tile then
				tile = canvas:CreateTexture(nil, "ARTWORK")
				self.tiles[index] = tile
			end
			tile:SetSize(tileWidth, tileHeight)
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", canvas, "TOPLEFT", (col - 1) * tileWidth, -(row - 1) * tileHeight)
			tile:SetTexture(art.textures[index])
			tile:SetShown(art.textures[index] ~= nil)
		end
	end
	self:DrawOverlays(uiMapID, scale)
	return true
end

local function PlacePin(self, index, point)
	local pin = self.pins[index]
	if not pin then
		pin = { ring = CreateDot(self.Canvas, 0, COLORS.ring), dot = CreateDot(self.Canvas, 1, COLORS.pin) }
		self.pins[index] = pin
	end
	local size = point.main and MAIN_PIN_SIZE or point.camp and CAMP_PIN_SIZE or PIN_SIZE
	local color = point.main and COLORS.main or point.camp and COLORS.camp or COLORS.pin
	-- The size SetMap gave the canvas: its own GetWidth can be 0 until laid out.
	local x, y = point[1] * self.canvasWidth, -point[2] * self.canvasHeight
	pin.dot:SetVertexColor(color[1], color[2], color[3], 1)
	pin.dot:SetSize(size, size)
	pin.ring:SetSize(size + RING * 2, size + RING * 2)
	-- Main points on top of the others.
	pin.dot:SetDrawLayer("OVERLAY", point.main and 5 or point.camp and 3 or 1)
	pin.ring:SetDrawLayer("OVERLAY", point.main and 4 or point.camp and 2 or 0)
	for _, region in ipairs({ pin.ring, pin.dot }) do
		region:ClearAllPoints()
		region:SetPoint("CENTER", self.Canvas, "TOPLEFT", x, y)
		region:Show()
	end
end

function MapViewMixin:SetPins(points)
	local shown = 0
	if self.mapID then
		for _, point in ipairs(points or {}) do
			if shown >= MAX_PINS then
				break
			end
			if point[1] and point[2] and point[1] >= 0 and point[1] <= 1 and point[2] >= 0 and point[2] <= 1 then
				shown = shown + 1
				PlacePin(self, shown, point)
			end
		end
	end
	for index = shown + 1, #self.pins do
		self.pins[index].ring:Hide()
		self.pins[index].dot:Hide()
	end
	self.shownPins = shown
	return shown
end

function Widgets.CreateMapView(parent, width, height)
	local view = CreateFrame("Frame", nil, parent)
	view:SetSize(width, height)
	view.boxWidth, view.boxHeight = width, height

	view.Background = view:CreateTexture(nil, "BACKGROUND")
	view.Background:SetAllPoints()
	view.Background:SetColorTexture(0, 0, 0, 0.45)

	view.Canvas = CreateFrame("Frame", nil, view)
	view.Canvas:SetPoint("CENTER")
	view.Canvas:SetClipsChildren(true) -- edge tiles reach past the map's own size
	view.Canvas:Hide()

	view.Empty = Widgets.CreateLabel(view, "", "GameFontDisable", "CENTER")
	view.Empty:SetPoint("CENTER")
	view.Empty:SetWidth(width - 20)

	view.tiles, view.overlayTextures, view.pins = {}, {}, {}
	view.shownPins, view.shownOverlays = 0, 0
	Mixin(view, MapViewMixin)
	return view
end
