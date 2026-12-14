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
	  * Green gear (a weapon or armour with a skill-up chance of half or less)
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

	Planner:Plan(skillLine, options) returns
	  { steps = { step, ... }, totalCost, learningCost, gaps, shopping = { item, ... } }
	  step     = { recipe, from, to, crafts, cost (net, all crafts), materialCost,
	               resale, learn = nil | { kind, cost }, unpriced, gap, green }
	  shopping = { itemID, need, have, buy, unitCost, source, total }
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
-- A recipe is green from this skill-up chance down (halfway to grey).
local GREEN_CHANCE = 0.5
-- Score added to green gear: only used when no other recipe gives the point.
local GREEN_PENALTY = 1e9

-- Score for recipes with an unpriced reagent: only used when nothing else can give the point.
local UNPRICED_PENALTY = 1e12

-- Share of the materials that selling the result can win back when recipes
-- are compared (the plan still shows the real cost).
local MAX_RESALE_SHARE = 0.75

-- What one craft costs when comparing recipes.
local function RankingCost(candidate)
	return math.max(candidate.craftCost, candidate.materialCost * (1 - MAX_RESALE_SHARE), 0)
end

-- What `candidate` scores per expected point (lower is better). chance: of a
-- skill-up; points: expected per craft.
local function Score(candidate, chance, points, mode)
	if candidate.gear and chance <= GREEN_CHANCE then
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

local function BestAt(candidates, skill, acquired, mode)
	local best, bestScore, bestPoints, bestGreen
	for _, candidate in ipairs(candidates) do
		local recipe = candidate.recipe
		if recipe.learn <= skill then
			-- Expected points per craft: the skill-up chance times the points a skill-up gives.
			local chance = Planner.SkillUpChance(recipe, skill)
			local points = chance * select(3, SR.Recipes:GetSkillLevels(recipe))
			if points > 0 then
				local score = Score(candidate, chance, points, mode)
				if candidate.learnKind ~= "known" and not acquired[recipe.id] then
					score = score + candidate.learnCost / math.max(1, select(2, SR.Recipes:GetSkillLevels(recipe)) - skill)
				end
				if candidate.unpriced then
					score = score + UNPRICED_PENALTY
				end
				-- Prefer cheaper; on equal cost, the more reliable skill-up.
				if not best or score < bestScore or (score == bestScore and points > bestPoints) then
					best, bestScore, bestPoints, bestGreen = candidate, score, points, candidate.gear and chance <= GREEN_CHANCE
				end
			end
		end
	end
	return best, bestPoints, bestGreen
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

-- Steps of the price-based modes: the best recipe at every skill point.
local function PricedSteps(candidates, from, to, mode)
	local steps, acquired, gaps = {}, {}, 0
	local current
	for skill = from, to - 1 do
		local best, points, green = BestAt(candidates, skill, acquired, mode)
		if not best then
			gaps = gaps + 1
			current = NewGap(steps, current, skill, skill + 1)
		else
			if not (current and current.candidate == best) then
				current = {
					candidate = best, recipe = best.recipe, from = skill, to = skill, expectedCrafts = 0,
					unpriced = best.unpriced,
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

-- Steps of the static mode: the route's, cut to from..to. A step already
-- begun needs the share of its crafts that is left. Where a step offers
-- several recipes, the cheapest now is taken.
local function RouteSteps(route, from, to, resale)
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
	local steps, acquired, gaps, reached = {}, {}, 0, from
	for _, choice in ipairs(choices) do
		if choice.start > reached then
			gaps = gaps + choice.start - reached
			NewGap(steps, nil, reached, choice.start)
		end
		local best, bestCost
		local low, high = math.max(choice.start, from), math.min(choice.finish, to)
		for _, option in ipairs(choice) do
			local candidate = Priced(option.entry, price, resale)
			local crafts = math.ceil(option.crafts * (high - low) / (choice.finish - choice.start) - 1e-9)
			local cost = RankingCost(candidate) * crafts + candidate.learnCost + (candidate.unpriced and UNPRICED_PENALTY or 0)
			if not best or cost < bestCost then
				best, bestCost = { candidate = candidate, crafts = crafts }, cost
			end
		end
		local step = {
			candidate = best.candidate, recipe = best.candidate.recipe, from = low, to = high,
			crafts = best.crafts, expectedCrafts = best.crafts, unpriced = best.candidate.unpriced,
		}
		Learn(step, best.candidate, acquired)
		steps[#steps + 1] = step
		reached = math.max(reached, high)
	end
	if reached < to then
		gaps = gaps + to - reached
		NewGap(steps, nil, reached, to)
	end
	return steps, gaps, price
end

function Planner:Plan(skillLine, options)
	options = options or {}
	local from = math.max(1, math.floor(options.from or 1))
	local to = math.floor(options.to or 300)
	local route = options.mode == "static" and self:GetRoute(skillLine)

	local steps, gaps, price
	-- Items the earlier steps of a route make, for the later ones to use.
	local made
	if route then
		steps, gaps, price = RouteSteps(route, from, to, options.resale)
		made = {}
	else
		local candidates
		candidates, price = self:Candidates(skillLine, options)
		steps, gaps = PricedSteps(candidates, from, to, options.mode)
	end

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

	return { steps = steps, totalCost = totalCost, learningCost = learningCost, gaps = gaps, shopping = shopping,
		unpriced = unpriced, from = from, to = to, mode = route and "static" or options.mode == "profitable" and "profitable" or "cheapest" }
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

