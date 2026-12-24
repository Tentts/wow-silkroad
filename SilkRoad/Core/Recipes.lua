--[[ SilkRoad - Core/Recipes.lua
	Every recipe of every profession, learned or not.

	Recipes come from the generated game data (Data/<Flavor>/Recipes.lua).
	Opening a profession window adds what only the game knows: which of the
	recipes this character has learned, any recipe missing from the generated
	data (saved in SilkRoadDB.recipes), and materials Blizzard changed since
	(saved in SilkRoadDB.recipeReagents).

	A recipe is a table:
	  id, skillLine, name, product (itemID or nil for enchants), quantity,
	  learn (skill needed to learn it), learnExact (false = approximate:
	  trainer recipes, whose requirement isn't in the client data),
	  yellow, gray (skill-up colour thresholds), auto (learned with the
	  profession), recipeItem (itemID that teaches it, if any),
	  reagents = { { itemID, count }, ... }

	Evaluate(recipe) prices one craft: cost (buying the reagents), rawCost
	(crafting every intermediate yourself from raw materials, see
	Breakdown), sale prices and profits.

	Fires RECIPES_UPDATED when a profession window has been read.
]]
local _, SR = ...
local Util = SR.Util

local Recipes = SR:NewComponent("Recipes")

local decoded = {} -- [recipeID] = recipe
local bySkill = {} -- [skillLine] = { recipe, ... } (generated data only)
local producers -- [itemID] = { recipe, ... } that make it, built on first use
local users -- [itemID] = { recipe, ... } that use it as a reagent, built on first use

local function StaticData()
	return SR.StaticData or { professions = {}, recipes = {}, items = {} }
end

-- [recipeID] = the lowest skill a levelling guide crafts it at, built on first use.
local guideLearn

-- The client data has no learn level for trainer recipes, so the generator
-- puts the yellow level, which is often too high. A guide that crafts the
-- recipe earlier (SR.GuideRoutes) shows it can be learned by then.
local function LearnLevel(id, row)
	local learn = row[5]
	if row[8] % 2 == 1 then
		return learn -- exact
	end
	if not guideLearn then
		guideLearn = {}
		for _, route in pairs(SR.GuideRoutes or {}) do
			for _, data in ipairs(route) do
				for i = 3, #data, 2 do
					guideLearn[data[i]] = math.min(guideLearn[data[i]] or data[1], data[1])
				end
			end
		end
	end
	return math.min(learn, guideLearn[id] or learn)
end

-- The materials in the generated data.
local function DataReagents(row)
	local reagents = {}
	local list = row[10]
	for i = 1, #list, 2 do
		reagents[#reagents + 1] = { itemID = list[i], count = list[i + 1] }
	end
	return reagents
end

-- The client build the generated data comes from: 71619 of "1.60.1.71619".
local function DataBuild()
	return tonumber((StaticData().build or ""):match("(%d+)$")) or 0
end

-- The materials the game showed for a recipe, when they differ from the
-- generated data's; nil otherwise.
local function CorrectedReagents(id)
	local saved = SR.DB.global.recipeReagents[id]
	return saved and saved.reagents
end

local function Decode(id, row)
	-- The generated names are English; other clients get the game's own.
	local name = row[2]
	if SR.locale ~= "enUS" then
		name = SR.Game.GetRecipeName(id) or name
	end
	return {
		id = id, skillLine = row[1], name = name, product = row[3] or nil, quantity = row[4],
		learn = LearnLevel(id, row), yellow = row[6], gray = row[7],
		learnExact = row[8] % 2 == 1, auto = math.floor(row[8] / 2) % 2 == 1,
		recipeItem = row[9] or nil, reagents = CorrectedReagents(id) or DataReagents(row), requires = row[11],
	}
end

-- Recipes read from a profession window that the generated data lacks.
local function DecodeLive(id, saved)
	local quantityMin = saved.quantityMin or 1
	return {
		id = id, skillLine = saved.skillLineID, name = saved.name, product = saved.outputItemID,
		quantity = (quantityMin + (saved.quantityMax or quantityMin)) / 2, icon = saved.icon,
		reagents = saved.reagents or {}, live = true,
	}
end

function Recipes:GetRecipe(id)
	local recipe = decoded[id]
	if not recipe then
		local row = StaticData().recipes[id]
		local saved = SR.DB.global.recipes[id]
		recipe = (row and Decode(id, row)) or (saved and DecodeLive(id, saved))
		decoded[id] = recipe
	end
	return recipe
end

function Recipes:GetRecipes(skillLine)
	local list = bySkill[skillLine]
	if not list then
		list = {}
		for id, row in pairs(StaticData().recipes) do
			if row[1] == skillLine then
				list[#list + 1] = self:GetRecipe(id)
			end
		end
		bySkill[skillLine] = list
	end
	local result = { unpack(list) }
	for id, saved in pairs(SR.DB.global.recipes) do
		if saved.skillLineID == skillLine and not StaticData().recipes[id] then
			result[#result + 1] = self:GetRecipe(id)
		end
	end
	return result
end

function Recipes:CountAll()
	local count = Util.CountKeys(StaticData().recipes)
	for id in pairs(SR.DB.global.recipes) do
		if not StaticData().recipes[id] then -- else the data has caught up with it
			count = count + 1
		end
	end
	return count
end

---------------------------------------------------------------------------
-- Professions and the character's knowledge
---------------------------------------------------------------------------

-- Every profession with recipes, with this character's skill when learned:
-- { id, name, icon, kind, learned, rank, maxRank }
function Recipes:GetProfessions()
	local mine = {}
	for _, profession in ipairs(SR.Game.GetPlayerProfessions()) do
		mine[profession.skillLine or -1] = profession
		mine[profession.name] = profession
	end
	local list = {}
	for _, profession in ipairs(StaticData().professions) do
		local learned = mine[profession.id] or mine[profession.name]
		local name = profession.name
		if SR.locale ~= "enUS" then
			name = (learned and learned.name) or SR.Game.GetProfessionName(profession.id) or name
		end
		list[#list + 1] = {
			id = profession.id, name = name, icon = profession.icon, kind = profession.kind,
			learned = learned ~= nil, rank = learned and learned.rank, maxRank = learned and learned.maxRank,
		}
	end
	return list
end

-- true / false once SilkRoad knows the character's recipes for that
-- profession (from the spellbook or a profession window); nil before that.
function Recipes:IsKnown(recipe)
	if SR.DB.char.knownRecipes[recipe.id] then
		return true
	end
	if SR.DB.char.scannedProfessions[recipe.skillLine] then
		return false
	end
	return nil
end

---------------------------------------------------------------------------
-- Specializations (Armorsmith, Gnomish Engineer, Tribal Leatherworking...)
---------------------------------------------------------------------------

-- The specializations a profession offers (SR.ContentData), each with its
-- name in the client's language. Empty for the others.
function Recipes:GetSpecializations(skillLine)
	local data = SR.ContentData and SR.ContentData.specializations
	local list = data and data[skillLine] or {}
	for _, spec in ipairs(list) do
		spec.displayName = spec.displayName or SR.Game.GetSpellName(spec.spell) or spec.name
	end
	return list
end

-- The specialization to plan with: the one chosen on the Leveling Guide,
-- else the one the character has; nil for none.
function Recipes:GetSpecialization(skillLine)
	local chosen = SR.DB.char.specializations[skillLine]
	for _, spec in ipairs(self:GetSpecializations(skillLine)) do
		if spec.key == chosen or (chosen == nil and SR.Game.IsSpellKnown(spec.spell)) then
			return spec
		end
	end
end

-- key: a specialization's key, "none", or nil to follow the character's own.
function Recipes:SetSpecialization(skillLine, key)
	SR.DB.char.specializations[skillLine] = key
end

-- Whether a plan with this specialization (its spell, or nil) may use the
-- recipe: recipes needing a specialization only with that one, one the
-- character has, or once learned.
function Recipes:SpecializationAllows(recipe, specSpell)
	local requires = recipe.requires
	return not requires or requires == specSpell or self:IsKnown(recipe) == true
		or SR.Game.IsSpellKnown(requires) == true
end

function Recipes:HasRead(skillLine)
	return SR.DB.char.scannedProfessions[skillLine] ~= nil
end

function Recipes:CountKnown()
	return Util.CountKeys(SR.DB.char.knownRecipes)
end

-- Profession of a recipe ID: from the game data, from recipes saved earlier,
-- or by asking the game.
local function RecipeSkillLine(recipeID)
	local row = StaticData().recipes[recipeID]
	if row then
		return row[1]
	end
	local saved = SR.DB.global.recipes[recipeID]
	if saved and saved.skillLineID then
		return saved.skillLineID
	end
	local profession = SR.Game.GetRecipeProfession(recipeID)
	return profession and profession.id
end

-- Saves a recipe the game data lacks, from the open profession window.
local function SaveLiveRecipe(recipeID, skillLine)
	local schematic = SR.Game.ReadRecipeSchematic(recipeID)
	if schematic and #schematic.reagents > 0 and skillLine then
		producers, users = nil, nil -- the new recipe may make or use something
		SR.DB.global.recipes[recipeID] = {
			recipeID = recipeID, name = schematic.name, icon = schematic.icon,
			skillLineID = skillLine, outputItemID = schematic.product,
			quantityMin = schematic.quantityMin, quantityMax = schematic.quantityMax,
			reagents = schematic.reagents,
		}
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Materials changed by Blizzard since the data was generated
---------------------------------------------------------------------------

local CHECKS_PER_FRAME = 25
local checked = {}    -- [recipeID] = true, compared with the game this session
local checkQueue = {} -- recipe IDs waiting
local checking = false

-- Whether two material lists are the same, in any order.
local function SameReagents(a, b)
	local counts = {}
	for _, reagent in ipairs(a) do
		counts[reagent.itemID] = (counts[reagent.itemID] or 0) + reagent.count
	end
	for _, reagent in ipairs(b) do
		counts[reagent.itemID] = (counts[reagent.itemID] or 0) - reagent.count
	end
	for _, difference in pairs(counts) do
		if difference ~= 0 then
			return false
		end
	end
	return true
end

-- Compares one recipe with the game. Returns whether its materials changed.
local function CheckReagents(id)
	local recipe = Recipes:GetRecipe(id)
	local schematic = recipe and SR.Game.ReadRecipeSchematic(id)
	if not schematic or not schematic.exact then
		return false -- not loaded yet: asked again the next time the window is read
	end
	checked[id] = true
	if SameReagents(recipe.reagents, schematic.reagents) then
		return false
	end
	local row, saved = StaticData().recipes[id], SR.DB.global.recipes[id]
	if row then
		local corrections = SR.DB.global.recipeReagents
		if SameReagents(DataReagents(row), schematic.reagents) then
			corrections[id] = nil
		else
			corrections[id] = { build = SR.Game.GetClientBuild() or DataBuild(), reagents = schematic.reagents }
		end
	elseif saved then
		saved.reagents = schematic.reagents
	end
	recipe.reagents = schematic.reagents
	return true
end

-- Compares recipes with the game, some per frame (a profession can list
-- hundreds), each once per session. Fires RECIPES_UPDATED if any changed.
function Recipes:CheckReagents(ids)
	for id in pairs(ids) do
		if not checked[id] then
			checkQueue[#checkQueue + 1] = id
		end
	end
	if checking or #checkQueue == 0 then
		return
	end
	checking = true
	local changed = 0
	local function Step()
		for _ = 1, math.min(CHECKS_PER_FRAME, #checkQueue) do
			local id = table.remove(checkQueue)
			if not checked[id] and CheckReagents(id) then
				changed = changed + 1
			end
		end
		if #checkQueue > 0 then
			C_Timer.After(0, Step)
			return
		end
		checking = false
		if changed > 0 then
			producers, users = nil, nil
			SR:Debug("Recipes with changed materials:", changed)
			SR:Fire("RECIPES_UPDATED")
		end
	end
	C_Timer.After(0, Step)
end

-- Records which of the listed recipes the character has learned. Which
-- profession the window shows doesn't matter: each recipe ID belongs to one
-- profession, and every profession seen this way counts as read.
function Recipes:ReadProfessionWindow()
	local learned, favoritesOrReason, colors = SR.Game.ReadOpenProfession()
	if not learned then
		SR:Debug("Profession window not read:", favoritesOrReason)
		return
	end
	self:RecordColors(colors or {})
	-- The window's favorites (stars set in Blizzard's professions window).
	local favorites = SR.DB.global.favoriteRecipes
	for recipeID in pairs(learned) do
		favorites[recipeID] = favoritesOrReason[recipeID] or (not learned[recipeID] and favorites[recipeID]) or nil
	end
	local known, read = SR.DB.char.knownRecipes, SR.DB.char.scannedProfessions
	local professions, added, now = {}, 0, time()
	for recipeID, isLearned in pairs(learned) do
		known[recipeID] = isLearned or nil
		local skillLine = RecipeSkillLine(recipeID)
		if skillLine then
			professions[skillLine] = (professions[skillLine] or 0) + 1
			read[skillLine] = now
		end
		if not StaticData().recipes[recipeID] and not SR.DB.global.recipes[recipeID] and SaveLiveRecipe(recipeID, skillLine) then
			added = added + 1
		end
	end
	if SR.DB.settings.debug then
		local parts = {}
		for skillLine, count in pairs(professions) do
			parts[#parts + 1] = skillLine .. "=" .. count
		end
		SR:Debug("Read profession window:", Util.CountKeys(learned), "recipes, professions:", table.concat(parts, " "), "new:", added)
	end
	SR:Fire("RECIPES_UPDATED")
	self:CheckReagents(learned)
end

-- Asks the spellbook which recipes of the character's professions are
-- learned, so no profession window has to be opened (works in Forever).
-- Only trusted for a profession when the spellbook knows at least one of
-- its recipes, in case the game ever stops answering for recipes; the
-- profession window then still fills in.
function Recipes:ReadSpellbook()
	local known, read, now = SR.DB.char.knownRecipes, SR.DB.char.scannedProfessions, time()
	local changed = false
	for _, profession in ipairs(self:GetProfessions()) do
		if profession.learned then
			local found = {}
			for _, recipe in ipairs(self:GetRecipes(profession.id)) do
				if SR.Game.IsRecipeKnown(recipe.id) then
					found[#found + 1] = recipe.id
				end
			end
			SR:Debug("Spellbook:", profession.name, #found, "known recipes")
			if #found > 0 then
				for _, recipeID in ipairs(found) do
					changed = changed or not known[recipeID]
					known[recipeID] = true
				end
				changed = changed or read[profession.id] == nil
				read[profession.id] = read[profession.id] or now
			end
		end
	end
	if changed then
		SR:Fire("RECIPES_UPDATED")
	end
end

---------------------------------------------------------------------------
-- Tracking (the game's objective tracker)
---------------------------------------------------------------------------

local TRACK_CHECK_DELAY = 1

function Recipes:IsTracked(recipe)
	return SR.Game.IsRecipeTracked(recipe.id)
end

-- Tracks or stops tracking a recipe. The game may refuse some recipes
-- (ones the character can't craft, for instance); a moment later SilkRoad
-- checks and says so.
function Recipes:SetTracked(recipe, tracked)
	SR.Game.SetRecipeTracked(recipe.id, tracked)
	C_Timer.After(TRACK_CHECK_DELAY, function()
		if SR.Game.IsRecipeTracked(recipe.id) ~= (tracked and true or false) then
			SR:Print(SR.L["The game didn't track %s; it may only track recipes this character can craft."]:format(recipe.name or "?"))
		end
		SR:Fire("RECIPES_UPDATED")
	end)
end

-- Forgets recipes of professions the character no longer has, so they
-- don't count as known (or as read) after dropping a profession.
function Recipes:ForgetDroppedProfessions()
	local mine = {}
	for _, profession in ipairs(self:GetProfessions()) do
		if profession.learned then
			mine[profession.id] = true
		end
	end
	local read, known = SR.DB.char.scannedProfessions, SR.DB.char.knownRecipes
	for skillLine in pairs(read) do
		if not mine[skillLine] then
			read[skillLine] = nil
			SR:Debug("Forgetting recipes of a dropped profession:", skillLine)
		end
	end
	for recipeID in pairs(known) do
		local skillLine = RecipeSkillLine(recipeID)
		if skillLine and not mine[skillLine] then
			known[recipeID] = nil
		end
	end
	self:ForgetDroppedRoutes()
end

-- Forgets the kept route and swaps of a profession the character dropped, even
-- when it was learned again since: skill never goes down otherwise. Routes of
-- professions never learned stay, since the guide plans those too.
function Recipes:ForgetDroppedRoutes()
	local mine, any = {}, false
	for _, profession in ipairs(self:GetProfessions()) do
		if profession.learned then
			mine[profession.id], any = profession.rank or 0, true
		end
	end
	if not any then
		return -- the game may not have loaded them yet
	end
	local routes = SR.DB.char.guideRoutes
	for skillLine, saved in pairs(routes) do
		local rank = mine[skillLine]
		if saved.skill and (not rank or rank < saved.skill) then
			routes[skillLine] = nil
		elseif rank then
			saved.skill = rank
		end
	end
end

-- Drops saved materials older than the generated data, which has caught up.
function Recipes:OnInitialize()
	local corrections, build = SR.DB.global.recipeReagents, DataBuild()
	for id, saved in pairs(corrections) do
		if (saved.build or 0) < build then
			corrections[id] = nil
		end
	end
	decoded, bySkill, producers, users = {}, {}, nil, nil
end

function Recipes:OnEnable()
	self:ForgetDroppedProfessions()
	local read = Util.Debounce(0.5, function()
		self:ReadProfessionWindow()
	end)
	for _, event in ipairs(SR.Game.events.professionChanged) do
		SR:RegisterEvent(event, read)
	end
	for _, event in ipairs(SR.Game.events.trackedRecipesChanged) do
		SR:RegisterEvent(event, function()
			SR:Fire("RECIPES_UPDATED")
		end)
	end
	-- A star set or cleared in Blizzard's professions window.
	for _, event in ipairs(SR.Game.events.favoritesChanged) do
		SR:RegisterEvent(event, function(_, isFavorite, recipeID)
			if type(recipeID) == "number" then
				SR.DB.global.favoriteRecipes[recipeID] = isFavorite and true or nil
				SR:Fire("RECIPES_UPDATED")
			end
		end)
	end
	local readSpellbook = Util.Debounce(1, function()
		self:ReadSpellbook()
		self:ForgetDroppedRoutes()
		SR:Fire("SKILL_CHANGED") -- profession skill may have gone up
	end)
	for _, event in ipairs(SR.Game.events.spellsChanged) do
		SR:RegisterEvent(event, readSpellbook)
	end
	readSpellbook()
end

---------------------------------------------------------------------------
-- Costs and profit
---------------------------------------------------------------------------

--[[ Prices one craft:
	cost         cheapest materials (vendor or auction house, per reagent);
	             nil when some reagent has no price (partialCost has the rest).
	             Soulbound reagents nobody sells (Skin of Shadow) count as 0:
	             the player gets them themselves, so the cost is the gold spent
	             and bound = true says it leaves them out (rawBound for rawCost)
	auctionPrice lowest auction buyout of the result, times the quantity made
	auctionNet   the same after the auction house cut
	vendorPrice  what a vendor pays for the result, times the quantity made
	auctionProfit auctionNet minus cost (nil without an auction price or a full cost)
	vendorProfit  vendorPrice minus cost
	profit       the better of the two
	bestSale     "auction" | "vendor": where the result earns more
	reagents     { { itemID, count, unitCost, source = "vendor"|"auction"|"bound"|nil }, ... }
]]
---------------------------------------------------------------------------
-- Favorites
--
-- The game's own profession favorites (the star in Blizzard's professions
-- window) for learned recipes, kept in step both ways: starring a recipe in
-- SilkRoad stars it in the game, and stars set in the game show in
-- SilkRoad. Blizzard only allows learned recipes, so SilkRoad remembers
-- favorites of recipes not learned yet itself (SilkRoadDB.favoriteRecipes,
-- which also mirrors the game's, for when it can't be asked).
---------------------------------------------------------------------------

Recipes.FAVORITE_ICON = "|A:auctionhouse-icon-favorite:12:12|a"
-- Marks a cost that leaves out soulbound materials (see Evaluate).
Recipes.BOUND_ICON = "|A:LFG-lock:12:12|a"

function Recipes:IsFavorite(recipe)
	if SR.DB.global.favoriteRecipes[recipe.id] then
		return true
	end
	return self:IsKnown(recipe) == true and SR.Game.IsRecipeFavorite(recipe.id) == true
end

function Recipes:SetFavorite(recipe, favorite)
	SR.DB.global.favoriteRecipes[recipe.id] = favorite and true or nil
	if self:IsKnown(recipe) == true then
		SR.Game.SetRecipeFavorite(recipe.id, favorite)
	end
	SR:Fire("RECIPES_UPDATED")
end

---------------------------------------------------------------------------
-- Recipes that use an item
---------------------------------------------------------------------------

-- Every recipe that needs the item as a reagent.
function Recipes:GetRecipesUsing(itemID)
	if not users then
		users = {}
		local function Add(recipe)
			for _, reagent in ipairs(recipe and recipe.reagents or {}) do
				local list = users[reagent.itemID]
				if not list then
					list = {}
					users[reagent.itemID] = list
				end
				if list[#list] ~= recipe then -- a recipe listing the item twice counts once
					list[#list + 1] = recipe
				end
			end
		end
		for id in pairs(StaticData().recipes) do
			Add(self:GetRecipe(id))
		end
		for id in pairs(SR.DB.global.recipes) do
			if not StaticData().recipes[id] then
				Add(self:GetRecipe(id))
			end
		end
	end
	return users[itemID] or {}
end

---------------------------------------------------------------------------
-- Skill-up colours seen in the game
--
-- The game data gives each recipe a yellow and a grey skill (green halfway
-- between), but trainer recipes have no learn level and Forever retuned
-- some. The professions window shows each recipe's colour at the current
-- skill, which proves where its thresholds are:
--   orange at s: yellow > s          yellow at s: yellow <= s < green
--   green at s:  green <= s < grey   grey at s:   grey <= s
-- Those bounds are kept per recipe (SilkRoadDB.recipeColors) and correct
-- the game data's thresholds, so plans follow what the window shows.
---------------------------------------------------------------------------

local DIFFICULTY = { orange = 0, yellow = 1, green = 2, grey = 3 }

local function Raise(bounds, key, value)
	if not bounds[key] or value > bounds[key] then
		bounds[key] = value
	end
end

local function Lower(bounds, key, value)
	if not bounds[key] or value < bounds[key] then
		bounds[key] = value
	end
end

-- colors = { [recipeID] = { difficulty, skillUps } } read at the current skill.
function Recipes:RecordColors(colors)
	local store = SR.DB.global.recipeColors
	local ranks = {}
	for _, profession in ipairs(self:GetProfessions()) do
		ranks[profession.id] = profession.learned and profession.rank or nil
	end
	for recipeID, color in pairs(colors) do
		local recipe = self:GetRecipe(recipeID)
		local skill = recipe and ranks[recipe.skillLine]
		if skill and skill > 0 then
			local bounds = store[recipeID] or {}
			local difficulty = color.difficulty
			if difficulty == DIFFICULTY.orange then
				Raise(bounds, "yellowMin", skill + 1)
				if color.skillUps and color.skillUps > 1 then
					bounds.skillUps = color.skillUps
				end
			elseif difficulty == DIFFICULTY.yellow then
				Lower(bounds, "yellowMax", skill)
				Raise(bounds, "greenMin", skill + 1)
			elseif difficulty == DIFFICULTY.green then
				Lower(bounds, "greenMax", skill)
				Raise(bounds, "grayMin", skill + 1)
			elseif difficulty == DIFFICULTY.grey then
				Lower(bounds, "grayMax", skill)
			end
			store[recipeID] = bounds
		end
	end
end

local function Clamp(value, low, high)
	if low and value < low then
		value = low
	end
	if high and value > high then
		value = high
	end
	return value
end

-- The skill from which a recipe is green: halfway from yellow to grey, rounded
-- down, as the game does.
local function GreenFrom(yellow, gray)
	return math.floor((yellow + gray) / 2)
end

function Recipes:GetGreenLevel(recipe)
	local yellow, gray = self:GetSkillLevels(recipe)
	return yellow and GreenFrom(yellow, gray)
end

-- The skills where a recipe turns yellow and grey, from the game data
-- corrected by the colours seen in the game, and the points one skill-up
-- gives (1 unless the game said more). nil when the recipe has no levels.
function Recipes:GetSkillLevels(recipe)
	local yellow, gray = recipe.yellow, recipe.gray
	if not yellow or not gray then
		return nil
	end
	local bounds = SR.DB.global.recipeColors[recipe.id]
	if not bounds then
		return yellow, gray, 1
	end
	yellow = Clamp(yellow, bounds.yellowMin, bounds.yellowMax)
	gray = Clamp(math.max(gray, yellow + 1), bounds.grayMin, bounds.grayMax)
	-- Green starts halfway between yellow and grey: move grey to match.
	local green = GreenFrom(yellow, gray)
	if bounds.greenMax and green > bounds.greenMax then
		gray = 2 * bounds.greenMax - yellow
	elseif bounds.greenMin and green < bounds.greenMin then
		gray = 2 * bounds.greenMin - yellow
	end
	gray = Clamp(math.max(gray, yellow + 1), bounds.grayMin, bounds.grayMax)
	return yellow, gray, bounds.skillUps or 1
end

---------------------------------------------------------------------------
-- Raw materials: crafting every step yourself
---------------------------------------------------------------------------

local MAX_BREAKDOWN_DEPTH = 6

-- Recipes that make an item.
function Recipes:GetProducers(itemID)
	if not producers then
		producers = {}
		local function Add(recipe)
			if recipe and recipe.product then
				producers[recipe.product] = producers[recipe.product] or {}
				table.insert(producers[recipe.product], recipe)
			end
		end
		for id in pairs(StaticData().recipes) do
			Add(self:GetRecipe(id))
		end
		for id in pairs(SR.DB.global.recipes) do
			if not StaticData().recipes[id] then
				Add(self:GetRecipe(id))
			end
		end
	end
	return producers[itemID] or {}
end

-- The recipe to make a reagent with when crafting every step of a recipe
-- of `skillLine`: one of the same profession, or one of another profession
-- this character knows (an alchemist leatherworker brews their own
-- elixirs). Known recipes first, then the lowest skill. nil = buy it.
function Recipes:GetBreakdownProducer(itemID, skillLine)
	local best, bestKnown
	for _, recipe in ipairs(self:GetProducers(itemID)) do
		local known = self:IsKnown(recipe) and true or false
		if recipe.skillLine == skillLine or known then
			if not best or (known and not bestKnown)
				or (known == bestKnown and (recipe.learn or 0) < (best.learn or 0)) then
				best, bestKnown = recipe, known
			end
		end
	end
	return best
end

-- Whether everything a producer needs can be bought or crafted, so that
-- crafting the item is possible from priced materials.
function Recipes:CanSourceMaterials(producer, skillLine, depth, visiting)
	for _, reagent in ipairs(producer.reagents) do
		if not SR.Prices:GetAcquireCost(reagent.itemID) then
			local deeper = depth < MAX_BREAKDOWN_DEPTH and self:GetBreakdownProducer(reagent.itemID, skillLine)
			if not deeper or visiting[deeper.id] then
				return false
			end
			visiting[deeper.id] = true
			local ok = self:CanSourceMaterials(deeper, skillLine, depth + 1, visiting)
			visiting[deeper.id] = nil
			if not ok then
				return false
			end
		end
	end
	return true
end

-- Breaks a recipe down to raw materials: every reagent another recipe
-- makes (see GetBreakdownProducer) is crafted instead of bought. A reagent
-- that has a price itself is bought when its own materials can't be (Light
-- Leather from Ruined Leather Scraps nobody sells).
--   crafts  how many times the recipe is made (default 1)
--   exact   true: fractional amounts, for prices; otherwise whole crafts
-- Returns raw = { { itemID, count }, ... } and steps = { { recipe, crafts }, ... }
-- (the intermediate crafts, deepest first). steps is empty when nothing
-- can be broken down.
function Recipes:Breakdown(recipe, crafts, exact)
	local raw, rawIndex, steps, stepIndex = {}, {}, {}, {}
	local visiting = { [recipe.id] = true }
	local function AddRaw(itemID, count)
		local entry = rawIndex[itemID]
		if not entry then
			entry = { itemID = itemID, count = 0 }
			rawIndex[itemID] = entry
			raw[#raw + 1] = entry
		end
		entry.count = entry.count + count
	end
	local function Expand(current, times, depth)
		for _, reagent in ipairs(current.reagents) do
			local need = reagent.count * times
			local producer = depth < MAX_BREAKDOWN_DEPTH and self:GetBreakdownProducer(reagent.itemID, recipe.skillLine)
			if producer and (visiting[producer.id] or (SR.Prices:GetAcquireCost(reagent.itemID)
				and not self:CanSourceMaterials(producer, recipe.skillLine, depth + 1, visiting))) then
				producer = nil
			end
			if producer then
				local made = math.max(1, producer.quantity or 1)
				local subCrafts = exact and need / made or math.ceil(need / made - 1e-9)
				visiting[producer.id] = true
				Expand(producer, subCrafts, depth + 1)
				visiting[producer.id] = nil
				local step = stepIndex[producer.id]
				if not step then
					step = { recipe = producer, crafts = 0 }
					stepIndex[producer.id] = step
					steps[#steps + 1] = step
				end
				step.crafts = step.crafts + subCrafts
			else
				AddRaw(reagent.itemID, need)
			end
		end
	end
	Expand(recipe, crafts or 1, 0)
	return raw, steps
end

-- What one unit of a material costs for a recipe's price: the cheapest
-- vendor or auction price, or 0 ("bound") for a soulbound item nobody sells.
local function MaterialCost(itemID)
	local unitCost, source = SR.Prices:GetAcquireCost(itemID)
	if not unitCost and SR.Prices:IsBound(itemID) then
		return 0, "bound"
	end
	return unitCost, source
end

function Recipes:Evaluate(recipe)
	local prices = SR.Prices
	local cost, complete, bound, reagents = 0, true, false, {}
	for _, reagent in ipairs(recipe.reagents) do
		local unitCost, source = MaterialCost(reagent.itemID)
		reagents[#reagents + 1] = { itemID = reagent.itemID, count = reagent.count, unitCost = unitCost, source = source }
		bound = bound or source == "bound"
		if unitCost then
			cost = cost + unitCost * reagent.count
		else
			complete = false
		end
	end

	local result = { cost = complete and cost or nil, partialCost = cost, reagents = reagents, bound = bound }

	-- Crafting every step: the raw materials at their cheapest price.
	local raw, steps = self:Breakdown(recipe, 1, true)
	if #steps == 0 then
		result.rawCost, result.rawBound = result.cost, bound
	else
		local rawCost, rawComplete = 0, true
		result.raw, result.steps, result.rawBound = {}, steps, false
		for _, entry in ipairs(raw) do
			local unitCost, source = MaterialCost(entry.itemID)
			result.raw[#result.raw + 1] = { itemID = entry.itemID, count = entry.count, unitCost = unitCost, source = source }
			result.rawBound = result.rawBound or source == "bound"
			if unitCost then
				rawCost = rawCost + unitCost * entry.count
			else
				rawComplete = false
			end
		end
		result.rawCost = rawComplete and rawCost or nil
	end
	local product = recipe.product
	if product then
		local quantity = recipe.quantity or 1
		local auction = prices:GetAuctionPrice(product)
		local net = prices:GetNetAuctionPrice(product)
		local vendor = prices:GetVendorSellPrice(product)
		result.auctionPrice = auction and auction * quantity or nil
		result.auctionNet = net and net * quantity or nil
		result.vendorPrice = (vendor and vendor > 0) and vendor * quantity or nil
		local best = math.max(result.auctionNet or -1, result.vendorPrice or -1)
		if best >= 0 then
			result.bestSale = (result.auctionNet or -1) >= (result.vendorPrice or -1) and "auction" or "vendor"
			if complete then
				result.profit = best - cost
				result.auctionProfit = result.auctionNet and result.auctionNet - cost or nil
				result.vendorProfit = result.vendorPrice and result.vendorPrice - cost or nil
			end
		end
	end
	return result
end
