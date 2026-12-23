--[[ SilkRoad - Core/Sources.lua
	Where things come from: how a recipe is learned (trainer, recipe item
	sold by a vendor, dropped by creatures, rewarded by a quest...), who
	sells, drops or rewards any item (GetItemSources, for where to farm it:
	Core/Farming.lua) and whether a reagent is sold by vendors.

	The client's data only says whether a recipe is taught by a recipe item.
	Who sells or drops that item is server-side knowledge, read at runtime
	from QuestieDB (the database addon behind Questie, its Forever build) when
	it's installed. Without it, SilkRoad still names the recipe item.

	Trainer recipes list every trainer of the profession: which trainer
	teaches what is server-side too, but in Forever (as in Classic) every
	trainer of a profession teaches its recipes, up to the rank it trains.
	The trainers per profession are Questie's own list (its Townsfolk
	module, internal to Questie, read with care); QuestieDB places them.

	QuestieDB's Forever data is Classic Era data with Forever corrections, so
	two things are adjusted here: creatures and objects found only in
	instances Forever doesn't have (SR.ContentData.missingAreas: Zul'Gurub,
	Ahn'Qiraj...) are left out, and coordinates go through QuestieDB's own
	EraToForever, for the zones Forever redrew.

	Bosses of Forever's new dungeons aren't in QuestieDB yet: with the Dungeon
	Journal addon installed, its loot tables fill the gap (its data table isn't a
	public API either, so it's read with the same care).

	A source is a table:
	  kind     "trainer" | "auto" | "vendor" | "drop" | "container" | "quest" | "item"
	  name     NPC, object, quest or item name (nil for auto, and for
	           trainer when the profession's trainers aren't known)
	  detail   NPC title, e.g. "Tailoring Supplies"
	  areaID   zone or dungeon; zone = its name
	  x, y     coordinates in percent, when known
	  points   every known spot in that zone, { { x, y }, ... } in percent
	           (a creature's spawns, a gathering node's nodes), for a map
	  mapID    map ID, when the source gives one directly (gathering)
	  hostile  true for NPCs of the other faction
	  minLevel, maxLevel  creature levels, for NPCs
]]
local _, SR = ...
local L = SR.L

local Sources = SR:NewComponent("Sources")

local QUESTIE_CONTRACT = 4  -- QuestieDB API version SilkRoad is written against
local MAX_DROP_SOURCES = 40  -- world drops can list hundreds of creatures
local WORLD_DROP_THRESHOLD = 8

local recipeSources = {} -- [recipeID] = { sources }
local vendorCount = {}   -- [itemID] = regular vendors QuestieDB lists
local itemKinds = {}     -- [itemID] = see Sources:GetKinds
local journal            -- [itemID] = see JournalEntries, nil until read

---------------------------------------------------------------------------
-- QuestieDB access (optional; every call is protected)
---------------------------------------------------------------------------

local questie -- LibQuestieDB, false when unavailable, nil until checked

local function Questie()
	if questie == nil then
		local lib = LibQuestieDB
		local ok = type(lib) == "table" and type(lib.RequireContract) == "function"
			and lib.RequireContract(QUESTIE_CONTRACT) and lib.Item and lib.Npc
		questie = ok and lib or false
	end
	return questie or nil
end

function Sources:HasQuestie()
	return Questie() ~= nil
end

-- Forget cached lookups (e.g. after QuestieDB loads or changes).
function Sources:ResetCache()
	questie = nil
	recipeSources = {}
	vendorCount = {}
	itemKinds = {}
	journal = nil
end

-- NPC IDs of the profession's trainers in Forever, from Questie's Townsfolk
-- module (filled on login). nil when Questie isn't loaded or has no list yet.
local function ProfessionTrainers(skillLine)
	local loader = QuestieLoader
	if not skillLine or not Questie() or type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
		return nil
	end
	local ok, ids = pcall(function()
		return loader:ImportModule("Townsfolk").professionTrainers[skillLine]
	end)
	if ok and type(ids) == "table" and #ids > 0 then
		return ids
	end
end

local function Get(entityName, id, key)
	local lib = Questie()
	local entity = lib and lib[entityName]
	if not entity or not id then
		return nil
	end
	local ok, value = pcall(entity.Get, id, key)
	if ok then
		return value
	end
end

-- What the Dungeon Journal addon knows about an item:
-- { bosses = { { boss, dungeon }, ... }, quests = { name, ... } }, or nil.
local function ReadJournal()
	local entries = {}
	local addon = ForeverDungeonJournal_NS
	if type(addon) ~= "table" or type(addon.DB) ~= "table" then
		return entries
	end
	local function Entry(item)
		local itemID = type(item) == "table" and item[1]
		if type(itemID) ~= "number" then
			return nil
		end
		entries[itemID] = entries[itemID] or { bosses = {}, quests = {} }
		return entries[itemID]
	end
	local function AddLoot(loot, bossName, dungeonName)
		for _, item in ipairs(loot or {}) do
			local entry = Entry(item)
			if entry then
				table.insert(entry.bosses, { boss = bossName, dungeon = dungeonName })
			end
		end
	end
	pcall(function()
		for dungeonName, dungeon in pairs(addon.DB) do
			for _, boss in ipairs(dungeon.bosses or {}) do
				AddLoot(boss.loot, boss.name, dungeonName)
			end
			for _, quest in ipairs(dungeon.quests or {}) do
				for _, item in ipairs(quest.rewardItems or {}) do
					local entry = Entry(item)
					if entry then
						table.insert(entry.quests, quest.name)
					end
				end
			end
		end
		for dungeonName, bosses in pairs(addon.SHARED_BY_BOSS or {}) do
			for bossName, loot in pairs(bosses) do
				AddLoot(loot, bossName, dungeonName)
			end
		end
	end)
	for _, entry in pairs(entries) do -- pairs() order changes; the lists shouldn't
		table.sort(entry.bosses, function(a, b)
			if a.dungeon ~= b.dungeon then
				return tostring(a.dungeon) < tostring(b.dungeon)
			end
			return tostring(a.boss) < tostring(b.boss)
		end)
	end
	return entries
end

local function JournalEntry(itemID)
	journal = journal or ReadJournal()
	return journal[itemID]
end

function Sources:HasJournal()
	return next(journal or ReadJournal()) ~= nil
end

local PLAYER_FACTION_KEYS = { Alliance = "A", Horde = "H" }

local function IsHostile(npcID)
	local friendly = Get("Npc", npcID, "friendlyToFaction")
	local mine = PLAYER_FACTION_KEYS[UnitFactionGroup("player")]
	return type(friendly) == "string" and mine ~= nil and not friendly:find(mine, 1, true)
end

local function InForever(areaID)
	local data = SR.ContentData
	return not (areaID and data and data.missingAreas[areaID])
end

-- Era coordinates (percent) to Forever's, for the zones Forever redrew.
local function ToForever(areaID, x, y)
	local lib = Questie()
	if x and y and lib and type(lib.EraToForever) == "function" then
		local ok, fx, fy = pcall(lib.EraToForever, areaID, x, y)
		if ok and type(fx) == "number" and type(fy) == "number" then
			return fx, fy
		end
	end
	return x, y
end

-- First spawn point in Forever: areaID, x, y. Questie stores spawns as
-- { [areaID] = { { x, y }, ... } } with coordinates in percent. Returns
-- nothing when every spawn is in an instance Forever doesn't have.
local function FirstSpawn(spawns, fallbackArea)
	if type(spawns) == "table" and next(spawns) ~= nil then
		local best
		for areaID in pairs(spawns) do
			if InForever(areaID) and (not best or areaID < best) then
				best = areaID -- lowest ID, so the pick doesn't depend on table order
			end
		end
		if not best then
			return nil
		end
		local point = type(spawns[best]) == "table" and spawns[best][1]
		if type(point) == "table" and point[1] and point[1] >= 0 then
			return best, ToForever(best, point[1], point[2])
		end
		return best
	end
	if InForever(fallbackArea) then
		return fallbackArea or false
	end
end

-- Every spawn point in that area, in Forever's coordinates (percent).
local MAX_POINTS = 100
local function SpawnPoints(spawns, areaID)
	local points = {}
	local list = areaID and type(spawns) == "table" and spawns[areaID]
	if type(list) == "table" then
		for _, point in ipairs(list) do
			if type(point) == "table" and point[1] and point[1] >= 0 then
				points[#points + 1] = { ToForever(areaID, point[1], point[2]) }
				if #points >= MAX_POINTS then
					break
				end
			end
		end
	end
	return points
end

local function NpcSource(kind, npcID)
	local name = Get("Npc", npcID, "name")
	if not name then
		return nil
	end
	local areaID, x, y = FirstSpawn(Get("Npc", npcID, "spawns"), Get("Npc", npcID, "zoneID"))
	if areaID == nil then
		return nil -- only in instances Forever doesn't have
	end
	areaID = areaID or nil
	return {
		kind = kind, npcID = npcID, name = name, detail = Get("Npc", npcID, "subName"),
		areaID = areaID, zone = SR.Game.GetAreaName(areaID), x = x, y = y,
		points = SpawnPoints(Get("Npc", npcID, "spawns"), areaID),
		hostile = IsHostile(npcID),
		minLevel = Get("Npc", npcID, "minLevel"), maxLevel = Get("Npc", npcID, "maxLevel"),
	}
end

-- One source per area the creature spawns in (Forever's areas only), each
-- with all its spawn points there: for farming, everywhere it lives matters,
-- not only its first spawn.
local function NpcZoneSources(kind, npcID)
	local list = {}
	local name = Get("Npc", npcID, "name")
	local spawns = Get("Npc", npcID, "spawns")
	if name and type(spawns) == "table" then
		local areas = {}
		for areaID in pairs(spawns) do
			if InForever(areaID) then
				areas[#areas + 1] = areaID
			end
		end
		table.sort(areas)
		for _, areaID in ipairs(areas) do
			local points = SpawnPoints(spawns, areaID)
			list[#list + 1] = {
				kind = kind, npcID = npcID, name = name, detail = Get("Npc", npcID, "subName"),
				areaID = areaID, zone = SR.Game.GetAreaName(areaID),
				x = points[1] and points[1][1], y = points[1] and points[1][2], points = points,
				hostile = IsHostile(npcID),
				minLevel = Get("Npc", npcID, "minLevel"), maxLevel = Get("Npc", npcID, "maxLevel"),
			}
		end
	end
	if #list == 0 then
		list[1] = NpcSource(kind, npcID) -- no spawns: its zone, if Questie knows it
	end
	return list
end

local function ObjectSource(objectID)
	local name = Get("Object", objectID, "name")
	if not name then
		return nil
	end
	local areaID, x, y = FirstSpawn(Get("Object", objectID, "spawns"), Get("Object", objectID, "zoneID"))
	if areaID == nil then
		return nil
	end
	areaID = areaID or nil
	return {
		kind = "container", name = name, areaID = areaID, zone = SR.Game.GetAreaName(areaID), x = x, y = y,
		points = SpawnPoints(Get("Object", objectID, "spawns"), areaID),
	}
end

local function AddAll(list, ids, limit, build)
	if type(ids) ~= "table" then
		return
	end
	local added = 0
	for _, id in ipairs(ids) do
		local source = build(id)
		if source then
			list[#list + 1] = source
			added = added + 1
			if limit and added >= limit then
				return
			end
		end
	end
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

local function FriendlyFirst(a, b)
	if (a.hostile or false) ~= (b.hostile or false) then
		return not a.hostile
	end
	return (a.name or "") < (b.name or "")
end

-- Who sells, drops or rewards an item, from QuestieDB: vendors (own faction
-- first), then quests and containers, then creatures. Empty without QuestieDB.
-- options (optional):
--   noDrops  true: leave out creatures and containers (for items gathered
--            from nodes, which QuestieDB lists as containers, or dropped by
--            every humanoid of a level, like cloth)
--   perZone  true: a creature that spawns in several zones gets a source in
--            each, with every spawn point there (where to farm it)
function Sources:GetItemSources(itemID, options)
	options = options or {}
	local list, vendors, drops, others = {}, {}, {}, {}
	AddAll(vendors, Get("Item", itemID, "vendors"), nil, function(id) return NpcSource("vendor", id) end)
	AddAll(others, Get("Item", itemID, "questRewards"), nil, function(id)
		local name = Get("Quest", id, "name")
		return name and { kind = "quest", questID = id, name = name } or nil
	end)
	if options.perZone and not options.noDrops then
		local npcIDs = Get("Item", itemID, "npcDrops")
		for i, npcID in ipairs(type(npcIDs) == "table" and npcIDs or {}) do
			if i > MAX_DROP_SOURCES then
				break
			end
			for _, source in ipairs(NpcZoneSources("drop", npcID)) do
				drops[#drops + 1] = source
			end
		end
	elseif not options.noDrops then
		AddAll(drops, Get("Item", itemID, "npcDrops"), MAX_DROP_SOURCES, function(id) return NpcSource("drop", id) end)
	end
	if not options.noDrops then
		AddAll(others, Get("Item", itemID, "objectDrops"), MAX_DROP_SOURCES, ObjectSource)
	end
	local entry = JournalEntry(itemID)
	if entry then
		local listed = {}
		for _, group in ipairs({ others, drops }) do
			for _, source in ipairs(group) do
				listed[source.name or ""] = true
			end
		end
		for _, name in ipairs(entry.quests) do
			if not listed[name] then
				others[#others + 1] = { kind = "quest", name = name }
			end
		end
		for _, drop in ipairs(options.noDrops and {} or entry.bosses) do
			if not listed[drop.boss] then
				drops[#drops + 1] = { kind = "drop", name = drop.boss, zone = drop.dungeon }
			end
		end
	end
	table.sort(vendors, FriendlyFirst)
	table.sort(drops, FriendlyFirst)
	for _, group in ipairs({ vendors, others, drops }) do
		for _, source in ipairs(group) do
			list[#list + 1] = source
		end
	end
	return list
end

-- The areas a creature or object is in, Forever's only.
local function AreasOf(entityName, id)
	local areas = {}
	local spawns = Get(entityName, id, "spawns")
	if type(spawns) == "table" and next(spawns) ~= nil then
		for areaID in pairs(spawns) do
			if InForever(areaID) then
				areas[#areas + 1] = areaID
			end
		end
	else
		local areaID = Get(entityName, id, "zoneID")
		if areaID and areaID ~= 0 and InForever(areaID) then
			areas[1] = areaID
		end
	end
	return areas
end

-- Marks drop, dungeon or raid for the creatures or objects that drop an item.
-- Something half the world drops is a world drop, even if some of those
-- creatures live in a dungeon.
local function AddDropKinds(kinds, entityName, ids)
	if type(ids) ~= "table" then
		return
	end
	local instances = SR.GearData and SR.GearData.instances or {}
	local outside, inside = false, {}
	for index, id in ipairs(ids) do
		if index > MAX_DROP_SOURCES then
			break
		end
		for _, areaID in ipairs(AreasOf(entityName, id)) do
			if instances[areaID] then
				inside[#inside + 1] = areaID
			else
				outside = true
			end
		end
	end
	if outside then
		kinds.drop = true
	end
	if not outside or #ids < WORLD_DROP_THRESHOLD then
		table.sort(inside)
		for _, areaID in ipairs(inside) do
			kinds[instances[areaID]] = true
			kinds.place = kinds.place or SR.Game.GetAreaName(areaID)
		end
	end
end

local function NotEmpty(list)
	return type(list) == "table" and next(list) ~= nil
end

-- How an item can be had, without building every source: a set of "crafted",
-- "vendor", "quest", "drop" (creatures and containers out in the world),
-- "dungeon" and "raid", plus place, the name of the (first) instance. Empty
-- when nothing is known. The auction house isn't here: that's Prices.
function Sources:GetKinds(itemID)
	local kinds = itemKinds[itemID]
	if kinds then
		return kinds
	end
	kinds = {}
	if #SR.Recipes:GetProducers(itemID) > 0 then
		kinds.crafted = true
	end
	if NotEmpty(Get("Item", itemID, "vendors")) or SR.DB.global.vendorPrices[itemID] then
		kinds.vendor = true
	end
	if NotEmpty(Get("Item", itemID, "questRewards")) then
		kinds.quest = true
	end
	AddDropKinds(kinds, "Npc", Get("Item", itemID, "npcDrops"))
	AddDropKinds(kinds, "Object", Get("Item", itemID, "objectDrops"))
	if NotEmpty(Get("Item", itemID, "itemDrops")) then
		kinds.drop = true -- inside another item (a chest, a satchel)
	end
	local entry = JournalEntry(itemID)
	if entry and #entry.quests > 0 then
		kinds.quest = true
	end
	if entry and #entry.bosses > 0 then
		kinds.dungeon = kinds.dungeon or not kinds.raid
		kinds.place = kinds.place or entry.bosses[1].dungeon
	end
	itemKinds[itemID] = kinds
	return kinds
end

-- The level an item asks for, for items the client tables don't have.
function Sources:GetRequiredLevel(itemID)
	local level = Get("Item", itemID, "requiredLevel")
	return type(level) == "number" and level or nil
end

---------------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------------

function Sources:GetRecipeSources(recipe)
	local cached = recipeSources[recipe.id]
	if cached then
		return cached
	end

	local list = {}
	local complete = true -- false: ask again later, Questie may not be ready yet
	if recipe.auto then
		list[1] = { kind = "auto" }
	elseif not recipe.recipeItem then
		AddAll(list, ProfessionTrainers(recipe.skillLine), nil, function(id) return NpcSource("trainer", id) end)
		table.sort(list, FriendlyFirst)
		if #list == 0 then
			list[1] = { kind = "trainer" }
			complete = not Questie()
		end
	else
		local item = recipe.recipeItem
		list = self:GetItemSources(item)
		if #list == 0 then
			list[1] = { kind = "item", name = SR.Util.GetItemDisplay(item).name, itemID = item }
		end
	end
	if complete then
		recipeSources[recipe.id] = list
	end
	return list
end

---------------------------------------------------------------------------
-- Profession ranks with special training (SR.ContentData.training)
---------------------------------------------------------------------------

-- What a rank needs beyond reaching the cap: the entry of the content data,
-- or nil when any trainer teaches it with no other requirement.
function Sources:GetTrainingRequirement(skillLine, rankName)
	local data = SR.ContentData and SR.ContentData.training
	return data and data[skillLine] and data[skillLine][rankName]
end

-- Where to go for it: book vendors, quest givers or the only trainers that
-- teach it (own faction first). Without QuestieDB, entries with names only.
function Sources:GetTrainingSources(skillLine, requirement)
	local list = {}
	if requirement.book then
		AddAll(list, Get("Item", requirement.book, "vendors"), nil, function(id) return NpcSource("vendor", id) end)
		if #list == 0 then
			list[1] = { kind = "item", name = SR.Util.GetItemDisplay(requirement.book).name, itemID = requirement.book }
		end
	end
	-- A chain to do first (requirement.before) comes before the quest itself.
	for _, quests in ipairs({ requirement.before or {}, requirement }) do
		for _, questID in ipairs(quests.quests or {}) do
			local questName = Get("Quest", questID, "name") or quests.quest
			local startedBy = Get("Quest", questID, "startedBy")
			local givers = type(startedBy) == "table" and startedBy[1]
			local count = #list
			AddAll(list, givers, nil, function(id)
				local source = NpcSource("quest", id)
				if source then
					source.questID, source.detail = questID, questName
				end
				return source
			end)
			if #list == count then
				list[#list + 1] = { kind = "quest", questID = questID, name = questName }
			end
		end
	end
	if requirement.trainers then
		local wanted = {}
		for _, name in ipairs(requirement.trainers) do
			wanted[name] = true
		end
		AddAll(list, ProfessionTrainers(skillLine), nil, function(id)
			local source = wanted[Get("Npc", id, "name") or ""] and NpcSource("trainer", id)
			if source then
				wanted[source.name] = nil
			end
			return source
		end)
		table.sort(list, FriendlyFirst)
		for _, name in ipairs(requirement.trainers) do
			if wanted[name] then -- not in Questie's list (or no Questie): name only, last
				list[#list + 1] = { kind = "trainer", name = name, zone = requirement.where }
			end
		end
		return list
	end
	-- Own faction first, otherwise in order (a chain's first quest first).
	local sorted = {}
	for _, hostile in ipairs({ false, true }) do
		for _, source in ipairs(list) do
			if (source.hostile or false) == hostile then
				sorted[#sorted + 1] = source
			end
		end
	end
	return sorted
end

local function CountKind(list, kind)
	local count, first = 0, nil
	for _, source in ipairs(list) do
		if source.kind == kind then
			count = count + 1
			first = first or source
		end
	end
	return count, first
end

-- Short text for the "Obtained at" column.
function Sources:Summarize(recipe)
	local list = self:GetRecipeSources(recipe)
	local first = list[1]
	if first.kind == "auto" then
		return L["Learned with the profession"]
	elseif first.kind == "trainer" then
		if not first.name then
			return L["Trainer"]
		end
		local trainers = CountKind(list, "trainer")
		local text = L["Trainer: %s"]:format(first.name)
		return trainers > 1 and (text .. " " .. L["(+%d)"]:format(trainers - 1)) or text
	elseif first.kind == "item" then
		return L["Recipe: %s"]:format(first.name or "?")
	end

	local vendors, vendor = CountKind(list, "vendor")
	if vendors > 0 then
		local text = L["Vendor: %s"]:format(vendor.name)
		return vendors > 1 and (text .. " " .. L["(+%d)"]:format(vendors - 1)) or text
	end
	local quests, quest = CountKind(list, "quest")
	if quests > 0 then
		return L["Quest: %s"]:format(quest.name)
	end
	local drops, drop = CountKind(list, "drop")
	if drops == 1 then
		return L["Drop: %s"]:format(drop.name)
	elseif drops >= WORLD_DROP_THRESHOLD then
		return L["World drop"]
	elseif drops > 1 then
		local zone = drop.zone
		for _, source in ipairs(list) do
			if source.kind == "drop" and source.zone ~= zone then
				zone = nil
				break
			end
		end
		return zone and L["Drop: %s"]:format(zone) or L["Drop: %d creatures"]:format(drops)
	end
	local _, container = CountKind(list, "container")
	return L["Container: %s"]:format(container and container.name or "?")
end

---------------------------------------------------------------------------
-- Reagents and waypoints
---------------------------------------------------------------------------

-- How many vendors QuestieDB lists for the item, leaving out event vendors
-- (SR.ContentData.eventVendors). QuestieDB can't tell limited-stock offers
-- apart, so a count of 1 or 2 may well be one of those.
function Sources:CountVendors(itemID)
	local count = vendorCount[itemID]
	if count == nil then
		count = 0
		local vendors = Get("Item", itemID, "vendors")
		local events = SR.ContentData and SR.ContentData.eventVendors or {}
		if type(vendors) == "table" then
			for _, npcID in ipairs(vendors) do
				if not events[npcID] then
					count = count + 1
				end
			end
		end
		vendorCount[itemID] = count
	end
	return count
end

-- True when QuestieDB lists vendors for the item (other than event
-- vendors), or SilkRoad has seen a merchant sell it.
function Sources:IsSoldByVendor(itemID)
	if SR.DB.global.vendorPrices[itemID] then
		return true
	end
	return self:CountVendors(itemID) > 0
end

-- Map ID for an area, through Questie's zone table (QuestieDB itself has no
-- public lookup). nil when Questie isn't loaded.
function Sources:GetUiMapID(areaID)
	local loader = QuestieLoader
	if not areaID or type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
		return nil
	end
	local ok, mapID = pcall(function()
		return loader:ImportModule("ZoneDB"):GetUiMapIdByAreaId(areaID)
	end)
	if ok and type(mapID) == "number" and mapID > 0 then
		return mapID
	end
end

-- Sources may give a map ID directly (mapID, as gathering spots do) or an
-- area ID that Questie's zone table turns into one.
local function SourceMapID(source)
	return source.mapID or Sources:GetUiMapID(source.areaID)
end

-- A creature's spawns, a source per Forever area it lives in (each with
-- areaID, points in percent, name, minLevel, maxLevel). Empty without QuestieDB.
function Sources:GetNpcZones(npcID)
	local list = {}
	for _, source in ipairs(NpcZoneSources("npc", npcID)) do
		if source.points and #source.points > 0 then
			list[#list + 1] = source
		end
	end
	return list
end

function Sources:GetMapID(source)
	return SourceMapID(source)
end

function Sources:CanWaypoint(source)
	return source.x ~= nil and source.y ~= nil and SourceMapID(source) ~= nil
end

function Sources:SetWaypoint(source)
	local mapID = SourceMapID(source)
	if source.x and mapID and SR.Game.SetWaypoint(mapID, source.x / 100, source.y / 100, source.name) then
		SR:Print(L["Waypoint set: %s (%s %.1f, %.1f)."]:format(source.name or "?", source.zone or "?", source.x, source.y))
		return true
	end
	SR:Print(L["No map location known for %s."]:format(source.name or "?"))
	return false
end
