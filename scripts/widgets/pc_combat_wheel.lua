local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local network = require("palcraft/network")
local field = require("palcraft/field_order")
local C = UI.colors
local HOLD_SECONDS = .18
local directions = {
    { "protect", "护主 · 5 格", 0, 88, "guard", "优先拦截近身敌人" },
    { "focus", "集火", 88, 0, "attack", "目标可选，松开请求集火" },
    { "retreat", "全员撤回", 0, -88, "bell", "脱离战斗，避开范围攻击" },
    { "hold", "守点", -88, 0, "hold", "守住按下时的位置" },
}
local strategy_names = { normal = "常规", cautious = "稳妥" }
local failures = {
    INVALID_TARGET = "目标已失效，请重新指向", TARGET = "目标不可攻击或超出伙伴范围",
    INVALID_POINT = "守点无效，请重新指向陆地", POSITION = "守点地面已失效",
    RANGE = "守点超出伙伴范围", NO_FOLLOWERS = "没有可指挥的随行伙伴",
    ROLE = "没有可参战的随行伙伴",
}

local function notice(player, reason)
    if player and player == ThePlayer and player:IsValid() then
        player:PushEvent("pc_event", { owner = player.userid, kind = "combat", text = reason })
    end
end

local function roster(player)
    local controls = player.HUD and player.HUD.controls
    local party = controls and controls.pc_party_hud
    return party and party.roster_revision or 0
end

local function focusProblem(self)
    local target = self.target
    if self.over_ui then return "按下时指向了界面，请重新指向" end
    if not target then return "按下时未选中目标，请重新指向" end
    if self.lost or not target:IsValid() or target.GUID ~= self.target_guid or target:IsInLimbo()
        or target.entity and target.entity.IsVisible and not target.entity:IsVisible() then
        self.lost = true
        return "原目标已离开，请重新指向"
    end
    if target:HasTag("player") then return "不能集火玩家" end
    if target:HasTag("pal_companion") then return "不能集火伙伴" end
    local replica, c = target.replica or {}, target.components or {}
    local health, follower = replica.health or c.health, replica.follower or c.follower
    local leader = follower and (follower.GetLeader and follower:GetLeader() or follower.leader)
    if leader and leader:IsValid() and leader:HasTag("player") then return "不能集火玩家的随从" end
    if health and health.IsDead and health:IsDead() then return "原目标已死亡，请重选" end
    if health and health.IsInvincible and health:IsInvincible() then return "原目标处于无敌状态" end
    if not (health or target:HasTag("_health")) or not (replica.combat or c.combat or target:HasTag("_combat")) then
        return "未识别为战斗目标"
    end
    if self.player:GetDistanceSqToInst(target) > 40^2 then return "目标离你太远" end
end

local function holdProblem(self)
    if self.over_ui or not self.point then return "按下时未选中地面，请重选" end
    local p = self.point
    local x, _, z = self.player.Transform:GetWorldPosition()
    if (p.x-x)^2 + (p.z-z)^2 > 24^2 then return "守点离你太远" end
    if not field.ValidPoint(self.player, p.x, p.z, 8) then return "守点地面无效，请重新指向陆地" end
end

local function direction(x, y)
    local radius = x*x + y*y
    if radius > 200^2 then return nil end
    if radius < 35^2 then return 0 end
    if math.abs(x) > math.abs(y) then return x > 0 and 2 or 4 end
    return y > 0 and 1 or 3
end

local function stick(self)
    -- Read only while the configured key is held. Never bind a pad control
    -- or swallow a native inventory, attack or movement event.
    if not TheInput.ControllerAttached or not TheInput:ControllerAttached()
        or not TheInput.GetAnalogControlValue or not rawget(_G, "CONTROL_PRESET_RSTICK_RIGHT") then return end
    local x = TheInput:GetAnalogControlValue(CONTROL_PRESET_RSTICK_RIGHT) - TheInput:GetAnalogControlValue(CONTROL_PRESET_RSTICK_LEFT)
    local y = TheInput:GetAnalogControlValue(CONTROL_PRESET_RSTICK_UP) - TheInput:GetAnalogControlValue(CONTROL_PRESET_RSTICK_DOWN)
    if x*x + y*y < .25^2 then self.stick_neutral = true end
    if self.stick_neutral and x*x + y*y > .45^2 then return direction(x*90, y*90) end
end

local Wheel = Class(Widget, function(self)
    Widget._ctor(self, "PalCombatWheel")
    self:SetClickable(false)
    self.ring = UI.Image(self, "combat_wheel", 0, 0, 190)
    self.ring:SetTint(.65,.55,.4,.94)
    self.pin = UI.Image(self, "ui_radial_ring", 0, 0, 42)
    self.pin:Hide()
    self.nodes = {}
    for i, entry in ipairs(directions) do
        self.nodes[i] = UI.Medallion(self, entry[5], entry[3], entry[4])
    end
    UI.Seal(self, 0, 0, 66)
    self.center = UI.Label(self, "策略", 18, 0, 0, 62, 30, C.cream_light)
    UI.Card(self, 0, 148, 284, 32, "dark")
    self.lock = UI.Label(self, "", 17, 0, 148, 270, 27, C.cream_light)
    local caption = UI.Card(self, 0, -151, 356, 34, "dark")
    for _, tile in pairs(caption.tiles) do tile:SetTint(1,1,1,.88) end
    self.help = UI.Label(self, "", 16, 0, -151, 344, 29, C.cream_light)
    self.pending = {}
    network.Subscribe(self, function(message)
        local pending = self.pending[message.action]
        if not pending or pending.id ~= message.request_id then return end
        self.pending[message.action] = nil
        if pending.player ~= ThePlayer then return end
        if pending.strategy and message.ok and pending.roster == roster(pending.player) then
            self.strategy = pending.strategy
        end
        if not message.ok then
            local reason = message.message
            notice(pending.player, failures[reason] or type(reason) == "string" and not reason:match("^[A-Z_]+$") and reason
                or "队伍指令未执行，请重新选择")
        end
    end)
    self:Hide()
end)
function Wheel:CanControl()
    local player, screen = ThePlayer, TheFrontEnd:GetActiveScreen()
    return player and player:IsValid() and player.HUD and not player:HasTag("playerghost")
        and screen == player.HUD and (not self.player or player == self.player)
        and (not player.HUD.IsVisible or player.HUD:IsVisible())
        and (not player.HUD.IsCraftingOpen or not player.HUD:IsCraftingOpen())
end
function Wheel:Begin()
    if self.destroyed or self.held_at or not self:CanControl() then return end
    self.player = ThePlayer
    if self.owner_guid ~= self.player.GUID then
        self.owner_guid, self.strategy, self.pending = self.player.GUID, nil, {}
    end
    self.width, self.height = TheSim:GetScreenSize()
    local cursor = TheInput:GetScreenPosition()
    self.origin_x, self.origin_y = cursor.x, cursor.y
    self.over_ui = TheInput.GetHUDEntityUnderMouse and TheInput:GetHUDEntityUnderMouse() ~= nil
    local target = not self.over_ui and TheInput:GetWorldEntityUnderMouse() or nil
    if target and target:IsValid() then
        self.target, self.target_guid = target, target.GUID
        self.target_name = (target.GetDisplayName and target:GetDisplayName() or "目标"):gsub("[%c]", " ")
    end
    local point = not self.over_ui and TheInput:GetWorldPosition()
    if point and point.x and point.z then self.point = { x = point.x, z = point.z } end
    stick(self)
    self.held_at = GetTime()
    self:StartUpdating()
end
function Wheel:Cancel()
    self.held_at, self.opened, self.selection = nil, nil, nil
    self.player, self.point, self.target, self.target_guid, self.target_name = nil, nil, nil, nil, nil
    self.origin_x, self.origin_y, self.over_ui, self.problem = nil, nil, nil, nil
    self.lost, self.stick_neutral = nil, nil
    self.pin:Hide()
    self:Hide()
    self:StopUpdating()
end

function Wheel:Indicate()
    local hold = self.selection == 4
    local reason = focusProblem(self)
    local title = self.target_name and ("集火候选 · " .. self.target_name) or "未锁定集火目标"
    local point
    if hold then
        reason, point, title = holdProblem(self), self.point, "守点 · 按下时的位置"
    elseif not reason then
        point = self.target:GetPosition()
    elseif self.target_name then
        title = (self.lost and "目标失效 · " or "不可集火 · ") .. self.target_name
    end
    if title ~= self.lock_text then
        self.lock_text = title
        UI.SetLabel(self.lock, title, 270)
    end
    self.lock:SetColour(unpack(reason and C.food or C.cream_light))
    if point then
        local sx, sy = TheSim:GetScreenPos(point.x, hold and 0 or point.y or 0, point.z)
        if sx and sy and sx >= 0 and sy >= 0 and sx <= self.width and sy <= self.height then
            self.pin:SetPosition((sx-self.center_x)/self.screen_scale, (sy-self.center_y)/self.screen_scale)
            self.pin:SetTint(unpack(reason and C.red or C.gold))
            self.pin:Show()
        else self.pin:Hide() end
    else self.pin:Hide() end
    self.problem = (hold or self.selection == 2) and reason or nil
end

function Wheel:OnUpdate(dt)
    if not self.held_at or not self:CanControl() then self:Cancel() return end
    local width, height = TheSim:GetScreenSize()
    if width ~= self.width or height ~= self.height or width <= 0 or height <= 0 then self:Cancel() return end
    if not self.opened and GetTime() - self.held_at >= HOLD_SECONDS then
        self.opened = true
        self.screen_scale = math.min(width / 1280, height / 720)
        local scale = self.screen_scale
        self.center_x, self.center_y = math.max(185 * scale, math.min(width - 185 * scale, self.origin_x)),
            math.max(180 * scale, math.min(height - 172 * scale, self.origin_y))
        self:SetPosition((self.center_x - width / 2) / self.screen_scale, (self.center_y - height / 2) / self.screen_scale)
        self:Show()
    end
    if not self.opened then return end
    local position = TheInput:GetScreenPosition()
    -- Layout clamps to screen bounds; the gesture origin never does.
    local x, y = (position.x-self.origin_x)/self.screen_scale, (position.y-self.origin_y)/self.screen_scale
    self.selection = stick(self) or direction(x, y)
    self:Indicate()
    for i, node in ipairs(self.nodes) do node:Highlight(self.selection == i, dt) end
    local revision = roster(self.player)
    if revision ~= self.roster then
        self.roster, self.strategy, self.pending.combat_strategy = revision, nil, nil
    end
    local pending = self.pending.combat_strategy
    if pending and GetTime() - pending.sent > 10 then
        self.pending.combat_strategy, self.strategy, pending = nil, nil, nil
    end
    local center = pending and "待确认" or strategy_names[self.strategy] or "策略"
    if self.center_text ~= center then
        self.center_text = center
        self.center:SetString(center)
    end
    self.next_strategy = self.strategy == "cautious" and "normal" or "cautious"
    local entry = directions[self.selection]
    local help = self.problem or entry and entry[2] .. " · " .. entry[6]
        or self.selection == 0 and (pending and "等待队伍策略确认" or "松开设为" .. strategy_names[self.next_strategy])
        or "松开取消"
    if help ~= self.help_text then
        self.help_text = help
        UI.SetLabel(self.help, help, 344)
    end
end

function Wheel:Send(action, args, reference)
    local ok, id = network.Request(action, {}, args, reference)
    if ok then
        self.pending[action] = { id = id, player = self.player, strategy = args.strategy,
            roster = self.roster, sent = GetTime() }
    else
        notice(self.player, "指令未发出，请重新选择")
    end
end

function Wheel:Release()
    if self.held_at and GetTime() - self.held_at >= HOLD_SECONDS then self:OnUpdate() end
    if self.opened and self:CanControl() then
        if self.problem then
            notice(self.player, self.problem)
        elseif self.selection == 0 then
            if not self.pending.combat_strategy then self:Send("combat_strategy", { strategy = self.next_strategy }) end
        elseif self.selection then
            local order = directions[self.selection][1]
            local args = { order = order }
            local reference
            if order == "focus" then
                args.target_guid = self.target_guid
                reference = { key = "target_guid", entity = self.target }
            elseif order == "hold" then
                args.x, args.z = self.point.x, self.point.z
            end
            self:Send("combat_order", args, reference)
        end
    end
    self:Cancel()
end
function Wheel:UnbindKey()
    self:Cancel()
    for _, name in ipairs({ "down_handler", "up_handler", "cancel_handler" }) do
        if self[name] then self[name]:Remove() self[name] = nil end
    end
end
function Wheel:BindKey(key)
    if self.destroyed then return end
    self:UnbindKey()
    self.key = key
    self.down_handler = TheInput:AddKeyDownHandler(key, function() self:Begin() end)
    self.up_handler = TheInput:AddKeyUpHandler(key, function() self:Release() end)
    self.cancel_handler = TheInput:AddKeyDownHandler(KEY_ESCAPE, function() self:Cancel() end)
end
function Wheel:OnDestroy()
    if self.destroyed then return end
    self.destroyed, self.pending = true, {}
    network.Unsubscribe(self)
    self:UnbindKey()
    if Wheel._base.OnDestroy then Wheel._base.OnDestroy(self) end
end
function Wheel:Kill()
    self:OnDestroy()
    Wheel._base.Kill(self)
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
