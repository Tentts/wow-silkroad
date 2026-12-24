--[[ SilkRoad - UI/Tooltip.lua
	Adds SilkRoad's prices to item tooltips, like Auctionator's lines:
	  SilkRoad vendor    what a vendor pays for one
	  SilkRoad auction   lowest auction buyout, for items that can be sold
	                     (not bind-on-pickup, soulbound, account-bound or quest items)
	Settings > General picks the mode: off, single item, whole stack
	("SilkRoad vendor x20"), or single and stack on one line, the stack's
	total in brackets ("SilkRoad vendor   1s 20c (24s)"). Stacks are the ones
	in the bags, bank and reagent bag; holding Shift swaps single and whole
	stack while hovering.

	Below the prices, the recipes that use the item as a reagent: favorites
	only, learned ones, all, or none (Settings > General), at most
	MAX_RECIPE_LINES of them, favorites and learned recipes first.

	Optionally (Settings > General), a line under the auction price says how
	many were on sale in SilkRoad's last scan ("SilkRoad on sale"), and a
	last line says how old the auction price is: "25 min ago", "1 h 20 min
	ago", "3 h ago".

	Gear with a random suffix ("of the Bear") shows its own variant's auction
	price, number on sale and age, never another variant's.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local Tooltip = SR:NewComponent("Tooltip")

local LABEL_R, LABEL_G, LABEL_B = 0.9, 0.76, 0.36 -- SilkRoad gold
local MAX_RECIPE_LINES = 8

-- Tooltip lines that mean the item can't go on the auction house.
local function IsBound(data)
	local bindTexts = {}
	for _, text in ipairs({ ITEM_SOULBOUND, ITEM_BIND_ON_PICKUP, ITEM_BIND_QUEST, ITEM_ACCOUNTBOUND, ITEM_BNETACCOUNTBOUND }) do
		if text then
			bindTexts[text] = true
		end
	end
	for _, line in ipairs(data.lines or {}) do
		if line.leftText and bindTexts[line.leftText] then
			return true
		end
	end
	return false
end

-- What to show for a stack of `count`: "single", "stack" or "both".
-- Shift swaps single and stack while held.
local function ShownAs(mode, count)
	if count <= 1 then
		return "single"
	elseif mode == "both" then
		return "both"
	end
	local stack = mode == "stack"
	if IsShiftKeyDown() then
		stack = not stack
	end
	return stack and "stack" or "single"
end

-- Spaces after the value: a margin between it and the tooltip's right edge.
Tooltip.VALUE_PADDING = "  "

-- The value is right-aligned, so a long one (a price with the stack's total)
-- grows to the left from the tooltip's right edge instead of from its centre.
local function AddLine(tooltip, label, value)
	tooltip:AddDoubleLine(label, value .. Tooltip.VALUE_PADDING, LABEL_R, LABEL_G, LABEL_B, 1, 1, 1)
	local name = tooltip.GetName and tooltip:GetName()
	local right = name and tooltip.NumLines and _G[name .. "TextRight" .. tooltip:NumLines()]
	if right and right.SetJustifyH then
		right:SetJustifyH("RIGHT")
	end
end

-- Money for tooltip lines. The game's coin icons ("|T...:0:0:2:0|t") are
-- shifted 2 px right, which the tooltip leaves out when it measures a line,
-- so a line with many of them (one item's price and the stack's) ran past
-- the tooltip's right edge. A space before each icon gives the same gap and
-- is measured.
function Tooltip.FormatMoney(copper)
	return (Util.FormatMoney(copper):gsub("(|T[^:|]+:%d+:%d+):(%-?%d+):(%-?%d+)|t", function(texture, x, y)
		if x == "0" then
			return nil -- no offset: leave it as it is
		end
		return " " .. texture .. ":0:" .. y .. "|t"
	end))
end

-- One price as shown: one item's, the stack's, or one item's with the
-- stack's total in brackets after it.
local function AddPrice(tooltip, singleLabel, stackLabel, price, count, shownAs)
	local Money = Tooltip.FormatMoney
	if shownAs == "stack" then
		AddLine(tooltip, stackLabel:format(count), Money(price * count))
	elseif shownAs == "both" then
		AddLine(tooltip, singleLabel, ("%s (%s)"):format(Money(price), Money(price * count)))
	else
		AddLine(tooltip, singleLabel, Money(price))
	end
end

-- "SilkRoad data age" for the auction price shown, when the setting is on.
function Tooltip:GetDataAgeText(itemID, variant)
	if not SR:GetSetting("tooltipDataAge") then
		return nil
	end
	local seen, text = SR.Prices:GetAuctionPriceAge(itemID, variant)
	if seen then
		return Util.TimeAgo(seen, true)
	end
	return text
end

-- Returns whether lines were added, and the data age line's text (added
-- last, after the recipes) when an auction price was shown.
function Tooltip:AddPriceLines(tooltip, data)
	local mode = SR:GetSetting("tooltipMode")
	if mode == "off" or not data or type(data.id) ~= "number" then
		return false
	end
	local itemID = data.id
	local added = false
	local count = SR.Game.GetTooltipStackCount(tooltip) or 1
	local shownAs = ShownAs(mode, count)

	local vendor = SR.Prices:GetVendorSellPrice(itemID)
	if vendor and vendor > 0 then
		AddPrice(tooltip, L["SilkRoad vendor"], L["SilkRoad vendor x%d"], vendor, count, shownAs)
		added = true
	end

	local age
	if not IsBound(data) then
		local title = data.lines and data.lines[1] and data.lines[1].leftText
		local variant = SR.Game.GetVariant(itemID, data.hyperlink, title)
		local auction = SR.Prices:GetAuctionPrice(itemID, variant)
		if auction then
			AddPrice(tooltip, L["SilkRoad auction"], L["SilkRoad auction x%d"], auction, count, shownAs)
			age = self:GetDataAgeText(itemID, variant)
		else
			AddLine(tooltip, L["SilkRoad auction"], Util.ColorText(L["no data"], "ff808080"))
		end
		-- How many were on sale, from SilkRoad's own scans (whatever the price source).
		local onSale = SR:GetSetting("tooltipQuantity") and SR.Prices:GetAuctionQuantity(itemID, variant)
		if onSale then
			local supply = auction and SR.Prices:GetSupply(itemID, nil, variant) -- without a price, nothing to doubt
			local text = Util.FormatNumber(onSale)
			AddLine(tooltip, L["SilkRoad on sale"], supply and SR.Prices:MarkPrice(Util.ColorText(text, SR.Prices.SUPPLY_COLOR), supply) or text)
		elseif SR:GetSetting("tooltipQuantity") and variant and SR.Prices:GetAuctionQuantity(itemID) then
			-- The item was scanned, but not this variant on its own.
			AddLine(tooltip, L["SilkRoad on sale"], Util.ColorText(L["no data"], "ff808080"))
		end
		added = true
	end

	return added, age
end

-- Recipes using the item, as the "Recipes in item tooltips" setting picks.
function Tooltip:GetRecipesShown(itemID)
	local mode = SR:GetSetting("tooltipRecipes")
	if mode == "off" then
		return {}
	end
	local recipes = SR.Recipes
	local shown = {}
	for _, recipe in ipairs(recipes:GetRecipesUsing(itemID)) do
		local favorite = recipes:IsFavorite(recipe)
		local known = recipes:IsKnown(recipe) == true
		if mode == "all" or favorite or (mode == "learned" and known) then
			shown[#shown + 1] = { recipe = recipe, favorite = favorite, known = known }
		end
	end
	table.sort(shown, function(a, b)
		if a.favorite ~= b.favorite then
			return a.favorite
		elseif a.known ~= b.known then
			return a.known
		elseif (a.recipe.learn or 0) ~= (b.recipe.learn or 0) then
			return (a.recipe.learn or 0) < (b.recipe.learn or 0)
		end
		return (a.recipe.name or "") < (b.recipe.name or "")
	end)
	return shown
end

function Tooltip:AddRecipeLines(tooltip, data)
	if not data or type(data.id) ~= "number" then
		return false
	end
	local shown = self:GetRecipesShown(data.id)
	if #shown == 0 then
		return false
	end
	local professionNames = {}
	for _, profession in ipairs(SR.Recipes:GetProfessions()) do
		professionNames[profession.id] = profession.name
	end
	tooltip:AddDoubleLine(L["SilkRoad: used in"], "", LABEL_R, LABEL_G, LABEL_B, 1, 1, 1)
	for index = 1, math.min(#shown, MAX_RECIPE_LINES) do
		local entry = shown[index]
		local name = entry.recipe.name or "?"
		if entry.favorite then
			name = SR.Recipes.FAVORITE_ICON .. " " .. name
		end
		local r, g, b = 1, 1, 1
		if not entry.known then
			r, g, b = 0.6, 0.6, 0.6 -- not learned
		end
		tooltip:AddDoubleLine("  " .. name, professionNames[entry.recipe.skillLine] or "", r, g, b, 0.6, 0.6, 0.6)
	end
	if #shown > MAX_RECIPE_LINES then
		tooltip:AddDoubleLine("  " .. L["and %d more"]:format(#shown - MAX_RECIPE_LINES), "", 0.6, 0.6, 0.6, 1, 1, 1)
	end
	return true
end

function Tooltip:OnItemTooltip(tooltip, data)
	local prices, age = self:AddPriceLines(tooltip, data)
	local recipes = self:AddRecipeLines(tooltip, data)
	if age then
		tooltip:AddDoubleLine(L["SilkRoad data age"], age, LABEL_R, LABEL_G, LABEL_B, 0.7, 0.7, 0.7)
	end
	if (prices or recipes) and tooltip:IsShown() then
		tooltip:Show() -- resize to fit the new lines
	end
end

function Tooltip:OnEnable()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		return
	end
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		self:OnItemTooltip(tooltip, data)
	end)
	-- Pressing or releasing Shift while hovering switches between one item and the stack.
	for _, event in ipairs(SR.Game.events.modifiersChanged) do
		SR:RegisterEvent(event, function(_, key)
			local mode = SR:GetSetting("tooltipMode")
			if (key == "LSHIFT" or key == "RSHIFT") and (mode == "single" or mode == "stack")
				and GameTooltip:IsShown() and SR.Game.GetTooltipStackCount(GameTooltip) then
				SR.Game.RefreshTooltip(GameTooltip)
			end
		end)
	end
end
