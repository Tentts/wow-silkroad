--[[ SilkRoad - Core/BuyLists.lua
	Buy lists: named sets of items to buy at the auction house, each with
	how many to get. Managed on the Buy Lists page, filled from a recipe's
	right-click menu, and bought from the Buy Lists tab of the auction house.

	Lists are shared by all characters (SilkRoadDB.buyLists). What is still
	to buy compares the wanted amount with what the current character has.

	One more list, the temporary one (id TEMP_ID), holds the reagents of the
	recipe last searched from the professions window. It lives only in this
	session and isn't among GetLists(); SaveTemporary keeps it.

	Fires BUYLISTS_UPDATED when a list is created, changed or deleted.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local BuyLists = SR:NewComponent("BuyLists")

local MAX_QUANTITY = 99999

BuyLists.TEMP_ID = 0 -- saved lists are numbered from 1

function BuyLists:OnInitialize()
	local store = SR.DB.global.buyLists
	store.lists = store.lists or {}
	store.nextID = store.nextID or 1
	self.store = store
end

local function Changed()
	SR:Fire("BUYLISTS_UPDATED")
end

local function ClampQuantity(quantity)
	quantity = math.floor(tonumber(quantity) or 0)
	return math.min(MAX_QUANTITY, math.max(0, quantity))
end

---------------------------------------------------------------------------
-- Lists
---------------------------------------------------------------------------

-- Every list, sorted by name.
function BuyLists:GetLists()
	local lists = {}
	for _, list in pairs(self.store.lists) do
		lists[#lists + 1] = list
	end
	table.sort(lists, function(a, b)
		return Util.Lower(a.name) < Util.Lower(b.name)
	end)
	return lists
end

function BuyLists:GetList(id)
	if id == self.TEMP_ID then
		return self.temporary
	end
	return id and self.store.lists[id] or nil
end

function BuyLists:FindByName(name)
	name = Util.Lower(name)
	for _, list in pairs(self.store.lists) do
		if Util.Lower(list.name) == name then
			return list
		end
	end
end

-- "Name", or "Name (2)", "Name (3)"... when the name is taken.
function BuyLists:UniqueName(name, exceptID)
	name = (name or ""):match("^%s*(.-)%s*$")
	if name == "" then
		name = L["Buy list"]
	end
	local candidate, n = name, 1
	while true do
		local existing = self:FindByName(candidate)
		if not existing or existing.id == exceptID then
			return candidate
		end
		n = n + 1
		candidate = ("%s (%d)"):format(name, n)
	end
end

function BuyLists:Create(name)
	local id = self.store.nextID
	self.store.nextID = id + 1
	local list = { id = id, name = self:UniqueName(name), items = {}, created = time() }
	self.store.lists[id] = list
	Changed()
	return list
end

function BuyLists:Rename(id, name)
	local list = self:GetList(id)
	if list then
		list.name = self:UniqueName(name, id)
		Changed()
	end
	return list
end

function BuyLists:Duplicate(id)
	local source = self:GetList(id)
	if not source then
		return nil
	end
	local copy = self:Create(source.name)
	for _, item in ipairs(source.items) do
		copy.items[#copy.items + 1] = { itemID = item.itemID, quantity = item.quantity }
	end
	Changed()
	return copy
end

function BuyLists:Delete(id)
	if id == self.TEMP_ID and self.temporary then
		self.temporary = nil
		Changed()
	elseif self.store.lists[id] then
		self.store.lists[id] = nil
		Changed()
	end
end

-- Replaces the temporary list with a recipe's reagents for one craft.
-- Returns the list (nil when there is nothing to buy: every reagent is
-- soulbound), the vendor-sold itemIDs and the soulbound ones left out.
function BuyLists:SetTemporaryFromRecipe(recipe)
	local reagents, vendorSold, bound = self:RecipeReagents(recipe, 1)
	if #reagents == 0 then
		return nil, vendorSold, bound
	end
	self.temporary = { id = self.TEMP_ID, name = recipe.name or L["Recipe"], items = {}, created = time() }
	for _, reagent in ipairs(reagents) do
		self:AddItem(self.TEMP_ID, reagent.itemID, reagent.quantity, true)
	end
	Changed()
	return self.temporary, vendorSold, bound
end

-- Keeps the temporary list as a saved one and drops the temporary one.
function BuyLists:SaveTemporary(name)
	local source = self.temporary
	if not source then
		return nil
	end
	local list = self:Create(name)
	for _, item in ipairs(source.items) do
		list.items[#list.items + 1] = { itemID = item.itemID, quantity = item.quantity }
	end
	self.temporary = nil
	Changed()
	return list
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

function BuyLists:GetItem(list, itemID)
	for index, item in ipairs(list.items) do
		if item.itemID == itemID then
			return item, index
		end
	end
end

-- Adds to the amount wanted (creating the entry if needed).
function BuyLists:AddItem(id, itemID, quantity, silent)
	local list = self:GetList(id)
	quantity = ClampQuantity(quantity)
	if not list or not itemID or quantity <= 0 then
		return nil
	end
	local item = self:GetItem(list, itemID)
	if item then
		item.quantity = ClampQuantity(item.quantity + quantity)
	else
		item = { itemID = itemID, quantity = quantity }
		list.items[#list.items + 1] = item
	end
	if not silent then
		Changed()
	end
	return item
end

-- Sets the amount wanted; 0 removes the item.
function BuyLists:SetQuantity(id, itemID, quantity)
	local list = self:GetList(id)
	if not list then
		return
	end
	-- Two values: "list and self:GetItem(...)" would keep only the first and
	-- leave index nil, and table.remove(items, nil) removes the last item.
	local item, index = self:GetItem(list, itemID)
	if not item then
		return
	end
	quantity = ClampQuantity(quantity)
	if quantity == 0 then
		table.remove(list.items, index)
	else
		item.quantity = quantity
	end
	Changed()
end

function BuyLists:RemoveItem(id, itemID)
	self:SetQuantity(id, itemID, 0)
end

---------------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------------

-- Reagents a recipe needs for `crafts` crafts, all of them. raw = true
-- lists the raw materials instead, for crafting every intermediate step
-- yourself (see Recipes:Breakdown).
-- Soulbound reagents nobody sells (Skin of Shadow) are left out: they can't
-- be bought, the player gets them themselves.
-- Returns { { itemID, quantity }, ... }, { itemID a merchant was seen selling, ... },
-- { soulbound itemID left out, ... }.
function BuyLists:RecipeReagents(recipe, crafts, raw)
	crafts = math.max(1, math.floor(tonumber(crafts) or 1))
	local list = recipe.reagents or {}
	if raw then
		list = SR.Recipes:Breakdown(recipe, crafts)
		crafts = 1 -- Breakdown's counts are for every craft already
	end
	local reagents, vendorSold, bound = {}, {}, {}
	for _, reagent in ipairs(list) do
		if SR.Prices:IsBound(reagent.itemID) and not SR.Prices:GetVendorBuyPrice(reagent.itemID) then
			bound[#bound + 1] = reagent.itemID
		else
			reagents[#reagents + 1] = { itemID = reagent.itemID, quantity = reagent.count * crafts }
			if SR.Prices:IsSoldByVendor(reagent.itemID) then -- seen at a merchant, not only in QuestieDB
				vendorSold[#vendorSold + 1] = reagent.itemID
			end
		end
	end
	return reagents, vendorSold, bound
end

-- Adds a recipe's reagents (raw = true: its raw materials) to a list;
-- listID nil creates a new list named after the recipe. Returns the list,
-- how many reagents were added, the itemIDs among them that a vendor
-- also sells (often cheaper than the auction house) and the soulbound ones
-- left out. When every reagent is soulbound nothing is added and no list is
-- created (list nil).
function BuyLists:AddRecipe(listID, recipe, crafts, raw)
	local reagents, vendorSold, bound = self:RecipeReagents(recipe, crafts, raw)
	if #reagents == 0 then
		return nil, 0, vendorSold, bound
	end
	local list = self:GetList(listID)
	if not list then
		local name = L["%s x%d"]:format(recipe.name or L["Recipe"], math.max(1, math.floor(tonumber(crafts) or 1)))
		if raw then
			name = name .. " " .. L["(raw)"]
		end
		list = self:Create(name)
	end
	for _, reagent in ipairs(reagents) do
		self:AddItem(list.id, reagent.itemID, reagent.quantity, true)
	end
	Changed()
	return list, #reagents, vendorSold, bound
end

---------------------------------------------------------------------------
-- Progress
---------------------------------------------------------------------------

-- What's left to buy: entries { itemID, quantity, have, remaining,
-- unitPrice (lowest auction buyout, or nil), cost (remaining x unitPrice) },
-- plus totals { items, done, cost, unpriced }.
function BuyLists:GetProgress(list)
	local entries = {}
	local totals = { items = 0, done = 0, cost = 0, unpriced = 0 }
	for _, item in ipairs(list and list.items or {}) do
		local have = SR.Game.GetItemCount(item.itemID)
		local remaining = math.max(0, item.quantity - have)
		local unitPrice = SR.Prices:GetAuctionPrice(item.itemID)
		local entry = {
			itemID = item.itemID, quantity = item.quantity, have = have, remaining = remaining,
			unitPrice = unitPrice, cost = unitPrice and unitPrice * remaining or nil,
		}
		entries[#entries + 1] = entry
		totals.items = totals.items + 1
		if remaining == 0 then
			totals.done = totals.done + 1
		elseif entry.cost then
			totals.cost = totals.cost + entry.cost
		else
			totals.unpriced = totals.unpriced + 1
		end
	end
	return entries, totals
end

-- Table rows for a list's items (Buy Lists page and auction house tab):
-- progress entries plus name, icon, quality and supplyWarning (too few on sale).
function BuyLists:BuildItemRows(list)
	local entries, totals = self:GetProgress(list)
	for _, entry in ipairs(entries) do
		local display = Util.GetItemDisplay(entry.itemID)
		entry.name, entry.icon, entry.link = display.name, display.icon, display.link
		entry.quality = entry.remaining == 0 and 0 or display.quality -- done: shown grey
		entry.vendorSold = SR.Prices:IsSoldByVendor(entry.itemID)
		if entry.unitPrice and entry.remaining > 0 and not entry.vendorSold then
			entry.supplyWarning = SR.Prices:DescribeSupply(entry.itemID, entry.remaining)
		end
	end
	return entries, totals
end

-- One line: items done and what's left to spend.
function BuyLists:DescribeTotals(totals)
	if totals.items == 0 then
		return ""
	end
	local text = L["%d of %d items done"]:format(totals.done, totals.items)
	if totals.done < totals.items then
		text = text .. "  |  " .. L["about %s left to spend"]:format(Util.FormatMoney(totals.cost))
		if totals.unpriced > 0 then
			text = text .. " " .. L["(%d without a price)"]:format(totals.unpriced)
		end
	end
	return text
end
