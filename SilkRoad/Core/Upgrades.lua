--[[ SilkRoad - Core/Upgrades.lua
	Finds gear better than what the character wears, for the Upgrades page
	(Modules/Upgrades.lua) and the auction house's Upgrades tab
	(UI/AuctionHouseUpgrades.lua).

	Gear is rated by another addon (see Core/Scores.lua), and an upgrade is what
	scores more than the piece worn in its slot, or what that addon's own
	comparison says is one.

	Which gear exists comes from the generated index (SR.GearData); names and
	stats come from the client, which has to ask the server for most of them,
	so results arrive bit by bit (Upgrades:Load).

	SLOTS             the character's slots, in order
	  id              "head", "finger", "mainhand"...
	  slots           inventory types of the items that go there
	  worn            equipment slot IDs
	Upgrades:GetCategories()         the auction house's weapon and armour categories,
	                                 as far as this class can use them
	Upgrades:GetKinds(category)      { { classID, subclassID, slot }, ... }
	Upgrades:Rate(gear, profile)     how it compares with what's worn
	Upgrades:Search(query, onUpdate) looks through the index
]]
local _, SR = ...
local L = SR.L
local Util = SR.Util

local Upgrades = SR:NewComponent("Upgrades")

local WEAPON, ARMOR = 2, 4
local GENERIC, SHIELD = 0, 6           -- armour subclasses
local FIRST_RELIC, LAST_RELIC = 7, 9
local ONE_HAND, CLOAK, TWO_HAND, OFF_HAND = 13, 16, 17, 22 -- inventory types
local MAIN_HAND_SLOT, OFF_HAND_SLOT = 16, 17 -- equipment slots

Upgrades.SLOTS = {
	{ id = "head", slots = { 1 }, worn = { 1 } },
	{ id = "neck", slots = { 2 }, worn = { 2 } },
	{ id = "shoulder", slots = { 3 }, worn = { 3 } },
	{ id = "back", slots = { 16 }, worn = { 15 } },
	{ id = "chest", slots = { 5, 20 }, worn = { 5 } },
	{ id = "wrist", slots = { 9 }, worn = { 9 } },
	{ id = "hands", slots = { 10 }, worn = { 10 } },
	{ id = "waist", slots = { 6 }, worn = { 6 } },
	{ id = "legs", slots = { 7 }, worn = { 7 } },
	{ id = "feet", slots = { 8 }, worn = { 8 } },
	{ id = "finger", slots = { 11 }, worn = { 11, 12 } },
	{ id = "trinket", slots = { 12 }, worn = { 13, 14 } },
	{ id = "mainhand", slots = { 21, 13, 17 }, worn = { 16 } },
	{ id = "offhand", slots = { 22, 13, 14, 23 }, worn = { 17 } },
	{ id = "ranged", slots = { 15, 25, 26, 28 }, worn = { 18 } },
}

-- Where an item can come from, in the order shown. "unknown" is gear in the
-- client's data nobody is known to give: removed, not out yet, or not seen yet.
Upgrades.SOURCES = {
	{ key = "auction", label = L["Auction house"] },
	{ key = "crafted", label = L["Crafted"] },
	{ key = "vendor", label = L["Vendor"] },
	{ key = "quest", label = L["Quest"] },
	{ key = "drop", label = L["World drop"] },
	{ key = "dungeon", label = L["Dungeon"] },
	{ key = "raid", label = L["Raid"] },
	{ key = "unknown", label = L["Source unknown"] },
}

local slotsByID = {}
for _, slot in ipairs(Upgrades.SLOTS) do
	slotsByID[slot.id] = slot
end

local function Contains(list, value)
	for _, entry in ipairs(list or {}) do
		if entry == value then
			return true
		end
	end
	return false
end

function Upgrades:GetSlotName(slotID)
	return SR.Game.GetSlotName(slotsByID[slotID].slots[1])
end

---------------------------------------------------------------------------
-- What the character's class can use, and the profile its gear is rated with
---------------------------------------------------------------------------

local function Rules()
	return SR.GearRules and SR.GearRules[SR.Game.GetPlayerClass()]
end

-- The profiles of the addon that scores the gear, and the one chosen (kept per
-- character and addon); nil when it has none.
function Upgrades:GetProfiles()
	local _, profiles = SR.Scores:GetActive()
	return profiles
end

function Upgrades:GetProfile()
	local source, profiles = SR.Scores:GetActive()
	for _, profile in ipairs(profiles) do
		if profile.key == SR.DB.char.upgradeProfiles[source.id] then
			return profile
		end
	end
	return profiles[1]
end

function Upgrades:SetProfile(key)
	local source = SR.Scores:GetActive()
	if source then
		SR.DB.char.upgradeProfiles[source.id] = key
		SR:Fire("UPGRADES_CHANGED")
	end
end

local function CanUse(rules, classID, subclassID, slot)
	if classID == WEAPON then
		if slot == OFF_HAND and not SR.Game.CanDualWield() then
			return false
		end
		return Contains(rules.weapons, subclassID)
	elseif subclassID == GENERIC or slot == CLOAK then
		return true
	elseif subclassID == SHIELD then
		return rules.shields == true
	elseif subclassID >= FIRST_RELIC and subclassID <= LAST_RELIC then
		return Contains(rules.relics, subclassID)
	end
	return Contains(rules.armor, subclassID)
end

-- Every kind of gear in the index: { key, classID, subclassID, slot }.
local allKinds
local function AllKinds()
	if not allKinds then
		allKinds = {}
		for key in pairs(SR.GearData and SR.GearData.items or {}) do
			local classID, subclassID, slot = key:match("^(%d+)%.(%d+)%.(%d+)$")
			allKinds[#allKinds + 1] = {
				key = key, classID = tonumber(classID), subclassID = tonumber(subclassID), slot = tonumber(slot),
			}
		end
		table.sort(allKinds, function(a, b)
			if a.classID ~= b.classID then
				return a.classID > b.classID -- armour first: shields before off-hand weapons
			elseif a.subclassID ~= b.subclassID then
				return a.subclassID < b.subclassID
			end
			return a.slot < b.slot
		end)
	end
	return allKinds
end

---------------------------------------------------------------------------
-- Categories: the auction house's (Blizzard_AuctionData.lua), type of gear
-- first and slot inside it
---------------------------------------------------------------------------

local ARMOR_SLOTS = { { 1 }, { 3 }, { 5, 20 }, { 6 }, { 7 }, { 8 }, { 9 }, { 10 } } -- head, shoulder, chest, waist...
local NECK, FINGER, TRINKET, HOLDABLE = 2, 11, 12, 23

-- parts: { classID, subclassID, slots (inventory types; nil: any) }.
local function Leaf(classID, subclassID, slots, label)
	return {
		label = label or (slots and SR.Game.GetSlotName(slots[1]) or SR.Game.GetSubclassName(classID, subclassID)),
		parts = { { classID = classID, subclassID = subclassID, slots = slots } },
	}
end

local function WeaponGroup(name, subclasses)
	local group = { label = SR.Game.GetGearCategoryName(name), children = {} }
	for index, subclassID in ipairs(subclasses) do
		group.children[index] = Leaf(WEAPON, subclassID)
	end
	return group
end

local function ArmorType(subclassID)
	local armorType = Leaf(ARMOR, subclassID)
	armorType.children = {}
	for index, slots in ipairs(ARMOR_SLOTS) do
		armorType.children[index] = Leaf(ARMOR, subclassID, slots)
	end
	return armorType
end

local function AllCategories()
	local name = SR.Game.GetGearCategoryName
	return {
		{ label = name("weapons"), children = {
			WeaponGroup("oneHanded", { 0, 4, 7, 15, 13, 19 }), -- wands too, as in the auction house
			WeaponGroup("twoHanded", { 1, 5, 8, 6, 10 }),
			WeaponGroup("ranged", { 2, 18, 3, 16 }),
		} },
		{ label = name("armor"), children = {
			ArmorType(4), ArmorType(3), ArmorType(2), ArmorType(1),
			{ label = name("relic"), children = { Leaf(ARMOR, 8), Leaf(ARMOR, 7), Leaf(ARMOR, 9) } },
			{
				label = name("miscellaneous"),
				-- Any generic piece, the few with an armour slot included.
				parts = {
					{ classID = ARMOR, subclassID = GENERIC }, { classID = ARMOR, subclassID = SHIELD },
					{ classID = ARMOR, subclassID = 1, slots = { CLOAK } },
				},
				children = {
					Leaf(ARMOR, GENERIC, { NECK }), Leaf(ARMOR, 1, { CLOAK }, name("cloak")), Leaf(ARMOR, GENERIC, { FINGER }),
					Leaf(ARMOR, GENERIC, { TRINKET }), Leaf(ARMOR, GENERIC, { HOLDABLE }), Leaf(ARMOR, SHIELD),
				},
			},
		} },
	}
end

local function MatchesPart(kind, part)
	return kind.classID == part.classID and kind.subclassID == part.subclassID
		and (not part.slots or Contains(part.slots, kind.slot))
end

-- Whether the character's class can use it; gear or a kind from the index.
function Upgrades:CanUse(kind)
	local rules = Rules()
	return rules ~= nil and CanUse(rules, kind.classID, kind.subclassID, kind.slot)
end

-- Fills in key, parent and parts, and leaves out what the class can't use.
local function Prepare(self, categories, parent)
	local kept = {}
	for index, category in ipairs(categories) do
		category.parent = parent
		category.key = (parent and parent.key .. "." or "") .. index
		if category.children then
			category.children = Prepare(self, category.children, category)
		end
		if not category.parts then
			category.parts = {}
			for _, child in ipairs(category.children) do
				for _, part in ipairs(child.parts) do
					category.parts[#category.parts + 1] = part
				end
			end
		end
		if #self:GetKinds(category) > 0 then
			kept[#kept + 1] = category
		end
	end
	return kept
end

-- { { key, label, parts, parent, children = { ... } }, ... }: weapons and armour,
-- the types in each, and the slots in those.
function Upgrades:GetCategories()
	local signature = tostring(SR.Game.GetPlayerClass()) .. tostring(SR.Game.CanDualWield())
	if self.categoriesFor ~= signature then
		self.categoriesFor = signature
		self.categories = Prepare(self, AllCategories())
	end
	return self.categories
end

-- The parts of a category (nil: of all of them) this class can use.
function Upgrades:GetParts(category)
	local parts = {}
	for _, top in ipairs(category and { category } or self:GetCategories()) do
		for _, part in ipairs(top.parts) do
			for _, kind in ipairs(AllKinds()) do
				if MatchesPart(kind, part) and self:CanUse(kind) then
					parts[#parts + 1] = part
					break
				end
			end
		end
	end
	return parts
end

-- The kinds of gear of a category (nil: of all of them) this class can use.
function Upgrades:GetKinds(category)
	local parts = category and category.parts or self:GetParts()
	local list = {}
	for _, kind in ipairs(AllKinds()) do
		for _, part in ipairs(parts) do
			if MatchesPart(kind, part) then
				if self:CanUse(kind) then
					list[#list + 1] = kind
				end
				break
			end
		end
	end
	return list
end

-- kind: anything with classID and slot (inventory type).
function Upgrades:FitsSlot(kind, slotID)
	if not Contains(slotsByID[slotID].slots, kind.slot) then
		return false
	end
	-- A one-handed weapon goes in the off hand only for dual wielders.
	return not (slotID == "offhand" and kind.slot == ONE_HAND) or SR.Game.CanDualWield()
end

---------------------------------------------------------------------------
-- Rating
---------------------------------------------------------------------------

-- nil while the addon that rates gear doesn't know yet.
function Upgrades:Score(gear, profile, offHand)
	return SR.Scores:Get(gear, profile, offHand)
end

-- Gear worn in an equipment slot: a table from SR.Game.ReadGearLink, false
-- when the slot is empty, nil while the client loads it.
function Upgrades:GetWorn(equipSlot)
	local link = SR.Game.GetEquippedLink(equipSlot)
	if not link then
		return false
	end
	self.worn = self.worn or {}
	local gear = self.worn[link]
	if not gear then
		gear = SR.Game.ReadGearLink(link)
		self.worn[link] = gear
		if not gear then
			SR.Util.RequestItem(tonumber(link:match("item:(%d+)")))
		end
	end
	return gear
end

-- What a piece competes with in a slot: { gear, ... } and their score, or nil
-- while something worn is still loading or unrated.
function Upgrades:GetRivals(gear, slotID, profile)
	if slotID == "mainhand" or slotID == "offhand" then
		local mainHand = self:GetWorn(MAIN_HAND_SLOT)
		local offHand = self:GetWorn(OFF_HAND_SLOT)
		if mainHand == nil or offHand == nil then
			return nil
		end
		-- A two-hander takes the place of both hands, and an off hand next to
		-- a two-hander means giving that up.
		local againstMain = slotID == "mainhand" or (mainHand and mainHand.slot == TWO_HAND)
		local againstOff = slotID == "offhand" and not againstMain or gear.slot == TWO_HAND
		local rivals, total = {}, 0
		if againstMain and mainHand then
			local score = self:Score(mainHand, profile)
			if not score then
				return nil
			end
			rivals[1], total = mainHand, score
		end
		if againstOff and offHand then
			local score = self:Score(offHand, profile, true)
			if not score then
				return nil
			end
			rivals[#rivals + 1], total = offHand, total + score
		end
		return rivals, total
	end

	-- Two rings or trinkets: the new one replaces the weaker.
	local weakest, weakestScore
	for _, equipSlot in ipairs(slotsByID[slotID].worn) do
		local worn = self:GetWorn(equipSlot)
		local score = worn == false and 0 or worn and self:Score(worn, profile)
		if not score then
			return nil
		end
		if not weakestScore or score < weakestScore then
			weakest, weakestScore = worn or nil, score
		end
	end
	return { weakest }, weakestScore
end

-- Another variant ("of the Bear") of the item worn is a different piece.
function Upgrades:IsWorn(gear, slotID)
	for _, equipSlot in ipairs(slotsByID[slotID].worn) do
		local worn = self:GetWorn(equipSlot)
		if worn and worn.itemID == gear.itemID and worn.suffix == gear.suffix then
			return true
		end
	end
	return false
end

-- nil while the gear worn is still loading or a score isn't known.
local function RateInSlot(self, gear, slotID, profile)
	local rivals, rivalScore = self:GetRivals(gear, slotID, profile)
	local score = rivals and self:Score(gear, profile, slotID == "offhand")
	if not score then
		return nil
	end
	local worn = self:IsWorn(gear, slotID)
	local gain = worn and 0 or score - rivalScore
	return {
		slotID = slotID, score = score, gain = gain, rivals = rivals, rivalScore = rivalScore, worn = worn,
		percent = rivalScore > 0 and gain / rivalScore or nil,
	}
end

local HANDS = { [MAIN_HAND_SLOT] = "mainhand", [OFF_HAND_SLOT] = "offhand" }

-- What the percentage of a verdict on a weapon is of: both hands' score.
local function HandsScore(self, profile)
	local total = 0
	for equipSlot in pairs(HANDS) do
		local worn = self:GetWorn(equipSlot)
		local score = worn == false and 0 or worn and self:Score(worn, profile, equipSlot == OFF_HAND_SLOT)
		if not score then
			return nil
		end
		total = total + score
	end
	return total
end

-- The rating with the addon's own verdict, when it has one: its percentage,
-- its choice of hand, and the points that make that percentage. nil while
-- something isn't known yet.
local function ApplyVerdict(self, rating, gear, profile)
	local verdict = SR.Scores:GetVerdict(gear, profile)
	if not verdict then
		return verdict == false and rating or nil
	end
	local isWeapon = rating.slotID == "mainhand" or rating.slotID == "offhand"
	local base = rating.rivalScore
	if isWeapon then
		local slotID = HANDS[verdict.hand]
		if slotID and slotID ~= rating.slotID and self:FitsSlot(gear, slotID) then
			rating = RateInSlot(self, gear, slotID, profile)
		end
		base = HandsScore(self, profile)
		if not (rating and base) then
			return nil
		end
		if verdict.moved then -- the off hand's weapon is the one given up
			local offHand = self:GetWorn(OFF_HAND_SLOT)
			rating.rivals = { offHand or nil }
		end
	end
	if base > 0 then
		rating.percent, rating.gain = verdict.percent, verdict.percent * base
		rating.moved, rating.partner = verdict.moved, verdict.partner
	end
	return rating
end

-- { slotID, score, gain, percent (nil against an empty slot), rivals, worn,
-- moved, partner (weapon names, see Scores' Verdict) } for a
-- piece in the slot where it helps most (either hand for a one-handed weapon),
-- or nil when it can't be rated yet. Also returns whether that's final: false
-- while another slot it fits can't be rated.
function Upgrades:Rate(gear, profile)
	local best
	local final = true
	for _, slot in ipairs(self.SLOTS) do
		if self:FitsSlot(gear, slot.id) then
			local rating = RateInSlot(self, gear, slot.id, profile)
			if not rating then
				final = false
			elseif not best or rating.gain > best.gain then
				best = rating
			end
		end
	end
	if best and not best.worn then
		best = ApplyVerdict(self, best, gear, profile)
		final = final and best ~= nil
	end
	return best, final
end

-- Stat by stat, what changes: { { stat, name, value (difference) }, ... }.
function Upgrades:Compare(gear, rating)
	local differences = {}
	local function Add(piece, sign)
		for stat, value in pairs(piece.stats) do
			local entry = differences[stat] or { stat = stat, value = 0 }
			differences[stat] = entry
			entry.value = entry.value + sign * value
		end
	end
	Add(gear, 1)
	for _, rival in ipairs(rating.rivals) do
		Add(rival, -1)
	end
	local list = {}
	for stat, entry in pairs(differences) do
		if math.abs(entry.value) >= 0.05 then
			entry.name = SR.Game.GetStatName(stat)
			list[#list + 1] = entry
		end
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

---------------------------------------------------------------------------
-- Loading items
---------------------------------------------------------------------------

local LOAD_BATCH = 40         -- items asked for (or read) per step
local LOAD_STEP = 0.1         -- seconds between steps
local LOAD_TIMEOUT = 10       -- seconds without any news before giving up on the rest

local gearCache = {}          -- [itemID] = gear (plain items; not auction variants)
local loads = {}              -- [load] = true, those running

-- One item's gear if the client has it, else nil and it's asked for.
local function ReadOrRequest(entry)
	if entry.itemKey then
		local gear = SR.Game.ReadGear(entry.itemID, entry.itemKey)
		if not gear then
			SR.Util.RequestItem(entry.itemID)
		end
		return gear
	end
	local gear = gearCache[entry.itemID] or SR.Game.ReadGear(entry.itemID)
	if gear then
		gearCache[entry.itemID] = gear
	else
		SR.Util.RequestItem(entry.itemID)
	end
	return gear
end

-- Reads the gear of every entry ({ itemID[, itemKey] }), a few at a time.
-- onGear(entry, gear) for each one that arrives, onProgress(left, done) after
-- each step. Returns the load; load.cancelled = true stops it.
function Upgrades:Load(entries, onGear, onProgress)
	local load = { waiting = {}, next = 1 }
	loads[load] = true
	local lastNews = GetTime()

	local function Step()
		if load.cancelled then
			loads[load] = nil
			return
		end
		local handled = 0
		for index = #load.waiting, 1, -1 do -- arrived since the last step
			local entry = load.waiting[index]
			if load.arrived and load.arrived[entry.itemID] or entry.itemKey then
				local gear = ReadOrRequest(entry)
				if gear then
					table.remove(load.waiting, index)
					lastNews = GetTime()
					onGear(entry, gear)
				end
			end
		end
		load.arrived = nil
		while load.next <= #entries and handled < LOAD_BATCH do
			local entry = entries[load.next]
			load.next, handled = load.next + 1, handled + 1
			lastNews = GetTime()
			local gear = ReadOrRequest(entry)
			if gear then
				onGear(entry, gear)
			else
				load.waiting[#load.waiting + 1] = entry
			end
		end
		local left = #entries - load.next + 1 + #load.waiting
		-- Some items never come: the server doesn't have them.
		local done = left == 0 or (load.next > #entries and GetTime() - lastNews > LOAD_TIMEOUT)
		if done then
			loads[load] = nil
		else
			C_Timer.After(LOAD_STEP, Step)
		end
		onProgress(left, done)
	end
	C_Timer.After(0, Step)
	return load
end

function Upgrades:OnEnable()
	SR:RegisterCallback("ITEM_INFO_RECEIVED", function(_, itemID)
		for load in pairs(loads) do
			load.arrived = load.arrived or {}
			load.arrived[itemID] = true
		end
	end)
	local changed = SR.Util.Debounce(0.3, function()
		SR.Scores:Invalidate()
		SR:Fire("UPGRADES_CHANGED")
	end)
	for _, event in ipairs(SR.Game.events.equipmentChanged) do
		SR:RegisterEvent(event, changed)
	end
end

---------------------------------------------------------------------------
-- Searching the index
---------------------------------------------------------------------------

local FILTER_BATCH = 150 -- items looked up in the sources per step

-- The kinds of source an item has, the auction house included.
function Upgrades:GetSourceKinds(itemID)
	local kinds = SR.Sources:GetKinds(itemID)
	local auction = SR.Prices:GetAuctionPrice(itemID)
	return kinds, auction
end

local function MatchesSources(kinds, auctionPrice, wanted)
	if auctionPrice and wanted.auction then
		return true
	end
	local known = auctionPrice ~= nil
	for _, source in ipairs(Upgrades.SOURCES) do
		if kinds[source.key] then
			known = true
			if wanted[source.key] then
				return true
			end
		end
	end
	return not known and wanted.unknown == true
end

-- query = { category (from GetCategories; nil: all gear), minLevel, maxLevel (nil: no
-- limit), sources = { [key] = true } }. Returns the search: entries = { {
-- itemID, gear, kinds, auctionPrice }, ... } growing as items load, left = how
-- many are still to come, done. onUpdate(search) runs whenever it moves on.
-- search:Cancel() stops it.
function Upgrades:Search(query, onUpdate)
	local search = { entries = {}, left = 0, done = false }
	local candidates, seen = {}, {}
	for _, kind in ipairs(self:GetKinds(query.category)) do
		for id, level in SR.GearData.items[kind.key]:gmatch("(%d+):?(%d*)") do
			id = tonumber(id)
			if not seen[id] then
				seen[id] = true
				candidates[#candidates + 1] = { itemID = id, level = tonumber(level) }
			end
		end
	end

	local function InRange(level)
		return not level or ((not query.minLevel or level >= query.minLevel) and (not query.maxLevel or level <= query.maxLevel))
	end

	local wanted, position = {}, 1
	local function Filter()
		if search.cancelled then
			return
		end
		local last = math.min(#candidates, position + FILTER_BATCH - 1)
		for index = position, last do
			local candidate = candidates[index]
			candidate.level = candidate.level or SR.Sources:GetRequiredLevel(candidate.itemID)
			if InRange(candidate.level) then
				candidate.kinds, candidate.auctionPrice = self:GetSourceKinds(candidate.itemID)
				if MatchesSources(candidate.kinds, candidate.auctionPrice, query.sources) then
					wanted[#wanted + 1] = candidate
				end
			end
		end
		position = last + 1
		if position <= #candidates then
			C_Timer.After(0, Filter)
			return
		end
		search.left = #wanted
		search.load = self:Load(wanted, function(entry, gear)
			-- The client's word on the level is final.
			if gear.allowed and InRange(gear.minLevel) then
				entry.gear = gear
				search.entries[#search.entries + 1] = entry
			end
		end, function(left, done)
			search.left, search.done = left, done
			onUpdate(search)
		end)
	end

	function search:Cancel()
		self.cancelled = true
		if self.load then
			self.load.cancelled = true
		end
	end
	C_Timer.After(0, Filter)
	return search
end

---------------------------------------------------------------------------
-- Rows, for both windows' tables
---------------------------------------------------------------------------

local SCORES_PER_PASS = 60

-- Rates entries ({ itemID, gear, ... }) into table rows, leaving out what
-- doesn't match. filter = { onlyUpgrades, text }. Also returns how many can't be
-- (fully) rated yet: worth building the rows again a moment later.
function Upgrades:BuildRows(entries, filter)
	local profile = self:GetProfile()
	local text = filter.text and filter.text ~= "" and Util.Lower(filter.text)
	local rows, unrated = {}, 0
	if not profile then
		return rows, #entries -- the addon that scores gear isn't ready
	end
	SR.Scores:SetBudget(SCORES_PER_PASS)
	for _, entry in ipairs(entries) do
		local gear = entry.gear
		if not text or Util.Lower(gear.name):find(text, 1, true) then
			local rating, final = self:Rate(gear, profile)
			if not final then
				unrated = unrated + 1
			end
			if rating and (rating.gain > 0.05 or not filter.onlyUpgrades) then
				rows[#rows + 1] = {
					entry = entry, gear = gear, rating = rating, profile = profile,
					itemID = gear.itemID, link = gear.link, name = gear.name, icon = gear.icon, quality = gear.quality,
					level = gear.minLevel, gain = rating.gain, slotName = self:GetSlotName(rating.slotID),
				}
			end
		end
	end
	SR.Scores:SetBudget(nil)
	return rows, unrated
end
