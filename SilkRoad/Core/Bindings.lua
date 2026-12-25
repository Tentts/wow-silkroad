--[[ SilkRoad - Core/Bindings.lua
	The key bindings: open / close SilkRoad, and show / hide the farming window.
	Bindings.xml registers the actions (so they also appear under Options >
	Keybindings > AddOns); this lets the Settings page show, set and clear their
	keys directly.
]]
local _, SR = ...
local L = SR.L

local Bindings = SR:NewComponent("Bindings")

Bindings.TOGGLE = "SILKROAD_TOGGLE"
Bindings.TRACK = "SILKROAD_TRACK"

-- Names shown in Blizzard's key binding window.
BINDING_HEADER_SILKROAD = SR.title
BINDING_NAME_SILKROAD_TOGGLE = L["Open / close SilkRoad"]
BINDING_NAME_SILKROAD_TRACK = L["Show / hide the farming session"]

local MODIFIER_KEYS = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true,
}

function Bindings:GetKeys(action)
	return { GetBindingKey(action) }
end

-- "Ctrl-S", or "Not Bound".
function Bindings:GetKeyText(action)
	local key = GetBindingKey(action)
	return key and GetBindingText(key) or NOT_BOUND
end

-- Key combination for a key press, e.g. "CTRL-SHIFT-S"; nil for modifier
-- keys on their own.
function Bindings:ComboFor(key)
	if not key or MODIFIER_KEYS[key] then
		return nil
	end
	local prefix = ""
	if IsAltKeyDown() then prefix = prefix .. "ALT-" end
	if IsControlKeyDown() then prefix = prefix .. "CTRL-" end
	if IsShiftKeyDown() then prefix = prefix .. "SHIFT-" end
	return prefix .. key
end

-- Binds the combination to an action (replacing the action's previous key).
-- Returns ok, and what the key was taken from (if anything) or an error.
function Bindings:SetKey(action, combo)
	if InCombatLockdown() then
		return false, L["Key bindings can't be changed in combat."]
	end
	local previous = GetBindingAction(combo)
	for _, key in ipairs(self:GetKeys(action)) do
		SetBinding(key)
	end
	if not SetBinding(combo, action) then
		return false, L["The game refused that key."]
	end
	SaveBindings(GetCurrentBindingSet())
	if previous and previous ~= "" and previous ~= action then
		return true, rawget(_G, "BINDING_NAME_" .. previous) or previous
	end
	return true
end

function Bindings:ClearKeys(action)
	if InCombatLockdown() then
		return false, L["Key bindings can't be changed in combat."]
	end
	for _, key in ipairs(self:GetKeys(action)) do
		SetBinding(key)
	end
	SaveBindings(GetCurrentBindingSet())
	return true
end
