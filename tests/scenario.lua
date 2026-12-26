--[[ Smoke-test scenario, run by smoke_test.py after the mock client and the
	addon files are loaded. It drives SilkRoad the way a player would and
	checks the results. Any Lua error or failed check fails the run.
]]
local M = MOCK
local SR = SilkRoad
local Util = SR.Util
local checks = 0

local function check(condition, message)
	checks = checks + 1
	if not condition then
		error("check failed: " .. message, 2)
	end
end

local function step(name)
	M.output[#M.output + 1] = "== " .. name
end

local function CountOutput(text)
	local count = 0
	for _, line in ipairs(M.output) do
		if line:find(text, 1, true) then
			count = count + 1
		end
	end
	return count
end

local function OutputContains(text)
	for _, line in ipairs(M.output) do
		if line:find(text, 1, true) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
step("login")
M.FireEvent("ADDON_LOADED", "SomeOtherAddon")
check(SR.DB.global == nil, "other addons' ADDON_LOADED is ignored")
M.FireEvent("ADDON_LOADED", "SilkRoad")
check(type(SilkRoadDB) == "table" and SilkRoadDB.schemaVersion == 1, "account saved variables created")
check(type(SilkRoadCharDB) == "table" and SilkRoadCharDB.schemaVersion == 1, "character saved variables created")
check(SR:GetSetting("auctionCutPercent") == 5, "default auction cut")
check(SR:GetSetting("minimap.hide") == false, "nested default setting")
M.FireEvent("PLAYER_LOGIN")
check(SilkRoadMinimapButton ~= nil and SilkRoadMinimapButton:IsShown(), "minimap button created")
check(M.settingsRegistered, "options panel registered with Blizzard settings")
check(SR.version == "0.10.0", "version read from the TOC")

---------------------------------------------------------------------------
step("open window")
check(not SR.UI:IsShown(), "window starts hidden")
SlashCmdList.SILKROAD("")
check(SR.UI:IsShown(), "/silkroad opens the window")
check(SR.UI.currentPageID == "overview", "opens on the overview page")
check(SilkRoadMainFrame.PageTitle:GetText() == "Overview", "page title shown")
check(UISpecialFrames[1] == "SilkRoadMainFrame", "window closes with Escape")
local nav = SR.UI.navButtons
check(#nav == 9, "nine pages in the sidebar")
for _, button in ipairs(nav) do
	check(button:IsShown() and button:IsEnabled() == (button.pageID ~= "upgrades"), "all usable but Upgrades, which needs an addon that scores gear")
	if button.pageID == "upgrades" then
		M.RunScript(button, "OnEnter")
		check(GameTooltip:IsShown() and (M.tooltipTexts[#M.tooltipTexts] or ""):find("Poise, Pawn", 1, true), "its tooltip says so")
		M.RunScript(button, "OnLeave")
	end
end
local bottomPages = {}
for _, page in ipairs(SR.UI:GetPages()) do
	if page.placement == "bottom" then bottomPages[#bottomPages + 1] = page.id end
end
check(bottomPages[1] == "about" and bottomPages[2] == "settings", "About is pinned at the very bottom, under Settings")

---------------------------------------------------------------------------
step("about page")
SR.UI:OpenPage("about")
local aboutPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "about" then aboutPage = page end
end
check(aboutPage.Version:GetText() == "Version " .. SR.version, "shows the version")
check(#aboutPage.LinkBoxes == 3 and aboutPage.LinkBoxes[1]:GetText() == "https://github.com/Tentts/wow-silkroad"
	and aboutPage.LinkBoxes[3]:GetText() == "https://github.com/Tentts", "links to the project and the author")
check(aboutPage.IssuesBox:GetText() == "https://github.com/Tentts/wow-silkroad/issues", "where to open an issue")
aboutPage.LinkBoxes[2]:SetText("typed over")
check(aboutPage.LinkBoxes[2]:GetText():find("curseforge", 1, true), "links can't be edited, only copied")
SR.UI:OpenPage("overview")

---------------------------------------------------------------------------
step("overview")
local overview = SR.UI.pageFrames.overview
check(overview:IsVisible(), "overview visible")
local cards = nil
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "overview" then cards = page.cards end
end
check(SR.Recipes:CountAll() > 2000, "generated recipe data loaded")
check(cards.recipes.Value:GetText() == SR.Util.FormatNumber(SR.Recipes:CountAll()), "recipe count card")
check(cards.scan.Value:GetText() == "Never", "last scan card")

---------------------------------------------------------------------------
step("every page opens")
rawset(_G, "Poise", { Stats = {}, Scales = {} }) -- Upgrades needs an addon that scores gear; this one isn't ready
for _, page in ipairs(SR.UI:GetPages()) do
	SlashCmdList.SILKROAD(page.id)
	check(SR.UI.currentPageID == page.id, "page " .. page.id .. " selected")
	check(SR.UI.pageFrames[page.id]:IsVisible(), "page " .. page.id .. " visible")
	for otherID, frame in pairs(SR.UI.pageFrames) do
		if otherID ~= page.id then
			check(not frame:IsShown(), "page " .. otherID .. " hidden while " .. page.id .. " is open")
		end
	end
end
M.RunTimers()
rawset(_G, "Poise", nil)

---------------------------------------------------------------------------
step("recipes: every profession")
local recipesPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "recipes" then recipesPage = page end
end
local function RowFor(recipeID)
	for _, row in ipairs(recipesPage.Table.rows) do
		if row.recipe.id == recipeID then return row end
	end
end
local function PickProfession(skillLine)
	for index, item in ipairs(recipesPage.ProfessionDropdown.__menu.items) do
		if item.data == nil and SR.Recipes:GetProfessions()[index].id == skillLine then
			M.PickDropdown(recipesPage.ProfessionDropdown, index)
			return
		end
	end
	error("profession not in the dropdown: " .. skillLine)
end

SR.UI:OpenPage("recipes")
local menu = recipesPage.ProfessionDropdown.__menu
check(#menu.items == #SR.StaticData.professions and #menu.items >= 9, "every profession is selectable")
local labels = {}
for _, item in ipairs(menu.items) do labels[#labels + 1] = item.text end
local allLabels = table.concat(labels, "|")
check(allLabels:find("Tailoring |cff808080(75/150)|r", 1, true), "learned professions show the character's skill")
check(allLabels:find("Alchemy |cff808080(not learned)|r", 1, true), "unlearned professions are marked")
check(recipesPage.skillLine == 333, "starts on the character's first profession (Enchanting)")

PickProfession(171) -- Alchemy, not learned
check(recipesPage.Status:GetText():find("You don't have this profession.", 1, true), "red notice for professions the character lacks")
check(#recipesPage.Table.rows > 100, "an unlearned profession still lists its recipes")
check(not recipesPage.KnownOnly:IsEnabled(), "'Known only' is off for unlearned professions")

step("recipes: values")
local market = SR.DB:GetMarket()
market.auction[2589] = { price = 50, quantity = 200, seen = time() - 120 }  -- Linen Cloth
market.auction[2996] = { price = 300, quantity = 40, seen = time() - 120 }  -- Bolt of Linen Cloth
market.auction[4306] = { price = 400, quantity = 10, seen = time() - 7200 } -- Silk Cloth
market.lastScan = time() - 120
SR.DB.global.vendorPrices[2320] = { price = 10, seen = time() }   -- Coarse Thread, recorded at a merchant
SR.DB.global.vendorPrices[4306] = { price = 150, seen = time() }  -- Silk Cloth, cheap at a vendor
PickProfession(197) -- Tailoring
SR:Fire("PRICES_UPDATED")
M.RunTimers()
check(SR.DB.settings.recipes.profession == 197, "the chosen profession is remembered")
check(recipesPage.Status:GetText():find("Open your Tailoring window once", 1, true), "asks to open the profession window")

local bolt = RowFor(2963) -- Bolt of Linen Cloth: 2 Linen Cloth, learned with the profession
check(bolt.name == "Bolt of Linen Cloth" and bolt.itemID == 2996, "name and product from the game data")
check(bolt.cost == 100, "cost = 2 x 50c Linen Cloth from the auction house")
check(bolt.auctionPrice == 300, "AH price of the product")
check(bolt.vendorPrice == SR.StaticData.items[2996][4], "vendor price from the game data, no item loading")
check(bolt.profit == 285 - 100, "profit = auction price after the 5% cut - cost")
check(bolt.auctionProfit == 185 and bolt.vendorProfit == bolt.vendorPrice - 100, "AH and vendor profit columns")
check(bolt.bestSale == "auction", "sell to: auction")
check(bolt.source == "Learned with the profession", "auto-learned recipes say so")
check(bolt.levelText == "|cff808080" .. "1|r", "skill level coloured grey: Tailoring 75 is past its grey threshold")

local belt = RowFor(8776) -- Linen Belt: Bolt of Linen Cloth + Coarse Thread, from a trainer
check(belt.cost == 300 + 10, "cost mixes auction (bolt) and recorded vendor (thread) prices")
check(belt.profit == belt.vendorPrice - 310, "no auction price: profit uses the vendor price")
check(belt.auctionProfit == nil and belt.bestSale == "vendor", "no auction price: no AH profit, sell to vendor")
check(belt.source == "Trainer", "trainer recipes")
check(belt.levelText == "|cff40c040~30|r", "approximate trainer requirement (the guide crafts it at 30), coloured green for skill 75")

local itemRecipe
for _, row in ipairs(recipesPage.Table.rows) do
	if row.recipe.recipeItem and SR.StaticData.items[row.recipe.recipeItem] and not itemRecipe then itemRecipe = row end
end
local recipeItemName = SR.StaticData.items[itemRecipe.recipe.recipeItem][1]
check(itemRecipe.source == "Recipe: " .. recipeItemName, "without QuestieDB the recipe item is named")

step("recipes: sorting, search and tooltips")
check(recipesPage.Table.ScrollBox.__active[1].row.profit ~= nil, "sorted by profit, most profitable first")
recipesPage.Search:SetText("bolt of linen")
check(recipesPage.Count:GetText():match("^1 of %d+ recipes$"), "search filters rows")
local rowFrame = recipesPage.Table.ScrollBox.__active[1]
M.RunScript(rowFrame, "OnEnter")
M.RunScript(rowFrame, "OnLeave")
M.modifiedClick = true
M.Click(rowFrame)
check(M.lastModifiedLink and M.lastModifiedLink:find("item:"), "shift-click links the crafted item")
M.modifiedClick = false
recipesPage.Search:SetText("")

step("recipes: 'Known only' before the profession window is read")
check(not recipesPage.KnownOnly:IsEnabled(), "'Known only' disabled until the window has been read")
check(recipesPage.KnownOnly.__scripts.OnEnter ~= nil, "its tooltip explains why")
SR.DB.settings.recipes.knownOnly = true
recipesPage.Table:Refresh()
check(not recipesPage.Count:GetText():match("^0 of"), "a saved 'Known only' doesn't empty the list while unavailable")
SR.DB.settings.recipes.knownOnly = false
recipesPage.Table:Refresh()

step("recipes: reading the profession window")
-- Forever's window: the child profession (ID 2830) names Tailoring (197) as its parent.
M.tradeSkill = { professionID = 197, name = "Tailoring", recipes = { [2963] = true, [8776] = false, [999001] = true } }
M.recipeProfessions[999001] = 197 -- not in the generated data: the game says it's Tailoring
M.schematics[999001] = {
	name = "Silkroad Test Robe", icon = 132149, outputItemID = 4306, quantityMin = 1, quantityMax = 1,
	reagentSlotSchematics = {
		{ required = true, quantityRequired = 3, reagents = { { itemID = 2589 } } },
		{ required = false, quantityRequired = 1, reagents = { { itemID = 2320 } } }, -- optional: ignored
	},
}
M.FireEvent("TRADE_SKILL_SHOW")
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
check(SR.DB.char.knownRecipes[2963] and not SR.DB.char.knownRecipes[8776], "learned recipes recorded for the character")
check(SR.DB.char.scannedProfessions[197] == time(), "profession marked as read")
check(SR.DB.global.recipes[999001] and #SR.DB.global.recipes[999001].reagents == 1, "recipes missing from the game data are added from the window")
check(RowFor(999001) and RowFor(999001).cost == 150, "and priced like the rest (3 x 50c)")
check(recipesPage.Status:GetText():find("you know 2 of", 1, true), "status counts known recipes")
check(RowFor(8776).known == false, "unknown recipes marked")
check(recipesPage.KnownOnly:IsEnabled(), "'Known only' enabled once the window has been read")
M.Click(recipesPage.KnownOnly)
check(recipesPage.Count:GetText():match("^2 of %d+ recipes$"), "'Known only' shows just the learned ones")
M.Click(recipesPage.KnownOnly)
check(not recipesPage.Count:GetText():match("^2 of"), "unchecking shows everything again")

-- Forever's Leatherworking window reports no profession at all: the recipe
-- IDs alone say whose they are.
local leatherworking = {}
for recipeID, row in pairs(SR.StaticData.recipes) do
	if row[1] == 165 and #leatherworking < 2 then leatherworking[#leatherworking + 1] = recipeID end
end
M.professions[2] = { "Leatherworking", 136247, 30, 75, 0, 0, 165 }
M.tradeSkill = { anonymous = true, name = "Leatherworking", recipes = { [leatherworking[1]] = true, [leatherworking[2]] = false } }
M.FireEvent("TRADE_SKILL_SHOW")
M.RunTimers()
check(SR.DB.char.scannedProfessions[165] == time() and SR.DB.char.knownRecipes[leatherworking[1]]
	and not SR.DB.char.knownRecipes[leatherworking[2]], "a window that doesn't say its profession is still recorded")
M.professions[2] = { "Enchanting", 136244, 40, 75, 0, 0, 333 }

-- A window that only gives a name still maps to the right profession.
M.tradeSkill = { professionID = nil, childID = 3000, name = "Enchanting", recipes = { [7421] = true } }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
check(SR.DB.char.scannedProfessions[333] == time() and SR.DB.char.knownRecipes[7421], "profession matched by name")

-- Nothing to read: explained in debug output, nothing recorded.
SR:SetSetting("debug", true)
M.tradeSkill = { professionID = 164, name = "Blacksmithing", recipes = {} }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
check(SR.DB.char.scannedProfessions[164] == nil and OutputContains("Profession window not read: the profession window has no recipes yet"),
	"an empty window isn't recorded, and debug output says why")
SR:SetSetting("debug", false)
M.tradeSkill = nil

step("recipes: known recipes from the spellbook, no window needed")
local cooking = {}
for recipeID, row in pairs(SR.StaticData.recipes) do
	if row[1] == 185 and #cooking < 3 then cooking[#cooking + 1] = recipeID end
end
check(not SR.Recipes:HasRead(185), "Cooking not known yet")
M.knownSpells[cooking[1]] = true
M.knownSpells[cooking[2]] = true
M.FireEvent("LEARNED_SPELL_IN_SKILL_LINE")
M.RunTimers()
check(SR.Recipes:HasRead(185) and SR.DB.char.knownRecipes[cooking[1]] and SR.DB.char.knownRecipes[cooking[2]],
	"learned recipes found in the spellbook")
check(SR.Recipes:IsKnown(SR.Recipes:GetRecipe(cooking[3])) == false, "the rest count as not learned")
check(not SR.Recipes:HasRead(171), "professions the character lacks aren't checked")

step("recipes: dropping a profession forgets its recipes")
local enchanting = M.professions[2]
M.professions[2] = nil
SR.Recipes:ForgetDroppedProfessions()
check(not SR.Recipes:HasRead(333) and not SR.DB.char.knownRecipes[7421], "dropped profession forgotten")
check(SR.Recipes:HasRead(197) and SR.DB.char.knownRecipes[2963], "the others are kept")
M.professions[2] = enchanting

step("recipes: sources from QuestieDB")
local recipeItem = itemRecipe.recipe.recipeItem
local npcs = {
	[3364] = { name = "Borya", subName = "Tailoring Supplies", spawns = { [1637] = { { 63.0, 51.0 } } }, friendlyToFaction = "H" },
	[1347] = { name = "Alexandra Bolero", subName = "Tailoring Supplies", spawns = { [1519] = { { 43.0, 74.0 } } }, friendlyToFaction = "A" },
	[3836] = { name = "Mountaineer Pebblebitty", spawns = { [17] = { { 50.0, 50.0 } } }, friendlyToFaction = "AH" },
	[11350] = { name = "Gurubashi Axe Thrower", spawns = { [1977] = { { -1, -1 } } } }, -- Zul'Gurub only
	[15263] = { name = "The Prophet Skeram", zoneID = 3428 }, -- Ahn'Qiraj, no spawns
	[3363] = { name = "Magar", subName = "Tailoring Trainer", spawns = { [1637] = { { 63.0, 49.0 } } }, friendlyToFaction = "H" },
	[1346] = { name = "Georgio Bolero", subName = "Artisan Tailor", spawns = { [1519] = { { 43.0, 73.0 } } }, friendlyToFaction = "A" },
}
local townsfolk = { professionTrainers = {} } -- Questie fills it on login
local itemVendors = { [2321] = { 3364 } } -- Fine Thread: one vendor
rawset(_G, "LibQuestieDB", {
	RequireContract = function(version) return version == 4 end,
	Item = { Get = function(id, key)
		if id == recipeItem and key == "vendors" then return { 1347, 3364 } end
		if id == recipeItem and key == "npcDrops" then return { 11350, 3836, 15263 } end
		if key == "vendors" and itemVendors[id] then return itemVendors[id] end
	end },
	Npc = { Get = function(id, key) return npcs[id] and npcs[id][key] end },
	Quest = { Get = function() return nil end },
	Object = { Get = function() return nil end },
	-- QuestieDB's coordinates are Classic Era's; Forever redrew Stormwind City.
	EraToForever = function(areaID, x, y)
		if areaID == 1519 then return x * 0.5 + 10, y * 0.5 + 20 end
		return x, y
	end,
})
rawset(_G, "QuestieLoader", { ImportModule = function(_, name)
	if name == "Townsfolk" then return townsfolk end
	assert(name == "ZoneDB", "unexpected Questie module")
	return { GetUiMapIdByAreaId = function(_, areaID) return areaID == 1637 and 85 or nil end }
end })
SR.Sources:ResetCache()
SR.UI:RefreshCurrentPage()
itemRecipe = RowFor(itemRecipe.recipe.id)
check(itemRecipe.source == "Vendor: Borya (+1)", "vendors listed, own faction first")
check(SR.Prices:GetVendorBuyPrice(2321) == SR.StaticData.items[2321][5] / SR.StaticData.items[2321][6],
	"vendor-sold reagents priced from the game data")
check(select(2, SR.Prices:GetVendorBuyPrice(2321)) == "data", "and say where the price comes from")
check(SR.Prices:GetVendorBuyPrice(2589) == nil, "items no vendor sells have no vendor price")

step("recipe costs: only vendors that always sell the item")
do
	-- One vendor in QuestieDB may be a limited-stock offer: the cost uses the auction house.
	local threadData = SR.Prices:GetVendorBuyPrice(2321)
	SR.DB:GetMarket().auction[2321] = { price = threadData * 4, quantity = 10, seen = time() }
	local threadCost, threadSource = SR.Prices:GetAcquireCost(2321)
	check(threadCost == threadData * 4 and threadSource == "auction",
		"a reagent QuestieDB lists at one vendor is costed at the auction price")
	check(SR.Prices:GetStandingVendorPrice(2321) == nil, "its vendor price isn't one to count on")
	-- Three regular vendors: a trade good every supplies vendor sells.
	itemVendors[2321] = { 3364, 1347, 3836 }
	SR.Sources:ResetCache()
	threadCost, threadSource = SR.Prices:GetAcquireCost(2321)
	check(threadCost == threadData and threadSource == "vendor", "one listed at three vendors is costed at the vendor price")
	-- Event vendors (the Darkmoon Faire's Lhara) don't count towards those three.
	itemVendors[2321] = { 3364, 1347, 14846 }
	SR.Sources:ResetCache()
	check(SR.Sources:CountVendors(2321) == 2 and select(2, SR.Prices:GetAcquireCost(2321)) == "auction",
		"event vendors aren't counted")
	-- A merchant seen selling it with unlimited stock always counts.
	SR.DB.global.vendorPrices[2321] = { price = 90, seen = time() }
	threadCost, threadSource = SR.Prices:GetAcquireCost(2321)
	check(threadCost == 90 and threadSource == "vendor", "a price recorded at a merchant counts")
	SR.DB.global.vendorPrices[2321] = nil
	-- Only event vendors: not a vendor item at all.
	itemVendors[2321] = { 14846 }
	SR.Sources:ResetCache()
	check(SR.Prices:GetVendorBuyPrice(2321) == nil, "an item only event vendors sell has no vendor price")
	itemVendors[2321] = { 3364 }
	SR.Sources:ResetCache()
	SR.DB:GetMarket().auction[2321] = nil
end

step("recipes: profession trainers from Questie")
local trainerRecipe
for _, recipe in ipairs(SR.Recipes:GetRecipes(197)) do
	if not recipe.recipeItem and not recipe.auto and not trainerRecipe then trainerRecipe = recipe end
end
check(SR.Sources:Summarize(trainerRecipe) == "Trainer", "before Questie lists the trainers, just 'Trainer'")
townsfolk.professionTrainers[197] = { 1346, 3363 }
check(SR.Sources:Summarize(trainerRecipe) == "Trainer: Magar (+1)", "then the profession's trainers, own faction first")
local trainers = SR.Sources:GetRecipeSources(trainerRecipe)
check(#trainers == 2 and trainers[1].kind == "trainer" and trainers[1].detail == "Tailoring Trainer"
	and trainers[1].zone == "Orgrimmar" and trainers[2].hostile, "each with title, zone and faction")
check(SR.Sources:CanWaypoint(trainers[1]), "and a waypoint")
SR.SourcePopup:Show(trainerRecipe)
check(#SilkRoadSourceFrame.Table.rows == 2 and SilkRoadSourceFrame.Table.rows[1].location == "Orgrimmar (63.0, 49.0)",
	"the sources window lists them with coordinates")
check(SilkRoadSourceFrame.Info:GetText():find(SR.L.SOURCE_TRAINERS_HINT, 1, true), "and says which trainers teach it")
SilkRoadSourceFrame:Hide()

step("recipes: obtained-at window and waypoints")
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row == itemRecipe then rowFrame = frame end
end
M.RunScript(rowFrame.cells[3].Button, "OnEnter")
M.Click(rowFrame.cells[3].Button)
local popup = SilkRoadSourceFrame
check(popup:IsShown() and popup.__title == itemRecipe.name, "clicking 'Obtained at' opens the sources window")
local sourceRows = popup.Table.rows
check(#sourceRows == 3 and sourceRows[1].source.name == "Borya", "every source listed, friendly vendors first")
check(sourceRows[1].location == "Orgrimmar (63.0, 51.0)", "zone and coordinates")
check(sourceRows[2].source.hostile, "other-faction vendor flagged")
check(sourceRows[2].location == "Stormwind City (31.5, 57.0)", "Classic coordinates converted to Forever's")
check(sourceRows[3].kindLabel == "Drop" and sourceRows[3].location == "The Barrens (50.0, 50.0)", "drops listed too")
check(sourceRows[4] == nil, "but not creatures of instances Forever doesn't have (Zul'Gurub, Ahn'Qiraj)")
do
	-- The map beside the list: the first source with a map is shown at once.
	local mapPanel = popup.MapPanel
	check(SR.SourcePopup.selected == sourceRows[1].source and mapPanel.Map.mapID == 85 and mapPanel.Zone:GetText() == "Orgrimmar",
		"the map beside the list shows the first source's zone")
	check(mapPanel.Map.Canvas:IsShown() and #mapPanel.Map.tiles == 12 and mapPanel.Map.tiles[12].__texture == 8512,
		"drawn from the zone's map tiles")
	check(math.abs(mapPanel.Map.Canvas:GetWidth() - 312) < 1e-9 and math.abs(mapPanel.Map.Canvas:GetHeight() - 668 * 312 / 1002) < 1e-9,
		"scaled to fit, keeping the zone's proportions")
	check(mapPanel.Map.shownPins == 2 and mapPanel.Map.pins[2].dot:IsShown(), "a dot for its spawn and a large one for the waypoint")
	local mainDot = mapPanel.Map.pins[2].dot.__points.CENTER
	check(mainDot[1] == "CENTER" and math.abs(mainDot[4] - 0.63 * 312) < 1e-9, "placed at its coordinates")
	check(mapPanel.Caption:GetText() == "At 63.0, 51.0." and mapPanel.Waypoint:IsEnabled(), "with its coordinates and a waypoint button")
	local waypointsBefore = #M.waypoints
	M.Click(popup.Table.ScrollBox.__active[2])
	check(SR.SourcePopup.selected == sourceRows[2].source and #M.waypoints == waypointsBefore, "clicking a row selects it, no waypoint")
	check(not mapPanel.Map.Canvas:IsShown() and mapPanel.Map.Empty:GetText() == "No location known."
		and not mapPanel.Waypoint:IsEnabled(), "a place with no known map says so")
	M.Click(popup.Table.ScrollBox.__active[1])
	check(SR.SourcePopup.selected == sourceRows[1].source and mapPanel.Map.Canvas:IsShown(), "back to the first one")
	M.Click(mapPanel.Waypoint)
	local waypoint = M.waypoints[#M.waypoints]
	check(waypoint and waypoint.uiMapID == 85 and math.abs(waypoint.x - 0.63) < 1e-9, "Set waypoint marks it")
	check(OutputContains("Waypoint set: Borya"), "waypoint confirmed in chat")
	rawset(_G, "TomTom", { AddWaypoint = function(self, mapID, x, y, options)
		M.tomtom = { mapID = mapID, x = x, y = y, title = options.title }
	end })
	M.Click(mapPanel.Waypoint)
	check(M.tomtom and M.tomtom.mapID == 85 and M.tomtom.title == "Borya", "TomTom used when installed")
	rawset(_G, "TomTom", nil)
	check(mapPanel.Map.shownOverlays == 0, "a map the data has no painted areas for")
	M.exploredMaps[85] = { { textureWidth = 300, textureHeight = 200, offsetX = 100, offsetY = 50,
		fileDataIDs = { 900001, 900002 }, hitRect = { left = 110, top = 60, right = 380, bottom = 240 } } }
	SR.SourcePopup:ShowLocation(sourceRows[1].source)
	local secondTile = mapPanel.Map.overlayTextures[2]
	check(mapPanel.Map.shownOverlays == 2 and secondTile.__texture == 900002
		and math.abs(secondTile.__width - 44 * 312 / 1002) < 1e-9, "gets the ones the character has explored, the last column cut to size")
	M.exploredMaps[85] = nil
	M.noMapArt[85] = true
	SR.SourcePopup:ShowLocation(sourceRows[1].source)
	check(not mapPanel.Map.Canvas:IsShown() and mapPanel.Map.Empty:GetText() == "No map of this place.", "a zone the game has no map art for")
	M.noMapArt[85] = nil
end
popup:Hide()

step("recipes: right-click to track in the objectives")
M.Click(rowFrame, "RightButton")
check(M.contextMenu and M.contextMenu.items[1].text == itemRecipe.name, "right-click opens the recipe menu")
M.PickContextMenu(1)
M.RunTimers()
check(SR.Game.IsRecipeTracked(itemRecipe.recipe.id), "'Track in objectives' tracks it in the game")
SR.UI:RefreshCurrentPage()
M.RunTimers()
itemRecipe = RowFor(itemRecipe.recipe.id)
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row == itemRecipe then rowFrame = frame end
end
check(rowFrame.cells[1].Text:GetText():find("(tracked)", 1, true), "tracked recipes are marked")
M.Click(rowFrame.cells[3].Button, "RightButton")
check(not popup:IsShown(), "right-clicking a clickable cell opens the menu, not the cell's action")
M.PickContextMenu(1)
M.RunTimers()
check(not SR.Game.IsRecipeTracked(itemRecipe.recipe.id), "'Stop tracking' untracks it")
M.trackRefuse = true
M.Click(rowFrame, "RightButton")
M.PickContextMenu(1)
M.RunTimers()
check(OutputContains("didn't track"), "says so when the game refuses to track a recipe")
M.trackRefuse = nil
M.Click(rowFrame, "RightButton")
M.PickContextMenu("Where to get it")
check(popup:IsShown(), "'Where to get it' opens the sources window")
popup:Hide()
do
	local id, skillLine = itemRecipe.recipe.id, itemRecipe.recipe.skillLine
	local knownBefore = SR.DB.char.knownRecipes[id]
	M.modifiers.shift = true
	SR.DB.char.knownRecipes[id] = nil
	M.Click(rowFrame)
	check(M.openedRecipe == nil and OutputContains("You haven't learned " .. itemRecipe.recipe.name),
		"shift-click on a recipe not learned says so")
	SR.DB.char.knownRecipes[id] = true
	M.openRecipeFails = true
	M.Click(rowFrame)
	check(SR.UI:IsShown() and OutputContains("couldn't open"), "stays open and says so when the game can't open it")
	M.openRecipeFails = nil
	M.Click(rowFrame.cells[3].Button)
	check(M.openedRecipe == id and not popup:IsShown(),
		"shift-click opens a learned recipe in the professions window, on a clickable cell too")
	check(not SR.UI:IsShown(), "SilkRoad's window gets out of its way")
	M.openedRecipe = nil
	local professions = M.professions
	M.professions = {}
	SR.UI:OpenInProfession(SR.Recipes:GetRecipe(id))
	check(M.openedRecipe == nil and OutputContains("You don't have "), "not without the profession")
	M.professions = professions
	M.modifiers.shift = false
	SR.DB.char.knownRecipes[id] = knownBefore
	SR.UI:OpenPage("recipes")
end
rawset(_G, "LibQuestieDB", nil)
rawset(_G, "QuestieLoader", nil)
SR.Sources:ResetCache()

---------------------------------------------------------------------------
step("buy lists: managing them")
SR.UI:OpenPage("buylists")
local buyPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "buylists" then buyPage = page end
end
check(#buyPage.Lists.rows == 0, "no lists at first")
check(not buyPage.ItemInput:IsEnabled(), "nothing to add to without a list")
M.Click(buyPage.ListButtons[1]) -- New
M.AcceptPopup("Cloth")
M.RunTimers()
check(#buyPage.Lists.rows == 1 and buyPage:SelectedList().name == "Cloth", "New asks for a name and selects the list")
local clothID = buyPage:SelectedList().id
buyPage.ItemInput:SetText("2589")
buyPage.AmountInput:SetText("20")
M.Click(buyPage.AddButton)
M.RunTimers()
check(#buyPage.Items.rows == 1 and buyPage.Items.rows[1].quantity == 20, "items are added with an amount")
M.bags[2589] = 5
buyPage.ItemInput:SetText("item:2589")
buyPage.AmountInput:SetText("10")
M.Click(buyPage.AddButton)
M.RunTimers()
local linenRow = buyPage.Items.rows[1]
check(linenRow.quantity == 30 and linenRow.have == 5 and linenRow.remaining == 25, "adding again adds to the amount; have and left")
check(linenRow.unitPrice == 50 and linenRow.cost == 25 * 50, "priced from the auction scan")
check(buyPage.Summary:GetText():find("0 of 1 items done", 1, true), "progress summary")
M.Click(buyPage.Items.ScrollBox.__active[1])
M.AcceptPopup("8")
M.RunTimers()
check(buyPage.Items.rows[1].quantity == 8, "clicking an item changes its amount")
M.Click(buyPage.Items.ScrollBox.__active[1], "RightButton")
M.PickContextMenu(1)
M.AcceptPopup("4")
M.RunTimers()
check(buyPage.Items.rows[1].remaining == 0 and buyPage.Items.rows[1].quality == 0, "items you have enough of are done (grey)")
check(buyPage.Lists.rows[1].name:find("(complete)", 1, true), "a list with everything is complete")
M.Click(buyPage.ListButtons[3]) -- Copy
M.RunTimers()
check(#buyPage.Lists.rows == 2 and buyPage:SelectedList().name == "Cloth (2)" and #buyPage:SelectedList().items == 1,
	"Copy duplicates the list with a free name")
M.Click(buyPage.ListButtons[2]) -- Rename
M.AcceptPopup("Spare")
M.RunTimers()
check(buyPage:SelectedList().name == "Spare", "Rename")
M.Click(buyPage.Items.ScrollBox.__active[1], "RightButton")
M.PickContextMenu("Remove")
M.RunTimers()
check(#buyPage.Items.rows == 0, "Remove takes an item out")
for _, itemID in ipairs({ 2589, 2996, 4306 }) do
	SR.BuyLists:AddItem(buyPage:SelectedList().id, itemID, 5)
end
M.RunTimers()
local middleFrame
for _, frame in ipairs(buyPage.Items.ScrollBox.__active) do
	if frame.row and frame.row.itemID == 2996 then middleFrame = frame end
end
M.Click(middleFrame, "RightButton")
M.PickContextMenu("Remove")
M.RunTimers()
local spare = buyPage:SelectedList()
check(#spare.items == 2 and not SR.BuyLists:GetItem(spare, 2996) and SR.BuyLists:GetItem(spare, 2589) and SR.BuyLists:GetItem(spare, 4306),
	"Remove takes out the item right-clicked, not another one")
SR.BuyLists:SetQuantity(spare.id, 2589, 0)
check(#spare.items == 1 and SR.BuyLists:GetItem(spare, 4306), "an amount of 0 removes that item too")
SR.BuyLists:RemoveItem(spare.id, 4306)
M.RunTimers()
M.Click(buyPage.ListButtons[4]) -- Delete
M.AcceptPopup()
M.RunTimers()
check(#buyPage.Lists.rows == 1 and buyPage:SelectedList().id == clothID, "Delete asks first, then removes the list")
M.bags[2589] = nil

step("buy lists: item suggestions while typing")
local found = SR.ItemSearch:Find("light", 8)
check(#found > 1 and SR.Util.GetItemDisplay(found[1]).name:lower():find("^light"), "names starting with the text come first")
local leatherMatches = SR.ItemSearch:Find("leather", 50)
local hasLight = false
for _, itemID in ipairs(leatherMatches) do
	if itemID == 2318 then hasLight = true end
end
check(hasLight, "a word in the name matches too (Light Leather for \"leather\")")
check(#SR.ItemSearch:Find("l", 8) == 0, "at least two letters")
local suggestions = buyPage.Suggestions
M.Type(buyPage.ItemInput, "light le")
check(suggestions:IsShown() and suggestions.items[1] == 2318, "typing shows suggestions (Light Leather)")
check(suggestions.rows[1].Text:GetText():find("Light Leather", 1, true), "with the item's name")
M.Type(buyPage.ItemInput, "zzzz")
check(not suggestions:IsShown(), "nothing matches: no list")
M.Type(buyPage.ItemInput, "light")
M.mouseOver = suggestions.rows[1]
buyPage.ItemInput:ClearFocus()
check(suggestions:IsShown(), "clicking a suggestion doesn't lose it to the box losing focus")
local firstLight = suggestions.items[1]
M.Click(suggestions.rows[1])
M.mouseOver = nil
check(not suggestions:IsShown() and suggestions:GetPicked() == firstLight
	and buyPage.ItemInput:GetText() == SR.Util.GetItemDisplay(firstLight).name, "picking fills in the name")
check(buyPage.AmountInput:HasFocus(), "and moves on to the amount")
buyPage.AmountInput:SetText("3")
M.Click(buyPage.AddButton)
M.RunTimers()
check(SR.BuyLists:GetItem(buyPage:SelectedList(), firstLight).quantity == 3, "the picked item is added")
M.Type(buyPage.ItemInput, "light le")
M.PressKey(buyPage.ItemInput, "DOWN")
check(suggestions.rows[1].Selected:IsShown(), "the arrow keys highlight a suggestion")
M.PressKey(buyPage.ItemInput, "UP")
check(suggestions.selected == #suggestions.items, "and wrap around")
M.PressKey(buyPage.ItemInput, "DOWN")
M.PressKey(buyPage.ItemInput, "ENTER")
check(suggestions:GetPicked() == 2318 and buyPage.ItemInput:GetText() == "Light Leather", "Enter picks the highlighted one")
M.Type(buyPage.ItemInput, "light leather")
check(suggestions:GetPicked() == nil, "typing again forgets the pick")
M.PressKey(buyPage.ItemInput, "ESCAPE")
check(not suggestions:IsShown(), "Escape closes the list")
buyPage.AmountInput:SetText("2")
M.Click(buyPage.AddButton)
M.RunTimers()
check(SR.BuyLists:GetItem(buyPage:SelectedList(), 2318).quantity == 2, "a full name typed without picking is found too")
SR.BuyLists:RemoveItem(buyPage:SelectedList().id, 2318)
SR.BuyLists:RemoveItem(buyPage:SelectedList().id, firstLight)
buyPage.AmountInput:SetText("1")

step("buy lists: a recipe's reagents from its right-click menu")
SR.UI:OpenPage("recipes")
PickProfession(197)
M.RunTimers()
local boltRow = RowFor(2963)
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row == boltRow then rowFrame = frame end
end
M.Click(rowFrame, "RightButton")
check(M.contextMenu.items[4].text == "Add to a buy list...", "the recipe menu offers buy lists")
M.PickContextMenu("Add to a buy list...")
check(M.contextMenu.items[1].text == "Add to a buy list" and M.contextMenu.items[2].text == "New buy list"
	and M.contextMenu.items[3].text == "Cloth", "pick a new or an existing list")
M.PickContextMenu(1)
check(M.lastPopup and M.lastPopup.text:find("How many times", 1, true), "asks how many crafts")
M.AcceptPopup("10")
M.RunTimers()
local boltList = SR.BuyLists:FindByName("Bolt of Linen Cloth x10")
check(boltList and #boltList.items == 1 and boltList.items[1].itemID == 2589 and boltList.items[1].quantity == 20,
	"a new list named after the recipe, with reagents x crafts")
check(OutputContains("Added 1 reagents to the buy list Bolt of Linen Cloth x10"), "confirmed in chat")
check(M.lastPopup == nil, "no vendor notice when no reagent is sold by vendors")
-- Every reagent sold by vendors: still added, with a notice listing them.
SR.DB.global.vendorPrices[2589] = { price = 10, seen = time() } -- as if a merchant sold Linen Cloth
M.Click(rowFrame, "RightButton")
M.PickContextMenu("Add to a buy list...")
M.PickContextMenu("New buy list")
M.AcceptPopup("3")
M.RunTimers()
local vendorList = SR.BuyLists:FindByName("Bolt of Linen Cloth x3")
check(vendorList and SR.BuyLists:GetItem(vendorList, 2589).quantity == 6, "vendor-sold reagents are added too, so the list isn't empty")
check(M.lastPopup and M.lastPopup.text:find("Vendors also sell these reagents", 1, true)
	and M.lastPopup.text:find("Linen Cloth  " .. SR.Util.FormatMoney(10), 1, true), "a notice lists them with their vendor price")
M.AcceptPopup()
SR.BuyLists:Delete(vendorList.id)
SR.DB.global.vendorPrices[2589] = nil
-- QuestieDB's vendor lists give prices only: they don't make a reagent "sold by vendors".
local questieSaysVendor = SR.Sources.IsSoldByVendor
SR.Sources.IsSoldByVendor = function() return true end -- as QuestieDB says of Fine Thread
check(select(2, SR.Prices:GetVendorBuyPrice(2321)) == "data" and not SR.Prices:IsSoldByVendor(2321),
	"an item only QuestieDB lists at a vendor isn't reported as sold by vendors")
SR.DB.global.vendorPrices[2321] = { price = 90, seen = time() }
check(SR.Prices:IsSoldByVendor(2321), "one seen at a merchant is")
SR.DB.global.vendorPrices[2321] = nil
SR.Sources.IsSoldByVendor = questieSaysVendor
local threadRecipe
for _, recipe in ipairs(SR.Recipes:GetRecipes(197)) do
	for _, reagent in ipairs(recipe.reagents) do
		if reagent.itemID == 2320 and #recipe.reagents > 1 then threadRecipe = threadRecipe or recipe end
	end
end
local threadList, added, vendorSold = SR.BuyLists:AddRecipe(clothID, threadRecipe, 2)
check(threadList.id == clothID and added == #threadRecipe.reagents, "every reagent is added, vendor-sold ones too")
check(SR.BuyLists:GetItem(threadList, 2320) and #vendorSold >= 1 and vendorSold[1] == 2320, "thread included, and reported as sold by vendors")
SR.BuyLists:Delete(clothID)

step("recipes whose items the client gets from the server")
do
	local data = SR.StaticData
	local serverItem = {}
	for _, itemID in ipairs(data.serverItems) do serverItem[itemID] = true end
	local function Listed(itemID)
		return data.items[itemID] ~= nil or serverItem[itemID] == true
	end
	local complete = true
	for _, row in pairs(data.recipes) do
		if (row[3] and not Listed(row[3])) or (row[9] and not Listed(row[9])) then complete = false end
		for i = 1, #row[10], 2 do
			if not Listed(row[10][i]) then complete = false end
		end
	end
	check(complete, "every item a recipe uses has a row in the data or is listed as server-sent")
	local breastplate = SR.Recipes:GetRecipe(16667)
	check(breastplate and breastplate.product == 12628 and breastplate.recipeItem == 12696 and serverItem[12628]
		and not data.items[12628], "Demon Forged Breastplate is in the index, though its item comes from the server")
	check(SR.Recipes:GetRecipe(1292948) ~= nil and SR.Recipes:GetRecipe(1294289) ~= nil,
		"so are Forever's own crafts (Justice Greaves, Centaur Hoofwarmers)")
	-- Only what Forever has: the client's leftover Classic and Season of Discovery rows are dropped.
	check(SR.Recipes:GetRecipe(16960) == nil, "no Thorium Greatsword: Forever removed its plans, so nothing teaches it")
	check(SR.Recipes:GetRecipe(1224631) == nil and SR.Recipes:GetRecipe(1213492) == nil,
		"no Season of Discovery recipes (Scarlet Soldier's Helmet, Obsidian Reaver)")
	local blacksmithing = 0
	for _, row in pairs(data.recipes) do
		if row[1] == 164 then blacksmithing = blacksmithing + 1 end
	end
	check(blacksmithing == 424, "Blacksmithing has the 424 recipes of Forever's build 1.60.1.71619")
	M.items[12628] = { name = "Demon Forged Breastplate", quality = 3, icon = 132637, sellPrice = 20000 }
	M.pendingItems[12628] = true
	check(SR.Util.GetItemDisplay(12628).loading, "its name is asked from the client")
	M.RunTimers()
	check(SR.Util.GetItemDisplay(12628).name == "Demon Forged Breastplate" and SR.Prices:GetVendorSellPrice(12628) == 20000,
		"then its name and vendor price come from the client")
	check(SR.ItemSearch:Find("demon forged", 5)[1] == 12628, "and item search finds it")
	SR.UI:Show()
	SR.UI:SelectPage("recipes")
	PickProfession(164)
	M.RunTimers()
	check(RowFor(16667) ~= nil, "listed on the Recipes page")
	SR.UI:Hide()
	M.items[12628] = nil
end

step("soulbound reagents count as 0")
do
	local market = SR.DB:GetMarket()
	local persuader = SR.Recipes:GetRecipe(27830) -- Persuader: 15 Arcanite Bar, 10 Dark Iron Bar, 20 Essence of Undeath, 20 Dark Rune, 10 Devilsaur Leather, 2 Skin of Shadow
	check(SR.Prices:IsBound(12753) and not SR.Prices:IsBound(12360), "soulbound items come from the game data (Skin of Shadow, not Arcanite Bar)")
	M.items[60002] = { name = "Test Bound Reagent", quality = 1, icon = 134400, sellPrice = 0, bindType = 1 }
	check(SR.Prices:IsBound(60002) and not SR.Prices:IsBound(60001), "and from the client for items the data lacks")
	M.items[60002] = nil
	local reagentPrices = { [12360] = 5000, [11371] = 300, [12808] = 200, [20520] = 150, [15417] = 400 }
	for itemID, price in pairs(reagentPrices) do
		market.auction[itemID] = { price = price, quantity = 10, seen = time() }
	end
	market.auction[22384] = { price = 200000, quantity = 1, seen = time() } -- Persuader
	local expected = 15 * 5000 + 10 * 300 + 20 * 200 + 20 * 150 + 10 * 400
	local evaluation = SR.Recipes:Evaluate(persuader)
	check(evaluation.cost == expected and evaluation.bound, "Skin of Shadow counts as 0: the cost is the rest, marked as leaving it out")
	local skin
	for _, reagent in ipairs(evaluation.reagents) do
		if reagent.itemID == 12753 then skin = reagent end
	end
	check(skin and skin.unitCost == 0 and skin.source == "bound", "the reagent is priced 0, as soulbound")
	check(evaluation.auctionProfit ~= nil and evaluation.profit ~= nil and evaluation.rawCost == expected and evaluation.rawBound,
		"so the profits and the raw cost have values too")
	SR.DB.global.vendorPrices[12753] = { price = 100, seen = time() }
	evaluation = SR.Recipes:Evaluate(persuader)
	check(evaluation.cost == expected + 200 and not evaluation.bound, "a soulbound item a merchant sells keeps its price")
	SR.DB.global.vendorPrices[12753] = nil
	market.auction[15417] = nil
	evaluation = SR.Recipes:Evaluate(persuader)
	check(evaluation.cost == nil and evaluation.partialCost == expected - 4000, "a tradeable reagent without a price still leaves the cost unknown")
	market.auction[15417] = { price = 400, quantity = 10, seen = time() }

	-- The Recipes page: a lock before the cost, and the tooltip says why.
	SR.UI:Show()
	SR.UI:SelectPage("recipes")
	PickProfession(164)
	M.RunTimers()
	local row = RowFor(27830)
	local costText
	for _, column in ipairs(recipesPage.Table.columns) do
		if column.key == "cost" then costText = column.format(row.cost, row) end
	end
	check(row.bound and costText:find(SR.Recipes.BOUND_ICON .. " " .. SR.Util.FormatMoney(expected), 1, true), "a lock before the cost on the Recipes page")
	M.tooltipLines, M.tooltipTexts = {}, {}
	recipesPage.Table.config.onRowEnter(recipesPage.Table.ScrollBox.__active[1], row)
	local text = table.concat(M.tooltipLines, "\n")
	check(text:find("2 x Skin of Shadow|" .. SR.Recipes.BOUND_ICON .. " ", 1, true)
		and table.concat(M.tooltipTexts, "\n"):find(SR.L.BOUND_REAGENTS_HINT, 1, true),
		"the tooltip marks the soulbound reagent and explains")
	local plainRow = RowFor(2665) -- Coarse Sharpening Stone: nothing soulbound
	check(plainRow and not plainRow.bound, "other recipes have no lock")

	-- Buy lists leave soulbound reagents out.
	local list, added, _, bound = SR.BuyLists:AddRecipe(nil, persuader, 1)
	check(list and added == 5 and #bound == 1 and bound[1] == 12753 and not SR.BuyLists:GetItem(list, 12753),
		"buy lists leave out soulbound reagents and report them")
	SR.BuyLists:Delete(list.id)
	local onlyBound = { name = "Test Recipe", reagents = { { itemID = 12753, count = 1 } } }
	list, added = SR.BuyLists:AddRecipe(nil, onlyBound, 1)
	check(list == nil and added == 0 and not SR.BuyLists:FindByName("Test Recipe x1"), "no empty list when every reagent is soulbound")
	local rowFrame = recipesPage.Table.ScrollBox.__active[1]
	rowFrame.row = row
	M.Click(rowFrame, "RightButton")
	M.PickContextMenu("Add to a buy list...")
	M.PickContextMenu("New buy list")
	M.AcceptPopup("1")
	M.RunTimers()
	list = SR.BuyLists:FindByName("Persuader x1")
	check(list and OutputContains("Left out, soulbound: get them yourself (Skin of Shadow)."), "the menu says which were left out")
	SR.BuyLists:Delete(list.id)
	SR.UI:Hide()
	for itemID in pairs(reagentPrices) do
		market.auction[itemID] = nil
	end
	market.auction[22384] = nil
end

step("raw materials: crafting every step")
local forceful = SR.Recipes:GetRecipe(1255123) -- Forceful Medium Armor Kit: Medium Armor Kit, 2 Strange Dust, 2 Elixir of Lion's Strength
market.auction[2318] = { price = 10, quantity = 100, seen = time() }   -- Light Leather
market.auction[2319] = { price = 100, quantity = 100, seen = time() }  -- Medium Leather
market.auction[10940] = { price = 30, quantity = 100, seen = time() }  -- Strange Dust
market.auction[2454] = { price = 25, quantity = 100, seen = time() }   -- Elixir of Lion's Strength
local raw, steps = SR.Recipes:Breakdown(forceful, 1)
local function RawCount(list, itemID)
	for _, entry in ipairs(list) do
		if entry.itemID == itemID then return entry.count end
	end
end
check(#steps == 2 and steps[1].recipe.id == 20648 and steps[1].crafts == 4 and steps[2].recipe.id == 2165 and steps[2].crafts == 1,
	"intermediates, deepest first: 4 Medium Leather, then the Medium Armor Kit")
check(RawCount(raw, 2318) == 16 and RawCount(raw, 2320) == 1 and RawCount(raw, 10940) == 2 and RawCount(raw, 2454) == 2
	and not RawCount(raw, 2313) and not RawCount(raw, 2319), "down to 16 Light Leather, thread, dust and elixirs")
check(SR.Recipes:GetBreakdownProducer(2454, 165) == nil, "another profession's recipe isn't used unless the character knows it")
market.auction[2318] = nil
raw = SR.Recipes:Breakdown(forceful, 1)
check(RawCount(raw, 2319) == 4 and not RawCount(raw, 2934), "without a price for Light Leather, Medium Leather is bought instead")
market.auction[2318] = { price = 10, quantity = 100, seen = time() }
SR.DB.char.knownRecipes[2329] = true -- this character brews Elixir of Lion's Strength
for _, herb in ipairs({ 2449, 765, 3371 }) do market.auction[herb] = { price = 5, quantity = 100, seen = time() } end
raw = SR.Recipes:Breakdown(forceful, 1)
check(not RawCount(raw, 2454) and RawCount(raw, 2449) == 2, "known recipes of other professions are crafted too")
SR.DB.char.knownRecipes[2329] = nil
raw = SR.Recipes:Breakdown(forceful, 3)
check(RawCount(raw, 2318) == 48, "times the crafts")
local exactRaw = SR.Recipes:Breakdown(SR.Recipes:GetRecipe(2165), 0.5, true)
check(RawCount(exactRaw, 2318) == 8, "fractional amounts for prices")

local kitEval = SR.Recipes:Evaluate(SR.Recipes:GetRecipe(2165))
check(kitEval.cost == 4 * 100 + 10 and kitEval.rawCost == 16 * 10 + 10, "Raw cost: Medium Leather made from Light Leather")
check(#kitEval.steps == 1 and #kitEval.raw == 2, "with the steps and raw materials for the tooltip")
local boltEval = SR.Recipes:Evaluate(SR.Recipes:GetRecipe(2963))
check(boltEval.steps == nil and boltEval.rawCost == boltEval.cost, "nothing to break down: same as Cost")
local forcefulEval = SR.Recipes:Evaluate(forceful)
check(forcefulEval.rawCost == 16 * 10 + 10 + 2 * 30 + 2 * 25, "every step priced")

PickProfession(165) -- Leatherworking
M.RunTimers()
local kitRow = RowFor(2165)
check(kitRow.rawCost == kitEval.rawCost and kitRow.hasSteps, "Raw cost column on the Recipes page")
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row == kitRow then rowFrame = frame end
end
M.tooltipLines = {}
M.RunScript(rowFrame, "OnEnter")
local tooltipText = table.concat(M.tooltipLines, "\n")
check(tooltipText:find("16 x Light Leather|", 1, true) and tooltipText:find("Raw cost|", 1, true),
	"the tooltip shows the raw materials and their cost")
M.Click(rowFrame, "RightButton")
M.PickContextMenu("Add raw materials to a buy list...")
check(M.contextMenu.items[1].text == "Add raw materials to a buy list", "raw materials go to a buy list too")
M.PickContextMenu("New buy list")
M.AcceptPopup("2")
M.RunTimers()
local rawList = SR.BuyLists:FindByName("Medium Armor Kit x2 (raw)")
check(rawList and #rawList.items == 2 and SR.BuyLists:GetItem(rawList, 2318).quantity == 32
	and SR.BuyLists:GetItem(rawList, 2320).quantity == 2, "a list of raw materials, thread included")
check(M.lastPopup and M.lastPopup.text:find("Coarse Thread", 1, true), "with the vendor notice for the thread")
M.AcceptPopup()
local boltFrame
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row and frame.row.hasSteps == false then boltFrame = frame end
end
M.Click(boltFrame, "RightButton")
local hasRawOption = false
for _, item in ipairs(M.contextMenu.items) do
	if item.text == "Add raw materials to a buy list..." then hasRawOption = true end
end
check(not hasRawOption, "no raw option when nothing can be crafted")
SR.BuyLists:Delete(rawList.id)
for _, id in ipairs({ 2318, 2319, 10940, 2454, 2449, 765, 3371 }) do market.auction[id] = nil end
PickProfession(197)
M.RunTimers()

---------------------------------------------------------------------------
step("leveling planner")
local Planner = SR.Planner
local chance = Planner.SkillUpChance
local sample = { yellow = 25, gray = 50 }
check(chance(sample, 10) == 1 and chance(sample, 25) == 1, "orange and the start of yellow always skill up")
check(math.abs(chance(sample, 37.5) - 0.5) < 1e-9 and chance(sample, 50) == 0, "chance falls to 0 at grey")
check(chance({ yellow = 105, gray = 105 }, 104) == 1, "recipes without a yellow range are orange until grey")

local function Contiguous(plan)
	for index = 2, #plan.steps do
		if plan.steps[index].from ~= plan.steps[index - 1].to then return false end
	end
	return plan.steps[1].from == plan.from and plan.steps[#plan.steps].to == plan.to
end

local knownPlan = Planner:Plan(197, { from = 1, to = 50, availability = "known", resale = "none" })
check(Contiguous(knownPlan), "steps cover every point from start to target")
check(knownPlan.gaps == 0, "the starter recipes cover skill 1-50")
local sum = 0
for _, step in ipairs(knownPlan.steps) do
	sum = sum + step.cost
	check(step.crafts >= step.to - step.from, "at least one craft per point (" .. step.recipe.name .. ")")
	check(step.learn == nil, "known-only plans learn nothing")
end
check(sum == knownPlan.totalCost, "total = sum of the steps")
-- The first step is the cheapest recipe usable at skill 1 (all orange there).
local cheapest
for _, candidate in ipairs(Planner:Candidates(197, { availability = "known", resale = "none" })) do
	if candidate.recipe.learn <= 1 and not candidate.unpriced and (not cheapest or candidate.craftCost < cheapest) then
		cheapest = candidate.craftCost
	end
end
check(knownPlan.steps[1].candidate.craftCost == cheapest, "picks the cheapest craft per skill point")

local knownTo100 = Planner:Plan(197, { from = 1, to = 100, availability = "known" })
local trainerTo100 = Planner:Plan(197, { from = 1, to = 100, availability = "trainer" })
check(knownTo100.gaps > 0, "known recipes alone can't reach 100")
check(trainerTo100.gaps < knownTo100.gaps, "allowing trainer recipes fills the gaps")
local learns = 0
for _, step in ipairs(trainerTo100.steps) do
	if step.learn then
		learns = learns + 1
		check(step.learn.kind == "trainer", "trainer recipes marked to learn")
	end
end
check(learns > 0, "the plan says which recipes to learn")

local noResale = Planner:Plan(197, { from = 1, to = 50, availability = "known", resale = "none" })
local vendorResale = Planner:Plan(197, { from = 1, to = 50, availability = "known", resale = "vendor" })
check(vendorResale.totalCost <= noResale.totalCost, "counting vendor resale never makes the plan dearer")

M.bags[2589] = 10
local shoppingPlan = Planner:Plan(197, { from = 1, to = 50, availability = "known", resale = "none" })
local linen
for _, entry in ipairs(shoppingPlan.shopping) do
	if entry.itemID == 2589 then linen = entry end
end
check(linen and linen.have == 10 and linen.buy == math.max(0, linen.need - 10), "shopping list subtracts what's in the bags")
check(linen.unitCost == 50 and linen.source == "auction" and linen.total == linen.buy * 50, "priced at the cheapest source")

step("leveling planner: crafts that pay for themselves aren't free")
-- Leatherworking at 140 (prices from a real scan): Hillman's Shoulders (yellow at 130,
-- grey at 155) sell on the auction house for more than their materials; Hillman's
-- Leather Gloves (learnable at 145, grey at 170) cost more per craft but stay orange.
local plannerMarket = SR.DB:GetMarket()
local savedAuction = plannerMarket.auction
plannerMarket.auction = {}
for itemID, price in pairs({ [2319] = 109, [4233] = 488, [2321] = 97, [4251] = 1068, [4247] = 1058, [2318] = 21, [4232] = 330 }) do
	plannerMarket.auction[itemID] = { price = price, quantity = 100, seen = time() }
end
-- This is about ranking: the Gloves' learn level stays at 145 here (the guide shows 143).
SR.Recipes:GetRecipe(3764).learn = 145
local bestPlan = SR.Planner:Plan(165, { from = 140, to = 160, availability = "trainer", resale = "best" })
check(bestPlan.steps[1].recipe.name == "Hillman's Shoulders" and bestPlan.steps[1].to == 145,
	"Shoulders only until the Gloves can be learned")
check(bestPlan.steps[2].recipe.name == "Hillman's Leather Gloves" and bestPlan.steps[2].crafts < 30,
	"then the orange Gloves, not dozens of low-chance Shoulders sold at a profit")
local vendorPlan = SR.Planner:Plan(165, { from = 140, to = 160, availability = "trainer", resale = "vendor" })
check(vendorPlan.steps[2].recipe.name == "Hillman's Leather Gloves", "the same with vendor resale")
check(bestPlan.totalCost < vendorPlan.totalCost, "the plan still shows the real cost, auction sales included")
-- Profitable mode: no limit on what selling wins back.
local gainPlan = SR.Planner:Plan(165, { from = 140, to = 160, availability = "trainer", resale = "best", mode = "profitable" })
check(gainPlan.mode == "profitable" and bestPlan.mode == "cheapest", "plans say which mode made them")
check(gainPlan.steps[1].recipe.name == "Hillman's Shoulders" and gainPlan.steps[1].to == 155,
	"profitable: the Shoulders, which sell for more than they cost, for as long as they give points")
check(gainPlan.totalCost < 0 and gainPlan.totalCost < bestPlan.totalCost, "and the plan ends in profit, unlike the cheapest one")
-- Green gear takes more copies than can be sold, so it's only used when nothing
-- else gives the point. The Shoulders turn green at 143 (yellow 130, grey 155).
do
	local shoulders = bestPlan.steps[1].recipe
	M.itemClasses[shoulders.product] = 4
	M.itemClasses[bestPlan.steps[2].recipe.product] = 4
	for _, mode in ipairs({ "cheapest", "profitable" }) do
		local plan = SR.Planner:Plan(165, { from = 140, to = 160, availability = "trainer", resale = "best", mode = mode })
		for _, planStep in ipairs(plan.steps) do
			if planStep.recipe == shoulders then
				check(planStep.to <= 143 or planStep.green, mode .. ": no green gear while another recipe gives the point")
			end
		end
	end
	local onlyGreen = SR.Planner:Plan(165, { from = 143, to = 145, availability = "trainer", resale = "best" })
	check(onlyGreen.gaps == 0 and onlyGreen.steps[1].green, "green gear still fills points nothing else gives, and says so")
	M.itemClasses = {}
end
SR.Recipes:GetRecipe(3764).learn = 143
plannerMarket.auction = savedAuction

step("leveling planner: colours seen in the professions window")
-- Leatherworking at 145, as in the game: Hillman's Shoulders green, Hillman's Leather
-- Gloves orange, Medium Armor Kit grey (the game data says grey only at 105... and 145 > 105).
local savedSecond = M.professions[2]
M.professions[2] = { "Leatherworking", 136247, 145, 150, 0, 0, 165 }
local shoulders, gloves, kit = SR.Recipes:GetRecipe(3768), SR.Recipes:GetRecipe(3764), SR.Recipes:GetRecipe(2165)
local cloak = SR.Recipes:GetRecipe(3760) -- yellow 145, grey 165 in the game data
M.tradeSkill = { professionID = 165, name = "Leatherworking", recipes = { [3768] = true, [3764] = false, [2165] = true, [3760] = false },
	colors = { [3768] = { 2 }, [3764] = { 0, 1 }, [2165] = { 3 }, [3760] = { 0, 2 } } }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
local y, g = SR.Recipes:GetSkillLevels(gloves)
check(y == 146 and g == 170, "orange at 145: the Gloves turn yellow after 145, not at it")
y, g = SR.Recipes:GetSkillLevels(shoulders)
check(y == 130 and g == 155, "green at 145 agrees with the game data: nothing to correct")
local cy, cg, ups = SR.Recipes:GetSkillLevels(cloak)
check(cy == 146 and ups == 2, "orange, and two points per skill-up, as the window says")
-- Later, at 150, the window shows the Shoulders grey: grey at 150 at the latest, not 155.
M.professions[2] = { "Leatherworking", 136247, 150, 150, 0, 0, 165 }
M.tradeSkill.colors = { [3768] = { 3 } }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
y, g = SR.Recipes:GetSkillLevels(shoulders)
check(g == 150 and y == 130, "grey seen at 150: the Shoulders' grey level moves down to 150")
check(SR.Planner.SkillUpChance(shoulders, 150) == 0, "so the planner gives them no skill-ups at 150")
-- A recipe still orange where the data says yellow: green halfway moves with it.
SR.DB.global.recipeColors[2165] = nil
M.professions[2] = { "Leatherworking", 136247, 100, 150, 0, 0, 165 }
M.tradeSkill.colors = { [2165] = { 0 } }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
y, g = SR.Recipes:GetSkillLevels(kit)
check(y == 101 and g == 105, "orange at 100 where the data said yellow from 90")
SR.UI:OpenPage("recipes")
PickProfession(165)
M.RunTimers()
check(RowFor(2165).levelText:find("ff8040", 1, true), "the Recipes page colours it orange, like the game")
-- Two points per skill-up: half the crafts.
local plannerMarket2 = SR.DB:GetMarket()
local savedAuction2 = plannerMarket2.auction
plannerMarket2.auction = {}
for itemID, price in pairs({ [2319] = 109, [4233] = 488, [2321] = 97, [2318] = 21, [4232] = 330, [4234] = 300 }) do
	plannerMarket2.auction[itemID] = { price = price, quantity = 100, seen = time() }
end
local one = SR.Planner:Plan(165, { from = 146, to = 150, availability = "trainer", resale = "none" })
local cloakStep
for _, step in ipairs(one.steps) do
	if step.recipe == cloak then cloakStep = step end
end
check(cloakStep and cloakStep.crafts < cloakStep.to - cloakStep.from,
	"a recipe giving two points per skill-up is chosen, needing fewer crafts than points")
plannerMarket2.auction = savedAuction2
SR.DB.global.recipeColors = {}
M.tradeSkill = nil
M.professions[2] = savedSecond

step("leveling guide page")
SR.UI:OpenPage("guide")
local guidePage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "guide" then guidePage = page end
end
guidePage.skillLine = nil
SR.DB.settings.guide.profession = 197
SR.DB.settings.guide.availability = "trainer"
guidePage:Refresh()
check(guidePage.SkillLabel:GetText() == "Skill 75, plan up to" and guidePage.TargetInput:GetText() == tostring(SR.Planner:MaxSkill(197)),
	"plans from the character's skill to the profession's maximum")
local trainRows = {}
for _, row in ipairs(guidePage.Steps.rows) do
	if row.step.milestone then trainRows[#trainRows + 1] = row.name end
end
check(table.concat(trainRows, ",") == "Train Expert Tailoring,Train Artisan Tailoring",
	"training milestones for the ranks not trained yet (Tailoring 75/150: Journeyman done)")
local expertRow
for _, row in ipairs(guidePage.Steps.rows) do
	if row.name == "Train Expert Tailoring" then expertRow = row end
end
check(expertRow.from < 150 and expertRow.from > 149
	and expertRow.note:find("The trainer teaches it once your skill reaches 150; needed to go past it.", 1, true) == 1,
	"placed at 150, where Forever's trainers teach Expert")
check(expertRow.note:find("Only some trainers teach it: Josef Gregorian, Georgio Bolero.", 1, true)
	and expertRow.note:find("Requires character level 20.", 1, true), "says which trainers teach Expert, and the level")
check(expertRow.learnText:find("Trainer: Josef Gregorian (+1)", 1, true), "and names them in the 'How to get it' column")
local stepRows = guidePage.Steps.rows
local planRows = 0
for _, row in ipairs(stepRows) do
	if not row.step.milestone then planRows = planRows + 1 end
end
check(planRows == #guidePage.plan.steps and planRows > 0, "one row per step, plus training rows")
check(stepRows[1].current and stepRows[1].step.from == 75, "the current step is highlighted")
check(guidePage.Status:GetText():find("step 1 of", 1, true) or guidePage.Status:GetText():find("no usable recipe", 1, true), "status line")
do
	local frame = guidePage.Steps.ScrollBox.__active[1]
	local recipe = frame.row.step.recipe
	local knownBefore = SR.DB.char.knownRecipes[recipe.id]
	SR.DB.char.knownRecipes[recipe.id] = true
	M.openedRecipe = nil
	M.Click(frame)
	check(M.openedRecipe == nil, "a plain click on a guide step opens nothing")
	M.modifiers.shift = true
	M.Click(frame)
	M.modifiers.shift = false
	check(M.openedRecipe == recipe.id, "shift-click on a guide step opens its recipe")
	SR.DB.char.knownRecipes[recipe.id] = knownBefore
	SR.UI:OpenPage("guide")
end
check(#guidePage.Shopping.rows == #guidePage.plan.shopping, "shopping list shown")
M.RunScript(guidePage.Steps.ScrollBox.__active[1], "OnEnter")

guidePage.TargetInput:SetText("100")
M.RunScript(guidePage.TargetInput, "OnEnterPressed")
check(SR.DB.settings.guide.target == 100 and guidePage.plan.to == 100, "a new target re-plans")

M.professions[1][3] = 90 -- Tailoring skill went up
M.FireEvent("SKILL_LINES_CHANGED")
M.RunTimers()
check(guidePage.SkillLabel:GetText() == "Skill 90, plan up to", "re-plans when the skill goes up")
check(guidePage.plan.from == 90, "plan starts at the new skill")
M.professions[1][3] = 75
SR.DB.settings.guide.target = nil

local function TrainRowNames()
	local names = {}
	for _, row in ipairs(guidePage.Steps.rows) do
		if row.step.milestone then names[#names + 1] = row.name end
	end
	return table.concat(names, ",")
end
M.professions[1][3], M.professions[1][4] = 150, 150 -- at the cap, Expert not trained
M.FireEvent("SKILL_LINES_CHANGED")
M.RunTimers()
check(TrainRowNames() == "Train Expert Tailoring,Train Artisan Tailoring",
	"at exactly the cap (150/150) the next rank's training row is still shown")
M.professions[1][4] = 225 -- Expert trained
M.FireEvent("SKILL_LINES_CHANGED")
M.RunTimers()
check(TrainRowNames() == "Train Artisan Tailoring", "once trained (150/225) the row goes")
M.professions[1][3], M.professions[1][4] = 75, 150
M.FireEvent("SKILL_LINES_CHANGED")
M.RunTimers()
M.bags[2589] = nil

step("leveling guide: static route and modes")
do
-- Trainer recipes have no learn level in the client data (the generator puts the
-- yellow one): a guide crafting them earlier shows they can be learned by then.
local headband = SR.Recipes:GetRecipe(10507) -- Nightscape Headband: yellow 200, in the guide from 185
check(headband.learn == 185 and headband.yellow == 200 and not headband.learnExact,
	"a trainer recipe can be learned by the skill the guide first crafts it at")
check(SR.Recipes:GetRecipe(19082).learn == 265, "exact learn levels are kept")
local gloves = SR.Recipes:GetRecipe(3764) -- yellow 145, grey 170
check(SR.Recipes:GetGreenLevel(gloves) == 157, "green from halfway between yellow and grey, rounded down")
local early = SR.Planner:Plan(165, { from = 185, to = 190, availability = "trainer" })
local usable = false
for _, candidate in ipairs((SR.Planner:Candidates(165, { availability = "trainer" }))) do
	usable = usable or (candidate.recipe == headband and candidate.recipe.learn <= 185)
end
check(usable and early.gaps == 0, "so the price-based plans can use it while it's orange")
local routes = SR.GuideRoutes
for _, skillLine in ipairs({ 171, 164, 185, 333, 202, 129, 165, 197 }) do
	local plan = SR.Planner:Plan(skillLine, { from = 1, to = 300, mode = "static" })
	check(plan.mode == "static" and plan.gaps == 0, "the route of " .. skillLine .. " covers 1-300")
	for _, step in ipairs(plan.steps) do
		check(step.recipe.skillLine == skillLine and step.crafts > 0 and step.to > step.from,
			"route step of " .. skillLine .. " at " .. step.from)
	end
end
local whole = SR.Planner:Plan(197, { from = 1, to = 300, mode = "static" })
check(whole.steps[1].recipe.id == 2963 and whole.steps[1].crafts == routes[197][1][4]
	and whole.steps[2].recipe.id == 8776 and whole.steps[2].to == 55, "the route's recipes, ranges and counts, in order")
local begun = SR.Planner:Plan(197, { from = 40, to = 60, mode = "static" })
local linenBelt = routes[197][2]
check(begun.steps[1].recipe.id == 8776 and begun.steps[1].from == 40
	and begun.steps[1].crafts == math.ceil(linenBelt[4] * 15 / 25 - 1e-9), "a step already begun needs the share left")
check(begun.steps[2].from == 55 and begun.steps[2].to == 60, "and the last one stops at the target")
local savedCloth = M.bags[2589]
M.bags[2589] = 0
local early = SR.Planner:Plan(197, { from = 1, to = 55, mode = "static" })
local needs = {}
for _, entry in ipairs(early.shopping) do
	needs[entry.itemID] = entry.need
end
check(needs[2996] == nil and needs[2589] == 2 * routes[197][1][4] and #early.steps[2].intermediates == 0,
	"bolts made in the first step aren't bought or made again for the second")
M.bags[2589] = savedCloth
-- 280-300 offers Runecloth Shoulders or the Wizardweave Turban: the cheaper now.
local routeMarket = SR.DB:GetMarket()
local routeAuction = routeMarket.auction
local function Choose(expensive)
	routeMarket.auction = {}
	for _, itemID in ipairs({ 14048, 14227, 8170, 14341, 11176, 7910 }) do
		routeMarket.auction[itemID] = { price = itemID == expensive and 100000 or 10, quantity = 100, seen = time() }
	end
	return SR.Planner:Plan(197, { from = 280, to = 300, mode = "static" }).steps[1].recipe.id
end
check(Choose(11176) == 18449 and Choose(14227) == 18450, "of the recipes a step offers, the cheapest one")
routeMarket.auction = routeAuction
check(SR.Planner:Plan(393, { from = 1, to = 50, mode = "static" }).mode == "cheapest", "no route: planned from prices")

guidePage.skillLine = nil
SR.DB.settings.guide.profession = 197
local savedTarget = SR.DB.settings.guide.target
SR.DB.settings.guide.target = nil
M.PickDropdown(guidePage.ModeDropdown, 3)
check(SR.DB.settings.guide.mode == "static" and guidePage.plan.mode == "static", "the mode dropdown picks the static guide")
local titles = {}
for _, name in ipairs({ "Profession", "Mode", "Availability", "Resale", "Spec" }) do
	titles[#titles + 1] = guidePage[name .. "Dropdown"].Title:GetText()
end
check(table.concat(titles, ",") == table.concat({ SR.L["Profession"], SR.L["Mode"], SR.L["Recipes to use"], SR.L["Resale"], SR.L["Specialization"] }, ","),
	"every dropdown says what it chooses")
check(not guidePage.AvailabilityDropdown:IsShown() and guidePage.ResaleDropdown:IsShown(),
	"recipe availability doesn't apply to a fixed route")
check(guidePage.Status:GetText():find("wow-professions.com", 1, true), "and the route is credited")
check(#guidePage.Steps.rows > 0 and #guidePage.Shopping.rows == #guidePage.plan.shopping, "its steps and shopping list shown")
local savedResale = SR.DB.settings.guide.resale
SR.DB.settings.guide.resale = "none"
M.PickDropdown(guidePage.ModeDropdown, 2)
check(SR.DB.settings.guide.mode == "profitable" and guidePage:Resale() == "best" and SR.DB.settings.guide.resale == "none",
	"profitable sells the results somewhere, without changing the saved choice")
check(guidePage.AvailabilityDropdown:IsShown(), "and uses the recipe availability")
M.PickDropdown(guidePage.ModeDropdown, 1)
check(guidePage.plan.mode == "cheapest" and guidePage:Resale() == "none", "cheapest again")
SR.DB.settings.guide.resale = savedResale
SR.DB.settings.guide.target = savedTarget
guidePage:Refresh()
end

step("leveling guide: ranks with special training")
do
local trainingNpcs = {
	[8125] = { name = "Dirge Quikcleave", spawns = { [1637] = { { 52.0, 28.0 } } }, friendlyToFaction = "AH" },
	[9001] = { name = "Wulan", spawns = { [1637] = { { 20.0, 30.0 } } }, friendlyToFaction = "H" },
	[9002] = { name = "Shandrina", spawns = { [1519] = { { 40.0, 40.0 } } }, friendlyToFaction = "A" },
	[9003] = { name = "Josef Gregorian", spawns = { [1637] = { { 60.0, 60.0 } } }, friendlyToFaction = "H" },
	[3363] = { name = "Magar", spawns = { [1637] = { { 63.0, 49.0 } } }, friendlyToFaction = "H" },
}
rawset(_G, "LibQuestieDB", {
	RequireContract = function(version) return version == 4 end,
	Item = { Get = function(id, key)
		if id == 16072 and key == "vendors" then return { 9002, 9001 } end -- Expert Cookbook
	end },
	Npc = { Get = function(id, key) return trainingNpcs[id] and trainingNpcs[id][key] end },
	Quest = { Get = function(id, key)
		if id == 6610 and key == "startedBy" then return { { 8125 } } end
		if id == 6610 and key == "name" then return "Clamlette Surprise" end
	end },
	Object = { Get = function() return nil end },
})
rawset(_G, "QuestieLoader", { ImportModule = function(_, name)
	if name == "Townsfolk" then return { professionTrainers = { [197] = { 3363, 9003 } } } end
	return { GetUiMapIdByAreaId = function(_, areaID) return areaID == 1637 and 85 or nil end }
end })
SR.Sources:ResetCache()
M.level = 30
guidePage.skillLine = 185
SR.DB.settings.guide.profession = 185
guidePage:Refresh()
local function GuideRow(rows, name)
	for _, row in ipairs(rows) do
		if row.name == name then return row end
	end
end
local cookExpert = GuideRow(guidePage.Steps.rows, "Train Expert Cooking")
check(cookExpert and cookExpert.from > 124 and cookExpert.from < 125, "Expert Cooking's book is usable at 125, before the cap")
check(cookExpert.learnText:find("Book: ", 1, true) and cookExpert.note:find("Trainers don't teach it: it's learned from a book", 1, true),
	"Expert Cooking comes from a book")
local cookArtisan = GuideRow(guidePage.Steps.rows, "Train Artisan Cooking")
check(cookArtisan.learnText:find("Quest: Clamlette Surprise", 1, true) and cookArtisan.learnText:find("ffff4040", 1, true),
	"Artisan Cooking is a quest, in red below the level it needs")
check(cookArtisan.note:find("Requires character level 35.", 1, true) and cookArtisan.note:find("Available once your skill reaches 225", 1, true),
	"its note gives the level")
local artisanFrame
for _, frame in ipairs(guidePage.Steps.ScrollBox.__active) do
	if frame.row == cookArtisan then artisanFrame = frame end
end
M.RunScript(artisanFrame, "OnEnter")
M.Click(artisanFrame.cells[4].Button)
local trainingPopup = SilkRoadSourceFrame
check(trainingPopup:IsShown() and trainingPopup.__title == "Train Artisan Cooking", "clicking it opens where to go")
local popupRows = trainingPopup.Table.rows
check(#popupRows == 1 and popupRows[1].source.name == "Dirge Quikcleave" and popupRows[1].source.kind == "quest"
	and popupRows[1].source.detail == "Clamlette Surprise", "the quest giver, from QuestieDB")
check(SR.Sources:CanWaypoint(popupRows[1].source), "with a waypoint")
trainingPopup:Hide()
local bookSources = SR.Sources:GetTrainingSources(185, cookExpert.step.requirement)
check(#bookSources == 2 and bookSources[1].name == "Wulan" and bookSources[2].hostile, "the book's vendors, own faction first")
M.level = 60
guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197
guidePage:Refresh()
local tailorExpert = GuideRow(guidePage.Steps.rows, "Train Expert Tailoring")
local trainerSources = SR.Sources:GetTrainingSources(197, tailorExpert.step.requirement)
check(#trainerSources == 2 and trainerSources[1].name == "Josef Gregorian" and trainerSources[1].zone == "Orgrimmar"
	and trainerSources[2].name == "Georgio Bolero" and not trainerSources[2].zone,
	"only the named trainers: from Questie's list when it has them, else just the name")
check(not tailorExpert.learnText:find("ffff4040", 1, true), "no red once the character is high enough")
guidePage.skillLine = 356
SR.DB.settings.guide.profession = 356
guidePage:Refresh()
local fishExpert = GuideRow(guidePage.GatherSteps.rows, "Train Expert Fishing")
check(fishExpert and fishExpert.zones:find("Book: ", 1, true), "Fishing's Expert book shows in the gathering view too")
for _, frame in ipairs(guidePage.GatherSteps.ScrollBox.__active) do
	if frame.row == fishExpert then
		M.RunScript(frame, "OnEnter")
		M.Click(frame)
	end
end
check(SilkRoadSourceFrame:IsShown() and SilkRoadSourceFrame.__title == "Train Expert Fishing", "and opens where to get it")
SilkRoadSourceFrame:Hide()
rawset(_G, "LibQuestieDB", nil)
rawset(_G, "QuestieLoader", nil)
SR.Sources:ResetCache()
guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197
guidePage:Refresh()
end

step("leveling guide: specializations")
do
local tribalRecipe
for recipeID, row in pairs(SR.StaticData.recipes) do
	if row[11] == 10660 and (not tribalRecipe or recipeID < tribalRecipe) then tribalRecipe = recipeID end
end
check(tribalRecipe and SR.Recipes:GetRecipe(tribalRecipe).requires == 10660, "recipes whose item needs a specialization say which")
local function Uses(spell)
	for _, candidate in ipairs(SR.Planner:Candidates(165, { availability = "drop", specialization = spell })) do
		if candidate.recipe.id == tribalRecipe then return true end
	end
	return false
end
check(not Uses(nil) and not Uses(10656), "the planner leaves them out without that specialization")
check(Uses(10660), "and uses them with it")
M.knownSpells[10660] = true
check(Uses(nil), "or when the character has it")
check(SR.Recipes:GetSpecialization(165).key == "tribal", "the character's own is the default choice")
M.knownSpells[10660] = nil

guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197
guidePage:Refresh()
check(not guidePage.SpecDropdown:IsShown(), "no specialization selector for Tailoring")
guidePage.skillLine = 165
SR.DB.settings.guide.profession = 165
guidePage:Refresh()
check(guidePage.SpecDropdown:IsShown(), "Leatherworking gets the selector")
local function SpecRow()
	for _, row in ipairs(guidePage.Steps.rows) do
		if row.step.milestone and row.name:find("Specialization", 1, true) then return row end
	end
end
check(SpecRow() == nil, "no specialization step until one is chosen")
M.PickDropdown(guidePage.SpecDropdown, 4) -- none, Dragonscale, Elemental, Tribal
check(SR.DB.char.specializations[165] == "tribal", "choosing one is saved for the character")
local specRow = SpecRow()
check(specRow and specRow.name == "Specialization: Tribal Leatherworking" and specRow.from > 224 and specRow.from < 225,
	"its quest becomes a step at 225")
check(specRow.learnText:find("Quest: Tribal Leatherworking", 1, true)
	and specRow.note:find("Before it: the quest chain that starts with Wild Leather Armor.", 1, true)
	and specRow.note:find("Requires character level 40.", 1, true), "with the quest, the chain before it and the level")
local specSources = SR.Sources:GetTrainingSources(165, specRow.step.requirement)
check(#specSources == 4 and specSources[1].name == "Wild Leather Armor" and specSources[3].name == "Tribal Leatherworking",
	"where to go: the chain's first quest, then the specialization's")
M.knownSpells[10660] = true
guidePage:Refresh()
check(SpecRow() == nil, "the step goes once the character has it")
M.knownSpells[10660] = nil
M.PickDropdown(guidePage.SpecDropdown, 1)
check(SR.DB.char.specializations[165] == "none" and SR.Recipes:GetSpecialization(165) == nil, "'No specialization' plans without one")
SR.DB.char.specializations[165] = nil
guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197
guidePage:Refresh()
end

step("gathering guides")
local Gathering = SR.Gathering
check(Gathering:KindOf(186) == "mining" and Gathering:KindOf(393) == "skinning" and Gathering:KindOf(197) == nil, "gathering professions recognised")

local mining = Gathering:Plan("mining", 1, 300)
check(not mining.hasNodeData, "no node locations without GatherMate2")
check(table.concat(mining.steps[1].zones, ",") == "Durotar,Duskwood,Silverpine Forest,Redridge Mountains",
	"zones from SilkRoad's own list without GatherMate2: Horde and contested only")
check(mining.steps[1].zoneIDs[1] == 1411, "with their map IDs")
check(M.loadAddOnCalls[1] == "GatherMate2_Data", "tries to load GatherMate2's data")
local miningTargets = {}
for _, gatherStep in ipairs(mining.steps) do miningTargets[#miningTargets + 1] = gatherStep.targets[1] end
check(table.concat(miningTargets, ",") == "Copper Vein,Tin Vein,Silver Vein,Iron Deposit,Gold Vein,Mithril Deposit,Truesilver Deposit,Small Thorium Vein,Rich Thorium Vein",
	"one bracket per best node, from copper to rich thorium")
check(mining.steps[2].from == 65 and mining.steps[2].to == 75, "brackets start at each node's requirement")
check(mining.steps[2].note == "needs 65; orange until 90, yellow until 115", "skill-up colours in the note")
check(#mining.steps[3].targets >= 2, "nodes still yellow are suggested too")

rawset(_G, "GatherMateData2MineDB", {
	[1411] = { [1] = 201, [2] = 201, [3] = 202 }, -- Durotar
	[1413] = { [1] = 201 },                       -- The Barrens
	[1429] = { [1] = 201, [2] = 201, [3] = 201 }, -- Elwynn Forest (Alliance)
})
local located = Gathering:Plan("mining", 1, 70)
check(located.hasNodeData, "node locations from GatherMate2's data")
check(located.steps[1].zones[1] == "Durotar (2 nodes)" and located.steps[1].zones[2] == "The Barrens (1 nodes)",
	"zones ranked by node count")
for _, zone in ipairs(located.steps[1].zones) do
	check(not zone:find("Elwynn", 1, true), "the other faction's zones are left out")
end
rawset(_G, "GatherMateData2MineDB", nil)
Gathering:ResetCache()

check(Gathering.MaxSkinnableLevel(50) == 15 and Gathering.MaxSkinnableLevel(100) == 20 and Gathering.MaxSkinnableLevel(200) == 40,
	"skinnable level from skill")
local skinning = Gathering:Plan("skinning", 1, 300)
check(#skinning.steps == 6 and skinning.steps[1].targets[1] == "Beasts level 1-10", "skinning brackets from the data")
check(table.concat(skinning.steps[1].zones, ",") == "Mulgore,Durotar,Tirisfal Glades,The Barrens,Moonglade", "skinning zones for this faction")
M.faction = "Alliance"
local alliancePeacebloom = Gathering:Plan("herbalism", 1, 15).steps[1]
check(table.concat(alliancePeacebloom.zones, ",") == "Dun Morogh,Elwynn Forest,Teldrassil,Darkshore", "an Alliance character gets Alliance zones")
local allianceCopper = Gathering:Plan("mining", 1, 65).steps[1]
check(table.concat(allianceCopper.zones, ",") == "Westfall,Duskwood,Loch Modan,Redridge Mountains", "and Alliance mining zones")
local allianceSkinning = Gathering:Plan("skinning", 1, 10).steps[1]
check(table.concat(allianceSkinning.zones, ",") == "Dun Morogh,Elwynn Forest,Teldrassil,Darkshore,Moonglade", "and Alliance skinning zones")
M.faction = "Horde"
check(skinning.steps[2].targets[1] == "Beasts level 11-20" and skinning.steps[2].from == 10 and skinning.steps[2].to == 100, "11-20 beasts up to skill 100")
for _, zone in ipairs(skinning.steps[1].zones) do
	check(zone ~= "Elwynn Forest" and zone ~= "Dun Morogh" and zone ~= "Teldrassil", "skinning zones of this faction")
end
local fishing = Gathering:Plan("fishing", 1, 300)
check(#fishing.steps == 4 and fishing.steps[1].zones[1] == "Durotar", "fishing brackets and zones")

SR.UI:OpenPage("guide")
guidePage.skillLine = 186
SR.DB.settings.guide.profession = 186
guidePage:Refresh()
check(guidePage.GatherSteps:IsShown() and not guidePage.Steps:IsShown() and not guidePage.Shopping:IsShown(), "gathering view replaces the crafting plan")
check(not guidePage.AvailabilityDropdown:IsShown(), "no recipe options for gathering")
local gatherRows, gatherTrain = 0, 0
for _, row in ipairs(guidePage.GatherSteps.rows) do
	if row.step.milestone then gatherTrain = gatherTrain + 1 else gatherRows = gatherRows + 1 end
end
check(gatherRows == 9 and gatherTrain == 3, "one row per bracket, plus all three training ranks (not learned)")
check(guidePage.Status:GetText():find("You don't have this profession", 1, true), "not learned: plan from 1")
check(guidePage.Summary:GetText():find("GatherMate2", 1, true), "suggests GatherMate2 for zones")
M.RunScript(guidePage.GatherSteps.ScrollBox.__active[1], "OnEnter")
guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197
guidePage:Refresh()
check(guidePage.Steps:IsShown() and not guidePage.GatherSteps:IsShown(), "back to the crafting plan for Tailoring")

step("gathering locations on the map")
rawset(_G, "GatherMateData2MineDB", {
	[1411] = { [4000500000] = 201, [4200520000] = 201, [8000100000] = 201, [3000300000] = 202 }, -- Durotar
	[1413] = { [5000500000] = 201 },                                                          -- The Barrens
})
Gathering:ResetCache()
local x, y = Gathering:NodeSpot("mining", 201, 1411)
check(x == 0.4 and y == 0.5, "densest spot: the copper vein closest to the average position")
check(Gathering:NodeSpot("mining", 201, 1429) == nil, "no spot where there are no nodes")
guidePage.skillLine = 186
SR.DB.settings.guide.profession = 186
guidePage:Refresh()
local copperRow = guidePage.GatherSteps.ScrollBox.__active[1]
check(copperRow.row.step.nodeID == 201 and #copperRow.row.step.zoneIDs == 2, "the step knows its node and zones")
M.RunScript(copperRow, "OnEnter")
M.Click(copperRow)
check(M.contextMenu and M.contextMenu.items[1].text == "Show on the map", "several zones: a menu to pick one")
M.PickContextMenu(1)
local waypoint = M.waypoints[#M.waypoints]
check(M.openedMap == 1411, "the world map opens on the zone")
check(waypoint.uiMapID == 1411 and waypoint.x == 0.4 and waypoint.y == 0.5, "with a waypoint at the densest spot")
check(OutputContains("Copper Vein in Durotar: waypoint set (40.0, 50.0)."), "confirmed in chat")
local skinningStep = Gathering:Plan("skinning", 1, 25).steps[1]
skinningStep.zoneIDs = { skinningStep.zoneIDs[1] }
skinningStep.zones = { skinningStep.zones[1] }
local waypointsBefore = #M.waypoints
guidePage:ShowStepOnMap(skinningStep, copperRow)
check(M.openedMap == skinningStep.zoneIDs[1] and #M.waypoints == waypointsBefore, "one zone: straight to the map, no waypoint for creatures")
rawset(_G, "GatherMateData2MineDB", nil)
Gathering:ResetCache()
guidePage.skillLine = 197
SR.DB.settings.guide.profession = 197

---------------------------------------------------------------------------
step("where to farm: the data")
do
	local data = SR.GatheringData
	for _, kind in ipairs({ "mining", "herbalism" }) do
		for _, node in ipairs(data.nodes[kind]) do
			check(data.yields[node[1]] and #data.yields[node[1]] > 0, "every node says what it gives: " .. node[2])
		end
	end
	for nodeID, yields in pairs(data.yields) do
		check(Gathering:FindNode(nodeID) ~= nil, "yields only for known nodes: " .. nodeID)
		for _, itemID in ipairs(yields) do
			check(SR.StaticData.items[itemID] ~= nil, "node yields are items of the game data: " .. itemID)
		end
	end
	for _, tiers in ipairs({ data.leather, data.cloth }) do
		for itemID, levels in pairs(tiers) do
			check(SR.StaticData.items[itemID] ~= nil and levels[1] < levels[2], "leather and cloth tiers are game items: " .. itemID)
		end
	end
	check(SR.StaticData.items[2770][1] == "Copper Ore" and data.yields[201][1] == 2770, "a copper vein gives copper ore first")
end

step("where to farm: ore, stone and gems")
local Farming = SR.Farming
do
	local copper = Farming:GetSources(2770)
	check(#copper == 4 and copper[1].kind == "node" and copper[1].name == "Copper Vein" and not copper[1].secondary,
		"copper ore: copper veins, in the four best zones")
	check(copper[1].zone == "Durotar" and copper[1].mapID == 1411 and copper[1].label == "Mining",
		"zones of this faction from SilkRoad's list, under the profession's name")
	check(copper[1].x == nil and copper[1].note == "Needs Mining 1 (you don't have it).", "no spot without GatherMate2; the skill it needs")
	local stone = Farming:GetSources(2835)
	check(#stone == 4 and stone[1].secondary and stone[1].name == "Copper Vein", "rough stone: from some copper veins")
	local jade = Farming:GetSources(1529)
	local jadeNodes = {}
	for _, source in ipairs(jade) do jadeNodes[source.name] = true end
	check(jadeNodes["Tin Vein"] and jadeNodes["Iron Deposit"] and jadeNodes["Gold Vein"] and not jadeNodes["Copper Vein"],
		"a gem from every node that gives it")

	rawset(_G, "GatherMateData2MineDB", {
		[1411] = { [4000500000] = 202, [4200520000] = 202, [3900490000] = 202, [3000300000] = 201 }, -- Durotar
		[1413] = { [5000500000] = 202 },                                         -- The Barrens
	})
	Gathering:ResetCache()
	M.professions[2] = { "Mining", 136248, 50, 75, 0, 0, 186 }
	local tin = Farming:GetSources(2771)
	check(#tin == 2 and tin[1].zone == "Durotar" and tin[1].nodes == 3 and tin[2].zone == "The Barrens",
		"with GatherMate2: the zones with most nodes")
	check(math.abs(tin[1].x - 40) < 1e-9 and math.abs(tin[1].y - 50) < 1e-9, "and the densest spot")
	check(tin[1].note == "Needs Mining 65 (you have 50).", "the skill against the character's")
	M.professions[2] = { "Mining", 136248, 70, 75, 0, 0, 186 }
	check(Farming:GetSources(2771)[1].note == "Needs Mining 65.", "enough skill")

	-- Subzones come from the map's painted areas: (40, 50) in Durotar is in
	-- Razormane Grounds (area 816) in the generated data.
	check(SR.Places:AreaAt(1411, 40, 50) == 816 and SR.Places:AreaAt(1411, 1, 99) == nil, "the subzone at a spot")
	M.areas[816] = "Razormane Grounds"
	check(SR.Places:Describe(1411, 40, 50) == "Razormane Grounds", "named in the client's language")
	check(SR.Places:Describe(1411, 90, 10) == "the north-east" and SR.Places.Direction(52, 48) == "the middle"
		and SR.Places.Direction(50, 95) == "the south", "elsewhere, a direction")
	SR.SourcePopup:ShowItem(2771)
	local popup = SilkRoadSourceFrame
	check(popup:IsShown() and popup.__title == "Where to farm Tin Ore", "the window says what it's for")
	check(popup.Table.rows[1].kindLabel == "Mining" and popup.Table.rows[1].location == "Durotar (Razormane Grounds)",
		"rows: profession, node and where they are")
	check(popup.Info:GetText() == "No auction price yet.", "and what buying it would take")
	check(popup.Footer:GetText() == SR.L.FARM_NO_QUESTIE, "Questie suggested for creatures and vendors")
	M.RunScript(popup.Table.ScrollBox.__active[1], "OnEnter")
	check(GameTooltip:IsShown(), "a tooltip with the details")
	local mapPanel = popup.MapPanel
	check(SR.SourcePopup.selected == popup.Table.rows[1].source and mapPanel.Map.mapID == 1411,
		"the first zone is on the map beside the list")
	check(mapPanel.Map.shownPins == 4 and mapPanel.Caption:GetText() == "3 nodes, all in one camp: Razormane Grounds.",
		"every node there, and where they are")
	check(mapPanel.Map.shownOverlays == 12 and mapPanel.Map.overlayTextures[1].__texture == 8073637,
		"the map's painted areas drawn, explored or not")
	M.openedMap = nil
	local waypointsBefore = #M.waypoints
	M.Click(popup.Table.ScrollBox.__active[2])
	check(SR.SourcePopup.selected.zone == "The Barrens" and mapPanel.Map.mapID == 1413 and mapPanel.Map.shownPins == 2,
		"clicking another zone shows that one")
	check(M.openedMap == nil and #M.waypoints == waypointsBefore, "without opening the world map or setting a waypoint")
	M.Click(mapPanel.Waypoint)
	local waypoint = M.waypoints[#M.waypoints]
	check(waypoint.uiMapID == 1413 and math.abs(waypoint.x - 0.5) < 1e-9 and math.abs(waypoint.y - 0.5) < 1e-9,
		"Set waypoint marks the spot")
	check(OutputContains("Waypoint set: Tin Vein (The Barrens 50.0, 50.0)."), "confirmed in chat")
	popup:Hide()
	rawset(_G, "GatherMateData2MineDB", nil)
	Gathering:ResetCache()
	SR.SourcePopup:ShowItem(2771)
	check(mapPanel.Map.mapID == 1437 and mapPanel.Map.shownPins == 0 and mapPanel.Caption:GetText() == SR.L.MAP_NEEDS_GATHERMATE
		and not mapPanel.Waypoint:IsEnabled(), "without GatherMate2: the zone, and how to see the nodes")
	SR.SourcePopup:ShowItem(4234)
	check(mapPanel.Caption:GetText() == "Anywhere in the zone: look for creatures of those levels.", "creatures: the whole zone")
	popup:Hide()
	M.professions[2] = { "Enchanting", 136244, 40, 75, 0, 0, 333 }
end

step("where to farm: leather and cloth")
do
	check(Farming.SkinningSkillFor(15) == 50 and Farming.SkinningSkillFor(20) == 100 and Farming.SkinningSkillFor(40) == 200,
		"skinning skill for a creature level")
	check(Gathering.MaxSkinnableLevel(Farming.SkinningSkillFor(35)) == 35, "the inverse of the skinnable level")
	local leather = Farming:GetSources(4234) -- Heavy Leather, beasts 25-45
	check(leather[1].kind == "skinning" and leather[1].name == "Beasts level 25-45" and leather[1].skill == 125,
		"leather: beasts of its levels, and the skill to skin them")
	for _, source in ipairs(leather) do
		check(Gathering:ZoneAllowed(source.mapID), "in zones of this faction")
	end
	local zones = {}
	for _, source in ipairs(Farming:GetSources(2589)) do zones[#zones + 1] = source.zone end
	check(table.concat(zones, ",") == "Silverpine Forest,The Barrens,Durotar,Mulgore",
		"linen: humanoids in the zones that best match its levels")
	check(Farming:GetSources(2589)[1].kind == "humanoids", "listed as a drop")
	local runecloth = Farming:ZonesForLevels(46, 60)
	check(#runecloth == 4, "four zones for runecloth")
	for _, mapID in ipairs(runecloth) do
		check(mapID ~= 1450, "a zone for every level (Moonglade) never matches best")
	end

	-- Beasts known to be worth skinning: their zones first, with their spawns.
	local npcs = {
		[1022] = { name = "Mottled Scytheclaw", minLevel = 25, maxLevel = 26, spawns = { [11] = { { 40, 40 }, { 42, 41 } } } },
		[2089] = { name = "Giant Wetlands Crocolisk", minLevel = 25, maxLevel = 26, spawns = { [11] = { { 41, 43 } } } },
		[682] = { name = "Stranglethorn Tiger", minLevel = 32, maxLevel = 33, spawns = { [33] = { { 30, 20 }, { 31, 22 } } } },
		[3098] = { name = "Mottled Boar", minLevel = 1, maxLevel = 2, spawns = { [14] = { { 50, 50 } } } }, -- too low
		[9999] = { name = "Not In The List", minLevel = 30, maxLevel = 30, spawns = { [11] = { { 10, 10 } } } },
	}
	rawset(_G, "LibQuestieDB", {
		RequireContract = function(version) return version == 4 end,
		Item = { Get = function() return nil end },
		Npc = { Get = function(id, key) return npcs[id] and npcs[id][key] end },
		Quest = { Get = function() return nil end },
		Object = { Get = function() return nil end },
	})
	rawset(_G, "QuestieLoader", { ImportModule = function()
		return { GetUiMapIdByAreaId = function(_, areaID) return ({ [11] = 1437, [33] = 1434, [14] = 1411 })[areaID] end }
	end })
	SR.Sources:ResetCache()
	local heavy = Farming:GetSources(4234)
	check(heavy[1].mapID == 1437 and #heavy[1].points == 3
		and table.concat(heavy[1].creatures, ",") == "Mottled Scytheclaw,Giant Wetlands Crocolisk",
		"skinning: the zone with most spawns of the listed beasts of those levels first")
	check(heavy[1].x == 42 and heavy[1].y == 41 and #heavy[1].camps == 1, "its waypoint at the densest spawn")
	check(heavy[2].mapID == 1434 and #heavy[2].points == 2, "then the next zone with them")
	local seen = {}
	for i = 3, #heavy do
		if heavy[i].kind == "skinning" then
			check(not heavy[i].points and not seen[heavy[i].mapID] and heavy[i].mapID ~= 1437 and heavy[i].mapID ~= 1434,
				"then other zones of those levels, each once, without spots")
			seen[heavy[i].mapID] = true
		end
	end
	SR.SourcePopup:ShowItem(4234)
	local panel = SilkRoadSourceFrame.MapPanel
	check(panel.Map.mapID == 1437 and panel.Map.shownPins == 4, "the map shows their spawns and the waypoint")
	SilkRoadSourceFrame:Hide()
	rawset(_G, "LibQuestieDB", nil)
	rawset(_G, "QuestieLoader", nil)
	SR.Sources:ResetCache()
end

step("where to farm: creatures, vendors and recipes")
do
	local npcs = {
		[100] = { name = "Dustwind Harpy", minLevel = 14, maxLevel = 15, spawns = {
			[17] = { { 30.0, 40.0 }, { 32.0, 41.0 }, { 31.0, 44.0 }, { 70.0, 70.0 } }, -- a camp, and one far away
			[1637] = { { 20.0, 20.0 } },                                             -- and in a second zone
		} },
		[101] = { name = "Witchwing Harpy", minLevel = 16, maxLevel = 16, spawns = { [17] = { { 35.0, 45.0 } } } },
		[102] = { name = "Defias Pillager", minLevel = 14, maxLevel = 15, spawns = { [1519] = { { 50.0, 50.0 } } } },
		[103] = { name = "Kali Remik", subName = "Trade Supplies", spawns = { [1637] = { { 60.0, 50.0 } } }, friendlyToFaction = "H" },
	}
	local itemData = {
		[2321] = { npcDrops = { 102, 100, 101 }, vendors = { 103 } },
		[2589] = { npcDrops = { 100, 101, 102 } }, -- cloth: humanoids by level instead
		[2770] = { objectDrops = { 1731 } },        -- ore: QuestieDB lists the veins as containers
	}
	rawset(_G, "LibQuestieDB", {
		RequireContract = function(version) return version == 4 end,
		Item = { Get = function(id, key) return itemData[id] and itemData[id][key] end },
		Npc = { Get = function(id, key) return npcs[id] and npcs[id][key] end },
		Quest = { Get = function() return nil end },
		Object = { Get = function(id, key)
			if id == 1731 then return ({ name = "Copper Vein", spawns = { [17] = { { 10.0, 10.0 } } } })[key] end
		end },
	})
	rawset(_G, "QuestieLoader", { ImportModule = function(_, name)
		assert(name == "ZoneDB", "unexpected Questie module")
		return { GetUiMapIdByAreaId = function(_, areaID) return areaID == 17 and 1413 or nil end }
	end })
	SR.Sources:ResetCache()
	local thread = Farming:GetSources(2321)
	local kinds = {}
	for i, source in ipairs(thread) do kinds[i] = source.kind .. ":" .. (source.zone or "?") end
	check(table.concat(kinds, ",") == "dropzone:The Barrens,drop:The Barrens,drop:The Barrens,drop:Orgrimmar,drop:Stormwind City,vendor:Orgrimmar",
		"by zone, the zone with most spawns first; a row for all its creatures, then each; vendors last")
	check(thread[1].name == "2 creatures that drop it" and thread[1].detail == "level 14-16" and #thread[1].points == 5
		and table.concat(thread[1].creatures, ",") == "Dustwind Harpy,Witchwing Harpy", "the zone row: every creature's spawns there")
	check(thread[2].name == "Dustwind Harpy" and thread[2].detail == "level 14-15" and #thread[2].points == 4
		and thread[3].detail == "level 16", "each creature with its levels and its spawns in that zone")
	check(thread[4].name == "Dustwind Harpy" and #thread[4].points == 1, "a creature in two zones gets a row in each")
	check(#thread[2].camps == 2 and thread[2].camps[1].count == 3 and thread[2].camps[2].count == 1,
		"spawns close together are one camp, the biggest first")
	check(thread[2].x == 32 and thread[2].y == 41, "the waypoint goes to the spawn in the middle of the biggest camp")
	local place = SR.Places:Describe(1413, 32, 41)
	check(thread[2].place == place and thread[2].location == "The Barrens (" .. place .. ")", "and the row says where that is")
	check(thread[6].detail == "Trade Supplies", "vendors keep their title")

	SR.SourcePopup:ShowItem(2321)
	local mapPanel = SilkRoadSourceFrame.MapPanel
	check(SR.SourcePopup.selected == thread[1] or SR.SourcePopup.selected.kind == "dropzone", "the zone row first")
	check(mapPanel.Map.mapID == 1413 and mapPanel.Map.shownPins == 6, "every spawn, and the biggest camp")
	local view = mapPanel.Map
	local dot, waypoint = view.pins[2].dot, view.pins[1].dot
	local anchor = dot.__points.CENTER
	check(dot.__atlas == "CircleMask" and dot:IsShown(), "dots are a disc atlas the client has, tinted")
	check(anchor[2] == view.Canvas and math.abs(anchor[4] - 0.30 * view.canvasWidth) < 1e-9
		and math.abs(anchor[5] + 0.40 * view.canvasHeight) < 1e-9, "placed by the map's own size")
	check(math.abs(waypoint.__points.CENTER[4] - 0.32 * view.canvasWidth) < 1e-9 and waypoint.__width == 11,
		"the waypoint's dot comes first, so the dot limit never drops it")
	local campPlaces = {}
	for _, camp in ipairs(SR.SourcePopup.selected.camps) do campPlaces[#campPlaces + 1] = ("%s (%d)"):format(camp.place, camp.count) end
	check(mapPanel.Caption:GetText() == ("5 spawns in 2 camps: %s. The large dot is the biggest camp."):format(table.concat(campPlaces, ", ")),
		"the caption names the camps and how many spawn in each")
	M.RunScript(SilkRoadSourceFrame.Table.ScrollBox.__active[1], "OnEnter")
	check(GameTooltip:IsShown(), "the zone row's tooltip lists its creatures")
	M.Click(SilkRoadSourceFrame.Table.ScrollBox.__active[2])
	check(SR.SourcePopup.selected.name == "Dustwind Harpy" and mapPanel.Map.shownPins == 5,
		"one creature: its spawns and its waypoint")
	SilkRoadSourceFrame:Hide()
	local camps = SR.Places:Camps({ { 10, 10 }, { 12, 10 }, { 14, 10 }, { 50, 50 }, { 52, 52 } })
	check(#camps == 2 and camps[1].count == 3 and camps[1].x == 12 and camps[2].count == 2, "camps chain spots within reach")
	rawset(_G, "QuestieLoader", nil)
	local linen = Farming:GetSources(2589)
	for _, source in ipairs(linen) do
		check(source.kind ~= "drop", "cloth isn't listed creature by creature")
	end
	for _, source in ipairs(Farming:GetSources(2770)) do
		check(source.kind == "node", "ore veins aren't listed again as containers")
	end

	local bolt = Farming:GetSources(2996)
	check(#bolt == 1 and bolt[1].kind == "craft" and bolt[1].recipe.id == 2963 and bolt[1].location == "Tailoring 1",
		"crafted items: the recipes that make them")
	SR.SourcePopup:ShowItem(2996)
	local popup = SilkRoadSourceFrame
	check(popup.Footer:GetText() == SR.L.FARM_FOOTER, "with Questie, how to use the window")
	M.Click(popup.Table.ScrollBox.__active[1])
	check(popup.__title == "Bolt of Linen Cloth", "clicking a recipe shows where to learn it")
	popup:Hide()

	-- Buying it instead.
	SR.DB:GetMarket().auction[2321] = { price = 120, quantity = 35, seen = time() }
	SR.DB.global.vendorPrices[2321] = { price = 90, seen = time() }
	check(Farming:Describe(2321) == "Auction house: 0g 1s 20c each, 35 on sale.\nVendors always sell it, for 0g 0s 90c.",
		"the auction price, how many are on sale, and a vendor that always sells it")
	SR.DB:GetMarket().auction[2321] = nil
	SR.DB.global.vendorPrices[2321] = nil
	rawset(_G, "LibQuestieDB", nil)
	SR.Sources:ResetCache()
end

step("where to farm: from menus, pages and the slash command")
do
	local popup = SilkRoadSourceFrame
	SR.UI:ShowRecipeMenu(SR.Recipes:GetRecipe(2963), UIParent)
	M.PickContextMenu("Where to farm the materials...")
	check(M.contextMenu.items[1].text == "Where to farm", "the recipe menu lists the materials")
	M.PickContextMenu("Linen Cloth")
	check(popup:IsShown() and popup.__title == "Where to farm Linen Cloth", "and opens where to farm the one picked")
	popup:Hide()

	SR.UI:OpenPage("buylists")
	local list = SR.BuyLists:Create("Farm test")
	SR.BuyLists:AddItem(list.id, 2770, 20)
	local selectedBefore = SR.DB.settings.buyLists.selected
	SR.DB.settings.buyLists.selected = list.id
	buyPage:Refresh()
	M.Click(buyPage.Items.ScrollBox.__active[1], "RightButton")
	M.PickContextMenu("Where to farm it")
	check(popup:IsShown() and popup.__title == "Where to farm Copper Ore", "from a buy list item's menu")
	popup:Hide()
	SR.BuyLists:Delete(list.id)
	SR.DB.settings.buyLists.selected = selectedBefore

	SR.UI:OpenPage("prices")
	local prices
	for _, page in ipairs(SR.UI:GetPages()) do
		if page.id == "prices" then prices = page end
	end
	prices:Lookup(2447)
	check(prices.Panel.Farm:IsShown(), "the Price Database offers it for the item looked up")
	M.Click(prices.Panel.Farm)
	check(popup:IsShown() and popup.__title == "Where to farm Peacebloom" and popup.Table.rows[1].kindLabel == "Herbalism",
		"and opens it")
	popup:Hide()
	-- Back to a page with nothing looked up, for the Price Database steps.
	prices.itemID = nil
	table.remove(SR.DB.global.recentLookups, 1)
	prices:Refresh()
	check(not prices.Panel.Farm:IsShown(), "no button without an item")

	SR.UI:OpenPage("guide")
	guidePage:Refresh()
	local shoppingRow = guidePage.Shopping.ScrollBox.__active[1]
	check(shoppingRow ~= nil, "the leveling guide has a shopping list")
	M.RunScript(shoppingRow, "OnEnter")
	M.Click(shoppingRow)
	check(popup:IsShown() and popup.__title == "Where to farm " .. shoppingRow.row.name, "clicking a shopping list item opens it")
	popup:Hide()

	SlashCmdList.SILKROAD("farm copper ore")
	check(popup:IsShown() and popup.__title == "Where to farm Copper Ore", "/silkroad farm <name>")
	popup:Hide()
	SlashCmdList.SILKROAD("farm 2772")
	check(popup:IsShown() and popup.__title == "Where to farm Iron Ore", "/silkroad farm <item ID>")
	popup:Hide()
	SlashCmdList.SILKROAD("farm Not A Real Item")
	check(OutputContains("No item called Not A Real Item."), "unknown items say so")
	SlashCmdList.SILKROAD("farm")
	check(OutputContains("Name the item"), "and the command says how to use it")
end

---------------------------------------------------------------------------
step("price database")
SR.UI:OpenPage("prices")
local pricesPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "prices" then pricesPage = page end
end
check(pricesPage.Panel.Hint:IsShown(), "lookup hint before any search")
pricesPage.Input:SetText("2589")
M.RunScript(pricesPage.Input, "OnEnterPressed")
check(pricesPage.itemID == 2589, "lookup by item ID")
check(pricesPage.lines.vendorSell.Value:GetText() == "0g 0s 13c", "vendor sell price shown")
check(pricesPage.lines["provider:silkroad"].Value:GetText():find("0g 0s 50c", 1, true), "own scan price shown")
check(pricesPage.lines["provider:auctionator"].Value:GetText():find("Not installed", 1, true), "Auctionator reported missing")
check(pricesPage.lines.onSale.Value:GetText():find("^200  .*seen 2 min ago"), "how many were on sale in the last scan, and when")
SR.DB:GetMarket().auction[2589].quantity = 0
pricesPage:RefreshResult()
check(pricesPage.lines.onSale.Value:GetText():find("None in the last scan", 1, true), "none listed in the last completed scan")
SR.DB:GetMarket().auction[2589].quantity = 200
pricesPage:Lookup("Hearthstone")
check(pricesPage.itemID == 6948, "lookup by cached item name")
check(pricesPage.lines.vendorSell.Value:GetText():find("Can't be sold", 1, true), "unsellable items say so")
M.Type(pricesPage.Input, "light le")
check(pricesPage.Suggestions:IsShown() and pricesPage.Suggestions.items[1] == 2318, "suggestions while typing here too")
M.Click(pricesPage.Suggestions.rows[1])
check(pricesPage.itemID == 2318 and not pricesPage.Suggestions:IsShown(), "picking a suggestion looks it up")
pricesPage:Lookup("light leather")
check(pricesPage.itemID == 2318, "a full name from the game data is found, cached or not")
pricesPage:Lookup("Not A Real Item")
check(pricesPage.lookupFailed and pricesPage.Panel.Hint:IsShown(), "unknown names explain the failure")

step("shift-click into the lookup box")
pricesPage.Input:SetFocus()
ChatFrameUtil.InsertLink("|cffffffff|Hitem:2996::::::::60:::::|h[Bolt of Linen Cloth]|h|r")
check(pricesPage.itemID == 2996, "linked item looked up")
pricesPage.Input:ClearFocus()

step("items that are still loading")
M.items[60001] = { name = "Test Cloak", quality = 1, icon = 132492, sellPrice = 50 } -- not in the generated data
M.pendingItems[60001] = true
pricesPage:Lookup(60001)
check(pricesPage.Panel.Name:GetText() == "Loading item data...", "loading placeholder")
M.RunTimers() -- delivers GET_ITEM_INFO_RECEIVED, then the debounced refresh
M.RunTimers()
check(pricesPage.Panel.Name:GetText():find("Test Cloak", 1, true), "refreshes when the item arrives")

step("item data loaded by others doesn't refresh pages")
local originalRefresh = pricesPage.Refresh
local refreshes = 0
pricesPage.Refresh = function(...)
	refreshes = refreshes + 1
	return originalRefresh(...)
end
for itemID = 100001, 100500 do -- e.g. an auction scan or bags loading items
	M.FireEvent("GET_ITEM_INFO_RECEIVED", itemID, true)
end
M.RunTimers()
check(refreshes == 0, "500 unrelated item loads cause no refresh")
pricesPage.Refresh = originalRefresh

step("recent lookups instead of the full scan data")
check(pricesPage.Summary:GetText() == "SilkRoad scan data on Test Realm: 3 items, last scan 2 min ago.", "scan data summarised in one line")
local recent = SR.DB.global.recentLookups
check(table.concat(recent, ",") == "60001,2996,6948,2589", "lookups remembered, most recent first, failed ones skipped")
check(#pricesPage.Table.rows == 4 and pricesPage.Table.rows[1].itemID == 60001, "recent lookups listed in order")
check(pricesPage.Table.rows[3].price == nil and pricesPage.Table.rows[4].price == 50, "rows show the scanned price when there is one")
pricesPage:Lookup(2589)
check(table.concat(recent, ",") == "2589,60001,2996,6948", "looking an item up again moves it to the top")
M.Click(pricesPage.Table.ScrollBox.__active[3])
check(pricesPage.itemID == 2996 and recent[1] == 2996, "clicking a recent row looks it up")
for itemID = 50001, 50025 do
	M.items[itemID] = { name = "Test Item " .. itemID, quality = 1, icon = 134400, sellPrice = 1 }
	pricesPage:Lookup(itemID)
end
check(#recent == 20 and recent[1] == 50025, "at most 20 recent lookups kept")
for itemID = 50001, 50025 do
	M.items[itemID] = nil
end
for i = #recent, 1, -1 do
	recent[i] = nil
end

---------------------------------------------------------------------------
step("Auctionator integration")
rawset(_G, "Auctionator", { API = { v1 = {
	GetAuctionPriceByItemID = function(caller, itemID)
		assert(caller == "SilkRoad", "Auctionator caller ID")
		if itemID == 2320 then return 30 end
		if itemID == 2589 then return 70 end
	end,
	GetAuctionAgeByItemID = function(caller, itemID)
		return itemID == 2320 and 0 or 3
	end,
} } })
local price, source = SR.Prices:GetAuctionPrice(2320)
check(price == 30 and source == "auctionator", "falls back to Auctionator when own scans lack a price")
price, source = SR.Prices:GetAuctionPrice(2589)
check(price == 50 and source == "silkroad", "auto prefers own scans")
SR:SetSetting("priceSource", "auctionator")
price, source = SR.Prices:GetAuctionPrice(2589)
check(price == 70 and source == "auctionator", "preferred source wins when it has a price")
check(SR.Prices:GetProvider("auctionator"):GetAgeText(2320) == "seen today", "Auctionator age text")
_G.Auctionator.API.v1.GetAuctionPriceByItemID = function() error("broken addon") end
price, source = SR.Prices:GetAuctionPrice(2589)
check(price == 50 and source == "silkroad", "a failing Auctionator call falls back safely")
SR:SetSetting("priceSource", "auto")
rawset(_G, "Auctionator", nil)

---------------------------------------------------------------------------
step("settings")
SR.UI:OpenPage("settings")
local settingsPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "settings" then settingsPage = page end
end
local minimapCheck, tooltipModeDropdown, dataAgeCheck, quantityCheck, tooltipRecipesDropdown, professionPricesCheck, lootSpaceCheck, scaleSlider, cutSlider, sourceDropdown = unpack(settingsPage.controls, 2) -- after the theme
check(lootSpaceCheck:GetChecked() == false, "the full-bags helper is off by default")
check(dataAgeCheck:GetChecked() == false, "the tooltip data age line is off by default")
M.Click(dataAgeCheck)
check(SR:GetSetting("tooltipDataAge") == true, "the data age checkbox turns it on")
M.Click(dataAgeCheck)
check(SR:GetSetting("tooltipDataAge") == false, "and off")
check(quantityCheck:GetChecked() == false, "the tooltip on-sale line is off by default")
M.Click(quantityCheck)
check(SR:GetSetting("tooltipQuantity") == true, "the on-sale checkbox turns it on")
M.Click(quantityCheck)
check(SR:GetSetting("tooltipQuantity") == false, "and off")
check(professionPricesCheck:GetChecked() == true, "prices in the professions window are on by default")
check(SR:GetSetting("tooltipRecipes") == "learned", "tooltips list learned recipes and favorites by default")
M.PickDropdown(tooltipRecipesDropdown, 4)
check(SR:GetSetting("tooltipRecipes") == "all", "the tooltip recipes selector")
M.PickDropdown(tooltipRecipesDropdown, 3)
check(SR:GetSetting("tooltipMode") == "single", "tooltip prices for one item by default")
M.PickDropdown(tooltipModeDropdown, 4)
check(SR:GetSetting("tooltipMode") == "both", "the tooltip mode selector")
M.PickDropdown(tooltipModeDropdown, 2)
check(minimapCheck:GetChecked() == true, "minimap checkbox reflects the setting")
M.Click(minimapCheck)
check(SR:GetSetting("minimap.hide") == true and not SilkRoadMinimapButton:IsShown(), "minimap button hidden")
M.Click(minimapCheck)
check(SilkRoadMinimapButton:IsShown(), "minimap button shown again")
scaleSlider.Slider:SetValue(1.2500001)
check(SR:GetSetting("window.scale") == 1.25, "scale slider stores a rounded value")
cutSlider.Slider:SetValue(3)
check(SR:GetSetting("auctionCutPercent") == 3, "auction cut slider")
M.RunTimers()
M.PickDropdown(sourceDropdown, 3)
check(SR:GetSetting("priceSource") == "auctionator", "price source dropdown")
M.PickDropdown(sourceDropdown, 1)
check(SR:GetSetting("priceSource") == "auto", "price source back to automatic")

---------------------------------------------------------------------------
step("launchers")
SR.UI:Hide()
SilkRoad_OnAddonCompartmentClick("SilkRoad", "LeftButton")
check(SR.UI:IsShown(), "compartment left-click opens")
SilkRoad_OnAddonCompartmentClick("SilkRoad", "LeftButton")
check(not SR.UI:IsShown(), "compartment left-click closes")
SilkRoad_OnAddonCompartmentClick("SilkRoad", "RightButton")
check(SR.UI.currentPageID == "settings", "compartment right-click opens settings")
SilkRoad_OnAddonCompartmentEnter("SilkRoad", UIParent)
SilkRoad_OnAddonCompartmentLeave("SilkRoad", UIParent)
M.Click(SilkRoadMinimapButton, "LeftButton")
check(not SR.UI:IsShown(), "minimap button toggles")
M.RunScript(SilkRoadMinimapButton, "OnDragStart")
M.RunScript(SilkRoadMinimapButton, "OnUpdate")
M.RunScript(SilkRoadMinimapButton, "OnDragStop")
-- The mock minimap centre is (1000, 700) and the cursor (1100, 800): 45 degrees.
check(math.abs(SR:GetSetting("minimap.angle") - 45) < 0.01, "dragging stores the angle")

step("window geometry")
SR.UI:Show()
M.RunScript(SilkRoadMainFrame, "OnDragStop")
check(SR.DB.settings.window.point ~= nil, "position saved after moving")
SlashCmdList.SILKROAD("reset")
check(SR.DB.settings.window.point == nil and SR.DB.settings.window.scale == 1, "reset restores defaults")

step("Blizzard options panel")
local panel = M.settingsCategory.frame
check(panel ~= nil, "options panel frame registered")

step("slash commands")
SlashCmdList.SILKROAD("help")
check(OutputContains("/silkroad minimap"), "help lists commands")
check(OutputContains("/silkroad scan"), "help lists the scan command")
SlashCmdList.SILKROAD("version")
check(OutputContains("0.10.0"), "version command")
SlashCmdList.SILKROAD("bogus")
check(OutputContains("Unknown command:"), "unknown commands are reported")
SlashCmdList.SILKROAD("debug")
check(SR:GetSetting("debug") == true, "debug toggled on")
SR:Debug("hello")
check(OutputContains("hello"), "debug output printed")
SlashCmdList.SILKROAD("debug")
SlashCmdList.SILKROAD("minimap")
check(not SilkRoadMinimapButton:IsShown(), "/silkroad minimap hides the button")
SlashCmdList.SILKROAD("  MINIMAP  ")
check(SilkRoadMinimapButton:IsShown(), "commands are case- and space-insensitive")

step("escape closes")
SR.UI:Show()
SilkRoadMainFrame:Hide()
check(not SR.UI:IsShown(), "hidden by the client")
SR.UI:Toggle()
check(SR.UI:IsShown() and SR.UI.currentPageID == "settings", "reopens on the last page")
SR.UI:Hide()

---------------------------------------------------------------------------
step("auction house tab")
local LibAHTab = LibStub("LibAHTab-1-0")
check(not LibAHTab:DoesIDExist("SilkRoad"), "no tab before the auction house UI loads")
M.LoadAuctionHouseUI()
check(LibAHTab:DoesIDExist("SilkRoad"), "tab created when Blizzard_AuctionHouseUI loads")
local ahPanel = SilkRoadAuctionHousePanel
check(not ahPanel:IsShown(), "tab content starts hidden")

step("automatic summary scan when the auction house opens")
M.browse = {
	{ 2589, 45, 25 },      -- Linen Cloth: 25 listed, 45c each at the lowest
	{ 4306, 380, 10 },     -- Silk Cloth
	{ 4306, 420, 1, 25 },  -- Silk Cloth again (another item level): quantities add up
	{ 2589, 0, 3, 5 },     -- no price: ignored
	{ 99999, 5, 1 },       -- an item that doesn't exist: ignored
}
for i = 1, 1200 do -- enough rows for three pages
	M.browse[#M.browse + 1] = { 2320, 20 + (i % 7), 1, 100 + i } -- Coarse Thread, 20-26c
end
SR.DB:GetMarket().lastScan = time() - 900 -- the last completed scan was 15 minutes ago
local scanStartedAt = time()
M.OpenAuctionHouse()
check(SR.Scanner.isAuctionHouseOpen, "scanner knows the auction house is open")
check(M.browseRequests == 0, "the automatic scan waits a moment after opening")
M.RunTimers()
check(M.browseRequests == 1 and M.browseMoreRequests == 2, "one empty search, then the remaining pages")
check(M.replicateRequests == 0, "SilkRoad never sends a full (replicate) scan request itself")
local market = SR.DB:GetMarket()
local auction = market.auction
check(auction[2589].price == 45 and auction[2589].quantity == 25, "lowest price and total quantity")
check(auction[4306].price == 380 and auction[4306].quantity == 11, "rows of the same item are combined")
check(auction[2320].price == 20 and auction[2320].quantity == 1200, "results spread over several pages")
check(auction[99999] == nil, "items that don't exist are ignored")
check(auction[2996].price == 300 and auction[2996].quantity == 0, "items missing from the scan keep their price with quantity 0")
check(market.lastScan == scanStartedAt, "scan time saved")
check(market.lastScanStats.items == 3 and market.lastScanStats.listings == nil, "scan statistics saved")
check(market.lastScanStats.variants == 1203, "every kept row counts as a variant (item levels, suffixes)")
check(OutputContains("Auction scan complete: 3 items, 1,203 variants ("), "completion reported in chat, with the variants")
check(SR.Prices:GetAuctionPrice(2589) == 45, "the price layer serves the new prices")
check(SR.Scanner.state == "idle", "scanner idle after the scan")
M.FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
M.RunTimers()
check(SR.Scanner.state == "idle" and CountOutput("Auction scan complete") == 1, "stray result events while idle are ignored")

step("scans can be retried at any time")
M.CloseAuctionHouse()
M.Advance(300)
M.OpenAuctionHouse()
M.RunTimers()
check(M.browseRequests == 1, "no automatic scan within 15 minutes of a completed one")
LibAHTab:SetSelected("SilkRoad")
check(ahPanel:IsVisible(), "selecting the tab shows SilkRoad's panel")
check(AuctionHouseFrame.__title == "SilkRoad", "auction house title follows the tab")
check(ahPanel.ScanButton:IsEnabled() and ahPanel.Cooldown:GetText():find("Ready to scan", 1, true), "the scan button is ready: no cooldown")
check(ahPanel.LastScan:GetText() == "Last scan: 5 min ago", "last scan time shown")
check(ahPanel.ScanDetail:GetText() == "3 items, 1,203 variants on Test Realm", "scan statistics shown, with the variants")
check(ahPanel.AutoScan:GetChecked(), "automatic scan checkbox reflects the setting")
M.browse[1] = { 2589, 40, 20 } -- Linen Cloth now 40c
M.Click(ahPanel.ScanButton)
check(SR.Scanner.state == "waiting" and ahPanel.Progress:IsShown(), "progress shown while waiting for the auction house")
check(ahPanel.Progress.Text:GetText() == "Waiting for the auction house...", "waiting text")
check(not ahPanel.ScanButton:IsEnabled() and ahPanel.Cooldown:GetText() == "Scanning...", "no second scan while one runs")
SlashCmdList.SILKROAD("scan")
check(OutputContains("A scan is already running.") and M.browseRequests == 2, "the scan command says one is running")
local pageProgress = {}
SR:RegisterCallback("SCAN_STATUS", function(_, state, progress)
	if state == "processing" then pageProgress[#pageProgress + 1] = progress end
end)
M.RunTimers()
-- Progress is measured against the last scan's 3 items: capped while pages arrive.
check(#pageProgress == 2 and pageProgress[1] == 0.95, "progress shown while the pages arrive")
check(auction[2589].price == 40 and SR.Scanner.state == "idle", "manual scan updates prices")
check(not ahPanel.Progress:IsShown() and ahPanel.ScanButton:IsEnabled(), "progress hidden and the button ready again")
SlashCmdList.SILKROAD("scan")
M.RunTimers()
check(M.browseRequests == 3 and CountOutput("Auction scan complete") == 3, "and scanning again right away works too")

step("a failed scan saves nothing and can be retried")
local lastScanBefore = market.lastScan
M.Advance(60)
M.browse[1] = { 2589, 35, 20 }
M.browseFails = true
M.Click(ahPanel.ScanButton)
M.RunTimers()
check(SR.Scanner.state == "idle" and OutputContains("couldn't answer the scan"), "the auction house's failure answer ends the scan")
check(auction[2589].price == 40 and market.lastScan == lastScanBefore, "a failed scan isn't saved and doesn't count as a scan")
check(ahPanel.ScanButton:IsEnabled(), "the button is ready to retry")
M.Click(ahPanel.ScanButton)
M.RunTimers()
check(auction[2589].price == 35 and market.lastScan == lastScanBefore + 60, "the retry completes")

step("a search in the auction house stops the scan")
M.browse[1] = { 2589, 33, 20 }
M.Click(ahPanel.ScanButton)
C_AuctionHouse.SendBrowseQuery({ searchString = "linen", sorts = {} }) -- the player searches
check(SR.Scanner.state == "idle" and OutputContains("another auction house search replaced its results"),
	"another search replacing the results stops the scan")
M.RunTimers()
check(auction[2589].price == 35, "the other search's results aren't saved")

step("the search throttle")
M.ahSearchThrottled = true
local requestsBefore = M.browseRequests
M.Click(ahPanel.ScanButton)
check(SR.Scanner.state == "waiting" and M.browseRequests == requestsBefore, "waits for the throttle before searching")
M.ahSearchThrottled = false
M.FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
M.RunTimers()
check(M.browseRequests == requestsBefore + 1 and auction[2589].price == 33, "searches once the throttle is ready")

step("closing the auction house cancels a scan")
M.browse[1] = { 2589, 30, 20 }
check(SR.Scanner:StartScan(false), "scan started")
M.CloseAuctionHouse()
check(SR.Scanner.state == "idle" and OutputContains("Auction scan cancelled"), "scan cancelled on close")
M.RunTimers() -- the answer arrives after closing and is ignored
check(auction[2589].price == 33, "a cancelled scan saves nothing")
SR.Scanner:StartScan(false)
check(OutputContains("Open the auction house to scan it."), "scanning needs the auction house open")

step("no answer from the auction house")
M.OpenAuctionHouse()
M.RunTimers()
M.browseSilent = true
SR.Scanner:StartScan(false)
M.Advance(50)
check(SR.Scanner.state == "waiting", "still waiting before the timeout")
M.Advance(15)
check(SR.Scanner.state == "idle" and OutputContains("stopped answering the scan"), "gives up and explains it")
M.browseSilent = false

step("full scans started by other addons are recorded")
M.replicate = {
	{ 2589, 20, 600 }, -- Linen Cloth, 30c each
	{ 2589, 5, 300 },  -- Linen Cloth, 60c each
	{ 4306, 1, 380 },  -- Silk Cloth
	{ 2589, 3, 0 },    -- bid only: ignored
}
for i = 1, 1500 do -- enough listings to need two batches
	M.replicate[#M.replicate + 1] = { 2320, 1, 21 }
end
local completedBefore = CountOutput("Auction scan complete")
C_AuctionHouse.ReplicateItems() -- e.g. Auctionator's replicate scan
check(SR.Scanner.state == "waiting" and OutputContains("started by another addon"), "another addon's request noticed")
M.RunTimers()
check(auction[2589].price == 30 and auction[2589].quantity == 25 and auction[2320].quantity == 1500, "prices from another addon's scan saved")
check(CountOutput("Auction scan complete") == completedBefore + 1 and OutputContains("3 items from 1,503 auctions"), "recorded once")
LibAHTab:SetSelected("SilkRoad")
check(ahPanel.ScanDetail:GetText() == "3 items from 1,503 auctions on Test Realm", "full scans show their auction count")
check(M.replicateRequests == 1, "SilkRoad sent no request of its own")
M.ahThrottled = true
C_AuctionHouse.ReplicateItems() -- another addon's request that goes unanswered
local noAnswerBefore = CountOutput("stopped answering")
M.Advance(61)
check(SR.Scanner.state == "idle" and CountOutput("stopped answering") == noAnswerBefore,
	"an unanswered request from another addon times out quietly (that addon reports it)")
M.ahThrottled = false

step("automatic scan can be turned off")
M.CloseAuctionHouse()
M.Advance(900)
M.Click(ahPanel.AutoScan)
check(SR:GetSetting("autoScan") == false, "checkbox turns automatic scans off")
requestsBefore = M.browseRequests
M.OpenAuctionHouse()
M.RunTimers()
check(M.browseRequests == requestsBefore, "no automatic scan when turned off")
SR:SetSetting("autoScan", true)
M.CloseAuctionHouse()
M.OpenAuctionHouse()
M.RunTimers()
check(M.browseRequests == requestsBefore + 1, "automatic scan once the last completed one is 15 minutes old")
M.RunTimers()

step("buy lists in the auction house")
check(LibAHTab:DoesIDExist("SilkRoadBuyLists"), "a Buy Lists tab in the auction house")
M.OpenAuctionHouse()
M.RunTimers()
SR.DB.settings.buyLists.selected = boltList.id
LibAHTab:SetSelected("SilkRoadBuyLists")
local buyTab = SR.BuyListsTab
check(SilkRoadBuyListsPanel:IsVisible() and #buyTab.Items.rows == 1, "the selected list's items")
check(buyTab.Card.Hint:IsShown(), "hint until an item is picked")
M.ahListings[2589] = { { 5, 40, own = 5 }, { 12, 45 }, { 100, 60 } }
M.Click(buyTab.Items.ScrollBox.__active[1])
check(SR.AuctionBuyer.state == "searching" and M.ahSearches[#M.ahSearches] == 2589, "clicking an item searches it")
M.RunTimers()
check(SR.AuctionBuyer.state == "ready" and SR.AuctionBuyer:GetAvailable() == 112, "results without the player's own auctions")
check(buyTab.Card.Quantity:GetText() == "20", "quantity defaults to what's left")
check(buyTab.Card.Cost:GetText():find("20 cost about", 1, true), "estimated cost")
check(buyTab.Card.BuyButton:GetText() == "Buy 20" and buyTab.Card.BuyButton:IsEnabled(), "Buy button")
M.Click(buyTab.Card.BuyButton)
check(M.ahPending and M.ahPending.quantity == 20 and SR.AuctionBuyer.state == "quoting", "Buy asks the server for the price")
M.RunTimers()
local expected = 12 * 45 + 8 * 60
check(SR.AuctionBuyer.state == "confirm" and buyTab.Card.BuyButton:GetText():find("Confirm: 20 for", 1, true),
	"then Confirm at the quoted price")
M.Click(buyTab.Card.CancelButton)
check(M.ahCancelled == 1 and SR.AuctionBuyer.state == "ready", "Cancel drops the quote")
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
buyTab.Card.Quantity:SetText("5")
check(M.ahCancelled == 2 and SR.AuctionBuyer.state == "ready" and SR.AuctionBuyer.quote == nil,
	"changing the quantity drops the quote")
check(buyTab.Card.BuyButton:GetText() == "Buy 5", "and the button asks to buy the new quantity")
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
SR.AuctionBuyer.quote.quantity = 7 -- as if the box changed without the quote noticing
M.Click(buyTab.Card.BuyButton)
check(M.ahCancelled == 3 and SR.AuctionBuyer.state == "ready" and M.bags[2589] == nil,
	"Confirm refuses a quantity that wasn't quoted")
buyTab.Card.Quantity:SetText("20")
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
M.Click(buyTab.Card.BuyButton)
check(SR.AuctionBuyer.state == "buying", "Confirm buys")
M.RunTimers()
check(M.bags[2589] == 20 and OutputContains("Bought 20 x Linen Cloth for " .. SR.Util.FormatMoney(expected)), "bought and reported")
M.RunTimers()
check(buyTab.Items.rows[1].remaining == 0 and buyTab.Card.Need:GetText():find("Done", 1, true), "the list updates from the bags")
SR.BuyLists:AddItem(boltList.id, 2996, 2)
SR.BuyLists:AddItem(boltList.id, 4306, 3)
M.ahNotCommodity[2996] = true
M.ahListings[2996] = { { 1, 500 }, { 2, 400 } }
M.ahListings[4306] = { { 50, 420 } }
M.RunTimers()
M.Click(buyTab.Card.NextButton)
M.RunTimers()
check(buyTab.itemID ~= 2589 and buyTab.itemID ~= nil, "Next item picks one still to buy")
buyTab:SelectItem(2996)
M.RunTimers()
check(SR.AuctionBuyer.commodity == false and SR.AuctionBuyer.listings[1].unitPrice == 200, "separate auctions, cheapest per item first")
M.Click(buyTab.Card.BuyButton)
check(buyTab.Card.BuyButton:GetText():find("Confirm: 2 for", 1, true), "whole auction at its buyout")
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
check(M.ahBids[1].auctionID == 102 and M.ahBids[1].amount == 400 and M.bags[2996] == 2, "buys the auction")
buyTab:SelectItem(4306)
M.RunTimers()
M.ahPurchaseFails = true
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
M.Click(buyTab.Card.BuyButton)
M.RunTimers()
check(OutputContains("purchase of Silk Cloth failed") and SR.AuctionBuyer.state == "ready", "failed purchases are reported, then searched again")
M.ahSearchThrottled = true
SR.AuctionBuyer:Search()
check(SR.AuctionBuyer.state == "throttled", "waits when the auction house is busy")
M.ahSearchThrottled = false
M.FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
M.RunTimers()
check(SR.AuctionBuyer.state == "ready", "and searches once it's ready")
M.CloseAuctionHouse()
check(SR.AuctionBuyer.state == "idle", "closing the auction house resets the buyer")
M.OpenAuctionHouse()
M.RunTimers()

step("listings that arrive after the first update")
local savedReplicate = M.replicate
M.replicate = {}
SR.Scanner:RecordReplicateScan()
M.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
check(SR.Scanner.state == "waiting", "an update with no listings yet keeps waiting instead of failing")
M.replicate = { { 2589, 10, 400 } }
M.FireEvent("REPLICATE_ITEM_LIST_UPDATE")
M.RunTimers()
check(SR.Scanner.state == "idle" and SR.DB:GetMarket().auction[2589].price == 40, "and reads them once they arrive")
M.replicate = savedReplicate

step("auction house tabs cover the window")
do
	for _, panel in ipairs({ SilkRoadAuctionHousePanel, SilkRoadBuyListsPanel, SilkRoadUpgradesPanel }) do
		check(panel.Background and panel.Background:IsShown(), "each tab draws its own background")
		check(panel.__points.TOPLEFT[5] == -22 and panel.__points.BOTTOMRIGHT[5] == 29, "from the title down to the money bar")
	end
	check(M.skins.SilkRoad, "registered for EllesmereUI's skinning")
	local skinned, selected = {}, {}
	local facade = setmetatable({
		SetTabSelection = function(tab, on) selected[tab] = on end,
		Panel = function(frame) skinned.Panel = skinned.Panel or {}; skinned.Panel[frame] = true end,
	}, { __index = function(_, kind)
		return function(frame) skinned[kind] = skinned[kind] or {}; skinned[kind][frame] = true end
	end })
	M.skins.SilkRoad(facade)
	local buyTab = SR.BuyListsTab
	check(skinned.Shell[SilkRoadBuyListsPanel] and skinned.Shell[SilkRoadAuctionHousePanel], "backgrounds take the skin's look")
	check(skinned.Panel[buyTab.ListBox] and skinned.Panel[buyTab.Card] and skinned.Button[buyTab.Card.BuyButton]
		and skinned.Dropdown[buyTab.ListDropdown] and skinned.EditBox[buyTab.ItemInput]
		and skinned.Checkbox[SilkRoadAuctionHousePanel.AutoScan], "and so do the boxes and controls")
	local button = LibAHTab:GetButton("SilkRoadBuyLists")
	local made = SR.Widgets.CreateButton(SilkRoadMainFrame, "x")
	check(skinned.Button[made], "controls made afterwards are skinned as they're made")
	check(skinned.Tab[button], "and the tab buttons")
	LibAHTab:SetSelected("SilkRoadBuyLists")
	check(selected[button] == true, "the open tab is marked")
	LibAHTab:SetSelected("SilkRoad")
	check(selected[button] == false, "and unmarked when another opens")
	local main = SilkRoadMainFrame
	check(main and skinned.Shell[main] and skinned.Panel[main.Sidebar] and skinned.Panel[main.Inset],
		"the main window, its sidebar and its content too")
	check(next(skinned.ScrollBar) and next(skinned.Dropdown) and next(skinned.Checkbox) and next(skinned.EditBox),
		"and every kind of control already made")
	local late
	SR.Skin:WithEllesmere(function(skin) late = skin end)
	check(late == facade, "frames made later are skinned at once")
end

step("Blizzard's tabs take over again")
LibAHTab:SetSelected("SilkRoad")
check(ahPanel:IsVisible(), "SilkRoad tab open")
AuctionHouseFrame:SetDisplayMode({ "AuctionsFrame" })
check(not ahPanel:IsShown(), "switching to a Blizzard tab hides SilkRoad's panel")
M.CloseAuctionHouse()

---------------------------------------------------------------------------
step("settings tabs")
SR.UI:OpenPage("settings")
local settingsPage
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "settings" then settingsPage = page end
end
local tabButtons = settingsPage.TabBar.buttons
check(#tabButtons == 6, "General, Prices, Upgrades, Income, Key bindings and Data tabs")
M.Click(tabButtons[2])
check(settingsPage.tabs.prices:IsVisible() and not settingsPage.tabs.general:IsShown(), "switching tabs")
check(SR.DB.settings.settingsTab == "prices", "last tab remembered")
M.Click(tabButtons[1])

step("key binding")
settingsPage:SelectTab("keys")
check(settingsPage.KeyButton:IsVisible() and settingsPage.TrackKeyButton:IsVisible(), "all the key bindings in their own tab")
check(BINDING_NAME_SILKROAD_TOGGLE == "Open / close SilkRoad" and BINDING_HEADER_SILKROAD == "SilkRoad", "binding names for Blizzard's key binding window")
check(settingsPage.KeyButton:GetText() == "Not Bound", "no key at first")
check(not settingsPage.KeyButton:IsKeyboardEnabled(), "the key button doesn't take keys (Escape, movement) until clicked")
M.bindings["CTRL-S"] = "SOME_OTHER_ACTION"
M.Click(settingsPage.KeyButton)
check(settingsPage.KeyButton:GetText() == "Press a key...", "waiting for a key")
check(settingsPage.KeyButton:IsKeyboardEnabled(), "and takes the next key while waiting")
M.modifiers.ctrl = true
M.RunScript(settingsPage.KeyButton, "OnKeyDown", "LCTRL")
check(settingsPage.capturingKey, "a modifier alone keeps waiting")
M.RunScript(settingsPage.KeyButton, "OnKeyDown", "S")
M.modifiers.ctrl = false
check(M.bindings["CTRL-S"] == "SILKROAD_TOGGLE" and M.bindingsSaved == 1, "Ctrl-S bound and saved")
check(settingsPage.KeyButton:GetText() == "Ctrl-S", "button shows the key")
check(OutputContains("Ctrl-S now opens SilkRoad.") and OutputContains("That key was bound to: SOME_OTHER_ACTION."), "warns about the replaced binding")
M.Click(settingsPage.KeyButton)
M.RunScript(settingsPage.KeyButton, "OnKeyDown", "F7")
check(M.bindings["F7"] == "SILKROAD_TOGGLE" and M.bindings["CTRL-S"] == nil, "a new key replaces SilkRoad's old one")
M.Click(settingsPage.KeyButton)
M.RunScript(settingsPage.KeyButton, "OnKeyDown", "ESCAPE")
check(not settingsPage.capturingKey and M.bindings["F7"] == "SILKROAD_TOGGLE", "Escape cancels")
check(not settingsPage.KeyButton:IsKeyboardEnabled(), "and the keyboard goes back to the game")
M.Click(settingsPage.KeyButton)
settingsPage.KeyButton:Hide()
check(not settingsPage.capturingKey and not settingsPage.KeyButton:IsKeyboardEnabled(), "closing the page while waiting stops waiting")
settingsPage.KeyButton:Show()
M.inCombat = true
M.Click(settingsPage.KeyButton, "RightButton")
check(M.bindings["F7"] == "SILKROAD_TOGGLE" and OutputContains("can't be changed in combat"), "no changes in combat")
M.inCombat = false
M.Click(settingsPage.KeyButton, "RightButton")
check(M.bindings["F7"] == nil and settingsPage.KeyButton:GetText() == "Not Bound", "right-click clears the key")
-- What Bindings.xml runs when the key is pressed:
local shownBefore = SR.UI:IsShown()
SilkRoad.UI:Toggle()
check(SR.UI:IsShown() ~= shownBefore, "the binding toggles the window")
SilkRoad.UI:Toggle()

step("wiping data")
SR.UI:OpenPage("settings")
M.Click(tabButtons[3])
check(settingsPage.PersonalSummary == nil and settingsPage.WipePersonalButton == nil, "no personal data wipe")
check(settingsPage.MarketSummary:GetText():find("auction prices on 1 auction house(s)", 1, true), "market data summarised")
-- One at a time: auction prices, then merchant prices.
SR.DB.global.vendorPrices[2320] = { price = 10, seen = time() }
M.Click(settingsPage.WipeAuctionButton)
check(M.lastPopup and M.lastPopup.text:find("Wipe all auction prices", 1, true), "asks first")
M.AcceptPopup()
M.RunTimers()
check(SR.DB:GetDataSummary().auctionPrices == 0 and SR.DB.global.vendorPrices[2320], "Wipe auction prices keeps merchant prices")
SR.DB:GetMarket().auction[2589] = { price = 50, quantity = 1, seen = time() }
M.Click(settingsPage.WipeMerchantButton)
M.AcceptPopup()
M.RunTimers()
check(next(SR.DB.global.vendorPrices) == nil and SR.DB:GetDataSummary().auctionPrices == 1, "Wipe merchant prices keeps auction prices")
check(OutputContains("Merchant prices were wiped."), "confirmed in chat")
SR.DB.global.vendorPrices[2320] = { price = 10, seen = time() }
M.Click(settingsPage.WipeMarketButton)
M.AcceptPopup()
M.RunTimers()
local wiped = SR.DB:GetDataSummary()
check(wiped.auctionPrices == 0 and wiped.realms == 0 and next(SR.DB.global.vendorPrices) == nil, "auction and merchant prices wiped")
check(settingsPage.MarketSummary:GetText():find("^0 auction prices on 0 auction house"), "summary updated")
check(SR.Prices:GetAuctionPrice(2589) == nil, "prices gone from the price layer")

step("resetting settings")
SR:SetSetting("auctionCutPercent", 9)
SR:SetSetting("minimap.hide", true)
SR:SetSetting("autoScan", false)
M.Click(settingsPage.ResetSettingsButton)
M.AcceptPopup()
M.RunTimers()
check(SR:GetSetting("auctionCutPercent") == 5 and SR:GetSetting("autoScan") == true, "settings back to defaults")
check(SilkRoadMinimapButton:IsShown(), "listeners notified (minimap button back)")
check(SR.DB.settings == SilkRoadDB.settings, "settings table kept in place")
check(settingsPage.tabs.data:IsVisible(), "stays on the Data tab")
SR.UI:Hide()

---------------------------------------------------------------------------
step("prices in item tooltips")
local addTooltipLines = M.tooltipPostCalls[Enum.TooltipDataType.Item]
check(addTooltipLines ~= nil, "item tooltip hook registered")
SR:SetSetting("tooltipRecipes", "off") -- price lines alone first; recipe lines are checked below
SR.DB:GetMarket().auction[2589] = { price = 47, quantity = 10, seen = time() }
M.tooltipLines = {}
addTooltipLines(GameTooltip, { id = 2589, lines = { { leftText = "Linen Cloth" } } })
check(M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(SR.StaticData.items[2589][4]), "vendor price line")
check(M.tooltipLines[2] == "SilkRoad auction|" .. Util.FormatMoney(47), "auction price line")
M.tooltipLines = {}
addTooltipLines(GameTooltip, { id = 2589, lines = { { leftText = "Linen Cloth" }, { leftText = "Soulbound" } } })
check(#M.tooltipLines == 1 and M.tooltipLines[1]:find("^SilkRoad vendor"), "no auction line for soulbound items")
M.tooltipLines = {}
addTooltipLines(GameTooltip, { id = 60001, lines = {} })
check(M.tooltipLines[#M.tooltipLines] == "SilkRoad auction|" .. "|cff808080no data|r", "items without an auction price say so")
SR:SetSetting("tooltipMode", "off")
M.tooltipLines = {}
addTooltipLines(GameTooltip, { id = 2589, lines = {} })
check(#M.tooltipLines == 0, "turned off in settings")
SR:SetSetting("tooltipMode", "single")

-- Stacks in the bags: Shift, and the tooltip modes.
local rebuildsBefore
local linenVendor = SR.StaticData.items[2589][4]
M.containerItems[0] = { [3] = { 2589, 20 } }
M.tooltipInfo = { getterName = "GetBagItem", getterArgs = { 0, 3, n = 2 } }
M.tooltipData = { id = 2589, lines = { { leftText = "Linen Cloth" } } }
GameTooltip:Show()
M.tooltipLines = {}
addTooltipLines(GameTooltip, M.tooltipData)
check(M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor), "one item's price without Shift")
M.modifiers.shift = true
M.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(M.tooltipRebuilds == 1, "pressing Shift rebuilds the tooltip")
check(M.tooltipLines[1] == "SilkRoad vendor x20|" .. Util.FormatMoney(linenVendor * 20)
	and M.tooltipLines[2] == "SilkRoad auction x20|" .. Util.FormatMoney(47 * 20), "Shift: prices for the whole stack")
M.modifiers.shift = false
M.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
check(M.tooltipRebuilds == 2 and M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor), "releasing Shift goes back to one")
M.FireEvent("MODIFIER_STATE_CHANGED", "LCTRL", 1)
check(M.tooltipRebuilds == 2, "other keys don't rebuild it")
SR:SetSetting("tooltipMode", "stack")
M.tooltipLines = {}
addTooltipLines(GameTooltip, M.tooltipData)
check(M.tooltipLines[1] == "SilkRoad vendor x20|" .. Util.FormatMoney(linenVendor * 20), "Whole stack mode: the stack by default")
M.modifiers.shift = true
M.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor), "and Shift shows one item")
M.modifiers.shift = false
SR:SetSetting("tooltipMode", "both")
M.tooltipLines = {}
addTooltipLines(GameTooltip, M.tooltipData)
check(#M.tooltipLines == 2
	and M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor) .. " (" .. Util.FormatMoney(linenVendor * 20) .. ")"
	and M.tooltipLines[2] == "SilkRoad auction|" .. Util.FormatMoney(47) .. " (" .. Util.FormatMoney(47 * 20) .. ")",
	"Single and stack mode: one line per price, the stack's total in brackets")
check(GameTooltipTextRight1:GetJustifyH() == "RIGHT" and GameTooltipTextRight2:GetJustifyH() == "RIGHT"
	and GameTooltipTextRight3:GetJustifyH() == "CENTER", "price values grow to the left from the right edge")
check(M.tooltipRightTexts[#M.tooltipRightTexts]:sub(-2) == "  ", "and keep a margin from it")
-- The game's coin icons are shifted 2 px, which tooltips don't measure: a space instead.
local mockMoneyString = _G.GetMoneyString
_G.GetMoneyString = function()
	return "12|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t 5|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:0:0|t 3|TIcon:14:14|t"
end
check(SR.Tooltip.FormatMoney(120503) == "12 |TInterface\\MoneyFrame\\UI-GoldIcon:0:0:0:0|t 5|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:0:0|t 3|TIcon:14:14|t",
	"tooltip money: shifted coin icons get a space instead, others stay")
_G.GetMoneyString = mockMoneyString
rebuildsBefore = M.tooltipRebuilds
M.modifiers.shift = true
M.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(M.tooltipRebuilds == rebuildsBefore, "Shift has nothing to swap when both are shown")
M.modifiers.shift = false
M.containerItems[0][3] = { 2589, 1 }
M.tooltipLines = {}
addTooltipLines(GameTooltip, M.tooltipData)
check(M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor), "a single item shows one price in any mode")
M.containerItems[0][3] = { 2589, 20 }
SR:SetSetting("tooltipMode", "single")
M.modifiers.shift = true
rebuildsBefore = M.tooltipRebuilds
M.tooltipInfo = { getterName = "GetItemByID", getterArgs = { 2589, n = 1 } }
M.tooltipLines = {}
addTooltipLines(GameTooltip, M.tooltipData)
check(M.tooltipLines[1] == "SilkRoad vendor|" .. Util.FormatMoney(linenVendor), "items not in the bags stay single")
M.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(M.tooltipRebuilds == rebuildsBefore, "and Shift leaves those tooltips alone")
M.modifiers.shift = false
M.tooltipInfo, M.tooltipData = nil, nil
GameTooltip:Hide()
-- 0.7.0's on/off switch becomes a mode.
SR.DB.settings.tooltipMode, SR.DB.settings.tooltipPrices = nil, false
SR.DB:OnInitialize()
check(SR:GetSetting("tooltipMode") == "off" and SR.DB.settings.tooltipPrices == nil, "tooltip prices turned off in 0.7.0 stay off")
SR.DB.settings.tooltipMode, SR.DB.settings.tooltipPrices = nil, true
SR.DB:OnInitialize()
check(SR:GetSetting("tooltipMode") == "single", "turned on: one item's price")

step("how old tooltip prices are")
check(SR:GetSetting("tooltipDataAge") == false, "the data age line is off by default")
local ageMarket = SR.DB:GetMarket()
local savedLinen = ageMarket.auction[2589]
SR:SetSetting("tooltipMode", "single")
local function AgeTooltip(id, lines)
	M.tooltipLines = {}
	addTooltipLines(GameTooltip, { id = id or 2589, lines = lines or { { leftText = "Linen Cloth" } } })
	return M.tooltipLines[#M.tooltipLines]
end
local function AgedAgo(seconds)
	ageMarket.auction[2589] = { price = 47, quantity = 10, seen = time() - seconds }
	return AgeTooltip()
end
check(not AgedAgo(25 * 60):find("data age", 1, true), "no age line while the setting is off")
SR:SetSetting("tooltipDataAge", true)
SR:SetSetting("tooltipRecipes", "all")
check(AgedAgo(25 * 60) == "SilkRoad data age|25 min ago" and #M.tooltipLines > 3
	and M.tooltipLines[2]:find("^SilkRoad auction"), "on: the last line of SilkRoad's section, after the recipes")
check(AgedAgo(80 * 60) == "SilkRoad data age|1 h 20 min ago", "minutes shown between 1 and 2 hours")
check(AgedAgo(60 * 60 + 30) == "SilkRoad data age|1 h ago", "a whole hour without minutes")
check(AgedAgo(2 * 3600 + 10 * 60) == "SilkRoad data age|2 h ago", "no minutes once the data is 2 hours old")
check(AgedAgo(3 * 3600 + 25 * 60) == "SilkRoad data age|3 h ago", "hours only")
check(AgedAgo(20) == "SilkRoad data age|Just now", "just now")
check(not AgeTooltip(2589, { { leftText = "Linen Cloth" }, { leftText = "Soulbound" } }):find("data age", 1, true),
	"no age line without an auction price line (soulbound)")
check(not AgeTooltip(60001, {}):find("data age", 1, true), "nor for items with no auction price")
rawset(_G, "Auctionator", { API = { v1 = {
	GetAuctionPriceByItemID = function() return 30 end,
	GetAuctionAgeByItemID = function() return 1 end,
} } })
SR:SetSetting("priceSource", "auctionator")
check(AgeTooltip() == "SilkRoad data age|seen yesterday", "Auctionator's prices: its own age (days only)")
SR:SetSetting("priceSource", "auto")
rawset(_G, "Auctionator", nil)
SR:SetSetting("tooltipDataAge", false)
SR:SetSetting("tooltipRecipes", "off")
ageMarket.auction[2589] = savedLinen

step("how many are on sale, in tooltips")
local saleMarket = SR.DB:GetMarket()
local savedSaleLinen = saleMarket.auction[2589]
saleMarket.auction[2589] = { price = 47, quantity = 1250, seen = time() - 60 }
SR:SetSetting("tooltipMode", "single")
local function SaleLines(id, lines)
	M.tooltipLines = {}
	addTooltipLines(GameTooltip, { id = id or 2589, lines = lines or { { leftText = "Linen Cloth" } } })
	return table.concat(M.tooltipLines, "\n")
end
check(not SaleLines():find("on sale", 1, true), "no on-sale line while the setting is off")
SR:SetSetting("tooltipQuantity", true)
SaleLines()
check(M.tooltipLines[2]:find("^SilkRoad auction") and M.tooltipLines[3] == "SilkRoad on sale|1,250",
	"on: right under the auction price")
saleMarket.auction[2589].quantity = 0
check(SaleLines():find("SilkRoad on sale|0", 1, true), "0 when the last completed scan had none")
check(not SaleLines(60001, {}):find("on sale", 1, true), "no line for items SilkRoad's scans never saw")
check(not SaleLines(2589, { { leftText = "Linen Cloth" }, { leftText = "Soulbound" } }):find("on sale", 1, true),
	"nor for soulbound items")
saleMarket.auction[2589].quantity = 1250
rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() return 30 end } } })
SR:SetSetting("priceSource", "auctionator")
check(SaleLines():find("SilkRoad on sale|1,250", 1, true), "SilkRoad's count even when Auctionator gives the price")
SR:SetSetting("priceSource", "auto")
rawset(_G, "Auctionator", nil)
check(select(1, SR.Prices:GetAuctionQuantity(2589)) == 1250 and SR.Prices:GetAuctionQuantity(60001) == nil,
	"Prices:GetAuctionQuantity")
SR:SetSetting("tooltipQuantity", false)
saleMarket.auction[2589] = savedSaleLinen

---------------------------------------------------------------------------
step("recipes in item tooltips, and favorites")
SR:SetSetting("tooltipMode", "off") -- recipe lines alone
local linenUsers = SR.Recipes:GetRecipesUsing(2589)
check(#linenUsers > 8, "every recipe that uses Linen Cloth is indexed")
local wasKnown, wasScanned = SR.DB.char.knownRecipes[2963], SR.DB.char.scannedProfessions[197]
SR.DB.char.knownRecipes[2963] = true -- Bolt of Linen Cloth
SR.DB.char.scannedProfessions[197] = SR.DB.char.scannedProfessions[197] or time()
local function RecipeLines()
	M.tooltipLines = {}
	addTooltipLines(GameTooltip, { id = 2589, lines = { { leftText = "Linen Cloth" } } })
	return M.tooltipLines
end
SR:SetSetting("tooltipRecipes", "learned")
local lines = RecipeLines()
local function HasLine(list, text)
	for _, line in ipairs(list) do
		if line == text then return true end
	end
	return false
end
check(lines[1] == "SilkRoad: used in|" and HasLine(lines, "  Bolt of Linen Cloth|Tailoring"), "learned recipes that use the item")
local unknownUser
for _, recipe in ipairs(linenUsers) do
	if SR.Recipes:IsKnown(recipe) ~= true then unknownUser = unknownUser or recipe end
end
check(#lines == 1 + #(function()
	local known = {}
	for _, recipe in ipairs(linenUsers) do if SR.Recipes:IsKnown(recipe) == true then known[#known + 1] = recipe end end
	return known
end)(), "only learned ones")
SR:SetSetting("tooltipRecipes", "favorites")
check(#RecipeLines() == 0, "Favorites only: nothing without favorites")
SR.Recipes:SetFavorite(unknownUser, true)
lines = RecipeLines()
check(#lines == 2 and lines[2]:find("  " .. SR.Recipes.FAVORITE_ICON .. " " .. unknownUser.name .. "|", 1, true) == 1,
	"favorites are listed and starred, learned or not")
SR:SetSetting("tooltipRecipes", "learned")
lines = RecipeLines()
check(lines[2]:find(unknownUser.name, 1, true) and HasLine(lines, "  Bolt of Linen Cloth|Tailoring"), "favorites come first")
SR:SetSetting("tooltipRecipes", "all")
lines = RecipeLines()
check(#lines == 1 + 8 + 1 and lines[10] == "  and " .. (#linenUsers - 8) .. " more|", "All: at most 8 recipes, then how many more")
SR:SetSetting("tooltipRecipes", "off")
check(#RecipeLines() == 0, "Off: no recipe lines")
M.tooltipLines = {}
addTooltipLines(GameTooltip, { id = 6948, lines = {} }) -- Hearthstone: no recipe uses it
check(#M.tooltipLines == 0, "items no recipe uses get no lines")

SR.UI:OpenPage("recipes")
PickProfession(197)
M.RunTimers()
local boltFrameForMenu
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row and frame.row.recipe.id == 2963 then boltFrameForMenu = frame end
end
M.Click(boltFrameForMenu, "RightButton")
M.PickContextMenu("Add to favorites")
check(SR.Recipes:IsFavorite(SR.Recipes:GetRecipe(2963)), "Add to favorites from the right-click menu")
M.RunTimers()
for _, frame in ipairs(recipesPage.Table.ScrollBox.__active) do
	if frame.row and frame.row.recipe.id == 2963 then boltFrameForMenu = frame end
end
check(boltFrameForMenu.cells[1].Text:GetText():find(SR.Recipes.FAVORITE_ICON, 1, true), "favorites are starred on the Recipes page")
check(M.nativeFavorites[2963] == true, "a learned recipe is starred in the game's professions window too")
M.Click(boltFrameForMenu, "RightButton")
M.PickContextMenu("Remove from favorites")
check(not SR.Recipes:IsFavorite(SR.Recipes:GetRecipe(2963)) and not M.nativeFavorites[2963], "and Remove from favorites, in both")
check(M.nativeFavorites[unknownUser.id] == nil, "recipes not learned stay SilkRoad's own favorites")
-- Stars set in Blizzard's professions window show in SilkRoad.
C_TradeSkillUI.SetRecipeFavorite(2963, true)
check(SR.Recipes:IsFavorite(SR.Recipes:GetRecipe(2963)), "a star set in the professions window is a SilkRoad favorite")
C_TradeSkillUI.SetRecipeFavorite(2963, false)
check(not SR.Recipes:IsFavorite(SR.Recipes:GetRecipe(2963)), "and clearing it there clears it here")
M.nativeFavorites[2963] = true -- starred before SilkRoad was installed
M.tradeSkill = { professionID = 197, name = "Tailoring", recipes = { [2963] = true } }
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
check(SR.DB.global.favoriteRecipes[2963] == true, "the professions window's existing favorites are read")
M.nativeFavorites[2963] = nil
M.FireEvent("TRADE_SKILL_LIST_UPDATE")
M.RunTimers()
check(SR.DB.global.favoriteRecipes[2963] == nil, "and so are removals")
M.tradeSkill = nil
SR.Recipes:SetFavorite(unknownUser, false)
SR.DB.char.knownRecipes[2963], SR.DB.char.scannedProfessions[197] = wasKnown, wasScanned
SR:SetSetting("tooltipMode", "single")
SR:SetSetting("tooltipRecipes", "learned")
SR.UI:Hide()

---------------------------------------------------------------------------
step("prices in the professions window")
M.LoadProfessionsUI()
local form = ProfessionsFrame.CraftingPage.SchematicForm
check(form.silkRoadHooked, "hooked into the professions window when it loads")
local kit = SR.Recipes:GetRecipe(2165) -- Medium Armor Kit: 4 Medium Leather, 1 Coarse Thread
local market = SR.DB:GetMarket() -- the market table was replaced when data was wiped
market.auction[2319] = { price = 100, quantity = 10, seen = time() } -- Medium Leather
market.auction[2318] = { price = 10, quantity = 10, seen = time() }  -- Light Leather
market.auction[2313] = { price = 900, quantity = 10, seen = time() } -- Medium Armor Kit
SR.DB.global.vendorPrices[2320] = { price = 10, seen = time() }     -- Coarse Thread
form:Init({ recipeID = 2165 })
local panel = SR.ProfessionPrices.panel
local kitEval = SR.Recipes:Evaluate(kit)
check(panel and panel:IsShown() and panel:GetParent() == form, "a SilkRoad panel in the recipe view")
check(select(2, panel:GetPoint(1)) == form.Reagents, "under the reagent list")
check(kitEval.cost and panel.lines.materials.Value:GetText() == SR.Util.FormatMoney(kitEval.cost), "materials at the cheapest price")
check(panel.lines.raw.Value:IsShown() and panel.lines.raw.Value:GetText() == SR.Util.FormatMoney(kitEval.rawCost),
	"raw cost when a reagent can be crafted")
check(panel.lines.auction.Value:GetText() == SR.Util.FormatMoney(kitEval.auctionNet), "auction house price after the cut")
check(panel.lines.auctionProfit.Value:GetText() == SR.Util.FormatProfit(kitEval.auctionProfit), "auction profit")
check(panel.lines.vendor.Value:GetText() == SR.Util.FormatMoney(kitEval.vendorPrice), "vendor price")
check(panel.lines.vendorProfit.Value:GetText() == SR.Util.FormatProfit(kitEval.vendorProfit), "vendor profit")
market.auction[2313] = { price = 1200, quantity = 10, seen = time() }
SR:Fire("PRICES_UPDATED")
check(panel.lines.auction.Value:GetText() == SR.Util.FormatMoney(SR.Recipes:Evaluate(kit).auctionNet), "follows new prices")
form.OptionalReagents:Show()
form:Init({ recipeID = 2963 }) -- Bolt of Linen Cloth: nothing to craft first
check(select(2, panel:GetPoint(1)) == form.OptionalReagents, "under the optional reagents when there are some")
check(not panel.lines.raw.Value:IsShown(), "no raw cost line when nothing can be crafted")
check(not panel.lines.bound.Label:IsShown(), "no soulbound line without soulbound reagents")
for itemID, price in pairs({ [12360] = 5000, [11371] = 300, [12808] = 200, [20520] = 150, [15417] = 400 }) do
	market.auction[itemID] = { price = price, quantity = 10, seen = time() }
end
form:Init({ recipeID = 27830 }) -- Persuader: needs 2 Skin of Shadow (soulbound)
check(panel.lines.materials.Value:GetText() == SR.Recipes.BOUND_ICON .. " " .. SR.Util.FormatMoney(SR.Recipes:Evaluate(SR.Recipes:GetRecipe(27830)).cost)
	and panel.lines.bound.Label:IsShown(), "soulbound reagents: a lock before the materials, and a line saying they count as 0")
for _, itemID in ipairs({ 12360, 11371, 12808, 20520, 15417 }) do market.auction[itemID] = nil end
form.OptionalReagents:Hide()
form:Init({ recipeID = 987654321 }) -- not in SilkRoad's data
check(not panel:IsShown(), "hidden for recipes SilkRoad doesn't know")
form:Init(nil)
check(not panel:IsShown(), "hidden when no recipe is shown")
form:Init({ recipeID = 2165 })
SR:SetSetting("professionPrices", false)
check(not panel:IsShown(), "turned off in Settings")
SR:SetSetting("professionPrices", true)
check(panel:IsShown(), "and on again")
for _, id in ipairs({ 2319, 2318, 2313 }) do market.auction[id] = nil end
SR.DB.global.vendorPrices[2320] = nil

---------------------------------------------------------------------------
step("searching a recipe's materials from the professions window")
do
	local buyTab, buyer = SR.BuyListsTab, SR.AuctionBuyer
	local TEMP = SR.BuyLists.TEMP_ID
	local saved = #SR.BuyLists:GetLists()
	local function Button() return SR.ProfessionPrices.SearchButton end
	form:Init({ recipeID = 2165 }) -- Medium Armor Kit: 4 Medium Leather, 1 Coarse Thread
	check(not Button() or not Button():IsShown(), "no search button with the auction house closed")
	SR.DB.global.vendorPrices[2320] = { price = 10, seen = time() } -- a merchant sells Coarse Thread
	M.ahListings[2319] = { { 20, 100 } }
	M.OpenAuctionHouse()
	M.RunTimers()
	check(Button() and Button():IsShown() and Button():GetParent() == form, "a search button once the auction house opens")
	check(select(2, Button():GetPoint(1)) == SR.ProfessionPrices.panel, "on the prices panel's title line")
	SR:SetSetting("professionPrices", false)
	check(Button():IsShown() and select(2, Button():GetPoint(1)) == form.Reagents, "there with the prices turned off too")
	SR:SetSetting("professionPrices", true)

	M.lastPopup = nil
	M.Click(Button())
	M.RunTimers()
	local temporary = SR.BuyLists:GetList(TEMP)
	check(temporary and #temporary.items == 2 and SR.BuyLists:GetItem(temporary, 2319).quantity == 4,
		"the recipe's reagents for one craft on a temporary list")
	check(#SR.BuyLists:GetLists() == saved, "which isn't saved with the others")
	check(SilkRoadBuyListsPanel:IsVisible() and buyTab:CurrentList() == temporary, "shown in the Buy Lists tab")
	check(buyTab.itemID == 2319 and buyer.state == "ready", "the first reagent worth buying there is searched")
	check(M.lastPopup and M.lastPopup.text:find("Vendors also sell these reagents", 1, true), "vendor-sold reagents are warned about")
	M.lastPopup = nil
	check(not buyTab.Card.Vendor:IsShown(), "no vendor warning on an item no vendor sells")
	local nameColumn = buyTab.Items.config.columns[1]
	for _, row in ipairs(buyTab.entries) do
		local tagged = nameColumn.format(row.name, row):find("(vendor)", 1, true) ~= nil
		check(tagged == (row.itemID == 2320), "only the vendor-sold item is marked in the list")
	end
	M.Click(buyTab.Card.NextButton)
	check(buyTab.itemID == 2319, "Next item skips what a vendor sells")
	buyTab:SelectItem(2320)
	M.RunTimers()
	check(buyTab.Card.Vendor:IsShown() and buyTab.Card.Vendor:GetText():find(SR.Util.FormatMoney(10), 1, true),
		"and picking it says what a vendor asks")

	check(not buyTab.RenameButton:IsEnabled() and buyTab.CopyButton:GetText() == "Save as list", "the temporary list is saved, not renamed")
	M.Click(buyTab.CopyButton)
	M.AcceptPopup("Armor kits")
	M.RunTimers()
	local kits = SR.BuyLists:FindByName("Armor kits")
	check(kits and #kits.items == 2 and SR.BuyLists:GetList(TEMP) == nil and buyTab:CurrentList() == kits,
		"saving keeps it as a new list and drops the temporary one")
	check(buyTab.itemID == nil and buyer.state == "idle", "and nothing is selected")
	check(buyTab.RenameButton:IsEnabled() and buyTab.CopyButton:GetText() == "Copy", "saved lists can be renamed and copied")
	M.Click(buyTab.RenameButton)
	M.AcceptPopup("Kits")
	M.RunTimers()
	check(kits.name == "Kits", "Rename in the auction house")
	M.Click(buyTab.CopyButton)
	M.RunTimers()
	local copy = buyTab:CurrentList()
	check(copy ~= kits and copy.name == "Kits (2)" and #copy.items == 2, "Copy in the auction house")
	M.Click(buyTab.DeleteButton)
	M.AcceptPopup()
	M.RunTimers()
	check(SR.BuyLists:GetList(copy.id) == nil, "Delete asks first")
	M.Click(buyTab.NewButton)
	M.AcceptPopup("Fresh")
	M.RunTimers()
	local fresh = buyTab:CurrentList()
	check(fresh.name == "Fresh" and #buyTab.Items.rows == 0, "New in the auction house")

	buyTab.ItemInput:SetText("2589")
	buyTab.AmountInput:SetText("12")
	M.Click(buyTab.AddButton)
	M.RunTimers()
	check(SR.BuyLists:GetItem(fresh, 2589).quantity == 12 and #buyTab.Items.rows == 1, "items are added from the tab")
	buyTab:SelectItem(2589)
	M.RunTimers()
	M.Click(buyTab.Items.ScrollBox.__active[1], "RightButton")
	M.PickContextMenu("Change amount")
	M.AcceptPopup("30")
	M.RunTimers()
	check(SR.BuyLists:GetItem(fresh, 2589).quantity == 30
		and buyTab.Card.Quantity:GetText() == tostring(buyTab.entries[1].remaining), "amounts change, and the card follows")
	M.Click(buyTab.Items.ScrollBox.__active[1], "RightButton")
	M.PickContextMenu("Remove")
	M.RunTimers()
	check(#fresh.items == 0 and buyTab.itemID == nil, "and items can be removed")

	M.Click(Button())
	M.RunTimers()
	M.lastPopup = nil
	M.Click(buyTab.DeleteButton)
	M.RunTimers()
	check(M.lastPopup == nil and SR.BuyLists:GetList(TEMP) == nil and buyTab:CurrentList() ~= nil,
		"the temporary list is discarded without asking")
	M.CloseAuctionHouse()
	check(not Button():IsShown(), "no search button once the auction house closes")
	SR.BuyLists:Delete(fresh.id)
	SR.BuyLists:Delete(kits.id)
	SR.DB.global.vendorPrices[2320] = nil
	M.ahListings[2319] = nil
end

---------------------------------------------------------------------------
step("how old the scan data is, on login")
local realm = SR.DB:GetMarketKey()
local markets = SR.DB.global.markets
local savedMarkets = {}
for key, value in pairs(markets) do savedMarkets[key] = value end
for key in pairs(savedMarkets) do markets[key] = nil end
markets[realm] = { auction = {}, lastScan = time() - 3600 }
local printedBefore = #M.output
SR.Scanner:ReportDataAge()
check(#M.output == printedBefore, "scans less than 3 hours old: nothing to say")
markets[realm].lastScan = time() - 5 * 3600
SR.Scanner:ReportDataAge()
check(OutputContains("Auction prices for " .. realm .. " are from 5 h ago"), "older than 3 hours: a warning with the age")
markets[realm] = nil
markets["Other Realm"] = { auction = {}, lastScan = time() - 60 }
SR.Scanner:ReportDataAge()
check(OutputContains("No auction scans for " .. realm .. " yet; SilkRoad has scans for Other Realm."),
	"no scans for this realm: says which realms have them")
markets["Other Realm"] = nil
printedBefore = #M.output
SR.Scanner:ReportDataAge()
check(#M.output == printedBefore, "no scans anywhere: nothing to say (a first login)")
for key, value in pairs(savedMarkets) do markets[key] = value end

step("logins without Auctionator: the scanner is in alpha")
check(rawget(_G, "SilkRoadAdviceFrame") == nil, "not shown before the game world appears")
M.FireEvent("PLAYER_ENTERING_WORLD", true, false)
M.RunTimers()
local advice = SilkRoadAdviceFrame
check(advice and advice:IsShown() and advice.Text:GetText() == SR.L.SCANNER_ALPHA_NOTICE,
	"shown once the world appears after login or /reload (the mock has no Auctionator)")
check(SR.TranslationNotice:Show() == nil, "English is tested: no translation notice")
check(advice:IsMovable() and advice.__scripts.OnDragStart and advice.__scripts.OnDragStop, "the window can be dragged")
M.RunScript(advice, "OnDragStart", "LeftButton")
M.RunScript(advice, "OnDragStop")
advice:Hide()
M.FireEvent("PLAYER_ENTERING_WORLD", false, false)
M.RunTimers()
check(not advice:IsShown(), "only once per session (not after every loading screen)")
local escapeCloses = false
for _, name in ipairs(UISpecialFrames) do escapeCloses = escapeCloses or name == "SilkRoadAdviceFrame" end
check(escapeCloses, "Escape closes it (UISpecialFrames)")
advice:Hide()
check(not SR.DB.global.auctionatorNoticeHidden, "closed without the box ticked: not turned off")
rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() end } } })
check(SR.Scanner:AdviseAuctionator() == nil and not advice:IsShown(), "Auctionator installed: no notice")
rawset(_G, "Auctionator", nil)
check(SR.Scanner:AdviseAuctionator() == advice and advice:IsShown() and not advice.DontShow:GetChecked(),
	"Auctionator still missing on the next login: shown again, box unticked")
M.Click(advice.Okay)
check(not advice:IsShown() and not SR.DB.global.auctionatorNoticeHidden, "Okay alone closes it and keeps it on")
SR.Scanner:AdviseAuctionator()
M.Click(advice.DontShow)
M.Click(advice.Okay)
check(not advice:IsShown() and SR.DB.global.auctionatorNoticeHidden == true, "\"Don't show this again\" turns it off for the account")
check(SR.Scanner:AdviseAuctionator() == nil and not advice:IsShown(), "and it isn't shown any more")
SR.DB.global.auctionatorNoticeHidden = nil


-- Forever's regional realms: a blank realm name, auction houses per ruleset and faction.
local savedFaction, savedLastKey = M.faction, SR.DB.global.lastMarketKey
for key in pairs(savedMarkets) do markets[key] = nil end
M.faction = "Horde"
M.regionalRealms = true
M.gameRules[Enum.GameRule.PvPRuleset] = true
check(SR.DB:GetMarketKey() == "PvP Horde", "regional realms: prices filed by ruleset and faction, like Auctionator")
M.gameRules[Enum.GameRule.RPRuleset] = true
check(SR.DB:GetMarketKey() == "RPPvP Horde", "RP-PvP ruleset")
M.gameRules[Enum.GameRule.RPRuleset] = nil
markets["CAMWOW EU4 Realm 6 PvP"] = { auction = { [15347] = { price = 2920, quantity = 11, seen = time() - 86400 } }, lastScan = time() - 86400 }
markets["CAMWOW EU4 Realm 2 PvE"] = { auction = { [1] = { price = 1, quantity = 1, seen = time() } }, lastScan = time() }
local adopted = SR.DB:GetMarket()
check(adopted.auction[15347] and adopted.auction[15347].price == 2920 and markets["PvP Horde"] == adopted,
	"prices scanned under the old realm name carry over to the new auction house")
check(markets["CAMWOW EU4 Realm 6 PvP"] == nil and markets["CAMWOW EU4 Realm 2 PvE"] ~= nil, "only from a realm with the same ruleset")
check(OutputContains("Auction prices scanned on CAMWOW EU4 Realm 6 PvP now belong to PvP Horde"), "and SilkRoad says so")
check(SR.Prices:GetAuctionPrice(15347) == 2920, "so the old prices are used again")
M.faction = nil
check(SR.DB:GetMarketKey() == "PvP Horde", "while the game can't say yet, the last known auction house stands in")
M.faction = savedFaction
M.regionalRealms = false
M.gameRules[Enum.GameRule.PvPRuleset] = nil
check(SR.DB:GetMarketKey() == "Test Realm", "without regional realms, the realm name as before")
markets["PvP Horde"], markets["CAMWOW EU4 Realm 2 PvE"] = nil, nil
SR.DB.global.lastMarketKey = savedLastKey
for key, value in pairs(savedMarkets) do markets[key] = value end

---------------------------------------------------------------------------
step("random suffixes: each variant has its own price")
do
	local sword, saved = 990001, { browse = M.browse, replicate = M.replicate }
	M.items[sword] = { name = "Ribsplitter", icon = 1, quality = 2, sellPrice = 700 }
	M.localizedItemNames[sword] = "Ribsplitter"
	M.itemClasses[sword] = 2
	M.suffixes[21] = { name = "of the Whale", lines = {}, bonus = 12719 }
	M.suffixes[22] = { name = "of Agility", lines = {}, bonus = 12728 }
	M.suffixes[23] = { name = "of the Owl", lines = {}, bonus = 12691 }
	local function Lines(suffix, title, link)
		M.tooltipLines = {}
		addTooltipLines(GameTooltip, {
			id = sword, hyperlink = link or M.VariantLink(sword, suffix),
			lines = { { leftText = title or "Ribsplitter " .. M.suffixes[suffix].name } },
		})
		return table.concat(M.tooltipLines, "\n")
	end
	local function Money(copper) return "SilkRoad auction|" .. Util.FormatMoney(copper) end
	SR:SetSetting("autoScan", false)
	SR:SetSetting("tooltipQuantity", true)
	SR:SetSetting("tooltipDataAge", true)
	M.OpenAuctionHouse()
	M.browse = {
		{ sword, 5000, 3, 40, 21 }, { sword, 90000, 1, 40, 22 }, { sword, 80000, 2, 41, 22 }, { 2589, 40, 20 },
	}
	M.itemKeysLoading = true -- names arrive after the scan
	SR.Scanner:StartScan(false)
	M.RunTimers()
	local entry = SR.DB:GetMarket().auction[sword]
	check(Lines(22):find("SilkRoad on sale||cff808080no data", 1, true), "the on-sale line stays, without a number")
	check(entry.price == 5000 and entry.quantity == 6, "the item keeps its lowest price and total")
	check(Lines(22):find("no data", 1, true), "never another variant's price while names load")
	M.itemKeysLoading = false
	M.Advance(2)
	check(Lines(22):find(Money(80000), 1, true), "of Agility: its own lowest price")
	check(Lines(22):find("SilkRoad on sale|3", 1, true), "and only its own number on sale")
	check(Lines(22):find("SilkRoad data age", 1, true), "and its own age")
	check(Lines(21):find(Money(5000), 1, true) and Lines(21):find("SilkRoad on sale|3", 1, true), "of the Whale: its own")
	check(Lines(23):find("no data", 1, true) and Lines(23):find("SilkRoad on sale|0", 1, true) and not Lines(23):find("data age", 1, true),
		"a variant that wasn't listed: no price, 0 on sale")
	check(entry.variants[12728].price == 80000 and entry.variants[12719].price == 5000, "saved by suffix number")
	check(Lines(nil, "Ribsplitter de agilidad", M.VariantLink(sword, nil, 12956)):find(Money(80000), 1, true),
		"found in any language, with any of the suffix's bonus IDs")
	check(SR.Game.GetSuffixFromLink("item:12728::::::::48:1488:::::::::") == nil, "an item's own ID isn't mistaken for a suffix")
	M.suffixes[24] = { name = "of Agility", lines = {}, bonus = 12736 } -- one text for two suffixes, as in French
	local both = SR.Game.GetSuffixesByName(sword, "Ribsplitter  of Agility")
	check(#both == 0, "a name no suffix gives isn't guessed")
	M.items[sword + 1], M.localizedItemNames[sword + 1] = { name = "Kutlass", icon = 1, quality = 2, sellPrice = 1 }, "Kutlass"
	M.suffixes[22].name, M.suffixes[24].name = "de défense", "de défense"
	both = SR.Game.GetSuffixesByName(sword + 1, "Kutlass de défense")
	check(#both == 2 and both[1] == 12728 and both[2] == 12736, "a text shared by two suffixes gives both")
	M.suffixes[22].name, M.suffixes[24], M.items[sword + 1] = "of Agility", nil, nil
	check(Lines(22, nil, "item:" .. sword):find(Money(80000), 1, true), "the tooltip's title is enough when its link has no suffix")
	check(SR.Prices:GetAuctionPrice(sword) == 5000, "without a variant: the item's lowest price")
	check(SR.DB:GetMarket().auction[2589].variants == nil, "nothing extra saved for other items")

	-- Auctionator falls back to the item's price for a variant it never saw.
	rawset(_G, "Auctionator", { API = { v1 = {
		GetAuctionPriceByItemID = function() return 5000 end,
		GetAuctionPriceByItemLink = function(_, link) return link:find("12691", 1, true) and 7777 or 5000 end,
		IsAuctionDataExactByItemLink = function(_, link) return link:find("12691", 1, true) ~= nil end,
		GetAuctionAgeByItemLink = function() return 1 end,
	} } })
	check(Lines(23):find(Money(7777), 1, true) and Lines(23):find("seen yesterday", 1, true), "Auctionator's price for the exact variant")
	SR:SetSetting("priceSource", "auctionator")
	check(Lines(22):find(Money(80000), 1, true), "its fallback price is refused: SilkRoad's own is used")
	SR:SetSetting("priceSource", "auto")
	rawset(_G, "Auctionator", nil)

	-- Gone from a later scan; then a full scan by another addon.
	M.browse = { { sword, 6000, 1, 40, 21 } }
	SR.Scanner:StartScan(false)
	M.Advance(2)
	check(Lines(22):find(Money(80000), 1, true) and Lines(22):find("SilkRoad on sale|" .. SR.Prices:MarkPrice(Util.ColorText("0", SR.Prices.SUPPLY_COLOR), true), 1, true), "no longer listed: last price, 0 on sale, marked")
	M.replicate = { { sword, 1, 4000, 21 }, { sword, 1, 70000, 22 }, { sword, 1, 75000, 22 } }
	C_AuctionHouse.ReplicateItems()
	M.Advance(3)
	check(Lines(22):find(Money(70000), 1, true) and Lines(22):find("SilkRoad on sale|2", 1, true), "full scans keep variants apart too")
	check(Lines(21):find(Money(4000), 1, true), "for each of them")

	-- The full-bags helper values the variant in the bag.
	M.containerItems[0] = { [1] = { sword, 1, false, M.VariantLink(sword, 22) } }
	local bagItem = SR.Game.GetBagItems()[1]
	check(SR.BagSpace:ItemValue(sword, false, bagItem.variant) == SR.Prices:GetNetAuctionPrice(sword, bagItem.variant)
		and SR.BagSpace:ItemValue(sword, false, bagItem.variant) > 60000, "bag items are valued by variant")
	M.containerItems = {}
	SR:SetSetting("tooltipQuantity", false)
	SR:SetSetting("tooltipDataAge", false)
	SR:SetSetting("autoScan", true)
	SR.DB:GetMarket().auction[sword] = nil
	M.browse, M.replicate = saved.browse, saved.replicate
	M.CloseAuctionHouse()
	M.RunTimers()
end

step("full bags while looting")
local bagMarket = SR.DB:GetMarket()
local savedBagAuction = bagMarket.auction
bagMarket.auction = {
	[4306] = { price = 400, quantity = 10, seen = time() },  -- Silk Cloth: 400c, 380c after the cut
	[2589] = { price = 20, quantity = 10, seen = time() },   -- Linen Cloth
	[2996] = { price = 300, quantity = 10, seen = time() },  -- Bolt of Linen Cloth
}
M.containerItems = {
	[0] = { [1] = { 2589, 5 }, [2] = { 6948, 1 }, [3] = { 2996, 20 } }, -- Linen x5, Hearthstone, Bolts x20
	[1] = { [4] = { 4306, 1, true } },                                   -- one Silk Cloth, bound
}
local linenButton = M.CreateBagButton(0, 1)
local boundSilkButton = M.CreateBagButton(1, 4, true) -- in a closed bag
M.loot = { { money = 120 }, { 4306, 3 } } -- 3 Silk Cloth: 1140c at the auction house
local function InventoryFull() M.FireEvent("UI_ERROR_MESSAGE", 3, ERR_INV_FULL) end
InventoryFull()
check(not SR.BagGlow:IsAnyShown(), "off by default: nothing happens")
SR:SetSetting("lootSpaceHelper", true)
InventoryFull()
check(OutputContains("Bags full: Silk Cloth (") and OutputContains("is worth more than Linen Cloth x5"), "chat names the cheaper stacks")
local glowing = SR.BagGlow:GetShownButtons()
check(glowing[linenButton], "the cheapest stack glows red")
check(not OutputContains("Hearthstone ("), "items without a known value are never suggested")
check(M.bagsOpened == 0, "bags already open: not opened again")
check(not OutputContains("Bolt of Linen Cloth x20"), "stacks worth more than the loot (20 Bolts) aren't suggested")
M.Advance(9)
check(not SR.BagGlow:IsAnyShown(), "the glow fades after a few seconds")
-- Only the bound Silk Cloth (vendor price only) is cheaper, and its bag is closed.
M.containerItems[0][1] = nil
linenButton:Hide()
M.Advance(5)
InventoryFull()
check(M.bagsOpened == 1, "bags closed: SilkRoad opens them")
M.Advance(0.3)
check(SR.BagGlow:GetShownButtons()[boundSilkButton], "and the slot glows once its button is on screen")
M.Advance(9)
M.loot = { { money = 120 } }
InventoryFull()
check(not SR.BagGlow:IsAnyShown(), "only money to loot: nothing to compare")
M.loot, M.containerItems, M.closedBagButtons = {}, {}, {}
bagMarket.auction = savedBagAuction
SR:SetSetting("lootSpaceHelper", false)

---------------------------------------------------------------------------
step("merchant prices are recorded")
M.merchant = {
	{ 2678, 40, 1 },        -- Mild Spices, 40c each
	{ 6260, 500, 5 },       -- Blue Dye, sold in fives for 5s
	{ 9999, 100, 1, true }, -- bought with tokens: skipped
	{ 4234, 600, 1, false, 2 }, -- Heavy Leather, only 2 in stock: a limited offer, skipped
}
M.FireEvent("MERCHANT_SHOW")
M.FireEvent("MERCHANT_UPDATE")
M.RunTimers()
local vendorPrices = SR.DB.global.vendorPrices
check(vendorPrices[2678].price == 40 and vendorPrices[2678].seen == time(), "merchant price recorded")
check(vendorPrices[6260].price == 100, "stacks recorded per item")
check(vendorPrices[9999] == nil, "token purchases skipped")
check(vendorPrices[4234] == nil, "limited-stock offers aren't recorded as vendor items")
check(SR.Prices:GetVendorBuyPrice(2678) == 40 and select(2, SR.Prices:GetVendorBuyPrice(2678)) == "recorded", "recorded prices win")
-- Event vendors aren't recorded: the Darkmoon Faire is gone most of the month.
M.merchant = { { 2321, 90, 1 } } -- Fine Thread at Lhara, unlimited
M.npcID = 14846
M.FireEvent("MERCHANT_SHOW")
M.RunTimers()
check(vendorPrices[2321] == nil, "event vendors' prices aren't recorded")
M.npcID = 3364 -- Borya
M.FireEvent("MERCHANT_UPDATE")
M.RunTimers()
check(vendorPrices[2321] and vendorPrices[2321].price == 90, "regular vendors' are")
vendorPrices[2321], M.npcID, M.merchant = nil, nil, {}

-- In a function of its own: a Lua function holds 200 local variables at most.
;(function()
---------------------------------------------------------------------------
-- Upgrades
---------------------------------------------------------------------------
local function Wait(seconds) -- in steps, for work spread over many short timers
	for _ = 1, seconds do M.Advance(1) end
end
local function UpgradePage()
	for _, page in ipairs(SR.UI:GetPages()) do
		if page.id == "upgrades" then return page end
	end
end
local function UpgradeRow(tbl, itemID, suffix)
	for _, row in ipairs(tbl.rows) do
		if row.itemID == itemID and (not suffix or (row.gear.itemKey and row.gear.itemKey.itemSuffix == suffix)) then
			return row
		end
	end
end
-- A category by its path of names: Category("Armor", "Type 4.4", "Slot 1").
local function Category(...)
	local list, found = SR.Upgrades:GetCategories(), nil
	for _, label in ipairs({ ... }) do
		found = nil
		for _, category in ipairs(list or {}) do
			if category.label == label then found = category end
		end
		if not found then return nil end
		list = found.children
	end
	return found
end
-- Clicks a row of the category menu, as a player does; nothing for "All gear".
local function ClickMenu(menu, ...)
	local category = Category(...)
	assert(category or select("#", ...) == 0, "no category " .. table.concat({ ... }, " > "))
	for _, rowFrame in ipairs(menu.ScrollBox.__active) do
		if rowFrame.entry.category == category then
			M.Click(rowFrame)
			return
		end
	end
	error("no menu row " .. table.concat({ ... }, " > "), 2)
end
local function MenuLabels(menu)
	local labels = {}
	for _, entry in ipairs(menu.entries) do labels[#labels + 1] = entry.label end
	return table.concat(labels, ",")
end
local HEAD, WEAPONS, ARMOR = "Slot 1", AUCTION_CATEGORY_WEAPONS, AUCTION_CATEGORY_ARMOR
local ONE_HAND, TWO_HAND, MISC = AUCTION_SUBCATEGORY_ONE_HANDED, AUCTION_SUBCATEGORY_TWO_HANDED, AUCTION_SUBCATEGORY_MISCELLANEOUS
local PLATE, LEATHER = "Type 4.4", "Type 4.2"
local savedLevel, savedQuestie = M.level, LibQuestieDB
do
	local function Gear(itemID, name, slot, classID, subclassID, level, itemLevel, stats, extra)
		M.items[itemID] = { name = name, quality = 3, icon = 1, sellPrice = 1 }
		M.gear[itemID] = { slot = slot, classID = classID, subclassID = subclassID, level = level, itemLevel = itemLevel, stats = stats }
		for key, value in pairs(extra or {}) do M.gear[itemID][key] = value end
	end
	Gear(16731, "Old Helm", 1, 4, 4, 55, 60, { ITEM_MOD_STRENGTH_SHORT = 10, RESISTANCE0_NAME = 500 })
	Gear(12640, "Lionheart Helm", 1, 4, 4, 56, 61, { ITEM_MOD_STRENGTH_SHORT = 18, ITEM_MOD_CRIT_RATING_SHORT = 28, ITEM_MOD_HIT_RATING_SHORT = 20, RESISTANCE0_NAME = 565 })
	Gear(13404, "Mask", 1, 4, 2, 57, 62, { ITEM_MOD_STRENGTH_SHORT = 14, RESISTANCE0_NAME = 150 })
	Gear(2244, "Old Sword", 21, 2, 7, 50, 55, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 40 })
	Gear(18832, "Raid Sword", 13, 2, 7, 60, 70, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 50 })
	Gear(12784, "Big Axe", 17, 2, 1, 58, 63, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 60 })
	Gear(11815, "Trinket", 12, 4, 0, 50, 58, { ITEM_MOD_ATTACK_POWER_SHORT = 20 }, { classes = "Mage, Priest" })
end
M.level, M.class = 60, "WARRIOR"
M.equipped = { [1] = 16731, [16] = 2244 }
local questNpcs = {
	[501] = { name = "Baron", spawns = { [209] = { { 50, 50 } } } },
	[502] = { name = "Raid boss", spawns = { [2717] = { { 50, 50 } } } },
}
rawset(_G, "LibQuestieDB", {
	RequireContract = function(version) return version == 4 end,
	Item = { Get = function(id, key)
		if key == "npcDrops" and id == 13404 then return { 501 } end
		if key == "npcDrops" and id == 18832 then return { 502 } end
		if key == "questRewards" and id == 11815 then return { 77 } end
	end },
	Npc = { Get = function(id, key) return questNpcs[id] and questNpcs[id][key] end },
	Quest = { Get = function() return nil end },
	Object = { Get = function() return nil end },
})
SR.Sources:ResetCache()

step("upgrades: sources and slots")
check(SR.GearData.instances[2717] == "raid" and SR.GearData.instances[209] == "dungeon", "the data knows which areas are instances")
check(SR.Sources:GetKinds(13404).dungeon and SR.Sources:GetKinds(13404).place == "Shadowfang Keep", "a dungeon drop, and where")
check(SR.Sources:GetKinds(18832).raid and not SR.Sources:GetKinds(18832).drop, "a raid drop")
check(SR.Sources:GetKinds(11815).quest and SR.Sources:GetKinds(12640).crafted, "a quest reward and a crafted item")
rawset(_G, "ForeverDungeonJournal_NS", { DB = { Stratholme = { bosses = { { name = "Balnazzar", loot = { { 16731, "Old Helm" } } } }, quests = {} } } })
SR.Sources:ResetCache()
check(SR.Sources:GetKinds(16731).dungeon and SR.Sources:GetKinds(16731).place == "Stratholme", "the Dungeon Journal addon's loot counts")
rawset(_G, "ForeverDungeonJournal_NS", { DB = "changed" })
SR.Sources:ResetCache()
check(not SR.Sources:HasJournal() and not SR.Sources:GetKinds(16731).dungeon, "a journal in another shape is ignored")
rawset(_G, "ForeverDungeonJournal_NS", nil)
SR.Sources:ResetCache()

check(Category(ARMOR, MISC, "Type 4.6") and Category(ARMOR, PLATE, HEAD), "warriors use shields and plate")
check(not Category(ARMOR, AUCTION_SUBCATEGORY_RELIC), "but no relics")
check(#Category(ARMOR, PLATE).children == 8, "eight slots of plate")
M.class = "MAGE"
check(Category(ARMOR, "Type 4.1", HEAD) and not Category(ARMOR, PLATE) and not Category(ARMOR, MISC, "Type 4.6"), "mages only see cloth, and no shields")
check(Category(ARMOR, MISC, AUCTION_SUBCATEGORY_CLOAK) and Category(WEAPONS, ONE_HAND, "Type 2.19") and not Category(WEAPONS, AUCTION_SUBCATEGORY_RANGED), "cloaks and wands where the auction house has them")
M.class = "DRUID"
check(#Category(ARMOR, AUCTION_SUBCATEGORY_RELIC).children == 1, "druids have their own relics")
-- From the client's SkillLineAbility and SpellEquippedItems tables (build 1.60.1.71309).
for class, expected in pairs({
	WARRIOR = "0,1,2,3,4,5,6,7,8,10,13,15,16,18", PALADIN = "0,1,4,5,6,7,8", HUNTER = "0,1,2,3,6,7,8,10,13,15,16,18",
	ROGUE = "0,2,3,4,7,13,15,16,18", PRIEST = "4,10,15,19", SHAMAN = "0,1,4,5,10,13,15", MAGE = "7,10,15,19",
	WARLOCK = "7,10,15,19", DRUID = "4,5,6,10,13,15",
}) do
	M.class = class
	local usable = {}
	for subclassID = 0, 20 do
		if SR.Upgrades:CanUse({ classID = 2, subclassID = subclassID, slot = 13 }) then usable[#usable + 1] = subclassID end
	end
	check(table.concat(usable, ",") == expected, class .. "'s weapons: " .. table.concat(usable, ","))
end
M.class = "ROGUE"
check(Category(WEAPONS, ONE_HAND, "Type 2.0") and not Category(WEAPONS, TWO_HAND), "rogues find axes in the menu, but nothing two-handed")
M.class = "WARRIOR"

-- Scores by the test's own scale, as another addon gives them.
local GEAR_SCORES = { [16731] = 10, [12640] = 50, [13404] = 30, [2244] = 200, [18832] = 250, [12784] = 300 }
local function NewPoise()
	return {
		ready = true,
		Stats = { Get = function(_, link)
			local id = tonumber(link:match("item:(%d+)"))
			return { id = id, bear = link:find(":12949:", 1, true) ~= nil }
		end },
		Scales = {
			Active = function() return { key = "arms", name = "Arms" } end,
			Score = function(_, info, hand)
				assert(hand == "main" or hand == "off", "Poise's hands")
				return ((GEAR_SCORES[info.id] or 1) + (info.bear and 30 or 0)) * (hand == "off" and 0.5 or 1)
			end,
		},
	}
end

step("upgrades: only with an addon that scores gear")
SR.UI:OpenPage("upgrades")
check(SR.UI.currentPageID == "overview", "no page without one")
SlashCmdList.SILKROAD("upgrades")
check(OutputContains("A gear scoring addon is required"), "the command says what's missing")
check(#SR.Scores:GetInstalled() == 0 and SR.Scores:AskIfNeeded() == nil and SR.Scores:GetActive() == nil, "nothing to ask either")
SR:SetSetting("upgrades.scoreSource", "silkroad")
check(SR.Scores:GetActive() == nil, "a source that no longer exists counts as none")
SR:SetSetting("upgrades.scoreSource", "auto")
rawset(_G, "Poise", NewPoise())

step("upgrades: the page")
SR.UI:OpenPage("upgrades")
local upPage = UpgradePage()
check(upPage.Levels.Min:GetText() == "45" and upPage.Levels.Max:GetText() == "60", "the level range starts around the character's")
local upgradesNav
for _, button in ipairs(SR.UI.navButtons) do
	if button.pageID == "upgrades" then upgradesNav = button end
end
check(SR.UI.currentPageID == "upgrades" and upgradesNav:IsEnabled(), "with one, the page is there")
check(MenuLabels(upPage.Menu) == "All gear,Weapons,Armor", "closed, the menu is the auction house's")
ClickMenu(upPage.Menu, ARMOR)
check(MenuLabels(upPage.Menu) == "All gear,Weapons,Armor,Type 4.4,Type 4.3,Type 4.2,Type 4.1,Miscellaneous", "armour opens into its types, plate first")
ClickMenu(upPage.Menu, ARMOR, LEATHER)
check(MenuLabels(upPage.Menu):find("Type 4.2,Slot 1,Slot 3,Slot 5,Slot 6,Slot 7,Slot 8,Slot 9,Slot 10,Type 4.1", 1, true), "and a type into its slots")
local openRows = 0
for _, entry in ipairs(upPage.Menu.entries) do openRows = openRows + (entry.selected and 1 or 0) end
check(openRows == 2, "both are lit")
ClickMenu(upPage.Menu, ARMOR, LEATHER)
check(upPage.Menu.selected == Category(ARMOR), "a second click goes back up")
ClickMenu(upPage.Menu, ARMOR)
check(upPage.Menu.selected == nil and MenuLabels(upPage.Menu) == "All gear,Weapons,Armor", "and closes it")
ClickMenu(upPage.Menu, ARMOR)
M.Advance(1)
check(upPage.Status:GetText():find("left"), "says how many are still loading")
Wait(30)
local lionheart, mask = UpgradeRow(upPage.Table, 12640), UpgradeRow(upPage.Table, 13404)
check(lionheart and mask and lionheart.gain > mask.gain, "better helms found, the best one first")
check(not UpgradeRow(upPage.Table, 16731), "the helm worn isn't an upgrade")
check(not UpgradeRow(upPage.Table, 18832), "nor is anything for another slot")
check(mask.source:find("Dungeon: Shadowfang Keep", 1, true) and lionheart.source:find("Crafted", 1, true), "each row says where it comes from")
check(lionheart.rating.percent > 0 and SR.UpgradeViews.FormatGain(lionheart.rating):find("%+%d"), "by how much")
check(lionheart.gain == 40 and lionheart.profile.source.id == "poise", "the addon's scores decide")
SR.UpgradeViews.ShowRowTooltip(upPage.Table, lionheart)
local changes = {}
for _, change in ipairs(SR.Upgrades:Compare(lionheart.gear, lionheart.rating)) do changes[change.name] = change.value end
check(changes.Hit == 20 and changes.Strength == 8 and changes.Armor == 65, "stat by stat")

ClickMenu(upPage.Menu, ARMOR, PLATE)
ClickMenu(upPage.Menu, ARMOR, PLATE, HEAD)
Wait(30)
check(UpgradeRow(upPage.Table, 12640) and not UpgradeRow(upPage.Table, 13404), "one type of gear only")
ClickMenu(upPage.Menu, ARMOR)
upPage.SearchBox:SetText("mask")
Wait(30)
check(#upPage.Table.rows == 1 and UpgradeRow(upPage.Table, 13404), "filtered by name")
upPage.SearchBox:SetText("")
M.PickDropdown(upPage.Sources, 6) -- Dungeon off
Wait(30)
check(SR:GetSetting("upgrades.sources.dungeon") == false and not UpgradeRow(upPage.Table, 13404)
	and UpgradeRow(upPage.Table, 12640), "filtered by source")
check(upPage.Sources.__text == "Sources: 6 of 8", "the button says how many are ticked")
M.PickDropdown(upPage.Sources, 6)
upPage.Levels.Max:SetText("56")
M.RunScript(upPage.Levels.Max, "OnEditFocusLost")
Wait(30)
check(UpgradeRow(upPage.Table, 12640) and not UpgradeRow(upPage.Table, 13404), "filtered by level")
upPage.Levels.Max:SetText("")
M.RunScript(upPage.Levels.Max, "OnEditFocusLost")
Wait(30)
check(UpgradeRow(upPage.Table, 13404), "an empty box is no limit")
M.Click(upPage.OnlyUpgrades)
M.Advance(1)
M.equipped[1] = 12640
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, false)
M.Advance(1)
check(UpgradeRow(upPage.Table, 12640).rating.worn and UpgradeRow(upPage.Table, 13404).gain < 0, "new gear on: everything is compared again")
M.Click(upPage.OnlyUpgrades)
M.equipped[1] = 16731
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, false)

ClickMenu(upPage.Menu, ARMOR, MISC)
ClickMenu(upPage.Menu, ARMOR, MISC, "Slot 12")
Wait(30)
check(not UpgradeRow(upPage.Table, 11815), "gear for other classes is left out")
ClickMenu(upPage.Menu, WEAPONS)
Wait(30)
local raidSword = UpgradeRow(upPage.Table, 18832)
check(raidSword.gain == 125 and raidSword.rating.slotID == "offhand", "a one-hander goes where it helps most: the empty off hand")
check(UpgradeRow(upPage.Table, 12784).gain == 100, "a two-hander against an empty off hand")
M.canDualWield = false
SR:Fire("UPGRADES_CHANGED")
M.Advance(1)
raidSword = UpgradeRow(upPage.Table, 18832)
check(raidSword.gain == 50 and raidSword.rating.slotID == "mainhand", "or in the main hand, for who can't use two")
M.canDualWield = true
M.equipped[17] = 18832
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, false)
M.Advance(1)
check(not UpgradeRow(upPage.Table, 12784), "with both hands used, it has to beat the two")
M.equipped[17] = nil
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, false)
M.Advance(1)

-- Poise judges weapons as a pair: its own percentage, of both hands.
do
	local verdicts = {}
	Poise.Upgrades = { Check = function(_, link) return verdicts[tonumber(link:match("item:(%d+)"))] end }
	local function Weapon(itemID, slot)
		return { itemID = itemID, slot = slot, link = "item:" .. itemID, name = "Weapon", stats = {} }
	end
	local function Rate(gear)
		SR.Scores:Invalidate()
		return SR.Upgrades:Rate(gear, SR.Upgrades:GetProfile())
	end
	M.equipped[17] = 18832 -- 125 there; 12784's place is the main hand's 200
	local main = SR.Upgrades:GetWorn(16)
	check(main and main.itemID == 2244, "a one-hander in the main hand")
	GEAR_SCORES[1001], GEAR_SCORES[1002] = 278, 278
	verdicts[1001] = { score = 278, slot = 16, usable = true, upgrade = true, gain = 24 }
	local rating = Rate(Weapon(1001, 13))
	check(rating.percent == 0.24 and math.abs(rating.gain - 0.24 * 325) < 0.01 and rating.slotID == "mainhand",
		"the percentage is Poise's, and the points fit it")
	rating = Rate(Weapon(1002, 21))
	check(rating == nil, "no rating while Poise doesn't know yet")
	verdicts[1002] = false
	rating = Rate(Weapon(1002, 21))
	check(rating.slotID == "mainhand" and rating.gain == 78 and #rating.rivals == 1 and rating.rivals[1].itemID == 2244,
		"main-hand weapons only compete with the main hand")
	rating = Rate(Weapon(1002, 22))
	check(rating.slotID == "offhand" and rating.gain == 14 and rating.rivals[1].itemID == 18832, "and off-hand ones with the off hand")
	verdicts[1001] = { score = 139, slot = 17, usable = true, upgrade = true, gain = 4 }
	rating = Rate(Weapon(1001, 13))
	check(rating.slotID == "offhand" and rating.rivals[1].itemID == 18832, "in the hand Poise puts it in")
	verdicts[1001] = { score = 278, slot = 16, usable = true, upgrade = true, gain = 30, moved = "Krol Blade" }
	rating = Rate(Weapon(1001, 13))
	local lines = {}
	SR.UpgradeViews.AddComparison({ gear = Weapon(1001, 13), rating = rating }, function(text) lines[#lines + 1] = text end)
	check(rating.rivals[1].itemID == 18832 and lines[1]:find("Raid Sword", 1, true) and lines[2] == "Krol Blade moves to the off hand",
		"moving the main hand's weapon across gives up the off hand's")
	verdicts[1001] = { score = 278, slot = 16, usable = true, upgrade = false, change = -3 }
	check(Rate(Weapon(1001, 13)).gain < 0, "what Poise says is worse is worse")
	Poise.Upgrades.Check = function() error("changed") end
	check(Rate(Weapon(1001, 13)).gain == 78, "an error there: SilkRoad's own comparison")
	Poise.Upgrades = nil
	M.equipped[17] = nil
	SR.Scores:Invalidate()
	SR:Fire("UPGRADES_CHANGED")
	M.Advance(1)
end

local sourceRow = UpgradeRow(upPage.Table, 18832)
SR.SourcePopup:ShowItem(sourceRow.itemID)
upPage:ShowRowMenu(sourceRow, upPage.Table)
M.PickContextMenu("Add to a buy list...")
M.PickContextMenu("New buy list")
check(OutputContains("Added Raid Sword to the buy list Raid Sword."), "a row can go on a buy list")

step("upgrades: scores from other addons")
ClickMenu(upPage.Menu, ARMOR)
Wait(30)
check(SR.Scores:GetActive().id == "poise" and SR.Scores:AskIfNeeded() == nil, "the only one installed is used without asking")
check(upPage.Profile.__menu.items[1].text == "Poise: Arms" or SR.Upgrades:GetProfile().label == "Arms", "with the scale in use there")
Poise.ready = false
upPage:Refresh()
check(#upPage.Table.rows == 0 and upPage.Table.config.emptyBody:find("Poise has no scores", 1, true), "an addon that isn't ready: the page says so")
Poise.ready = true
M.Advance(2)
check(UpgradeRow(upPage.Table, 12640), "and asks it again a moment later")
GEAR_SCORES[13404], GEAR_SCORES[12640] = 100, 10
SR.Scores:Invalidate()
SR:Fire("UPGRADES_CHANGED")
M.Advance(1)
mask = UpgradeRow(upPage.Table, 13404)
check(mask and mask.gain == 90 and not UpgradeRow(upPage.Table, 12640), "its scores decide what's an upgrade")
GEAR_SCORES[13404], GEAR_SCORES[12640] = 30, 50

local pawnValues = { [13404] = 5, [12640] = 50 }
rawset(_G, "PawnIsReady", function() return true end)
rawset(_G, "PawnGetAllScalesEx", function()
	return { { Name = "Hidden", LocalizedName = "Hidden", IsVisible = false }, { Name = "Fury", LocalizedName = "Warrior: Fury", IsVisible = true },
		{ Name = "Prot", LocalizedName = "Warrior: Protection", IsVisible = true } }
end)
rawset(_G, "PawnGetItemData", function(link) return { id = tonumber(link:match("item:(%d+)")) } end)
rawset(_G, "PawnGetSingleValueFromItem", function(item, scale)
	return 999, scale == "Fury" and (pawnValues[item.id] or 10) or 10 -- enchanted, then plain
end)
local zygorScored = false
rawset(_G, "ZygorGuidesViewer", { ItemScore = {
	active_set = 1, ActiveRuleSet = { specname = "Leveling" },
	GetItemScore = function(self, link)
		if not zygorScored then return -1, false, "no info yet" end
		return tonumber(link:match("item:(%d+)")) == 12640 and 30 or 10, true, "scored ok"
	end,
} })
local choice = SR.Scores:AskIfNeeded()
check(choice and choice:IsShown() and #SR.Scores:GetInstalled() == 3, "several and none chosen: a dialog asks")
choice:Hide()
check(SR:GetSetting("upgrades.scoreSource") == "auto" and SR.Scores:AskIfNeeded(), "closed without an answer, it asks again")
check(choice.buttons[2]:GetText() == "Pawn" and not (choice.buttons[4] and choice.buttons[4]:IsShown()), "one button each")
M.Click(choice.buttons[2])
check(not choice:IsShown() and SR.Scores:GetActive().id == "pawn", "the one clicked is used")
check(SR.Scores:AskIfNeeded() == nil, "and it doesn't ask again")
M.Advance(3)
check(UpgradeRow(upPage.Table, 12640).gain == 40 and not UpgradeRow(upPage.Table, 13404), "the open page follows, without enchants")
check(#SR.Upgrades:GetProfiles() == 2, "only the scales shown for the character")
SR.Upgrades:SetProfile("Prot")
M.Advance(3)
check(#upPage.Table.rows == 0 and SR.DB.char.upgradeProfiles.pawn == "Prot", "another of its scales")
SR.Upgrades:SetProfile("Fury")

SR.UI:OpenPage("settings")
local upSettings
for _, page in ipairs(SR.UI:GetPages()) do
	if page.id == "settings" then upSettings = page end
end
upSettings:SelectTab("upgrades")
local scoreDropdown = upSettings.controls[#upSettings.controls - 3] -- the Income tab has three after it
check(#scoreDropdown.__menu.items == 4, "Settings: automatic, and the three addons")
M.PickDropdown(scoreDropdown, 4)
check(SR:GetSetting("upgrades.scoreSource") == "zygor", "changed in the settings")
SR.UI:OpenPage("upgrades")
M.Advance(1)
check(not UpgradeRow(upPage.Table, 12640), "an addon still loading the item has no score yet")
zygorScored = true
M.Advance(2)
check(UpgradeRow(upPage.Table, 12640) and UpgradeRow(upPage.Table, 12640).gain == 20, "it's asked again a moment later")
ZygorGuidesViewer.ItemScore.GetItemScore = function() error("changed in an update") end
SR.Scores:Invalidate()
upPage:UpdateRows()
check(#upPage.Table.rows == 0, "an error in the other addon doesn't break the page")
rawset(_G, "ZygorGuidesViewer", nil)
check(SR.Scores:GetChosen() == nil and SR.Scores:AskIfNeeded(), "the addon chosen was removed: asks again")
choice:Hide()
rawset(_G, "Poise", NewPoise())
for _, name in ipairs({ "PawnIsReady", "PawnGetAllScalesEx", "PawnGetItemData", "PawnGetSingleValueFromItem" }) do rawset(_G, name, nil) end
SR:SetSetting("upgrades.scoreSource", "auto")
M.Advance(3)

step("upgrades: the auction house tab")
M.browse = { { 12640, 5000000, 1, 61 }, { 13404, 0, 1, 62 }, { 16731, 20000, 1, 60, 5 }, { 11815, 100, 1, 58 }, { 16731, 10000, 1, 60 } }
M.suffixes[5] = { name = "of the Bear", lines = { "+40 Strength" }, stats = { ITEM_MOD_STRENGTH_SHORT = 30 }, bonus = 12949 }
for _, itemID in ipairs({ 12640, 13404, 16731 }) do M.ahNotCommodity[itemID] = true end
SR:SetSetting("autoScan", false)
M.OpenAuctionHouse()
M.Advance(1)
local upTab = SR.UpgradesTab
rawset(_G, "Poise", nil)
M.FireEvent("AUCTION_HOUSE_SHOW")
LibAHTab:SetSelected("SilkRoadBuyLists")
M.Click(upTab.TabButton)
check(not upTab.panel:IsVisible() and SR.BuyListsTab.panel:IsVisible(), "without an addon that scores gear, the tab doesn't open")
check(upTab.TabButton:IsShown() and upTab.TabButton:GetAlpha() < 1, "it's greyed out")
M.RunScript(upTab.TabButton, "OnEnter")
check(GameTooltip:IsShown() and (M.tooltipTexts[#M.tooltipTexts] or ""):find("Poise, Pawn", 1, true), "and its tooltip says why")
M.RunScript(upTab.TabButton, "OnLeave")
rawset(_G, "Poise", NewPoise())
M.FireEvent("AUCTION_HOUSE_SHOW")
check(upTab.TabButton:GetAlpha() == 1, "with one, it isn't")
M.Click(upTab.TabButton)
check(upTab.panel:IsVisible() and SR.AuctionUpgrades.state == "idle", "opens without searching")
check(upTab.Table.config.emptyTitle == "Choose what to look for", "and says what to do")
local searchesBefore = M.browseRequests
ClickMenu(upTab.Menu, ARMOR)
ClickMenu(upTab.Menu, ARMOR, PLATE)
check(M.browseRequests == searchesBefore, "opening a type of gear doesn't search yet")
ClickMenu(upTab.Menu, ARMOR, PLATE, HEAD)
check(M.browseRequests == searchesBefore + 1, "choosing a slot in it does")
local plateHelms = M.browseQuery.itemClassFilters
check(M.browseQuery.minLevel == 45 and M.browseQuery.maxLevel == 60 and #plateHelms == 1 and plateHelms[1].classID == 4
	and plateHelms[1].subClassID == 4 and plateHelms[1].inventoryType == 1, "for that type, that slot and the level range")
M.Advance(3)
local bear = UpgradeRow(upTab.Table, 16731, 5)
check(#upTab.Table.rows == 2 and UpgradeRow(upTab.Table, 12640) and bear, "only upgrades with a buyout, one row for each variant")
check(bear.name == "Old Helm of the Bear" and bear.gear.stats.strength == 40 and bear.price == 20000, "suffixes count, and have their own price")
check(bear.link:find("item:16731:", 1, true) and bear.link:find(":12949:", 1, true), "addons that score links get the variant's own link")
SR.UpgradeViews.ShowRowTooltip(upTab.Table, bear)
check(GameTooltip.__link == bear.link, "and its tooltip is the variant's")
M.noSampleLinks, GameTooltip.__itemKey = true, nil
SR.UpgradeViews.ShowRowTooltip(upTab.Table, bear)
check(GameTooltip.__link == bear.link and GameTooltip.__itemKey == nil, "even once the auction house no longer gives a link")
M.noSampleLinks = nil
M.equipped[1] = bear.link
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, false)
M.Advance(1)
check(not UpgradeRow(upTab.Table, 16731, 5) and SR.Upgrades:GetWorn(1).stats.strength == 40, "worn gear counts its suffix too")
M.equipped[1] = 16731
M.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, false)
M.Advance(1)
bear = UpgradeRow(upTab.Table, 16731, 5)

M.ahListings[16731] = { { 1, 20000 } }
upTab.Table:OnRowClicked({ row = bear }, "LeftButton")
check(SR.AuctionBuyer.itemKey == bear.entry.itemKey and not upTab.Card.BuyButton:IsEnabled(), "the one selected is searched")
M.RunTimers()
check(upTab.Card.BuyButton:IsEnabled() and upTab.Card.Name:GetText():find("of the Bear", 1, true), "ready to buy")
local bagsBefore = M.bags[16731] or 0
M.Click(upTab.Card.BuyButton)
check(upTab.Card.BuyButton:GetText():find("Confirm", 1, true) and (M.bags[16731] or 0) == bagsBefore, "the first click only shows the price")
M.Click(upTab.Card.BuyButton)
M.RunTimers()
check(M.bags[16731] == bagsBefore + 1, "the second one buys it")

-- The Buy Lists tab shares the buyer: each tab takes its item back.
LibAHTab:SetSelected("SilkRoadBuyLists")
local swordList = SR.BuyLists:Create("Tab switching")
SR.BuyLists:AddItem(swordList.id, 2589, 1)
SR.BuyListsTab:ShowList(swordList.id)
SR.BuyListsTab:SelectItem(2589)
M.RunTimers()
LibAHTab:SetSelected("SilkRoadUpgrades")
check(SR.AuctionBuyer.itemKey == bear.entry.itemKey, "back on Upgrades, its item is searched again")
M.RunTimers()
LibAHTab:SetSelected("SilkRoadBuyLists")
check(SR.AuctionBuyer.itemID == 2589 and SR.AuctionBuyer.itemKey == nil, "and the buy list's on Buy Lists")
M.RunTimers()
LibAHTab:SetSelected("SilkRoadUpgrades")

ClickMenu(upTab.Menu, WEAPONS)
M.Click(upTab.SearchButton)
local weaponTypes = 0
for _, filter in ipairs(M.browseQuery.itemClassFilters) do
	weaponTypes = weaponTypes + 1
	check(filter.classID == 2 and filter.inventoryType == nil, "weapons are searched by type alone")
end
check(weaponTypes == 14, "Search looks for every type a warrior can use")
M.Advance(3)
upTab.SearchBox:SetText("lion")
ClickMenu(upTab.Menu)
check(M.browseQuery.searchString == "lion" and upTab.entry == nil, "all gear, by name")
for _, filter in ipairs(M.browseQuery.itemClassFilters) do
	check(filter.inventoryType == nil, "with no slots: whole types cover them")
end
upTab.SearchBox:SetText("")
M.Advance(3)

-- One list of browse results for everyone.
ClickMenu(upTab.Menu, ARMOR)
ClickMenu(upTab.Menu, ARMOR, PLATE)
check(SR.Scanner:StartScan(false), "a price scan starts")
ClickMenu(upTab.Menu, ARMOR, PLATE, HEAD)
check(SR.AuctionUpgrades.state == "scanning" and SR.Scanner.state ~= "idle", "a search waits for it instead of breaking it")
M.Advance(3)
check(SR.Scanner.state == "idle" and #upTab.Table.rows == 2, "and runs right after")
M.Click(upTab.SearchButton)
SR.Scanner:StartScan(false)
check(SR.AuctionUpgrades.state == "scanning", "a scan that starts during a search puts it off")
M.Advance(3)
check(SR.AuctionUpgrades.state == "ready" and #upTab.Table.rows == 2, "until it's done")
M.Click(upTab.SearchButton)
C_AuctionHouse.SendBrowseQuery({ searchString = "linen", sorts = {} })
check(SR.AuctionUpgrades.state == "failed", "someone else's search ends it")
M.Advance(3)
check(upTab.Status:GetText():find("replaced", 1, true), "and the tab says why")
M.browseFails = true
M.Click(upTab.SearchButton)
M.Advance(3)
check(SR.AuctionUpgrades.state == "failed", "a search the auction house refuses")
M.ahSearchThrottled = true
M.Click(upTab.SearchButton)
check(SR.AuctionUpgrades.state == "throttled", "waits for the throttle")
M.ahSearchThrottled = false
M.FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
M.browsePageSize = 2
M.Advance(3)
check(SR.AuctionUpgrades.state == "ready" and #upTab.Table.rows == 2, "then reads every page")
M.browsePageSize = 500
M.browseSilent = true
M.Click(upTab.SearchButton)
M.Advance(31)
check(SR.AuctionUpgrades.state == "failed", "gives up when there's no answer")
M.browseSilent = false
M.CloseAuctionHouse()
check(SR.AuctionUpgrades.state == "idle" and #SR.AuctionUpgrades.entries == 0, "closing the auction house clears it")
M.Advance(3)
rawset(_G, "Poise", nil)
SR.UI:OpenPage("overview")
check(upgradesNav:IsShown() and not upgradesNav:IsEnabled(), "without the addon, the page is greyed out again")
rawset(_G, "LibQuestieDB", savedQuestie)
SR.Sources:ResetCache()
M.level, M.equipped = savedLevel, {}

end)()

-- Materials Blizzard changed after the data was generated (a function: the main one is out of locals).
;(function()
	step("recipes: the data has the materials of build 1.60.1.71619")
	local function Counts(id)
		local counts = {}
		for _, reagent in ipairs(SR.Recipes:GetRecipe(id).reagents) do counts[reagent.itemID] = reagent.count end
		return counts
	end
	local titans, mana, phalanx = Counts(17635), Counts(17580), Counts(1250778)
	check(titans[8846] == 20 and titans[13423] == 6, "Flask of the Titans: 20 Gromsblood, 6 Stonescale Oil")
	check(mana[13463] == 2 and mana[13467] == 1, "Major Mana Potion: 2 Dreamfoil, 1 Icecap")
	check(phalanx[13464] == 2 and phalanx[8838] == 2, "Elixir of the Phalanx: 2 Sungrass")
	check(SR.StaticData.recipes[1277783] ~= nil, "and its new recipes (Drums of Glory)")

	local FLASK, MANA, WISDOM = 17635, 17580, 17636
	local corrections = SR.DB.global.recipeReagents
	local savedWindow, savedSchematics = M.tradeSkill, M.schematics
	local function Schematic(...)
		local slots = {}
		for i = 1, select("#", ...), 2 do
			local itemID, count = select(i, ...)
			slots[#slots + 1] = { required = true, quantityRequired = count, reagents = { { itemID = itemID } } }
		end
		return { name = "Test", icon = 1, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots }
	end
	local reads = 0
	local readSchematic = C_TradeSkillUI.GetRecipeSchematic
	C_TradeSkillUI.GetRecipeSchematic = function(...)
		reads = reads + 1
		return readSchematic(...)
	end
	local updates = 0
	SR:RegisterCallback("RECIPES_UPDATED", function() updates = updates + 1 end)
	local function ReadWindow()
		M.FireEvent("TRADE_SKILL_LIST_UPDATE")
		M.RunTimers()
	end

	step("recipes: materials changed since then come from the professions window")
	M.schematics = {
		[FLASK] = Schematic(8846, 10, 13423, 3, 13468, 1, 8925, 1),
		[MANA] = Schematic(8925, 1, 13467, 1, 13463, 2), -- as in the data, in another order
	}
	M.tradeSkill = { professionID = 171, name = "Alchemy", recipes = { [FLASK] = true, [MANA] = true, [WISDOM] = false } }
	local flask = SR.Recipes:GetRecipe(FLASK)
	SR.Recipes:GetRecipesUsing(8846)
	SR.DB:GetMarket().auction[8846] = { price = 100, quantity = 50, seen = time() }
	local before = SR.Recipes:Evaluate(flask)
	ReadWindow()
	check(Counts(FLASK)[8846] == 10 and Counts(FLASK)[13423] == 3, "the recipe has the game's amounts")
	check(corrections[FLASK] and corrections[FLASK].build == 71619, "saved with the client's build")
	local after = SR.Recipes:Evaluate(flask)
	check(before.reagents[1].count == 20 and after.reagents[1].count == 10, "and its cost counts them")
	check(corrections[MANA] == nil, "the same materials in another order save nothing")
	check(corrections[WISDOM] == nil and Counts(WISDOM)[13463] == 20, "a recipe the game hasn't loaded keeps the data's")
	check(updates == 2, "one update for the window, one for all the changes")

	step("recipes: each recipe is compared once per session")
	reads = 0
	ReadWindow()
	check(reads == 1, "only the one that wasn't loaded is asked for again")
	M.schematics[WISDOM] = Schematic(13463, 20, 13467, 6, 13468, 1)
	M.schematics[WISDOM].reagentSlotSchematics[4] = { required = true, quantityRequired = 1, reagents = {} }
	ReadWindow()
	check(corrections[WISDOM] == nil and #SR.Recipes:GetRecipe(WISDOM).reagents == 4, "a half-loaded recipe changes nothing")
	M.schematics[WISDOM] = Schematic(13463, 15, 13467, 6, 13468, 1, 8925, 1)
	ReadWindow()
	check(corrections[WISDOM] and Counts(WISDOM)[13463] == 15, "until it's complete")

	step("recipes: a whole profession is compared a few recipes at a time")
	M.tradeSkill = { professionID = 197, name = "Tailoring", recipes = {} }
	local total = 0
	for id, row in pairs(SR.StaticData.recipes) do
		if row[1] == 197 and total < 60 and id ~= 2963 and id ~= 8776 then
			total = total + 1
			M.tradeSkill.recipes[id] = false
			M.schematics[id] = Schematic(2589, 77)
		end
	end
	reads, updates = 0, 0
	local most, after0 = 0, C_Timer.After
	C_Timer.After = function(delay, callback)
		after0(delay, function()
			local start = reads
			callback()
			most = math.max(most, reads - start)
		end)
	end
	ReadWindow()
	C_Timer.After = after0
	check(reads == 60 and most == 25, "60 recipes, 25 per frame at most")
	check(updates == 2, "still a single update for the changes")

	step("recipes: saved materials last until the data is newer")
	SR.Recipes:OnInitialize()
	check(Counts(FLASK)[8846] == 10, "kept after a reload")
	corrections[FLASK].build = 71618
	SR.Recipes:OnInitialize()
	check(corrections[FLASK] == nil and Counts(FLASK)[8846] == 20, "dropped once the data comes from a newer build")
	check(corrections[WISDOM] and Counts(WISDOM)[13463] == 15, "the others stay")

	step("recipes: a saved recipe the data now has isn't counted twice")
	local count = SR.Recipes:CountAll()
	SR.DB.global.recipes[FLASK] = { recipeID = FLASK, name = "Flask of the Titans", skillLineID = 171, reagents = {} }
	check(SR.Recipes:CountAll() == count, "same number of recipes")
	SR.DB.global.recipes[FLASK] = nil

	for id in pairs(corrections) do corrections[id] = nil end
	SR.Recipes:OnInitialize()
	C_TradeSkillUI.GetRecipeSchematic = readSchematic
	M.tradeSkill, M.schematics = savedWindow, savedSchematics
end)()

-- Average prices (a function: the main one is out of locals).
;(function()
	local Offers, Prices = SR.AuctionOffers, SR.Prices
	step("average prices: the arithmetic")
	local function Averages(...)
		local result = Offers:Compute({ ... })
		return result and table.concat({ result.average5, result.average10, result.trimmed5, result.trimmed10 }, " ")
	end
	check(Averages() == nil, "no offers, no average")
	check(Averages(1, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000) == "800 900 1000 1000", "one absurdly cheap offer")
	check(Averages(500000, 10000, 10000) == "173333 173333 10000 10000", "one absurdly dear offer, in any order")
	check(Averages(10, 100) == "55 55 55 55", "two offers have no middle price: both count")
	check(Averages(100, 110, 120, 130, 140) == "120 120 120 120", "exactly five")
	check(Averages(100, 110, 120, 130, 140, 150) == "120 125 120 125", "the five cheapest of six")
	check(Averages(50, 100, 200) == "117 117 117 117", "exactly half and twice the middle price still count")
	check(Averages(1, 1, 1000, 1000) == "501 501 1000 1000", "an even number of offers")
	local kept = {}
	for price = 40, 1, -1 do Offers:Insert(kept, price) end
	check(#kept == 20 and kept[1] == 1 and kept[20] == 20, "only the cheapest offers of a full scan are kept, sorted")

	local FLASK = 17635 -- 8846, 13423, 13468, 8925 -> 13510
	local GROMS, OIL, LOTUS, VIAL, TITANS = 8846, 13423, 13468, 8925, 13510
	local market = SR.DB:GetMarket()
	local saved = {
		known = SR.DB.char.knownRecipes, favorites = SR.DB.global.favoriteRecipes, plan = SR.Planner.current,
		selected = SR.DB.settings.buyLists.selected, auction = market.auction, lastScan = market.lastScan,
		listings = M.ahListings, browse = M.browse, autoScan = SR:GetSetting("autoScan"), tracked = SR.Game.GetTrackedRecipes,
	}
	SR.DB.char.knownRecipes, SR.DB.global.favoriteRecipes = { [FLASK] = true }, {}
	SR.Planner.current, SR.DB.settings.buyLists.selected, market.auction = nil, nil, {}
	SR.Game.GetTrackedRecipes = function() return {} end
	SR:SetSetting("autoScan", false)
	for _, id in ipairs({ GROMS, OIL, LOTUS, VIAL, TITANS }) do
		M.items[id] = M.items[id] or { name = "Item " .. id, icon = 1, quality = 1, sellPrice = 1 }
	end
	M.browse = { { GROMS, 1, 100 }, { OIL, 500, 1 }, { LOTUS, 9000, 40 }, { TITANS, 200000, 6 } }
	M.ahListings = {
		[GROMS] = { { 200, 1 }, { 1, 1000, sellers = 4 }, { 20, 1000, own = 20 }, { 50, 1000, own = 5, sellers = 6 } },
		[LOTUS] = { { 40, 9000 } },
		[TITANS] = { { 1, 200000 }, { 5, 220000 } },
	}
	local function Scan()
		M.ahSearches = {}
		SR.Scanner:StartScan(false)
		M.RunTimers()
	end
	local function Age(seconds)
		for _, entry in pairs(market.auction) do entry.averageSeen = entry.averageSeen and entry.averageSeen - seconds end
	end
	M.OpenAuctionHouse()
	LibAHTab:SetSelected("SilkRoad")

	step("average prices: off by default")
	check(SR:GetSetting("auctionPrice") == "lowest" and SR:GetSetting("ignoreExtremeOffers") == true, "cheapest offer; extremes ignored once averaging")
	Scan()
	check(#M.ahSearches == 0 and market.auction[GROMS].average5 == nil, "no extra searches")
	check(Prices:GetAuctionPrice(GROMS) == 1 and Prices:DescribeAuctionPrice(GROMS, "silkroad") == nil, "the cheapest offer, as always")

	step("average prices: choosing one reads the offers")
	SR:SetSetting("auctionPrice", "average5")
	check(Offers.state == "reading" and Offers.total == 3, "right away after a recent scan; one unit for sale needs no search")
	M.RunTimers()
	check(Offers.state == "idle" and #M.ahSearches == 3, "a search per item")
	local groms = market.auction[GROMS]
	check(groms.price == 1 and groms.average5 == 800 and groms.average10 == 900 and groms.trimmed5 == 1000,
		"sellers sharing a price count one by one whatever the amount, the player's own don't")
	check(Prices:GetAuctionPrice(GROMS) == 1000, "extreme offers ignored")
	SR:SetSetting("ignoreExtremeOffers", false)
	check(Prices:GetAuctionPrice(GROMS) == 800, "or not, without another scan")
	SR:SetSetting("auctionPrice", "average10")
	check(Prices:GetAuctionPrice(GROMS) == 900 and Prices:GetAcquireCost(GROMS) == 900, "average of ten, in costs too")
	check(Prices:DescribeAuctionPrice(GROMS, "silkroad") == SR.L["average of %d"]:format(10)
		and Prices:DescribeAuctionPrice(GROMS, "auctionator") == SR.L["cheapest offer"]
		and Prices:DescribeAuctionPrice(VIAL, "silkroad") == SR.L["cheapest offer"], "and it says which price it is")
	check(Prices:GetAuctionPrice(OIL) == 500, "a single unit: its price")
	check(Prices:GetAuctionPrice(TITANS) == 210000, "fewer offers than chosen: the average of those there are")
	check(Prices:GetAuctionPrice(GROMS, { suffix = 1 }) == nil, "variants have no averages")
	SR:SetSetting("auctionPrice", "lowest")
	check(Prices:GetAuctionPrice(GROMS) == 1, "back to the cheapest offer at once")
	SR:SetSetting("auctionPrice", "average5")

	step("average prices: how long they last")
	Scan()
	check(#M.ahSearches == 0 and groms.average5 == 800, "items read in the last 15 minutes are skipped")
	Age(1000)
	Scan()
	check(#M.ahSearches == 3, "then read again")
	rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() return 30 end } } })
	SR:SetSetting("priceSource", "auctionator")
	check(Prices:GetAuctionPrice(GROMS) == 800, "before Auctionator's price")
	check(Prices:GetAuctionPrice(VIAL) == 30, "which is used without an average")
	M.now = M.now + 4 * 3600
	check(Prices:GetAuctionPrice(GROMS) == 30, "and once the average is over 3 hours old")
	rawset(_G, "Auctionator", nil)
	SR:SetSetting("priceSource", "auto")
	check(Prices:GetAuctionPrice(GROMS) == 800, "with no other source, an average as old as the lowest price still counts")
	groms.seen = time()
	check(Prices:GetAuctionPrice(GROMS) == 1, "not one much older than it")

	step("average prices: the player goes first")
	local function StartPass()
		Offers:Stop()
		M.Advance(31)
		Age(100000)
		M.ahSearches = {}
		market.lastScan = time()
		Offers:Start()
	end
	StartPass()
	C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(2589), {}, false)
	M.RunTimers()
	check(Offers.state == "paused" and #M.ahSearches == 2, "waits after the player searches")
	SR.AuctionHouseTab:Update() -- it does so by itself twice a second
	check(ahPanel.Progress:IsShown() and ahPanel.Progress.Text:GetText() == SR.L["Average prices: %d of %d (waiting)"]:format(1, 3),
		"the SilkRoad tab shows how far it is")
	M.Advance(31)
	check(Offers.state == "idle" and #M.ahSearches == 4, "then goes on where it was")
	StartPass()
	local frame = AuctionHouseFrame.CommoditiesBuyFrame
	frame:Show()
	M.Advance(60)
	check(Offers.state == "paused" and #M.ahSearches == 1, "waits while an item is open in Blizzard's window")
	frame:Hide()
	M.RunTimers()
	check(Offers.state == "idle" and #M.ahSearches == 3, "goes on once it's closed")

	StartPass()
	M.RunTimers()
	M.Advance(31)
	Age(100000)
	SR.AuctionBuyer:Select(LOTUS)
	M.RunTimers()
	M.Advance(31)
	SR.AuctionBuyer:Buy(2)
	M.ahSearches = {}
	Offers:Start()
	M.Advance(60)
	check(SR.AuctionBuyer.state == "confirm" and SR.AuctionBuyer.quote.total == 18000 and #M.ahSearches == 0,
		"never searches during a purchase, and the quote is the real offers'")
	SR.AuctionBuyer:Cancel()
	SR.AuctionBuyer:Reset()
	M.Advance(31)
	check(Offers.state == "idle" and #M.ahSearches == 3, "goes on after it")

	step("average prices: silence, throttle and closing")
	StartPass()
	Offers:Stop()
	Age(100000)
	M.ahSearches, M.ahSearchThrottled = {}, true
	Offers:Start()
	M.RunTimers()
	check(#M.ahSearches == 0 and Offers.state == "reading", "waits for the search throttle")
	M.ahSearchThrottled, M.ahSearchSilent = false, true
	M.RunTimers()
	for _ = 1, 4 do M.Advance(10) end
	check(Offers.state == "idle" and #M.ahSearches == 3, "gives up when nothing answers")
	M.ahSearchSilent = false
	StartPass()
	local updates = 0
	SR:RegisterCallback("PRICES_UPDATED", function() updates = updates + 1 end)
	M.ahSearchSilent = true
	M.RunTimers()
	M.CloseAuctionHouse()
	M.ahSearchSilent = false
	local searches = #M.ahSearches
	M.Advance(60)
	check(Offers.state == "idle" and #M.ahSearches == searches, "closing the auction house stops it")
	SR:SetSetting("autoScan", true)
	M.OpenAuctionHouse()
	M.RunTimers()
	M.Advance(2)
	check(Offers.state == "idle" and #M.ahSearches == searches + 2 and time() - market.auction[TITANS].averageSeen < 5, "opening it again soon reads the rest, not what it had")
	check(updates > 0, "prices are refreshed at the end")
	SR:SetSetting("autoScan", false)

	step("average prices: another addon's full scan has every offer")
	M.now = M.now + 1000
	M.replicate = { { GROMS, 10, 10 }, { GROMS, 1, 1000 }, { GROMS, 2, 2000 }, { GROMS, 1, 1, owner = "Tester" }, { 2589, 1, 70 }, { 2589, 20, 1000 } }
	M.ahSearches = {}
	C_AuctionHouse.ReplicateItems()
	M.RunTimers()
	check(groms.average5 == 667 and groms.trimmed5 == 1000, "averages without the player's own auction")
	check(market.auction[2589].average5 == 60 and #M.ahSearches == 0, "of every item, with no searches")

	step("average prices: the settings")
	SR.UI:OpenPage("settings")
	settingsPage:SelectTab("prices")
	local dropdown, extremes = settingsPage.controls[12], settingsPage.controls[13]
	SR:SetSetting("ignoreExtremeOffers", true)
	settingsPage:Refresh()
	check(extremes:IsEnabled() and extremes:GetChecked(), "the checkbox works with an average")
	M.Click(extremes)
	check(SR:GetSetting("ignoreExtremeOffers") == false, "and changes the setting")
	M.PickDropdown(dropdown, 1)
	check(SR:GetSetting("auctionPrice") == "lowest" and not extremes:IsEnabled(), "greyed out with the cheapest offer")
	M.PickDropdown(dropdown, 3)
	check(SR:GetSetting("auctionPrice") == "average10" and extremes:IsEnabled(), "available again")

	M.CloseAuctionHouse()
	SR:SetSetting("auctionPrice", "lowest")
	SR:SetSetting("ignoreExtremeOffers", true)
	SR:SetSetting("autoScan", saved.autoScan)
	SR.DB.char.knownRecipes, SR.DB.global.favoriteRecipes, SR.Planner.current = saved.known, saved.favorites, saved.plan
	SR.DB.settings.buyLists.selected, market.auction, market.lastScan = saved.selected, saved.auction, saved.lastScan
	M.ahListings, M.browse, SR.Game.GetTrackedRecipes = saved.listings, saved.browse, saved.tracked
end)()

-- Few on sale (a function: the main one is out of locals).
;(function()
	local Prices, L, ICON = SR.Prices, SR.L, SR.Prices.SUPPLY_ICON
	local GROMS, OIL, LOTUS, VIAL, TITANS, FLASK = 8846, 13423, 13468, 8925, 13510, 17635
	local market = SR.DB:GetMarket()
	local savedAuction, savedScan, savedBags = market.auction, market.lastScan, M.bags
	market.auction, market.lastScan, M.bags = {}, time(), {}
	local function OnSale(itemID, quantity)
		market.auction[itemID] = { price = 1000, quantity = quantity, seen = time() }
	end
	local function Supply(quantity, needed)
		OnSale(GROMS, quantity)
		return (Prices:GetSupply(GROMS, needed))
	end

	step("few on sale: when it warns")
	check(Supply(0) == "none" and Supply(0, 3) == "none", "none on sale")
	check(Supply(5) == "few" and Supply(1) == "few" and Supply(6) == nil, "few: up to 5")
	check(Supply(39, 40) == "short" and Supply(40, 40) == nil and Supply(41, 40) == nil, "short: fewer than needed")
	check(Supply(3, 4) == "short" and Supply(3, 3) == "few", "short goes before few")
	OnSale(GROMS, 12)
	check(Prices:DescribeSupply(GROMS, 40) == L["Only %d on sale, you need %d"]:format(12, 40), "in words")
	check(Prices:DescribeSupply(GROMS, 12.5) == L["Only %d on sale, you need %d"]:format(12, 13), "part of a unit needs a whole one")
	check(Prices:GetSupply(OIL, 5) == nil, "never scanned: no warning")
	OnSale(GROMS, 1)
	market.lastScan = time() - 3 * 3600
	check(Prices:GetSupply(GROMS) == "few", "a scan 3 hours old still counts")
	market.lastScan = time() - 3 * 3600 - 1
	check(Prices:GetSupply(GROMS) == nil, "an older one doesn't")
	market.lastScan = nil
	check(Prices:GetSupply(GROMS) == nil, "nor does no scan at all")
	market.lastScan = time()
	local savedVendor = SR.DB.global.vendorPrices[GROMS]
	SR.DB.global.vendorPrices[GROMS] = { price = 10, seen = time() }
	check(Prices:GetSupply(GROMS, 40) == nil, "not for what vendors sell for less")
	SR.DB.global.vendorPrices[GROMS] = { price = 5000, seen = time() }
	check(Prices:GetSupply(GROMS, 40) == "short", "but it does when the auction house is cheaper")
	SR.DB.global.vendorPrices[GROMS] = savedVendor
	local BLADE = 2098 -- a class the mock calls a weapon
	M.items[BLADE] = M.items[BLADE] or { name = "Blade", icon = 1, quality = 2, sellPrice = 1 }
	local savedClass = M.itemClasses[BLADE]
	M.itemClasses[BLADE] = 2
	OnSale(BLADE, 1)
	check(Prices:GetSupply(BLADE) == nil and Prices:GetSupply(BLADE, 2) == "short", "one piece of gear is normal, unless two are needed")
	market.auction[BLADE].quantity = 9
	market.auction[BLADE].variants = { [7] = { price = 5, quantity = 0, seen = time() }, [8] = { price = 5, quantity = 4, seen = time() } }
	check(Prices:GetSupply(BLADE, nil, { suffix = 7 }) == "none" and Prices:GetSupply(BLADE, nil, { suffix = 8 }) == nil,
		"a variant goes by its own number")
	M.itemClasses[BLADE] = savedClass

	step("few on sale: recipes")
	local function Column(tbl, key)
		for _, column in ipairs(tbl.columns) do
			if column.key == key then return column end
		end
	end
	local function TooltipOf(tbl, row)
		M.tooltipLines, M.tooltipTexts = {}, {}
		tbl:OnRowEnter({ row = row })
		return table.concat(M.tooltipTexts, "\n")
	end
	OnSale(GROMS, 19) OnSale(OIL, 100) OnSale(LOTUS, 100) OnSale(VIAL, 100) OnSale(TITANS, 2)
	SR.UI:Show()
	SR.UI:SelectPage("recipes")
	PickProfession(171)
	M.RunTimers()
	local tbl, row = recipesPage.Table, RowFor(FLASK)
	check(Column(tbl, "cost").format(row.cost, row) == ICON .. " " .. SR.Util.FormatMoney(row.cost), "the cost is marked")
	check(Column(tbl, "auctionPrice").format(row.auctionPrice, row):find(ICON, 1, true), "so is the price of the product")
	local text = TooltipOf(tbl, row)
	check(text:find(ICON .. " " .. L["Only %d on sale, you need %d"]:format(19, 20), 1, true)
		and text:find(L["Few on sale: %d"]:format(2), 1, true), "and the tooltip says why")
	OnSale(GROMS, 20) OnSale(TITANS, 50)
	check(not Column(tbl, "cost").format(row.cost, row):find(ICON, 1, true)
		and not Column(tbl, "auctionPrice").format(row.auctionPrice, row):find(ICON, 1, true)
		and not TooltipOf(tbl, row):find(ICON, 1, true), "nothing with enough on sale")
	market.auction[TITANS] = nil
	check(Column(tbl, "auctionPrice").format(nil, row) == SR.Util.FormatMoney(nil), "nor without a price")

	step("few on sale: buy lists count what's left to buy")
	local list = SR.BuyLists:Create("Supply")
	SR.BuyLists:AddItem(list.id, GROMS, 30, true)
	local function ListRow() return SR.BuyLists:BuildItemRows(list)[1] end
	check(ListRow().supplyWarning == L["Only %d on sale, you need %d"]:format(20, 30), "20 on sale, 30 to buy")
	for name, items in pairs({ page = buyPage.Items, tab = SR.BuyListsTab.Items }) do
		check(Column(items, "unitPrice").kind == "price", "marked on the " .. name)
		check(TooltipOf(items, ListRow()):find(ICON, 1, true), "explained on the " .. name)
	end
	M.bags = { [GROMS] = 10 }
	check(ListRow().supplyWarning == nil, "with 10 in the bags, 20 are enough")
	OnSale(GROMS, 0)
	M.bags = { [GROMS] = 30 }
	check(ListRow().supplyWarning == nil, "nothing left to buy, nothing to warn about")
	SR.BuyLists:Delete(list.id)

	step("few on sale: shopping list")
	OnSale(GROMS, 20)
	local rows = guidePage:BuildShoppingRows({ shopping = {
		{ itemID = GROMS, need = 40, have = 10, buy = 30, unitCost = 1000, source = "auction", total = 30000 },
		{ itemID = GROMS, need = 40, have = 25, buy = 15, unitCost = 1000, source = "auction", total = 15000 },
		{ itemID = GROMS, need = 40, have = 0, buy = 40, unitCost = 5, source = "vendor", total = 200 },
	} })
	check(rows[1].supplyWarning == L["Only %d on sale, you need %d"]:format(20, 30), "warns about what's left to buy")
	check(rows[2].supplyWarning == nil and rows[3].supplyWarning == nil, "not when that's enough, nor for vendor goods")
	check(Column(guidePage.Shopping, "unitCost").kind == "price" and TooltipOf(guidePage.Shopping, rows[1]):find(ICON, 1, true),
		"marked and explained")
	guidePage.Shopping:SetRows({ rows[1] })
	local shown = false
	for _, cell in ipairs(guidePage.Shopping.ScrollBox.__active[1].cells) do
		shown = shown or (cell.Text:GetText() or ""):find(ICON, 1, true) ~= nil
	end
	check(shown, "the mark is on the row")

	step("few on sale: Price Database and item tooltips")
	OnSale(GROMS, 3)
	SR.UI:OpenPage("prices")
	pricesPage:Lookup(GROMS)
	check(pricesPage.lines.onSale.Value:GetText():find(L["Few on sale: %d"]:format(3), 1, true), "the Price Database says it")
	OnSale(GROMS, 0)
	pricesPage:RefreshResult()
	check(pricesPage.lines.onSale.Value:GetText():find(ICON .. " |cff808080" .. L["None in the last scan"], 1, true), "and marks none on sale")
	OnSale(GROMS, 30)
	pricesPage:RefreshResult()
	check(not pricesPage.lines.onSale.Value:GetText():find(ICON, 1, true), "nothing for 30")
	local savedQuantity = SR:GetSetting("tooltipQuantity")
	local function ItemTooltip()
		M.tooltipLines = {}
		SR.Tooltip:AddPriceLines(GameTooltip, { id = GROMS })
		return table.concat(M.tooltipLines, "\n")
	end
	OnSale(GROMS, 3)
	SR:SetSetting("tooltipQuantity", true)
	check(ItemTooltip():find(L["SilkRoad on sale"] .. "|" .. ICON, 1, true), "the tooltip's number on sale is marked")
	SR:SetSetting("tooltipQuantity", false)
	check(not ItemTooltip():find(ICON, 1, true), "only when that line is on")
	SR:SetSetting("tooltipQuantity", savedQuantity)

	market.auction, market.lastScan, M.bags = savedAuction, savedScan, savedBags
end)()

-- Keeping a route and swapping its recipes (a function of its own: see the 200 locals above).
;(function()
	local Planner, L = SR.Planner, SR.L
	local settings = SR.DB.settings.guide
	local savedSettings = { mode = settings.mode, availability = settings.availability, resale = settings.resale,
		target = settings.target, profession = settings.profession }
	local market = SR.DB:GetMarket()
	local savedAuction, savedBags, savedMerchants = market.auction, M.bags, SR.DB.global.vendorPrices
	local savedScan = market.lastScan
	local savedSkill, savedColors = M.professions[1][3], SR.DB.global.recipeColors
	SR.DB.char.guideRoutes = {}
	M.bags, SR.DB.global.vendorPrices, SR.DB.global.recipeColors = {}, {}, {}

	-- A price for everything the profession uses. factor: [itemID] = times dearer.
	local function SetPrices(skillLine, factor)
		market.auction = {}
		for _, recipe in ipairs(SR.Recipes:GetRecipes(skillLine)) do
			for _, reagent in ipairs(recipe.reagents) do
				local id = reagent.itemID
				market.auction[id] = { price = (100 + id % 7 * 10) * (factor and factor[id] or 1), quantity = 500, seen = time() }
			end
		end
	end
	local function Shape(plan)
		local parts = {}
		for _, step in ipairs(plan.steps) do
			parts[#parts + 1] = ("%s:%d-%d"):format(step.gap and "gap" or step.recipe.id, step.from, step.to)
		end
		return table.concat(parts, " ")
	end
	local function At(plan, skill)
		for _, step in ipairs(plan.steps) do
			if skill >= step.from and skill < step.to then return step end
		end
	end
	local function SetSkill(skill)
		M.professions[1][3] = skill
		M.FireEvent("SKILL_LINES_CHANGED")
		M.RunTimers()
	end
	local function Show(skillLine)
		guidePage.skillLine, settings.profession = skillLine, skillLine
		guidePage:Refresh()
	end
	local function Keep(on)
		guidePage.KeepCheck:SetChecked(on)
		M.RunScript(guidePage.KeepCheck, "OnClick")
	end
	local function SetTarget(target)
		guidePage.TargetInput:SetText(tostring(target))
		M.RunScript(guidePage.TargetInput, "OnEnterPressed")
	end
	local function RowOf(step)
		for _, frame in ipairs(guidePage.Steps.ScrollBox.__active) do
			if frame.row.step == step then return frame end
		end
	end
	local function StepMenu(step)
		M.Click(RowOf(step), "RightButton")
	end
	local function MenuLabels()
		local labels = {}
		for _, item in ipairs(M.contextMenu.items) do
			if item.kind == "button" then labels[#labels + 1] = item.text end
		end
		return labels
	end
	local function Has(list, label)
		for _, other in ipairs(list) do
			if other == label then return true end
		end
		return false
	end
	-- Picks the n-th alternative for the step at a skill, and returns it.
	local function Swap(skill, index)
		local step = At(guidePage.plan, skill)
		local alternatives = Planner:Alternatives(guidePage.skillLine, step, guidePage.planOptions, guidePage.plan)
		StepMenu(step)
		M.PickContextMenu(L["Use another recipe..."])
		local labels = MenuLabels()
		check(#labels == #alternatives and #labels > 0 and #labels <= 3, "up to three alternatives")
		M.PickContextMenu(index or 1)
		return alternatives[index or 1], step, labels[index or 1]
	end
	local function Notice() return guidePage.RouteNotice:IsShown() and guidePage.RouteNotice:GetText() or "" end
	local function Saved() return SR.DB.char.guideRoutes[guidePage.skillLine] end
	-- What a reload does: only what the game saves survives.
	local function Copy(value)
		if type(value) ~= "table" then
			check(type(value) ~= "function" and type(value) ~= "userdata", "saved data is plain")
			return value
		end
		local copy = {}
		for key, inner in pairs(value) do copy[key] = Copy(inner) end
		return copy
	end
	local function Reload()
		SR.DB.char.guideRoutes = Copy(SR.DB.char.guideRoutes)
		SilkRoadCharDB = SR.DB.char
		SR.DB:OnInitialize()
		settings = SR.DB.settings.guide
		SR.Recipes:ForgetDroppedProfessions()
		guidePage:Refresh()
	end
	-- Prices that make the first step's recipe a bad choice.
	local function Spoil(skillLine, plan)
		local factor = {}
		for _, reagent in ipairs(plan.steps[1].recipe.reagents) do factor[reagent.itemID] = 50 end
		SetPrices(skillLine, factor)
	end

	SR.UI:Show()
	SR.UI:SelectPage("guide")
	settings.availability, settings.resale, settings.target = "trainer", "none", 150
	SetSkill(75)

	for _, mode in ipairs(Planner.MODES) do
		step("kept route: " .. mode)
		SR.DB.char.guideRoutes = {}
		settings.mode = mode
		SetPrices(197)
		Show(197)
		check(not guidePage.KeepCheck:GetChecked() and Notice() == "", "nothing kept at first")
		local before = guidePage.plan
		local shape, cost = Shape(before), before.totalCost
		Keep(true)
		check(Shape(guidePage.plan) == shape and guidePage.plan.totalCost == cost, "keeping changes nothing")
		check(guidePage.plan.saving == nil and Notice() == "", "and there's nothing to save yet")
		check(#Saved().kept > 0 and Saved().basis.mode == mode and Saved().kept[1].price == nil, "saved with its choices, no prices")
		Spoil(197, before)
		guidePage:Refresh()
		check(Shape(guidePage.plan) == shape, "new prices don't change the recipes")
		check(guidePage.plan.totalCost > cost and Planner.current == guidePage.plan, "but they do change the cost")
		local new = Planner:Plan(197, { from = 75, to = 150, mode = mode, availability = "trainer", resale = guidePage:Resale() })
		if mode ~= "static" then
			check(Shape(new) ~= shape, "where a new route would be another one")
			check(math.abs(guidePage.plan.saving - (guidePage.plan.totalCost + guidePage.plan.learningCost - new.totalCost - new.learningCost)) < 1,
				"it says what that would save")
			check(Notice():find(L["A new route would save about %s."]:sub(1, 12), 1, true), "in one line")
			-- Materials already in the bags cost nothing more.
			M.bags = {}
			for _, item in ipairs(guidePage.plan.shopping) do M.bags[item.itemID] = item.need end
			guidePage:Refresh()
			check(Shape(guidePage.plan) == shape, "bags don't change the route")
			if mode == "cheapest" then
				check(guidePage.plan.saving == nil and Notice() == "", "with everything bought, a new route saves nothing")
			end
			M.bags = {}
		end

		-- Skill goes up inside the first step.
		local first = At(guidePage.plan, 75)
		local crafts, rest = first.crafts, Shape(guidePage.plan):match("%-%d+ (.*)$")
		check(first.to > 76, "the first step has room")
		local atStart = Copy(SR.DB.char.guideRoutes)
		SetSkill(first.to - 1)
		check(guidePage.plan.steps[1].recipe == first.recipe and guidePage.plan.steps[1].crafts < crafts, "a skill-up leaves fewer crafts")
		check(Shape(guidePage.plan):match("%-%d+ (.*)$") == rest, "and the later steps alone")
		SetSkill(first.to + 1)
		check(Shape(guidePage.plan):match("%-%d+ (.*)$") == rest:match("%-%d+ (.*)$") and #guidePage.plan.changes == 0,
			"points already passed aren't a problem")
		SetSkill(75) -- skill only goes down by dropping the profession, so put the route back
		SR.DB.char.guideRoutes = atStart
		guidePage:Refresh()
		check(Shape(guidePage.plan) == shape, "still the same route")

		-- Target.
		local kept = Copy(Saved().kept)
		SetTarget(170)
		check(Shape(guidePage.plan):find(kept[1].recipeID .. ":75-", 1, true) == 1 and guidePage.plan.to == 170, "a higher target keeps the steps")
		for skill = 75, 149 do
			local a, b = At(guidePage.plan, skill), At(before, skill)
			if a.recipe ~= b.recipe then check(false, "same recipe at " .. skill) end
		end
		local longer = Shape(guidePage.plan)
		SetPrices(197)
		guidePage:Refresh()
		check(Shape(guidePage.plan) == longer, "and the new points are kept too")
		SetTarget(100)
		check(guidePage.plan.to == 100 and guidePage.plan.steps[#guidePage.plan.steps].to == 100, "a lower target cuts it")
		check(At(guidePage.plan, 99).recipe == At(before, 99).recipe, "with the same recipes")
		SetTarget(150)

		-- Reload.
		Reload()
		check(guidePage.KeepCheck:GetChecked() and Shape(guidePage.plan) == shape, "kept after a reload")

		step("swaps: " .. mode)
		local chosen, swappedStep, label = Swap(75)
		check(label:find(chosen.recipe.name, 1, true) == 1 and label:find(SR.Util.FormatMoney(math.abs(chosen.difference)), 1, true),
			"with its cost and the difference")
		local swapped = guidePage.plan.steps[1]
		check(swapped.recipe == chosen.recipe and swapped.swap and swapped.to == chosen.to and swapped.crafts == chosen.crafts, "the step uses it")
		check(RowOf(swapped).row.nameText:find(L["(swapped)"], 1, true), "with a mark")
		check(guidePage.UndoSwapsButton:IsShown() and guidePage.KeepCheck:GetChecked(), "undo all is offered, and the route is still kept")
		check(At(guidePage.plan, 149).recipe == At(before, 149).recipe, "the other steps stay")
		StepMenu(swapped)
		check(Has(MenuLabels(), L["Back to the suggested recipe"]), "its menu can go back")
		M.PickContextMenu(L["Back to the suggested recipe"])
		check(Shape(guidePage.plan) == shape and not guidePage.UndoSwapsButton:IsShown(), "and does")
		StepMenu(guidePage.plan.steps[1])
		check(not Has(MenuLabels(), L["Back to the suggested recipe"]), "a step that isn't swapped can't")

		-- Keeping a route with a swap keeps the suggested recipe under it.
		Keep(false)
		check(Saved().kept == nil and Saved().basis == nil, "unticking forgets the route")
		local free = Shape(guidePage.plan)
		Swap(75)
		check(guidePage.plan.steps[1].swap and not guidePage.KeepCheck:GetChecked(), "swaps work without keeping")
		local withSwap = Shape(guidePage.plan)
		Keep(true)
		check(Shape(guidePage.plan) == withSwap, "keeping it changes nothing")
		Reload()
		check(Shape(guidePage.plan) == withSwap and guidePage.plan.steps[1].swap, "a swap survives a reload")
		M.Click(guidePage.UndoSwapsButton)
		check(At(guidePage.plan, 75).recipe == swappedStep.recipe and Saved().swaps == nil, "undoing gives back the suggested recipe")
		check(Shape(guidePage.plan) == free, "and the whole route")
		Keep(false)
	end

	step("swaps: overlapping and grey part-way")
	SR.DB.char.guideRoutes = {}
	settings.mode = "cheapest"
	SetPrices(197)
	local list = Planner.AddSwap(nil, { recipeID = 1, from = 80, to = 100 })
	list = Planner.AddSwap(list, { recipeID = 2, from = 90, to = 95 })
	local text = {}
	for _, swap in ipairs(list) do text[#text + 1] = ("%d:%d-%d"):format(swap.recipeID, swap.from, swap.to) end
	check(table.concat(text, " ") == "1:80-90 2:90-95 1:95-100", "a new swap replaces only what it covers")
	list = Planner.AddSwap(list, { recipeID = 3, from = 70, to = 100 })
	check(#list == 1 and list[1].recipeID == 3, "all of it, when it covers everything")

	-- A long step, and a recipe that turns grey inside it.
	Show(197)
	local fake = { gap = false, from = 75, to = 150, recipe = guidePage.plan.steps[1].recipe, crafts = 75, candidate = guidePage.plan.steps[1].candidate }
	local short
	for _, alternative in ipairs(Planner:Alternatives(197, fake, guidePage.planOptions, guidePage.plan)) do
		if alternative.to < 150 then short = alternative end
	end
	check(short ~= nil, "an alternative covers part of the step")
	local _, gray = SR.Recipes:GetSkillLevels(short.recipe)
	check(short.to == gray, "up to the skill where it turns grey")
	guidePage:ShowAlternatives(fake, guidePage.frame or guidePage.Steps)
	local said = false
	for _, label in ipairs(MenuLabels()) do said = said or label:find(L["up to %d"]:format(short.to), 1, true) ~= nil end
	check(said, "and the menu says so")
	guidePage:SetSwaps({ { recipeID = short.recipe.id, from = 75, to = 150 } })
	check(At(guidePage.plan, gray - 1).recipe == short.recipe and At(guidePage.plan, gray).recipe ~= short.recipe and guidePage.plan.gaps == 0,
		"the planner fills the rest")
	check(guidePage.plan.changes[1].from == gray and guidePage.plan.changes[1].to == 150
		and Notice():find(short.recipe.name, 1, true), "a choice that can't be used is reported")

	step("kept route: a recipe that's gone")
	guidePage:SetSwaps(nil)
	Keep(true)
	local real = At(guidePage.plan, 75).recipe
	Saved().kept[1].recipeID = 99999999
	guidePage:Refresh()
	check(At(guidePage.plan, 75).recipe == real and guidePage.plan.gaps == 0, "its points are planned again")
	check(guidePage.plan.changes[1].recipeID == 99999999 and Notice():find("99999999", 1, true), "and the page says which")
	check(RowOf(guidePage.plan.steps[1]) ~= nil, "the page still shows the steps")
	Saved().kept[1].recipeID = real.id
	guidePage:SetSwaps({ { recipeID = 99999998, from = 75, to = 80 } })
	check(At(guidePage.plan, 75).recipe == real and guidePage.plan.changes[1].swap, "a broken swap leaves the kept step")
	M.Click(guidePage.UndoSwapsButton)
	check(Notice() == "", "and Undo all swaps clears it")

	step("kept route: a recipe scroll that sold out")
	settings.availability = "drop"
	Keep(false)
	local scroll
	for _, candidate in ipairs((Planner:Candidates(197, { availability = "drop" }))) do
		if candidate.learnKind == "drop" and Planner.SkillUpChance(candidate.recipe, 100) > 0 and candidate.recipe.learn <= 100 then scroll = candidate.recipe end
	end
	check(scroll ~= nil, "a dropped recipe usable at 100")
	guidePage:SetSwaps({ { recipeID = scroll.id, from = 100, to = 101 } })
	settings.availability = "trainer"
	guidePage:Refresh()
	check(At(guidePage.plan, 100).recipe == scroll and #guidePage.plan.changes == 0, "a choice doesn't depend on the availability")
	guidePage:SetSwaps(nil)

	step("kept route: changing how it's planned asks first")
	Keep(true)
	local kept = Shape(guidePage.plan)
	M.lastPopup = nil
	M.PickDropdown(guidePage.ModeDropdown, 3)
	check(M.lastPopup and M.lastPopup.text == L.GUIDE_KEEP_CHANGE_CONFIRM, "asks")
	check(settings.mode == "cheapest" and guidePage:Option("mode") == "cheapest" and Shape(guidePage.plan) == kept, "nothing changes until then, nor after No")
	for _, dropdown in ipairs({ "AvailabilityDropdown", "ResaleDropdown" }) do
		M.lastPopup = nil
		M.PickDropdown(guidePage[dropdown], 3)
		check(M.lastPopup and settings.availability == "trainer" and settings.resale == "none", dropdown .. " asks too")
	end
	M.lastPopup = nil
	M.PickDropdown(guidePage.ModeDropdown, 1)
	check(M.lastPopup == nil, "not for the same choice")
	M.PickDropdown(guidePage.ModeDropdown, 3)
	M.AcceptPopup()
	check(settings.mode == "static" and guidePage.plan.mode == "static" and Saved().basis.mode == "static" and guidePage.KeepCheck:GetChecked(),
		"Yes makes a new route, and keeps that one")
	local static = Shape(guidePage.plan)
	settings.mode, settings.availability = "profitable", "known" -- changed for another profession or character
	guidePage:Refresh()
	check(Shape(guidePage.plan) == static and guidePage.plan.mode == "static" and not guidePage.AvailabilityDropdown:IsShown(),
		"a kept route goes on with what it was planned with")
	M.PickDropdown(guidePage.ModeDropdown, 1)
	M.AcceptPopup()
	check(settings.mode == "cheapest" and settings.availability == "trainer", "and changing one choice keeps the others as shown")
	check(#guidePage.plan.changes == 0 and Saved().basis.mode == "cheapest", "for the new route")

	-- Specialization, and each profession on its own.
	SetPrices(165)
	Show(165)
	check(not guidePage.KeepCheck:GetChecked(), "another profession isn't kept")
	Keep(true)
	M.lastPopup = nil
	M.PickDropdown(guidePage.SpecDropdown, 4)
	check(M.lastPopup and SR.DB.char.specializations[165] == nil, "the specialization asks too")
	Show(197)
	M.AcceptPopup()
	check(SR.DB.char.specializations[165] == nil and guidePage.KeepCheck:GetChecked(), "an answer after changing profession does nothing")
	Show(165)
	M.PickDropdown(guidePage.SpecDropdown, 4)
	M.AcceptPopup()
	check(SR.DB.char.specializations[165] == "tribal" and Saved().basis.specialization == "tribal", "Yes changes it")
	SR.DB.char.specializations[165] = nil
	Show(393)
	check(not guidePage.KeepCheck:IsShown() and not guidePage.RouteNotice:IsShown() and guidePage.GatherSteps:IsShown(), "gathering guides have nothing to keep")
	Show(197)
	check(guidePage.KeepCheck:IsShown() and guidePage.Steps:IsShown(), "back to Tailoring")

	step("kept route: a static route uses what earlier steps make")
	SR.DB.char.guideRoutes = {}
	settings.mode, settings.target = "static", 55
	local function Needs(plan)
		local needs = {}
		for _, item in ipairs(plan.shopping) do needs[#needs + 1] = item.itemID .. "x" .. item.need end
		table.sort(needs)
		return table.concat(needs, ",")
	end
	local options = { from = 1, to = 55, mode = "static" }
	local plain = Planner:Plan(197, options)
	options.fixed = Planner:RouteToKeep(197, plain, nil, options)
	local again = Planner:Plan(197, options)
	check(Shape(again) == Shape(plain) and Needs(again) == Needs(plain), "bolts from the first step still feed the second")
	for _, skillLine in ipairs({ 171, 164, 185, 333, 202, 129, 165, 197 }) do
		for _, from in ipairs({ 1, 172, 194, 229 }) do
			local opts = { from = from, to = 300, mode = "static" }
			local route = Planner:Plan(skillLine, opts)
			opts.fixed = Planner:RouteToKeep(skillLine, route, nil, opts)
			local same = Planner:Plan(skillLine, opts)
			check(Shape(same) == Shape(route) and Needs(same) == Needs(route), "kept as it is: " .. skillLine .. " from " .. from)
			check(Planner:RouteToKeep(skillLine, same, opts.fixed, opts) == opts.fixed, "with nothing to add")
		end
	end

	step("kept route: the recipe a static step offers, and when a new route is worth it")
	-- 280-300 offers Runecloth Shoulders (18449) or the Wizardweave Turban (18450).
	SetPrices(197)
	local opts = { from = 280, to = 300, mode = "static", resale = "none" }
	local offered = Planner:Plan(197, opts)
	local keptID = offered.steps[1].recipe.id
	opts.fixed = Planner:RouteToKeep(197, offered, nil, opts)
	local own = {} -- the materials only the kept recipe needs
	for _, reagent in ipairs(offered.steps[1].recipe.reagents) do own[reagent.itemID] = true end
	for _, reagent in ipairs(SR.Recipes:GetRecipe(keptID == 18449 and 18450 or 18449).reagents) do own[reagent.itemID] = nil end
	local ownID = next(own)
	check(ownID ~= nil, "they need different materials")
	local quiet, told = 0, 0
	for factor = 1, 60 do
		SetPrices(197, { [ownID] = factor / 2 })
		local plan = Planner:Plan(197, opts)
		check(plan.steps[1].recipe.id == keptID and plan.steps[1].crafts == offered.steps[1].crafts, "the kept one stays, with the route's crafts")
		opts.fixed, kept = nil, opts.fixed
		local new = Planner:Plan(197, opts)
		opts.fixed = kept
		local saving = plan.totalCost - new.totalCost
		if saving > 0 and saving < 0.1 * plan.totalCost then
			quiet = quiet + 1
			check(plan.saving == nil, "saving under 10% isn't worth a line")
		elseif saving > 0 then
			told = told + 1
			check(plan.saving and math.abs(plan.saving - saving) < 1, "10% or more is")
		end
	end
	check(quiet > 0 and told > 0, "both cases seen")

	step("kept route: few on sale still warns")
	settings.mode, settings.target = "cheapest", 150
	SetPrices(197)
	SetSkill(75)
	Show(197)
	Keep(true)
	Spoil(197, guidePage.plan)
	market.lastScan = time()
	for _, entry in pairs(market.auction) do entry.quantity = 1 end
	guidePage:Refresh()
	local warned = 0
	for _, row in ipairs(guidePage.Shopping.rows) do
		if row.supplyWarning then warned = warned + 1 end
	end
	check(warned > 0, "on the kept route's shopping list")

	step("kept route: dropping the profession, and wiping")
	settings.mode, settings.target = "cheapest", 150
	SetPrices(197)
	SetSkill(75)
	Show(197)
	Keep(true)
	Show(171) -- not learned: planned from 1
	Keep(true)
	local tailoring = M.professions[1]
	M.professions[1] = nil
	M.FireEvent("SKILL_LINES_CHANGED")
	M.RunTimers()
	check(SR.DB.char.guideRoutes[197] == nil, "dropping the profession forgets its route")
	check(SR.DB.char.guideRoutes[171] and SR.DB.char.guideRoutes[171].kept, "not the ones of professions never learned")
	M.professions[1] = tailoring
	SetSkill(75)
	Show(197)
	check(not guidePage.KeepCheck:GetChecked(), "learned again: a clean start")
	Keep(true)
	Swap(75)
	M.professions[1][3] = 1 -- dropped and learned again between two sessions
	SR.Recipes:ForgetDroppedProfessions()
	check(SR.DB.char.guideRoutes[197] == nil, "noticed by the lower skill, too")
	SetSkill(75)
	Show(197)
	Keep(true)
	local professions = M.professions
	M.professions = {}
	SR.Recipes:ForgetDroppedProfessions()
	M.professions = professions
	check(SR.DB.char.guideRoutes[197] ~= nil, "professions not loaded yet forget nothing")
	SR.DB:WipeAuctionData()
	check(SR.DB.char.guideRoutes[197] ~= nil, "wiping auction prices keeps the route")
	SR.DB:WipeMarketData()
	check(next(SR.DB.char.guideRoutes) == nil, "wiping all the market data forgets it")

	SR.DB.global.vendorPrices, SR.DB.global.recipeColors, M.bags = savedMerchants, savedColors, savedBags
	SR.DB:GetMarket().auction, SR.DB:GetMarket().lastScan = savedAuction, savedScan
	for _, key in ipairs({ "mode", "availability", "resale", "target", "profession" }) do settings[key] = savedSettings[key] end
	SetSkill(savedSkill)
	Show(197)
end)()

;(function()
	step("recipes page after resetting the settings")
	SR.UI:Show()
	SR.UI:OpenPage("recipes")
	local page
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "recipes" then page = other end
	end
	SR.DB:ResetSettings()
	M.RunTimers()
	page.skillLine = 197
	local savedRead = SR.DB.char.scannedProfessions[197]
	SR.DB.char.scannedProfessions[197] = time() -- the filter needs a profession that was read
	page:Refresh()
	check(page.KnownOnly:IsEnabled(), "'Known only' can be used")
	check(not page.KnownOnly:GetChecked(), "and starts off")
	M.Click(page.KnownOnly)
	check(SR.DB.settings.recipes.knownOnly == true, "'Known only' is saved in the settings in use")
	SR.DB:ResetSettings()
	page:Refresh()
	check(not page.KnownOnly:GetChecked(), "another reset unticks it")
	M.PickDropdown(page.ProfessionDropdown, 2)
	check(page.skillLine ~= nil and SR.DB.settings.recipes.profession == page.skillLine, "so is the profession picked")
	SR.DB.char.scannedProfessions[197] = savedRead
	SR.DB:ResetSettings()
	M.RunTimers()
end)()

;(function()
	step("income: what each change of gold is about")
	local Income, Farm = SR.Income, SR.FarmSession
	SR.DB:ResetSettings()
	SR.DB.global.income.characters = {}
	SR.DB.char.moneySession, SR.DB.char.farm, SR.DB.char.farmHistory = {}, {}, {}
	M.money, M.npcID, M.loot = 100000, nil, {}
	Income.gold = nil
	M.FireEvent("PLAYER_ENTERING_WORLD", true, false) -- a login

	local function Change(amount)
		M.money = M.money + amount
		M.FireEvent("PLAYER_MONEY")
	end
	-- What a source got since the last call, e.g. Got("loot") -> 120.
	local seen = {}
	local function Got(source)
		local entry = Income:GetSession().sources[source] or { income = 0, spent = 0 }
		local net = entry.income - entry.spent
		local got = net - (seen[source] or 0)
		seen[source] = net
		return got
	end
	local function Only(source, amount, message)
		M.RunTimers()
		for _, other in ipairs(Income.SOURCES) do
			local got = Got(other.key)
			check(got == (other.key == source and amount or 0), ("%s (%s: %d)"):format(message, other.key, got))
		end
		M.Advance(30) -- hints and windows are forgotten
	end
	check(Income:GetSession().net == 0, "a new session starts at zero: the gold owned isn't income")

	Change(120)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver, 20 Copper")
	Only("loot", 120, "looted gold, with the message after the change")
	M.FireEvent("CHAT_MSG_MONEY", "Your share of the loot is 1 Gold, 5 Copper.")
	Change(10005)
	Only("loot", 10005, "a group share, with the message before it")
	M.FireEvent("CHAT_MSG_MONEY", "You loot 1 Silver (+10 Copper)")
	Change(110)
	Only("loot", 110, "a bonus on top of the amount is loot too")
	local hidden = "hidden text"
	M.secret[hidden] = true
	M.FireEvent("CHAT_MSG_MONEY", hidden)
	Change(77)
	Only("loot", 77, "a message the game hides still says it's loot")
	M.FireEvent("CHAT_MSG_MONEY", "Someone loots 3 Silver.")
	Change(300)
	Only("other", 300, "somebody else's loot explains nothing")

	M.FireEvent("QUEST_TURNED_IN", 100, 500, 2500)
	Change(2500)
	Only("quest", 2500, "quests")
	M.FireEvent("QUEST_TURNED_IN", 100, 500, 2500)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 40 Copper")
	Change(2540)
	M.RunTimers()
	check(Got("quest") == 2500 and Got("loot") == 40, "two things reported as one change")
	M.Advance(30)
	M.FireEvent("QUEST_TURNED_IN", 100, 500, 0)
	Change(55)
	Only("other", 55, "a quest without gold explains nothing")

	M.FireEvent("CHAT_MSG_MONEY", "You loot 40 Copper") -- its gold never shows
	M.FireEvent("QUEST_TURNED_IN", 100, 500, 100)
	Change(100)
	Only("quest", 100, "the exact amount goes first")

	-- Without a message that explains it
	M.loot = { { money = true } }
	M.FireEvent("LOOT_READY")
	M.FireEvent("LOOT_OPENED")
	Change(32)
	M.FireEvent("LOOT_CLOSED")
	M.loot = {}
	Only("loot", 32, "coins seen in the loot window")
	M.loot = { { money = true } }
	M.FireEvent("LOOT_READY")
	M.FireEvent("LOOT_CLOSED")
	M.loot = {}
	Change(33)
	Only("loot", 33, "also just after it closes")
	M.loot = { { 2589 } }
	M.FireEvent("LOOT_READY")
	Change(34)
	M.FireEvent("LOOT_CLOSED")
	M.loot = {}
	Only("other", 34, "a window without coins explains nothing")
	M.loot = { { money = true } }
	M.FireEvent("LOOT_READY")
	Change(-35)
	M.FireEvent("LOOT_CLOSED")
	M.loot = {}
	Only("other", -35, "nor do coins explain gold spent")
	Change(36)
	M.FireEvent("CHAT_MSG_SYSTEM", "Received 36 Copper.")
	Only("loot", 36, "a container's gold, with its message after the change")
	M.FireEvent("QUEST_TURNED_IN", 100, 500, 0)
	M.FireEvent("CHAT_MSG_SYSTEM", "Received 37 Copper.")
	Change(37)
	Only("quest", 37, "a quest's, when only its message says there's gold")
	M.FireEvent("CHAT_MSG_SYSTEM", "Received a warning.")
	Change(38)
	Only("other", 38, "other system messages explain nothing")

	-- Mail
	M.mail = {
		{ "Auction successful: Linen Cloth", 950, invoice = "seller" },
		{ "Outbid on Silk Cloth", 400 },
		{ "Hi!", 7000, canReply = true },
		{ "Auction successful: free gold", 60, canReply = true },
		{ "Pay me", 0, cod = 1500, canReply = true },
		{ "Reworded by the game", 333, invoice = "seller" },
	}
	M.FireEvent("MAIL_SHOW")
	TakeInboxMoney(1)
	Change(950)
	Only("auction", 950, "an auction sale isn't mail")
	M.FireEvent("MAIL_INBOX_UPDATE")
	AutoLootMailItem(2)
	Change(400)
	Only("auction", 400, "neither is the refund of a bid")
	TakeInboxMoney(3)
	Change(7000)
	Only("mail", 7000, "gold from another player is")
	M.FireEvent("MAIL_INBOX_UPDATE")
	TakeInboxMoney(4)
	Change(60)
	Only("mail", 60, "a player can't pass off a mail as an auction's")
	TakeInboxMoney(6)
	Change(333)
	Only("auction", 333, "an invoice is enough to know a sale")
	TakeInboxItem(5, 1)
	Change(-1500)
	Only("mail", -1500, "cash on delivery")
	Change(-30)
	Only("mail", -30, "postage")
	M.FireEvent("MAIL_INBOX_UPDATE")
	Change(950) -- taken by an addon, without the function hooked
	Only("auction", 950, "recognised by its amount")
	M.FireEvent("MAIL_INBOX_UPDATE")
	Change(12345)
	Only("other", 12345, "an amount no mail had isn't guessed")
	M.FireEvent("MAIL_CLOSED")
	M.mail = {}

	-- Windows
	M.repairCost = 800
	M.FireEvent("MERCHANT_SHOW")
	Change(130)
	Only("vendor", 130, "sold to a vendor")
	Change(-90)
	Only("vendor", -90, "bought from one")
	RepairAllItems()
	Change(-800)
	Only("repair", -800, "repairs, apart from purchases")
	RepairAllItems(true)
	Change(-800)
	Only("vendor", -800, "the guild's repairs explain nothing")
	M.repairMode = true
	Change(-15)
	M.repairMode, M.repairCost = false, 0
	Only("repair", -15, "one piece, with the repair cursor")
	M.FireEvent("MERCHANT_CLOSED")
	M.clock = M.clock + 1 -- the vendor's window closed a moment ago, but others later
	for _, case in ipairs({
		{ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", -600, "auction" },
		{ "TRAINER_SHOW", "TRAINER_CLOSED", -1000, "trainer" },
		{ "TRADE_SHOW", "TRADE_CLOSED", 5000, "trade" },
		{ "TAXIMAP_OPENED", "TAXIMAP_CLOSED", -50, "travel" },
	}) do
		M.FireEvent(case[1])
		M.FireEvent(case[2])
		Change(case[3]) -- just after the window closes
		Only(case[4], case[3], case[4])
	end
	M.FireEvent("TRAINER_SHOW")
	Change(5)
	Only("other", 5, "trainers don't pay")
	M.FireEvent("TRAINER_CLOSED")
	M.Advance(30)
	Change(-5)
	Only("other", -5, "nothing explains it: other")
	check(M.money == Income:GetGold(Income.characterKey), "every copper accounted for")
	local net = Income:GetSession().net
	check(M.money - 100000 == net, "the session's result is what the gold changed by")

	---------------------------------------------------------------------------
	step("income: reload, login and zones")
	M.FireEvent("PLAYER_ENTERING_WORLD", false, false)
	check(Income:GetSession().net == net, "a loading screen changes nothing")
	Change(45)
	M.FireEvent("PLAYER_LOGOUT") -- before the change is explained
	check(Income:GetSession().net == net + 45, "nothing is lost at a /reload")
	Income.gold = nil -- the interface loads again
	M.money = M.money + 5
	M.FireEvent("PLAYER_ENTERING_WORLD", false, true)
	check(Income:GetSession().net == net + 50, "a /reload goes on with the session, and counts what changed meanwhile")
	M.FireEvent("PLAYER_LOGOUT")
	Income.gold = nil
	M.money = M.money + 3000 -- without SilkRoad
	local before = Income:GetDays(Income.characterKey)
	M.FireEvent("PLAYER_ENTERING_WORLD", true, false)
	check(Income:GetSession().net == 0, "a login starts another session")
	local today = Income:GetDays(Income.characterKey)
	check(today[#today].net == before[#before].net and today[#today].untracked == 3000 and today[#today].gold == M.money,
		"gold that changed without SilkRoad corrects the total, but isn't income")

	---------------------------------------------------------------------------
	step("income: days and their limits")
	local key = Income.characterKey
	local character = Income:GetCharacter()
	local day = SR.Game.GetServerDay()
	local savedNow = M.now
	M.now = day * 86400 + 86390 -- ten seconds to midnight
	M.FireEvent("CHAT_MSG_MONEY", "You loot 11 Copper")
	Change(11)
	M.RunTimers()
	local lateNet = Income.Sum(character.days[day].sources).net
	M.now = day * 86400 + 86410
	Change(7)
	M.RunTimers()
	check(Income.Sum(character.days[day].sources).net == lateNet and Income.Sum(character.days[day + 1].sources).net == 7,
		"days are cut at midnight")
	M.serverOffset = -3600
	check(SR.Game.GetServerDay() == day, "the server's midnight, in its own time zone")
	M.serverOffset = 0
	check(SR.Game.FormatDay(20814) == "12/27/26", "days are shown as the client writes dates")
	M.now = savedNow

	character.days = {}
	for offset = 0, 500 do
		character.days[day - offset] = { gold = 1000 - offset, sources = { loot = { income = 2, spent = 0 } } }
	end
	character.days[day] = nil
	Change(1)
	M.RunTimers()
	check(Util.CountKeys(character.days) == 365, "only the last 365 days are kept")
	check(character.days[day - 364] and not character.days[day - 365], "the oldest ones go")
	check(#Income:GetDays(key) == 365 and #Income:GetDays(key, 7) == 7, "any range")

	character.days = { [day - 5] = { gold = 500, sources = { loot = { income = 100, spent = 0 } } },
		[day - 2] = { gold = 400, sources = { repair = { income = 0, spent = 100 } } } }
	SR.DB.global.income.characters.alt = { name = "Alt", gold = 50, days = { [day - 3] = { gold = 50, sources = { mail = { income = 50, spent = 0 } } } } }
	local days = Income:GetDays(key)
	check(#days == 6 and days[1].gold == 500 and days[3].gold == 500 and days[4].gold == 400 and days[6].gold == 400,
		"days without playing keep the gold of the last one")
	check(days[1].net == 100 and days[2].net == 0 and days[4].net == -100, "and earn nothing")
	check(Income:GetDays(key, 4)[1].gold == 500, "also when the last one played is before the range")
	local all = Income:GetDays("all")
	check(all[1].gold == 500 and all[3].gold == 550 and all[6].gold == 450 and all[3].income == 50, "all the characters together")
	check(Income:GetSources("all").mail.income == 50 and Income:GetSources(key, 3).loot == nil, "sources by range and character")

	---------------------------------------------------------------------------
	step("income page and chart")
	SR.UI:Show()
	SR.UI:OpenPage("income")
	local page
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "income" then page = other end
	end
	local chart = page.Chart
	local function Shown(pool)
		local count = 0
		for _, widget in ipairs(pool) do
			if widget:IsShown() then count = count + 1 end
		end
		return count
	end
	check(#chart.points == 6 and Shown(chart.lines) == 5 and Shown(chart.markers) == 6 and Shown(chart.bars) == 0, "total gold as a line")
	M.PickDropdown(page.KindDropdown, 2)
	check(Shown(chart.lines) == 0 and Shown(chart.bars) == 2, "daily income as bars, none for days without any")
	local up, down = chart.bars[1], chart.bars[4]
	check(up.__points.BOTTOM and down.__points.TOP and up.__color[2] > up.__color[1] and down.__color[1] > down.__color[2],
		"gains go up in green, losses down in red")
	chart:Hover(chart:IndexAt(1))
	check(GameTooltip:IsShown() and chart.Cursor:IsShown(), "hovering shows the day")
	chart:Hover(nil)
	M.PickDropdown(page.CharacterDropdown, #page.CharacterDropdown.__menu.items)
	check(page.cards.gold.Value:GetText() == Util.FormatMoney(Income:GetGold("all")), "all the characters")
	check(#page.Sources.rows == 3, "sources of all of them")
	page.characterKey = nil

	for _, kind in ipairs({ 1, 2 }) do
		M.PickDropdown(page.KindDropdown, kind)
		character.days = { [day] = { gold = 400, sources = {} } }
		page:Refresh()
		check(#chart.points == 1 and Shown(chart.gridLines) > 1 and Shown(chart.dateLabels) == 1 and not page.ChartEmpty:IsShown(), "one day draws")
		character.days = {}
		page:Refresh()
		check(#chart.points == 0 and Shown(chart.gridLines) == 0 and page.ChartEmpty:IsShown(), "no days: an explanation")
		for offset = 0, 364 do
			character.days[day - offset] = { gold = 0, sources = {} }
		end
		M.PickDropdown(page.RangeDropdown, 4)
		check(#chart.points == (kind == 1 and 365 or 53), "a year: every day, or a bar per week")
		check(chart.points[#chart.points].value == 0, "nothing at all is a flat line")
		M.PickDropdown(page.RangeDropdown, 2)
	end

	local income = SilkRoadMainFrame.IncomeButton
	Income:StartSession()
	Change(12005)
	M.RunTimers()
	check(income.Text:GetText():find("1g 20s 5c", 1, true) and income.Text:GetText():find("+", 1, true), "the footer shows the session's result")
	Change(-24010)
	M.RunTimers()
	check(income.Text:GetText():find("ff5555-", 1, true), "losses too")
	M.RunScript(income, "OnEnter")
	check(GameTooltip:IsShown(), "with its sources in the tooltip")
	SR.UI:OpenPage("overview")
	M.Click(income)
	check(SR.UI.currentPageID == "income", "a click opens the page")

	SR.UI:OpenPage("settings")
	local settingsPage
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "settings" then settingsPage = other end
	end
	M.Click(settingsPage.WipeIncomeButton)
	M.AcceptPopup()
	check(SR.DB.global.income.characters.alt and #Income:GetDays(key) == 1 and Income:GetGold(key) == M.money, "this character starts over")
	M.Click(settingsPage.WipeAllIncomeButton)
	M.AcceptPopup()
	check(not SR.DB.global.income.characters.alt and #Income:GetCharacters() == 1, "or everyone's history goes")
end)()

;(function()
	step("farming session: clock")
	local Farm, Income = SR.FarmSession, SR.Income
	SR.DB:ResetSettings()
	SR.DB.char.farm, SR.DB.char.farmHistory, SR.DB.char.farmGoal = {}, {}, nil
	SR.DB:GetMarket().auction[4306] = { price = 1000, quantity = 50, seen = M.now }
	local function Change(amount)
		M.money = M.money + amount
		M.FireEvent("PLAYER_MONEY")
	end
	local function Reload(kind)
		M.FireEvent("PLAYER_LOGOUT")
		M.now = M.now + 40 -- the loading screen, or the time away
		Income.gold = nil
		M.FireEvent("PLAYER_ENTERING_WORLD", kind == "login", kind == "reload")
	end
	SR.UI:OpenPage("income")
	local page
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "income" then page = other end
	end
	check(Farm:GetStatus() == "none" and page.TrackButton:GetText() == "Start a farming session", "nothing yet")
	M.Click(page.TrackButton)
	local window = SilkRoadFarmFrame
	check(Farm:GetStatus() == "running" and window:IsShown(), "started from the Income page, with its window")
	local compact, compactWidth = window:GetHeight(), window:GetWidth()
	check(not window.Inset:IsShown() and window.ItemsButton:GetText() == "Show loot", "the loot list is hidden at first")
	M.Click(window.ItemsButton)
	check(window.Inset:IsShown() and window:GetHeight() > compact and window.ItemsButton:GetText() == "Hide loot", "a button opens it")
	check(window:GetWidth() == compactWidth, "without making the window wider")
	check(SR:GetSetting("farm.showItems") and SR.DB.settings.farm.point[1] == "TOPLEFT", "remembered, and the window grows downwards")
	M.Click(window.ItemsButton)
	check(not window.Inset:IsShown() and window:GetHeight() == compact, "and closes it")
	M.Advance(100)
	check(Farm:GetElapsed() == 100 and window.Timer:GetText() == "1:40", "the clock runs")
	Reload("reload")
	check(Farm:GetStatus() == "running" and Farm:GetElapsed() == 140, "and goes on through a /reload")
	M.Click(window.StartButton)
	M.Advance(500)
	check(Farm:GetStatus() == "paused" and Farm:GetElapsed() == 140, "paused")
	Reload("reload")
	check(Farm:GetStatus() == "paused" and Farm:GetElapsed() == 140, "still paused after a /reload")
	M.Click(window.StartButton)
	M.Advance(10)
	Reload("login")
	local status, why = Farm:GetStatus()
	check(status == "paused" and why == "logout" and Farm:GetElapsed() == 150, "a logout pauses it, without the time away")
	Farm:Resume()
	M.afk = true
	M.FireEvent("PLAYER_FLAGS_CHANGED", "target")
	check(Farm:GetStatus() == "running", "other players' flags don't matter")
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	M.Advance(300)
	check(select(2, Farm:GetStatus()) == "afk" and Farm:GetElapsed() == 150, "going away pauses it")
	M.afk = false
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	check(Farm:GetStatus() == "running", "coming back resumes it")
	Farm:Pause()
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	check(Farm:GetStatus() == "paused", "but not what the player paused")
	Farm:Resume()
	SR:SetSetting("farm.pauseAFK", false)
	M.afk = true
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	check(Farm:GetStatus() == "running", "unless turned off")
	SR:SetSetting("farm.pauseAFK", true)
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	Reload("login")
	M.afk = false
	M.FireEvent("PLAYER_FLAGS_CHANGED", "player")
	status, why = Farm:GetStatus()
	check(status == "paused" and why == "logout", "logged out while away: it waits for the player")

	---------------------------------------------------------------------------
	step("farming session: loot and gold")
	local creature, node, item = "Creature-0-5251-0-12-1-0", "GameObject-0-5251-0-12-1731-0", "Item-5251-0-4000"
	local function Link(itemID)
		return ("|cffffffff|Hitem:%d::::::::60:::::|h[Item]|h|r"):format(itemID)
	end
	local function Loot(from, items, spellID, closeFirst)
		if spellID then
			M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "cast", spellID)
			M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spellID)
		end
		M.lootFrom, M.loot = from, items
		M.FireEvent("LOOT_READY")
		M.FireEvent("LOOT_OPENED")
		if closeFirst then M.FireEvent("LOOT_CLOSED") end
		for _, entry in ipairs(items) do
			M.FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. Link(entry[1]) .. ((entry[2] or 1) > 1 and "x" .. entry[2] or ""))
		end
		if not closeFirst then M.FireEvent("LOOT_CLOSED") end
		M.loot = {}
		M.RunTimers()
	end
	local function Count(itemID, source)
		local entry = SR.DB.char.farm.items[("%d::%s"):format(itemID, source)]
		return entry and entry.count or 0
	end
	Farm:Start()
	Loot(creature, { { 2589, 3 }, { 4306 } })
	check(Count(2589, "creature") == 3 and Count(4306, "creature") == 1, "loot from a creature, with its amounts")
	Loot(creature, { { 2589, 2 } }, 8613)
	check(Count(2589, "skinning") == 2, "skinned")
	Loot(creature, { { 2589 } })
	check(Count(2589, "creature") == 4, "the next corpse isn't skinned")
	Loot(node, { { 2770, 2 } }, 2575, true)
	check(Count(2770, "mining") == 2, "mined, with the window closed before the message")
	Loot(node, { { 2770 }, { 2447 } })
	check(Count(2770, "mining") == 3 and Count(2447, "herbalism") == 1, "recognised by the item when the spell is hidden")
	Loot(node, { { 2589 } })
	check(Count(2589, "container") == 1, "a chest")
	M.fishing = true
	Loot("GameObject-0-5251-0-12-35591-0", { { 4306 } })
	M.fishing = false
	check(Count(4306, "fishing") == 1, "fished")
	M.FireEvent("CHAT_MSG_LOOT", "Someone receives loot: " .. Link(4306) .. "x5.")
	M.FireEvent("CHAT_MSG_LOOT", "You create: " .. Link(2996) .. ".")
	M.FireEvent("CHAT_MSG_LOOT", "You receive item: " .. Link(2996))
	M.RunTimers()
	check(Farm:Evaluate().itemCount == 13, "other players' loot, crafts and items received for something else don't count")
	M.Advance(30)
	M.FireEvent("CHAT_MSG_LOOT", "You receive item: " .. Link(2996))
	M.FireEvent("QUEST_TURNED_IN", 5, 10, 0)
	check(Count(2996, "quest") == 1, "a quest's item, before its event")
	M.FireEvent("CHAT_MSG_LOOT", "You receive item: " .. Link(2996) .. "x2")
	check(Count(2996, "quest") == 3, "or after it")
	M.Advance(30)
	M.FireEvent("MERCHANT_SHOW")
	M.FireEvent("QUEST_TURNED_IN", 5, 10, 0)
	M.FireEvent("CHAT_MSG_LOOT", "You receive item: " .. Link(2996))
	M.FireEvent("MERCHANT_CLOSED")
	check(Count(2996, "quest") == 3, "nothing bought")

	-- A message the game hides: the slot that empties says it.
	M.secret["hidden loot"] = true
	M.lootFrom, M.loot = creature, { { 2589, 5 } }
	M.FireEvent("LOOT_READY")
	M.FireEvent("LOOT_SLOT_CLEARED", 1)
	M.FireEvent("CHAT_MSG_LOOT", "hidden loot")
	M.FireEvent("LOOT_CLOSED")
	M.RunTimers()
	check(Count(2589, "creature") == 9, "a hidden message")
	M.Advance(30)
	M.FireEvent("LOOT_READY")
	M.FireEvent("LOOT_SLOT_CLEARED", 1)
	M.FireEvent("LOOT_CLOSED")
	M.RunTimers()
	check(Count(2589, "creature") == 9, "slots alone count nothing: others loot too")
	M.loot = {}

	-- Gold
	Change(200)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 2 Silver")
	M.RunTimers()
	M.Advance(30)
	M.mail = { { "Auction successful: Silk Cloth", 9000, invoice = "seller" }, { "Hi", 300, canReply = true } }
	M.FireEvent("MAIL_SHOW")
	AutoLootMailItem(1)
	Change(9000)
	M.RunTimers()
	TakeInboxMoney(2)
	Change(300)
	M.RunTimers()
	M.FireEvent("MAIL_CLOSED")
	M.mail = {}
	M.Advance(30)
	M.FireEvent("MERCHANT_SHOW")
	Change(1000)
	M.RunTimers()
	M.FireEvent("MERCHANT_CLOSED")
	M.Advance(30)
	local farm = SR.DB.char.farm
	check(Farm:Evaluate().gold == 10500, "all the gold received counts: loot, mail, auctions and sales")
	check(farm.sources.auction.income == 9000 and farm.sources.vendor.income == 1000 and farm.sources.loot.income == 200, "by source")
	M.FireEvent("TRADE_SHOW")
	Change(700)
	M.RunTimers()
	M.FireEvent("TRADE_CLOSED")
	M.Advance(30)
	Change(40)
	M.FireEvent("QUEST_TURNED_IN", 5, 10, 40)
	M.RunTimers()
	M.Advance(30)
	Change(5)
	M.RunTimers()
	check(Farm:Evaluate().gold == 11245 and farm.sources.trade.income == 700 and farm.sources.quest.income == 40
		and farm.sources.other.income == 5, "trades, quests, and gold nothing explains")
	M.Advance(30)
	M.FireEvent("MERCHANT_SHOW")
	Change(-300)
	M.RunTimers()
	M.FireEvent("MERCHANT_CLOSED")
	M.Advance(30)
	check(Farm:Evaluate().gold == 11245 and Farm:Evaluate().spent == 300, "gold spent is shown apart, not taken off")
	local lines = SR.FarmWindow.lines
	check(lines.gold.Value:GetText() == Util.FormatMoney(11245) and lines.spent.Value:GetText() == Util.FormatMoney(300), "both in the window")
	M.RunScript(lines.gold, "OnEnter")
	M.RunScript(lines.spent, "OnEnter")
	check(GameTooltip:IsShown(), "with their sources")
	Farm:Pause()
	Change(5000)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 50 Silver")
	Loot(creature, { { 2589, 50 } })
	Farm:Resume()
	check(Farm:Evaluate().gold == 11245 and Count(2589, "creature") == 9, "nothing counts while paused")
	M.Advance(30)

	---------------------------------------------------------------------------
	step("farming session: value")
	local value, source = Farm.GetUnitValue(4306)
	check(value == 950 and source == "auction", "auction price after the cut, when it's better")
	value, source = Farm.GetUnitValue(2589)
	check(value and source, "known prices")
	local savedAuction = SR.DB:GetMarket().auction[2589]
	SR.DB:GetMarket().auction[2589] = nil
	value, source = Farm.GetUnitValue(2589)
	check(value == 13 and source == "vendor", "else a vendor's")
	SR.DB:GetMarket().auction[2589] = savedAuction
	M.items[999001] = { name = "Strange Thing", quality = 1, icon = 134400, sellPrice = 0 }
	M.items[999002] = { name = "Bound Thing", quality = 1, icon = 134400, sellPrice = 500, bindType = 1 }
	SR.DB:GetMarket().auction[999002] = { price = 90000, quantity = 3, seen = M.now }
	check(Farm.GetUnitValue(999001) == nil, "unknown isn't 0")
	local GetItemInfo = C_Item.GetItemInfo
	C_Item.GetItemInfo = function(id)
		if id == 999002 then
			return "Bound Thing", Link(id), 1, 1, 0, "", "", 1, "", 134400, 500, 15, 0, 1
		end
		return GetItemInfo(id)
	end
	value, source = Farm.GetUnitValue(999002)
	check(value == 500 and source == "vendor", "soulbound items only sell to vendors")
	check(select(2, Farm.GetUnitPrices(999002)) == nil, "and show no auction price")
	C_Item.GetItemInfo = GetItemInfo
	Farm:Start()
	Loot(creature, { { 4306, 10 }, { 999001, 2 } })
	local result = Farm:Evaluate()
	check(result.gold == 0 and result.itemCount == 12, "items looted are counted, but add no gold")
	Change(9500)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 95 Silver")
	M.RunTimers()
	M.Advance(30)
	check(Farm:Evaluate().perHour == nil, "no rate in the first minute")
	M.Advance(1770)
	check(Farm:Evaluate().perHour == 19000, "gold per hour")
	M.Click(window.ItemsButton)
	check(#window.Items.rows == 2, "opened later, the list has everything looted")
	local unknownRow
	for _, frame in ipairs(window.Items.ScrollBox.__active) do
		if frame.row.itemID == 999001 then unknownRow = frame end
	end
	check(unknownRow.row.vendorValue == 0 and unknownRow.cells[3].Text:GetText():find("-", 1, true)
		and unknownRow.cells[4].Text:GetText():find("?", 1, true), "vendors don't buy it, and its auction price is unknown")
	local function SilkRow()
		for _, frame in ipairs(window.Items.ScrollBox.__active) do
			if frame.row.itemID == 4306 then return frame end
		end
	end
	local silk = SilkRow()
	check(silk.row.vendorValue == 1500 and silk.row.auctionValue == 9500, "what the ten sell for, to a vendor and at the auction house")
	check(silk.cells[3].Text:GetText() == Util.FormatMoney(1500) and silk.cells[4].Text:GetText() == Util.FormatMoney(9500), "in two columns")
	SR.DB:GetMarket().lastScan = M.now
	SR.DB:GetMarket().auction[4306].seen = M.now
	SR.DB:GetMarket().auction[4306].quantity = 2
	SR.FarmWindow:Refresh()
	silk = SilkRow()
	check(silk.row.supplyWarning and silk.cells[4].Text:GetText():find(SR.Prices.SUPPLY_ICON, 1, true), "an auction price from very few on sale is marked")
	M.RunScript(silk, "OnEnter")
	check(GameTooltip:IsShown(), "the tooltip has one's prices")

	-- The table fills its box, and makes room for the scroll bar only when it scrolls.
	do
		local items = window.Items
		local last = items.layout[#items.layout]
		check(items.scrollSpace == 0 and not items.ScrollBar:IsShown() and last.x + last.width == items:GetWidth(), "no space left for a scroll bar nobody needs")
		check(items.layout[1].width >= 110, "names have room")
		local rows, many = items.rows, {}
		for index = 1, 40 do many[index] = { itemID = 4306, name = "Silk", count = index, from = {} } end
		items:SetRows(many)
		last = items.layout[#items.layout]
		check(items.scrollSpace > 0 and items.ScrollBar:IsShown() and last.x + last.width == items:GetWidth() - items.scrollSpace, "the scroll bar fits beside a long list")
		items:SetRows(rows)
		check(items.scrollSpace == 0 and not items.ScrollBar:IsShown(), "and leaves with it")
	end
	SR.DB:GetMarket().auction[4306].quantity = 50

	-- Disenchanting what was looted
	M.itemClasses[999003] = 4 -- armor
	M.items[999003] = { name = "Green Vest", quality = 2, icon = 134400, sellPrice = 400 }
	Loot(creature, { { 999003, 2 } })
	local bagsBefore = M.bags
	M.bags = { [999003] = 2 }
	M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "cast", 13262)
	M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
	M.bags = { [999003] = 1 }
	Loot(item, { { 2589 }, { 4306 } })
	check(Count(2589, "disenchant") == 1 and Count(4306, "disenchant") == 1, "disenchanted materials")
	SR.FarmWindow:Refresh()
	check(SilkRow().row.count == 11 and SilkRow().row.from[1].source == "creature" and SilkRow().row.from[1].count == 10
		and SilkRow().row.from[2].source == "disenchant", "one row per item, that knows where each came from")
	M.RunScript(SilkRow(), "OnEnter")
	check(Count(999003, "creature") == 1, "the item they came from isn't counted twice")
	M.bags = bagsBefore

	---------------------------------------------------------------------------
	step("farming session: goal, alert, end and history")
	local before = CountOutput("Valuable loot")
	SR:SetSetting("farm.alertGold", 1)
	Loot(creature, { { 4306, 10 } })
	check(CountOutput("Valuable loot") == before, "not worth a gold")
	Loot(creature, { { 4306, 200 } })
	check(CountOutput("Valuable loot") == before + 1, "valuable loot is announced")
	SR:SetSetting("farm.alertGold", 0)
	Loot(creature, { { 4306, 200 } })
	check(CountOutput("Valuable loot") == before + 1, "0 turns it off")

	M.Click(window.Goal)
	M.AcceptPopup("1000")
	check(Farm:GetGoal() == 10000000, "a goal in gold")
	local share, left = Farm:GetProgress(Farm:Evaluate())
	check(share > 0 and share < 1 and left > 0, "how far, and how long left")
	Loot(creature, { { 4306, 20000 } })
	check(Farm:GetProgress(Farm:Evaluate()) == share and not OutputContains("Farming goal reached"), "items don't bring it closer")
	Change(10000000)
	M.FireEvent("CHAT_MSG_MONEY", "You loot 1000 Gold")
	M.RunTimers()
	Change(1)
	M.RunTimers()
	check(CountOutput("Farming goal reached") == 1, "told once when reached")
	Farm:SetGoal(nil)

	M.zone = "Westfall"
	local total = Farm:Evaluate().gold
	M.Click(window.StopButton)
	check(Farm:GetStatus() == "finished" and #SR.DB.char.farmHistory == 1, "stopping files the session")
	check(CountOutput("Farming session over") == 1, "and says what it gave")
	local past = SR.DB.char.farmHistory[1]
	check(past.gold == total and past.spent == 0 and past.sources.loot.income >= 10009500 and past.zone == "Westfall", "with its gold and zone")
	SR.DB:GetMarket().auction[4306].price = 99999
	SR:Fire("PRICES_UPDATED")
	SR.FarmWindow:Refresh()
	check(SilkRow().row.auction == 950, "later prices don't change the ones in the list")
	SR.DB:GetMarket().auction[4306].price = 1000
	M.now = M.now + 100
	check(Farm:GetElapsed() == past.elapsed, "and its clock stopped")
	local looted = Farm:Evaluate().itemCount
	Loot(creature, { { 4306 } })
	Change(50)
	M.RunTimers()
	check(Farm:Evaluate().gold == total and Farm:Evaluate().itemCount == looted, "nothing counts after the end")

	SR:SetSetting("farm.chatSummary", false)
	for _ = 1, 55 do
		Farm:Start()
		M.now = M.now + 60
		Farm:Stop()
	end
	check(#SR.DB.char.farmHistory == 50, "the last 50 sessions are kept")
	check(CountOutput("Farming session over") == 1, "the summary can be turned off")
	Farm:Start()
	Farm:Stop()
	check(#SR.DB.char.farmHistory == 50 and SR.DB.char.farmHistory[1].elapsed == 60, "empty ones aren't")
	M.RunTimers()
	SR.UI:OpenPage("income")
	M.Click(page.TabBar.buttons[2])
	check(#page.Past.rows == 50, "listed on the page")
	M.RunScript(page.Past.ScrollBox.__active[1], "OnEnter")
	M.Click(page.Past.ScrollBox.__active[1], "RightButton")
	M.PickContextMenu("Delete")
	check(#SR.DB.char.farmHistory == 49, "and deleted from there")

	Farm:Start()
	M.now = M.now + 5
	M.Click(window.ResetButton)
	check(Farm:GetStatus() == "running", "a reset asks first")
	M.AcceptPopup()
	check(Farm:GetStatus() == "none" and Farm:GetElapsed() == 0 and #SR.DB.char.farmHistory == 49, "then forgets it")

	---------------------------------------------------------------------------
	step("farming session: saved before only real gold counted")
	do
		local farmHistory = SR.DB.char.farmHistory
		SR.DB.char.farm = { started = M.now, elapsed = 100, goalReached = true, items = {}, zones = {},
			gold = { loot = 200, quest = 0, mail = 300 }, others = { vendor = { income = 1000, spent = 50 }, mail = { income = 0, spent = 30 } } }
		SR.DB.char.farmHistory = { { day = 1, started = 1, elapsed = 3600, zone = "Westfall", gold = 500, loot = 200, quest = 0, mail = 300,
			items = 90000, itemCount = 4, unpriced = 1 } }
		SR.DB:OnInitialize()
		SR.DB:OnInitialize()
		local farm, old = SR.DB.char.farm, SR.DB.char.farmHistory[1]
		local now = Farm:Evaluate()
		check(now.gold == 1500 and now.spent == 80 and farm.gold == nil and farm.others == nil and not farm.goalReached, "the one running keeps all its gold")
		check(old.gold == 500 and old.items == nil and old.sources.loot.income == 200 and old.sources.mail.income == 300
			and not old.sources.quest and old.spent == nil, "past ones lose the items' value")
		page:Refresh()
		check(#page.Past.rows == 1 and page.Past.rows[1].perHour == 500, "and their gold per hour is real")
		M.RunScript(page.Past.ScrollBox.__active[1], "OnEnter")
		SR.DB.char.farm, SR.DB.char.farmHistory = {}, farmHistory
	end

	---------------------------------------------------------------------------
	step("farming window")
	check(not window:IsKeyboardEnabled(), "never takes the keyboard")
	for _, name in ipairs(UISpecialFrames) do
		check(name ~= "SilkRoadFarmFrame", "Escape leaves it alone")
	end
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 50, -60)
	M.RunScript(window, "OnDragStart")
	M.RunScript(window, "OnDragStop")
	local point = SR.DB.settings.farm.point
	check(point[1] == "TOPLEFT" and point[3] == 50 and point[4] == -60, "it remembers its place")
	SlashCmdList.SILKROAD("track")
	check(not window:IsShown() and SR.DB.char.farmWindowShown == false, "/silkroad track hides it")
	SlashCmdList.SILKROAD("track")
	check(window:IsShown() and SR.DB.char.farmWindowShown, "and shows it")
	SlashCmdList.SILKROAD("reset")
	check(SR.DB.settings.farm.point == nil, "the window reset covers it")
	check(window.Inset:IsShown(), "and leaves the list as it was")
	Farm:Start()
	M.RunTimers()
	SlashCmdList.SILKROAD("track")
	M.RunTimers()
	check(#M.timers == 0 or not SR.FarmWindow.ticking, "hidden, its clock stops")
	Farm:Reset()

	SR.UI:OpenPage("settings")
	local settingsPage
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "settings" then settingsPage = other end
	end
	settingsPage:SelectTab("income")
	settingsPage.AlertInput:SetText("25")
	M.PressKey(settingsPage.AlertInput, "ENTER")
	check(SR:GetSetting("farm.alertGold") == 25, "the alert's price is a setting")
	-- Its key: optional, and apart from the main window's.
	settingsPage:SelectTab("keys")
	local trackKey, mainKey = settingsPage.TrackKeyButton, settingsPage.KeyButton
	check(BINDING_NAME_SILKROAD_TRACK == "Show / hide the farming session", "named in Blizzard's key binding window")
	check(trackKey:GetText() == "Not Bound" and not trackKey:IsKeyboardEnabled(), "no key until the player sets one")
	SR.Bindings:SetKey(SR.Bindings.TOGGLE, "F7")
	M.Click(trackKey)
	check(trackKey:IsKeyboardEnabled() and not mainKey:IsKeyboardEnabled() and mainKey:GetText() == "F7", "only the button clicked waits for a key")
	M.RunScript(trackKey, "OnKeyDown", "F8")
	check(M.bindings.F8 == "SILKROAD_TRACK" and M.bindings.F7 == "SILKROAD_TOGGLE" and trackKey:GetText() == "F8", "each action has its own key")
	check(not trackKey:IsKeyboardEnabled(), "and the keyboard goes back to the game")
	M.Click(mainKey)
	M.Click(trackKey)
	check(not mainKey:IsKeyboardEnabled() and settingsPage.capturingKey == trackKey, "one waits at a time")
	M.RunScript(trackKey, "OnKeyDown", "F7")
	check(M.bindings.F7 == "SILKROAD_TRACK" and mainKey:GetText() == "Not Bound"
		and OutputContains("That key was bound to: Open / close SilkRoad."), "a key taken from the other one, by its name")
	M.Click(trackKey.ClearButton)
	check(M.bindings.F7 == nil and trackKey:GetText() == "Not Bound", "cleared")
	settingsPage:SelectTab("general")
	SR.DB:ResetSettings()
	check(SR:GetSetting("farm.alertGold") == 0 and SR:GetSetting("farm.pauseAFK"), "settings go back to their defaults")
	step("searches ignore case in every language")
	local db = SR.DB.global
	local savedLookups = db.recentLookups
	local names = {
		[990001] = "Ёлочная игрушка", [990002] = "Рулон ЛЬНЯНОЙ ткани", [990003] = "Übungsschwert",
		[990004] = "Épée ŒUVRÉE", [990005] = "ÑANDÚ ÁGIL", [990006] = "Эскиз: «Ярость»",
		[990007] = "Muster: „Zauberstoff“", [990008] = "Plan \"Quillon\"", [990009] = "Xylo«\194\160Qorvex\194\160»",
	}
	db.recentLookups = {}
	for itemID, name in pairs(names) do
		M.items[itemID] = { name = name, quality = 1, icon = 132889, sellPrice = 1 }
		table.insert(db.recentLookups, itemID)
	end
	SR.ItemSearch:Reset()
	local function Finds(text, itemID)
		check(SR.ItemSearch:Find(text, 5)[1] == itemID, ("item search: %s finds %s"):format(text, names[itemID]))
	end
	Finds("ёлоч", 990001)
	Finds("ЁЛОЧ", 990001)
	Finds("рулон льняной", 990002)
	Finds("übung", 990003)
	Finds("ÉPÉE œuvrée", 990004)
	Finds("ñandú ágil", 990005)
	check(SR.ItemSearch:FindByName("рУЛОН льняной ТКАНИ") == 990002, "a full name in another case")
	check(SR.ItemSearch:FindByName("éPÉE œuvrée") == 990004, "with accents too")
	check(#SR.ItemSearch:Find("я", 5) == 0 and #SR.ItemSearch:Find("É", 5) == 0, "one letter of two bytes is still one letter")
	check(#SR.ItemSearch:Find("яр", 5) > 0, "two are enough")

	-- A shorter name with the text inside a word comes after a quoted word.
	local function QuoteFirst(text, itemID)
		M.items[990010] = { name = "x" .. text, quality = 1, icon = 132889, sellPrice = 1 }
		db.recentLookups[10] = 990010
		SR.ItemSearch:Reset()
		check(SR.ItemSearch:Find(text, 5)[1] == itemID, "a word starts after a quote mark: " .. names[itemID])
	end
	QuoteFirst("ярость", 990006)
	QuoteFirst("zauberstoff", 990007)
	QuoteFirst("quillon", 990008)
	QuoteFirst("qorvex", 990009)
	db.recentLookups = savedLookups
	for itemID = 990001, 990010 do M.items[itemID] = nil end
	SR.ItemSearch:Reset()

	local first, second = SR.BuyLists:Create("яблоко"), SR.BuyLists:Create("Ягода")
	local upper = SR.BuyLists:Create("ЯБЛОКО")
	check(upper.name == "ЯБЛОКО (2)", "buy lists: the same name in capitals is taken")
	local order = {}
	for i, list in ipairs(SR.BuyLists:GetLists()) do order[list.id] = i end
	check(order[first.id] < order[second.id], "buy lists are sorted whatever the case")
	for _, list in ipairs({ first, second, upper }) do SR.BuyLists:Delete(list.id) end

	local page
	for _, other in ipairs(SR.UI:GetPages()) do
		if other.id == "recipes" then page = other end
	end
	SR.UI:Show()
	SR.UI:OpenPage("recipes")
	M.PickDropdown(page.ProfessionDropdown, 2)
	page:Refresh()
	local recipe = page.Table.rows[1].recipe
	local savedName = recipe.name
	recipe.name = "Чародейский Ёж"
	page:Refresh()
	page.Search:SetText("чародейский ёж")
	local shown = page.Table.ScrollBox.__active[1]
	check(page.Count:GetText():find("^1 of ") and shown and shown.row.recipe == recipe, "the Recipes page's search")
	page.Search:SetText("")
	recipe.name = savedName
	page:Refresh()

	local Upgrades = SR.Upgrades
	local getProfile, rate = Upgrades.GetProfile, Upgrades.Rate
	Upgrades.GetProfile = function() return {} end
	Upgrades.Rate = function() return { gain = 1, slotID = "head" }, true end
	local rows = Upgrades:BuildRows({ { gear = { itemID = 1, name = "Ärmel der ÖDNIS" } }, { gear = { itemID = 2, name = "Helm" } } },
		{ text = "ärmel der Ödnis" })
	Upgrades.GetProfile, Upgrades.Rate = getProfile, rate
	check(#rows == 1 and rows[1].itemID == 1, "the upgrades' name filter")

	local tbl = SR.Widgets.CreateDataTable(UIParent, { columns = { { key = "name", title = "Name", width = 100 } }, sortKey = "name" })
	tbl:SetRows({ { name = "Ягода" }, { name = "яблоко" }, { name = "Zebra" }, { name = "apple" } })
	local sorted = {}
	for _, row in ipairs(tbl.rows) do sorted[row._index] = row.name end
	check(table.concat(sorted, " ") == "apple Zebra яблоко Ягода", "tables sort text whatever the case")

	check(SR.Util.Lower("ABC xyz 12") == "abc xyz 12", "plain text")
	check(SR.Util.Lower("ЂАПРЯЁ ÀÞ× ŒŸẞ") == "ђапряё àþ× œÿß", "the first and last letter of each block, and the multiplication sign")
	check(SR.Util.Lower("ђапряё àþ÷ œÿß 布") == "ђапряё àþ÷ œÿß 布", "small letters and other scripts stay as they are")
	M.RunTimers()
end)()

M.RunTimers()
return checks
