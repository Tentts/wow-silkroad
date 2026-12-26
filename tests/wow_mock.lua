--[[ A small stand-in for the WoW Forever client, so SilkRoad's code can run
	outside the game (see smoke_test.py). It is not an emulator: it keeps just
	enough state (visibility, scripts, sizes, anchors, text) for the addon's
	code paths to execute, and it is strict where mistakes are likely:

	  * widget methods must exist in the real widget API (when the API lists
	    are supplied), so typos fail instead of silently doing nothing
	  * frame templates must exist and match the frame type
	  * anchors that over-constrain a region (e.g. TOPLEFT + RIGHT) fail
	  * reading an unknown global or writing an unexpected one fails
]]

MOCK = {
	output = {},
	timers = {},
	frames = {},
	sounds = {},
	defined = {},
	widgetMethods = nil, -- set of real widget method names, or nil = permissive
	templates = nil,     -- template name -> frame type, or nil = permissive
	knownAPI = nil,      -- set of real global API names, or nil = permissive
	knownAtlases = nil,  -- set of the client's atlas names, or nil = permissive
	tocFields = {},
	pendingItems = {},
	loadingItems = {},
	loadedAddons = {},
	modifiedClick = false,
	now = 1800000000, -- time()
	clock = 1000,     -- GetTime()
	replicate = {},   -- auction listings for full scans: { itemID, count, buyoutPrice }
	replicateRequests = 0,
	ahThrottled = false, -- true: ReplicateItems gets no answer
	allowedNilGlobals = {
		SilkRoadDB = true, SilkRoadCharDB = true, -- saved variables on first login
		GetMinimapShape = true, -- defined by minimap addons, checked before use
		Auctionator = true,     -- optional dependency, checked before use
		LibStub = true,         -- LibStub checks for an existing copy before creating one
		AuctionHouseFrame = true, -- exists once Blizzard_AuctionHouseUI has loaded
		LibQuestieDB = true,  -- optional data source (QuestieDB addon)
		QuestieLoader = true, -- optional (Questie addon), for map IDs
		TomTom = true,        -- optional waypoint addon
		EllesmereUI = true,   -- optional UI skin
		ForeverDungeonJournal_NS = true, -- optional (dungeon loot)
		Poise = true, ZygorGuidesViewer = true, -- optional addons that score gear
		PawnGetItemData = true, PawnGetSingleValueFromItem = true, PawnIsReady = true, PawnGetAllScalesEx = true,
	},
	allowedNewGlobals = {
		LibStub = true,
		BINDING_HEADER_SILKROAD = true, BINDING_NAME_SILKROAD_TOGGLE = true, BINDING_NAME_SILKROAD_TRACK = true,
		SilkRoad = true, SilkRoadDB = true, SilkRoadCharDB = true,
		SLASH_SILKROAD1 = true, SLASH_SILKROAD2 = true,
		SilkRoad_OnAddonCompartmentClick = true,
		SilkRoad_OnAddonCompartmentEnter = true,
		SilkRoad_OnAddonCompartmentLeave = true,
	},
}
local M = MOCK

local function define(name, value)
	_G[name] = value
	M.defined[#M.defined + 1] = name
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local Widget = {}
M.Widget = Widget

local WidgetMeta = {}
-- Mixin methods addons look for on arbitrary frames (bag item buttons have GetBagID).
local PROBED_MIXIN_METHODS = { GetBagID = true }

WidgetMeta.__index = function(self, key)
	local method = Widget[key]
	if method then
		return method
	end
	if PROBED_MIXIN_METHODS[key] then
		return nil -- addons check for these on any frame; frames without the mixin have none
	end
	if type(key) == "string" and key:match("^[A-Z]") then
		if M.widgetMethods == nil or M.widgetMethods[key] then
			return function() end
		end
		error(("unknown widget method or missing child '%s' on %s"):format(key, rawget(self, "__type") or "?"), 2)
	end
	return nil
end

local VALID_POINTS = {
	TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
	RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

local function NewWidget(objectType, name, parent)
	local widget = setmetatable({
		__type = objectType, __name = name, __parent = parent, __children = {},
		__scripts = {}, __shown = true, __points = {}, __width = 0, __height = 0,
		__events = {},
	}, WidgetMeta)
	if parent then
		table.insert(parent.__children, widget)
	end
	table.insert(M.frames, widget)
	if name then
		rawset(_G, name, widget)
	end
	return widget
end
M.NewWidget = NewWidget

local function IsVisible(widget)
	while widget do
		if not widget.__shown then
			return false
		end
		widget = widget.__parent
	end
	return true
end

local function Subtree(widget, out)
	out[#out + 1] = widget
	for _, child in ipairs(widget.__children) do
		Subtree(child, out)
	end
	return out
end

local function SetShownInternal(widget, shown)
	shown = shown and true or false
	if widget.__shown == shown then
		return
	end
	local nodes = Subtree(widget, {})
	local before = {}
	for _, node in ipairs(nodes) do
		before[node] = IsVisible(node)
	end
	widget.__shown = shown
	for _, node in ipairs(nodes) do
		local now = IsVisible(node)
		if now ~= before[node] then
			local script = node.__scripts[now and "OnShow" or "OnHide"]
			if script then
				script(node)
			end
		end
	end
end

-- Dragging: the game refuses to move a frame that isn't movable.
function Widget:SetMovable(movable) self.__movable = movable and true or false end
function Widget:IsMovable() return self.__movable or false end
function Widget:StartMoving()
	assert(self.__movable, "StartMoving: frame is not movable")
	self.__moving = true
end
function Widget:StopMovingOrSizing() self.__moving = nil end

function Widget:Show() SetShownInternal(self, true) end
function Widget:Hide() SetShownInternal(self, false) end
function Widget:SetShown(shown) SetShownInternal(self, shown) end
function Widget:IsShown() return self.__shown end
function Widget:IsVisible() return IsVisible(self) end
-- Animation groups: enough to build a looping alpha pulse and play / stop it.
function Widget:CreateAnimationGroup()
	local group = { playing = false, animations = {} }
	function group:SetLooping(mode)
		assert(mode == "NONE" or mode == "REPEAT" or mode == "BOUNCE", "SetLooping: invalid mode")
	end
	function group:CreateAnimation(animationType)
		assert(animationType == "Alpha" or animationType == "Scale" or animationType == "Translation", "CreateAnimation: type expected")
		local animation = {}
		function animation:SetFromAlpha(value) assert(type(value) == "number") end
		function animation:SetToAlpha(value) assert(type(value) == "number") end
		function animation:SetDuration(value) assert(type(value) == "number") end
		table.insert(self.animations, animation)
		return animation
	end
	function group:Play() self.playing = true end
	function group:Stop() self.playing = false end
	function group:IsPlaying() return self.playing end
	return group
end
function Widget:SetID(id)
	assert(type(id) == "number", "SetID: number expected")
	self.__id = id
end
function Widget:GetID() return self.__id or 0 end
function Widget:GetParent() return self.__parent end
function Widget:GetName() return self.__name end
function Widget:GetObjectType() return self.__type end

local REGION_TYPES = { Texture = true, Line = true, FontString = true, MaskTexture = true }
function Widget:IsObjectType(objectType)
	return objectType == self.__type or (objectType == "Frame" and not REGION_TYPES[self.__type])
end

function Widget:SetAlpha(alpha)
	assert(type(alpha) == "number", "SetAlpha: number expected")
	self.__alpha = alpha
end
function Widget:GetAlpha() return self.__alpha or 1 end
function Widget:SetEnabled(enabled) self.__disabled = not enabled end
function Widget:Enable() self.__disabled = false end
function Widget:Disable() self.__disabled = true end
function Widget:IsEnabled() return not self.__disabled end

function Widget:SetValue(value)
	assert(type(value) == "number", "SetValue: number expected")
	self.__value = value
end
function Widget:GetValue() return self.__value end

function Widget:SetScript(scriptType, handler)
	assert(type(scriptType) == "string", "SetScript: script type must be a string")
	assert(handler == nil or type(handler) == "function", "SetScript: handler must be a function or nil")
	self.__scripts[scriptType] = handler
	-- Like the client: a key script turns keyboard input on for the frame.
	if handler and (scriptType == "OnKeyDown" or scriptType == "OnKeyUp") then
		self.__keyboard = true
	end
end

function Widget:EnableKeyboard(enabled)
	self.__keyboard = enabled and true or false
end

function Widget:IsKeyboardEnabled()
	return self.__keyboard or false
end

function Widget:GetScript(scriptType)
	return self.__scripts[scriptType]
end

function Widget:HookScript(scriptType, handler)
	assert(type(handler) == "function", "HookScript: handler must be a function")
	local original = self.__scripts[scriptType]
	self.__scripts[scriptType] = function(...)
		if original then
			original(...)
		end
		handler(...)
	end
end

function Widget:RegisterEvent(event)
	self.__events[event] = true
end

function Widget:RegisterUnitEvent(event, unit)
	assert(type(unit) == "string", "RegisterUnitEvent: unit token expected")
	self.__events[event] = true
end

function Widget:UnregisterEvent(event)
	self.__events[event] = nil
end

local function FireSizeChanged(widget)
	local script = widget.__scripts.OnSizeChanged
	if script then
		script(widget, widget.__width, widget.__height)
	end
end

function Widget:SetWidth(width)
	assert(type(width) == "number", "SetWidth: number expected")
	assert(width >= 0, "SetWidth: negative width " .. width)
	if width ~= self.__width then
		self.__width = width
		FireSizeChanged(self)
	end
end

function Widget:SetHeight(height)
	assert(type(height) == "number", "SetHeight: number expected")
	assert(height >= 0, "SetHeight: negative height " .. height)
	if height ~= self.__height then
		self.__height = height
		FireSizeChanged(self)
	end
end

function Widget:SetSize(width, height)
	self:SetWidth(width)
	self:SetHeight(height)
end

-- Unsized regions report a plausible laid-out size.
function Widget:GetWidth() return self.__width > 0 and self.__width or 700 end
function Widget:GetHeight() return self.__height > 0 and self.__height or 400 end
function Widget:GetCenter() return 1000, 700 end
function Widget:GetLeft() return 0 end
function Widget:GetTop() return 900 end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetFrameLevel() return self.__frameLevel or 1 end
function Widget:SetFrameLevel(level)
	assert(type(level) == "number", "SetFrameLevel: number expected")
	self.__frameLevel = level
end

local VALID_STRATA = {
	BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true,
	FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true,
}
function Widget:SetFrameStrata(strata)
	assert(VALID_STRATA[strata], "SetFrameStrata: invalid strata " .. tostring(strata))
end

-- Vertical / horizontal role of an anchor point. Mixing a centre anchor with
-- an edge anchor on the same axis over-constrains the region.
local function AxisRoles(point)
	local vertical = point:find("TOP") and "edge" or point:find("BOTTOM") and "edge" or "mid"
	local horizontal = point:find("LEFT") and "edge" or point:find("RIGHT") and "edge" or "mid"
	return vertical, horizontal
end

local function CheckAnchors(widget)
	local count = 0
	local hasVerticalEdge, hasVerticalMid, hasHorizontalEdge, hasHorizontalMid
	for point in pairs(widget.__points) do
		count = count + 1
		local vertical, horizontal = AxisRoles(point)
		if vertical == "edge" then hasVerticalEdge = true else hasVerticalMid = true end
		if horizontal == "edge" then hasHorizontalEdge = true else hasHorizontalMid = true end
	end
	if count < 2 then
		return
	end
	local names = {}
	for point in pairs(widget.__points) do
		names[#names + 1] = point
	end
	table.sort(names)
	if hasVerticalEdge and hasVerticalMid then
		error("conflicting vertical anchors: " .. table.concat(names, " + "), 3)
	end
	if hasHorizontalEdge and hasHorizontalMid then
		error("conflicting horizontal anchors: " .. table.concat(names, " + "), 3)
	end
end

function Widget:SetPoint(point, a, b, c, d)
	assert(VALID_POINTS[point], "SetPoint: invalid point " .. tostring(point))
	local relativeTo, relativePoint, x, y
	if type(a) == "number" then
		assert(type(b) == "number", "SetPoint(point, x, y): y must be a number")
		x, y = a, b
	elseif a == nil then
		x, y = 0, 0
	else
		assert(type(a) == "table" or type(a) == "string", "SetPoint: relative frame expected")
		relativeTo = a
		if type(b) == "number" then
			x, y = b, c or 0
		else
			assert(b == nil or VALID_POINTS[b], "SetPoint: invalid relative point " .. tostring(b))
			relativePoint, x, y = b or point, c or 0, d or 0
		end
	end
	assert(relativeTo ~= self, "SetPoint: region anchored to itself")
	self.__points[point] = { point, relativeTo, relativePoint or point, x, y }
	CheckAnchors(self)
end

function Widget:SetAllPoints(relativeTo)
	self.__points = { TOPLEFT = { "TOPLEFT", relativeTo }, BOTTOMRIGHT = { "BOTTOMRIGHT", relativeTo } }
end

function Widget:ClearAllPoints()
	self.__points = {}
end

function Widget:GetPoint(index)
	local first
	for _, info in pairs(self.__points) do
		first = info
		break
	end
	if not first then
		return nil
	end
	return first[1], first[2], first[3], first[4], first[5]
end

function Widget:CreateTexture(name, layer, inherits, sublevel)
	assert(sublevel == nil or (type(sublevel) == "number" and sublevel >= -8 and sublevel <= 7), "CreateTexture: sublevel -8..7")
	return NewWidget("Texture", name, self)
end

-- Lines: a texture between two points of a frame.
function Widget:CreateLine(name, layer)
	return NewWidget("Line", name, self)
end
local function CheckLinePoint(point, relativeTo, x, y)
	assert(VALID_POINTS[point] and type(relativeTo) == "table" and type(x) == "number" and type(y) == "number",
		"SetStartPoint / SetEndPoint: point, frame, x and y expected")
	return { x, y }
end
function Widget:SetStartPoint(...) self.__start = CheckLinePoint(...) end
function Widget:SetEndPoint(...) self.__end = CheckLinePoint(...) end
function Widget:SetThickness(thickness) assert(type(thickness) == "number", "SetThickness: number expected") end

function Widget:CreateMaskTexture(name, layer)
	return NewWidget("MaskTexture", name, self)
end

function Widget:AddMaskTexture(mask)
	assert(type(mask) == "table" and mask.__type == "MaskTexture", "AddMaskTexture: mask texture expected")
	self.__masks = self.__masks or {}
	table.insert(self.__masks, mask)
end

function Widget:SetColorTexture(r, g, b, a)
	assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetColorTexture: r, g, b expected")
	self.__color = { r, g, b, a }
end

function Widget:SetTextColor(r, g, b, a)
	assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetTextColor: r, g, b expected")
	self.__textColor = { r, g, b, a }
end

function Widget:SetVertexColor(r, g, b, a)
	assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetVertexColor: r, g, b expected")
	self.__vertex = { r, g, b, a }
end

function Widget:SetDesaturated(desaturated) self.__desaturated = desaturated and true or false end

function Widget:SetGradient(orientation, first, last)
	assert(orientation == "VERTICAL" or orientation == "HORIZONTAL", "SetGradient: orientation expected")
	assert(first.r and last.r, "SetGradient: colours made with CreateColor expected")
end

function Widget:SetDrawLayer(layer, sublevel)
	assert(type(layer) == "string", "SetDrawLayer: layer name expected")
	assert(sublevel == nil or (sublevel >= -8 and sublevel <= 7), "SetDrawLayer: sublevel -8..7")
	self.__drawLayer, self.__sublevel = layer, sublevel
end

function Widget:CreateFontString(name, layer, fontObject)
	local fontString = NewWidget("FontString", name, self)
	fontString.__font = fontObject
	return fontString
end

function Widget:SetText(text)
	if text ~= nil then
		text = tostring(text)
	end
	local changed = text ~= self.__text
	self.__text = text
	if changed and self.__type == "EditBox" then
		local script = self.__scripts.OnTextChanged
		if script then
			script(self, false)
		end
	end
end

function Widget:GetText()
	return self.__text
end

local VALID_JUSTIFY_H = { LEFT = true, CENTER = true, RIGHT = true }
function Widget:SetJustifyH(justify)
	assert(VALID_JUSTIFY_H[justify], "SetJustifyH: invalid value " .. tostring(justify))
	self.__justifyH = justify
end
function Widget:GetJustifyH() return self.__justifyH or "CENTER" end

local VALID_JUSTIFY_V = { TOP = true, MIDDLE = true, BOTTOM = true }
function Widget:SetJustifyV(justify)
	assert(VALID_JUSTIFY_V[justify], "SetJustifyV: invalid value " .. tostring(justify))
end

function Widget:SetFontObject(fontObject)
	assert(type(fontObject) == "string" or type(fontObject) == "table", "SetFontObject: font expected")
	self.__font = fontObject
end

function Widget:SetChecked(checked) self.__checked = checked and true or false end
function Widget:GetChecked() return self.__checked or false end
function Widget:HasFocus() return self.__focus or false end
function Widget:SetFocus()
	if not self.__focus then
		self.__focus = true
		if self.__scripts.OnEditFocusGained then self.__scripts.OnEditFocusGained(self) end
	end
end
function Widget:ClearFocus()
	if self.__focus then
		self.__focus = false
		if self.__scripts.OnEditFocusLost then self.__scripts.OnEditFocusLost(self) end
	end
end
-- M.mouseOver = the frame under the mouse (IsMouseOver is true for it and its parents).
function Widget:IsMouseOver()
	local frame = M.mouseOver
	while frame do
		if frame == self then return true end
		frame = rawget(frame, "__parent")
	end
	return false
end

-- Types into an edit box like the player does (OnTextChanged with userInput).
function M.Type(box, text)
	box:SetFocus()
	box.__text = text
	if box.__scripts.OnTextChanged then box.__scripts.OnTextChanged(box, true) end
end
-- Presses a key in an edit box: "UP" / "DOWN" (OnArrowPressed), "ENTER", "ESCAPE".
function M.PressKey(box, key)
	if key == "ENTER" then
		box.__scripts.OnEnterPressed(box)
	elseif key == "ESCAPE" then
		box.__scripts.OnEscapePressed(box)
	else
		box.__scripts.OnArrowPressed(box, key)
	end
end

function Widget:SetTexture(texture)
	assert(texture == nil or type(texture) == "string" or type(texture) == "number", "SetTexture: path or fileID expected")
	self.__texture = texture
end

function Widget:SetAtlas(atlas, useAtlasSize)
	assert(type(atlas) == "string", "SetAtlas: atlas name expected")
	assert(not M.knownAtlases or M.knownAtlases[atlas], "SetAtlas: the client has no atlas " .. atlas)
	self.__atlas = atlas
end

function Widget:RegisterForClicks(...)
	local valid = { AnyUp = true, AnyDown = true, LeftButtonUp = true, LeftButtonDown = true,
		RightButtonUp = true, RightButtonDown = true, MiddleButtonUp = true }
	for i = 1, select("#", ...) do
		local value = select(i, ...)
		assert(valid[value], "RegisterForClicks: invalid value " .. tostring(value))
	end
end

-- Simulates a click: runs OnClick the way the client would.
function M.Click(widget, mouseButton)
	if widget.__type == "CheckButton" then
		widget.__checked = not widget.__checked
	end
	local script = widget.__scripts.OnClick
	assert(script, "Click: widget has no OnClick handler")
	script(widget, mouseButton or "LeftButton", false)
end

function M.RunScript(widget, scriptType, ...)
	local script = widget.__scripts[scriptType]
	assert(script, "RunScript: no " .. scriptType .. " handler")
	script(widget, ...)
end

---------------------------------------------------------------------------
-- Templates (only the parts SilkRoad touches)
---------------------------------------------------------------------------

local templateBuilders = {}

-- The game's art in a template: a texture for each key.
local function Parts(widget, ...)
	for i = 1, select("#", ...) do
		widget[select(i, ...)] = NewWidget("Texture", nil, widget)
	end
end

-- The textures a button has for its states.
local function ButtonArt(button)
	for _, state in ipairs({ "Normal", "Pushed", "Disabled", "Highlight", "Checked" }) do
		local texture = NewWidget("Texture", nil, button)
		button["Get" .. state .. "Texture"] = function() return texture end
	end
end

templateBuilders.InsetFrameTemplate = function(inset) Parts(inset, "Bg", "NineSlice") end
templateBuilders.InputBoxTemplate = function(box) Parts(box, "Left", "Middle", "Right") end
templateBuilders.UIPanelButtonTemplate = function(button)
	Parts(button, "Left", "Middle", "Right")
	ButtonArt(button)
end
templateBuilders.MinimalScrollBar = function(scrollBar)
	Parts(scrollBar, "Track", "Back", "Forward")
	Parts(scrollBar.Track, "Begin", "Middle", "End", "Thumb")
	Parts(scrollBar.Track.Thumb, "Begin", "Middle", "End")
	Parts(scrollBar.Back, "Texture")
	Parts(scrollBar.Forward, "Texture")
end

templateBuilders.ButtonFrameTemplate = function(frame)
	frame.Inset = NewWidget("Frame", nil, frame)
	frame.TitleContainer = NewWidget("Frame", nil, frame)
	frame.NineSlice = NewWidget("Frame", nil, frame)
	frame.CloseButton = NewWidget("Button", nil, frame)
	frame.Bg = NewWidget("Texture", nil, frame)
	frame.TopTileStreaks = NewWidget("Texture", nil, frame)
	frame.__portrait = true
	Parts(frame.Inset, "Bg", "NineSlice")
	ButtonArt(frame.CloseButton)
	frame.SetTitle = function(self, title)
		assert(type(title) == "string", "SetTitle: string expected")
		self.__title = title
	end
	frame.SetPortraitToAsset = function(self, texture)
		assert(texture ~= nil, "SetPortraitToAsset: texture expected")
	end
end

templateBuilders.UICheckButtonTemplate = function(check)
	check.Text = check:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	ButtonArt(check)
end

templateBuilders.SearchBoxTemplate = function(box)
	box.Instructions = box:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	box.clearButton = NewWidget("Button", nil, box)
	Parts(box, "Left", "Middle", "Right", "searchIcon")
end

templateBuilders.BackdropTemplate = function(frame)
	frame.SetBackdrop = function(self, backdrop)
		assert(type(backdrop) == "table", "SetBackdrop: table expected")
		self.__backdrop = backdrop
	end
	frame.SetBackdropColor = function() end
	frame.SetBackdropBorderColor = function(self, r, g, b, a) self.__borderColor = { r, g, b, a } end
end

templateBuilders.MinimalSliderWithSteppersTemplate = function(holder)
	holder.Slider = NewWidget("Slider", nil, holder)
	holder.__callbacks = {}
	holder.Init = function(self, value, minValue, maxValue, steps, formatters)
		assert(type(value) == "number", "Slider Init: value must be a number")
		assert(minValue < maxValue, "Slider Init: min must be below max")
		assert(steps > 0 and steps == math.floor(steps), "Slider Init: steps must be a positive integer")
		self.__value, self.__min, self.__max = value, minValue, maxValue
		self.__formatters = formatters
		for labelID, formatter in pairs(formatters or {}) do
			assert(type(labelID) == "number", "Slider Init: formatter keys are MinimalSliderWithSteppersMixin.Label values")
			assert(type(formatter(value)) == "string", "Slider Init: formatter must return a string")
		end
	end
	holder.RegisterCallback = function(self, event, func, owner)
		assert(event == MinimalSliderWithSteppersMixin.Event.OnValueChanged, "Slider: unexpected callback event")
		assert(owner ~= nil, "Slider RegisterCallback: owner required")
		table.insert(self.__callbacks, { func = func, owner = owner })
	end
	holder.SetValue = function(self, value)
		assert(type(value) == "number", "Slider SetValue: number expected")
		if value == self.__value then
			return
		end
		self.__value = value
		for labelID, formatter in pairs(self.__formatters or {}) do
			formatter(value)
		end
		for _, callback in ipairs(self.__callbacks) do
			callback.func(callback.owner, value)
		end
	end
end

local function NewMenuDescription()
	local description = { items = {} }
	local function add(kind, text, a, b, data)
		local item = { kind = kind, text = text, a = a, b = b, data = data }
		table.insert(description.items, item)
		function item:SetEnabled(enabled) self.disabled = not enabled end
		function item:SetTooltip(show)
			assert(type(show) == "function", "SetTooltip: function expected")
			self.tooltip = show
		end
		return setmetatable(item, { __index = description })
	end
	function description:CreateRadio(text, isSelected, setSelected, data)
		assert(type(text) == "string", "CreateRadio: text expected")
		assert(type(isSelected) == "function" and type(setSelected) == "function", "CreateRadio: callbacks expected")
		isSelected(data)
		return add("radio", text, isSelected, setSelected, data)
	end
	function description:CreateButton(text, callback, data) return add("button", text, callback, nil, data) end
	function description:CreateCheckbox(text, isSelected, setSelected, data) return add("checkbox", text, isSelected, setSelected, data) end
	function description:CreateTitle(text) return add("title", text) end
	function description:CreateDivider() return add("divider") end
	return description
end

templateBuilders.WowStyle1DropdownTemplate = function(dropdown)
	Parts(dropdown, "Background", "Arrow")
	dropdown.SetupMenu = function(self, generator)
		assert(type(generator) == "function", "SetupMenu: generator expected")
		self.__generator = generator
		self:GenerateMenu()
	end
	-- Blizzard_Menu/DropdownSelectionTextMixin: the button's own text.
	dropdown.SetSelectionText = function(self, func)
		assert(type(func) == "function", "SetSelectionText: function expected")
		self.__selectionText = func
	end
	dropdown.GenerateMenu = function(self)
		local root = NewMenuDescription()
		self.__generator(self, root)
		self.__menu = root
		if self.__selectionText then
			self.__text = self.__selectionText(root.items)
		end
	end
end

-- Picks the n-th entry of a dropdown's menu, as a player would.
function M.PickDropdown(dropdown, index)
	local item = dropdown.__menu.items[index]
	assert(item, "PickDropdown: no item " .. index)
	assert(not item.disabled, "PickDropdown: the item is greyed out")
	item.b(item.data)
	dropdown:GenerateMenu()
end

templateBuilders.WowScrollBoxList = function(box)
	box.__pool = {}
	box.__active = {}
	box.SetDataProvider = function(self, provider, retainScroll)
		assert(type(provider) == "table" and provider.__items, "SetDataProvider: data provider expected")
		local view = assert(self.__view, "SetDataProvider: ScrollBox not initialised with a view")
		self.__active = {}
		for index, element in ipairs(provider.__items) do
			local frame = self.__pool[index]
			if not frame then
				frame = NewWidget(view.__frameType, nil, self)
				self.__pool[index] = frame
			end
			view.__initializer(frame, element)
			self.__active[index] = frame
		end
	end
	box.ForEachFrame = function(self, func)
		for _, frame in ipairs(self.__active) do
			func(frame)
		end
	end
end

local function ApplyTemplate(widget, frameType, template)
	if not template then
		return
	end
	for name in template:gmatch("[^,%s]+") do
		if M.templates then
			local templateType = M.templates[name]
			assert(templateType, "CreateFrame: unknown template " .. name)
			-- Frame templates can be inherited by any frame type; others must match.
			assert(templateType == frameType or templateType == "Frame",
				("CreateFrame: template %s is a %s, not a %s"):format(name, templateType, frameType))
		end
		local builder = templateBuilders[name]
		if builder then
			builder(widget)
		end
	end
end

local VALID_FRAME_TYPES = {
	Frame = true, Button = true, CheckButton = true, EditBox = true, Slider = true,
	EventFrame = true, DropdownButton = true, ScrollFrame = true, StatusBar = true,
	GameTooltip = true,
}

define("CreateFrame", function(frameType, name, parent, template)
	assert(VALID_FRAME_TYPES[frameType], "CreateFrame: unsupported frame type " .. tostring(frameType))
	assert(name == nil or type(name) == "string", "CreateFrame: name must be a string or nil")
	local frame = NewWidget(frameType, name, parent)
	ApplyTemplate(frame, frameType, template)
	return frame
end)

-- Fires a game event on every frame that registered for it.
function M.FireEvent(event, ...)
	for _, frame in ipairs(M.frames) do
		if frame.__events[event] and frame.__scripts.OnEvent then
			frame.__scripts.OnEvent(frame, event, ...)
		end
	end
end

-- Timers fire in order of their due time. RunTimers lets "a few seconds" of
-- game time pass without moving the clock: everything due within
-- SHORT_WAIT runs (debounces, frame-by-frame batches, short delays), while
-- long timers such as timeouts only fire once M.Advance moves the clock.
local SHORT_WAIT = 5
local timerSequence = 0

function M.Schedule(delay, callback)
	timerSequence = timerSequence + 1
	table.insert(M.timers, { due = M.clock + delay, sequence = timerSequence, callback = callback })
end

function M.RunTimers()
	local horizon = M.clock + SHORT_WAIT
	for _ = 1, 10000 do
		local nextIndex, nextTimer
		for index, timer in ipairs(M.timers) do
			if timer.due <= horizon and (not nextTimer or timer.due < nextTimer.due
				or (timer.due == nextTimer.due and timer.sequence < nextTimer.sequence)) then
				nextIndex, nextTimer = index, timer
			end
		end
		if not nextTimer then
			return
		end
		table.remove(M.timers, nextIndex)
		M.clock = math.max(M.clock, nextTimer.due) -- time passes, so repeating timers reach the end
		nextTimer.callback()
	end
	error("RunTimers: timers keep scheduling more timers (endless loop?)")
end

---------------------------------------------------------------------------
-- Global frames and UI tables
---------------------------------------------------------------------------

define("UIParent", NewWidget("Frame", "UIParent"))
define("Minimap", NewWidget("Frame", "Minimap", UIParent))
Minimap:SetSize(140, 140)
define("SettingsPanel", NewWidget("Frame", "SettingsPanel", UIParent))
SettingsPanel:Hide()

define("GameTooltip", NewWidget("GameTooltip", "GameTooltip", UIParent))
GameTooltip:Hide()
GameTooltip.SetItemByID = function(self, itemID)
	assert(type(itemID) == "number", "SetItemByID: itemID expected")
end
GameTooltip.SetHyperlink = function(self, link)
	assert(type(link) == "string", "SetHyperlink: link expected")
	self.__link = link
end
GameTooltip.SetItemKey = function(self, itemID, itemLevel, itemSuffix) -- TooltipDataHandler.lua
	assert(type(itemID) == "number" and type(itemLevel) == "number" and type(itemSuffix) == "number",
		"SetItemKey: itemID, itemLevel and itemSuffix expected")
	self.__itemKey = itemID .. ":" .. itemSuffix
end
define("GameTooltip_Hide", function() GameTooltip:Hide() end)

define("UISpecialFrames", {})
define("SlashCmdList", {})
define("UNKNOWN", "Unknown")
define("SOUNDKIT", {
	IG_MAINMENU_OPTION = 852,
	IG_MAINMENU_OPTION_CHECKBOX_ON = 856,
	IG_MAINMENU_OPTION_CHECKBOX_OFF = 857,
	IG_CHARACTER_INFO_OPEN = 839,
	IG_CHARACTER_INFO_CLOSE = 840,
	UI_WORLDQUEST_COMPLETE = 73277,
	UI_EPICLOOT_TOAST = 31578,
})

define("MinimalSliderWithSteppersMixin", {
	Label = { Left = 1, Right = 2, Top = 3, Min = 4, Max = 5 },
	Event = { OnValueChanged = "OnValueChanged", OnInteractStart = "OnInteractStart", OnInteractEnd = "OnInteractEnd" },
})
define("ScrollBoxConstants", { RetainScrollPosition = true })
define("ScrollUtil", {
	InitScrollBoxListWithScrollBar = function(scrollBox, scrollBar, view)
		assert(scrollBox.SetDataProvider and scrollBar and view.__initializer, "InitScrollBoxListWithScrollBar: bad arguments")
		scrollBox.__view = view
	end,
})
define("CreateScrollBoxListLinearView", function()
	local view = {}
	function view:SetElementExtent(extent)
		assert(type(extent) == "number" and extent > 0, "SetElementExtent: positive number expected")
	end
	function view:SetElementInitializer(frameTypeOrTemplate, initializer)
		assert(VALID_FRAME_TYPES[frameTypeOrTemplate] or (M.templates and M.templates[frameTypeOrTemplate]),
			"SetElementInitializer: unknown frame type or template " .. tostring(frameTypeOrTemplate))
		self.__frameType = VALID_FRAME_TYPES[frameTypeOrTemplate] and frameTypeOrTemplate or "Frame"
		self.__initializer = initializer
	end
	return view
end)
define("CreateDataProvider", function(items)
	return { __items = items or {} }
end)

define("Settings", {
	RegisterCanvasLayoutCategory = function(frame, name)
		assert(type(frame) == "table" and type(name) == "string", "RegisterCanvasLayoutCategory: frame and name expected")
		M.settingsCategory = { name = name, frame = frame, GetID = function() return 1001 end }
		return M.settingsCategory
	end,
	RegisterAddOnCategory = function(category)
		assert(category == M.settingsCategory, "RegisterAddOnCategory: unknown category")
		M.settingsRegistered = true
	end,
	OpenToCategory = function(categoryID)
		M.settingsOpened = categoryID
	end,
})

define("ChatFrameUtil", {
	InsertLink = function(text)
		return false
	end,
})

---------------------------------------------------------------------------
-- Global functions
---------------------------------------------------------------------------

define("print", function(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring((select(i, ...)))
	end
	table.insert(M.output, table.concat(parts, " "))
end)
-- A controllable clock: M.Advance(seconds) moves both time() and GetTime().
define("time", function() return M.now end)
define("GetTime", function() return M.clock end)
function M.Advance(seconds)
	M.now = M.now + seconds
	M.clock = M.clock + seconds
	M.RunTimers()
end

define("BreakUpLargeNumbers", function(value)
	local text = tostring(math.floor(value))
	local formatted
	repeat
		text, formatted = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
	until formatted == 0
	return text
end)
define("tinsert", table.insert)
define("strmatch", string.match)
define("strtrim", function(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end)

define("Mixin", function(object, ...)
	for i = 1, select("#", ...) do
		for key, value in pairs((select(i, ...))) do
			object[key] = value
		end
	end
	return object
end)

define("hooksecurefunc", function(a, b, c)
	local tbl, name, hook
	if type(a) == "string" then
		tbl, name, hook = _G, a, b
	else
		tbl, name, hook = a, b, c
	end
	local original = tbl[name]
	assert(type(original) == "function", "hooksecurefunc: no function " .. tostring(name))
	tbl[name] = function(...)
		local results = { original(...) }
		hook(...)
		return unpack(results)
	end
end)

define("WrapTextInColorCode", function(text, hex)
	assert(type(hex) == "string" and #hex == 8, "WrapTextInColorCode: 8-digit hex colour expected")
	return "|c" .. hex .. text .. "|r"
end)

define("strlenutf8", function(text)
	assert(type(text) == "string", "strlenutf8: string expected")
	return select(2, text:gsub("[^\128-\191]", ""))
end)
define("GetMoneyString", function(copper, separateThousands)
	assert(type(copper) == "number" and copper >= 0 and copper == math.floor(copper),
		"GetMoneyString: non-negative whole copper expected, got " .. tostring(copper))
	return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end)

define("PlaySound", function(soundKitID)
	assert(type(soundKitID) == "number", "PlaySound: sound kit ID expected")
	table.insert(M.sounds, soundKitID)
end)

-- Realms. Since Forever's regional realms (M.regionalRealms = true), the game
-- reports a blank realm name and auction houses are per ruleset and faction.
M.regionalRealms = false
M.gameRules = {} -- [Enum.GameRule value] = true
define("GetRealmName", function() return M.regionalRealms and "" or "Test Realm" end)
define("GetNormalizedRealmName", function() return M.regionalRealms and "" or "TestRealm" end)
define("RegionalUniqueNamesEnabled", function() return M.regionalRealms end)
define("C_GameRules", {
	IsGameRuleActive = function(rule)
		assert(type(rule) == "number", "IsGameRuleActive: game rule expected")
		return M.gameRules[rule] == true
	end,
})
define("GetCursorPosition", function() return 1100, 800 end)
define("IsModifiedClick", function() return M.modifiedClick end)
define("HandleModifiedItemClick", function(link)
	assert(type(link) == "string", "HandleModifiedItemClick: link expected")
	M.lastModifiedLink = link
	return true
end)
define("HideUIPanel", function(frame) frame:Hide() end)

-- Professions: indices for prof1, prof2, archaeology, fishing, cooking.
M.professions = {
	[1] = { "Tailoring", 136249, 75, 150, 0, 0, 197 },
	[2] = { "Enchanting", 136244, 40, 75, 0, 0, 333 },
	[5] = { "Cooking", 133971, 1, 75, 0, 0, 185 },
}
define("GetProfessions", function()
	return M.professions[1] and 1, M.professions[2] and 2, nil, nil, M.professions[5] and 5
end)
define("GetProfessionInfo", function(index)
	local info = assert(M.professions[index], "GetProfessionInfo: invalid index")
	return unpack(info)
end)

define("C_AddOns", {
	GetAddOnMetadata = function(addon, field)
		assert(addon == "SilkRoad", "GetAddOnMetadata: unexpected addon " .. tostring(addon))
		return M.tocFields[field]
	end,
	IsAddOnLoaded = function(addon)
		assert(type(addon) == "string", "IsAddOnLoaded: addon name expected")
		local loaded = M.loadedAddons[addon] or false
		return loaded, loaded
	end,
})

---------------------------------------------------------------------------
-- Auction house
---------------------------------------------------------------------------

-- Constants from the client, read by LibAHTab.
define("WOW_PROJECT_MAINLINE", 1)
define("WOW_PROJECT_CAMELOT", 21)
define("WOW_PROJECT_ID", WOW_PROJECT_CAMELOT)

define("PanelTemplates_TabResize", function(tab, padding, absoluteSize, minWidth)
	assert(type(tab) == "table", "PanelTemplates_TabResize: tab expected")
end)
define("PanelTemplates_SelectTab", function(tab)
	tab.__selected = true
	tab:Disable()
end)
define("PanelTemplates_DeselectTab", function(tab)
	tab.__selected = false
	tab:Enable()
end)

-- Full scans: ReplicateItems answers on a later frame unless throttled.
define("C_AuctionHouse", {
	-- Like the real client, the result event fires more than once per
	-- request (again as item data for the listings arrives).
	ReplicateItems = function()
		M.replicateRequests = M.replicateRequests + 1
		if not M.ahThrottled then
			for _, delay in ipairs({ 0, 0.5, 1.5 }) do
				M.Schedule(delay, function()
					M.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
				end)
			end
		end
	end,
	GetNumReplicateItems = function()
		return #M.replicate
	end,
	-- A fourth value in M.replicate's rows is the suffix (M.suffixes).
	GetReplicateItemLink = function(index)
		assert(type(index) == "number" and index >= 0, "GetReplicateItemLink: 0-based index expected")
		local listing = M.replicate[index + 1]
		return listing and M.VariantLink(listing[1], listing[4])
	end,
	GetReplicateItemInfo = function(index)
		assert(type(index) == "number" and index >= 0 and index < #M.replicate,
			"GetReplicateItemInfo: 0-based index out of range: " .. tostring(index))
		local listing = M.replicate[index + 1]
		local item = M.items[listing[1]]
		return item and item.name, item and item.icon, listing[2], 1, true, 10, "PLAYER", 0, 0,
			listing[3], 0, nil, nil, listing.owner or "Seller", "Seller-Realm", 0, listing[1], item ~= nil
	end,
})

-- Searching and buying single items. M.ahListings[itemID] = { { quantity,
-- unitPrice, own = n of them the player's, sellers = n } } for commodities, or
-- { { quantity, buyout } } for items in M.ahNotCommodity. Purchases put the
-- items in M.bags. M.ahPurchaseFails makes the next purchase fail.
M.ahListings = {}
M.ahNotCommodity = {}
M.ahSearches = {}
M.ahSearchThrottled = false
local function ItemKeyFor(itemID)
	return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end
local function ActiveListings(itemID)
	local list = {}
	for _, listing in ipairs(M.ahListings[itemID] or {}) do
		if listing[1] > 0 then list[#list + 1] = listing end
	end
	return list
end
local function TakeFromListings(itemID, quantity)
	local left = quantity
	for _, listing in ipairs(ActiveListings(itemID)) do
		local take = math.min(left, listing[1] - (listing.own or 0))
		listing[1] = listing[1] - take
		left = left - take
	end
	M.bags[itemID] = (M.bags[itemID] or 0) + quantity - left
end
C_AuctionHouse.IsThrottledMessageSystemReady = function() return not M.ahSearchThrottled end
C_AuctionHouse.MakeItemKey = function(itemID)
	assert(type(itemID) == "number", "MakeItemKey: item ID expected")
	return ItemKeyFor(itemID)
end
-- A listing's link: nil while M.noSampleLinks.
C_AuctionHouse.GetItemKeySampleLink = function(itemKey)
	assert(type(itemKey) == "table" and itemKey.itemID, "GetItemKeySampleLink: item key expected")
	return not M.noSampleLinks and M.VariantLink(itemKey.itemID, itemKey.itemSuffix ~= 0 and itemKey.itemSuffix or nil) or nil
end
C_AuctionHouse.GetItemKeyInfo = function(itemKey)
	assert(type(itemKey) == "table" and itemKey.itemID, "GetItemKeyInfo: item key expected")
	if M.itemKeysLoading and itemKey.itemSuffix ~= 0 then
		return nil -- asked from the server
	end
	local item = M.items[itemKey.itemID]
	local suffix = M.suffixes[itemKey.itemSuffix or 0]
	return { itemID = itemKey.itemID, isCommodity = not M.ahNotCommodity[itemKey.itemID],
		itemName = item and item.name .. (suffix and " " .. suffix.name or "") }
end
C_AuctionHouse.SendSearchQuery = function(itemKey, sorts, separateOwnerItems)
	assert(type(itemKey) == "table" and type(sorts) == "table" and type(separateOwnerItems) == "boolean",
		"SendSearchQuery: itemKey, sorts, separateOwnerItems expected")
	assert(not M.ahSearchThrottled, "SendSearchQuery while throttled")
	table.insert(M.ahSearches, itemKey.itemID)
	if M.ahSearchSilent then return end
	M.Schedule(0.2, function()
		if M.ahNotCommodity[itemKey.itemID] then
			M.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", ItemKeyFor(itemKey.itemID))
		else
			M.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", itemKey.itemID)
		end
	end)
end
-- Summary scans: a browse search answers with M.browse, a page at a time.
-- M.browse = { { itemID, minPrice, totalQuantity[, itemLevel[, itemSuffix]] }, ... }.
-- M.browseQuery: the last search sent.
-- M.browseFails: the next search answers with AUCTION_HOUSE_BROWSE_FAILURE.
-- M.browseSilent: searches and page requests get no answer.
-- A new search replaces the results of the one before (as in the game).
M.browse = {}
M.browsePageSize = 500
M.browseRequests = 0
M.browseMoreRequests = 0
local browseQueryID, browseDelivered = 0, 0
local function BrowseResult(entry)
	return {
		itemKey = { itemID = entry[1], itemLevel = entry[4] or 0, itemSuffix = entry[5] or 0, battlePetSpeciesID = 0 },
		totalQuantity = entry[3], minPrice = entry[2], containsOwnerItem = false,
	}
end
C_AuctionHouse.SendBrowseQuery = function(query)
	assert(type(query) == "table" and type(query.searchString) == "string" and type(query.sorts) == "table",
		"SendBrowseQuery: query with searchString and sorts expected")
	assert(not M.ahSearchThrottled, "SendBrowseQuery while throttled")
	M.browseRequests = M.browseRequests + 1
	M.browseQuery = query
	for _, filter in ipairs(query.itemClassFilters or {}) do
		assert(type(filter.classID) == "number", "SendBrowseQuery: itemClassFilters need a classID")
	end
	browseQueryID = browseQueryID + 1
	browseDelivered = 0
	local id = browseQueryID
	if M.browseSilent then
		return
	end
	M.Schedule(0.2, function()
		if id ~= browseQueryID then
			return
		end
		if M.browseFails then
			M.browseFails = nil
			M.FireEvent("AUCTION_HOUSE_BROWSE_FAILURE")
			return
		end
		browseDelivered = math.min(M.browsePageSize, #M.browse)
		M.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	end)
end
C_AuctionHouse.RequestMoreBrowseResults = function()
	M.browseMoreRequests = M.browseMoreRequests + 1
	local id = browseQueryID
	if M.browseSilent then
		return
	end
	M.Schedule(0.2, function()
		if id ~= browseQueryID then
			return
		end
		local from = browseDelivered
		browseDelivered = math.min(from + M.browsePageSize, #M.browse)
		local added = {}
		for index = from + 1, browseDelivered do
			added[#added + 1] = BrowseResult(M.browse[index])
		end
		M.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added)
	end)
end
C_AuctionHouse.HasFullBrowseResults = function()
	return browseDelivered >= #M.browse
end
C_AuctionHouse.GetBrowseResults = function()
	local results = {}
	for index = 1, browseDelivered do
		results[index] = BrowseResult(M.browse[index])
	end
	return results
end
C_AuctionHouse.GetNumCommoditySearchResults = function(itemID) return #ActiveListings(itemID) end
C_AuctionHouse.GetCommoditySearchResultInfo = function(itemID, index)
	local listing = ActiveListings(itemID)[index]
	return listing and { itemID = itemID, quantity = listing[1], unitPrice = listing[2], auctionID = index,
		numOwnerItems = listing.own or 0, owners = {}, totalNumberOfOwners = listing.sellers or 1, containsOwnerItem = (listing.own or 0) > 0,
		containsAccountItem = false }
end
C_AuctionHouse.GetNumItemSearchResults = function(itemKey) return #ActiveListings(itemKey.itemID) end
C_AuctionHouse.GetItemSearchResultInfo = function(itemKey, index)
	local listing = ActiveListings(itemKey.itemID)[index]
	return listing and { itemKey = itemKey, auctionID = 100 + index, quantity = listing[1], buyoutAmount = listing[2],
		owners = {}, totalNumberOfOwners = 1, timeLeft = 0, containsOwnerItem = false, containsAccountItem = false,
		containsSocketedItem = false }
end
C_AuctionHouse.StartCommoditiesPurchase = function(itemID, quantity)
	assert(type(itemID) == "number" and type(quantity) == "number", "StartCommoditiesPurchase: itemID, quantity expected")
	M.ahPending = { itemID = itemID, quantity = quantity }
	local total, left = 0, quantity
	for _, listing in ipairs(ActiveListings(itemID)) do
		local take = math.min(left, listing[1] - (listing.own or 0))
		total, left = total + take * listing[2], left - take
	end
	M.Schedule(0.2, function()
		M.FireEvent("COMMODITY_PRICE_UPDATED", math.floor(total / quantity), total)
	end)
end
C_AuctionHouse.ConfirmCommoditiesPurchase = function(itemID, quantity)
	assert(M.ahPending and M.ahPending.itemID == itemID and M.ahPending.quantity == quantity,
		"ConfirmCommoditiesPurchase: not the started purchase")
	M.ahPending = nil
	M.Schedule(0.2, function()
		if M.ahPurchaseFails then
			M.ahPurchaseFails = nil
			M.FireEvent("COMMODITY_PURCHASE_FAILED")
			return
		end
		TakeFromListings(itemID, quantity)
		M.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
		M.FireEvent("BAG_UPDATE_DELAYED")
	end)
end
C_AuctionHouse.CancelCommoditiesPurchase = function()
	M.ahPending = nil
	M.ahCancelled = (M.ahCancelled or 0) + 1
end
C_AuctionHouse.PlaceBid = function(auctionID, bidAmount)
	assert(type(auctionID) == "number" and type(bidAmount) == "number", "PlaceBid: auctionID, bidAmount expected")
	M.ahBids = M.ahBids or {}
	table.insert(M.ahBids, { auctionID = auctionID, amount = bidAmount })
	M.Schedule(0.2, function()
		for itemID in pairs(M.ahNotCommodity) do
			local listing = ActiveListings(itemID)[auctionID - 100]
			if listing then
				M.bags[itemID] = (M.bags[itemID] or 0) + listing[1]
				listing[1] = 0
			end
		end
		M.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", auctionID)
		M.FireEvent("BAG_UPDATE_DELAYED")
	end)
end

-- Simulates Blizzard_Professions loading the first time a profession is opened:
-- ProfessionsFrame.CraftingPage.SchematicForm with Reagents / OptionalReagents
-- containers and Init(recipeInfo), which lays out the reagents.
function M.LoadProfessionsUI()
	local frame = NewWidget("Frame", "ProfessionsFrame", UIParent)
	frame.CraftingPage = NewWidget("Frame", nil, frame)
	local form = NewWidget("Frame", nil, frame.CraftingPage)
	frame.CraftingPage.SchematicForm = form
	form.Reagents = NewWidget("Frame", nil, form)
	form.OptionalReagents = NewWidget("Frame", nil, form)
	form.OptionalReagents:Hide()
	form.Init = function(self, recipeInfo)
		self.recipeInfo = recipeInfo
	end
	M.loadedAddons.Blizzard_Professions = true
	M.FireEvent("ADDON_LOADED", "Blizzard_Professions")
end

-- Simulates Blizzard_AuctionHouseUI loading the first time an auctioneer is visited.
function M.LoadAuctionHouseUI()
	local frame = NewWidget("Frame", "AuctionHouseFrame", UIParent)
	frame:Hide()
	frame:SetSize(800, 538)
	frame.Tabs = {}
	for i = 1, 3 do
		frame.Tabs[i] = CreateFrame("Button", nil, frame, "AuctionHouseFrameDisplayModeTabTemplate")
	end
	for _, key in ipairs({ "CommoditiesBuyFrame", "ItemBuyFrame", "CommoditiesSellFrame", "ItemSellFrame" }) do
		frame[key] = CreateFrame("Frame", nil, frame)
		frame[key]:Hide()
	end
	frame.SetDisplayMode = function(self, displayMode)
		assert(type(displayMode) == "table", "SetDisplayMode: display mode table expected")
		self.displayMode = displayMode
	end
	frame.SetTitle = function(self, title)
		self.__title = title
	end
	M.loadedAddons.Blizzard_AuctionHouseUI = true
	M.FireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
end

function M.OpenAuctionHouse()
	AuctionHouseFrame:Show()
	AuctionHouseFrame:SetDisplayMode({ "CategoriesList", "SearchBar", "BrowseResultsFrame" })
	M.FireEvent("AUCTION_HOUSE_SHOW")
end

function M.CloseAuctionHouse()
	AuctionHouseFrame:Hide()
	M.FireEvent("AUCTION_HOUSE_CLOSED")
end

-- EllesmereUI's skin registration: kept, so a test can hand over a facade.
M.skins = {}
rawset(_G, "EllesmereUI", {
	RegisterSkin = function(name, apply)
		assert(type(name) == "string" and type(apply) == "function", "RegisterSkin: name and function expected")
		M.skins[name] = apply
	end,
})

define("C_Timer", {
	After = function(delay, callback)
		assert(type(delay) == "number" and type(callback) == "function", "C_Timer.After: delay and callback expected")
		M.Schedule(delay, callback)
	end,
})

-- Item data. Items in M.pendingItems behave like uncached items: they return
-- nil until requested, then arrive with GET_ITEM_INFO_RECEIVED.
M.items = {
	[2589] = { name = "Linen Cloth", quality = 1, icon = 132889, sellPrice = 13 },
	[2996] = { name = "Bolt of Linen Cloth", quality = 1, icon = 132889, sellPrice = 25 },
	[2320] = { name = "Coarse Thread", quality = 1, icon = 132912, sellPrice = 2 },
	[6948] = { name = "Hearthstone", quality = 1, icon = 134414, sellPrice = 0 },
	[4306] = { name = "Silk Cloth", quality = 1, icon = 132905, sellPrice = 38 },
}

local function ResolveItem(item)
	if type(item) == "number" then
		return item
	end
	assert(type(item) == "string", "item ID, link or name expected")
	local id = item:match("item:(%d+)")
	if id then
		return tonumber(id)
	end
	for itemID, data in pairs(M.items) do
		if data.name == item and not M.pendingItems[itemID] then
			return itemID
		end
	end
end

local function ItemLink(itemID)
	return ("|cffffffff|Hitem:%d::::::::60:::::|h[%s]|h|r"):format(itemID, M.items[itemID].name)
end

-- Gear: M.gear[itemID] = { slot = inventory type, classID, subclassID, level =
-- required, itemLevel, stats = { [stat key] = value }, classes = "Mage, Priest" }.
-- M.equipped[equipment slot] = itemID. M.suffixes[n] = { name, bonus,
-- lines = { "+5 Stamina" }, stats = { [stat key] = value } }.
M.gear, M.equipped, M.suffixes = {}, {}, {}
M.class = "WARRIOR"
define("UnitClass", function(unit)
	assert(type(unit) == "string", "UnitClass: unit token expected")
	return M.className or M.class:sub(1, 1) .. M.class:sub(2):lower(), M.class, 1
end)
-- M.classNames: { [false] = { WARRIOR = name for men }, [true] = { WARRIOR = name for women } }.
M.classNames = { [false] = {}, [true] = {} }
define("LocalizedClassList", function(isFemale)
	assert(type(isFemale) == "boolean", "LocalizedClassList: isFemale expected")
	return M.classNames[isFemale]
end)
M.canDualWield = true
define("CanDualWield", function() return M.canDualWield end)
define("GetInventoryItemLink", function(unit, slot)
	assert(unit == "player" and type(slot) == "number", "GetInventoryItemLink: unit and slot expected")
	local worn = M.equipped[slot] -- an item ID, or a link
	return type(worn) == "number" and ItemLink(worn) or worn
end)
define("ITEM_CLASSES_ALLOWED", "Classes: %s")
define("ITEM_SPELL_TRIGGER_ONEQUIP", "Equip:")
define("LIST_DELIMITER", ",")
define("PLAYER_LIST_DELIMITER", ", ")
for key, label in pairs({
	CATEGORY_WEAPONS = "Weapons", CATEGORY_ARMOR = "Armor", SUBCATEGORY_ONE_HANDED = "One-Handed", SUBCATEGORY_TWO_HANDED = "Two-Handed",
	SUBCATEGORY_RANGED = "Ranged", SUBCATEGORY_RELIC = "Relic", SUBCATEGORY_CLOAK = "Cloak", SUBCATEGORY_MISCELLANEOUS = "Miscellaneous",
}) do
	define("AUCTION_" .. key, label)
end
define("RESISTANCE0_NAME", "Armor")
for key, label in pairs({
	STRENGTH = "Strength", AGILITY = "Agility", STAMINA = "Stamina", INTELLECT = "Intellect", SPIRIT = "Spirit",
	ATTACK_POWER = "Attack Power", MELEE_ATTACK_POWER = "Melee Attack Power", RANGED_ATTACK_POWER = "Ranged Attack Power",
	FERAL_ATTACK_POWER = "Feral Attack Power", CRIT_RATING = "Critical Strike", CRIT_MELEE_RATING = "Melee Critical Strike",
	CRIT_RANGED_RATING = "Ranged Critical Strike", CRIT_SPELL_RATING = "Spell Critical Strike", HIT_RATING = "Hit",
	HIT_MELEE_RATING = "Melee Hit", HIT_RANGED_RATING = "Ranged Hit", HIT_SPELL_RATING = "Spell Hit", HASTE_RATING = "Haste",
	SPELL_POWER = "Spell Power", SPELL_DAMAGE_DONE = "Bonus Damage", SPELL_HEALING_DONE = "Bonus Healing",
	ARCANE_DAMAGE_DONE = "Arcane Damage", FIRE_DAMAGE_DONE = "Fire Damage", FROST_DAMAGE_DONE = "Frost Damage",
	NATURE_DAMAGE_DONE = "Nature Damage", SHADOW_DAMAGE_DONE = "Shadow Damage", HOLY_DAMAGE_DONE = "Holy Damage",
	MANA_REGENERATION = "Mana Regeneration", POWER_REGEN0 = "Mana Per 5 Sec.", DEFENSE_SKILL_RATING = "Defense",
	DODGE_RATING = "Dodge", PARRY_RATING = "Parry", BLOCK_RATING = "Block", BLOCK_VALUE = "Block Value",
	EXTRA_ARMOR = "Bonus Armor", DAMAGE_PER_SECOND = "Damage Per Second",
}) do
	define("ITEM_MOD_" .. key .. "_SHORT", label)
end
local function TooltipData(itemID, lines, hyperlink)
	local gear = M.gear[itemID]
	local data = { hyperlink = hyperlink, lines = { { leftText = M.items[itemID] and M.items[itemID].name or "" } } }
	if gear and gear.classes then
		table.insert(data.lines, { leftText = (ITEM_CLASSES_ALLOWED:gsub("%%s", gear.classes)) })
	end
	for _, line in ipairs(lines or {}) do
		table.insert(data.lines, { leftText = line })
	end
	return data
end
define("C_TooltipInfo", {
	GetItemByID = function(itemID)
		assert(type(itemID) == "number", "GetItemByID: itemID expected")
		return TooltipData(itemID)
	end,
	GetHyperlink = function(link)
		for _, suffix in pairs(M.suffixes) do
			if suffix.bonus and link:find(":1:" .. suffix.bonus .. ":", 1, true) then
				return TooltipData(tonumber(link:match("item:(%d+)")), suffix.lines, link)
			end
		end
		return TooltipData(tonumber(link:match("item:(%d+)")), nil, link)
	end,
	GetItemKey = function(itemID, itemLevel, itemSuffix)
		assert(type(itemID) == "number" and type(itemLevel) == "number" and type(itemSuffix) == "number",
			"GetItemKey: itemID, itemLevel and itemSuffix expected")
		-- Seen in game: a variant's key gives the plain item.
		return TooltipData(itemID, nil, ("|Hitem:%d::::::::60|h[x]|h"):format(itemID))
	end,
})

M.itemClasses = {} -- [itemID] = Enum.ItemClass (2 weapon, 4 armour); others are trade goods
define("C_Item", {
	GetItemInfo = function(item)
		local itemID = ResolveItem(item)
		local data = itemID and M.items[itemID]
		if not data or M.pendingItems[itemID] then
			return nil
		end
		local gear = M.gear[itemID]
		if gear then
			return data.name, ItemLink(itemID), data.quality, gear.itemLevel, gear.level, "Gear", "Gear", 1, "INVTYPE_HEAD",
				data.icon, data.sellPrice, gear.classID, gear.subclassID, data.bindType or 0, 0, nil, false
		end
		return data.name, ItemLink(itemID), data.quality, 10, 1, "Tradeskill", "Cloth", 200, "",
			data.icon, data.sellPrice, 7, 5, data.bindType or 0, 0, nil, true
	end,
	GetItemInfoInstant = function(item)
		local itemID = ResolveItem(item)
		local classID = M.itemClasses[itemID]
		if itemID and (M.items[itemID] or classID) then
			return itemID, "Tradeskill", "Cloth", "", M.items[itemID] and M.items[itemID].icon, classID or 7, 5
		end
	end,
	RequestLoadItemDataByID = function(itemID)
		assert(type(itemID) == "number", "RequestLoadItemDataByID: itemID expected")
		-- The data arrives later, together with the event, as in the client.
		if M.pendingItems[itemID] and not M.loadingItems[itemID] then
			M.loadingItems[itemID] = true
			M.Schedule(0, function()
				M.pendingItems[itemID] = nil
				M.loadingItems[itemID] = nil
				M.FireEvent("GET_ITEM_INFO_RECEIVED", itemID, true)
			end)
		end
	end,
	GetItemInventoryTypeByID = function(itemID) return M.gear[itemID] and M.gear[itemID].slot or 0 end,
	GetItemStats = function(link)
		assert(type(link) == "string", "GetItemStats: link expected")
		local gear = M.gear[ResolveItem(link)]
		local stats = {}
		for key, value in pairs(gear and gear.stats or {}) do
			stats[key] = value
		end
		-- Seen in game: a variant's link gives its suffix's stats too.
		for _, suffix in pairs(M.suffixes) do
			if suffix.bonus and link:find(":1:" .. suffix.bonus .. ":", 1, true) then
				for key, value in pairs(suffix.stats or {}) do
					stats[key] = (stats[key] or 0) + value
				end
			end
		end
		return gear and stats
	end,
	GetItemInventorySlotInfo = function(slot)
		assert(type(slot) == "number", "GetItemInventorySlotInfo: inventory type expected")
		return "Slot " .. slot
	end,
	GetItemSubClassInfo = function(classID, subclassID) return "Type " .. classID .. "." .. subclassID, false end,
	GetItemIconByID = function(itemID)
		return M.items[itemID] and M.items[itemID].icon or 134400
	end,
	GetItemNameByID = function(itemID)
		return M.items[itemID] and not M.pendingItems[itemID] and M.items[itemID].name or nil
	end,
	GetItemQualityByID = function(itemID)
		return M.items[itemID] and M.items[itemID].quality or nil
	end,
	GetItemQualityColor = function(quality)
		assert(type(quality) == "number", "GetItemQualityColor: quality expected")
		return 1, 1, 1, "ffffffff"
	end,
	DoesItemExistByID = function(itemID)
		assert(type(itemID) == "number", "DoesItemExistByID: itemID expected")
		return M.items[itemID] ~= nil
	end,
})

---------------------------------------------------------------------------
-- Game version, professions window, merchants, maps
---------------------------------------------------------------------------

M.build = "71619" -- the client build, a string like the game's
define("GetBuildInfo", function()
	return "1.60.1", M.build, "Dec 22 2026", 16001
end)

define("UnitName", function() return "Tester", nil end)

M.faction = "Horde"
define("UnitFactionGroup", function(unit)
	return M.faction, M.faction
end)

M.level = 60
define("UnitLevel", function(unit)
	assert(type(unit) == "string", "UnitLevel: unit token expected")
	return M.level
end)

-- The open profession window: M.tradeSkill = { professionID, name, recipes = { [recipeID] = learned } }
M.tradeSkill = nil
M.schematics = {} -- [recipeID] = schematic table for recipes missing from the generated data
define("C_TradeSkillUI", {
	IsTradeSkillReady = function() return M.tradeSkill ~= nil end,
	IsTradeSkillLinked = function() return false end,
	IsTradeSkillGuild = function() return false end,
	IsNPCCrafting = function() return false end,
	-- Like Forever: the child profession identifies the window (its parent is
	-- the profession); the base info carries no profession ID.
	GetChildProfessionInfo = function()
		local open = M.tradeSkill
		if not open or open.anonymous then
			return { professionID = 0 } -- some Forever windows report nothing
		end
		return { professionID = open.childID or 2830, professionName = "Classic " .. open.name,
			parentProfessionID = open.professionID, parentProfessionName = open.name }
	end,
	GetBaseProfessionInfo = function()
		return { professionID = 0 }
	end,
	GetAllRecipeIDs = function()
		local ids = {}
		for recipeID in pairs(M.tradeSkill and M.tradeSkill.recipes or {}) do
			ids[#ids + 1] = recipeID
		end
		return ids
	end,
	GetRecipeInfo = function(recipeID)
		local learned = M.tradeSkill and M.tradeSkill.recipes[recipeID]
		if learned == nil then return nil end
		-- M.tradeSkill.colors[recipeID] = { difficulty (0 orange .. 3 grey), skillUps }
		local color = M.tradeSkill.colors and M.tradeSkill.colors[recipeID]
		return { recipeID = recipeID, learned = learned, favorite = M.nativeFavorites[recipeID] == true,
			relativeDifficulty = color and color[1], numSkillUps = color and color[2] or 1 }
	end,
	GetProfessionInfoByRecipeID = function(recipeID)
		local skillLine = M.recipeProfessions[recipeID]
		return skillLine and { professionID = 9000 + skillLine, parentProfessionID = skillLine } or { professionID = 0 }
	end,
	GetRecipeSchematic = function(recipeID, isRecraft)
		assert(isRecraft == false, "GetRecipeSchematic: isRecraft expected")
		return M.schematics[recipeID]
	end,
})

-- The open merchant: M.merchant = { { itemID, price, stackCount, hasExtendedCost, numAvailable }, ... }
-- (numAvailable -1, the default, for unlimited stock)
M.merchant = {}
define("GetMerchantNumItems", function() return #M.merchant end)
define("GetMerchantItemID", function(index) return M.merchant[index] and M.merchant[index][1] end)
define("C_MerchantFrame", {
	GetItemInfo = function(index)
		local entry = M.merchant[index]
		return entry and { price = entry[2], stackCount = entry[3] or 1, hasExtendedCost = entry[4] or false,
			numAvailable = entry[5] or -1 } or nil
	end,
})
-- The NPC whose window is open (merchant, trainer): M.npcID, nil for none.
M.npcID = nil
define("UnitGUID", function(unit)
	assert(type(unit) == "string", "UnitGUID: unit token expected")
	if unit == "player" then
		return M.playerGUID
	end
	if unit == "npc" and M.npcID then
		return ("Creature-0-5251-0-12-%d-00004F8A2B"):format(M.npcID)
	end
	return nil
end)

M.areas = { [1637] = "Orgrimmar", [17] = "The Barrens", [209] = "Shadowfang Keep", [1519] = "Stormwind City" }
M.waypoints = {}
define("C_Map", {
	GetAreaInfo = function(areaID) return M.areas[areaID] end,
	CanSetUserWaypointOnMap = function(uiMapID) return type(uiMapID) == "number" end,
	SetUserWaypoint = function(point)
		assert(type(point) == "table" and point.uiMapID, "SetUserWaypoint: UiMapPoint expected")
		table.insert(M.waypoints, point)
	end,
})
define("C_SuperTrack", { SetSuperTrackedUserWaypoint = function(enabled) M.superTracked = enabled end })
define("UiMapPoint", {
	CreateFromCoordinates = function(uiMapID, x, y)
		assert(x >= 0 and x <= 1 and y >= 0 and y <= 1, "UiMapPoint: coordinates must be 0..1")
		return { uiMapID = uiMapID, x = x, y = y }
	end,
})
define("ButtonFrameTemplate_HidePortrait", function(frame)
	assert(frame.Inset, "ButtonFrameTemplate_HidePortrait: ButtonFrameTemplate frame expected")
	frame.__portrait = false
end)
define("ButtonFrameTemplate_ShowPortrait", function(frame)
	assert(frame.Inset, "ButtonFrameTemplate_ShowPortrait: ButtonFrameTemplate frame expected")
	frame.__portrait = true
end)
-- A font object of FrameXML (their methods aren't in the API lists).
rawset(_G, "GameFontNormal", { GetTextColor = function() return 1, 0.82, 0, 1 end })
define("C_UI", { Reload = function() M.reloads = (M.reloads or 0) + 1 end })
define("CreateColor", function(r, g, b, a)
	assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "CreateColor: r, g, b expected")
	return { r = r, g = g, b = b, a = a }
end)

-- The spellbook: recipe spells this character knows.
M.knownSpells = {}
M.recipeProfessions = {} -- [recipeID] = skillLine, for recipes outside the generated data
define("C_SpellBook", {
	IsSpellKnown = function(spellID)
		assert(type(spellID) == "number", "IsSpellKnown: spell ID expected")
		return M.knownSpells[spellID] == true
	end,
})

---------------------------------------------------------------------------
-- Key bindings and popups
---------------------------------------------------------------------------

function Widget:GetStringWidth()
	return #(self.__text or "") * 7
end

-- Wrapped text: about 7 px per character, 14 px per line.
function Widget:GetStringHeight()
	local width = self.__width and self.__width > 0 and self.__width or 400
	return math.max(1, math.ceil(#(self.__text or "") * 7 / width)) * 14
end

M.bindings = {}      -- [key] = action
M.bindingsSaved = 0
M.modifiers = {}     -- alt / ctrl / shift held
M.inCombat = false
define("GetBindingKey", function(action)
	local keys = {}
	for key, bound in pairs(M.bindings) do
		if bound == action then keys[#keys + 1] = key end
	end
	table.sort(keys)
	return unpack(keys)
end)
define("GetBindingAction", function(key) return M.bindings[key] or "" end)
define("SetBinding", function(key, action)
	assert(type(key) == "string", "SetBinding: key expected")
	M.bindings[key] = action
	return true
end)
define("SaveBindings", function(set)
	assert(set == 1 or set == 2, "SaveBindings: binding set expected")
	M.bindingsSaved = M.bindingsSaved + 1
end)
define("GetCurrentBindingSet", function() return 2 end)
define("GetBindingText", function(key)
	return (key:gsub("CTRL%-", "Ctrl-"):gsub("SHIFT%-", "Shift-"):gsub("ALT%-", "Alt-"))
end)
define("InCombatLockdown", function() return M.inCombat end)
define("IsAltKeyDown", function() return M.modifiers.alt or false end)
define("IsControlKeyDown", function() return M.modifiers.ctrl or false end)
define("IsShiftKeyDown", function() return M.modifiers.shift or false end)
define("NOT_BOUND", "Not Bound")
define("YES", "Yes")
define("OKAY", "Okay")
define("CANCEL", "Cancel")
define("NO", "No")

-- Popups: M.lastPopup holds the shown dialog; M.AcceptPopup() clicks Yes.
define("StaticPopupDialogs", {})
define("StaticPopup_Show", function(which, text1, text2, data)
	local dialog = assert(StaticPopupDialogs[which], "StaticPopup_Show: unknown dialog " .. tostring(which))
	M.lastPopup = { dialog = dialog, text = dialog.text:format(text1, text2), data = data }
	return {}
end)
-- M.AcceptPopup(text) types `text` into a dialog's edit box first (else
-- the box keeps the text OnShow put there).
function M.AcceptPopup(text)
	local popup = assert(M.lastPopup, "no popup shown")
	M.lastPopup = nil
	local box = { text = "" }
	function box:SetText(value) self.text = value end
	function box:GetText() return self.text end
	function box:SetNumeric() end
	function box:HighlightText() end
	local dialog = { GetEditBox = function() return box end, Hide = function() end }
	if popup.dialog.hasEditBox and popup.dialog.OnShow then
		popup.dialog.OnShow(dialog, popup.data)
	end
	if text then
		box.text = text
	end
	if popup.dialog.OnAccept then -- notices only have an OK button
		popup.dialog.OnAccept(dialog, popup.data)
	end
end

-- Item tooltips: post-call hooks, and lines added to GameTooltip ("left|right").
M.tooltipPostCalls = {}
M.tooltipLines = {}
define("Enum", { TooltipDataType = { Item = 0, Spell = 1, Unit = 2 },
	GameRule = { HardcoreRuleset = 10, PvPRuleset = 213, RPRuleset = 214 },
	LootSlotType = { None = 0, Item = 1, Money = 2, Currency = 3 } })
define("TooltipDataProcessor", {
	AddTooltipPostCall = function(tooltipType, func)
		assert(type(func) == "function", "AddTooltipPostCall: function expected")
		M.tooltipPostCalls[tooltipType] = func
	end,
})
-- Right texts are recorded without trailing spaces (M.tooltipRightTexts keeps them).
M.tooltipRightTexts = {}
GameTooltip.AddDoubleLine = function(self, left, right)
	table.insert(M.tooltipLines, tostring(left) .. "|" .. tostring(right):gsub(" +$", ""))
	table.insert(M.tooltipRightTexts, tostring(right))
end
-- Its line font strings (GameTooltipTextLeft1, GameTooltipTextRight1...),
-- centred like Forever's right column; NumLines counts the price lines.
for line = 1, 30 do
	define("GameTooltipTextLeft" .. line, NewWidget("FontString", "GameTooltipTextLeft" .. line, GameTooltip))
	define("GameTooltipTextRight" .. line, NewWidget("FontString", "GameTooltipTextRight" .. line, GameTooltip))
end
GameTooltip.NumLines = function(self)
	return #M.tooltipLines
end
-- Single-column lines go to M.tooltipTexts, so M.tooltipLines keeps counting price lines.
M.tooltipTexts = {}
GameTooltip.AddLine = function(self, text)
	table.insert(M.tooltipTexts, tostring(text))
end
-- The tooltip's data source (TooltipDataHandlerMixin): M.tooltipInfo = { getterName,
-- getterArgs }. Rebuilding runs the item post-call again with M.tooltipData.
M.tooltipInfo = nil
M.tooltipRebuilds = 0
GameTooltip.GetPrimaryTooltipInfo = function(self)
	return M.tooltipInfo
end
GameTooltip.RebuildFromTooltipInfo = function(self)
	M.tooltipRebuilds = M.tooltipRebuilds + 1
	M.tooltipLines = {}
	M.tooltipPostCalls[Enum.TooltipDataType.Item](self, M.tooltipData)
end
-- Bag contents: M.containerItems[bag][slot] = { itemID, stackCount, isBound };
-- every bag has M.bagSlots slots.
M.containerItems = {}
M.bagSlots = 16
define("C_Container", {
	GetContainerItemInfo = function(bag, slot)
		assert(type(bag) == "number" and type(slot) == "number", "GetContainerItemInfo: bag, slot expected")
		local item = M.containerItems[bag] and M.containerItems[bag][slot]
		return item and { itemID = item[1], stackCount = item[2], isBound = item[3] or false, hyperlink = item[4] }
	end,
	GetContainerNumSlots = function(bag)
		assert(type(bag) == "number", "GetContainerNumSlots: bag expected")
		return M.bagSlots
	end,
})

-- The loot window: M.loot = { { itemID, count } | { money = copper }, ... }.
M.loot = {}
define("GetNumLootItems", function() return #M.loot end)
define("GetLootSlotType", function(slot)
	local entry = M.loot[slot]
	return entry and (entry.money and Enum.LootSlotType.Money or Enum.LootSlotType.Item) or Enum.LootSlotType.None
end)
define("GetLootSlotLink", function(slot)
	local entry = M.loot[slot]
	return entry and not entry.money and ("|cffffffff|Hitem:%d::::::::|h[Item]|h|r"):format(entry[1]) or nil
end)
define("GetLootSlotInfo", function(slot)
	local entry = M.loot[slot]
	return 134400, "Item", entry and (entry[2] or 1) or 0
end)
-- Where a slot's loot comes from: M.lootFrom (a GUID), or the entry's own `from`.
M.lootFrom = nil
M.fishing = false
define("GetLootSourceInfo", function(slot)
	assert(type(slot) == "number", "GetLootSourceInfo: slot expected")
	local entry = M.loot[slot]
	return entry and (entry.from or M.lootFrom) or nil, entry and 1 or nil
end)
define("IsFishingLoot", function() return M.fishing end)

---------------------------------------------------------------------------
-- Gold, mail, repairs, the server's clock
---------------------------------------------------------------------------

M.money = 100000
M.playerGUID = "Player-5210-0A000001"
M.zone = "Westfall"
M.afk = false
M.serverOffset = 0 -- the server's time zone, in seconds from UTC
M.secret = {}      -- values the game hides from addons: [value] = true
M.repairMode, M.repairCost = false, 0
define("GetMoney", function() return M.money end)
define("issecretvalue", function(value) return value ~= nil and M.secret[value] == true end)
define("GetServerTime", function() return M.now end)
define("C_DateAndTime", { GetServerTimeLocal = function() return M.now + M.serverOffset end })
define("date", function(format, seconds)
	assert(format == "!*t" and type(seconds) == "number", "date: only the server's days are formatted")
	-- Civil date of a day number (Howard Hinnant's algorithm).
	local z = math.floor(seconds / 86400) + 719468
	local era = math.floor(z / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local month = mp < 10 and mp + 3 or mp - 9
	return { day = doy - math.floor((153 * mp + 2) / 5) + 1, month = month, year = yoe + era * 400 + (month <= 2 and 1 or 0) }
end)
define("FormatShortDate", function(day, month, year)
	assert(type(day) == "number" and type(month) == "number" and type(year) == "number", "FormatShortDate: day, month, year")
	return ("%d/%02d/%02d"):format(month, day, year % 100)
end)
define("GetRealZoneText", function() return M.zone end)
define("UnitIsAFK", function(unit)
	assert(unit == "player", "UnitIsAFK: unit expected")
	return M.afk
end)

-- M.mail = { { subject, money, cod = copper, invoice = "seller", canReply = true }, ... }
M.mail = {}
define("GetInboxNumItems", function() return #M.mail, #M.mail end)
define("GetInboxHeaderInfo", function(index)
	local mail = M.mail[index]
	if mail then
		return 134400, 134400, "Sender", mail[1], mail[2], mail.cod or 0, 30, nil, false, false, false, mail.canReply or false
	end
end)
define("GetInboxInvoiceInfo", function(index)
	local mail = M.mail[index]
	if mail and mail.invoice then
		return mail.invoice, "Item", nil, mail[2], mail[2], 0, 0
	end
end)
define("TakeInboxMoney", function(index) assert(type(index) == "number", "TakeInboxMoney: index expected") end)
define("TakeInboxItem", function(index, attachment) assert(type(index) == "number", "TakeInboxItem: index expected") end)
define("AutoLootMailItem", function(index) assert(type(index) == "number", "AutoLootMailItem: index expected") end)
define("InRepairMode", function() return M.repairMode end)
define("GetRepairAllCost", function() return M.repairCost, M.repairCost > 0 end)
define("RepairAllItems", function() end)

-- The client's messages, in its language (GlobalStrings).
local SPANISH_MESSAGES = {
	ERR_QUEST_REWARD_MONEY_S = "Recibido %s.",
	YOU_LOOT_MONEY = "Despojas %s", YOU_LOOT_MONEY_GUILD = "Obtienes %s (%s depositado en el banco de hermandad)", YOU_LOOT_MONEY_MOD = "Despojas %s (+%s)",
	LOOT_MONEY_SPLIT = "Tu parte del botín es %s.", LOOT_MONEY_SPLIT_GUILD = "Tu parte del botín es %s. (%s depositado en el banco de hermandad)",
	LOOT_MONEY_SPLIT_MOD = "Tu parte del botín es %s (+%s).",
	GOLD_AMOUNT = "%d Oro", SILVER_AMOUNT = "%d Plata", COPPER_AMOUNT = "%d Cobre",
	LOOT_ITEM_SELF = "Recibes botín: %s", LOOT_ITEM_SELF_MULTIPLE = "Recibes botín: %s x%d",
	LOOT_ITEM_BONUS_ROLL_SELF = "Recibes bonus de botín: %s", LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE = "Recibes bonus de botín: %s x%d",
	LOOT_ITEM_PUSHED_SELF = "Recibes: %s", LOOT_ITEM_PUSHED_SELF_MULTIPLE = "Recibes: %s x%d",
	AUCTION_SOLD_MAIL_SUBJECT = "Subasta lograda: %s", AUCTION_OUTBID_MAIL_SUBJECT = "Pujar por %s",
	AUCTION_REMOVED_MAIL_SUBJECT = "Subasta cancelada: %s", AUCTION_EXPIRED_MAIL_SUBJECT = "Subasta terminada: %s",
}
local MESSAGES = {
	ERR_QUEST_REWARD_MONEY_S = "Received %s.",
	YOU_LOOT_MONEY = "You loot %s", YOU_LOOT_MONEY_GUILD = "You loot %s (%s deposited to guild bank)", YOU_LOOT_MONEY_MOD = "You loot %s (+%s)",
	LOOT_MONEY_SPLIT = "Your share of the loot is %s.", LOOT_MONEY_SPLIT_GUILD = "Your share of the loot is %s. (%s deposited to guild bank)",
	LOOT_MONEY_SPLIT_MOD = "Your share of the loot is %s (+%s)",
	GOLD_AMOUNT = "%d Gold", SILVER_AMOUNT = "%d Silver", COPPER_AMOUNT = "%d Copper",
	LOOT_ITEM_SELF = "You receive loot: %s", LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d",
	LOOT_ITEM_BONUS_ROLL_SELF = "You receive bonus loot: %s", LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE = "You receive bonus loot: %sx%d",
	LOOT_ITEM_PUSHED_SELF = "You receive item: %s", LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d",
	AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s", AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s",
	AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s", AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s",
}
for name, text in pairs(MESSAGES) do
	define(name, text)
end
function M.UseSpanishMessages()
	for name, text in pairs(SPANISH_MESSAGES) do
		rawset(_G, name, text)
	end
end
define("ERR_INV_FULL", "Inventory is full.")

-- Bag slot buttons on screen: a bag UI's item buttons answer GetBagID and GetID.
-- M.CreateBagButton(bag, slot) adds one; OpenAllBags shows the ones from M.closedBagButtons.
M.bagsOpened = 0
M.closedBagButtons = {}
function M.CreateBagButton(bag, slot, hidden)
	local button = CreateFrame("Button", nil, UIParent)
	button.GetBagID = function() return bag end
	button:SetID(slot)
	if hidden then
		button:Hide()
		table.insert(M.closedBagButtons, button)
	end
	return button
end
define("OpenAllBags", function()
	M.bagsOpened = M.bagsOpened + 1
	for _, button in ipairs(M.closedBagButtons) do button:Show() end
end)
define("EnumerateFrames", function(current)
	local index = 0
	if current then
		for i, frame in ipairs(M.frames) do
			if frame == current then index = i break end
		end
	end
	return M.frames[index + 1]
end)
define("ITEM_SOULBOUND", "Soulbound")
define("ITEM_BIND_ON_PICKUP", "Binds when picked up")
define("ITEM_BIND_QUEST", "Quest Item")
define("ITEM_ACCOUNTBOUND", "Account bound")
define("ITEM_BNETACCOUNTBOUND", "Account bound")

-- Client language and names the game knows in it (only used when locale ~= "enUS").
M.locale = "enUS"
define("GetLocale", function() return M.locale end)
M.spellNames = { [2963] = "Paño de lino" }
M.localizedItemNames = { [2589] = "Tela de lino" }
M.professionNames = { [197] = "Sastrería", [171] = "Alquimia" }
define("C_Spell", { GetSpellName = function(spellID) return M.spellNames[spellID] end })
C_TradeSkillUI.GetTradeSkillDisplayName = function(skillLineID) return M.professionNames[skillLineID] end

-- Recipe tracking (the objective tracker). M.trackRefuse makes the game
-- ignore new tracking, as it does for recipes the character can't craft.
M.tracked = {}
-- The professions window's favorites: M.nativeFavorites[recipeID] = true.
-- (Blizzard's UI only offers the star for learned recipes; SilkRoad checks that itself.)
M.nativeFavorites = {}
C_TradeSkillUI.IsRecipeFavorite = function(recipeID)
	assert(type(recipeID) == "number", "IsRecipeFavorite: recipeID expected")
	return M.nativeFavorites[recipeID] == true
end
C_TradeSkillUI.SetRecipeFavorite = function(recipeID, favorite)
	assert(type(recipeID) == "number" and type(favorite) == "boolean", "SetRecipeFavorite: recipeID, favorite expected")
	M.nativeFavorites[recipeID] = favorite or nil
	M.FireEvent("TRADE_SKILL_FAVORITES_CHANGED", favorite, recipeID)
end
-- The game's helper (Blizzard_FrameXMLUtil): false when it can't open the recipe.
define("ProfessionsUtil", {
	OpenProfessionFrameToRecipe = function(recipeID)
		assert(type(recipeID) == "number", "OpenProfessionFrameToRecipe: recipeID expected")
		if M.openRecipeFails then
			return false
		end
		M.openedRecipe = recipeID
		return true
	end,
})
C_TradeSkillUI.IsRecipeTracked = function(recipeID, isRecraft)
	assert(type(recipeID) == "number" and type(isRecraft) == "boolean", "IsRecipeTracked: recipeID, isRecraft expected")
	return M.tracked[recipeID] == true
end
C_TradeSkillUI.GetRecipesTracked = function(isRecraft)
	assert(type(isRecraft) == "boolean", "GetRecipesTracked: isRecraft expected")
	local list = {}
	for recipeID, tracked in pairs(M.tracked) do
		if tracked then list[#list + 1] = recipeID end
	end
	return list
end
C_TradeSkillUI.SetRecipeTracked = function(recipeID, tracked, isRecraft)
	assert(type(recipeID) == "number" and type(tracked) == "boolean" and type(isRecraft) == "boolean",
		"SetRecipeTracked: recipeID, tracked, isRecraft expected")
	if tracked and M.trackRefuse then
		return
	end
	M.tracked[recipeID] = tracked or nil
	M.FireEvent("TRACKED_RECIPE_UPDATE", recipeID, tracked)
end
local englishItemName = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(itemID)
	if M.locale ~= "enUS" then
		return M.localizedItemNames[itemID]
	end
	return englishItemName(itemID)
end

-- Like the client, a link with a suffix's bonus ID (M.suffixes[n].bonus) gives
-- the variant's full name.
local plainItemName = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(item)
	if type(item) == "number" then
		return plainItemName(item)
	end
	local itemID, bonus = item:match("item:(%d+)::::::::::::1:(%d+)")
	local name = plainItemName(tonumber(itemID or item:match("item:(%d+)")))
	for _, suffix in pairs(M.suffixes) do
		if name and bonus and suffix.bonus == tonumber(bonus) then
			return M.suffixFormat and M.suffixFormat(name, suffix.name) or name .. " " .. suffix.name
		end
	end
	return name
end
-- A link as the game gives them, with level, specialization and modifiers.
function M.VariantLink(itemID, suffix, bonus)
	bonus = bonus or suffix and M.suffixes[suffix].bonus
	return ("|cnIQ2:|Hitem:%d::::::::28:1488::1:%s:1:28:6874:::::|h[%s%s]|h|r"):format(itemID,
		bonus and "1:" .. bonus or "", plainItemName(itemID) or "", suffix and " " .. M.suffixes[suffix].name or "")
end

-- Items the character has (bags and bank): M.bags[itemID] = count.
M.bags = {}
C_Item.GetItemCount = function(itemID, includeBank, includeUses, includeReagentBank)
	assert(type(itemID) == "number", "GetItemCount: item ID expected")
	return M.bags[itemID] or 0
end

-- Maps and load-on-demand addons.
M.mapNames = {}
C_Map.GetMapInfo = function(uiMapID)
	return M.mapNames[uiMapID] and { name = M.mapNames[uiMapID] } or nil
end
define("C_Texture", {
	GetAtlasInfo = function(atlas)
		assert(type(atlas) == "string", "GetAtlasInfo: atlas name expected")
		if M.knownAtlases and not M.knownAtlases[atlas] then
			return nil
		end
		return { width = 64, height = 64, filename = atlas }
	end,
})
-- Explored areas the game hands out (only for maps SilkRoad's data lacks).
M.exploredMaps = {}
define("C_MapExplorationInfo", {
	GetExploredMapTextures = function(uiMapID)
		assert(type(uiMapID) == "number", "GetExploredMapTextures: map ID expected")
		return M.exploredMaps[uiMapID] or {}
	end,
})
-- Map art: every map has a Classic-sized zone map (1002 x 668 in 256-pixel
-- tiles, 4 x 3) unless M.noMapArt[uiMapID] is set.
M.noMapArt = {}
C_Map.GetMapArtLayers = function(uiMapID)
	assert(type(uiMapID) == "number", "GetMapArtLayers: map ID expected")
	if M.noMapArt[uiMapID] then
		return {}
	end
	return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256,
		minScale = 1, maxScale = 1, additionalZoomSteps = 0 } }
end
C_Map.GetMapArtLayerTextures = function(uiMapID, layerIndex)
	assert(type(uiMapID) == "number" and type(layerIndex) == "number", "GetMapArtLayerTextures: map ID and layer index expected")
	if M.noMapArt[uiMapID] then
		return {}
	end
	local textures = {}
	for i = 1, 12 do
		textures[i] = uiMapID * 100 + i
	end
	return textures
end
M.loadAddOnCalls = {}
C_AddOns.LoadAddOn = function(name)
	table.insert(M.loadAddOnCalls, name)
	return false, "MISSING"
end

-- World map and context menus.
define("OpenWorldMap", function(uiMapID)
	assert(type(uiMapID) == "number", "OpenWorldMap: map ID expected")
	M.openedMap = uiMapID
end)
define("MenuUtil", {
	CreateContextMenu = function(owner, generator)
		local root = NewMenuDescription()
		generator(owner, root)
		M.contextMenu = root
		return root
	end,
})
-- Clicks the n-th button of the last context menu (titles don't count),
-- or the button with that text.
function M.PickContextMenu(index)
	local buttons = {}
	for _, item in ipairs(M.contextMenu.items) do
		if item.kind == "button" then
			buttons[#buttons + 1] = item
			if item.text == index then index = #buttons end
		end
	end
	assert(buttons[index], "PickContextMenu: no button " .. tostring(index))
	buttons[index].a(buttons[index].data)
end
