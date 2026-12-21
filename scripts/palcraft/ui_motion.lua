local M = {}

function M.Ease(t) return t*t*(3-2*t) end
function M.Lerp(a, b, t) return a+(b-a)*t end

function M.Cancel(target, settle)
    local driver = target and target.pc_motion
    if not driver then return end
    if not driver.inst:IsValid() then target.pc_motion = nil return end
    local apply = driver.apply
    driver.apply, driver.done = nil, nil
    driver:StopUpdating()
    if settle and apply and target.inst:IsValid() then apply(1) end
end

function M.CancelTree(target, settle)
    if not target then return end
    M.Cancel(target, settle)
    for child in pairs(target.children or {}) do M.CancelTree(child, settle) end
end

local function bind(target)
    local Widget = require("widgets/widget")
    local driver = target.pc_motion
    if driver and driver.inst:IsValid() then return driver end
    driver = target:AddChild(Widget("PalUIMotion"))
    target.pc_motion = driver
    driver:SetClickable(false)
    -- A child update driver cannot be stopped by ImageButton's release handler.
    function driver:OnUpdate(dt)
        if not target.inst:IsValid() or not target:IsVisible() then M.Cancel(target, true) return end
        if not self.apply then self:StopUpdating() return end
        self.elapsed = math.min(self.duration, self.elapsed+math.max(0, dt or 0))
        local t = self.elapsed/self.duration
        local done = t >= 1 and self.done or nil
        self.apply(t)
        if t >= 1 then
            M.Cancel(target)
            if done then done() end
        end
    end
    if not target.pc_motion_bound then
        target.pc_motion_bound = true
        local hide, kill = target.OnHide, target.Kill
        function target:OnHide(...)
            M.CancelTree(self, true)
            if hide then return hide(self, ...) end
        end
        function target:Kill(...)
            M.CancelTree(self)
            return kill(self, ...)
        end
    end
    return driver
end

function M.Tween(target, duration, apply, done)
    M.Cancel(target)
    if not target.inst:IsValid() then return end
    local driver = bind(target)
    driver.elapsed, driver.duration = 0, math.max(.001, duration)
    driver.apply, driver.done = apply, done
    apply(0)
    driver:StartUpdating()
end

function M.Open(target)
    M.Tween(target, .18, function(t)
        local eased = M.Ease(t)
        target:SetScale(M.Lerp(.95, 1, eased))
        target:SetPosition(0, M.Lerp(-10, 0, eased)+math.sin(math.pi*t)*2)
    end)
end

function M.Close(target, done)
    local scale, position = target:GetScale(), target:GetPosition()
    M.Tween(target, .09, function(t)
        local eased = M.Ease(t)
        target:SetScale(M.Lerp(scale.x, .97, eased))
        target:SetPosition(position.x, M.Lerp(position.y, 6, eased))
        target:SetFadeAlpha(1-eased)
    end, done)
end

function M.Content(target)
    local x = target.pc_content_active and target:GetPosition().x or 10
    local alpha = target.pc_content_active and target.pc_content_alpha or .45
    M.Cancel(target)
    target.pc_content_active = true
    M.Tween(target, .11, function(t)
        local eased = M.Ease(t)
        target:SetPosition(x*(1-eased), 0)
        target.pc_content_alpha = M.Lerp(alpha, 1, eased)
        target:SetFadeAlpha(target.pc_content_alpha)
        if t >= 1 then target.pc_content_active = nil end
    end)
end

function M.Button(button, release)
    local visual = button.pc_visual
    local focused = button.pc_focus and button.pc_enabled
    local scale = button.pc_pressed and .965 or focused and 1.03 or 1
    local y = button.pc_pressed and -1 or focused and 2 or 0
    if button.pc_motion_scale == scale and button.pc_motion_y == y and not release then return end
    button.pc_motion_scale, button.pc_motion_y = scale, y
    local from, position = visual:GetScale().x, visual:GetPosition()
    M.Tween(visual, button.pc_pressed and .05 or .08, function(t)
        local eased = M.Ease(t)
        visual:SetScale(M.Lerp(from, scale, eased)+(release and .035*math.sin(math.pi*t) or 0))
        visual:SetPosition(0, M.Lerp(position.y, y, eased))
    end)
end

return M
