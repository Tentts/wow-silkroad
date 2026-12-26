--[[ SilkRoad - UI/Skin.lua
	Gives SilkRoad's windows, boxes and controls the look chosen in Settings.
	Every factory (UI/Widgets.lua, DataTable, AuctionFrames) hands what it makes
	to SR.Skin:Add(kind, object, options), which draws the current theme on it now and
	again whenever the theme changes. The looks are data, in UI/Themes.lua.

	The game's own art is never changed for good: a theme makes it transparent and
	draws its own on top; leaving the theme hides that and brings the art back.

	EllesmereUI is the exception. It has its own way of skinning an addon's frames
	(SKINNING_API.md in that addon), in the player's colours, and no way back:
	leaving its look needs a /reload (NeedsReload). Without the addon, or with its
	third-party skinning turned off for SilkRoad, that look isn't available and
	choosing it gives the default one.

	Only SilkRoad's own frames are drawn on. Its tab buttons under the auction
	house sit in Blizzard's row, so they look like the rest of that row whatever
	the theme (WithEllesmere).
]]
local _, SR = ...
local L = SR.L
local Themes = SR.Themes

local Skin = SR:NewComponent("Skin")
Skin.entries = {}  -- { kind, object, options } of everything handed over
Skin.pending = {}  -- waiting for EllesmereUI
Skin.theme = Themes.list[Themes.NATIVE] -- the look on screen

local NO_OPTIONS = {}
local WINDOW_BORDER_LEVEL = 500 -- the game's own frame border, over the contents
local TITLE_HEIGHT = 22

function Skin:OnEnable()
	if EllesmereUI and EllesmereUI.RegisterSkin then
		EllesmereUI.RegisterSkin("SilkRoad", function(facade)
			self:Receive(facade)
		end)
	end
	SR:RegisterCallback("SETTING_CHANGED", function(_, path)
		if path == "theme" then
			self:Update()
			if self:NeedsReload() then
				SR.Widgets.Confirm(L.THEME_RELOAD_CONFIRM, SR.Game.ReloadUI)
			end
		end
	end)
	self:Update()
end

-- EllesmereUI hands over its skinning functions once, at login.
function Skin:Receive(facade)
	self.ellesmere = facade
	local pending = self.pending
	self.pending = {}
	for _, apply in ipairs(pending) do
		apply(facade)
	end
	self:Update()
end

---------------------------------------------------------------------------
-- Which theme
---------------------------------------------------------------------------

function Skin:IsAvailable(id)
	local theme = Themes.list[id]
	return theme ~= nil and (not theme.external or self.ellesmere ~= nil)
end

-- The theme the settings ask for: its id and its table. Unknown ones and those
-- that can't be used now count as the default; the setting itself is kept.
function Skin:GetTheme()
	local id = SR:GetSetting("theme")
	if not self:IsAvailable(id) then
		id = self:IsAvailable(Themes.EXTERNAL) and Themes.EXTERNAL or Themes.NATIVE
	end
	return id, Themes.list[id]
end

-- Whether the chosen theme only shows after a /reload.
function Skin:NeedsReload()
	return self.theme.external == true and self:GetTheme() ~= Themes.EXTERNAL
end

---------------------------------------------------------------------------
-- Drawing a theme's surfaces
---------------------------------------------------------------------------

local function Colored(texture, color)
	texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return texture
end

local function CreateFill(frame, surface, sublevel)
	local fill = frame:CreateTexture(nil, "BACKGROUND", nil, sublevel)
	if surface.color then
		return Colored(fill, surface.color)
	elseif surface.atlas then
		fill:SetAtlas(surface.atlas)
	elseif surface.tile then
		fill:SetTexture(surface.file, "REPEAT", "REPEAT")
		fill:SetHorizTile(true)
		fill:SetVertTile(true)
	else
		fill:SetTexture(surface.file)
	end
	if surface.coords then
		fill:SetTexCoord(unpack(surface.coords))
	end
	if surface.vertex then
		fill:SetVertexColor(unpack(surface.vertex))
	end
	fill:SetDesaturated(surface.desaturate and true or false)
	return fill
end

-- regions: everything drawn, so it can be hidden and shown again.
-- area(region, inset) anchors a region over the part of the frame to cover.
local function DrawSurface(frame, surface, sublevel, area, regions, borderLevel)
	local inset = surface.inset or 0
	local function Keep(region, space)
		area(region, space)
		regions[#regions + 1] = region
		return region
	end
	if surface.color or surface.file or surface.atlas then
		Keep(CreateFill(frame, surface, sublevel), inset)
	end
	if surface.shade then
		Keep(Colored(frame:CreateTexture(nil, "BACKGROUND", nil, sublevel + 1), surface.shade), inset)
	end
	if surface.gloss then
		local r, g, b, a = unpack(surface.gloss)
		local gloss = Keep(Colored(frame:CreateTexture(nil, "BACKGROUND", nil, sublevel + 2), { 1, 1, 1, 1 }), inset)
		gloss:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, a)) -- bottom, top
	end
	if surface.border then
		local border = surface.border
		local edge = Keep(CreateFrame("Frame", nil, frame, "BackdropTemplate"), -(border.outset or 0))
		edge:SetFrameLevel(borderLevel or frame:GetFrameLevel())
		edge:SetBackdrop({ edgeFile = border.file, edgeSize = border.size })
		edge:SetBackdropBorderColor(unpack(border.color))
	end
end

-- A window's border made of atlases. Names starting with _ and ! tile.
local function DrawPieces(frame, pieces, portrait, regions, level)
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetAllPoints()
	holder:SetFrameLevel(level)
	regions[#regions + 1] = holder
	local textures, chosen = {}, {}
	for name, piece in pairs(pieces) do
		if name ~= "portrait" then
			chosen[name] = portrait and pieces.portrait[name] or piece
			textures[name] = holder:CreateTexture(nil, "OVERLAY")
		end
	end
	for name, piece in pairs(chosen) do
		local atlas, width, height = piece[1], piece[2], piece[3]
		local texture = textures[name]
		texture:SetAtlas(atlas)
		texture:SetHorizTile(atlas:sub(1, 1) == "_")
		texture:SetVertTile(atlas:sub(1, 1) == "!")
		if width then
			texture:SetWidth(width)
		end
		if height then
			texture:SetHeight(height)
		end
		for i = 4, #piece do
			local point, other, relativePoint, x, y = unpack(piece[i], 1, 5)
			texture:SetPoint(point, other and textures[other] or frame, relativePoint, x, y)
		end
	end
end

local function Over(frame, left, right, top, bottom)
	return function(region, space)
		region:SetPoint("TOPLEFT", frame, "TOPLEFT", (left or 0) + space, -(top or 0) - space)
		region:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(right or 0) - space, (bottom or 0) + space)
	end
end

---------------------------------------------------------------------------
-- What a theme does to each kind of object
---------------------------------------------------------------------------

-- PAINT[kind](object, options, theme, art): art.faded lists the game's art to make
-- transparent, art.regions what's drawn instead (made once per theme).
-- RESTORE[kind](object, options) undoes anything else.
local PAINT, RESTORE = {}, {}

local function Fade(art, ...)
	for i = 1, select("#", ...) do
		local region = select(i, ...)
		if region then
			art.faded[#art.faded + 1] = region
		end
	end
end

local function Tint(texture, tint)
	if texture then
		texture:SetDesaturated(tint ~= nil)
		if tint then
			texture:SetVertexColor(tint[1], tint[2], tint[3])
		else
			texture:SetVertexColor(1, 1, 1)
		end
	end
end

-- options.portrait: the window shows one when the theme has room for it.
function PAINT.Window(frame, options, theme, art)
	Fade(art, frame.NineSlice, frame.Bg, frame.TopTileStreaks)
	if options.portrait and not theme.portrait then
		ButtonFrameTemplate_HidePortrait(frame)
	end
	if not art.drawn then
		local level = frame.NineSlice and frame.NineSlice:GetFrameLevel() or frame:GetFrameLevel() + WINDOW_BORDER_LEVEL
		DrawSurface(frame, theme.window, -8, Over(frame), art.regions, level)
		if theme.title then
			DrawSurface(frame, theme.title, -5, function(region)
				region:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
				region:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
				region:SetHeight(TITLE_HEIGHT)
			end, art.regions)
		end
		if theme.window.pieces then
			DrawPieces(frame, theme.window.pieces, options.portrait and theme.portrait, art.regions, level)
		end
	end
	PAINT.Close(frame.CloseButton, options, theme)
end

function RESTORE.Window(frame, options)
	if options.portrait then
		ButtonFrameTemplate_ShowPortrait(frame)
	end
	RESTORE.Close(frame.CloseButton)
end

local function TintClose(button, tint)
	if button then
		Tint(button:GetNormalTexture(), tint)
		Tint(button:GetPushedTexture(), tint)
		Tint(button:GetDisabledTexture(), tint)
	end
end
function PAINT.Close(button, _, theme) TintClose(button, theme.tint) end
function RESTORE.Close(button) TintClose(button) end

-- options.background: the texture with the game's look.
function PAINT.Panel(panel, options, theme, art)
	Fade(art, options.background)
	if not art.drawn then
		DrawSurface(panel, theme.panel, -8, Over(panel), art.regions)
	end
end

-- options.role: "sidebar" or "embedded" (inside a window of Blizzard's).
function PAINT.Box(box, options, theme, art)
	Fade(art, box.Bg, box.NineSlice, options.background)
	if not art.drawn then
		DrawSurface(box, options.role and theme[options.role] or theme.box, 1, Over(box), art.regions)
	end
end

-- Buttons and dropdowns: the surface, and what the mouse and being disabled add.
local function UpdateState(control, art)
	local enabled = control:IsEnabled()
	if art.disabled then
		art.disabled:SetShown(not enabled)
	end
	if art.pressed then
		art.pressed:SetShown(enabled and art.down == true)
	end
	if art.arrow then
		art.arrow:SetAlpha(enabled and 1 or 0.4)
	end
end

local function DrawControl(control, surface, art, area)
	DrawSurface(control, surface, -8, area, art.regions)
	for index, state in ipairs({ "disabled", "pressed", "hover" }) do
		if surface[state] then
			local layer = state == "hover" and "HIGHLIGHT" or "BACKGROUND"
			local overlay = Colored(control:CreateTexture(nil, layer, nil, index - 5), surface[state])
			area(overlay, surface.inset or 0)
			if state == "hover" then
				art.regions[#art.regions + 1] = overlay
			else
				overlay:Hide()
				art[state] = overlay
			end
		end
	end
	local function Hook(script, down)
		control:HookScript(script, function()
			if down ~= nil then
				art.down = down
			end
			if art.shown then
				UpdateState(control, art)
			end
		end)
	end
	Hook("OnEnable")
	Hook("OnDisable")
	Hook("OnMouseDown", true)
	Hook("OnMouseUp", false)
end

function PAINT.Button(button, _, theme, art)
	if theme.button then
		Fade(art, button.Left, button.Middle, button.Right, button:GetHighlightTexture())
		if not art.drawn then
			DrawControl(button, theme.button, art, Over(button))
		end
		UpdateState(button, art)
	end
end

local ARROW_ATLAS = "auctionhouse-ui-sortarrow"

function PAINT.Dropdown(dropdown, _, theme, art)
	local surface = theme.dropdown
	if not surface then
		return
	end
	Fade(art, dropdown.Background, dropdown.Arrow)
	if not art.drawn then
		DrawControl(dropdown, surface, art, Over(dropdown))
		local arrow = dropdown:CreateTexture(nil, "OVERLAY")
		if surface.arrow then
			arrow:SetTexture(surface.arrow)
			arrow:SetSize(surface.arrowSize, surface.arrowSize)
			arrow:SetPoint("RIGHT", 0, 0)
		else
			arrow:SetAtlas(ARROW_ATLAS, true)
			arrow:SetPoint("RIGHT", -8, 0)
			Tint(arrow, theme.tint)
		end
		art.arrow = arrow
		art.regions[#art.regions + 1] = arrow
	end
	UpdateState(dropdown, art)
end

-- The template's own art starts 5 pixels before the box.
function PAINT.EditBox(box, _, theme, art)
	if theme.input then
		Fade(art, box.Left, box.Middle, box.Right)
		if not art.drawn then
			DrawSurface(box, theme.input, -8, Over(box, -6), art.regions)
		end
	end
end

-- The game's mark stays, in the theme's colour.
function PAINT.Checkbox(check, _, theme, art)
	if theme.check then
		Fade(art, check:GetNormalTexture(), check:GetPushedTexture())
		if not art.drawn then
			DrawSurface(check, theme.check, -8, Over(check, 5, 5, 5, 5), art.regions)
		end
		Tint(check:GetCheckedTexture(), theme.tint)
	end
end

function RESTORE.Checkbox(check)
	Tint(check:GetCheckedTexture())
end

local function TintScrollBar(scrollBar, tint)
	local track = scrollBar.Track
	for _, part in ipairs({ track or NO_OPTIONS, track and track.Thumb or NO_OPTIONS }) do
		Tint(part.Begin, tint)
		Tint(part.Middle, tint)
		Tint(part.End, tint)
	end
	Tint(scrollBar.Back and scrollBar.Back.Texture, tint)
	Tint(scrollBar.Forward and scrollBar.Forward.Texture, tint)
end
function PAINT.ScrollBar(scrollBar, _, theme) TintScrollBar(scrollBar, theme.tint) end
function RESTORE.ScrollBar(scrollBar) TintScrollBar(scrollBar) end

-- A texture with some of the game's art, recoloured to go with the theme.
function PAINT.Art(texture, _, theme) Tint(texture, theme.tint) end
function RESTORE.Art(texture) Tint(texture) end

-- A plain texture of SilkRoad's: options.role is a key of Themes.COLORS.
function PAINT.Color(texture, options, theme)
	Colored(texture, theme.colors and theme.colors[options.role] or Themes.COLORS[options.role])
end
function RESTORE.Color(texture, options)
	Colored(texture, Themes.COLORS[options.role])
end

-- A title: gold in the game's look.
function PAINT.Title(label, _, theme)
	if theme.text then
		label:SetTextColor(unpack(theme.text))
	end
end
function RESTORE.Title(label)
	label:SetTextColor(GameFontNormal:GetTextColor())
end

-- The same for EllesmereUI, which only knows some of them.
local ELLESMERE = {}

function ELLESMERE.Window(facade, frame, options)
	facade.Shell(frame)
	if frame.NineSlice then
		facade.FadeNineSlice(frame.NineSlice)
	end
	if frame.CloseButton then
		facade.CloseButton(frame.CloseButton)
	end
	ButtonFrameTemplate_HidePortrait(frame)
end

function ELLESMERE.Panel(facade, panel)
	facade.Shell(panel, { noBorder = true, noTopBar = true })
end

function ELLESMERE.Box(facade, box)
	facade.Inset(box)
	facade.Panel(box, { inset = true })
end

function ELLESMERE.EditBox(facade, box)
	facade.EditBox(box)
	if box.searchIcon then
		box.searchIcon:SetAlpha(1) -- the skin clears the box's art, icon included
	end
end

for _, kind in ipairs({ "Button", "Dropdown", "Checkbox", "ScrollBar" }) do
	ELLESMERE[kind] = function(facade, control)
		facade[kind](control)
	end
end

---------------------------------------------------------------------------
-- Putting a theme on and taking it off
---------------------------------------------------------------------------

function Skin:Paint(entry)
	local theme = self.theme
	if theme.external then
		if ELLESMERE[entry.kind] then
			ELLESMERE[entry.kind](self.ellesmere, entry.object, entry.options)
		end
		return
	elseif theme == Themes.list[Themes.NATIVE] then
		return -- the game's own art, as it was made
	end
	entry.art = entry.art or {}
	local art = entry.art[theme]
	if not art then
		art = { regions = {} }
		entry.art[theme] = art
	end
	art.faded = {}
	art.shown = true
	PAINT[entry.kind](entry.object, entry.options, theme, art)
	art.drawn = true
	for _, region in ipairs(art.faded) do
		region:SetAlpha(0)
	end
	for _, region in ipairs(art.regions) do
		region:Show()
	end
end

function Skin:Clear(entry)
	local art = entry.art and entry.art[self.theme]
	if not art or not art.shown then
		return
	end
	art.shown = false
	for _, region in ipairs(art.regions) do
		region:Hide()
	end
	for _, state in ipairs({ "disabled", "pressed" }) do
		if art[state] then
			art[state]:Hide()
		end
	end
	for _, region in ipairs(art.faded) do
		region:SetAlpha(1)
	end
	if RESTORE[entry.kind] then
		RESTORE[entry.kind](entry.object, entry.options)
	end
end

-- Shows the chosen theme everywhere, unless EllesmereUI's look is on: that stays until a /reload.
function Skin:Update()
	local _, theme = self:GetTheme()
	if theme == self.theme or self.theme.external then
		return
	end
	for _, entry in ipairs(self.entries) do
		self:Clear(entry)
	end
	self.theme = theme
	for _, entry in ipairs(self.entries) do
		self:Paint(entry)
	end
end

---------------------------------------------------------------------------
-- For the rest of the UI
---------------------------------------------------------------------------

-- kind: "Window" (a ButtonFrameTemplate frame), "Panel", "Box", "Button", "EditBox",
-- "Dropdown", "Checkbox", "ScrollBar", "Art", "Color" or "Title".
function Skin:Add(kind, object, options)
	local entry = { kind = kind, object = object, options = options or NO_OPTIONS }
	self.entries[#self.entries + 1] = entry
	self:Paint(entry)
	return object
end

-- Colours a texture for its purpose (a key of Themes.COLORS), now and in every theme.
function Skin:Color(texture, role)
	RESTORE.Color(texture, { role = role })
	return self:Add("Color", texture, { role = role })
end

-- apply(facade) runs when EllesmereUI is there, whatever SilkRoad's theme: for what
-- belongs with Blizzard's windows, which that addon skins too.
function Skin:WithEllesmere(apply)
	if self.ellesmere then
		apply(self.ellesmere)
	else
		self.pending[#self.pending + 1] = apply
	end
end
