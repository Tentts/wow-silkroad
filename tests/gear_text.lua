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

-- What each language writes: a stamina and an attack power line, the warrior
-- and mage classes (men, women), and an item's name with a suffix.
local TEXTS = {
	enUS = { "+7 Stamina", "Equip: Increases attack power by 20.", { "Warrior", "Warrior" }, { "Mage", "Mage" }, "Blade of Test" },
	deDE = { "+7 Ausdauer", "Anlegen: Erhöht die Angriffskraft um 20.", { "Krieger", "Kriegerin" }, { "Magier", "Magierin" }, "Blade of Test" },
	esES = { "+7 p. de aguante", nil, { "Guerrero", "Guerrera" }, { "Mago", "Maga" }, "Blade of Test" },
	esMX = { "+7 p. de aguante", nil, { "Guerrero", "Guerrera" }, { "Mago", "Maga" }, "Blade of Test" },
	frFR = { "+7 Endurance", nil, { "Guerrier", "Guerrière" }, { "Mage", "Mage" }, "Blade of Test" },
	koKR = { "체력 +7", "착용 효과: 전투력이 20만큼 증가합니다.", { "전사", "전사" }, { "마법사", "마법사" }, "of Test Blade" },
	ptBR = { "+7 de Vigor", nil, { "Guerreiro", "Guerreira" }, { "Mago", "Maga" }, "Blade of Test" },
	ruRU = { "+7 к выносливости", nil, { "Воин", "Воин" }, { "Маг", "Маг" }, "Blade of Test" },
	zhCN = { "+7 耐力", nil, { "战士", "战士" }, { "法师", "法师" }, "of TestBlade" },
	zhTW = { "+7耐力", nil, { "戰士", "戰士" }, { "法師", "法師" }, "of TestBlade" },
}
local STATS = {
	STRENGTH = "strength", AGILITY = "agility", STAMINA = "stamina", INTELLECT = "intellect", SPIRIT = "spirit",
	ATTACK_POWER = "attackPower", RANGED_ATTACK_POWER = "rangedAttackPower", FERAL_ATTACK_POWER = "feralAttackPower",
	CRIT_RATING = "crit", CRIT_RANGED_RATING = "rangedCrit", CRIT_SPELL_RATING = "spellCrit",
	HIT_RATING = "hit", HIT_RANGED_RATING = "rangedHit", HIT_SPELL_RATING = "spellHit", HASTE_RATING = "haste",
	SPELL_POWER = "spellPower", SPELL_DAMAGE_DONE = "spellDamage", SPELL_HEALING_DONE = "healing",
	ARCANE_DAMAGE_DONE = "arcaneDamage", FIRE_DAMAGE_DONE = "fireDamage", FROST_DAMAGE_DONE = "frostDamage",
	NATURE_DAMAGE_DONE = "natureDamage", SHADOW_DAMAGE_DONE = "shadowDamage", HOLY_DAMAGE_DONE = "holyDamage",
	MANA_REGENERATION = "manaRegen", DEFENSE_SKILL_RATING = "defense", DODGE_RATING = "dodge", PARRY_RATING = "parry",
	BLOCK_RATING = "block", BLOCK_VALUE = "blockValue", EXTRA_ARMOR = "bonusArmor",
}
local stamina, attackPower, warrior, mage, fullName = unpack(TEXTS[M.locale], 1, 5)

-- Suffix stats.
local SWORD, BONUS = 15259, 12728
M.items[SWORD] = { name = "Blade", icon = 1, quality = 2, sellPrice = 1 }
M.localizedItemNames[SWORD] = "Blade"
M.itemClasses[SWORD] = 2
M.gear[SWORD] = { slot = 13, classID = 2, subclassID = 7, level = 1, itemLevel = 10, stats = {} }
M.suffixes[1] = { name = "of Test", lines = {}, bonus = BONUS }
local function Read(...)
	M.suffixes[1].lines = { ... }
	return SR.Game.ReadGearLink(M.VariantLink(SWORD, 1)).stats
end
check(Read(stamina).stamina == 7, "stamina, as written in the game")
check(Read("|cff1eff00" .. stamina .. "|r").stamina == 7, "a coloured line")
check(Read((stamina:gsub("%+", "-"))).stamina == -7, "a stat taken away")
check(Read(stamina, (stamina:gsub("7", "3"))).stamina == 7, "an enchantment's line doesn't replace the item's")
check(next(Read(stamina .. " x", "x " .. stamina)) == nil, "a longer sentence isn't a stat")
if attackPower then
	check(Read(attackPower).attackPower == 20, "attack power, as written in the game")
end
local lines, value = {}, 0
for key, stat in pairs(STATS) do
	value = value + 1
	local text = _G["ITEM_MOD_" .. key]:gsub("%%c", "+"):gsub("%%s", value)
	lines[value] = value % 2 == 0 and ITEM_SPELL_TRIGGER_ONEQUIP .. " " .. text or text
	STATS[key] = { stat = stat, value = value }
	check(Read("+9 " .. _G["ITEM_MOD_" .. key .. "_SHORT"])[stat] == 9 or M.locale == "deDE" and stat == "blockValue",
		key .. " by its short name")
end
local stats = Read(unpack(lines))
for key, expected in pairs(STATS) do
	check(stats[expected.stat] == expected.value, key .. " from Blizzard's string: " .. tostring(stats[expected.stat]))
end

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
