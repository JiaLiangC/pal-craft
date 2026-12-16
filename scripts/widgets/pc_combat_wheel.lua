local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local C = UI.colors
local directions = {
    { "protect", "护主 · 5 格", 0, 105 }, { "focus", "集火目标", 105, 0 },
    { "retreat", "全员撤回", 0, -105 }, { "hold", "守点", -105, 0 },
}
local Wheel = Class(Widget, function(self)
    Widget._ctor(self, "PalCombatWheel")
    self:SetClickable(false)
    self.ring = UI.Image(self, "combat_wheel", 0, 0, 155)
    self.labels = {}
    for i, entry in ipairs(directions) do
        UI.Card(self, entry[3], entry[4], 105, 36, "strip")
        self.labels[i] = UI.Label(self, entry[2], 17, entry[3], entry[4], 97, 29)
    end
    UI.Card(self, 0, 0, 88, 36, "active")
    self.center = UI.Label(self, "常规", 19, 0, 0, 90, 36, C.teal)
    UI.Card(self, 0, -151, 293, 36, "strip")
    self.help = UI.Label(self, "松开按键下令 · 中央切策略", 16, 0, -151, 275, 29, C.muted)
    self.strategy = "normal"
    self:Hide()
end)
function Wheel:CanControl()
    local player, screen = ThePlayer, TheFrontEnd:GetActiveScreen()
    return player and player:IsValid() and player.HUD and not player:HasTag("playerghost")
        and screen == player.HUD
end
function Wheel:Begin()
    if self.held_at or not self:CanControl() then return end
    self.held_at = GetTime()
    self:StartUpdating()
end
function Wheel:Cancel()
    self.held_at, self.opened, self.selection = nil, nil, nil
    self:Hide()
    self:StopUpdating()
end
function Wheel:OnUpdate()
    if not self:CanControl() then self:Cancel() return end
    if not self.opened and self.held_at and GetTime() - self.held_at >= 1 then
        self.opened = true
        local width, height = TheSim:GetScreenSize()
        local pos = TheInput:GetScreenPosition()
        self.screen_scale = math.min(width / 1280, height / 720)
        local scale = self.screen_scale
        self.center_x, self.center_y = math.max(160 * scale, math.min(width - 160 * scale, pos.x)),
            math.max(180 * scale, math.min(height - 160 * scale, pos.y))
        self:SetPosition((self.center_x - width / 2) / self.screen_scale, (self.center_y - height / 2) / self.screen_scale)
        self:Show()
    end
    if not self.opened then return end
    local position = TheInput:GetScreenPosition()
    local x, y = (position.x - self.center_x) / self.screen_scale, (position.y - self.center_y) / self.screen_scale
    if x * x + y * y > 200 ^ 2 then self.selection = nil
    elseif x * x + y * y < 35 ^ 2 then self.selection = 0
    elseif math.abs(x) > math.abs(y) then self.selection = x > 0 and 2 or 4
    else self.selection = y > 0 and 1 or 3 end
    for i, label in ipairs(self.labels) do label:SetColour(unpack(self.selection == i and C.red or C.cream)) end
    self.center:SetColour(unpack(self.selection == 0 and C.red or C.teal))
end
function Wheel:Release()
    if self.opened and self:CanControl() then
        self:OnUpdate()
        if self.selection == 0 then
            self.strategy = self.strategy == "normal" and "cautious" or "normal"
            self.center:SetString(self.strategy == "normal" and "常规" or "稳妥")
            network.Request("combat_strategy", {}, { strategy = self.strategy })
        elseif self.selection then
            local order = directions[self.selection][1]
            local args = { order = order }
            local reference
            if order == "focus" then
                local target = TheInput:GetWorldEntityUnderMouse()
                target = target or ThePlayer.replica.combat and ThePlayer.replica.combat:GetTarget()
                if target and target:IsValid() and not target:HasTag("player") and not target:HasTag("pal_companion") then
                    args.target_guid = target.GUID
                    reference = { key = "target_guid", entity = target }
                end
            elseif order == "hold" then
                local position = TheInput:GetWorldPosition()
                if position then args.x, args.z = position.x, position.z end
            end
            network.Request("combat_order", {}, args, reference)
        end
    end
    self:Cancel()
end
function Wheel:BindKey(key)
    if self.down_handler then self.down_handler:Remove() end
    if self.up_handler then self.up_handler:Remove() end
    if self.cancel_handler then self.cancel_handler:Remove() end
    self.key = key
    self.down_handler = TheInput:AddKeyDownHandler(key, function() self:Begin() end)
    self.up_handler = TheInput:AddKeyUpHandler(key, function() self:Release() end)
    self.cancel_handler = TheInput:AddKeyDownHandler(KEY_ESCAPE, function() self:Cancel() end)
end
function Wheel:OnDestroy()
    self:Cancel()
    if self.down_handler then self.down_handler:Remove() end
    if self.up_handler then self.up_handler:Remove() end
    if self.cancel_handler then self.cancel_handler:Remove() end
    Wheel._base.OnDestroy(self)
end
function Wheel.Install(controls, env)
    if controls.pc_combat_wheel then return controls.pc_combat_wheel end
    local wheel = controls:AddChild(Wheel())
    wheel:SetHAnchor(ANCHOR_MIDDLE)
    wheel:SetVAnchor(ANCHOR_MIDDLE)
    wheel:SetScaleMode(SCALEMODE_PROPORTIONAL)
    local key = env.GetModConfigData("combat_wheel_key") or KEY_V
    if type(key) == "string" then key = env.GLOBAL[key] or env.GLOBAL["KEY_" .. string.upper(key)] or KEY_V end
    wheel:BindKey(key)
    controls.pc_combat_wheel = wheel
    return wheel
end
return Wheel
