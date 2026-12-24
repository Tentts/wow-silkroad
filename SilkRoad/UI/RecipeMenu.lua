--[[ SilkRoad - UI/RecipeMenu.lua
	The right-click menu for a recipe, shared by the Recipes and Leveling
	Guide pages: track it in the game's objective tracker (its reagents are
	listed under the quests), mark it as a favorite, add its reagents (or the
	raw materials, for crafting every step) to a buy list (soulbound ones
	are left out: they can't be bought), see where to farm a reagent, or
	see where to get it. The Leveling Guide adds options of its own.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util
local Widgets = SR.Widgets

-- Worth knowing before buying at the auction house: which of the items a
-- merchant was seen selling, and for how much.
function SR.UI:ShowVendorNotice(itemIDs)
	if #itemIDs == 0 then
		return
	end
	local lines = {}
	for _, itemID in ipairs(itemIDs) do
		local price = SR.Prices:GetVendorBuyPrice(itemID)
		lines[#lines + 1] = Util.GetItemDisplay(itemID).name .. "  " .. Util.FormatMoney(price)
	end
	Widgets.Notice(L.VENDOR_REAGENTS_NOTICE .. "\n\n" .. table.concat(lines, "\n"))
end

-- Asks how many crafts, then adds the reagents (raw: the raw materials)
-- to the list (nil = a new one).
local function AddToBuyList(recipe, listID, crafts, raw)
	Widgets.Prompt(L["How many times will you craft %s?"]:format(recipe.name or L["Recipe"]), crafts or 1, function(text)
		local count = math.max(1, math.floor(tonumber(text) or 1))
		local list, added, vendorSold, bound = SR.BuyLists:AddRecipe(listID, recipe, count, raw)
		local boundNames = {}
		for _, itemID in ipairs(bound) do
			boundNames[#boundNames + 1] = Util.GetItemDisplay(itemID).name
		end
		if not list then
			SR:Print(L["Nothing to buy for %s: its reagents are soulbound (%s)."]:format(
				recipe.name or L["Recipe"], table.concat(boundNames, ", ")))
			return
		end
		SR:Print(L["Added %d reagents to the buy list %s."]:format(added, list.name))
		if #bound > 0 then
			SR:Print(L["Left out, soulbound: get them yourself (%s)."]:format(table.concat(boundNames, ", ")))
		end
		SR.UI:ShowVendorNotice(vendorSold)
	end, true)
end

-- The reagents, then the raw materials crafting every step would need
-- (when some reagent can be crafted), each once: pick one to see where to
-- farm it.
local function ShowFarmMenu(recipe, owner, rawMaterials)
	local options, seen = {}, {}
	local function Add(itemID)
		if not seen[itemID] then
			seen[itemID] = true
			options[#options + 1] = { label = Util.GetItemDisplay(itemID).name or ("#" .. itemID), itemID = itemID }
		end
	end
	for _, reagent in ipairs(recipe.reagents) do
		Add(reagent.itemID)
	end
	for _, material in ipairs(rawMaterials or {}) do
		Add(material.itemID)
	end
	SR.Game.ShowMenu(owner, L["Where to farm"], options, function(option)
		SR.SourcePopup:ShowItem(option.itemID)
	end)
end

local function ShowBuyListMenu(recipe, owner, crafts, raw)
	local options = { { label = L["New buy list"], listID = nil } }
	for _, list in ipairs(SR.BuyLists:GetLists()) do
		options[#options + 1] = { label = list.name, listID = list.id }
	end
	SR.Game.ShowMenu(owner, raw and L["Add raw materials to a buy list"] or L["Add to a buy list"], options, function(option)
		AddToBuyList(recipe, option.listID, crafts, raw)
	end)
end

-- One item, on a list the player picks.
function SR.UI:ShowItemBuyListMenu(itemID, owner)
	local options = { { label = L["New buy list"], listID = nil } }
	for _, list in ipairs(SR.BuyLists:GetLists()) do
		options[#options + 1] = { label = list.name, listID = list.id }
	end
	SR.Game.ShowMenu(owner, L["Add to a buy list"], options, function(option)
		local name = Util.GetItemDisplay(itemID).name
		local list = option.listID and SR.BuyLists:GetList(option.listID) or SR.BuyLists:Create(SR.BuyLists:UniqueName(name))
		SR.BuyLists:AddItem(list.id, itemID, 1)
		SR:Print(L["Added %s to the buy list %s."]:format(name, list.name))
	end)
end

-- Shift-click on a recipe: shows it in the professions window, when the
-- character has the profession and the recipe. SilkRoad's window closes, as
-- it would cover that one.
function SR.UI:OpenInProfession(recipe)
	local profession
	for _, entry in ipairs(SR.Recipes:GetProfessions()) do
		if entry.id == recipe.skillLine then
			profession = entry
			break
		end
	end
	if not (profession and profession.learned) then
		SR:Print(L["You don't have %s."]:format(profession and profession.name or "?"))
	elseif not (recipe.auto or SR.Recipes:IsKnown(recipe)) then
		SR:Print(L["You haven't learned %s."]:format(recipe.name))
	elseif SR.Game.OpenRecipe(recipe.id) then
		self:Hide()
	else
		SR:Print(L["The game couldn't open %s. Open your profession window and try again."]:format(recipe.name))
	end
end

-- crafts: suggested number of crafts (the guide step's), default 1.
-- extra: more options for the page's own menu, { label, onPick }, or nil.
function SR.UI:ShowRecipeMenu(recipe, owner, crafts, extra)
	if not recipe then
		return
	end
	local tracked = SR.Recipes:IsTracked(recipe)
	local favorite = SR.Recipes:IsFavorite(recipe)
	local options = {
		{ label = tracked and L["Stop tracking"] or L["Track in objectives"], action = "track" },
		{ label = favorite and L["Remove from favorites"] or L["Add to favorites"], action = "favorite" },
		{ label = L["Add to a buy list..."], action = "buylist" },
	}
	-- Only when some reagent can be crafted (see Recipes:Breakdown).
	local raw, steps = SR.Recipes:Breakdown(recipe, 1, true)
	if #steps > 0 then
		options[#options + 1] = { label = L["Add raw materials to a buy list..."], action = "buylist", raw = true }
	end
	if #recipe.reagents > 0 then
		options[#options + 1] = { label = L["Where to farm the materials..."], action = "farm" }
	end
	options[#options + 1] = { label = L["Where to get it"], action = "sources" }
	for _, option in ipairs(extra or {}) do
		options[#options + 1] = option
	end
	SR.Game.ShowMenu(owner, recipe.name or L["Recipe"], options, function(option)
		if option.onPick then
			option.onPick()
		elseif option.action == "track" then
			SR.Recipes:SetTracked(recipe, not tracked)
		elseif option.action == "favorite" then
			SR.Recipes:SetFavorite(recipe, not favorite)
		elseif option.action == "buylist" then
			ShowBuyListMenu(recipe, owner, crafts, option.raw)
		elseif option.action == "farm" then
			ShowFarmMenu(recipe, owner, #steps > 0 and raw or nil)
		else
			SR.SourcePopup:Show(recipe)
		end
	end)
end
