-- Reading gear tooltips on a client of each of the game's languages, with
-- Blizzard's own strings for it (smoke_test.py puts them in the globals).
local M, SR = MOCK, SilkRoad
local checks = 0
local function check(condition, message)
	checks = checks + 1
	if not condition then
		error(M.locale .. ": " .. message, 2)
	end
end

M.FireEvent("ADDON_LOADED", "SilkRoad")
M.FireEvent("PLAYER_LOGIN")

-- What each language writes: a stamina line, the warrior and mage classes (men,
-- women), and an item's name with a suffix.
local TEXTS = {
	enUS = { "+7 Stamina", { "Warrior", "Warrior" }, { "Mage", "Mage" }, "Blade of Test" },
	deDE = { "+7 Ausdauer", { "Krieger", "Kriegerin" }, { "Magier", "Magierin" }, "Blade of Test" },
	esES = { "+7 p. de aguante", { "Guerrero", "Guerrera" }, { "Mago", "Maga" }, "Blade of Test" },
	esMX = { "+7 p. de aguante", { "Guerrero", "Guerrera" }, { "Mago", "Maga" }, "Blade of Test" },
	frFR = { "+7 Endurance", { "Guerrier", "Guerrière" }, { "Mage", "Mage" }, "Blade of Test" },
	koKR = { "체력 +7", { "전사", "전사" }, { "마법사", "마법사" }, "of Test Blade" },
	ptBR = { "+7 de Vigor", { "Guerreiro", "Guerreira" }, { "Mago", "Maga" }, "Blade of Test" },
	ruRU = { "+7 к выносливости", { "Воин", "Воин" }, { "Маг", "Маг" }, "Blade of Test" },
	zhCN = { "+7 耐力", { "战士", "战士" }, { "法师", "法师" }, "of TestBlade" },
	zhTW = { "+7耐力", { "戰士", "戰士" }, { "法師", "法師" }, "of TestBlade" },
}
local stamina, warrior, mage, fullName = unpack(TEXTS[M.locale])

-- Suffix stats: the game's numbers, whatever the tooltip says.
local SWORD, BONUS = 15259, 12728
M.items[SWORD] = { name = "Blade", icon = 1, quality = 2, sellPrice = 1 }
M.localizedItemNames[SWORD] = "Blade"
M.itemClasses[SWORD] = 2
M.gear[SWORD] = { slot = 13, classID = 2, subclassID = 7, level = 1, itemLevel = 10,
	stats = { ITEM_MOD_STAMINA_SHORT = 2 } }
M.suffixes[1] = { name = "of Test", lines = { stamina }, bonus = BONUS,
	stats = { ITEM_MOD_STAMINA_SHORT = 5, ITEM_MOD_ATTACK_POWER_SHORT = 32 } }
local stats = SR.Game.ReadGearLink(M.VariantLink(SWORD, 1)).stats
check(stats.stamina == 7 and stats.attackPower == 32, "a variant's own stats")
check(SR.Game.ReadGear(SWORD).stats.stamina == 2, "the plain item's, without the suffix")

-- Class lists.
local function Allowed(...)
	M.gear[SWORD].classes = table.concat({ ... })
	return SR.Game.ReadGear(SWORD).allowed
end
for sex = 1, 2 do
	M.classNames[sex == 2] = { WARRIOR = warrior[sex], MAGE = mage[sex] }
end
for sex = 1, 2 do
	M.className = warrior[sex]
	for _, separator in ipairs({ LIST_DELIMITER, PLAYER_LIST_DELIMITER, ", ", "，", "、" }) do
		check(Allowed(mage[1], separator, warrior[1]), "the last of several classes, after " .. separator)
		check(Allowed(warrior[1], separator, mage[1]), "the first of several classes, before " .. separator)
		check(Allowed(mage[2], separator, warrior[2]), "women's class names, after " .. separator)
		check(not Allowed(mage[1], separator, mage[2]), "other classes only")
	end
	check(Allowed("|cffc79c6e", warrior[1], "|r"), "one class, coloured")
	check(not Allowed(mage[1]), "one other class")
end
M.gear[SWORD].classes = nil

-- Suffix names: found, and remembered, wherever the language puts the suffix.
local order = ITEM_SUFFIX_TEMPLATE:find("%2$s", 1, true) == 1
M.suffixFormat = function(name, suffix)
	local text = ITEM_SUFFIX_TEMPLATE:gsub("%%%d%$s", "%%s")
	return order and text:format(suffix, name) or text:format(name, suffix)
end
check(M.suffixFormat("Blade", "of Test") == fullName, "the mock names variants as the game does")
local asked = 0
local getName = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(item)
	asked = asked + 1
	return getName(item)
end
check(SR.Game.GetSuffixesByName(SWORD, fullName)[1] == BONUS, "the suffix in a variant's name")
check(asked > 2, "the first time, from the client's names")
asked = 0
check(SR.Game.GetSuffixesByName(SWORD, fullName)[1] == BONUS and asked == 1, "remembered the next time")
M.items[SWORD + 1] = { name = "Kutlass", icon = 1, quality = 2, sellPrice = 1 }
M.localizedItemNames[SWORD + 1] = "Kutlass"
asked = 0
check(SR.Game.GetSuffixesByName(SWORD + 1, M.suffixFormat("Kutlass", "of Test"))[1] == BONUS and asked == 1, "and for other items")
C_Item.GetItemNameByID = getName

return checks
