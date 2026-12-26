--[[ SilkRoad - UI/AuctionFrames.lua
	The pieces of SilkRoad's tabs in the auction house, laid out like
	Blizzard's: a top bar where the search bar sits, then framed boxes from
	there down to the money bar.

	A tab covers everything between the title and the money bar. Without its
	own background, the boxes and lines of the Blizzard tab seen before (and
	a UI skin's dividers) show through.
]]
local _, SR = ...

local AuctionFrames = {}
SR.AuctionFrames = AuctionFrames

-- Offsets inside a tab's panel.
AuctionFrames.TOOLBAR_LEFT = 58 -- clear of the window's portrait
AuctionFrames.TOOLBAR_Y = -14
AuctionFrames.CONTENT_TOP = -51 -- where Blizzard's lists start

local WINDOW_BACKGROUND = "Interface\\FrameGeneral\\UI-Background-Rock"

function AuctionFrames.CreateTabPanel(name)
	local panel = CreateFrame("Frame", name, AuctionHouseFrame)
	panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -22)
	panel:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 29)

	local background = panel:CreateTexture(nil, "BACKGROUND")
	background:SetTexture(WINDOW_BACKGROUND, "REPEAT", "REPEAT")
	background:SetHorizTile(true)
	background:SetVertTile(true)
	background:SetAllPoints()
	panel.Background = background

	SR.Skin:Add("Panel", panel, { background = background })
	return panel
end

-- The tab button under the window, once LibAHTab has made it. It keeps the look
-- of Blizzard's own tabs beside it, not the theme's.
function AuctionFrames.SkinTab(LibAHTab, tabID, panel)
	local button = LibAHTab:GetButton(tabID)
	SR.Skin:WithEllesmere(function(skin)
		skin.Tab(button)
		if skin.SetTabSelection then
			-- The auction house keeps no tab state the skin could read.
			skin.SetTabSelection(button, panel:IsShown())
			panel:HookScript("OnShow", function() skin.SetTabSelection(button, true) end)
			panel:HookScript("OnHide", function() skin.SetTabSelection(button, false) end)
		end
	end)
end
