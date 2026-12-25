--[[ SilkRoad - Game/ForeverIncome.lua
	The part of the SR.Game adapter (see Game/Forever.lua) that watches the
	character's gold and loot in World of Warcraft: Forever.

	SR.Game.GetMoney()                     the character's gold, in copper, or nil while unknown
	SR.Game.GetServerTime()                seconds, from the server's clock (never the PC's)
	SR.Game.GetServerDay()                 number of the server's current day (its midnight cuts days)
	SR.Game.FormatDay(day)                 that day as a short date, the way the client writes dates
	SR.Game.GetCharacterKey()              unique key, name of the character
	SR.Game.GetZoneName()                  the zone the character is in
	SR.Game.IsAFK()                        true / false, nil when the game keeps it from addons
	SR.Game.WatchWorld(onEnter, onLeave)   onEnter("login" | "reload" | "zone"), onLeave() before a
	                                       logout or a /reload (the game doesn't say which)
	SR.Game.WatchAFK(onChange)             onChange() when the player goes away or comes back
	SR.Game.WatchMoney(onChange, onHint)   onChange() when the gold changed; onHint(source, amount,
	                                       sign, seconds) says what a change is about: amount (signed)
	                                       when known, else only its sign; good for that many seconds
	SR.Game.GetMoneyContext(amount)        what a change is about from the windows open, or nil
	SR.Game.GetGainSource()                what gold just gained is about, from signs seen before or
	                                       after it (coins in a loot window, system messages), or nil
	SR.Game.WatchLoot(handlers)            handlers.OnLoot({ itemID, count, source, variant }) for each
	                                       item looted, handlers.OnDisenchant() as one starts
	SR.Game.SetLootWatching(enabled)       the loot events are only listened to while enabled

	PLAYER_MONEY says the gold changed, not by how much or why, and in which
	order it comes with the event that explains it isn't documented. So this
	file only reports hints; Core/Income.lua matches them.

	The game hides some values from addons ("secret values") in some
	situations: chat text, spells and AFK can be. Readable() turns those into
	nil, and every reader copes with nil.
]]
local _, SR = ...
if SR.flavor ~= "forever" then
	return
end

local Game = SR.Game

local function Readable(value)
	if issecretvalue(value) then
		return nil
	end
	return value
end

---------------------------------------------------------------------------
-- Clock, character, zone
---------------------------------------------------------------------------

local SECONDS_PER_DAY = 86400

function Game.GetMoney()
	return Readable(GetMoney())
end

function Game.GetServerTime()
	return GetServerTime()
end

-- GetServerTimeLocal is the server's clock already moved to its own time
-- zone, so its days start at the server's midnight.
function Game.GetServerDay()
	return math.floor(C_DateAndTime.GetServerTimeLocal() / SECONDS_PER_DAY)
end

function Game.FormatDay(day)
	local info = date("!*t", day * SECONDS_PER_DAY)
	return FormatShortDate(info.day, info.month, info.year)
end

function Game.GetCharacterKey()
	return Readable(UnitGUID("player")), Readable((UnitName("player")))
end

function Game.GetZoneName()
	local zone = Readable(GetRealZoneText())
	return zone ~= "" and zone or nil
end

function Game.IsAFK()
	local afk = UnitIsAFK("player")
	if issecretvalue(afk) then
		return nil
	end
	return afk and true or false
end

function Game.WatchWorld(onEnter, onLeave)
	SR:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReloadingUi)
		onEnter(isInitialLogin and "login" or isReloadingUi and "reload" or "zone")
	end)
	SR:RegisterEvent("PLAYER_LOGOUT", onLeave)
end

function Game.WatchAFK(onChange)
	SR:RegisterEvent("PLAYER_FLAGS_CHANGED", function(_, unit)
		if Readable(unit) == "player" then
			onChange()
		end
	end)
end

---------------------------------------------------------------------------
-- Reading the client's messages, in its own language
---------------------------------------------------------------------------

-- "You receive loot: %sx%d" -> "^You receive loot: (.-)x(%d+)%.?$"
local function MessagePattern(format)
	local pattern = format:gsub("%%%d%$", "%%"):gsub("%.$", "")
	pattern = pattern:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
	pattern = pattern:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
	return "^" .. pattern .. "%.?$"
end

-- "3 Silver, 20 Copper" -> 320, or nil.
local function ParseMoney(text)
	local total
	for format, worth in pairs({ [GOLD_AMOUNT] = 10000, [SILVER_AMOUNT] = 100, [COPPER_AMOUNT] = 1 }) do
		local number = text:match((format:gsub("%%d", "([%%d%.,]+)")))
		number = number and tonumber((number:gsub("[%.,]", "")))
		if number then
			total = (total or 0) + number * worth
		end
	end
	return total
end

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------

local MESSAGE_SECONDS = 2  -- a message and the gold it's about arrive together
local ACTION_SECONDS = 10  -- the player's action, then the server's answer
local WINDOW_GRACE = 2     -- the gold can change just after the window closes
local EVIDENCE_SECONDS = 3 -- coins seen in a loot window, then the gold
local MAIL_MEMORY = 20     -- mails taken lately, for addons that empty the mailbox

-- What a change of gold is about while a window is open. gains = false: such
-- a window only takes gold, so gold gained is something else.
local WINDOWS = {
	{ source = "trade", show = "TRADE_SHOW", close = "TRADE_CLOSED" },
	{ source = "vendor", show = "MERCHANT_SHOW", close = "MERCHANT_CLOSED" },
	{ source = "auction", show = "AUCTION_HOUSE_SHOW", close = "AUCTION_HOUSE_CLOSED" },
	{ source = "mail", show = "MAIL_SHOW", close = "MAIL_CLOSED" },
	{ source = "trainer", show = "TRAINER_SHOW", close = "TRAINER_CLOSED", gains = false },
	{ source = "travel", show = "TAXIMAP_OPENED", close = "TAXIMAP_CLOSED", gains = false },
}

-- Mail with gold in it, seen lately: { amount, source, seen }.
local mails = {}

local AUCTION_SUBJECTS = {
	"AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT",
	"AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT",
}
local auctionPatterns

-- Auction money comes by mail: sales carry an invoice, refunds only their
-- subject. Players can answer a player's mail, never the auction house's.
local function ReadMail(index)
	local _, _, _, subject, money, cod, _, _, _, _, _, canReply = GetInboxHeaderInfo(index)
	subject = Readable(subject)
	local source = "mail"
	if GetInboxInvoiceInfo(index) then
		source = "auction"
	elseif subject and not canReply then
		if not auctionPatterns then
			auctionPatterns = {}
			for _, name in ipairs(AUCTION_SUBJECTS) do
				auctionPatterns[#auctionPatterns + 1] = MessagePattern(_G[name])
			end
		end
		for _, pattern in ipairs(auctionPatterns) do
			if subject:find(pattern) then
				source = "auction"
				break
			end
		end
	end
	return Readable(money) or 0, Readable(cod) or 0, source
end

local function RememberMails()
	local now = GetTime()
	for i = #mails, 1, -1 do
		mails[i].current = nil -- still in the mailbox: worked out again below
		if now - mails[i].seen > MAIL_MEMORY then
			table.remove(mails, i)
		end
	end
	for index = 1, GetInboxNumItems() do
		local money, _, source = ReadMail(index)
		if money > 0 then
			local known
			for _, mail in ipairs(mails) do
				if not mail.current and mail.amount == money and mail.source == source then
					known = mail
					break
				end
			end
			if not known then
				known = { amount = money, source = source }
				mails[#mails + 1] = known
			end
			known.seen, known.current = now, true
		end
	end
end

-- Whose gold this is, when an addon took it without the functions hooked
-- below: the mail with that amount, or what every mail with gold is about.
local function MailSource(amount)
	local all
	for _, mail in ipairs(mails) do
		if mail.amount == amount then
			return mail.source
		end
		all = (all == nil or all == mail.source) and mail.source or false
	end
	return all or nil
end

local function IsWindowOpen(window)
	return window.open or (window.closedAt and GetTime() - window.closedAt <= WINDOW_GRACE)
end

function Game.GetMoneyContext(amount)
	-- The one open, else the one closed last.
	local recent
	for _, window in ipairs(WINDOWS) do
		if IsWindowOpen(window) and (amount < 0 or window.gains ~= false) then
			if window.open then
				recent = window
				break
			elseif not recent or window.closedAt > recent.closedAt then
				recent = window
			end
		end
	end
	if recent and recent.source == "mail" and amount > 0 then
		return MailSource(amount)
	end
	return recent and recent.source or nil
end

-- Signs of gold gained that no exact hint explained: coins in a loot window,
-- or "Received %s.", the system message for containers and some quests. They
-- can come after the gold does, so ask once the change has settled.
local lootMoney = {} -- open: a loot window with coins is; at: when one was last seen
local receivedAt, questTurnedInAt

local function Recent(at)
	return at and GetTime() - at <= EVIDENCE_SECONDS
end

function Game.GetGainSource()
	if lootMoney.open or Recent(lootMoney.at) then
		return "loot"
	elseif Recent(receivedAt) then
		return Recent(questTurnedInAt) and "quest" or "loot"
	end
	return nil
end

local function ReadLootMoney()
	for slot = 1, GetNumLootItems() do
		if GetLootSlotType(slot) == Enum.LootSlotType.Money then
			lootMoney.open, lootMoney.at = true, GetTime()
			return
		end
	end
end

function Game.WatchMoney(onChange, onHint)
	local repairCost = 0
	local merchant = WINDOWS[2]

	for _, window in ipairs(WINDOWS) do
		SR:RegisterEvent(window.show, function()
			window.open = true
		end)
		SR:RegisterEvent(window.close, function()
			if window.open then
				window.open, window.closedAt = false, GetTime()
			end
		end)
	end

	-- No window outlives a loading screen, even if its closing went unseen.
	SR:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		lootMoney.open = false
		for _, window in ipairs(WINDOWS) do
			window.open, window.closedAt = false, nil
		end
	end)

	SR:RegisterEvent("PLAYER_MONEY", function()
		if merchant.open and InRepairMode() then
			onHint("repair", nil, -1, MESSAGE_SECONDS) -- one piece, with the repair cursor
		end
		onChange()
	end)

	-- Quests give the exact amount.
	SR:RegisterEvent("QUEST_TURNED_IN", function(_, _, _, money)
		questTurnedInAt = GetTime()
		money = Readable(money)
		if money and money > 0 then
			onHint("quest", money, 1, MESSAGE_SECONDS)
		end
	end)

	-- What the messages below don't say, or not in time.
	SR:RegisterEvent("LOOT_READY", ReadLootMoney)
	SR:RegisterEvent("LOOT_OPENED", ReadLootMoney)
	SR:RegisterEvent("LOOT_CLOSED", function()
		if lootMoney.open then
			lootMoney.open, lootMoney.at = false, GetTime()
		end
	end)
	local receivedPattern
	SR:RegisterEvent("CHAT_MSG_SYSTEM", function(_, text)
		text = Readable(text)
		receivedPattern = receivedPattern or MessagePattern(ERR_QUEST_REWARD_MONEY_S)
		local amount = text and text:match(receivedPattern)
		if amount and ParseMoney(amount) then
			receivedAt = GetTime()
		end
	end)

	-- Gold looted, or the player's share of it.
	local patterns
	SR:RegisterEvent("CHAT_MSG_MONEY", function(_, text)
		text = Readable(text)
		if not text then
			onHint("loot", nil, 1, MESSAGE_SECONDS)
			return
		end
		if not patterns then
			patterns = {}
			for _, name in ipairs({ "YOU_LOOT_MONEY_GUILD", "YOU_LOOT_MONEY_MOD", "YOU_LOOT_MONEY",
				"LOOT_MONEY_SPLIT_GUILD", "LOOT_MONEY_SPLIT_MOD", "LOOT_MONEY_SPLIT" }) do
				-- A bonus comes on top of the amount written first.
				patterns[#patterns + 1] = { pattern = MessagePattern(_G[name]), inexact = name:find("MOD") ~= nil }
			end
		end
		for _, entry in ipairs(patterns) do
			local amount = text:match(entry.pattern)
			if amount then
				onHint("loot", not entry.inexact and ParseMoney(amount) or nil, 1, MESSAGE_SECONDS)
				return
			end
		end
	end)

	-- Mail
	SR:RegisterEvent("MAIL_SHOW", RememberMails)
	SR:RegisterEvent("MAIL_INBOX_UPDATE", RememberMails)
	local function OnTakeMoney(index)
		local money, _, source = ReadMail(index)
		if money > 0 then
			onHint(source, money, 1, ACTION_SECONDS)
		end
	end
	local function OnTakeItem(index)
		local _, cod = ReadMail(index)
		if cod > 0 then
			onHint("mail", -cod, -1, ACTION_SECONDS) -- cash on delivery
		end
	end
	hooksecurefunc("TakeInboxMoney", OnTakeMoney)
	hooksecurefunc("TakeInboxItem", OnTakeItem)
	hooksecurefunc("AutoLootMailItem", function(index)
		OnTakeMoney(index)
		OnTakeItem(index)
	end)

	-- Repairing everything
	local function ReadRepairCost()
		local cost = Readable(GetRepairAllCost())
		if cost and cost > 0 then
			repairCost = cost
		end
	end
	SR:RegisterEvent("MERCHANT_SHOW", function()
		repairCost = 0
		ReadRepairCost()
	end)
	hooksecurefunc("RepairAllItems", function(guildFunds)
		ReadRepairCost()
		if repairCost > 0 and not guildFunds then
			onHint("repair", -repairCost, -1, ACTION_SECONDS)
			repairCost = 0
		end
	end)
end

---------------------------------------------------------------------------
-- Loot
---------------------------------------------------------------------------

local SPELL_SECONDS = 3   -- a gathering spell ends, then its loot window opens
local WINDOW_SECONDS = 5  -- loot messages can come after the window closed
local PUSH_SECONDS = 3    -- a quest's items and its completion, in either order

-- The ranks of the spells whose loot is worth telling apart.
local SPELLS = {
	mining = { 2575, 2576, 3564, 10248 },
	herbalism = { 2366, 2368, 3570, 11993 },
	skinning = { 8613, 8617, 8618, 10768 },
	disenchant = { 13262 },
}
local spellKinds -- [spellID] = "mining", ... and [spell name] = "mining", ...

local function SpellKind(spellID)
	spellID = Readable(spellID)
	if not spellID then
		return nil
	end
	if not spellKinds then
		spellKinds = {}
		for kind, spells in pairs(SPELLS) do
			for _, id in ipairs(spells) do
				spellKinds[id] = kind
			end
			local name = C_Spell.GetSpellName(spells[1])
			if name then
				spellKinds[name] = kind
			end
		end
	end
	local kind = spellKinds[spellID]
	if kind == nil then
		local name = Readable(C_Spell.GetSpellName(spellID)) -- ranks this list doesn't have
		kind = name and spellKinds[name] or false
		spellKinds[spellID] = kind
	end
	return kind or nil
end

local gathered -- [itemID] = "mining" or "herbalism", what nodes give

local function GatheredKind(itemID)
	if not gathered then
		gathered = {}
		local data = SR.GatheringData
		for kind, nodes in pairs(data and data.nodes or {}) do
			for _, node in ipairs(nodes) do
				for _, yieldID in ipairs(data.yields[node[1]] or {}) do
					gathered[yieldID] = gathered[yieldID] or kind
				end
			end
		end
	end
	return gathered[itemID]
end

local lootFrame, lootHandlers
local spell          -- { kind, at }: the last gathering spell, until its loot shows
local window         -- the open loot window: { guid, kind, items = { [slot] = item } }
local lastWindow     -- the one closed last, with closedAt
local pushed = {}    -- items received outside a loot window, until a quest explains them
local questAt        -- when a quest was last turned in
local hiddenAt       -- when a loot message couldn't be read

local function RecentSpell()
	return spell and GetTime() - spell.at <= SPELL_SECONDS and spell.kind or nil
end

-- What the loot window's contents come from. kind: from the last spell.
local function SlotSource(guid, kind, itemID)
	local from = guid and guid:match("^(%a+)%-")
	if kind then
		return kind
	elseif from == "GameObject" then
		return GatheredKind(itemID) or "container"
	elseif from == "Creature" or from == "Vehicle" then
		return "creature"
	elseif from == "Item" then
		return "container"
	end
	return GatheredKind(itemID) or "other"
end

local function ReadLootWindow()
	local firstGUID = Readable((GetLootSourceInfo(1)))
	if not window or window.guid ~= firstGUID then
		window = { guid = firstGUID, items = {}, kind = IsFishingLoot() and "fishing" or RecentSpell() }
		spell = nil -- the next window isn't this spell's
	end
	for slot = 1, GetNumLootItems() do
		if GetLootSlotType(slot) == Enum.LootSlotType.Item then
			local link = Readable(GetLootSlotLink(slot))
			local itemID = link and tonumber(link:match("item:(%d+)"))
			local count = Readable((select(3, GetLootSlotInfo(slot))))
			if itemID then
				window.items[slot] = {
					itemID = itemID, link = link, count = math.max(1, count or 1),
					source = SlotSource(Readable((GetLootSourceInfo(slot))), window.kind, itemID),
				}
			end
		end
	end
end

local function Report(itemID, link, count, source)
	lootHandlers.OnLoot({ itemID = itemID, count = count, source = source, variant = Game.GetVariant(itemID, link) })
end

local function SourceOf(itemID)
	local from = window or (lastWindow and GetTime() - lastWindow.closedAt <= WINDOW_SECONDS and lastWindow)
	if not from then
		return "other" -- a group roll won, for example
	end
	for _, item in pairs(from.items) do
		if item.itemID == itemID then
			return item.source
		end
	end
	return from.kind or "other"
end

local function IsShopping()
	for _, entry in ipairs(WINDOWS) do
		if entry.open then
			return true
		end
	end
	return false
end

local function ReportPushed()
	for _, item in ipairs(pushed) do
		if GetTime() - item.at <= PUSH_SECONDS then
			Report(item.itemID, item.link, item.count, "quest")
		end
	end
	pushed = {}
end

-- "You receive item": quest rewards, but also items bought, mailed or
-- handed over by a quest giver, which aren't loot.
local function OnPushed(itemID, link, count)
	if IsShopping() then
		return
	end
	local kind = RecentSpell()
	if kind then
		Report(itemID, link, count, kind)
	elseif questAt and GetTime() - questAt <= PUSH_SECONDS then
		Report(itemID, link, count, "quest")
	else
		pushed[#pushed + 1] = { itemID = itemID, link = link, count = count, at = GetTime() }
	end
end

local messagePatterns

local function OnLootMessage(text)
	text = Readable(text)
	if not text then
		hiddenAt = GetTime()
		return
	end
	if not messagePatterns then
		messagePatterns = {}
		-- With an amount first: the plain ones match those messages too.
		for _, name in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
			"LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF" }) do
			messagePatterns[#messagePatterns + 1] = { pattern = MessagePattern(_G[name]), pushed = name:find("PUSHED") ~= nil }
		end
	end
	for _, entry in ipairs(messagePatterns) do
		local link, count = text:match(entry.pattern)
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if itemID then
			count = tonumber(count) or 1
			if entry.pushed then
				OnPushed(itemID, link, count)
			else
				Report(itemID, link, count, SourceOf(itemID))
			end
			return
		end
	end
end

-- Loot messages say what the player got. When one can't be read, the slot
-- that empties says it instead.
local function OnSlotCleared(slot)
	local item = window and window.items[slot]
	if not item then
		return
	end
	local clearedAt = GetTime()
	C_Timer.After(1, function()
		if hiddenAt and math.abs(hiddenAt - clearedAt) <= 1 and lootFrame.watching then
			Report(item.itemID, item.link, item.count, item.source)
		end
	end)
end

local LOOT_EVENTS = {
	LOOT_READY = ReadLootWindow,
	LOOT_OPENED = ReadLootWindow,
	LOOT_SLOT_CLEARED = OnSlotCleared,
	LOOT_CLOSED = function()
		if window then
			window.closedAt = GetTime()
			lastWindow, window = window, nil
		end
	end,
	CHAT_MSG_LOOT = OnLootMessage,
	QUEST_TURNED_IN = function()
		questAt = GetTime()
		ReportPushed()
	end,
}
-- Only the player's own spells: these fire for everyone nearby otherwise.
local SPELL_EVENTS = {
	UNIT_SPELLCAST_SENT = function(_, _, _, spellID)
		if SpellKind(spellID) == "disenchant" then
			lootHandlers.OnDisenchant()
		end
	end,
	UNIT_SPELLCAST_SUCCEEDED = function(_, _, spellID)
		local kind = SpellKind(spellID)
		if kind then
			spell = { kind = kind, at = GetTime() }
		end
	end,
}

function Game.WatchLoot(handlers)
	lootHandlers = handlers
	lootFrame = CreateFrame("Frame")
	lootFrame:SetScript("OnEvent", function(_, event, ...)
		(LOOT_EVENTS[event] or SPELL_EVENTS[event])(...)
	end)
end

function Game.SetLootWatching(enabled)
	enabled = enabled and true or false
	if (lootFrame.watching or false) == enabled then
		return
	end
	lootFrame.watching = enabled
	spell, window, lastWindow, questAt, hiddenAt, pushed = nil, nil, nil, nil, nil, {}
	for event in pairs(LOOT_EVENTS) do
		if enabled then
			lootFrame:RegisterEvent(event)
		else
			lootFrame:UnregisterEvent(event)
		end
	end
	for event in pairs(SPELL_EVENTS) do
		if enabled then
			lootFrame:RegisterUnitEvent(event, "player")
		else
			lootFrame:UnregisterEvent(event)
		end
	end
end
