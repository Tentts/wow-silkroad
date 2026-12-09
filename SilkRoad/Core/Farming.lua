--[[ SilkRoad - Core/Farming.lua
	Where to farm an item: every way to get it, gathering first.

	  Ore, stone, gems, herbs  the nodes that give it (Data/<Flavor>/Gathering.lua
	                           yields), in their best zones: GatherMate2's node
	                           counts when installed (with a spot for a waypoint),
	                           else SilkRoad's own zone list
	  Leather and hides        beasts of the levels that give it, in zones of
	                           those levels (leather), and the skill to skin them
	  Cloth                    humanoids of the levels that drop it (cloth)
	  Anything else            QuestieDB's creatures, containers, quests and
	                           vendors (SR.Sources:GetItemSources), creatures
	                           grouped by zone, the zone with most of them first
	  Crafted                  the recipes that make it

	Farming:GetSources(itemID) returns sources in SR.Sources' format, plus:
	  kind       also "node" | "skinning" | "humanoids" | "craft"
	  label      the kind's text when it's a profession (Mining, Skinning...)
	  mapID      zone map ID (gathering), for Farming:ShowOnMap
	  skillLine, skill  the profession and skill needed
	  secondary  true when only some nodes give the item
	  nodes      how many nodes GatherMate2 has in the zone
	  note, noteColor   a line for the tooltip (the skill needed against the character's)
	  location   text for the location column, when it isn't a zone (crafts)
	  recipe     for crafts
	Farming:Describe(itemID) returns a line or two on buying it instead.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local Farming = SR:NewComponent("Farming")

local MAX_ZONES = 4
local GATHER_SKILL_LINES = { mining = 186, herbalism = 182 }
local SKINNING = 393
local NODE_KINDS = { "mining", "herbalism" } -- in order, so the list doesn't depend on table order
local COLORS = { ok = { 0.4, 1, 0.4 }, missing = { 1, 0.35, 0.35 } }

local function Data()
	return SR.GatheringData
end

local function Profession(skillLine)
	for _, profession in ipairs(SR.Recipes:GetProfessions()) do
		if profession.id == skillLine then
			return profession
		end
	end
	return { name = "?" }
end

-- The skill needed, against the character's own.
local function SkillNote(source)
	local profession = Profession(source.skillLine)
	if not profession.learned then
		source.note = L["Needs %s %d (you don't have it)."]:format(profession.name, source.skill)
		source.noteColor = COLORS.missing
	elseif (profession.rank or 0) < source.skill then
		source.note = L["Needs %s %d (you have %d)."]:format(profession.name, source.skill, profession.rank or 0)
		source.noteColor = COLORS.missing
	else
		source.note = L["Needs %s %d."]:format(profession.name, source.skill)
		source.noteColor = COLORS.ok
	end
end

---------------------------------------------------------------------------
-- Gathering
---------------------------------------------------------------------------

-- Nodes that give the item: primary ones (every node gives it) and
-- secondary ones (only some do), each in its best zones.
local function AddNodeSources(itemID, primary, secondary)
	local Gathering = SR.Gathering
	for _, kind in ipairs(NODE_KINDS) do
		for _, node in ipairs(Data().nodes[kind] or {}) do
			local yields = Data().yields and Data().yields[node[1]] or {}
			local index
			for i, yieldID in ipairs(yields) do
				if yieldID == itemID then
					index = i
				end
			end
			if index then
				local list = index == 1 and primary or secondary
				local _, zoneIDs, counts = Gathering:TopZones(kind, node[1])
				for i, mapID in ipairs(zoneIDs) do
					local x, y = Gathering:NodeSpot(kind, node[1], mapID)
					local source = {
						kind = "node", label = Profession(GATHER_SKILL_LINES[kind]).name,
						name = Gathering:NodeName(kind, node), skillLine = GATHER_SKILL_LINES[kind], skill = node[3],
						secondary = index > 1, mapID = mapID, zone = Gathering:ZoneName(mapID),
						x = x and x * 100, y = y and y * 100, nodes = counts and counts[i],
					}
					SkillNote(source)
					list[#list + 1] = source
				end
			end
		end
	end
end

-- Zones of this character's faction (or contested) whose creatures overlap
-- the levels, the closest match first: the share of the zone's own levels
-- that fall in the range, so a zone for every level (Moonglade) comes last.
function Farming:ZonesForLevels(low, high)
	local list = {}
	for mapID, zone in pairs(Data().zones) do
		local overlap = math.min(high, zone[2]) - math.max(low, zone[1])
		if overlap > 0 and SR.Gathering:ZoneAllowed(mapID) then
			list[#list + 1] = { mapID = mapID, overlap = overlap, share = overlap / math.max(1, zone[2] - zone[1]) }
		end
	end
	table.sort(list, function(a, b)
		if a.share ~= b.share then
			return a.share > b.share
		elseif a.overlap ~= b.overlap then
			return a.overlap > b.overlap
		end
		return a.mapID < b.mapID
	end)
	local mapIDs = {}
	for i = 1, math.min(MAX_ZONES, #list) do
		mapIDs[i] = list[i].mapID
	end
	return mapIDs
end

-- Skinning skill needed for a creature level (the inverse of
-- Gathering.MaxSkinnableLevel).
function Farming.SkinningSkillFor(level)
	if level <= 20 then
		return math.max(1, (level - 10) * 10)
	end
	return level * 5
end

local function AddCreatureSources(list, levels, build)
	for _, mapID in ipairs(Farming:ZonesForLevels(levels[1], levels[2])) do
		local source = build()
		source.mapID, source.zone = mapID, SR.Gathering:ZoneName(mapID)
		list[#list + 1] = source
	end
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------

-- Creatures grouped by zone, the zone with most of them first.
local function SortDrops(drops)
	local perZone = {}
	for _, source in ipairs(drops) do
		local zone = source.zone or ""
		perZone[zone] = (perZone[zone] or 0) + 1
		if source.minLevel and not source.detail then
			local levels = source.maxLevel and source.maxLevel ~= source.minLevel
				and ("%d-%d"):format(source.minLevel, source.maxLevel) or tostring(source.minLevel)
			source.detail = L["level %s"]:format(levels)
		end
	end
	table.sort(drops, function(a, b)
		local zoneA, zoneB = a.zone or "", b.zone or ""
		if perZone[zoneA] ~= perZone[zoneB] then
			return perZone[zoneA] > perZone[zoneB]
		elseif zoneA ~= zoneB then
			return zoneA < zoneB
		end
		return (a.name or "") < (b.name or "")
	end)
end

function Farming:IsGathered(itemID)
	local data = Data()
	if data.leather and data.leather[itemID] or data.cloth and data.cloth[itemID] then
		return true
	end
	for _, yields in pairs(data.yields or {}) do
		for _, yieldID in ipairs(yields) do
			if yieldID == itemID then
				return true
			end
		end
	end
	return false
end

function Farming:GetSources(itemID)
	local data = Data()
	if not data or not itemID then
		return {}
	end
	local primary, secondary = {}, {}
	AddNodeSources(itemID, primary, secondary)

	local leather = data.leather and data.leather[itemID]
	if leather then
		AddCreatureSources(primary, leather, function()
			local source = {
				kind = "skinning", label = Profession(SKINNING).name, skillLine = SKINNING,
				skill = self.SkinningSkillFor(leather[1]),
				name = L["Beasts level %d-%d"]:format(leather[1], leather[2]),
			}
			SkillNote(source)
			return source
		end)
	end
	local cloth = data.cloth and data.cloth[itemID]
	if cloth then
		AddCreatureSources(primary, cloth, function()
			return { kind = "humanoids", name = L["Humanoids level %d-%d"]:format(cloth[1], cloth[2]) }
		end)
	end

	-- QuestieDB: creatures and containers only for items not gathered (it
	-- lists herb and ore nodes as containers, and cloth drops from hundreds
	-- of humanoids).
	local drops, quests, vendors = {}, {}, {}
	for _, source in ipairs(SR.Sources:GetItemSources(itemID, self:IsGathered(itemID))) do
		if source.kind == "vendor" then
			vendors[#vendors + 1] = source
		elseif source.kind == "quest" then
			quests[#quests + 1] = source
		else
			drops[#drops + 1] = source
		end
	end
	SortDrops(drops)

	local crafts = {}
	for _, recipe in ipairs(SR.Recipes:GetProducers(itemID)) do
		local profession = Profession(recipe.skillLine)
		crafts[#crafts + 1] = {
			kind = "craft", name = recipe.name, recipe = recipe,
			location = recipe.learn and ("%s %d"):format(profession.name, recipe.learn) or profession.name,
		}
	end
	table.sort(crafts, function(a, b)
		return (a.recipe.learn or 0) < (b.recipe.learn or 0)
			or ((a.recipe.learn or 0) == (b.recipe.learn or 0) and a.name < b.name)
	end)

	local list = {}
	for _, group in ipairs({ primary, secondary, drops, quests, vendors, crafts }) do
		for _, source in ipairs(group) do
			list[#list + 1] = source
		end
	end
	return list
end

-- A line or two on buying the item instead: auction price and how many
-- were on sale, a vendor that always sells it, or that it can't be bought.
function Farming:Describe(itemID)
	local prices = SR.Prices
	local lines = {}
	if prices:IsBound(itemID) then
		lines[#lines + 1] = L["Soulbound: it can't be bought, you have to get it yourself."]
	else
		local price = prices:GetAuctionPrice(itemID)
		local onSale = prices:GetAuctionQuantity(itemID)
		if price and onSale and onSale > 0 then
			lines[#lines + 1] = L["Auction house: %s each, %s on sale."]:format(Util.FormatMoney(price), Util.FormatNumber(onSale))
		elseif price then
			lines[#lines + 1] = L["Auction house: %s each."]:format(Util.FormatMoney(price))
		else
			lines[#lines + 1] = L["No auction price yet."]
		end
		local vendorPrice = prices:GetStandingVendorPrice(itemID)
		if vendorPrice then
			lines[#lines + 1] = L["Vendors always sell it, for %s."]:format(Util.FormatMoney(vendorPrice))
		end
	end
	return table.concat(lines, "\n")
end

-- Opens the world map on a source's zone, with a waypoint at its spot when
-- there is one (the densest place of a node).
function Farming:ShowOnMap(source)
	SR.Game.OpenMap(source.mapID)
	if source.x and SR.Game.SetWaypoint(source.mapID, source.x / 100, source.y / 100, source.name) then
		SR:Print(L["%s in %s: waypoint set (%.1f, %.1f)."]:format(source.name, source.zone, source.x, source.y))
		return
	end
	SR:Print(L["Showing %s on the map."]:format(source.zone))
end

-- /silkroad farm <item name, link or ID>
SR:RegisterSlashCommand("farm", L["where to farm an item: /silkroad farm <item>"], function(text)
	local itemID = Util.ParseItemID(text) or SR.ItemSearch:FindByName(text ~= "" and text or nil)
	if itemID then
		SR.SourcePopup:ShowItem(itemID)
	elseif text == "" then
		SR:Print(L["Name the item: /silkroad farm <item>"])
	else
		SR:Print(L["No item called %s."]:format(text))
	end
end)
