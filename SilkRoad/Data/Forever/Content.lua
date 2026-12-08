-- SilkRoad content facts for Forever. Hand-maintained (not generated).
-- QuestieDB's Forever build is Classic Era data with Forever corrections:
-- its item drops still list creatures in instances Forever doesn't have.
-- Forever's client tables keep every Classic map, so they can't tell; these
-- are the instances to leave out (Questie area IDs). Remove an entry when
-- Forever opens that instance.
--   missingAreas  [areaID] = English name (for reading only)
--   eventVendors  [npcID] = English name or event (for reading only): merchants
--                 only there during a world event (Darkmoon Faire NPCs, and
--                 the event vendors Questie hides outside their event)
--   training      [skillLine][rank] = what training that rank takes beyond
--                 reaching the cap at any trainer (ranks as in
--                 SR.GatheringData.ranks). Facts from wow-professions.com's
--                 Forever guides. Fields, all optional:
--                   level     character level needed
--                   skill     skill needed, when lower than the cap (books)
--                   book      item ID of the book that teaches the rank
--                   quests    quest IDs (one per faction, or one for both)
--                   quest     the quest's English name (fallback)
--                   items     { itemID, count } pairs the quest asks for
--                   trainers  English names of the only trainers teaching it
--                   where     English place name, when it matters (a dungeon)
--   specializations [skillLine] = { spec, ... }: the specializations a
--                 profession offers, chosen on the Leveling Guide. Facts from
--                 wow-professions.com's Forever guides, quest IDs from
--                 Wowhead. Fields:
--                   key       saved choice
--                   spell     the specialization's spell (the game's name for
--                             it; recipe items that need it carry it in the
--                             generated data)
--                   name      English name (fallback)
--                   skill, level  skill and character level the quest needs
--                   quests, quest, items  as in training: the quest that
--                             grants it (Alliance and Horde IDs)
--                   before    { quests, quest }: the chain to do first
local _, SR = ...
if SR.flavor ~= "forever" then return end

-- Journeyman at level 10, Expert at 20, Artisan at 35: every crafting
-- profession and Fishing.
local function Ranks(expertTrainers, artisanTrainers, artisanWhere)
	return {
		Journeyman = { level = 10 },
		Expert = { level = 20, trainers = expertTrainers },
		Artisan = { level = 35, trainers = artisanTrainers, where = artisanWhere },
	}
end

SR.ContentData = {
	missingAreas = {
		[1977] = "Zul'Gurub",
		[3429] = "Ruins of Ahn'Qiraj",
		[3428] = "Temple of Ahn'Qiraj",
		[3456] = "Naxxramas",
	},

	-- Merchants that are only there during a world event: their prices
	-- don't count for recipe costs, and SilkRoad doesn't record them.
	eventVendors = {
		-- Darkmoon Faire
		[10445] = "Selina Dourman", [14822] = "Sayge", [14823] = "Silas Darkmoon",
		[14827] = "Burth", [14828] = "Gelvas Grimegate", [14829] = "Yebb Neblegear",
		[14832] = "Kerri Hicks", [14833] = "Chronos", [14841] = "Rinling",
		[14844] = "Sylannia", [14845] = "Stamp Thunderhorn", [14846] = "Lhara",
		[14847] = "Professor Thaddeus Paleo", [14849] = "Darkmoon Faire Carnie",
		[14860] = "Flik", [14871] = "Morja", [15303] = "Maxima Blastenheimer",
		-- Feast of Winter Veil (Smokywood Pastures)
		[13418] = "Smokywood Pastures", [13420] = "Smokywood Pastures", [13429] = "Smokywood Pastures",
		[13430] = "Smokywood Pastures", [13431] = "Smokywood Pastures", [13432] = "Smokywood Pastures",
		[13433] = "Smokywood Pastures", [13434] = "Smokywood Pastures", [13435] = "Smokywood Pastures",
		[13436] = "Smokywood Pastures", [14961] = "Smokywood Pastures", [14962] = "Smokywood Pastures",
		[14963] = "Smokywood Pastures", [14964] = "Smokywood Pastures", [15124] = "Smokywood Pastures",
		[15125] = "Smokywood Pastures", [15732] = "Smokywood Pastures",
		-- Hallow's End, Children's Week
		[15353] = "Hallow's End", [15354] = "Hallow's End",
		[14480] = "Children's Week", [14481] = "Children's Week",
	},

	training = {
		[185] = { -- Cooking
			Expert = { skill = 125, book = 16072 }, -- Expert Cookbook
			Artisan = {
				level = 35, quests = { 6610 }, quest = "Clamlette Surprise",
				items = { { 12207, 12 }, { 7974, 10 }, { 8932, 20 } }, -- Giant Egg, Zesty Clam Meat, Alterac Swiss
			},
		},
		[356] = { -- Fishing
			Journeyman = { level = 10 },
			Expert = { level = 20, skill = 125, book = 16083 }, -- Expert Fishing - The Bass and You
			Artisan = {
				level = 35, quests = { 6607 }, quest = "Nat Pagle, Angler Extreme",
				items = { { 16967, 1 }, { 16968, 1 }, { 16969, 1 }, { 16970, 1 } }, -- one fish from each of four zones
			},
		},
		[129] = { -- First Aid
			Expert = { skill = 125, book = 16084 }, -- Expert First Aid - Under Wraps
			Artisan = { level = 35, quests = { 6624, 6622 }, quest = "Triage" }, -- Alliance, Horde
		},
		[171] = Ranks({ "Doctor Herbert Halsey", "Ainethil", "Master Mycologist Shurome" }, { "Rogvar", "Kylanna Windwhisper", "Master Mycologist Shurome" }), -- Alchemy
		[164] = Ranks({ "Saru Steelfury", "Bengus Deepforge" }, { "Brikk Keencraft" }), -- Blacksmithing
		[202] = Ranks({ "Roxxik", "Springspindle Fizzlegear" }, { "Buzzek Bracketswing", "Kaylaena Springwhisper" }), -- Engineering
		[333] = Ranks({ "Hgarth", "Kitta Firewind", "Vanessa Sellers", "Melanie Sable" }, { "Annora" }, "Uldaman"), -- Enchanting
		[165] = Ranks({ "Una", "Telonis" }, { "Hahrana Ironhide", "Drakk Stonehand" }), -- Leatherworking
		[197] = Ranks({ "Josef Gregorian", "Georgio Bolero" }, { "Daryl Stack", "Timothy Worthington" }), -- Tailoring
	},

	specializations = {
		[164] = { -- Blacksmithing: choose it with Myolor Sunderfury (Ironforge) or Krathok Moltenfist (Orgrimmar) first
			{
				key = "armorsmith", spell = 9788, name = "Armorsmith", skill = 200, level = 40,
				quests = { 5283, 5301 }, quest = "The Art of the Armorsmith",
				items = { { 7937, 4 }, { 7936, 2 }, { 7935, 1 } }, -- Ornate Mithril Helm, Boots, Breastplate
			},
			{
				key = "weaponsmith", spell = 9787, name = "Weaponsmith", skill = 200, level = 40,
				quests = { 5284, 5302 }, quest = "The Way of the Weaponsmith",
				-- Moonsteel Broadsword, Massive Iron Axe, Heavy Mithril Axe, Big Black Mace
				items = { { 3853, 4 }, { 3855, 4 }, { 7941, 2 }, { 7945, 2 } },
			},
		},
		[202] = { -- Engineering: "Show Your Work" (3641, 3643, 3639) at the end of the chain grants it
			{
				key = "gnomish", spell = 20219, name = "Gnomish Engineer", skill = 200, level = 30,
				quests = { 3632, 3637 }, quest = "Gnome Engineering",
				items = { { 10559, 6 }, { 4407, 1 }, { 4392, 2 } }, -- Mithril Tube, Accurate Scope, Advanced Target Dummy
			},
			{
				key = "goblin", spell = 20222, name = "Goblin Engineer", skill = 200, level = 30,
				quests = { 3633 }, quest = "Goblin Engineering",
				items = { { 4394, 20 }, { 10507, 20 }, { 4384, 5 } }, -- Big Iron Bomb, Solid Dynamite, Explosive Sheep
			},
		},
		[165] = { -- Leatherworking
			{
				key = "dragonscale", spell = 10656, name = "Dragonscale Leatherworking", skill = 225, level = 40,
				quests = { 5141, 5145 }, quest = "Dragonscale Leatherworking",
				items = { { 8203, 2 }, { 8204, 2 }, { 8165, 10 } }, -- Tough Scorpid Breastplate, Gloves, Worn Dragonscale
			},
			{
				key = "elemental", spell = 10658, name = "Elemental Leatherworking", skill = 225, level = 40,
				quests = { 5144, 5146 }, quest = "Elemental Leatherworking",
				items = { { 7077, 2 }, { 7079, 2 }, { 7075, 2 }, { 7081, 2 } }, -- Heart of Fire, Globe of Water, Core of Earth, Breath of Wind
			},
			{
				key = "tribal", spell = 10660, name = "Tribal Leatherworking", skill = 225, level = 40,
				quests = { 5143, 5148 }, quest = "Tribal Leatherworking",
				items = { { 8211, 1 }, { 8214, 1 } }, -- Wild Leather Vest, Wild Leather Helmet
				before = { quests = { 2847, 2854 }, quest = "Wild Leather Armor" }, -- Feralas: the Wild Leather chain
			},
		},
	},
}
