--[[ SilkRoad - UI/Chart.lua
	A small chart of gold over time, one value per point:

		local chart = SR.Widgets.CreateChart(parent)
		chart:SetData(points, "line")  -- a total: a line, its scale fitted to the values
		chart:SetData(points, "bars")  -- gains and losses: bars up and down from zero

	points = { { label = "12/24/26", value = copper, tooltip = function(tooltip) end }, ... },
	oldest first. Any number of points works: one shows as a dot or a bar in the
	middle, none leaves the chart empty (the page explains why).

	Hovering anywhere over the chart picks the nearest point. Colours were
	checked for colour-blind readers, and losses also point down.
]]
local _, SR = ...
local Util = SR.Util
local Widgets = SR.Widgets

local AXIS_WIDTH = 78   -- the amounts on the left
local LABEL_HEIGHT = 18 -- the dates under the plot
local PADDING = 10
local MAX_BAR_WIDTH = 24
local BAR_GAP = 2
local MAX_MARKERS = 31  -- more points than this: the line alone
local MARKER_SIZE = 7
local LABEL_SPACE = 90  -- least room for a date
local MARKER_ATLAS = "CircleMask"
local COLORS = {
	line = { 1, 0.82, 0 },
	gain = { 0.098, 0.620, 0.439 },
	loss = { 0.902, 0.404, 0.404 },
}

local ChartMixin = {}

function Widgets.CreateChart(parent)
	local chart = CreateFrame("Frame", nil, parent)
	Mixin(chart, ChartMixin)
	chart:Init()
	return chart
end

function ChartMixin:Init()
	self.points, self.kind = {}, "line"
	self.lines, self.bars, self.markers = {}, {}, {}
	self.gridLines, self.gridLabels, self.dateLabels = {}, {}, {}

	local plot = CreateFrame("Frame", nil, self)
	plot:SetPoint("TOPLEFT", AXIS_WIDTH, -PADDING)
	plot:SetPoint("BOTTOMRIGHT", -PADDING, LABEL_HEIGHT + PADDING)
	self.Plot = plot

	self.Cursor = plot:CreateTexture(nil, "BACKGROUND")
	self.Cursor:SetColorTexture(1, 1, 1, 0.12)
	self.Cursor:Hide()

	plot:EnableMouse(true)
	plot:SetScript("OnEnter", function()
		plot:SetScript("OnUpdate", function() -- only while the mouse is over it
			local x = GetCursorPosition() / plot:GetEffectiveScale() - plot:GetLeft()
			self:Hover(self:IndexAt(x))
		end)
	end)
	plot:SetScript("OnLeave", function()
		plot:SetScript("OnUpdate", nil)
		self:Hover(nil)
	end)
	self:SetScript("OnSizeChanged", self.Draw)
end

function ChartMixin:SetData(points, kind)
	self.points, self.kind = points, kind
	self:Draw()
end

---------------------------------------------------------------------------
-- Scale
---------------------------------------------------------------------------

-- A round step (1, 2 or 5 times a power of ten) giving about `count` of them.
local function NiceStep(span, count)
	local rough = math.max(1, span / count)
	local power = 10 ^ math.floor(math.log10(rough))
	for _, factor in ipairs({ 1, 2, 5 }) do
		if factor * power >= rough then
			return factor * power
		end
	end
	return 10 * power
end

-- Lowest value, highest value and grid step. Bars always include zero; a
-- line fits its own values, so small changes of a big total show.
local function Scale(points, kind)
	local low, high = math.huge, -math.huge
	for _, point in ipairs(points) do
		low, high = math.min(low, point.value), math.max(high, point.value)
	end
	if kind == "bars" then
		low, high = math.min(low, 0), math.max(high, 0)
	end
	if low == high then -- one point, or a flat line: some room around it
		local room = math.max(100, math.abs(high) * 0.1)
		low, high = kind == "bars" and 0 or math.max(0, low - room), high + room
	end
	local step = NiceStep(high - low, 4)
	return math.floor(low / step) * step, math.ceil(high / step) * step, step
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function HideFrom(pool, first)
	for i = first, #pool do
		pool[i]:Hide()
	end
end

function ChartMixin:Grid(index, y, value)
	local line = self.gridLines[index]
	if not line then
		line = self.Plot:CreateTexture(nil, "BACKGROUND")
		line:SetHeight(1)
		self.gridLines[index] = line
		self.gridLabels[index] = Widgets.CreateLabel(self, "", "GameFontDisableSmall", "RIGHT")
	end
	line:SetColorTexture(1, 1, 1, value == 0 and 0.3 or 0.08)
	line:ClearAllPoints()
	line:SetPoint("BOTTOMLEFT", self.Plot, "BOTTOMLEFT", 0, y)
	line:SetPoint("BOTTOMRIGHT", self.Plot, "BOTTOMRIGHT", 0, y)
	line:Show()
	local label = self.gridLabels[index]
	label:ClearAllPoints()
	label:SetPoint("RIGHT", self.Plot, "BOTTOMLEFT", -6, y)
	label:SetText(Util.FormatMoney(value))
	label:Show()
end

function ChartMixin:Marker(index, x, y)
	local marker = self.markers[index]
	if not marker then
		marker = self.Plot:CreateTexture(nil, "OVERLAY")
		marker:SetSize(MARKER_SIZE, MARKER_SIZE)
		if SR.Game.HasAtlas(MARKER_ATLAS) then
			marker:SetAtlas(MARKER_ATLAS)
		else
			marker:SetColorTexture(1, 1, 1, 1)
		end
		marker:SetVertexColor(unpack(COLORS.line))
		self.markers[index] = marker
	end
	marker:ClearAllPoints()
	marker:SetPoint("CENTER", self.Plot, "BOTTOMLEFT", x, y)
	marker:Show()
end

function ChartMixin:Segment(index, x1, y1, x2, y2)
	local line = self.lines[index]
	if not line then
		line = self.Plot:CreateLine(nil, "ARTWORK")
		line:SetThickness(2)
		line:SetColorTexture(unpack(COLORS.line))
		self.lines[index] = line
	end
	line:SetStartPoint("BOTTOMLEFT", self.Plot, x1, y1)
	line:SetEndPoint("BOTTOMLEFT", self.Plot, x2, y2)
	line:Show()
end

function ChartMixin:Bar(index, x, y, zero, slot)
	local bar = self.bars[index]
	if not bar then
		bar = self.Plot:CreateTexture(nil, "ARTWORK")
		self.bars[index] = bar
	end
	local gain = y >= zero
	bar:SetColorTexture(unpack(gain and COLORS.gain or COLORS.loss))
	bar:SetSize(Util.Clamp(slot - BAR_GAP, 1, MAX_BAR_WIDTH), math.max(1, math.abs(y - zero)))
	bar:ClearAllPoints()
	bar:SetPoint(gain and "BOTTOM" or "TOP", self.Plot, "BOTTOMLEFT", x, zero)
	bar:SetShown(y ~= zero)
end

function ChartMixin:Draw()
	local points, count = self.points, #self.points
	local width, height = self.Plot:GetWidth(), self.Plot:GetHeight()
	local grid, segments, bars, markers, dates = 0, 0, 0, 0, 0
	if count > 0 and width > 1 and height > 1 then
		local low, high, step = Scale(points, self.kind)
		local function Y(value)
			return (value - low) / (high - low) * height
		end
		for value = low, high, step do
			grid = grid + 1
			self:Grid(grid, Y(value), value)
		end

		local slot = width / count
		self.slot = slot
		-- As many dates as fit, always with the last one: today.
		local every = math.max(1, math.ceil(LABEL_SPACE / slot))
		local previousX, previousY
		for index, point in ipairs(points) do
			local x, y = (index - 0.5) * slot, Y(point.value)
			if self.kind == "bars" then
				bars = bars + 1
				self:Bar(bars, x, y, Y(0), slot)
			else
				if previousX then
					segments = segments + 1
					self:Segment(segments, previousX, previousY, x, y)
				end
				if count <= MAX_MARKERS then
					markers = markers + 1
					self:Marker(markers, x, y)
				end
				previousX, previousY = x, y
			end
			if (count - index) % every == 0 then
				dates = dates + 1
				local label = self.dateLabels[dates]
				if not label then
					label = Widgets.CreateLabel(self, "", "GameFontDisableSmall", "CENTER")
					self.dateLabels[dates] = label
				end
				label:SetText(point.label)
				label:ClearAllPoints()
				if index == count and slot < LABEL_SPACE then
					label:SetPoint("TOPRIGHT", self.Plot, "BOTTOMRIGHT", 0, -5) -- never past the edge
				else
					label:SetPoint("TOP", self.Plot, "BOTTOMLEFT", x, -5)
				end
				label:Show()
			end
		end
	end
	HideFrom(self.gridLines, grid + 1)
	HideFrom(self.gridLabels, grid + 1)
	HideFrom(self.lines, segments + 1)
	HideFrom(self.bars, bars + 1)
	HideFrom(self.markers, markers + 1)
	HideFrom(self.dateLabels, dates + 1)
	self:Hover(nil)
end

---------------------------------------------------------------------------
-- Hovering
---------------------------------------------------------------------------

function ChartMixin:IndexAt(x)
	local count = #self.points
	if count == 0 or not self.slot then
		return nil
	end
	return Util.Clamp(math.floor(x / self.slot) + 1, 1, count)
end

function ChartMixin:Hover(index)
	if index == self.hovered then
		return
	end
	self.hovered = index
	local point = index and self.points[index]
	self.Cursor:SetShown(point ~= nil)
	if not point then
		if GameTooltip:IsOwned(self.Plot) then
			GameTooltip:Hide()
		end
		return
	end
	local x = (index - 0.5) * self.slot
	self.Cursor:ClearAllPoints()
	self.Cursor:SetSize(math.max(1, math.min(self.slot, MAX_BAR_WIDTH + 8)), self.Plot:GetHeight())
	self.Cursor:SetPoint("BOTTOM", self.Plot, "BOTTOMLEFT", x, 0)
	GameTooltip:SetOwner(self.Plot, "ANCHOR_NONE")
	GameTooltip:SetPoint("BOTTOMLEFT", self.Plot, "TOPLEFT", x + 12, -40)
	GameTooltip:SetText(point.label, 1, 1, 1)
	point.tooltip(GameTooltip)
	GameTooltip:Show()
end
