--[[ SilkRoad - Core/Planner.lua
	Plans how to level a crafting profession, from current prices, the
	recipes this character knows and how the others are obtained.

	Modes (options.mode):
	  * "cheapest" (default): as described below.
	  * "profitable": the craft that earns the most (or loses the least) per
	    expected skill point: no limit on what selling the result wins back.
	    A profit counts for at most MAX_PROFIT_CRAFTS crafts per point, so a
	    nearly grey recipe doesn't win just by being made dozens of times.
	  * "static": the crafting order of SR.GuideRoutes, whatever the prices
	    and availability; prices only choose between the recipes a step offers
	    and give the costs.

	How a price-based plan is made:
	  * Skill-up chance of a recipe at skill s: 1 while orange (below its
	    yellow threshold), then (gray - s) / (gray - yellow), 0 once gray.
	    A craft is worth that many expected points.
	  * Cost of a craft: materials at the cheapest price per reagent (buying
	    it, or crafting it yourself when that's cheaper, e.g. bolts), minus
	    what the result sells for if resale is counted (vendor only, or the
	    better of vendor and auction after the cut). For choosing recipes,
	    selling the result wins back at most MAX_RESALE_SHARE of the
	    materials: a craft that sells for more than it costs isn't free when
	    levelling (materials up front, time, selling dozens of items), so
	    the number of crafts a recipe needs always counts.
	  * Green gear (a weapon or armour past halfway from yellow to grey)
	    is left out: it takes many crafts, more copies than can be sold. It's
	    used only for points no other recipe gives, chosen as in the cheapest
	    mode. Consumables and materials sell in bulk, so green ones count.
	  * A recipe this character doesn't know adds its learning cost (recipe
	    item from a vendor or the auction house; trainer fees aren't in the
	    game data), spread over the points it can still give.
	  * Which recipes may be used depends on the availability level chosen:
	    known only, + trainer, + vendor recipes, + auction recipes, + drops.
	    Recipes whose item needs a specialization (Armorsmith, Gnomish
	    Engineer...) only count for options.specialization (its spell), one
	    the character has, or when the character knows them.
	  * For every skill point from the start to the target, the recipe with
	    the lowest cost per expected point wins; consecutive points with the
	    same recipe become one step.

	Choices of the player's, in every mode (the Leveling Guide saves them):
	  * options.swaps: recipes picked for some points. They come first.
	  * options.fixed: the steps of a route being kept. They come second, and
	    the points they don't cover are planned as usual.
	  Both are lists of { recipeID, from, to } and hold whatever the prices and
	  availability say. Points where the recipe can't be used (it's gone, it
	  gives no skill-ups there) are planned as usual and listed in
	  plan.changes. In the static mode a kept step of the route needs the crafts
	  the route says; every other chosen recipe goes by its skill-up chance.

	Planner:Plan(skillLine, options) returns
	  { steps = { step, ... }, totalCost, learningCost, gaps, shopping = { item, ... },
	    changes = { change, ... }, saving }
	  step     = { recipe, from, to, crafts, cost (net, all crafts), materialCost,
	               resale, learn = nil | { kind, cost }, unpriced, gap, green,
	               swap = the entry of options.swaps it comes from, or nil }
	  shopping = { itemID, need, have, buy, unitCost, source, total }
	  change   = { recipeID, from, to, swap = true for a swap }
	  saving   = with options.fixed, what a new route would save of what's left to
	             pay, when that's at least MIN_SAVING of it
]]
local _, SR = ...
local Util = SR.Util

local Planner = SR:NewComponent("Planner")

-- Availability levels, cumulative.
Planner.AVAILABILITY = { "known", "trainer", "vendor", "auction", "drop" }
local AVAILABILITY_RANK = {}
for rank, level in ipairs(Planner.AVAILABILITY) do
	AVAILABILITY_RANK[level] = rank
end

Planner.RESALE = { "none", "vendor", "best" }
Planner.MODES = { "cheapest", "profitable", "static" }

-- Crafts per skill point a profit counts for, in the profitable mode.
local MAX_PROFIT_CRAFTS = 4
-- Score added to green gear: only used when no other recipe gives the point.
local GREEN_PENALTY = 1e9

-- Score for recipes with an unpriced reagent: only used when nothing else can give the point.
local UNPRICED_PENALTY = 1e12

-- Share of the materials that selling the result can win back when recipes
-- are compared (the plan still shows the real cost).
local MAX_RESALE_SHARE = 0.75

-- A new route is worth mentioning when it saves this share of what a kept
-- one still needs.
local MIN_SAVING = 0.1

-- Most recipes Planner:Alternatives offers for a step.
local MAX_ALTERNATIVES = 3

-- What one craft costs when comparing recipes.
local function RankingCost(candidate)
	return math.max(candidate.craftCost, candidate.materialCost * (1 - MAX_RESALE_SHARE), 0)
end

-- What `candidate` scores per expected point (lower is better). greenGear: it's
-- gear that has turned green; points: expected per craft.
local function Score(candidate, greenGear, points, mode)
	if greenGear then
		return RankingCost(candidate) / points + GREEN_PENALTY
	elseif mode ~= "profitable" then
		return RankingCost(candidate) / points
	elseif candidate.craftCost < 0 then
		return candidate.craftCost * math.min(1 / points, MAX_PROFIT_CRAFTS)
	end
	return candidate.craftCost / points
end

-- Chance of a skill-up at `skill`, from the recipe's thresholds corrected by
-- the colours seen in the professions window (Recipes:GetSkillLevels).
function Planner.SkillUpChance(recipe, skill)
	local yellow, gray = SR.Recipes:GetSkillLevels(recipe)
	if not yellow or not gray or skill >= gray then
		return 0
	elseif skill < yellow or gray <= yellow then
		return 1
	end
	return (gray - skill) / (gray - yellow)
end

-- How the character can get a recipe: "known", "trainer", "vendor",
-- "auction", "drop" (or nil when it can't be had at all), and what it costs.
function Planner:Acquisition(recipe)
	if recipe.auto or SR.Recipes:IsKnown(recipe) then
		return "known", 0
	end
	if not recipe.recipeItem then
		return "trainer", 0
	end
	local sources = SR.Sources:GetRecipeSources(recipe)
	for _, source in ipairs(sources) do
		if source.kind == "vendor" and not source.hostile then
			local static = SR.StaticData and SR.StaticData.items[recipe.recipeItem]
			local price = static and static[5] > 0 and static[5] / static[6] or 0
			return "vendor", price, source
		end
	end
	local auction = SR.Prices:GetAuctionPrice(recipe.recipeItem)
	if auction then
		return "auction", auction
	end
	return "drop", 0, sources[1]
end

local function ResaleValue(evaluation, resale)
	if resale == "vendor" then
		return evaluation.vendorPrice or 0
	elseif resale == "best" then
		return math.max(evaluation.vendorPrice or 0, evaluation.auctionNet or 0)
	end
	return 0
end

local MAX_CRAFT_DEPTH = 3 -- intermediates of intermediates (e.g. bolt -> cloth)

-- Prices reagents for a plan: the cheaper of buying one (vendor or auction
-- house) and crafting it yourself with a recipe the plan may use (bolts of
-- cloth, smelted bars, ...). Returns unitCost, "vendor"|"auction"|"craft", recipe.
local function NewReagentPricer(producers)
	local memo, visiting = {}, {}
	local function Price(itemID, depth)
		depth = depth or 0
		local cached = memo[itemID]
		if cached then
			return cached[1], cached[2], cached[3]
		end
		local best, source = SR.Prices:GetAcquireCost(itemID)
		local via
		if depth < MAX_CRAFT_DEPTH and not visiting[itemID] then
			visiting[itemID] = true
			for _, recipe in ipairs(producers[itemID] or {}) do
				local cost, complete = 0, true
				for _, reagent in ipairs(recipe.reagents) do
					local unit = Price(reagent.itemID, depth + 1)
					if not unit then
						complete = false
						break
					end
					cost = cost + unit * reagent.count
				end
				cost = cost / math.max(1, recipe.quantity or 1)
				if complete and (not best or cost < best) then
					best, source, via = cost, "craft", recipe
				end
			end
			visiting[itemID] = nil
		end
		if depth == 0 then
			memo[itemID] = { best, source, via }
		end
		return best, source, via
	end
	return Price
end

-- A recipe this plan may use, with how the character gets it.
local function Entry(recipe)
	local kind, learnCost, source = Planner:Acquisition(recipe)
	return { recipe = recipe, kind = kind, learnCost = learnCost or 0, source = source }
end

-- The reagent pricer for a plan that may craft intermediates with `entries`.
local function PricerFor(entries)
	local producers = {}
	for _, entry in ipairs(entries) do
		local product = entry.recipe.product
		if product then
			producers[product] = producers[product] or {}
			table.insert(producers[product], entry.recipe)
		end
	end
	return NewReagentPricer(producers)
end

-- What one craft of an entry costs.
local function Priced(entry, price, resaleMode)
	local recipe = entry.recipe
	local materialCost, unpriced = 0, false
	for _, reagent in ipairs(recipe.reagents) do
		local unit = price(reagent.itemID)
		if unit then
			materialCost = materialCost + unit * reagent.count
		else
			unpriced = true
		end
	end
	local evaluation = SR.Recipes:Evaluate(recipe)
	local resale = ResaleValue(evaluation, resaleMode or "vendor")
	return {
		recipe = recipe, evaluation = evaluation,
		materialCost = materialCost, resale = resale,
		craftCost = materialCost - resale, unpriced = unpriced,
		gear = recipe.product ~= nil and SR.Game.IsGear(recipe.product),
		learnKind = entry.kind, learnCost = entry.learnCost, learnSource = entry.source,
	}
end

-- Recipes this plan may use, with what one craft costs, and the reagent
-- pricer they were priced with.
function Planner:Candidates(skillLine, options)
	local allowed = AVAILABILITY_RANK[options.availability or "trainer"] or 2
	local usable = {}
	for _, recipe in ipairs(SR.Recipes:GetRecipes(skillLine)) do
		local entry = Entry(recipe)
		if entry.kind and AVAILABILITY_RANK[entry.kind] <= allowed
			and SR.Recipes:SpecializationAllows(recipe, options.specialization) then
			usable[#usable + 1] = entry
		end
	end

	local price = PricerFor(usable)
	local list = {}
	for _, entry in ipairs(usable) do
		local recipe = entry.recipe
		local _, gray = SR.Recipes:GetSkillLevels(recipe)
		if recipe.learn and gray and gray > recipe.learn then
			list[#list + 1] = Priced(entry, price, options.resale)
		end
	end
	return list, price
end

-- Expected points per craft at `skill`: the skill-up chance times the points a
-- skill-up gives. 0 when the recipe can't be learned yet or gives none.
local function PointsAt(recipe, skill)
	if not recipe.learn or recipe.learn > skill then
		return 0
	end
	local chance = Planner.SkillUpChance(recipe, skill)
	return chance > 0 and chance * select(3, SR.Recipes:GetSkillLevels(recipe)) or 0
end

local function IsGreenGear(candidate, skill)
	return candidate.gear and skill >= SR.Recipes:GetGreenLevel(candidate.recipe)
end

-- What a candidate that gives `points` at `skill` scores there, with learning
-- it and missing prices counted (lower is better), and whether it's green gear.
local function ScoreAt(candidate, skill, points, acquired, mode)
	local recipe = candidate.recipe
	local greenGear = IsGreenGear(candidate, skill)
	local score = Score(candidate, greenGear, points, mode)
	if candidate.learnKind ~= "known" and not acquired[recipe.id] then
		score = score + candidate.learnCost / math.max(1, select(2, SR.Recipes:GetSkillLevels(recipe)) - skill)
	end
	if candidate.unpriced then
		score = score + UNPRICED_PENALTY
	end
	return score, greenGear
end

local function BestAt(candidates, skill, acquired, mode)
	local best, bestScore, bestPoints, bestGreen
	for _, candidate in ipairs(candidates) do
		local points = PointsAt(candidate.recipe, skill)
		if points > 0 then
			local score, greenGear = ScoreAt(candidate, skill, points, acquired, mode)
			-- Prefer cheaper; on equal cost, the more reliable skill-up.
			if not best or score < bestScore or (score == bestScore and points > bestPoints) then
				best, bestScore, bestPoints, bestGreen = candidate, score, points, greenGear
			end
		end
	end
	return best, bestPoints, bestGreen
end

---------------------------------------------------------------------------
-- The player's choices: swaps and kept steps
---------------------------------------------------------------------------

local function EntryAt(list, skill)
	for _, entry in ipairs(list or {}) do
		if skill >= entry.from and skill < entry.to then
			return entry
		end
	end
end

-- Notes in `changes` that a chosen recipe can't be used at `skill`.
local function NoteChange(changes, entry, skill, isSwap)
	local change = changes[entry]
	if not change then
		change = { recipeID = entry.recipeID, from = skill, to = skill + 1, swap = isSwap or nil }
		changes[entry] = change
		changes[#changes + 1] = change
	end
	change.to = math.max(change.to, skill + 1)
end

-- Finds the candidate of a chosen recipe, whatever the availability: one of
-- `candidates` when it's there, so equal steps join. nil when the recipe no
-- longer exists or needs another specialization.
local function CandidateFinder(candidates, price, options)
	local byID = {}
	for _, candidate in ipairs(candidates) do
		byID[candidate.recipe.id] = candidate
	end
	return function(recipeID)
		if byID[recipeID] == nil then
			local recipe = SR.Recipes:GetRecipe(recipeID)
			byID[recipeID] = recipe and SR.Recipes:SpecializationAllows(recipe, options.specialization)
				and Priced(Entry(recipe), price, options.resale) or false
		end
		return byID[recipeID] or nil
	end
end

-- The recipe the player chose for a point: At(skill) returns its candidate,
-- points per craft, whether it's green gear, and the swap when it's one.
local function ChoiceFinder(find, swaps, fixed, changes)
	return function(skill)
		for index, list in ipairs({ swaps or {}, fixed or {} }) do
			local entry = EntryAt(list, skill)
			if entry then
				local candidate = find(entry.recipeID)
				local points = candidate and PointsAt(candidate.recipe, skill) or 0
				if points > 0 then
					return candidate, points, IsGreenGear(candidate, skill), index == 1 and entry or nil
				end
				NoteChange(changes, entry, skill, index == 1)
			end
		end
	end
end

-- Marks the first step that needs a recipe the character has to learn.
local function Learn(step, candidate, acquired)
	if candidate.learnKind ~= "known" and not acquired[candidate.recipe.id] then
		step.learn = { kind = candidate.learnKind or "drop", cost = candidate.learnCost, source = candidate.learnSource }
		acquired[candidate.recipe.id] = true
	end
end

local function NewGap(steps, current, skill, to)
	if current and current.gap then
		current.to = to
		return current
	end
	local gap = { gap = true, from = skill, to = to }
	steps[#steps + 1] = gap
	return gap
end

-- Steps of the price-based modes: at every skill point the recipe the player
-- chose (choiceAt, see ChoiceFinder), else the best one.
local function PricedSteps(candidates, from, to, mode, choiceAt)
	local steps, acquired, gaps = {}, {}, 0
	local current
	for skill = from, to - 1 do
		local best, points, green, swap = choiceAt(skill)
		if not best then
			best, points, green = BestAt(candidates, skill, acquired, mode)
		end
		if not best then
			gaps = gaps + 1
			current = NewGap(steps, current, skill, skill + 1)
		else
			if not (current and current.candidate == best and current.swap == swap) then
				current = {
					candidate = best, recipe = best.recipe, from = skill, to = skill, expectedCrafts = 0,
					unpriced = best.unpriced, swap = swap,
				}
				Learn(current, best, acquired)
				steps[#steps + 1] = current
			end
			current.to = skill + 1
			current.expectedCrafts = current.expectedCrafts + 1 / points
			current.green = current.green or green or nil
		end
	end
	for _, step in ipairs(steps) do
		if not step.gap then
			step.crafts = math.ceil(step.expectedCrafts - 1e-9)
		end
	end
	return steps, gaps
end

-- The route of a profession for the static mode, or nil.
function Planner:GetRoute(skillLine)
	return SR.GuideRoutes and SR.GuideRoutes[skillLine]
end

-- What a static plan works with: the route's steps between from and to, each
-- with the recipes it offers, and the candidates and reagent prices of those.
local function RouteChoices(route, from, to, resale)
	local choices, entries = {}, {}
	for _, data in ipairs(route) do
		local start, finish = data[1], data[2]
		if finish > from and start < to then
			local choice = { start = start, finish = finish }
			for i = 3, #data, 2 do
				local recipe = SR.Recipes:GetRecipe(data[i])
				if recipe then
					local entry = Entry(recipe)
					entries[#entries + 1] = entry
					choice[#choice + 1] = { entry = entry, crafts = data[i + 1] }
				end
			end
			if #choice > 0 then
				choices[#choices + 1] = choice
			end
		end
	end
	local price = PricerFor(entries)
	local candidates = {}
	for _, choice in ipairs(choices) do
		for _, option in ipairs(choice) do
			option.candidate = Priced(option.entry, price, resale)
			candidates[#candidates + 1] = option.candidate
		end
	end
	return choices, candidates, price
end

-- Calls fn(start, finish) for every run of points between low and high that
-- isn't in `covered`.
local function ForEachFreeRun(covered, low, high, fn)
	local start
	for skill = low, high do
		if skill < high and not covered[skill] then
			start = start or skill
		elseif start then
			fn(start, skill)
			start = nil
		end
	end
end

local function Cover(covered, step)
	for skill = step.from, step.to - 1 do
		covered[skill] = true
	end
end

-- Crafts the route gives a recipe between low and high: the share of each of
-- its steps that falls there. nil when the route doesn't use it there.
local function RouteCrafts(choices, recipeID, low, high)
	local crafts
	for _, choice in ipairs(choices) do
		local points = math.min(choice.finish, high) - math.max(choice.start, low)
		if points > 0 then
			for _, option in ipairs(choice) do
				if option.entry.recipe.id == recipeID then
					crafts = (crafts or 0) + math.ceil(option.crafts * points / (choice.finish - choice.start) - 1e-9)
					break
				end
			end
		end
	end
	return crafts
end

-- Steps of the static mode: swaps, then the kept steps, then the route's, cut
-- to from..to. A step already begun needs the share of its crafts that is
-- left. Where a step of the route offers several recipes, the cheapest now is
-- taken. Steps of a route may overlap (two crafts for the same points).
local function RouteSteps(choices, from, to, options, find, swaps, fixed, changes)
	local steps, covered, routeCandidates = {}, {}, {}
	for _, choice in ipairs(choices) do
		for _, option in ipairs(choice) do
			routeCandidates[option.entry.recipe.id] = option.candidate
		end
	end
	local function Add(candidate, low, high, crafts)
		steps[#steps + 1] = {
			candidate = candidate, recipe = candidate.recipe, from = low, to = high,
			crafts = crafts, expectedCrafts = crafts, unpriced = candidate.unpriced, routeCrafts = true,
		}
	end
	-- Recipes the route has no count for go by their skill-up chance.
	local function AddByChance(choiceAt)
		local added = {}
		for _, step in ipairs((PricedSteps({}, from, to, options.mode, choiceAt))) do
			if not step.gap then
				step.learn = nil -- worked out below, once every step is known
				added[#added + 1] = step
				steps[#steps + 1] = step
			end
		end
		return added
	end

	for _, step in ipairs(AddByChance(ChoiceFinder(find, swaps, nil, changes))) do
		Cover(covered, step)
	end

	local others = {}
	local first = #steps + 1
	for _, entry in ipairs(fixed or {}) do
		local low, high = math.max(entry.from, from), math.min(entry.to, to)
		if RouteCrafts(choices, entry.recipeID, low, high) then
			ForEachFreeRun(covered, low, high, function(start, finish)
				local crafts = RouteCrafts(choices, entry.recipeID, start, finish)
				if crafts then
					Add(routeCandidates[entry.recipeID], start, finish, crafts)
				end
			end)
		else
			others[#others + 1] = entry
		end
	end
	for index = first, #steps do
		Cover(covered, steps[index])
	end
	if #others > 0 then
		local choiceAt = ChoiceFinder(find, nil, others, changes)
		for _, step in ipairs(AddByChance(function(skill)
			if not covered[skill] then
				return choiceAt(skill)
			end
		end)) do
			Cover(covered, step)
		end
	end

	first = #steps + 1
	for _, choice in ipairs(choices) do
		local low, high = math.max(choice.start, from), math.min(choice.finish, to)
		local points = 0
		ForEachFreeRun(covered, low, high, function(start, finish)
			points = points + finish - start
		end)
		if points > 0 then
			local best, bestCost
			for _, option in ipairs(choice) do
				local candidate = option.candidate
				local crafts = math.ceil(option.crafts * points / (choice.finish - choice.start) - 1e-9)
				local cost = RankingCost(candidate) * crafts + candidate.learnCost + (candidate.unpriced and UNPRICED_PENALTY or 0)
				if not best or cost < bestCost then
					best, bestCost = option, cost
				end
			end
			ForEachFreeRun(covered, low, high, function(start, finish)
				Add(best.candidate, start, finish,
					math.ceil(best.crafts * (finish - start) / (choice.finish - choice.start) - 1e-9))
			end)
		end
	end
	for index = first, #steps do
		Cover(covered, steps[index])
	end

	local gaps = 0
	ForEachFreeRun(covered, from, to, function(start, finish)
		gaps = gaps + finish - start
		NewGap(steps, nil, start, finish)
	end)
	local order, acquired = {}, {}
	for index, step in ipairs(steps) do
		order[step] = index
	end
	table.sort(steps, function(a, b)
		if a.from ~= b.from then
			return a.from < b.from
		end
		return order[a] < order[b]
	end)
	for _, step in ipairs(steps) do
		if not step.gap then
			Learn(step, step.candidate, acquired)
		end
	end
	return steps, gaps
end

-- Costs and the shopping list of a plan's steps. made: items the earlier steps
-- make, for the later ones to use (static routes), or nil.
local function Totals(steps, price, made)
	-- Totals and the shopping list. Reagents cheaper to craft than to buy
	-- are listed as their own materials, and noted on the step.
	local totalCost, learningCost, needs, unpriced = 0, 0, {}, false
	local function AddNeed(itemID, count, step, depth)
		local spare = made and made[itemID]
		if spare then
			local used = math.min(spare, count)
			made[itemID] = spare - used
			count = count - used
			if count == 0 then
				return
			end
		end
		local _, source, via = price(itemID)
		if source == "craft" and via and depth < MAX_CRAFT_DEPTH then
			local crafts = math.ceil(count / math.max(1, via.quantity or 1))
			step.intermediates[#step.intermediates + 1] = { recipe = via, crafts = crafts }
			for _, reagent in ipairs(via.reagents) do
				AddNeed(reagent.itemID, reagent.count * crafts, step, depth + 1)
			end
		else
			needs[itemID] = (needs[itemID] or 0) + count
		end
	end
	for _, step in ipairs(steps) do
		if not step.gap then
			local candidate = step.candidate
			step.materialCost = candidate.materialCost * step.crafts
			step.resale = candidate.resale * step.crafts
			step.cost = step.materialCost - step.resale
			totalCost = totalCost + step.cost
			unpriced = unpriced or step.unpriced
			if step.learn then
				learningCost = learningCost + step.learn.cost
			end
			step.intermediates = {}
			for _, reagent in ipairs(step.recipe.reagents) do
				AddNeed(reagent.itemID, reagent.count * step.crafts, step, 0)
			end
			local product = made and step.recipe.product
			if product then
				made[product] = (made[product] or 0) + step.crafts * math.max(1, step.recipe.quantity or 1)
			end
		end
	end

	local shopping = {}
	for itemID, need in pairs(needs) do
		local have = SR.Game.GetItemCount(itemID)
		local unitCost, source = price(itemID)
		local buy = math.max(0, need - have)
		shopping[#shopping + 1] = {
			itemID = itemID, need = need, have = have, buy = buy,
			unitCost = unitCost, source = source, total = unitCost and unitCost * buy or nil,
		}
	end
	table.sort(shopping, function(a, b)
		return (a.total or -1) > (b.total or -1)
	end)

	return { steps = steps, totalCost = totalCost, learningCost = learningCost, shopping = shopping, unpriced = unpriced }
end

-- What following a plan still takes: what's missing from the bags, and
-- learning, minus what the results sell for. nil when some price is unknown.
local function LeftToPay(plan)
	if plan.unpriced then
		return nil
	end
	local left = plan.learningCost
	for _, item in ipairs(plan.shopping) do
		if item.buy > 0 and not item.total then
			return nil
		end
		left = left + (item.total or 0)
	end
	for _, step in ipairs(plan.steps) do
		left = left - (step.resale or 0)
	end
	return left
end

function Planner:Plan(skillLine, options)
	options = options or {}
	local from = math.max(1, math.floor(options.from or 1))
	local to = math.floor(options.to or 300)
	local route = options.mode == "static" and self:GetRoute(skillLine)

	local choices, candidates, price
	if route then
		choices, candidates, price = RouteChoices(route, from, to, options.resale)
	else
		candidates, price = self:Candidates(skillLine, options)
	end
	local find = CandidateFinder(candidates, price, options)

	-- The recipes and prices are shared, so planning twice costs little more.
	local function Build(fixed)
		local changes = {}
		local steps, gaps
		if route then
			steps, gaps = RouteSteps(choices, from, to, options, find, options.swaps, fixed, changes)
		else
			steps, gaps = PricedSteps(candidates, from, to, options.mode, ChoiceFinder(find, options.swaps, fixed, changes))
		end
		local plan = Totals(steps, price, route and {} or nil)
		plan.gaps = gaps
		plan.changes = { unpack(changes) }
		return plan
	end

	local plan = Build(options.fixed)
	plan.from, plan.to = from, to
	plan.mode = route and "static" or options.mode == "profitable" and "profitable" or "cheapest"
	if options.fixed then
		local new = Build(nil)
		local keptCost, newCost = LeftToPay(plan), LeftToPay(new)
		if keptCost and newCost and new.gaps == plan.gaps then
			local saving = keptCost - newCost
			if saving > 0 and saving >= MIN_SAVING * math.abs(keptCost) then
				plan.saving = saving
			end
		end
	end
	return plan
end

-- The steps to keep of a plan, for options.fixed: kept (what's kept already, or
-- nil) plus the plan's steps for the points it doesn't cover. Swapped points
-- get the recipe that would be there without the swap, so undoing it works.
-- Returns `kept` itself when there's nothing to add. options: the plan's.
function Planner:RouteToKeep(skillLine, plan, kept, options)
	local list, covered = {}, {}
	for _, entry in ipairs(kept or {}) do
		list[#list + 1] = { recipeID = entry.recipeID, from = entry.from, to = entry.to }
		Cover(covered, entry)
	end
	local pieces, unswapped = {}, nil
	local function AddPieces(step, low, high, split)
		ForEachFreeRun(covered, math.max(step.from, low), math.min(step.to, high), function(start, finish)
			pieces[#pieces + 1] = {
				recipeID = step.recipe.id, from = start, to = finish, order = #pieces,
				split = split or start ~= step.from or finish ~= step.to,
			}
		end)
	end
	for _, step in ipairs(plan.steps) do
		if step.swap then
			local free = false
			ForEachFreeRun(covered, step.from, step.to, function() free = true end)
			if free and not unswapped then
				local without = {}
				for key, value in pairs(options) do
					without[key] = value
				end
				without.swaps, without.fixed = nil, nil
				unswapped = self:Plan(skillLine, without)
			end
			for _, other in ipairs(free and unswapped.steps or {}) do
				if not other.gap then
					AddPieces(other, step.from, step.to, true)
				end
			end
		elseif not step.gap then
			AddPieces(step, step.from, step.to, kept ~= nil)
		end
	end
	if kept and #pieces == 0 then
		return kept
	end

	-- Joins a step that was cut (by a swap, or by the old target) again.
	table.sort(pieces, function(a, b)
		if a.from ~= b.from then
			return a.from < b.from
		end
		return a.order < b.order
	end)
	local added = {}
	for _, piece in ipairs(pieces) do
		local before
		for _, entry in ipairs(list) do
			if entry.recipeID == piece.recipeID and entry.to == piece.from and (piece.split or added[entry]) then
				before = entry
			end
		end
		if before then
			before.to = piece.to
		else
			before = { recipeID = piece.recipeID, from = piece.from, to = piece.to }
			list[#list + 1] = before
		end
		added[before] = piece.split or nil
	end
	local order = {}
	for index, entry in ipairs(list) do
		order[entry] = index
	end
	table.sort(list, function(a, b)
		if a.from ~= b.from then
			return a.from < b.from
		end
		return order[a] < order[b]
	end)
	return list
end

-- Swaps with a new one added, which replaces what it covers of the others.
function Planner.AddSwap(swaps, new)
	local list = {}
	for _, swap in ipairs(swaps or {}) do
		if swap.from < new.from then
			list[#list + 1] = { recipeID = swap.recipeID, from = swap.from, to = math.min(swap.to, new.from) }
		end
		if swap.to > new.to then
			list[#list + 1] = { recipeID = swap.recipeID, from = math.max(swap.from, new.to), to = swap.to }
		end
	end
	list[#list + 1] = { recipeID = new.recipeID, from = new.from, to = new.to }
	table.sort(list, function(a, b) return a.from < b.from end)
	return list
end

-- Crafts expected between two skills, and the skill the recipe stops giving
-- points at when that comes first.
local function ExpectedCrafts(recipe, from, to)
	local expected = 0
	for skill = from, to - 1 do
		local points = PointsAt(recipe, skill)
		if points <= 0 then
			return expected, skill
		end
		expected = expected + 1 / points
	end
	return expected, to
end

-- Other recipes for a step of `plan`, best first (the plan's own score,
-- averaged over the points each covers), at most MAX_ALTERNATIVES:
--   { recipe, from, to, crafts, cost, difference }
-- to: before the step's end when the recipe turns grey on the way. cost: net,
-- with learning the recipe; difference: that minus what the step's own recipe
-- costs for the same points. Both nil when a price is missing.
function Planner:Alternatives(skillLine, step, options, plan)
	local acquired = {}
	for _, other in ipairs(plan and plan.steps or {}) do
		if other.from < step.from and other.learn then
			acquired[other.recipe.id] = true
		end
	end
	local list = {}
	for _, candidate in ipairs((self:Candidates(skillLine, options))) do
		local recipe = candidate.recipe
		local expected, to = ExpectedCrafts(recipe, step.from, step.to)
		if to > step.from and recipe.id ~= step.recipe.id then
			local score = 0
			for skill = step.from, to - 1 do
				score = score + ScoreAt(candidate, skill, PointsAt(recipe, skill), acquired, options.mode)
			end
			local entry = {
				recipe = recipe, from = step.from, to = to, crafts = math.ceil(expected - 1e-9),
				score = score / (to - step.from),
			}
			if not candidate.unpriced then
				entry.cost = candidate.craftCost * entry.crafts
				if candidate.learnKind ~= "known" and not acquired[recipe.id] then
					entry.cost = entry.cost + candidate.learnCost
				end
			end
			list[#list + 1] = entry
		end
	end
	table.sort(list, function(a, b)
		if a.score ~= b.score then
			return a.score < b.score
		end
		return a.recipe.id < b.recipe.id
	end)
	local result = {}
	for index = 1, math.min(#list, MAX_ALTERNATIVES) do
		local entry = list[index]
		if entry.cost and not step.unpriced then
			local crafts = step.crafts
			if entry.to < step.to then
				local expected, reached = ExpectedCrafts(step.recipe, step.from, entry.to)
				if step.routeCrafts or reached < entry.to then
					expected = step.crafts * (entry.to - step.from) / (step.to - step.from)
				end
				crafts = math.ceil(expected - 1e-9)
			end
			entry.difference = entry.cost - step.candidate.craftCost * crafts - (step.learn and step.learn.cost or 0)
		end
		result[index] = entry
	end
	return result
end

-- The step a character at `skill` is on (nil when outside the plan).
function Planner.CurrentStep(plan, skill)
	for index, step in ipairs(plan.steps) do
		if skill >= step.from and skill < step.to then
			return index, step
		end
	end
end

-- Highest skill any recipe of the profession can still raise.
function Planner:MaxSkill(skillLine)
	local maxGray = 0
	for _, recipe in ipairs(SR.Recipes:GetRecipes(skillLine)) do
		local _, gray = SR.Recipes:GetSkillLevels(recipe)
		if gray and gray > maxGray then
			maxGray = gray
		end
	end
	return maxGray
end

