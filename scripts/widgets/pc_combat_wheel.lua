local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local C = UI.colors
local HOLD_SECONDS = .18
local directions = {
    { "protect", "护主 · 5 格", 0, 88, "guard", "优先拦截近身敌人" },
    { "focus", "集火", 88, 0, "attack", "集中攻击指向的目标" },
    { "retreat", "全员撤回", 0, -88, "bell", "脱离战斗，避开范围攻击" },
    { "hold", "守点", -88, 0, "workpost", "驻守指向的位置" },
}
local Wheel = Class(Widget, function(self)
    Widget._ctor(self, "PalCombatWheel")
    self:SetClickable(false)
    self.ring = UI.Image(self, "combat_wheel", 0, 0, 190)
    self.ring:SetTint(.65,.55,.4,.94)
    self.nodes = {}
    for i, entry in ipairs(directions) do
        local brightness = entry[1] == "hold" and 1.5 or 1
        self.nodes[i] = UI.Medallion(self, entry[5], entry[3], entry[4], nil, nil, brightness)
    end
    UI.Seal(self, 0, 0, 66)
    self.center = UI.Label(self, "常规", 19, 0, 0, 62, 30, C.cream_light)
    local caption = UI.Card(self, 0, -151, 332, 34, "dark")
    for _, tile in pairs(caption.tiles) do tile:SetTint(1,1,1,.88) end
    self.help = UI.Label(self, "", 16, 0, -151, 320, 29, C.cream_light, {font=HEADERFONT})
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
function Wheel:OnUpdate(dt)
    if not self:CanControl() then self:Cancel() return end
    if not self.opened and self.held_at and GetTime() - self.held_at >= HOLD_SECONDS then
        self.opened = true
        local width, height = TheSim:GetScreenSize()
        local pos = TheInput:GetScreenPosition()
        self.screen_scale = math.min(width / 1280, height / 720)
        local scale = self.screen_scale
        self.center_x, self.center_y = math.max(172 * scale, math.min(width - 172 * scale, pos.x)),
            math.max(180 * scale, math.min(height - 172 * scale, pos.y))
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
    for i, node in ipairs(self.nodes) do node:Highlight(self.selection == i, dt) end
    local entry = directions[self.selection]
    self.help:SetString(entry and entry[2] .. " · " .. entry[6] or self.selection == 0 and "松开切换策略" or "松开取消")
end
function Wheel:Release()
    if self.held_at and GetTime() - self.held_at >= HOLD_SECONDS then self:OnUpdate() end
    if self.opened and self:CanControl() then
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
