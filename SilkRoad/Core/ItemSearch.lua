--[[ SilkRoad - Core/ItemSearch.lua
	Finds items by part of their name, for suggestion lists while typing
	(the Buy Lists page's item box).

	Searched: every item in the game data (all reagents and crafted items,
	including the server-sent ones once the client has loaded them), items
	on buy lists and recently looked-up items. Names are in the
	client's language when the game has the item cached, English otherwise.

	SR.ItemSearch:Find(text, limit) -> { itemID, ... }, best matches first:
	names starting with the text, then a word starting with it, then names
	containing it; shorter names first within each group.
	SR.ItemSearch:FindByName(text) -> itemID of an item with exactly that name.
]]
local _, SR = ...
local Util = SR.Util

local ItemSearch = SR:NewComponent("ItemSearch")

local MIN_LENGTH = 2 -- characters, not bytes

-- Characters a word can start after.
local WORD_BREAKS = {
	[" "] = true, ["-"] = true, ["("] = true, ["'"] = true, ['"'] = true,
	["\194\160"] = true, ["\226\128\175"] = true, -- no-break spaces (French puts them inside quotes)
	["\194\171"] = true, ["\194\187"] = true, -- double angle quotes
	["\226\128\185"] = true, ["\226\128\186"] = true, -- single angle quotes
	["\226\128\152"] = true, ["\226\128\153"] = true, ["\226\128\154"] = true, -- curly single quotes
	["\226\128\156"] = true, ["\226\128\157"] = true, ["\226\128\158"] = true, -- curly double quotes
}

local index -- { { itemID, name (lower case) }, ... }

-- Called when the list may be stale (new buy list items, localized names
-- arriving): the next search builds it again.
function ItemSearch:Reset()
	index = nil
end

local function Build()
	local seen, list = {}, {}
	local function Add(itemID)
		if itemID and not seen[itemID] then
			local display = Util.GetItemDisplay(itemID)
			if display.name and not display.loading then
				seen[itemID] = true
				list[#list + 1] = { itemID = itemID, name = Util.Lower(display.name) }
			end
		end
	end
	for itemID in pairs(SR.StaticData and SR.StaticData.items or {}) do
		Add(itemID)
	end
	-- Items with no row in the data: found once the client has them (Add asks for them).
	for _, itemID in ipairs(SR.StaticData and SR.StaticData.serverItems or {}) do
		Add(itemID)
	end
	for _, buyList in pairs(SR.DB.global.buyLists.lists or {}) do
		for _, item in ipairs(buyList.items) do
			Add(item.itemID)
		end
	end
	for _, itemID in ipairs(SR.DB.global.recentLookups or {}) do
		Add(itemID)
	end
	return list
end

local function Rank(name, text)
	local position = name:find(text, 1, true)
	if not position then
		return nil
	elseif position == 1 then
		return 1 -- "light" -> "Light Leather"
	elseif WORD_BREAKS[name:sub(1, position - 1):match("[^\128-\191][\128-\191]*$")] then
		return 2 -- "leather" -> "Light Leather"
	end
	return 3 -- "eath" -> "Light Leather"
end

function ItemSearch:Find(text, limit)
	text = Util.Lower((text or ""):match("^%s*(.-)%s*$"))
	if strlenutf8(text) < MIN_LENGTH then
		return {}
	end
	index = index or Build()
	local matches = {}
	for _, entry in ipairs(index) do
		local rank = Rank(entry.name, text)
		if rank then
			matches[#matches + 1] = { itemID = entry.itemID, name = entry.name, rank = rank }
		end
	end
	table.sort(matches, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		elseif #a.name ~= #b.name then
			return #a.name < #b.name
		end
		return a.name < b.name
	end)
	local result = {}
	for i = 1, math.min(#matches, limit or 8) do
		result[i] = matches[i].itemID
	end
	return result
end

-- A name typed in full, without picking it from the suggestions.
function ItemSearch:FindByName(text)
	text = Util.Lower((text or ""):match("^%s*(.-)%s*$"))
	local best = self:Find(text, 1)[1]
	if best and Util.Lower(Util.GetItemDisplay(best).name or "") == text then
		return best
	end
end

function ItemSearch:OnEnable()
	SR:RegisterCallback("BUYLISTS_UPDATED", function()
		self:Reset()
	end)
	SR:RegisterCallback("ITEM_INFO_RECEIVED", function()
		self:Reset()
	end)
end
