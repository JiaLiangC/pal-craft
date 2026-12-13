local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Picker = Class(Screen, function(self, submit)
    Screen._ctor(self, "PalCraftFieldPicker")
    self.submit, self.radius, self.marks = submit, 4, {}
    local root = self:AddChild(Widget("FieldRadius"))
    root:SetHAnchor(ANCHOR_MIDDLE)
    root:SetVAnchor(ANCHOR_TOP)
    root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    UI.Image(root, "panel", 0, -74, 630, 86)
    self.title = UI.Label(root, "", 22, 0, -58, 580, 31, UI.colors.gold)
    UI.Label(root, "滚轮调范围    左键确认    右键取消", 18, 0, -89, 540)
    for i = 1, 33 do
        local marker = SpawnPrefab("reticule")
        if marker then
            local s = i == 1 and .48 or .13
            marker.Transform:SetScale(s, s, s)
            self.marks[#self.marks+1] = marker
        end
    end
end)
function Picker:OnUpdate()
    if not ThePlayer then return end
    local point = TheInput:GetWorldPosition()
    if not point then return end
    local valid = require("palcraft/field_order").ValidPoint(ThePlayer, point.x, point.z, self.radius)
    if self.x == point.x and self.z == point.z and self.shown_radius == self.radius and self.valid == valid then return end
    self.x, self.z, self.shown_radius, self.valid = point.x, point.z, self.radius, valid
    self.title:SetString(valid and ("临时作业  ·  半径 " .. self.radius .. " 格") or "中心请选在离你 6 格内的陆地")
    for i, mark in ipairs(self.marks) do
        local r, a = i == 1 and 0 or self.radius * 4, (i-2) * math.pi / 16
        mark.Transform:SetPosition(self.x + r*math.cos(a), 0, self.z + r*math.sin(a))
        mark.AnimState:SetMultColour(unpack(valid and UI.colors.teal or UI.colors.red))
    end
end
function Picker:OnControl(control, down)
    if control == CONTROL_ZOOM_IN or control == CONTROL_ZOOM_OUT then
        if down then self.radius = math.min(8, math.max(2, self.radius + (control == CONTROL_ZOOM_IN and 2 or -2))) end
        return true
    elseif control == CONTROL_SECONDARY or control == CONTROL_CANCEL or control == CONTROL_PAUSE then
        if not down then TheFrontEnd:PopScreen(self) end
        return true
    elseif control == CONTROL_PRIMARY or control == CONTROL_ACCEPT then
        if down then self.armed = true
        elseif self.armed and self.valid then
            self.submit(self.x, self.z, self.radius)
            TheFrontEnd:PopScreen(self)
        end
        return true
    end
    return Picker._base.OnControl(self, control, down)
end
function Picker:OnDestroy()
    for _, mark in ipairs(self.marks) do if mark:IsValid() then mark:Remove() end end
    Picker._base.OnDestroy(self)
end
return Picker
