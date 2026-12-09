--[[ SilkRoad - Core/Farming.lua
	Where to farm an item: every way to get it, gathering first.

	  Ore, stone, gems, herbs  the nodes that give it (Data/<Flavor>/Gathering.lua
	                           yields), in their best zones: GatherMate2's node
	                           counts when installed (with a spot for a waypoint),
	                           else SilkRoad's own zone list
	  Leather and hides        beasts of the levels that give it (leather), and
	                           the skill to skin them: first the zones of the
	                           beasts known to be worth skinning (skinnable),
	                           with their spawns from QuestieDB, then other zones
	                           of those levels
	  Cloth                    humanoids of the levels that drop it (cloth)
	  Anything else            QuestieDB's creatures, containers, quests and
	                           vendors (SR.Sources:GetItemSources): a row per
	                           creature and zone it spawns in, and before them,
	                           where several drop it in one zone, a row for all
	                           of them together; the zone with most spawns first
	  Crafted                  the recipes that make it

	Farming:GetSources(itemID) returns sources in SR.Sources' format, plus:
	  kind       also "node" | "skinning" | "humanoids" | "dropzone" | "craft"
	  label      the kind's text when it's a profession (Mining, Skinning...)
	  mapID      zone map ID (gathering)
	  skillLine, skill  the profession and skill needed
	  secondary  true when only some nodes give the item
	  nodes      how many nodes GatherMate2 has in the zone
	  points     those nodes, { { x, y }, ... } in percent, for a map
	  camps      where the points are together (SR.Places:Camps), the biggest
	             first, each with place (its subzone, or a direction); the
	             source's x, y is the biggest camp's spot, for the waypoint
	  place      where that is (the biggest camp's place)
	  creatures  for "dropzone" and "skinning": the names of the creatures in it
	  note, noteColor   a line for the tooltip (the skill needed against the character's)
	  location   text for the location column, when it isn't a zone (crafts)
	  recipe     for crafts
	Farming:Describe(itemID) returns a line or two on buying it instead.
	The sources window (UI/SourcePopup.lua) shows each one on a small map.
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local Farming = SR:NewComponent("Farming")

local MAX_ZONES = 4
local MAX_ZONE_POINTS = 300 -- a zone row's spawns, all its creatures together
local NAMED_CAMPS = 3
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
					local points = {}
					for _, point in ipairs(Gathering:NodePoints(kind, node[1], mapID)) do
						points[#points + 1] = { point[1] * 100, point[2] * 100 }
					end
					local source = {
						kind = "node", label = Profession(GATHER_SKILL_LINES[kind]).name,
						name = Gathering:NodeName(kind, node), skillLine = GATHER_SKILL_LINES[kind], skill = node[3],
						secondary = index > 1, mapID = mapID, zone = Gathering:ZoneName(mapID),
						nodes = counts and counts[i], points = points,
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

-- The skinnable beasts of those levels, by zone (this faction's or
-- contested): { mapID, points, creatures }, the zone with most spawns first.
function Farming:BeastZones(low, high)
	local npcIDs = {}
	for npcID, levels in pairs(Data().skinnable or {}) do
		if levels[1] <= high and levels[2] >= low then
			npcIDs[#npcIDs + 1] = npcID
		end
	end
	table.sort(npcIDs) -- so the result doesn't depend on table order
	local zones, byMap = {}, {}
	for _, npcID in ipairs(npcIDs) do
		for _, spawns in ipairs(SR.Sources:GetNpcZones(npcID)) do
			local mapID = SR.Sources:GetMapID(spawns)
			if mapID and SR.Gathering:ZoneAllowed(mapID) then
				local zone = byMap[mapID]
				if not zone then
					zone = { mapID = mapID, points = {}, creatures = {} }
					byMap[mapID] = zone
					zones[#zones + 1] = zone
				end
				zone.creatures[#zone.creatures + 1] = spawns.name
				for _, point in ipairs(spawns.points) do
					if #zone.points < MAX_ZONE_POINTS then
						zone.points[#zone.points + 1] = point
					end
				end
			end
		end
	end
	table.sort(zones, function(a, b)
		if #a.points ~= #b.points then
			return #a.points > #b.points
		end
		return a.mapID < b.mapID
	end)
	return zones
end

-- A row per zone: first those with beasts known to be worth skinning
-- (skinning only), with their spawns, then other zones of those levels.
local function AddCreatureSources(list, levels, build, beasts)
	local seen = {}
	for _, zone in ipairs(beasts and Farming:BeastZones(levels[1], levels[2]) or {}) do
		local source = build()
		source.mapID, source.zone = zone.mapID, SR.Gathering:ZoneName(zone.mapID)
		source.points, source.creatures = zone.points, zone.creatures
		seen[zone.mapID] = true
		list[#list + 1] = source
	end
	for _, mapID in ipairs(Farming:ZonesForLevels(levels[1], levels[2])) do
		if not seen[mapID] then
			local source = build()
			source.mapID, source.zone = mapID, SR.Gathering:ZoneName(mapID)
			list[#list + 1] = source
		end
	end
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------

-- Where a source's points are together, named, and its waypoint at the
-- biggest camp (a real spawn or node there).
local function AddCamps(source)
	local points = source.points
	if not points or #points == 0 then
		return
	end
	local mapID = SR.Sources:GetMapID(source)
	source.camps = SR.Places:Camps(points)
	for i, camp in ipairs(source.camps) do
		if i > NAMED_CAMPS then
			break
		end
		camp.place = SR.Places:Describe(mapID, camp.x, camp.y)
	end
	local best = source.camps[1]
	source.x, source.y, source.place = best.x, best.y, best.place
end

local function LevelText(minLevel, maxLevel)
	if maxLevel and maxLevel ~= minLevel then
		return ("%d-%d"):format(minLevel, maxLevel)
	end
	return tostring(minLevel)
end

-- Creatures and containers by zone: the zone with most spawns first, a row
-- for every creature there together when there are several, then each one,
-- the one with most spawns first.
local function ArrangeDrops(drops)
	local zones, byKey = {}, {}
	for _, source in ipairs(drops) do
		if source.minLevel and not source.detail then
			source.detail = L["level %s"]:format(LevelText(source.minLevel, source.maxLevel))
		end
		local key = source.areaID or source.zone or ""
		local zone = byKey[key]
		if not zone then
			zone = { key = key, name = source.zone or "", sources = {}, spawns = 0 }
			byKey[key] = zone
			zones[#zones + 1] = zone
		end
		zone.sources[#zone.sources + 1] = source
		zone.spawns = zone.spawns + #(source.points or {})
	end
	table.sort(zones, function(a, b)
		if a.spawns ~= b.spawns then
			return a.spawns > b.spawns
		end
		return a.name < b.name
	end)

	local list = {}
	for _, zone in ipairs(zones) do
		table.sort(zone.sources, function(a, b)
			local countA, countB = #(a.points or {}), #(b.points or {})
			if countA ~= countB then
				return countA > countB
			end
			return (a.name or "") < (b.name or "")
		end)
		local creatures = {}
		for _, source in ipairs(zone.sources) do
			if source.kind == "drop" and #(source.points or {}) > 0 then
				creatures[#creatures + 1] = source
			end
		end
		if #creatures >= 2 then
			local all = {
				kind = "dropzone", name = L["%d creatures that drop it"]:format(#creatures),
				areaID = creatures[1].areaID, zone = zone.name, points = {}, creatures = {},
			}
			for _, source in ipairs(creatures) do
				all.creatures[#all.creatures + 1] = source.name
				if source.minLevel then
					all.minLevel = math.min(all.minLevel or source.minLevel, source.minLevel)
					all.maxLevel = math.max(all.maxLevel or 0, source.maxLevel or source.minLevel)
				end
				for _, point in ipairs(source.points) do
					if #all.points < MAX_ZONE_POINTS then
						all.points[#all.points + 1] = point
					end
				end
			end
			if all.minLevel then
				all.detail = L["level %s"]:format(LevelText(all.minLevel, all.maxLevel))
			end
			list[#list + 1] = all
		end
		for _, source in ipairs(zone.sources) do
			list[#list + 1] = source
		end
	end
	for _, source in ipairs(list) do
		AddCamps(source)
		if source.place and source.zone then
			source.location = ("%s (%s)"):format(source.zone, source.place)
		end
	end
	return list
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
		end, true)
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
	for _, source in ipairs(SR.Sources:GetItemSources(itemID, { noDrops = self:IsGathered(itemID), perZone = true })) do
		if source.kind == "vendor" then
			vendors[#vendors + 1] = source
		elseif source.kind == "quest" then
			quests[#quests + 1] = source
		else
			drops[#drops + 1] = source
		end
	end
	drops = ArrangeDrops(drops)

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

	for _, group in ipairs({ primary, secondary }) do
		for _, source in ipairs(group) do
			AddCamps(source)
			if source.place then
				source.location = ("%s (%s)"):format(source.zone, source.place)
			end
		end
	end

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
