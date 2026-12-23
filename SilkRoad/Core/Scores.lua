--[[ SilkRoad - Core/Scores.lua
	Where the score of a piece of gear comes from: another addon that rates gear
	(Poise, Pawn, Zygor). SilkRoad has no weights of its own: without any of
	them, the Upgrades page and tab are greyed out. Comparing with what's worn is
	Core/Upgrades.lua's, unless the addon has a verdict of its own (Poise), so
	SilkRoad shows the same percentage as that addon's tooltips.

	The setting "upgrades.scoreSource" is a source's id, or "auto": the addon
	installed. With several and none chosen, a dialog asks at login.

	A source: {
	  id, label,
	  IsInstalled(self)  the addon is loaded
	  GetProfiles(self)  { { key, label[, ...] }, ... }: the ways of playing it can
	                     rate for; empty while it isn't ready
	  Score(self, gear, profile, offHand)  a number, or nil while the addon loads the item
	  Verdict(self, gear, profile)  optional, how it compares with what's worn:
	                     { percent (0.24 = +24%), hand = 16 | 17 | nil, moved, partner },
	                     false for no opinion, nil while the addon loads the item
	}
	Calls into other addons go through pcall: an update that changes one must not
	break SilkRoad's windows.
]]
local _, SR = ...
local L = SR.L

local Scores = SR:NewComponent("Scores")

local sources, order = {}, {}
local generation = 0       -- goes up when scores already asked for may have changed
local budget = nil         -- how many more scores other addons may work out now (nil: no limit)

function Scores:RegisterSource(source)
	assert(type(source.id) == "string" and source.GetProfiles and source.Score, "SilkRoad: invalid score source")
	if not sources[source.id] then
		order[#order + 1] = source.id
	end
	sources[source.id] = source
end

-- The addons installed that can rate gear.
function Scores:GetInstalled()
	local list = {}
	for _, id in ipairs(order) do
		if sources[id]:IsInstalled() then
			list[#list + 1] = sources[id]
		end
	end
	return list
end

-- Whether anything can rate gear: Upgrades is greyed out when nothing can.
function Scores:IsAvailable()
	return #self:GetInstalled() > 0
end

-- The source chosen in the settings, if it's (still) installed.
function Scores:GetChosen()
	local source = sources[SR:GetSetting("upgrades.scoreSource")]
	return source and source:IsInstalled() and source or nil
end

local function ProfilesOf(source)
	local ok, profiles = pcall(source.GetProfiles, source)
	if not ok or type(profiles) ~= "table" then
		return {}
	end
	for _, profile in ipairs(profiles) do
		profile.source = source
	end
	return profiles
end

-- The source in use (nil when no addon is installed) and its profiles: none
-- while the addon isn't ready, or when it has nothing for this character.
function Scores:GetActive()
	local source = self:GetChosen() or self:GetInstalled()[1]
	return source, source and ProfilesOf(source) or {}
end

function Scores:Invalidate()
	generation = generation + 1
end

-- Limits the scores other addons work out until the next call, so a long list
-- doesn't freeze the game; past it, Get answers nil (ask again later).
function Scores:SetBudget(count)
	budget = count
end

-- What's known about a piece since the last Invalidate.
local function CacheOf(gear)
	if not gear.scores or gear.scores.generation ~= generation then
		gear.scores = { generation = generation }
	end
	return gear.scores
end

-- The score of a piece with a profile, or nil when it isn't known yet.
function Scores:Get(gear, profile, offHand)
	local source = profile.source
	local cache = CacheOf(gear)
	local key = source.id .. ":" .. profile.key .. (offHand and ":off" or "")
	local score = cache[key]
	if score == nil then
		if budget then
			if budget <= 0 then
				return nil
			end
			budget = budget - 1
		end
		local ok, value = pcall(source.Score, source, gear, profile, offHand)
		if ok and type(value) == "number" and value == value then
			score = value
			cache[key] = score
		end
	end
	return score
end

-- The addon's own comparison with what's worn (see Verdict above): false when
-- it has none, nil when it isn't known yet.
function Scores:GetVerdict(gear, profile)
	local source = profile.source
	if not source.Verdict then
		return false
	end
	local cache = CacheOf(gear)
	local key = source.id .. ":" .. profile.key .. ":verdict"
	if cache[key] == nil then
		local ok, verdict = pcall(source.Verdict, source, gear, profile)
		if not ok then
			verdict = false
		end
		cache[key] = verdict
	end
	return cache[key]
end

---------------------------------------------------------------------------
-- The addons
---------------------------------------------------------------------------

-- Poise rates with the scale in use in its own window.
Scores:RegisterSource({
	id = "poise",
	label = "Poise",
	IsInstalled = function()
		return type(Poise) == "table" and type(Poise.Stats) == "table" and type(Poise.Scales) == "table"
	end,
	GetProfiles = function()
		local scale = Poise.ready and Poise.Scales:Active()
		return scale and { { key = tostring(scale.key or scale.name), label = tostring(scale.name or scale.key) } } or {}
	end,
	Score = function(_, gear, _, offHand)
		local info = Poise.Stats:Get(gear.link)
		return info and Poise.Scales:Score(info, offHand and "off" or "main") or nil
	end,
	-- Poise judges weapons as a pair (the percentage is of both hands' score)
	-- and counts the hit cap, set bonuses, moving the main hand's weapon to the
	-- off hand (moved) and a weapon from the bags for the other hand (partner).
	Verdict = function(_, gear)
		if not (Poise.Upgrades and Poise.Upgrades.Check) then
			return false
		end
		local verdict = Poise.Upgrades:Check(gear.link)
		if not verdict then
			return verdict
		end
		local percent = verdict.gain or verdict.change
		if type(percent) ~= "number" then
			return false -- an empty slot, or gear the character can't use
		end
		return {
			percent = percent / 100, hand = verdict.slot,
			moved = verdict.moved or verdict.changeMoved, partner = verdict.partner or verdict.changePartner,
		}
	end,
})

-- Pawn: the scales shown for this character.
Scores:RegisterSource({
	id = "pawn",
	label = "Pawn",
	IsInstalled = function()
		return type(PawnGetItemData) == "function" and type(PawnGetSingleValueFromItem) == "function"
	end,
	GetProfiles = function()
		local profiles = {}
		if not PawnIsReady() then
			return profiles
		end
		for _, scale in ipairs(PawnGetAllScalesEx()) do
			if scale.IsVisible then
				profiles[#profiles + 1] = { key = scale.Name, label = scale.LocalizedName }
			end
		end
		return profiles
	end,
	Score = function(_, gear, profile)
		local item = PawnGetItemData(gear.link)
		if not item then
			return nil
		end
		-- Without enchants, so the gear worn isn't favoured for having one.
		local value, plain = PawnGetSingleValueFromItem(item, profile.key)
		return plain or value
	end,
})

-- Zygor's guide viewer: the build chosen in its gear options.
Scores:RegisterSource({
	id = "zygor",
	label = "Zygor",
	IsInstalled = function()
		return type(ZygorGuidesViewer) == "table" and type(ZygorGuidesViewer.ItemScore) == "table"
	end,
	GetProfiles = function()
		local itemScore = ZygorGuidesViewer.ItemScore
		if not itemScore.active_set or not itemScore.ActiveRuleSet then
			return {}
		end
		return { { key = tostring(itemScore.active_set), label = tostring(itemScore.ActiveRuleSet.specname or "Zygor") } }
	end,
	Score = function(_, gear)
		local score, scored = ZygorGuidesViewer.ItemScore:GetItemScore(gear.link)
		return scored and score or nil
	end,
})

---------------------------------------------------------------------------
-- Choosing one
---------------------------------------------------------------------------

function Scores:Choose(id)
	SR:SetSetting("upgrades.scoreSource", id)
end

-- Several addons and none chosen: ask. Closing the dialog leaves it for the
-- next login.
function Scores:AskIfNeeded()
	local installed = self:GetInstalled()
	if #installed < 2 or self:GetChosen() then
		return
	end
	local options = {}
	for _, source in ipairs(installed) do
		options[#options + 1] = { value = source.id, label = source.label }
	end
	return SR.Widgets.Choose(L.SCORE_SOURCE_PROMPT, options, function(id)
		self:Choose(id)
	end)
end

local ASK_DELAY = 2 -- seconds after the world appears, when the other addons are ready

local function OnEnteringWorld()
	SR:UnregisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	C_Timer.After(ASK_DELAY, function()
		Scores:AskIfNeeded()
	end)
end

function Scores:OnEnable()
	SR:RegisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
	SR:RegisterCallback("SETTING_CHANGED", function(_, path)
		if path == "upgrades.scoreSource" then
			self:Invalidate()
			SR:Fire("UPGRADES_CHANGED")
		end
	end)
end
