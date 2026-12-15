local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Orders = Class(Screen, function(self, data)
    Screen._ctor(self, "PalCraftQuickOrders")
    self.root = self:AddChild(Widget("FieldCommands"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    self.menu = self.root:AddChild(require("widgets/pc_radial_menu")(data, nil, function() TheFrontEnd:PopScreen(self) end))
    local position = TheInput:GetScreenPosition()
    local width, height = TheSim:GetScreenSize()
    local scale = math.min(width / 1280, height / 720)
    local x = math.max(180 * scale, math.min(width - 180 * scale, position.x))
    local y = math.max(285 * scale, math.min(height - 150 * scale, position.y))
    self.root:SetPosition((x - width / 2) / scale, (y - height / 2) / scale)
    self.default_focus = self.menu.buttons[1]
end)
function Orders:OnControl(control, down)
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        if not self.menu:Back() then TheFrontEnd:PopScreen(self) end
        return true
    end
    return Orders._base.OnControl(self, control, down)
end
return Orders
