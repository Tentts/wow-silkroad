--[[ SilkRoad - Game/Forever.lua
	The SR.Game adapter for World of Warcraft: Forever (modern "mainline" UI
	APIs with Classic content). The rest of SilkRoad never calls these game
	APIs directly; another game version gets its own Game/<Flavor>.lua with
	the same functions.

	SR.Game.events                         event names, by purpose
	(gold, loot, clock and session functions: Game/ForeverIncome.lua)
	SR.Game.GetPlayerProfessions()         { { skillLine, name, icon, rank, maxRank }, ... }
	SR.Game.ReadOpenProfession()           { [recipeID] = learned }, { [recipeID] = true } (favorites),
	                                       { [recipeID] = { difficulty, skillUps } } for the open
	                                       window, or nil, reason. difficulty: 0 orange,
	                                       1 yellow, 2 green, 3 grey (at the current skill)
	SR.Game.IsRecipeFavorite / SetRecipeFavorite(recipeID[, favorite])  the professions window's favorites
	SR.Game.GetRecipeProfession(recipeID)  { id, name } for recipes missing from the game data
	SR.Game.IsRecipeKnown(recipeID)        true / false from the spellbook, nil if unknown
	SR.Game.IsSpellKnown(spellID)          the same for any spell (specializations)
	SR.Game.GetSpellName(spellID)          a spell's name in the client's language
	SR.Game.ReadRecipeSchematic(recipeID)  { name, icon, product, quantityMin, quantityMax, reagents,
	                                       exact (false when a reagent isn't known for sure) }
	SR.Game.GetClientBuild()               the game's build number (71619), or nil
	SR.Game.ReadMerchant()                 { { itemID, price (per item) }, ... }
	SR.Game.GetMerchantNpcID()             the open merchant's NPC ID, or nil
	SR.Game.GetAreaName(areaID)            zone / dungeon name
	SR.Game.GetItemCount(itemID)           how many the character has (bags and bank)
	SR.Game.IsRecipeTracked / SetRecipeTracked(recipeID[, tracked])  the objective tracker's recipe list
	  SR.Game.IsGear(itemID)                 weapon or armour
	  SR.Game.GetVariant(itemID, link[, title])  a random suffix's variant ("of the Bear"): { suffix = number, link }, or nil
	  SR.Game.GetSuffixesByName(itemID, name)  the suffix numbers a full name has, nil while the item loads
	  SR.Game.GetSuffixFromLink(link)        a link's suffix number, or nil
	  SR.Game.GetItemKeyName(itemKey)        an auction house item key's full name, nil while it loads
	  SR.Game.ReadGear(itemID[, itemKey])    a piece of gear with its stats, nil while it loads
	  SR.Game.ReadGearLink(link)             the same for an item link
	  SR.Game.SetGearTooltip(tooltip, gear)  shows that piece, the exact variant, in a tooltip
	  SR.Game.GetEquippedLink(slotID)        what the character wears in an equipment slot
	  SR.Game.GetPlayerClass / GetPlayerLevel / CanDualWield()
	  SR.Game.GetSlotName(inventoryType) / GetSubclassName(classID, subclassID)  in the client's language
	  SR.Game.GetGearCategoryName(key)       "weapons", "armor", "oneHanded"... as the auction house calls them
	  SR.Game.OpenRecipe(recipeID)           shows it in the professions window
	SR.Game.GetRecipeName / GetItemName / GetProfessionName(id)  names in the client's language, or nil
	SR.Game.SetWaypoint(uiMapID, x, y, title)  x, y in 0..1; returns true on success
	SR.Game.GetMapArt(uiMapID)             a zone map's tiles, to draw it in SilkRoad's own frames
	SR.Game.GetMapOverlays(uiMapID)        its painted areas (subzones), all of them when the data has them
	SR.Game.HasAtlas(name)                 whether the client has a texture atlas of that name
	SR.Game.Auction*                       searching and buying one item at the auction house
	SR.Game.AuctionBrowse* / browseEvents  the summary scan: every item, page by page
	SR.Game.AuctionBrowseGear(query)       a browse search for some kinds of gear
	SR.Game.HookAuctionBrowse(onQuery)     onQuery() after any browse search (anyone's)
	SR.Game.HookAuctionUse(onUse)          onUse() after any search, purchase or posting (anyone's)
	SR.Game.IsAuctionItemShown()           whether Blizzard's window shows an item to buy or sell
	SR.Game.GetTrackedRecipes()            { recipeID, ... } in the objective tracker
	SR.Game.GetAuctionHouseKey()           which auction house the character uses ("PvP Horde"), or nil
	SR.Game.GetRulesetName()               "PvP", "PvE", "RP", "RPPvP" or "HC"
	SR.Game.HookRecipeView(onShow)         onShow(form, recipeID) whenever the professions window shows a recipe
	SR.Game.IsInventoryFullError(message)  whether a UI error message says the bags are full
	SR.Game.GetLootItems()                 { { itemID, count, variant }, ... } in the open loot window
	SR.Game.GetBagItems()                  { { bag, slot, itemID, count, bound, variant }, ... } in the bags
	SR.Game.ForEachBagButton(fn)           fn(button, bag, slot) for every bag slot button on screen
	SR.Game.OpenBags()                     opens the bags
	SR.Game.GetRecipeViewAnchor(form)      the lowest reagent list in that view, to place things under
]]
local _, SR = ...
if SR.flavor ~= "forever" then
	return
end

local Game = {}
SR.Game = Game

Game.events = {
	professionChanged = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" },
	merchantChanged = { "MERCHANT_SHOW", "MERCHANT_UPDATE" },
	spellsChanged = { "LEARNED_SPELL_IN_SKILL_LINE", "SKILL_LINES_CHANGED" },
	bagsChanged = { "BAG_UPDATE_DELAYED" },
	trackedRecipesChanged = { "TRACKED_RECIPE_UPDATE" },
	favoritesChanged = { "TRADE_SKILL_FAVORITES_CHANGED" }, -- (isFavorite, recipeID)
	uiError = { "UI_ERROR_MESSAGE" }, -- (errorType, message)
	modifiersChanged = { "MODIFIER_STATE_CHANGED" },
	equipmentChanged = { "PLAYER_EQUIPMENT_CHANGED" },
}

function Game.GetPlayerProfessions()
	local list = {}
	local indices = { n = select("#", GetProfessions()), GetProfessions() }
	for i = 1, indices.n do
		local index = indices[i]
		if index then
			local name, icon, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
			if name then
				list[#list + 1] = { skillLine = skillLine, name = name, icon = icon, rank = rank, maxRank = maxRank }
			end
		end
	end
	return list
end

-- Recipes listed in the open profession window, learned or not:
-- { [recipeID] = learned }, plus { [recipeID] = true } for the window's
-- favorites. Which profession the window shows doesn't matter (and Forever
-- doesn't always say): every recipe ID belongs to one profession. Returns
-- nil plus the reason when there's nothing to read.
function Game.ReadOpenProfession()
	if C_TradeSkillUI.IsTradeSkillLinked() or C_TradeSkillUI.IsTradeSkillGuild() then
		return nil, "another player's profession is shown"
	end
	local learned, favorites, colors, count = {}, {}, {}, 0
	for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
		local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
		if recipe then
			learned[recipeID] = recipe.learned and true or false
			favorites[recipeID] = recipe.favorite and true or nil
			-- The colour the window shows the recipe in (Enum.TradeskillRelativeDifficulty).
			if recipe.relativeDifficulty then
				colors[recipeID] = { difficulty = recipe.relativeDifficulty, skillUps = recipe.numSkillUps }
			end
			count = count + 1
		end
	end
	if count == 0 then
		return nil, "the profession window has no recipes yet"
	end
	return learned, favorites, colors
end

-- The professions window's own favorites. Blizzard only lets learned
-- recipes be favorites; nil when the game can't say.
function Game.IsRecipeFavorite(recipeID)
	local ok, favorite = pcall(C_TradeSkillUI.IsRecipeFavorite, recipeID)
	if ok and favorite ~= nil then
		return favorite and true or false
	end
end

function Game.SetRecipeFavorite(recipeID, favorite)
	pcall(C_TradeSkillUI.SetRecipeFavorite, recipeID, favorite and true or false)
end

-- Profession of a recipe the game data doesn't have: { id, name } or nil.
function Game.GetRecipeProfession(recipeID)
	local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
	if not ok or not info then
		return nil
	end
	local id = (info.parentProfessionID and info.parentProfessionID > 0 and info.parentProfessionID) or info.professionID
	if id and id > 0 then
		return { id = id, name = info.parentProfessionName or info.professionName }
	end
end

-- Whether this character knows a recipe, from the spellbook (recipes are
-- spells). nil when the game can't say.
function Game.IsRecipeKnown(recipeID)
	return Game.IsSpellKnown(recipeID)
end

-- Whether this character knows a spell (recipes, specializations). nil when
-- the game can't say.
function Game.IsSpellKnown(spellID)
	local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
	if ok and known ~= nil then
		return known and true or false
	end
end

function Game.GetSpellName(spellID)
	return C_Spell.GetSpellName(spellID)
end

function Game.ReadRecipeSchematic(recipeID)
	local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
	if not schematic then
		return nil
	end
	local reagents, exact = {}, true
	for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
		local reagent = slot.reagents and slot.reagents[1]
		if slot.required and reagent and reagent.itemID then
			reagents[#reagents + 1] = { itemID = reagent.itemID, count = slot.quantityRequired }
		end
		-- A required slot with nothing in it yet, or a choice of items.
		if slot.required and not (reagent and reagent.itemID and #slot.reagents == 1 and (slot.quantityRequired or 0) > 0) then
			exact = false
		end
	end
	return {
		name = schematic.name,
		icon = schematic.icon,
		product = schematic.outputItemID,
		quantityMin = schematic.quantityMin,
		quantityMax = schematic.quantityMax,
		reagents = reagents,
		exact = exact and #reagents > 0,
	}
end

function Game.GetClientBuild()
	return tonumber((select(2, GetBuildInfo())))
end

-- What the open merchant sells for gold, as a price per single item.
-- Skipped: items bought with tokens or currencies, and limited-stock offers
-- (numAvailable is -1 for unlimited): a merchant selling two Heavy Leather
-- now and then doesn't make it a vendor item.
function Game.ReadMerchant()
	local list = {}
	for index = 1, GetMerchantNumItems() do
		local itemID = GetMerchantItemID(index)
		local info = C_MerchantFrame.GetItemInfo(index)
		local limited = info and info.numAvailable and info.numAvailable >= 0
		if itemID and info and info.price and info.price > 0 and not info.hasExtendedCost and not limited then
			list[#list + 1] = { itemID = itemID, price = info.price / math.max(1, info.stackCount or 1) }
		end
	end
	return list
end

-- The open merchant's NPC ID, from its GUID ("Creature-0-...-npcID-spawnUID"),
-- or nil (a player's or an object's).
function Game.GetMerchantNpcID()
	local guid = UnitGUID("npc")
	if type(guid) ~= "string" then
		return nil
	end
	local kind, npcID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
	if kind == "Creature" or kind == "Vehicle" then
		return tonumber(npcID)
	end
end

-- Names in the client's language. The generated game data is English;
-- these return nil when the game can't answer right away (item names need
-- the item cached), and callers fall back to the English name.
function Game.GetRecipeName(recipeID)
	return C_Spell.GetSpellName(recipeID)
end

function Game.GetItemName(itemID)
	return C_Item.GetItemNameByID(itemID)
end

function Game.GetProfessionName(skillLineID)
	local name = C_TradeSkillUI.GetTradeSkillDisplayName(skillLineID)
	if name and name ~= "" then
		return name
	end
end

-- How many the character has: bags, reagent bag and bank.
function Game.GetItemCount(itemID)
	return C_Item.GetItemCount(itemID, true, false, true) or 0
end

-- Recipe tracking: the game's own profession recipe tracker in the
-- objective tracker (under the quests) lists tracked recipes with their
-- reagent counts.
function Game.IsRecipeTracked(recipeID)
	return C_TradeSkillUI.IsRecipeTracked(recipeID, false) and true or false
end

function Game.GetTrackedRecipes()
	return C_TradeSkillUI.GetRecipesTracked(false) or {}
end

function Game.SetRecipeTracked(recipeID, tracked)
	C_TradeSkillUI.SetRecipeTracked(recipeID, tracked and true or false, false)
end

-- How many items are in the stack an item tooltip shows: for items in the
-- bags, bank or reagent bag. nil when the tooltip isn't about a bag slot.
function Game.GetTooltipStackCount(tooltip)
	local info = tooltip.GetPrimaryTooltipInfo and tooltip:GetPrimaryTooltipInfo()
	local args = info and info.getterName == "GetBagItem" and info.getterArgs
	if args and args[1] and args[2] then
		local item = C_Container.GetContainerItemInfo(args[1], args[2])
		return item and item.stackCount or nil
	end
end

-- Builds a shown tooltip again, so post-call hooks add their lines anew.
function Game.RefreshTooltip(tooltip)
	if tooltip:IsShown() and tooltip.RebuildFromTooltipInfo and tooltip:GetPrimaryTooltipInfo() then
		tooltip:RebuildFromTooltipInfo()
	end
end

-- Blizzard's professions window (load-on-demand Blizzard_Professions).
-- Every time it shows a recipe, its schematic form runs Init(recipeInfo)
-- and lays out the reagents; a post-hook sees the finished layout. onShow
-- gets recipeID nil when the form is cleared.
local PROFESSIONS_ADDON = "Blizzard_Professions"

function Game.HookRecipeView(onShow)
	local function Hook()
		local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
		local form = page and page.SchematicForm
		if not form or form.silkRoadHooked then
			return
		end
		form.silkRoadHooked = true
		hooksecurefunc(form, "Init", function(f, recipeInfo)
			onShow(f, recipeInfo and recipeInfo.recipeID or nil)
		end)
	end
	if C_AddOns.IsAddOnLoaded(PROFESSIONS_ADDON) then
		Hook()
	else
		local function OnAddonLoaded(_, name)
			if name == PROFESSIONS_ADDON then
				SR:UnregisterEvent("ADDON_LOADED", OnAddonLoaded)
				Hook()
			end
		end
		SR:RegisterEvent("ADDON_LOADED", OnAddonLoaded)
	end
end

-- The reagent list things go under: the optional reagents when the recipe
-- has any, else the basic reagents.
function Game.GetRecipeViewAnchor(form)
	if form.OptionalReagents and form.OptionalReagents:IsShown() then
		return form.OptionalReagents
	end
	return form.Reagents
end

-- Since Forever's regional realms (RegionalUniqueNamesEnabled), one
-- auction house is shared by every character of a ruleset and faction, and
-- GetRealmName() is blank. Prices are filed the way Auctionator files them.
function Game.GetRulesetName()
	local rules = Enum and Enum.GameRule
	local function Active(rule)
		return rules and rules[rule] and C_GameRules.IsGameRuleActive(rules[rule]) or false
	end
	local pvp, rp = Active("PvPRuleset"), Active("RPRuleset")
	if pvp and rp then
		return "RPPvP"
	elseif pvp then
		return "PvP"
	elseif rp then
		return "RP"
	elseif Active("HardcoreRuleset") then
		return "HC"
	end
	return "PvE"
end

local function Blank(text)
	return text == nil or text:match("^%s*$") ~= nil
end

-- The name prices are filed under: "<ruleset> <faction>" with regional
-- realms, else the realm name. nil while the game can't say yet.
function Game.GetAuctionHouseKey()
	if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
		local faction = UnitFactionGroup("player")
		if Blank(faction) then
			return nil
		end
		return Game.GetRulesetName() .. " " .. faction
	end
	local realm = GetRealmName()
	if Blank(realm) then
		realm = GetNormalizedRealmName()
	end
	if Blank(realm) then
		return nil
	end
	return realm
end

---------------------------------------------------------------------------
-- Bags and loot (the full-bags helper)
---------------------------------------------------------------------------

local BAGS = { 0, 1, 2, 3, 4, 5 } -- backpack, four bags, reagent bag

function Game.IsInventoryFullError(message)
	return message ~= nil and message == ERR_INV_FULL
end

-- Items still in the open loot window (money and currencies left out).
function Game.GetLootItems()
	local items = {}
	for slot = 1, GetNumLootItems() do
		if GetLootSlotType(slot) == Enum.LootSlotType.Item then
			local link = GetLootSlotLink(slot)
			local itemID = link and tonumber(link:match("item:(%d+)"))
			local _, _, count = GetLootSlotInfo(slot)
			if itemID then
				items[#items + 1] = {
					itemID = itemID, count = math.max(1, count or 1), variant = Game.GetVariant(itemID, link),
				}
			end
		end
	end
	return items
end

function Game.GetBagItems()
	local items = {}
	for _, bag in ipairs(BAGS) do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				items[#items + 1] = {
					bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1,
					bound = info.isBound and true or false,
					variant = Game.GetVariant(info.itemID, info.hyperlink),
				}
			end
		end
	end
	return items
end

-- Bag slot buttons on screen, from Blizzard's bags or a bag addon (Baganator's
-- buttons answer GetBagID / GetID the same way). Walks every frame, so it's
-- for one-off moments only.
function Game.ForEachBagButton(fn)
	local frame = EnumerateFrames()
	while frame do
		if frame.GetBagID and frame:IsVisible() then
			local ok, bag = pcall(frame.GetBagID, frame)
			local slot = ok and type(bag) == "number" and frame:GetID()
			if slot and slot > 0 then
				fn(frame, bag, slot)
			end
		end
		frame = EnumerateFrames(frame)
	end
end

function Game.OpenBags()
	OpenAllBags()
end

function Game.OpenMap(uiMapID)
	OpenWorldMap(uiMapID)
end

-- A small menu at the cursor: a title, then one entry per option;
-- onPick(option) runs for the one clicked. options = { { label, ... }, ... }
function Game.ShowMenu(owner, title, options, onPick)
	MenuUtil.CreateContextMenu(owner, function(_, rootDescription)
		rootDescription:CreateTitle(title)
		for _, option in ipairs(options) do
			rootDescription:CreateButton(option.label, function()
				onPick(option)
			end)
		end
	end)
end

function Game.GetMapName(uiMapID)
	local info = uiMapID and C_Map.GetMapInfo(uiMapID)
	return info and info.name or nil
end

-- Whether an item is a weapon or a piece of armour (known without loading it).
local GEAR_CLASSES = { [2] = true, [4] = true } -- Enum.ItemClass Weapon, Armor

function Game.IsGear(itemID)
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	return GEAR_CLASSES[classID] == true
end

-- Random suffixes ("of the Whale", "of Agility") make variants of a piece of
-- gear that share its item ID. A suffix's number is the same in every language
-- (SR.SuffixData): item links carry it as a bonus ID, while the auction
-- house's item keys only lead to the variant's name.
local suffixByBonus -- [bonus ID] = suffix number
local function SuffixByBonus()
	if not suffixByBonus then
		suffixByBonus = {}
		for _, bonusIDs in ipairs(SR.SuffixData) do
			for _, bonusID in ipairs(bonusIDs) do
				suffixByBonus[bonusID] = bonusIDs[1]
			end
		end
	end
	return suffixByBonus
end

-- "item:" and its ID, 11 fields, how many bonus IDs, the bonus IDs.
function Game.GetSuffixFromLink(link)
	local count, bonuses = link:match("item:%d+" .. (":[^:|]*"):rep(11) .. ":(%d+)([:%d]*)")
	local left = tonumber(count) or 0
	for bonusID in (bonuses or ""):gmatch(":(%d+)") do
		if left <= 0 then
			return nil
		end
		left = left - 1
		local suffix = SuffixByBonus()[tonumber(bonusID)]
		if suffix then
			return suffix
		end
	end
end

local NO_SUFFIX = {}
local suffixesByText = {} -- [a name without the item's, "\n of the Bear"] = { suffix numbers }, in the client's language

-- The numbers of the suffix in a variant's full name: usually one, but a
-- language can use one text for two suffixes (French "de défense"). Empty for
-- the plain item or an unknown suffix, nil until the client has the item.
-- The names come from the client: it's asked for the item with each suffix.
function Game.GetSuffixesByName(itemID, name)
	local base = C_Item.GetItemNameByID(itemID)
	if not base then
		C_Item.RequestLoadItemDataByID(itemID)
		return nil
	elseif name == base then
		return NO_SUFFIX
	end
	-- The suffix comes first in Korean and Chinese. "\n" stands for the item's name.
	local first, last = name:find(base, 1, true)
	local text = first and name:sub(1, first - 1) .. "\n" .. name:sub(last + 1)
	if text and suffixesByText[text] then
		return suffixesByText[text]
	end
	local found = {}
	for _, bonusIDs in ipairs(SR.SuffixData) do
		local link = "item:" .. itemID .. (":"):rep(12) .. "1:" .. bonusIDs[1]
		if C_Item.GetItemNameByID(link) == name then
			found[#found + 1] = bonusIDs[1]
		end
	end
	if text and #found > 0 then
		suffixesByText[text] = found
	end
	return found
end

-- Which variant a link is: { suffix = its number, link }, or nil for a plain
-- item. title: the name a tooltip shows, for tooltips whose link leaves the
-- suffix out (the variant then has no link). suffix is nil when the name shows
-- a variant that can't be identified.
function Game.GetVariant(itemID, link, title)
	if not Game.IsGear(itemID) then
		return nil
	end
	local suffix = link and Game.GetSuffixFromLink(link)
	if suffix then
		return { suffix = suffix, link = link }
	end
	local base = C_Item.GetItemNameByID(itemID)
	local name = title and title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	if base and name and name ~= base and name:find(base, 1, true) then
		return { suffix = Game.GetSuffixesByName(itemID, name)[1] }
	end
end

function Game.GetPlayerClass()
	return (select(2, UnitClass("player")))
end

function Game.GetPlayerLevel()
	return UnitLevel("player")
end

function Game.CanDualWield()
	return CanDualWield() and true or false
end

function Game.GetSlotName(inventoryType)
	return C_Item.GetItemInventorySlotInfo(inventoryType)
end

function Game.GetSubclassName(classID, subclassID)
	return (C_Item.GetItemSubClassInfo(classID, subclassID))
end

-- The auction house's names for its categories.
local GEAR_CATEGORIES = {
	weapons = AUCTION_CATEGORY_WEAPONS, armor = AUCTION_CATEGORY_ARMOR,
	oneHanded = AUCTION_SUBCATEGORY_ONE_HANDED, twoHanded = AUCTION_SUBCATEGORY_TWO_HANDED,
	ranged = AUCTION_SUBCATEGORY_RANGED, relic = AUCTION_SUBCATEGORY_RELIC, cloak = AUCTION_SUBCATEGORY_CLOAK,
	miscellaneous = AUCTION_SUBCATEGORY_MISCELLANEOUS,
}

function Game.GetGearCategoryName(key)
	return GEAR_CATEGORIES[key]
end

function Game.GetEquippedLink(slotID)
	return GetInventoryItemLink("player", slotID)
end

-- C_Item.GetItemStats keys (names of global strings) to SilkRoad's.
local STAT_KEYS = {
	ITEM_MOD_STRENGTH_SHORT = "strength", ITEM_MOD_AGILITY_SHORT = "agility", ITEM_MOD_STAMINA_SHORT = "stamina",
	ITEM_MOD_INTELLECT_SHORT = "intellect", ITEM_MOD_SPIRIT_SHORT = "spirit",
	ITEM_MOD_ATTACK_POWER_SHORT = "attackPower", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "attackPower",
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rangedAttackPower", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feralAttackPower",
	ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "crit",
	ITEM_MOD_CRIT_RANGED_RATING_SHORT = "rangedCrit", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "spellCrit",
	ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_HIT_MELEE_RATING_SHORT = "hit",
	ITEM_MOD_HIT_RANGED_RATING_SHORT = "rangedHit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "spellHit",
	ITEM_MOD_HASTE_RATING_SHORT = "haste",
	ITEM_MOD_SPELL_POWER_SHORT = "spellPower", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spellDamage",
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = "healing",
	ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "arcaneDamage", ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "fireDamage",
	ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "frostDamage", ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = "natureDamage",
	ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = "shadowDamage", ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = "holyDamage",
	ITEM_MOD_MANA_REGENERATION_SHORT = "manaRegen", ITEM_MOD_POWER_REGEN0_SHORT = "manaRegen",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense", ITEM_MOD_DODGE_RATING_SHORT = "dodge",
	ITEM_MOD_PARRY_RATING_SHORT = "parry", ITEM_MOD_BLOCK_RATING_SHORT = "block",
	ITEM_MOD_BLOCK_VALUE_SHORT = "blockValue", ITEM_MOD_EXTRA_ARMOR_SHORT = "bonusArmor",
	ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps", RESISTANCE0_NAME = "armor",
}

-- Stats with several keys: the one that names them.
local MAIN_STAT_KEYS = {
	crit = "ITEM_MOD_CRIT_RATING_SHORT", hit = "ITEM_MOD_HIT_RATING_SHORT",
	attackPower = "ITEM_MOD_ATTACK_POWER_SHORT", manaRegen = "ITEM_MOD_MANA_REGENERATION_SHORT",
}

-- A stat's name in the client's language ("Stamina").
local statLabels
local function StatLabels()
	if not statLabels then
		statLabels = {}
		for key, stat in pairs(STAT_KEYS) do
			statLabels[stat] = _G[MAIN_STAT_KEYS[stat] or key]
		end
	end
	return statLabels
end

function Game.GetStatName(stat)
	return StatLabels()[stat] or stat
end

local function ReadStats(link)
	local stats = {}
	for key, value in pairs(C_Item.GetItemStats(link) or {}) do
		local stat = STAT_KEYS[key]
		if stat and type(value) == "number" then
			stats[stat] = (stats[stat] or 0) + value
		end
	end
	return stats
end

-- Tooltip text without colours, and with plain spaces (French puts a
-- no-break space before a colon).
local function PlainText(text)
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
		:gsub("\194\160", " "):gsub("\226\128\175", " "))
end

-- One of the client's strings with a number in it ("%c%s Stamina",
-- "체력 %c%s", also "%2$s") as a pattern that captures the number.
local function NumberPattern(template)
	local pattern = SR.Util.Lower(PlainText(template)):gsub("%%%d%$", "%%"):gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
	pattern = pattern:gsub("%%c%%([sd])", "%%%1"):gsub("%%[sd]", "([+-]?%%d+)")
	return "^" .. pattern .. "$"
end

-- Commas of every language. Some take several bytes, so they can't go in a [set].
local LIST_SEPARATORS = { LIST_DELIMITER, PLAYER_LIST_DELIMITER, ",", "，", "、" }

local function SplitList(text)
	for _, separator in ipairs(LIST_SEPARATORS) do
		separator = PlainText(separator):match("^%s*(.-)%s*$")
		if separator ~= "" then
			text = text:gsub(separator:gsub("%p", "%%%0"), "\n")
		end
	end
	local list = {}
	for entry in text:gmatch("[^\n]+") do
		list[#list + 1] = entry:match("^%s*(.-)%s*$")
	end
	return list
end

-- The names of the character's class: many languages have one for men and
-- another for women, and a tooltip needn't use the character's.
local function ClassNames()
	local name, class = UnitClass("player")
	local names = { [name] = true }
	for _, isFemale in ipairs({ false, true }) do
		local localized = LocalizedClassList(isFemale)[class]
		if localized then
			names[localized] = true
		end
	end
	return names
end

-- "Classes: Mage, Warlock" in a tooltip: whether the character's is one.
local classesPattern
local function ClassAllowed(lines)
	classesPattern = classesPattern or "^" .. PlainText(ITEM_CLASSES_ALLOWED):gsub("%%s", "(.+)") .. "$"
	for _, line in ipairs(lines) do
		local names = line.leftText and PlainText(line.leftText):match(classesPattern)
		if names then
			local own = ClassNames()
			for _, name in ipairs(SplitList(names)) do
				if own[name] then
					return true
				end
			end
			return false
		end
	end
	return true
end

-- How the client writes each stat: { { stat, pattern }, ... } from its full
-- strings (ITEM_MOD_STAMINA), and the stats by name for "+7 Stamina" lines.
local statPatterns, statsByName
local function StatTexts()
	if not statPatterns then
		statPatterns, statsByName = {}, {}
		for key, stat in pairs(STAT_KEYS) do
			local template = rawget(_G, (key:gsub("_SHORT$", ""))) -- not every stat has one
			if key:find("_SHORT$") and template and (MAIN_STAT_KEYS[stat] or key) == key then
				statPatterns[#statPatterns + 1] = { stat = stat, pattern = NumberPattern(template) }
			end
		end
		for stat, name in pairs(StatLabels()) do
			statsByName[SR.Util.Lower(PlainText(name))] = stat
		end
		-- German has one name for both.
		statsByName[SR.Util.Lower(PlainText(StatLabels().block))] = "block"
	end
	return statPatterns, statsByName
end

-- The stat a tooltip line gives, and how much; nil for any other line.
local function ReadStatLine(text)
	local patterns, byName = StatTexts()
	text = SR.Util.Lower(PlainText(text))
	local equip = SR.Util.Lower(PlainText(ITEM_SPELL_TRIGGER_ONEQUIP))
	if text:sub(1, #equip) == equip then -- "Equip: Increases attack power by 20."
		text = text:sub(#equip + 1):match("^%s*(.*)$")
	end
	for _, entry in ipairs(patterns) do
		local value = text:match(entry.pattern)
		if value then
			return entry.stat, tonumber(value)
		end
	end
	local value, name = text:match("^%+(%d+)%s*(.+)$")
	if not value then
		name, value = text:match("^(.-)%s*%+(%d+)$")
	end
	if value and byName[name] then
		return byName[name], tonumber(value)
	end
end

-- What a random suffix ("of the Bear") adds isn't in the item's own stats,
-- only in the tooltip of the variant's link: "+7 Stamina" lines. A stat's first
-- line is the item's; enchantments and effects come after it.
local function ReadSuffixStats(stats, lines)
	local found = {}
	for _, line in ipairs(lines) do
		local stat, value = ReadStatLine(line.leftText or "")
		if stat and not found[stat] then
			found[stat] = true
			stats[stat] = value
		end
	end
end

local function TooltipLines(data)
	return data and data.lines or {}
end

local BIND_ON_PICKUP = { [1] = true, [4] = true } -- Enum.ItemBind OnAcquire, Quest

-- { itemID, name, link, quality, itemLevel, minLevel, classID, subclassID,
-- slot (inventory type), icon, suffix (its number, or nil), bound (on pickup), stats = { [stat] = value },
-- allowed (the character's class may wear it) }. nil until the client has the item.
local function BuildGear(item, itemID)
	local name, link, quality, itemLevel, minLevel, _, _, _, _, icon, _, classID, subclassID, bindType = C_Item.GetItemInfo(item)
	if not name then
		return nil
	end
	return {
		itemID = itemID, name = name, link = link, quality = quality, itemLevel = itemLevel or 0, minLevel = minLevel or 0,
		classID = classID, subclassID = subclassID, slot = C_Item.GetItemInventoryTypeByID(itemID), icon = icon,
		bound = BIND_ON_PICKUP[bindType] == true, stats = ReadStats(link),
	}
end

-- The link of a variant on sale, from one of its listings, or nil. Tooltips
-- made from the item key itself (SetItemKey) show the plain item, and only the
-- link has the variant's stats: a suffix's bonus IDs differ in how much they give.
local function GetItemKeyLink(itemKey)
	local link = C_AuctionHouse.GetItemKeySampleLink(itemKey)
	return link and Game.GetSuffixFromLink(link) and link or nil
end

-- itemKey: the auction house's, for one variant of the item. A variant's gear
-- has itemKey, suffix and, when the auction house gives it, its own link.
function Game.ReadGear(itemID, itemKey)
	local gear = BuildGear(itemID, itemID)
	if not gear then
		return nil
	end
	if itemKey then
		local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
		if not info then
			return nil -- asked for; the caller tries again
		end
		local link = GetItemKeyLink(itemKey)
		if link then
			gear = Game.ReadGearLink(link)
			if not gear then
				return nil
			end
		end
		if link or (info.itemName and info.itemName ~= gear.name) then
			gear.name, gear.itemKey = info.itemName or gear.name, itemKey
			gear.hasVariantLink = link ~= nil
			gear.suffix = gear.suffix or (Game.GetSuffixesByName(itemID, gear.name) or {})[1]
		end
	end
	gear.allowed = ClassAllowed(TooltipLines(C_TooltipInfo.GetItemByID(itemID)))
	return gear
end

function Game.ReadGearLink(link)
	local itemID = tonumber(link:match("item:(%d+)"))
	local gear = itemID and BuildGear(link, itemID)
	if gear then
		gear.link = link
		gear.suffix = Game.GetSuffixFromLink(link)
		if gear.suffix then
			ReadSuffixStats(gear.stats, TooltipLines(C_TooltipInfo.GetHyperlink(link)))
		end
	end
	return gear
end

-- Fills a tooltip with a piece of gear read by ReadGear, the exact variant.
function Game.SetGearTooltip(tooltip, gear)
	local key = gear.itemKey
	local link = key and (gear.hasVariantLink and gear.link or GetItemKeyLink(key))
	if link then
		tooltip:SetHyperlink(link)
	elseif key then
		tooltip:SetItemKey(key.itemID, key.itemLevel, key.itemSuffix)
	else
		tooltip:SetItemByID(gear.itemID)
	end
end

-- Opens Blizzard's professions window on a learned recipe, with the game's own
-- helper: it loads the window, opens the recipe's profession and selects it.
-- (C_TradeSkillUI.OpenRecipe alone opens nothing when the window is closed.)
-- Returns whether it did. From a click only.
function Game.OpenRecipe(recipeID)
	return ProfessionsUtil.OpenProfessionFrameToRecipe(recipeID) and true or false
end

-- Loads a load-on-demand addon if it's installed and enabled; harmless otherwise.
function Game.LoadOptionalAddOn(name)
	if C_AddOns.IsAddOnLoaded(name) then
		return true
	end
	local ok, loaded = pcall(C_AddOns.LoadAddOn, name)
	return ok and loaded and true or false
end

-- The art of a map's first layer: { width, height, tileWidth, tileHeight,
-- cols, rows, textures = { fileID, ... } } with textures row by row, as the
-- world map lays them out (MapCanvasDetailLayerMixin). nil when it has none.
function Game.GetMapArt(uiMapID)
	if not uiMapID then
		return nil
	end
	local layers = C_Map.GetMapArtLayers(uiMapID)
	local layer = layers and layers[1]
	if not layer or not layer.tileWidth or layer.tileWidth <= 0 or layer.tileHeight <= 0 then
		return nil
	end
	local textures = C_Map.GetMapArtLayerTextures(uiMapID, 1)
	if not textures or #textures == 0 then
		return nil
	end
	return {
		width = layer.layerWidth, height = layer.layerHeight,
		tileWidth = layer.tileWidth, tileHeight = layer.tileHeight,
		cols = math.ceil(layer.layerWidth / layer.tileWidth), rows = math.ceil(layer.layerHeight / layer.tileHeight),
		textures = textures,
	}
end

-- A zone map's painted areas, one per subzone, in the format of
function Game.HasAtlas(name)
	return C_Texture.GetAtlasInfo(name) ~= nil
end

-- Data/<Flavor>/MapOverlays.lua: { { areaID, width, height, offsetX, offsetY,
-- { hitLeft, hitTop, hitRight, hitBottom }, { fileID, ... } }, ... }. The
-- generated data has all of them; for maps it lacks, the ones the character
-- has explored (the game hands out no others), with no area ID.
function Game.GetMapOverlays(uiMapID)
	local data = uiMapID and SR.MapOverlays and SR.MapOverlays[uiMapID]
	if data then
		return data
	end
	local list = {}
	local explored = uiMapID and C_MapExplorationInfo.GetExploredMapTextures(uiMapID)
	for _, info in ipairs(explored or {}) do
		local hit = info.hitRect or {}
		list[#list + 1] = {
			0, info.textureWidth, info.textureHeight, info.offsetX, info.offsetY,
			{ hit.left or 0, hit.top or 0, hit.right or 0, hit.bottom or 0 }, info.fileDataIDs or {},
		}
	end
	return list
end

function Game.GetAreaName(areaID)
	local name = areaID and C_Map.GetAreaInfo(areaID)
	return name
end

-- Uses TomTom when it's installed, otherwise the game's own map pin.
function Game.SetWaypoint(uiMapID, x, y, title)
	if not uiMapID or not x or not y then
		return false
	end
	if TomTom and TomTom.AddWaypoint then
		local ok = pcall(TomTom.AddWaypoint, TomTom, uiMapID, x, y, { title = title, from = SR.title })
		if ok then
			return true
		end
	end
	if C_Map.CanSetUserWaypointOnMap(uiMapID) then
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMapID, x, y))
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Auction house: searching and buying one item (Buy Lists tab)
---------------------------------------------------------------------------

local PRICE_SORT = { { sortOrder = 0, reverseSort = false } } -- Enum.AuctionHouseSortOrder.Price

-- Events the buyer listens to, by purpose.
Game.auctionEvents = {
	opened = "AUCTION_HOUSE_SHOW",
	results = { "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" },
	price = "COMMODITY_PRICE_UPDATED",
	purchased = { "COMMODITY_PURCHASE_SUCCEEDED", "AUCTION_HOUSE_PURCHASE_COMPLETED" },
	failed = { "COMMODITY_PURCHASE_FAILED" },
	ready = "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
	closed = "AUCTION_HOUSE_CLOSED",
}

function Game.AuctionCanSearch()
	return C_AuctionHouse.IsThrottledMessageSystemReady()
end

-- itemKey (optional, here and below): which variant of the item, from a browse
-- result; gear is listed per item level and suffix.
function Game.AuctionSearch(itemID, itemKey)
	C_AuctionHouse.SendSearchQuery(itemKey or C_AuctionHouse.MakeItemKey(itemID), PRICE_SORT, false)
end

---------------------------------------------------------------------------
-- Auction house: summary scan (an empty browse search, read page by page)
---------------------------------------------------------------------------

-- Events the scanner listens to while the auction house is open.
Game.browseEvents = {
	results = { "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" },
	failed = "AUCTION_HOUSE_BROWSE_FAILURE",
}

-- Every item on the auction house: an empty search with no filters (what
-- Auctionator's default scan sends). Throttled: check AuctionCanSearch first.
function Game.AuctionBrowseAll()
	C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
end

-- A search for gear: query = { text, minLevel, maxLevel (required levels, nil
-- for no limit), kinds = { { classID, subclassID, slot (inventory type, optional) }, ... } }.
function Game.AuctionBrowseGear(query)
	local classFilters = {}
	for index, kind in ipairs(query.kinds) do
		classFilters[index] = { classID = kind.classID, subClassID = kind.subclassID, inventoryType = kind.slot }
	end
	C_AuctionHouse.SendBrowseQuery({
		searchString = query.text or "", sorts = {}, filters = {}, itemClassFilters = classFilters,
		minLevel = query.minLevel, maxLevel = query.maxLevel,
	})
end

function Game.AuctionBrowseMore()
	C_AuctionHouse.RequestMoreBrowseResults()
end

function Game.AuctionHasAllBrowseResults()
	return C_AuctionHouse.HasFullBrowseResults()
end

-- The browse results so far: { { itemID, price = lowest unit buyout, quantity, itemKey }, ... }.
-- An item can appear more than once (item levels, suffixes); battle pets are left out.
function Game.AuctionReadBrowseResults()
	local results = {}
	for _, result in ipairs(C_AuctionHouse.GetBrowseResults()) do
		local key = result.itemKey
		if key and key.itemID and (key.battlePetSpeciesID or 0) == 0 then
			results[#results + 1] = {
				itemID = key.itemID, price = tonumber(result.minPrice), quantity = result.totalQuantity, itemKey = key,
			}
		end
	end
	return results
end

-- The full name of a browse result's item, suffix included; nil while the
-- server hasn't sent it (asking requests it).
function Game.GetItemKeyName(itemKey)
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey)
	return info and info.itemName
end

-- onQuery() runs after every browse search sent by anyone (Blizzard's own
-- search box included), so the scanner knows when its results get replaced.
function Game.HookAuctionBrowse(onQuery)
	if C_AuctionHouse and type(C_AuctionHouse.SendBrowseQuery) == "function" then
		hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", onQuery)
	end
end

-- onUse() runs after anyone searches, buys or posts, SilkRoad included. The
-- browse searches of SilkRoad's own scan don't count.
function Game.HookAuctionUse(onUse)
	for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery", "StartCommoditiesPurchase",
		"ConfirmCommoditiesPurchase", "PlaceBid", "PostItem", "PostCommodity" }) do
		if C_AuctionHouse and type(C_AuctionHouse[name]) == "function" then
			hooksecurefunc(C_AuctionHouse, name, onUse)
		end
	end
	Game.HookAuctionBrowse(function()
		if not (SR.Scanner.kind == "summary" and SR.Scanner.state ~= "idle") then
			onUse()
		end
	end)
end

-- Whether Blizzard's window is showing one item, to buy or to sell: its offers
-- come from the last search, so another search could replace them.
function Game.IsAuctionItemShown()
	for _, key in ipairs({ "CommoditiesBuyFrame", "ItemBuyFrame", "CommoditiesSellFrame", "ItemSellFrame" }) do
		local frame = AuctionHouseFrame and AuctionHouseFrame[key]
		if frame and frame:IsVisible() then
			return true
		end
	end
	return false
end

-- Whether stacks of the item are sold by quantity (commodities) rather than
-- as separate auctions. nil while the game doesn't know yet.
function Game.AuctionIsCommodity(itemID, itemKey)
	local info = C_AuctionHouse.GetItemKeyInfo(itemKey or C_AuctionHouse.MakeItemKey(itemID))
	if info then
		return info.isCommodity
	end
end

-- How many sellers a listing stands for, the player aside.
local function CountOffers(result, isMine)
	return math.max(1, (result.totalNumberOfOwners or 1) - (isMine and 1 or 0))
end

-- Listings of the last search, cheapest first:
-- { { auctionID, quantity, unitPrice, buyout (whole auction, items only), offers }, ... }
-- offers: the game can show several sellers with the same price as one listing.
-- The character's own auctions are left out: they can't be bought.
function Game.AuctionReadResults(itemID, itemKey)
	local listings = {}
	if Game.AuctionIsCommodity(itemID, itemKey) then
		for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
			local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
			local buyable = result and result.quantity - (result.numOwnerItems or 0) or 0
			if buyable > 0 then
				listings[#listings + 1] = { auctionID = result.auctionID, quantity = buyable, unitPrice = result.unitPrice,
					offers = CountOffers(result, (result.numOwnerItems or 0) > 0) }
			end
		end
	else
		itemKey = itemKey or C_AuctionHouse.MakeItemKey(itemID)
		for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
			local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
			if result and result.buyoutAmount and not result.containsOwnerItem then
				listings[#listings + 1] = {
					auctionID = result.auctionID, quantity = result.quantity, buyout = result.buyoutAmount,
					unitPrice = math.floor(result.buyoutAmount / math.max(1, result.quantity)),
					offers = CountOffers(result),
				}
			end
		end
		table.sort(listings, function(a, b) return a.unitPrice < b.unitPrice end)
	end
	return listings
end

-- Commodities: the game quotes the final price (COMMODITY_PRICE_UPDATED),
-- then the purchase is confirmed. Both need a click by the player.
function Game.AuctionStartCommodityPurchase(itemID, quantity)
	C_AuctionHouse.StartCommoditiesPurchase(itemID, quantity)
end

function Game.AuctionConfirmCommodityPurchase(itemID, quantity)
	C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, quantity)
end

function Game.AuctionCancelCommodityPurchase()
	C_AuctionHouse.CancelCommoditiesPurchase()
end

-- Other items: buys one whole auction at its buyout price (needs a click).
function Game.AuctionBuyout(auctionID, buyout)
	C_AuctionHouse.PlaceBid(auctionID, buyout)
end
