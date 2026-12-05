-- SilkRoad content facts for Forever. Hand-maintained (not generated).
-- QuestieDB's Forever build is Classic Era data with Forever corrections:
-- its item drops still list creatures in instances Forever doesn't have.
-- Forever's client tables keep every Classic map, so they can't tell; these
-- are the instances to leave out (Questie area IDs). Remove an entry when
-- Forever opens that instance.
--   missingAreas  [areaID] = English name (for reading only)
local _, SR = ...
if SR.flavor ~= "forever" then return end

SR.ContentData = {
	missingAreas = {
		[1977] = "Zul'Gurub",
		[3429] = "Ruins of Ahn'Qiraj",
		[3428] = "Temple of Ahn'Qiraj",
		[3456] = "Naxxramas",
	},
}
