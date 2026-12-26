--[[ SilkRoad - UI/Themes.lua
	The looks SilkRoad's windows can take (Settings > General > Theme), as data:
	UI/Skin.lua reads these tables and does the drawing, so a theme never needs
	code of its own. Anything a theme leaves out keeps the game's own art.

	theme = {
		name      = "...",      -- shown as it is, in every language
		external  = true,       -- drawn by another addon (EllesmereUI)
		window    = surface,    -- the windows; also pieces = {...}, a border made of atlases
		title     = surface,    -- the strip behind a window's title
		panel     = surface,    -- SilkRoad's tabs inside the auction house: must be opaque
		box       = surface,    -- framed boxes: lists, cards, the sidebar
		sidebar   = surface,    -- boxes that list pages or categories (default: box)
		embedded  = surface,    -- boxes inside Blizzard's windows (default: box)
		button    = control, input = surface, dropdown = control, check = control,
		tint      = { r, g, b },   -- recolours the game's small art (close button, scroll bar, menu rows)
		text      = { r, g, b },   -- titles, instead of the game's gold
		colors    = { role = { r, g, b, a } },   -- over Themes.COLORS
	}
	surface = {
		color  = { r, g, b, a }                  -- a flat colour, or:
		file   = "Interface\\...", tile = true   -- a texture, or:
		atlas  = "...",                          -- an atlas
		coords = { left, right, top, bottom }, vertex = { r, g, b, a }, desaturate = true,
		shade  = { r, g, b, a },                 -- over the texture, so text stays readable
		gloss  = { r, g, b, a },                 -- light at the top, fading downwards
		inset  = n,                              -- space left around it, under the border
		border = { file = "...", size = n, color = { r, g, b, a }, outset = n },
	}
	control = a surface, plus hover, pressed and disabled = { r, g, b, a }, drawn over it.

	Only art that ships with the Forever client, checked file by file.
]]
local _, SR = ...

local Themes = {}
SR.Themes = Themes

Themes.DEFAULT = "auto"      -- EllesmereUI's look when it's there, else the game's own
Themes.NATIVE = "forever"    -- the game's own art, nothing drawn over it
Themes.EXTERNAL = "ellesmere"
Themes.ORDER = { "vanilla", "ellesmere", "forever", "crystal", "greyz", "icy" }

-- What SilkRoad draws itself (rows, lines, marks), by what it's for.
Themes.COLORS = {
	rule = { 1, 0.82, 0, 0.25 },            -- after a section's title
	divider = { 1, 1, 1, 0.12 },            -- under a row of tabs
	hover = { 1, 1, 1, 0.07 },              -- the sidebar's pages
	tabHover = { 1, 1, 1, 0.06 },
	listHover = { 1, 1, 1, 0.08 },          -- column titles, suggestions
	accent = { 1, 0.82, 0, 0.9 },           -- marks the open tab and page
	navSelected = { 1, 0.82, 0, 0.14 },     -- behind the open page
	tableHeader = { 1, 1, 1, 0.07 },
	rowStripe = { 1, 1, 1, 0.03 },
	rowSelected = { 1, 0.82, 0, 0.12 },
	rowHover = { 1, 0.82, 0, 0.1 },
	cellHover = { 0.4, 0.75, 1, 0.15 },
	popup = { 0.05, 0.05, 0.05, 0.95 },     -- item name suggestions
	popupBorder = { 0.9, 0.76, 0.36, 0.5 }, -- drawn over the whole list, not only around it
	popupSelected = { 1, 0.82, 0, 0.15 },
	track = { 1, 1, 1, 0.08 },              -- the empty part of a bar
}

local PIXEL = "Interface\\Buttons\\WHITE8X8"
local TOOLTIP_BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local DIALOG_BORDER = "Interface\\DialogFrame\\UI-DialogBox-Border"
local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"
local MARBLE = "Interface\\FrameGeneral\\UI-Background-Marble"

local function Line(r, g, b, a)
	return { file = PIXEL, size = 1, color = { r, g, b, a or 1 } }
end

local function Bevel(size, r, g, b, a)
	return { file = TOOLTIP_BORDER, size = size, color = { r, g, b, a or 1 } }
end

-- The grey stone frame with silver bevels windows had before the metal one,
-- and the gold ring around the portrait. { atlas, width, height, anchors };
-- an anchor's frame is another piece's name, or the window when nil.
local STONE_FRAME = {
	TopRight = { "UI-Frame-TopCornerRight", 33, 33, { "TOPRIGHT", nil, "TOPRIGHT", 0, 1 } },
	BottomLeft = { "UI-Frame-BotCornerLeft", 14, 14, { "BOTTOMLEFT", nil, "BOTTOMLEFT", -6, -5 } },
	BottomRight = { "UI-Frame-BotCornerRight", 11, 11, { "BOTTOMRIGHT", nil, "BOTTOMRIGHT", 0, -5 } },
	Bottom = { "_UI-Frame-Bot", nil, 9, { "BOTTOMLEFT", "BottomLeft", "BOTTOMRIGHT", 0, 0 }, { "BOTTOMRIGHT", "BottomRight", "BOTTOMLEFT", 0, 0 } },
	Right = { "!UI-Frame-RightTile", 10, nil, { "TOPRIGHT", "TopRight", "BOTTOMRIGHT", 1, 0 }, { "BOTTOMRIGHT", "BottomRight", "TOPRIGHT", 1, 0 } },
	-- without a portrait
	TopLeft = { "UI-Frame-TopLeftCornerNoPortrait", 34, 33, { "TOPLEFT", nil, "TOPLEFT", -6, 1 } },
	Top = { "_UI-Frame-TitleTile", nil, 28, { "TOPLEFT", "TopLeft", "TOPRIGHT", 0, 0 }, { "TOPRIGHT", "TopRight", "TOPLEFT", 0, 0 } },
	Left = { "!UI-Frame-LeftTile", 16, nil, { "TOPLEFT", "TopLeft", "BOTTOMLEFT", 0, 0 }, { "BOTTOMLEFT", "BottomLeft", "TOPLEFT", 0, 0 } },
	-- with one
	portrait = {
		TopLeft = { "UI-Frame-Portrait", 78, 78, { "TOPLEFT", nil, "TOPLEFT", -14, 11 } },
		Top = { "_UI-Frame-TitleTile", nil, 28, { "TOPLEFT", "TopLeft", "TOPRIGHT", 0, -10 }, { "TOPRIGHT", "TopRight", "TOPLEFT", 0, 0 } },
		Left = { "!UI-Frame-LeftTile", 16, nil, { "TOPLEFT", "TopLeft", "BOTTOMLEFT", 8, 0 }, { "BOTTOMLEFT", "BottomLeft", "TOPLEFT", 0, 0 } },
	},
}

Themes.list = {}

---------------------------------------------------------------------------
-- Vanilla WoW: dark stone, silver bevels, the gold ring, red buttons
---------------------------------------------------------------------------
Themes.list.vanilla = {
	name = "Vanilla WoW",
	portrait = true,
	window = { file = ROCK, tile = true, vertex = { 0.78, 0.74, 0.68 }, pieces = STONE_FRAME },
	title = { color = { 0.07, 0.065, 0.06, 1 } },
	panel = { file = ROCK, tile = true, vertex = { 0.78, 0.74, 0.68 } },
	box = { file = MARBLE, tile = true, vertex = { 1, 0.97, 0.92 }, inset = 3, border = Bevel(14, 0.72, 0.7, 0.66) },
	-- The slate blue of the old auction house's filters.
	sidebar = { file = MARBLE, tile = true, shade = { 0.16, 0.17, 0.23, 0.6 }, inset = 3, border = Bevel(14, 0.72, 0.7, 0.66) },
	input = { color = { 0, 0, 0, 0.6 }, inset = 2, border = Bevel(10, 0.7, 0.68, 0.64) },
	dropdown = {
		color = { 0, 0, 0, 0.6 }, inset = 2, border = Bevel(10, 0.7, 0.68, 0.64),
		arrow = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", arrowSize = 24,
	},
	-- Buttons and checkboxes are still the original ones on this client.
}

---------------------------------------------------------------------------
-- EllesmereUI: drawn by that addon, in the player's own colours
---------------------------------------------------------------------------
Themes.list.ellesmere = { name = "EllesmereUI", external = true }

---------------------------------------------------------------------------
-- WoW Forever: the client's own art. What its templates draw here isn't
-- vanilla's: thin bronze frames and brown title bars instead of grey stone.
---------------------------------------------------------------------------
Themes.list.forever = { name = "WoW Forever", portrait = true }

---------------------------------------------------------------------------
-- Crystal: clear, cold glass; the game shows through
---------------------------------------------------------------------------
Themes.list.crystal = {
	name = "Crystal",
	window = { color = { 0.02, 0.07, 0.1, 0.74 }, gloss = { 0.6, 0.9, 1, 0.1 }, border = Line(0.62, 0.9, 1, 0.55) },
	title = { color = { 0.45, 0.8, 0.95, 0.12 } },
	panel = { color = { 0.04, 0.09, 0.12, 1 }, gloss = { 0.6, 0.9, 1, 0.08 } },
	box = { color = { 0.01, 0.04, 0.06, 0.58 }, border = Line(0.62, 0.9, 1, 0.28) },
	embedded = { color = { 0.03, 0.08, 0.11, 0.94 }, border = Line(0.62, 0.9, 1, 0.45) },
	button = {
		color = { 0.08, 0.25, 0.33, 0.7 }, gloss = { 0.8, 0.97, 1, 0.16 }, border = Line(0.62, 0.9, 1, 0.5),
		hover = { 0.6, 0.92, 1, 0.2 }, pressed = { 0, 0, 0, 0.35 }, disabled = { 0, 0, 0, 0.35 },
	},
	input = { color = { 0, 0.02, 0.04, 0.6 }, border = Line(0.62, 0.9, 1, 0.35) },
	dropdown = {
		color = { 0, 0.02, 0.04, 0.6 }, border = Line(0.62, 0.9, 1, 0.35),
		hover = { 0.6, 0.92, 1, 0.12 }, disabled = { 0, 0, 0, 0.35 },
	},
	check = { color = { 0, 0.02, 0.04, 0.6 }, border = Line(0.62, 0.9, 1, 0.55) },
	tint = { 0.68, 0.92, 1 },
	text = { 0.72, 0.94, 1 },
	colors = {
		rule = { 0.62, 0.9, 1, 0.35 }, divider = { 0.62, 0.9, 1, 0.25 }, hover = { 0.62, 0.9, 1, 0.1 },
		tabHover = { 0.62, 0.9, 1, 0.1 }, listHover = { 0.62, 0.9, 1, 0.1 },
		accent = { 0.62, 0.92, 1, 0.95 }, navSelected = { 0.5, 0.88, 1, 0.2 },
		tableHeader = { 0.62, 0.9, 1, 0.12 }, rowStripe = { 0.62, 0.9, 1, 0.045 },
		rowSelected = { 0.3, 0.65, 0.85, 0.2 }, rowHover = { 0.5, 0.88, 1, 0.13 },
		popup = { 0.03, 0.08, 0.11, 0.96 }, popupBorder = { 0.62, 0.9, 1, 0.14 }, popupSelected = { 0.5, 0.88, 1, 0.22 },
	},
}

---------------------------------------------------------------------------
-- Greyz: flat dark greys and thin lines, nothing else
---------------------------------------------------------------------------
Themes.list.greyz = {
	name = "Greyz",
	window = { color = { 0.125, 0.125, 0.125, 1 }, border = Line(0, 0, 0) },
	title = { color = { 0.07, 0.07, 0.07, 1 } },
	panel = { color = { 0.125, 0.125, 0.125, 1 } },
	box = { color = { 0.085, 0.085, 0.085, 1 }, border = Line(0.24, 0.24, 0.24) },
	button = {
		color = { 0.21, 0.21, 0.21, 1 }, border = Line(0.36, 0.36, 0.36),
		hover = { 1, 1, 1, 0.1 }, pressed = { 0, 0, 0, 0.3 }, disabled = { 0.085, 0.085, 0.085, 0.65 },
	},
	input = { color = { 0.05, 0.05, 0.05, 1 }, border = Line(0.3, 0.3, 0.3) },
	dropdown = {
		color = { 0.17, 0.17, 0.17, 1 }, border = Line(0.3, 0.3, 0.3),
		hover = { 1, 1, 1, 0.07 }, disabled = { 0.085, 0.085, 0.085, 0.65 },
	},
	check = { color = { 0.05, 0.05, 0.05, 1 }, border = Line(0.42, 0.42, 0.42) },
	tint = { 0.8, 0.8, 0.8 },
	text = { 0.93, 0.93, 0.93 },
	colors = {
		rule = { 1, 1, 1, 0.14 }, accent = { 0.85, 0.85, 0.85, 1 }, navSelected = { 1, 1, 1, 0.1 },
		tableHeader = { 1, 1, 1, 0.08 }, rowStripe = { 1, 1, 1, 0.025 },
		rowSelected = { 1, 1, 1, 0.13 }, rowHover = { 1, 1, 1, 0.07 }, cellHover = { 1, 1, 1, 0.1 },
		popup = { 0.085, 0.085, 0.085, 0.98 }, popupBorder = { 1, 1, 1, 0.08 }, popupSelected = { 1, 1, 1, 0.13 },
	},
}

---------------------------------------------------------------------------
-- Icy: dark ice behind everything, the glacier of the death knight's
-- frost talents in the sidebar, saronite blue borders
---------------------------------------------------------------------------
local ICE = "Artifacts-DeathKnightFrost-BG"

Themes.list.icy = {
	name = "Icy",
	window = {
		atlas = ICE, vertex = { 0.8, 0.9, 1 }, inset = 2,
		border = { file = DIALOG_BORDER, size = 24, color = { 0.55, 0.78, 1, 1 }, outset = 6 },
	},
	title = { color = { 0.01, 0.04, 0.09, 0.75 } },
	panel = { atlas = ICE, vertex = { 0.8, 0.9, 1 } },
	box = { atlas = ICE, vertex = { 0.6, 0.7, 0.85 }, shade = { 0.01, 0.03, 0.07, 0.4 }, inset = 3, border = Bevel(14, 0.5, 0.74, 0.95) },
	sidebar = {
		file = "Interface\\TalentFrame\\DeathKnightFrost-TopLeft", coords = { 0.3, 0.72, 0.02, 1 }, vertex = { 0.62, 0.7, 0.85 },
		shade = { 0.01, 0.03, 0.08, 0.55 }, inset = 3, border = Bevel(14, 0.5, 0.74, 0.95),
	},
	button = {
		color = { 0.07, 0.2, 0.34, 1 }, gloss = { 0.6, 0.88, 1, 0.22 }, inset = 2, border = Bevel(10, 0.5, 0.74, 0.95),
		hover = { 0.45, 0.8, 1, 0.22 }, pressed = { 0, 0, 0, 0.35 }, disabled = { 0.03, 0.05, 0.08, 0.6 },
	},
	input = { color = { 0, 0.02, 0.05, 0.75 }, inset = 2, border = Bevel(10, 0.45, 0.66, 0.85) },
	dropdown = {
		color = { 0.02, 0.07, 0.13, 0.9 }, inset = 2, border = Bevel(10, 0.45, 0.66, 0.85),
		hover = { 0.45, 0.8, 1, 0.14 }, disabled = { 0.03, 0.05, 0.08, 0.6 },
	},
	check = { color = { 0, 0.02, 0.05, 0.75 }, border = Line(0.45, 0.66, 0.85) },
	tint = { 0.6, 0.82, 1 },
	text = { 0.62, 0.86, 1 },
	colors = {
		rule = { 0.55, 0.82, 1, 0.4 }, divider = { 0.55, 0.82, 1, 0.25 }, hover = { 0.55, 0.82, 1, 0.1 },
		tabHover = { 0.55, 0.82, 1, 0.1 }, listHover = { 0.55, 0.82, 1, 0.1 },
		accent = { 0.5, 0.84, 1, 0.95 }, navSelected = { 0.4, 0.75, 1, 0.24 },
		tableHeader = { 0.5, 0.78, 1, 0.14 }, rowStripe = { 0.55, 0.82, 1, 0.04 },
		rowSelected = { 0.3, 0.55, 0.8, 0.24 }, rowHover = { 0.4, 0.75, 1, 0.13 },
		popup = { 0.02, 0.05, 0.1, 0.97 }, popupBorder = { 0.5, 0.74, 0.95, 0.16 }, popupSelected = { 0.4, 0.75, 1, 0.24 },
	},
}
