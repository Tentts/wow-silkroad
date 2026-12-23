--[[ SilkRoad - Data/Forever/GearRules.lua
	What each class can wear, for finding upgrades (Core/Upgrades.lua). Kept by
	hand, from the client's own tables: SkillLineAbility (which class learns each
	proficiency) and SpellEquippedItems (what it lets them use). Not from Classic:
	Forever's rogues use axes and its druids polearms.

	weapons, armor and relics are item subclass IDs. The heavier armour a class
	learns at level 40 is listed too: those items ask for the level themselves.
]]
local _, SR = ...
if SR.flavor ~= "forever" then
	return
end

local AXE, AXE2, BOW, GUN, MACE, MACE2, POLEARM, SWORD, SWORD2 = 0, 1, 2, 3, 4, 5, 6, 7, 8
local STAFF, FIST, DAGGER, THROWN, CROSSBOW, WAND = 10, 13, 15, 16, 18, 19
local CLOTH, LEATHER, MAIL, PLATE = 1, 2, 3, 4
local LIBRAM, IDOL, TOTEM = 7, 8, 9

SR.GearRules = {
	WARRIOR = {
		armor = { CLOTH, LEATHER, MAIL, PLATE }, shields = true, relics = {},
		weapons = { AXE, AXE2, BOW, GUN, MACE, MACE2, POLEARM, SWORD, SWORD2, STAFF, FIST, DAGGER, THROWN, CROSSBOW },
	},
	PALADIN = {
		armor = { CLOTH, LEATHER, MAIL, PLATE }, shields = true, relics = { LIBRAM },
		weapons = { AXE, AXE2, MACE, MACE2, POLEARM, SWORD, SWORD2 },
	},
	HUNTER = {
		armor = { CLOTH, LEATHER, MAIL }, relics = {},
		weapons = { AXE, AXE2, BOW, GUN, POLEARM, SWORD, SWORD2, STAFF, FIST, DAGGER, THROWN, CROSSBOW },
	},
	ROGUE = {
		armor = { CLOTH, LEATHER }, relics = {},
		weapons = { AXE, BOW, GUN, MACE, SWORD, FIST, DAGGER, THROWN, CROSSBOW },
	},
	PRIEST = {
		armor = { CLOTH }, relics = {}, weapons = { MACE, STAFF, DAGGER, WAND },
	},
	SHAMAN = {
		armor = { CLOTH, LEATHER, MAIL }, shields = true, relics = { TOTEM },
		weapons = { AXE, AXE2, MACE, MACE2, STAFF, FIST, DAGGER },
	},
	MAGE = {
		armor = { CLOTH }, relics = {}, weapons = { SWORD, STAFF, DAGGER, WAND },
	},
	WARLOCK = {
		armor = { CLOTH }, relics = {}, weapons = { SWORD, STAFF, DAGGER, WAND },
	},
	DRUID = {
		armor = { CLOTH, LEATHER }, relics = { IDOL }, weapons = { MACE, MACE2, POLEARM, STAFF, FIST, DAGGER },
	},
}
