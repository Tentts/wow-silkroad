--[[ The themes (UI/Skin.lua, UI/Themes.lua), run by smoke_test.py on a fresh client each
	time. ... = "switch": every theme over every page and window, and back; "saved": a
	theme chosen in an earlier session.
]]
local part = ...
local M = MOCK
local SR = SilkRoad
local Themes, Skin = SR.Themes, SR.Skin
local checks = 0

local function check(condition, message)
	checks = checks + 1
	if not condition then
		error("check failed: " .. message, 2)
	end
end

local function Facade()
	local skinned = {}
	return setmetatable({}, { __index = function(_, kind)
		return function(object)
			skinned[kind] = skinned[kind] or {}
			skinned[kind][object] = true
		end
	end }), skinned
end

if part == "saved" then
	SilkRoadDB = { settings = { theme = "ellesmere" } }
	M.FireEvent("ADDON_LOADED", "SilkRoad")
	M.FireEvent("PLAYER_LOGIN")
	SR.UI:Show()
	check(Skin.theme == Themes.list.forever, "EllesmereUI's look without the addon: the default one")
	check(SR:GetSetting("theme") == "ellesmere", "the choice is kept for when it's back")
	local facade, skinned = Facade()
	M.skins.SilkRoad(facade)
	check(Skin.theme.external and skinned.Shell[SilkRoadMainFrame], "and shown as soon as it hands over its look")
	return checks
end

M.FireEvent("ADDON_LOADED", "SilkRoad")
M.FireEvent("PLAYER_LOGIN")
check(SR:GetSetting("theme") == "auto", "the default theme")
local id, theme = Skin:GetTheme()
check(id == "forever" and theme == Themes.list.forever, "without EllesmereUI, that's the game's own look")

-- Everything SilkRoad can show: pages, windows, dialogs, and its parts of Blizzard's windows.
M.LoadAuctionHouseUI()
M.OpenAuctionHouse()
M.LoadProfessionsUI()
ProfessionsFrame.CraftingPage.SchematicForm:Init({ recipeID = 2165 })
SR.FarmWindow:Show()
SR.SourcePopup:ShowItem(2589)
local advice = SR.Widgets.Advice("Text", function() end)
local choice = SR.Widgets.Choose("Text", { { value = 1, label = "One" } }, function() end)
local function OpenAll()
	SR.UI:Show()
	for _, page in ipairs(SR.UI:GetPages()) do
		SR.UI:OpenPage(page.id)
	end
	local settings = SR.UI.pageFrames.settings
	check(settings:IsShown(), "the pages open")
	for _, tab in ipairs({ "SilkRoadBuyLists", "SilkRoadUpgrades", "SilkRoad" }) do
		LibStub("LibAHTab-1-0"):SetSelected(tab)
	end
	M.RunTimers()
end
OpenAll()
local settingsPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "settings" then settingsPage = page end
end
settingsPage:SelectTab("general")

local kinds = {}
for _, entry in ipairs(Skin.entries) do
	kinds[entry.kind] = (kinds[entry.kind] or 0) + 1
end
for _, kind in ipairs({ "Window", "Panel", "Box", "Button", "EditBox", "Dropdown", "Checkbox", "ScrollBar", "Art", "Color", "Title" }) do
	check(kinds[kind], "something of each kind is themed: " .. kind)
end
check(kinds.Window == 5, "all five windows (main, farming, sources, advice, choice)")
check(kinds.Panel == 3, "the three auction house tabs")

-- How every widget looks now, to compare with after the themes.
local function Join(values)
	local parts = {}
	for i = 1, 4 do
		parts[i] = tostring(values and values[i])
	end
	return table.concat(parts, ",")
end
local function Snapshot(widgets)
	local looks = {}
	for index, widget in ipairs(widgets) do
		local vertex = widget.__vertex
		looks[index] = table.concat({ tostring(widget.__shown), widget:GetAlpha(), Join(widget.__color),
			vertex and Join(vertex) or "1,1,1,nil", tostring(widget.__desaturated or false),
			Join(widget.__textColor or { 1, 0.82, 0, 1 }), tostring(widget.__portrait) }, "|")
	end
	return looks
end
local widgets = {}
for _, frame in ipairs(M.frames) do
	widgets[#widgets + 1] = frame
end
-- The dropdown's own menu frames etc. don't matter: only what exists now is compared.
local before = Snapshot(widgets)

local main = SilkRoadMainFrame
local themeDropdown = settingsPage.controls[1]
check(#Themes.ORDER == 6, "six themes")
themeDropdown:GenerateMenu()
local items = themeDropdown.__menu.items
check(#items == 7 and items[1].text == "Automatic" and items[2].text == "Vanilla WoW" and items[4].text == "WoW Forever"
	and items[5].text == "Crystal" and items[6].text == "Greyz" and items[7].text == "Icy", "automatic and the six, by name")
check(items[3].disabled and items[3].text == "EllesmereUI (not available)", "EllesmereUI's look is greyed out without the addon")
local lines = {}
items[3].tooltip({ SetText = function() end, AddLine = function(_, text) lines[#lines + 1] = text end })
check(lines[1] == SR.L.THEME_ELLESMERE_TOOLTIP, "and its tooltip says why")

local PICK = { vanilla = 2, forever = 4, crystal = 5, greyz = 6, icy = 7 }
for _, themeID in ipairs({ "vanilla", "crystal", "greyz", "icy", "forever" }) do
	local current = Themes.list[themeID]
	M.PickDropdown(themeDropdown, PICK[themeID])
	check(SR:GetSetting("theme") == themeID and SilkRoadDB.settings.theme == themeID, themeID .. ": saved")
	check(Skin.theme == current, themeID .. ": shown at once")
	check(not Skin:NeedsReload() and not settingsPage.ThemeReload:IsShown(), themeID .. ": with no reload")
	OpenAll()
	settingsPage:SelectTab("general")
	local drawn = themeID ~= "forever"
	for _, frame in ipairs({ main, SilkRoadFarmFrame, SR.SourcePopup.frame, advice, choice }) do
		check(frame.NineSlice:GetAlpha() == (drawn and 0 or 1) and frame.Bg:GetAlpha() == (drawn and 0 or 1),
			themeID .. ": the game's art of every window")
	end
	check(main.__portrait == (current.portrait == true), themeID .. ": the portrait only where there's a place for it")
	check(SilkRoadBuyListsPanel.Background:GetAlpha() == (drawn and 0 or 1), themeID .. ": the auction house tabs")
	for _, entry in ipairs(Skin.entries) do
		if drawn then
			local art = entry.art and entry.art[current]
			if not (art and art.shown and art.drawn) then error(themeID .. " didn't reach a " .. entry.kind) end
			for _, region in ipairs(art.regions) do
				if not region:IsShown() then error("hidden art of " .. entry.kind) end
			end
		end
		for other, art in pairs(entry.art or {}) do
			if other ~= current then
				if art.shown then error(entry.kind .. " still wears another theme") end
				for _, region in ipairs(art.regions) do
					if region:IsShown() then error("art left behind on " .. entry.kind) end
				end
			end
		end
	end
	if current.button then
		local button = SR.Widgets.CreateButton(main, "x")
		check(button.Left:GetAlpha() == 0, themeID .. ": controls made later too")
		local art = Skin.entries[#Skin.entries].art[current]
		check(not art.disabled:IsShown() and not art.pressed:IsShown(), themeID .. ": a button at rest")
		button:Disable()
		M.RunScript(button, "OnDisable")
		check(art.disabled:IsShown(), themeID .. ": looks disabled")
		button:Enable()
		M.RunScript(button, "OnEnable")
		M.RunScript(button, "OnMouseDown")
		check(not art.disabled:IsShown() and art.pressed:IsShown(), themeID .. ": looks pressed")
		M.RunScript(button, "OnMouseUp")
		check(not art.pressed:IsShown(), themeID .. ": and released")
	end
end

SR:SetSetting("theme", "auto")
local after = Snapshot(widgets)
for index, look in ipairs(before) do
	if look ~= after[index] and widgets[index]:IsObjectType("Frame") == false then
		check(false, ("the default look comes back: %s\n%s\n%s"):format(widgets[index].__type, look, after[index]))
	end
end
check(true, "the default look comes back whole")

SR:SetSetting("theme", "greyz")
SR:SetSetting("theme", "no-such-theme")
check(Skin.theme == Themes.list.forever and Skin:GetTheme() == "forever", "an unknown theme: the default look")
SR:SetSetting("theme", "ellesmere")
check(Skin.theme == Themes.list.forever and not Skin:NeedsReload(), "a theme that isn't available: the default look")
SR:SetSetting("theme", "greyz")
SR.DB:ResetSettings()
check(SR:GetSetting("theme") == "auto" and Skin.theme == Themes.list.forever, "resetting the settings resets the theme")

---------------------------------------------------------------------------
-- Readable text, whatever the game shows behind
---------------------------------------------------------------------------
local function Blend(under, over)
	local result, alpha = {}, over[4] or 1
	for i = 1, 3 do
		result[i] = over[i] * alpha + under[i] * (1 - alpha)
	end
	return result
end
local function Luminance(color)
	local linear = {}
	for i = 1, 3 do
		linear[i] = color[i] <= 0.03928 and color[i] / 12.92 or ((color[i] + 0.055) / 1.055) ^ 2.4
	end
	return 0.2126 * linear[1] + 0.7152 * linear[2] + 0.0722 * linear[3]
end
local function Contrast(a, b)
	a, b = Luminance(a), Luminance(b)
	return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05)
end
for _, themeID in ipairs({ "crystal", "greyz" }) do
	local current = Themes.list[themeID]
	for _, world in ipairs({ { 1, 1, 1 }, { 0, 0, 0 } }) do
		local window = Blend(world, current.window.color)
		local box = Blend(window, current.box.color)
		for name, behind in pairs({ window = window, box = box, button = Blend(window, current.button.color),
			selected = Blend(box, current.colors.rowSelected) }) do
			local where = ("%s: text on the %s over a %s background"):format(themeID, name, world[1] == 1 and "white" or "black")
			check(Contrast({ 1, 1, 1 }, behind) >= 4.5, where .. " (white)")
			check(Contrast({ 1, 0.82, 0 }, behind) >= 4.5, where .. " (gold)")
			check(Contrast(current.text, behind) >= 4.5, where .. " (titles)")
			check(Contrast({ 0.5, 0.5, 0.5 }, behind) >= (name == "box" and 2.5 or 1.8), where .. " (grey)")
		end
	end
end
for themeID, current in pairs(Themes.list) do
	local panel, embedded = current.panel, current.embedded or current.box
	check(not panel or not panel.color or panel.color[4] == 1, themeID .. ": opaque over Blizzard's auction tabs")
	check(not embedded or not embedded.color or embedded.color[4] >= 0.9, themeID .. ": and in the professions window")
	for role in pairs(current.colors or {}) do
		check(Themes.COLORS[role], themeID .. ": a known colour, " .. role)
	end
end

---------------------------------------------------------------------------
-- EllesmereUI
---------------------------------------------------------------------------
SR:SetSetting("theme", "icy")
local facade, skinned = Facade()
M.skins.SilkRoad(facade)
check(Skin.theme == Themes.list.icy and not skinned.Shell, "another theme chosen: EllesmereUI doesn't draw over it")
check(skinned.Tab, "but the tab buttons match the auction house's others")
themeDropdown:GenerateMenu()
check(not themeDropdown.__menu.items[3].disabled, "its look can be chosen now")
M.PickDropdown(themeDropdown, 3)
check(Skin.theme.external and skinned.Shell[main] and skinned.Panel[main.Sidebar] and not Skin:NeedsReload(), "shown at once")
check(main.__portrait == false, "without the portrait")
for _, entry in ipairs(Skin.entries) do
	for _, art in pairs(entry.art or {}) do
		if art.shown then error("a theme is left under EllesmereUI's") end
	end
end
M.PickDropdown(themeDropdown, 2)
check(Skin.theme.external and Skin:NeedsReload() and settingsPage.ThemeReload:IsShown(), "leaving it waits for a reload, with a button")
M.AcceptPopup()
check(M.reloads == 1, "and a dialog that offers it")
M.Click(settingsPage.ThemeReload)
check(M.reloads == 2, "the button does the same")
M.PickDropdown(themeDropdown, 1)
check(not Skin:NeedsReload() and not settingsPage.ThemeReload:IsShown(), "automatic is that same look: nothing to reload")
check(Skin:GetTheme() == "ellesmere", "with EllesmereUI there, automatic is its look, as before themes")
return checks
