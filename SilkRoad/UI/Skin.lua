--[[ SilkRoad - UI/Skin.lua
	Takes on the look of an installed UI skin, so SilkRoad's frames inside
	Blizzard's windows don't stand out. Only EllesmereUI, through its public
	skinning API (SKINNING_API.md in the addon); without it, or with its
	third-party skinning turned off, nothing here runs.

	SR.Skin:Apply(function(S) ... end) runs with EllesmereUI's facade, now or
	as soon as it hands it over.
]]
local _, SR = ...

local Skin = SR:NewComponent("Skin")
Skin.pending = {}

function Skin:OnEnable()
	if EllesmereUI and EllesmereUI.RegisterSkin then
		EllesmereUI.RegisterSkin("SilkRoad", function(facade)
			self:Receive(facade)
		end)
	end
end

function Skin:Receive(facade)
	self.facade = facade
	local pending = self.pending
	self.pending = {}
	for _, apply in ipairs(pending) do
		apply(facade)
	end
end

function Skin:Apply(apply)
	if self.facade then
		apply(self.facade)
	else
		self.pending[#self.pending + 1] = apply
	end
end

-- kind: "Button", "EditBox", "Dropdown", "Checkbox" or "ScrollBar".
function Skin:Widgets(kind, ...)
	local widgets = { ... }
	self:Apply(function(facade)
		for _, widget in ipairs(widgets) do
			facade[kind](widget)
		end
	end)
end
