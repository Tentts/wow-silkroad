--[[ SilkRoad - Core/Util.lua
	Small helpers shared by every part of the addon.
]]
local _, SR = ...
local L = SR.L

local Util = {}
SR.Util = Util

local MISSING_TEXT = "|cff808080--|r"

-- Recursively fills missing keys in target from defaults. Existing values win.
function Util.CopyDefaults(target, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			Util.CopyDefaults(target[key], value)
		elseif target[key] == nil then
			target[key] = value
		end
	end
	return target
end

function Util.Clamp(value, minValue, maxValue)
	if value < minValue then
		return minValue
	elseif value > maxValue then
		return maxValue
	end
	return value
end

function Util.Round(value, decimals)
	local factor = 10 ^ (decimals or 0)
	return math.floor(value * factor + 0.5) / factor
end

function Util.CountKeys(tbl)
	local count = 0
	if tbl then
		for _ in pairs(tbl) do
			count = count + 1
		end
	end
	return count
end

-- Calls func at most once per `delay` seconds, however often the returned function runs.
function Util.Debounce(delay, func)
	local pending = false
	return function()
		if pending then
			return
		end
		pending = true
		C_Timer.After(delay, function()
			pending = false
			func()
		end)
	end
end

---------------------------------------------------------------------------
-- Text formatting
---------------------------------------------------------------------------

-- Copper amount as gold/silver/copper with coin icons. nil shows a grey dash.
function Util.FormatMoney(copper)
	if copper == nil then
		return MISSING_TEXT
	end
	copper = math.floor(copper + 0.5)
	local negative = copper < 0
	if negative then
		copper = -copper
	end
	local text = GetMoneyString(copper, true)
	if negative then
		text = "|cffff5555-|r" .. text
	end
	return text
end

-- Like FormatMoney, but marks gains in green and losses in red.
function Util.FormatProfit(copper)
	if copper == nil then
		return MISSING_TEXT
	end
	if copper > 0 then
		return "|cff55ff55+|r" .. Util.FormatMoney(copper)
	end
	return Util.FormatMoney(copper)
end

-- 0.153 -> "15.3%"
function Util.FormatPercent(ratio)
	if ratio == nil then
		return MISSING_TEXT
	end
	local text = ("%.1f%%"):format(ratio * 100)
	if ratio > 0 then
		return "|cff55ff55" .. text .. "|r"
	elseif ratio < 0 then
		return "|cffff5555" .. text .. "|r"
	end
	return text
end

-- 425 -> "7:05", 4500 -> "1h 15m"
function Util.FormatDuration(seconds)
	seconds = math.max(0, math.floor(seconds + 0.5))
	if seconds >= 3600 then
		return ("%dh %02dm"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
	end
	return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- A running clock: 65 -> "1:05", 4505 -> "1:15:05".
function Util.FormatClock(seconds)
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return ("%d:%02d:%02d"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
	end
	return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

-- 18442 -> "18,442" (separator follows the client's locale)
function Util.FormatNumber(value)
	return BreakUpLargeNumbers(value or 0)
end

-- detailed: between 1 and 2 hours, the minutes too ("1 h 20 min ago").
function Util.TimeAgo(timestamp, detailed)
	if not timestamp then
		return L["Never"]
	end
	local seconds = time() - timestamp
	if seconds < 60 then
		return L["Just now"]
	elseif seconds < 3600 then
		return L["%d min ago"]:format(math.floor(seconds / 60))
	elseif detailed and seconds < 7200 and math.floor(seconds % 3600 / 60) > 0 then
		return L["%d h %d min ago"]:format(1, math.floor(seconds % 3600 / 60))
	elseif seconds < 86400 then
		return L["%d h ago"]:format(math.floor(seconds / 3600))
	end
	return L["%d days ago"]:format(math.floor(seconds / 86400))
end

-- Capital -> small letter, for text string.lower can't handle (it only knows A-Z).
-- Built from UTF-8 bytes: the blocks keep both cases a fixed distance apart.
local LOWER = {
	["\197\146"] = "\197\147", -- OE ligature (French)
	["\197\184"] = "\195\191", -- Y with diaeresis (French)
	["\225\186\158"] = "\195\159", -- sharp s (German)
}
for byte = 65, 90 do -- A to Z
	LOWER[string.char(byte)] = string.char(byte + 32)
end
for byte = 128, 158 do -- accented Latin letters, U+00C0 to U+00DE
	if byte ~= 151 then -- the multiplication sign
		LOWER["\195" .. string.char(byte)] = "\195" .. string.char(byte + 32)
	end
end
for byte = 128, 143 do -- Cyrillic U+0400 to U+040F, Yo among them
	LOWER["\208" .. string.char(byte)] = "\209" .. string.char(byte + 16)
end
for byte = 144, 159 do -- Cyrillic A to Pe
	LOWER["\208" .. string.char(byte)] = "\208" .. string.char(byte + 32)
end
for byte = 160, 175 do -- Cyrillic Er to Ya
	LOWER["\208" .. string.char(byte)] = "\209" .. string.char(byte - 32)
end

-- Lower case in every language SilkRoad speaks. Use it instead of string.lower for
-- names and anything the player types (the client has no UTF-8 lower-case function).
function Util.Lower(text)
	if not text:find("[\128-\255]") then
		return text:lower() -- plain ASCII, by far the most common
	end
	return (text:gsub("[A-Z\195\197\208\225][\128-\191]*", LOWER))
end

function Util.ColorText(text, hex)
	return "|c" .. hex .. text .. "|r"
end

function Util.ColorByQuality(text, quality)
	if quality then
		local _, _, _, hex = C_Item.GetItemQualityColor(quality)
		if hex then
			return Util.ColorText(text, hex)
		end
	end
	return text
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

-- Accepts an item ID (number or digits), an item link / item string, or an
-- item name. Names only resolve for items the client already has cached.
function Util.ParseItemID(input)
	if type(input) == "number" then
		return input
	end
	if type(input) ~= "string" then
		return nil
	end
	input = input:match("^%s*(.-)%s*$")
	if input == "" then
		return nil
	end
	local id = input:match("item:(%d+)") or input:match("^(%d+)$")
	if id then
		return tonumber(id)
	end
	return (C_Item.GetItemInfoInstant(input))
end

-- Items SilkRoad asked the client to load. The client sends
-- GET_ITEM_INFO_RECEIVED for every item anything loads (bags, tooltips,
-- auction scans: often thousands), so SilkRoad only reacts to its own.
local requestedItems = {}

-- Called only while an item isn't loaded yet; asking again is harmless.
function Util.RequestItem(itemID)
	requestedItems[itemID] = true
	C_Item.RequestLoadItemDataByID(itemID)
end

-- True (once) if the item was requested through Util.RequestItem.
function Util.TakeRequestedItem(itemID)
	if requestedItems[itemID] then
		requestedItems[itemID] = nil
		return true
	end
	return false
end

-- Basic display data for an item. Fields are nil while the client is still
-- loading the item; ITEM_INFO_RECEIVED fires once it is ready.
function Util.GetItemDisplay(itemID)
	-- The generated game data covers recipe items without asking the client.
	local static = SR.StaticData and SR.StaticData.items[itemID]
	if static then
		local name = static[1]
		if SR.locale ~= "enUS" then
			name = SR.Game.GetItemName(itemID) or name -- English until the client has the item cached
		end
		return { itemID = itemID, name = name, quality = static[2], icon = static[3] }
	end
	local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
	if not name then
		Util.RequestItem(itemID)
		return {
			itemID = itemID,
			name = L["Item #%d"]:format(itemID),
			icon = C_Item.GetItemIconByID(itemID),
			loading = true,
		}
	end
	return { itemID = itemID, name = name, link = link, quality = quality, icon = icon }
end

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------

-- The current character's professions: { name, icon, rank, maxRank, skillLine }.
function Util.GetPlayerProfessions()
	return SR.Game.GetPlayerProfessions()
end
