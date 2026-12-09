--[[ SilkRoad - Core/Places.lua
	Where spots are in a zone, in words: creatures' spawn points or
	gathering nodes grouped into camps (spots close together), and the
	subzone each camp is in.

	Places:Camps(points)            { { x, y, count, points }, ... }, the biggest first.
	                                points are { x, y } in percent; a camp is the
	                                spots within CAMP_RADIUS of its x, y, the densest
	                                spot (a real spawn or node, where a waypoint can go)
	Places:AreaAt(uiMapID, x, y)    the subzone's area ID there, or nil
	Places:Describe(uiMapID, x, y)  the subzone's name there (in the client's
	                                language), else a direction ("the north-east")

	Subzones come from the map's painted areas (SR.Game.GetMapOverlays): each
	one is a subzone with a rectangle on the map; the smallest one holding the
	spot wins, since bigger ones overlap it at the edges.
]]
local _, SR = ...
local L = SR.L

local Places = SR:NewComponent("Places")

local CAMP_RADIUS = 5   -- percent of the map: a camp's reach from its densest spot
local MIDDLE_RADIUS = 15 -- percent from the map's middle that counts as "the middle"

---------------------------------------------------------------------------
-- Camps
---------------------------------------------------------------------------

-- Densest first: the spot with most others within the radius (the most
-- central of them on a tie) starts a camp with every spot not yet in one
-- within the radius of it; then the next densest spot left, and so on. Dense
-- areas give several compact camps instead of one that chains across the zone.
function Places:Camps(points, radius)
	radius = radius or CAMP_RADIUS
	local count = #points
	local limit = radius * radius
	local neighbours, spread = {}, {}
	for i = 1, count do
		neighbours[i], spread[i] = 0, 0
	end
	for i = 1, count - 1 do
		local a = points[i]
		for j = i + 1, count do
			local b = points[j]
			local distance = (a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2
			if distance <= limit then
				distance = math.sqrt(distance)
				neighbours[i], neighbours[j] = neighbours[i] + 1, neighbours[j] + 1
				spread[i], spread[j] = spread[i] + distance, spread[j] + distance
			end
		end
	end
	local order = {}
	for i = 1, count do
		order[i] = i
	end
	table.sort(order, function(a, b)
		if neighbours[a] ~= neighbours[b] then
			return neighbours[a] > neighbours[b]
		elseif spread[a] ~= spread[b] then
			return spread[a] < spread[b]
		elseif points[a][1] ~= points[b][1] then
			return points[a][1] < points[b][1]
		end
		return points[a][2] < points[b][2]
	end)

	local taken, camps = {}, {}
	for _, leader in ipairs(order) do
		if not taken[leader] then
			local centre = points[leader]
			local camp = { x = centre[1], y = centre[2], points = {} }
			for i = 1, count do
				if not taken[i] and (points[i][1] - centre[1]) ^ 2 + (points[i][2] - centre[2]) ^ 2 <= limit then
					taken[i] = true
					camp.points[#camp.points + 1] = points[i]
				end
			end
			camp.count = #camp.points
			camps[#camps + 1] = camp
		end
	end
	table.sort(camps, function(a, b)
		if a.count ~= b.count then
			return a.count > b.count
		elseif a.x ~= b.x then
			return a.x < b.x
		end
		return a.y < b.y
	end)
	return camps
end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------

function Places:AreaAt(uiMapID, x, y)
	local art = SR.Game.GetMapArt(uiMapID)
	if not art or not x or not y then
		return nil
	end
	local px, py = x / 100 * art.width, y / 100 * art.height
	local best, bestSize
	for _, overlay in ipairs(SR.Game.GetMapOverlays(uiMapID)) do
		local areaID, hit = overlay[1], overlay[6]
		if areaID and areaID > 0 and px >= hit[1] and px <= hit[3] and py >= hit[2] and py <= hit[4] then
			local size = (hit[3] - hit[1]) * (hit[4] - hit[2])
			if not best or size < bestSize then
				best, bestSize = areaID, size
			end
		end
	end
	return best
end

-- Eight directions from the middle of the map, counter-clockwise from east.
local DIRECTIONS = {
	L["the east"], L["the north-east"], L["the north"], L["the north-west"],
	L["the west"], L["the south-west"], L["the south"], L["the south-east"],
}

function Places.Direction(x, y)
	local dx, dy = x - 50, 50 - y -- map y grows southwards
	if dx * dx + dy * dy < MIDDLE_RADIUS * MIDDLE_RADIUS then
		return L["the middle"]
	end
	local angle = math.deg(math.atan2(dy, dx)) % 360
	return DIRECTIONS[math.floor((angle + 22.5) / 45) % 8 + 1]
end

function Places:Describe(uiMapID, x, y)
	local areaID = uiMapID and self:AreaAt(uiMapID, x, y)
	local name = areaID and SR.Game.GetAreaName(areaID)
	if name and name ~= "" then
		return name
	end
	return self.Direction(x, y)
end
