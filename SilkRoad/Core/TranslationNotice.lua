--[[ SilkRoad - Core/TranslationNotice.lua
	A login notice for every client that isn't in English: SilkRoad has only been
	tested in English, and feedback on the addon and its translation is welcome.
	"Don't show this again" turns it off for the account.
]]
local _, SR = ...
local L = SR.L

local TranslationNotice = SR:NewComponent("TranslationNotice")

-- Shows it when it's due. onClose() runs once it's closed. Returns the
-- window, or nil when there's nothing to show (onClose doesn't run then).
function TranslationNotice:Show(onClose)
	if SR.locale == "enUS" or SR.DB.global.translationNoticeHidden then
		return nil
	end
	return SR.Widgets.Advice(L.TRANSLATION_NOTICE, function(dontShowAgain)
		if dontShowAgain then
			SR.DB.global.translationNoticeHidden = true
		end
		if onClose then
			C_Timer.After(0, onClose) -- the next notice uses the same window, which is still closing
		end
	end)
end
