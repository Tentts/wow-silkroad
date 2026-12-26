--[[ SilkRoad - UI/Widgets.lua
	Small factories over Blizzard's own templates, so every page looks like
	the rest of the game UI (and picks up UI skins) without repeating setup.
]]
local _, SR = ...
local L = SR.L

local Widgets = {}
SR.Widgets = Widgets

Widgets.GOLD = { 1, 0.82, 0 }

local function PlaySoundKit(name)
	if SOUNDKIT and SOUNDKIT[name] then
		PlaySound(SOUNDKIT[name])
	end
end
Widgets.PlaySoundKit = PlaySoundKit

function Widgets.CreateLabel(parent, text, fontObject, justify)
	local label = parent:CreateFontString(nil, "OVERLAY", fontObject or "GameFontHighlight")
	label:SetJustifyH(justify or "LEFT")
	if text then
		label:SetText(text)
	end
	return label
end

function Widgets.ShowTooltip(owner, title, body)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(title, 1, 1, 1)
	if body then
		GameTooltip:AddLine(body, 1, 0.82, 0, true)
	end
	GameTooltip:Show()
end

-- Shows a title (and optional wrapped body text) when the frame is hovered.
function Widgets.AttachTooltip(frame, title, body)
	frame:HookScript("OnEnter", function(self)
		Widgets.ShowTooltip(self, title, body)
	end)
	frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Gives an InsetFrameTemplate frame one of the auction house's list
-- backgrounds, or the theme's look. role: "sidebar" or "embedded" (UI/Themes.lua).
function Widgets.DressInset(inset, atlas, role)
	local background = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
	background:SetPoint("TOPLEFT", 3, -3)
	background:SetPoint("BOTTOMRIGHT", -3, 3)
	background:SetAtlas(atlas or "auctionhouse-background-index")
	SR.Skin:Add("Box", inset, { background = background, role = role })
end

-- A framed box, like the auction house's lists.
function Widgets.CreateInset(parent, atlas, role)
	local inset = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	Widgets.DressInset(inset, atlas, role)
	return inset
end

-- Gives a ButtonFrameTemplate window the theme's look. hasPortrait: it shows
-- one, in the themes with room for it.
function Widgets.DressWindow(frame, hasPortrait)
	SR.Skin:Add("Window", frame, { portrait = hasPortrait })
end

-- Gold section title followed by a thin rule filling the rest of the row.
-- Anchor it with two points (e.g. TOPLEFT and TOPRIGHT) to set its width.
function Widgets.CreateHeader(parent, text)
	local header = CreateFrame("Frame", nil, parent)
	header:SetHeight(18)

	header.Text = Widgets.CreateLabel(header, text, "GameFontNormal")
	header.Text:SetPoint("LEFT")
	SR.Skin:Add("Title", header.Text)

	header.Rule = header:CreateTexture(nil, "ARTWORK")
	SR.Skin:Color(header.Rule, "rule")
	header.Rule:SetHeight(1)
	header.Rule:SetPoint("LEFT", header.Text, "RIGHT", 8, 0)
	header.Rule:SetPoint("RIGHT")
	return header
end

function Widgets.CreateButton(parent, text, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 120, 22)
	button:SetText(text)
	if onClick then
		button:SetScript("OnClick", onClick)
	end
	SR.Skin:Add("Button", button)
	return button
end

-- getter() returns the current state; setter(checked) stores a new one.
function Widgets.CreateCheckbox(parent, label, tooltip, getter, setter)
	local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	check:SetSize(26, 26)
	check.Text:SetFontObject("GameFontHighlight")
	check.Text:SetText(label)
	check:SetScript("OnClick", function(self)
		local checked = self:GetChecked() and true or false
		PlaySoundKit(checked and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
		setter(checked)
	end)
	if tooltip then
		Widgets.AttachTooltip(check, label, tooltip)
	end
	function check:Refresh()
		self:SetChecked(getter() and true or false)
	end
	check:Refresh()
	SR.Skin:Add("Checkbox", check)
	return check
end

-- A labelled slider with stepper arrows. formatter(value) renders the value text.
function Widgets.CreateSlider(parent, label, minValue, maxValue, step, getter, setter, formatter)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(340, 46)

	holder.Label = Widgets.CreateLabel(holder, label, "GameFontHighlight")
	holder.Label:SetPoint("TOPLEFT")

	local slider = CreateFrame("Frame", nil, holder, "MinimalSliderWithSteppersTemplate")
	slider:SetPoint("TOPLEFT", holder.Label, "BOTTOMLEFT", 0, -6)
	slider:SetSize(250, 20)
	holder.Slider = slider

	local steps = math.floor((maxValue - minValue) / step + 0.5)
	local formatters = {
		[MinimalSliderWithSteppersMixin.Label.Right] = formatter or tostring,
	}
	slider:Init(getter(), minValue, maxValue, steps, formatters)
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		setter(value)
	end, holder)

	function holder:Refresh()
		self.Slider:SetValue(getter())
	end
	return holder
end

-- options = { { value = ..., label = "..." }, ... }; disabled = true greys one
-- out and tooltip says why.
function Widgets.CreateDropdown(parent, width, options, getter, setter)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(width or 180)
	dropdown.options = options
	dropdown:SetupMenu(function(_, rootDescription)
		local list = type(dropdown.options) == "function" and dropdown.options() or dropdown.options
		for _, option in ipairs(list) do
			local radio = rootDescription:CreateRadio(option.label, function()
				return getter() == option.value
			end, function()
				setter(option.value)
			end)
			if option.disabled then
				radio:SetEnabled(false)
				radio:SetTooltip(function(tooltip)
					tooltip:SetText(option.label, 1, 1, 1)
					tooltip:AddLine(option.tooltip, 1, 0.82, 0, true)
				end)
			end
		end
	end)
	function dropdown:Refresh()
		self:GenerateMenu()
	end
	SR.Skin:Add("Dropdown", dropdown)
	return dropdown
end

-- A dropdown of checkboxes. options() as for CreateDropdown; getter(value) and
-- setter(value, checked) for each; describe(count, total) is the button's text.
function Widgets.CreateMultiDropdown(parent, width, options, getter, setter, describe)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(width or 180)
	dropdown:SetSelectionText(function()
		local list = options()
		local count = 0
		for _, option in ipairs(list) do
			count = count + (getter(option.value) and 1 or 0)
		end
		return describe(count, #list)
	end)
	dropdown:SetupMenu(function(_, rootDescription)
		for _, option in ipairs(options()) do
			rootDescription:CreateCheckbox(option.label, function()
				return getter(option.value) and true or false
			end, function()
				setter(option.value, not getter(option.value))
			end)
		end
	end)
	function dropdown:Refresh()
		self:GenerateMenu()
	end
	SR.Skin:Add("Dropdown", dropdown)
	return dropdown
end

-- onChanged(text) runs whenever the text changes, including the clear button.
function Widgets.CreateSearchBox(parent, width, onChanged)
	local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	box:SetSize(width or 200, 20)
	box:SetAutoFocus(false)
	box:HookScript("OnTextChanged", function(self)
		onChanged(self:GetText() or "")
	end)
	SR.Skin:Add("EditBox", box)
	return box
end

-- A single-line input box. onSubmit(text) runs on Enter.
function Widgets.CreateInput(parent, width, onSubmit)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width or 200, 20)
	box:SetAutoFocus(false)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
		onSubmit(self:GetText() or "")
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	SR.Skin:Add("EditBox", box)
	return box
end

-- Stat tile: small gold caption, big value, grey detail line.
function Widgets.CreateStatCard(parent, title)
	local card = Widgets.CreateInset(parent)
	card:SetHeight(74)

	card.Title = Widgets.CreateLabel(card, title, "GameFontNormalSmall")
	card.Title:SetPoint("TOPLEFT", 12, -10)
	SR.Skin:Add("Title", card.Title)

	card.Value = Widgets.CreateLabel(card, "--", "GameFontHighlightLarge")
	card.Value:SetPoint("TOPLEFT", card.Title, "BOTTOMLEFT", 0, -6)

	card.Detail = Widgets.CreateLabel(card, "", "GameFontDisableSmall")
	card.Detail:SetPoint("BOTTOMLEFT", 12, 10)
	card.Detail:SetPoint("BOTTOMRIGHT", -10, 10)
	card.Detail:SetWordWrap(false)

	function card:SetData(value, detail)
		self.Value:SetText(value)
		self.Detail:SetText(detail or "")
	end
	return card
end

-- Centered icon + title + explanation, used when a list has nothing to show.
function Widgets.CreateEmptyState(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(440, 140)

	frame.Icon = frame:CreateTexture(nil, "ARTWORK")
	frame.Icon:SetSize(40, 40)
	frame.Icon:SetPoint("TOP")
	frame.Icon:SetDesaturated(true)
	frame.Icon:SetAlpha(0.7)

	frame.Title = Widgets.CreateLabel(frame, "", "GameFontNormalLarge", "CENTER")
	frame.Title:SetPoint("TOP", frame.Icon, "BOTTOM", 0, -10)

	frame.Body = Widgets.CreateLabel(frame, "", "GameFontDisable", "CENTER")
	frame.Body:SetPoint("TOP", frame.Title, "BOTTOM", 0, -8)
	frame.Body:SetWidth(420)
	frame.Body:SetSpacing(2)

	function frame:SetContent(icon, title, body)
		self.Icon:SetTexture(icon or SR.icon)
		self.Title:SetText(title or "")
		self.Body:SetText(body or "")
	end
	frame:SetContent(nil, L["Nothing here yet"], "")
	return frame
end

-- A row of flat tabs. tabs = { { id = "...", label = "..." }, ... };
-- onSelect(id) runs when one is clicked. bar:Select(id) selects without a click.
function Widgets.CreateTabBar(parent, tabs, onSelect)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(26)

	local rule = bar:CreateTexture(nil, "ARTWORK")
	SR.Skin:Color(rule, "divider")
	rule:SetHeight(1)
	rule:SetPoint("BOTTOMLEFT")
	rule:SetPoint("BOTTOMRIGHT")

	bar.buttons = {}
	local previous
	for _, tab in ipairs(tabs) do
		local button = CreateFrame("Button", nil, bar)
		button.id = tab.id
		button.Text = Widgets.CreateLabel(button, tab.label, "GameFontNormal", "CENTER")
		button.Text:SetPoint("CENTER", 0, 1)
		button:SetSize(button.Text:GetStringWidth() + 28, 26)

		local highlight = button:CreateTexture(nil, "HIGHLIGHT")
		highlight:SetAllPoints()
		SR.Skin:Color(highlight, "tabHover")

		button.Underline = button:CreateTexture(nil, "OVERLAY")
		SR.Skin:Color(button.Underline, "accent")
		button.Underline:SetHeight(2)
		button.Underline:SetPoint("BOTTOMLEFT")
		button.Underline:SetPoint("BOTTOMRIGHT")
		button.Underline:Hide()

		if previous then
			button:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 4, 0)
		else
			button:SetPoint("BOTTOMLEFT")
		end
		button:SetScript("OnClick", function()
			Widgets.PlaySoundKit("IG_MAINMENU_OPTION")
			bar:Select(tab.id)
			onSelect(tab.id)
		end)
		bar.buttons[#bar.buttons + 1] = button
		previous = button
	end

	function bar:Select(id)
		for _, button in ipairs(self.buttons) do
			local selected = button.id == id
			button.Underline:SetShown(selected)
			button.Text:SetFontObject(selected and "GameFontHighlight" or "GameFontNormal")
		end
	end
	return bar
end

-- "Are you sure?" dialog. onAccept runs when the player confirms.
local CONFIRM_DIALOG = "SILKROAD_CONFIRM"

function Widgets.Confirm(text, onAccept)
	if not StaticPopupDialogs[CONFIRM_DIALOG] then
		StaticPopupDialogs[CONFIRM_DIALOG] = {
			text = "%s",
			button1 = YES,
			button2 = NO,
			OnAccept = function(_, data)
				data()
			end,
			showAlert = true,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
		}
	end
	StaticPopup_Show(CONFIRM_DIALOG, text, nil, onAccept)
end

-- A dialog asking for a line of text (a name, an amount). onAccept(text)
-- runs on OK or Enter; numeric = true only accepts digits.
local PROMPT_DIALOG = "SILKROAD_PROMPT"

function Widgets.Prompt(text, default, onAccept, numeric)
	if not StaticPopupDialogs[PROMPT_DIALOG] then
		local function Accept(dialog, data)
			local box = dialog:GetEditBox()
			data.onAccept(box and box:GetText() or "")
		end
		StaticPopupDialogs[PROMPT_DIALOG] = {
			text = "%s",
			button1 = OKAY,
			button2 = CANCEL,
			hasEditBox = true,
			OnShow = function(dialog, data)
				local box = dialog:GetEditBox()
				box:SetNumeric(data.numeric and true or false)
				box:SetText(data.default or "")
				box:HighlightText()
			end,
			OnAccept = Accept,
			EditBoxOnEnterPressed = function(box, data)
				local dialog = box:GetParent()
				Accept(dialog, data)
				dialog:Hide()
			end,
			EditBoxOnEscapePressed = function(box)
				box:GetParent():Hide()
			end,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
		}
	end
	StaticPopup_Show(PROMPT_DIALOG, text, nil, { default = default and tostring(default) or "", onAccept = onAccept, numeric = numeric })
end

-- A message with an OK button.
local NOTICE_DIALOG = "SILKROAD_NOTICE"

function Widgets.Notice(text)
	if not StaticPopupDialogs[NOTICE_DIALOG] then
		StaticPopupDialogs[NOTICE_DIALOG] = {
			text = "%s",
			button1 = OKAY,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
		}
	end
	StaticPopup_Show(NOTICE_DIALOG, text)
end

-- A message with an Okay button and a "Don't show this again" checkbox, for
-- advice shown at login. onClose(dontShowAgain) runs however it's closed
-- (Okay, the close button or Escape). One at a time: a new one replaces it.
local ADVICE_FRAME = "SilkRoadAdviceFrame"
local ADVICE_WIDTH = 420
local adviceFrame

local function CreateAdviceFrame()
	local frame = CreateFrame("Frame", ADVICE_FRAME, UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(frame)
	frame:SetTitle("SilkRoad")
	frame:SetWidth(ADVICE_WIDTH)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	tinsert(UISpecialFrames, ADVICE_FRAME)
	frame.Inset:Hide()
	Widgets.DressWindow(frame)

	frame.Text = Widgets.CreateLabel(frame, "", "GameFontHighlight")
	frame.Text:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -36)
	frame.Text:SetWidth(ADVICE_WIDTH - 36)
	frame.Text:SetSpacing(2)

	frame.DontShow = Widgets.CreateCheckbox(frame, L["Don't show this again"], nil,
		function() return frame.dontShowAgain end,
		function(checked) frame.dontShowAgain = checked end)
	frame.DontShow:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 12)

	frame.Okay = Widgets.CreateButton(frame, OKAY, 100, function()
		frame:Hide()
	end)
	frame.Okay:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 14)

	frame:SetScript("OnHide", function(self)
		local onClose = self.onClose
		self.onClose = nil
		if onClose then
			onClose(self.dontShowAgain and true or false)
		end
	end)
	return frame
end

function Widgets.Advice(text, onClose)
	adviceFrame = adviceFrame or CreateAdviceFrame()
	local frame = adviceFrame
	frame.onClose = nil
	frame:Hide()
	frame.Text:SetText(text)
	frame.dontShowAgain = false
	frame.DontShow:Refresh()
	frame:SetHeight(frame.Text:GetStringHeight() + 96)
	frame.onClose = onClose
	frame:Show()
	return frame
end

-- A question with a button for each answer. options = { { value, label }, ... };
-- onPick(value) runs when one is clicked; closing the window picks nothing.
local CHOICE_FRAME = "SilkRoadChoiceFrame"
local CHOICE_WIDTH = 360
local CHOICE_BUTTON_HEIGHT = 24
local choiceFrame

local function CreateChoiceFrame()
	local frame = CreateFrame("Frame", CHOICE_FRAME, UIParent, "ButtonFrameTemplate")
	ButtonFrameTemplate_HidePortrait(frame)
	frame:SetTitle("SilkRoad")
	frame:SetWidth(CHOICE_WIDTH)
	frame:SetPoint("TOP", UIParent, "CENTER", 0, -10) -- under the login advice
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	tinsert(UISpecialFrames, CHOICE_FRAME)
	frame.Inset:Hide()
	Widgets.DressWindow(frame)

	frame.Text = Widgets.CreateLabel(frame, "", "GameFontHighlight")
	frame.Text:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -36)
	frame.Text:SetWidth(CHOICE_WIDTH - 36)
	frame.Text:SetSpacing(2)
	frame.buttons = {}
	return frame
end

function Widgets.Choose(text, options, onPick)
	choiceFrame = choiceFrame or CreateChoiceFrame()
	local frame = choiceFrame
	frame.Text:SetText(text)
	for index, option in ipairs(options) do
		local button = frame.buttons[index]
		if not button then
			button = Widgets.CreateButton(frame, "", CHOICE_WIDTH - 80)
			button:SetPoint("TOP", frame.Text, "BOTTOM", 0, -14 - (index - 1) * CHOICE_BUTTON_HEIGHT)
			frame.buttons[index] = button
		end
		button:SetText(option.label)
		button:SetScript("OnClick", function()
			frame:Hide()
			onPick(option.value)
		end)
		button:Show()
	end
	for index = #options + 1, #frame.buttons do
		frame.buttons[index]:Hide()
	end
	frame:SetHeight(frame.Text:GetStringHeight() + #options * CHOICE_BUTTON_HEIGHT + 68)
	frame:Show()
	return frame
end
