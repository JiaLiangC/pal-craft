-- Both explicit cancellation and automatic expiry use the same exit path.
-- Per-recipient visuals also apply to players and wild targets that have
-- no companion event listeners. Never expose their lifetime to combat.
local M = {}

function M.Finish(fx)
    if not fx or fx.IsValid and not fx:IsValid() then return end
    local ok, err = pcall(fx.FinishFX, fx)
    if not ok then
        if fx.Remove then pcall(fx.Remove, fx) end
        print("[Pal-Craft] retire FX: "..tostring(err))
    end
end

local function apply(target, kind, duration)
    if not target or not target.entity or not TheWorld or not TheWorld.ismastersim
        or target.IsValid and not target:IsValid() then return end
    local active = target._pc_status_fx and target._pc_status_fx[kind]
    if active and active:IsValid() then
        if duration > 0 then active:Refresh(duration) else active:Remove() end
        return
    end
    if duration <= 0 or not SpawnPrefab or target.IsAsleep and target:IsAsleep()
        or target.IsInLimbo and target:IsInLimbo()
        or target.components and target.components.health and target.components.health:IsDead() then return end
    local fx = SpawnPrefab("pc_fx_status")
    if not fx then return end
    local ok, attached = pcall(fx.Attach, fx, target, kind, duration)
    if not ok or not attached then
        if not fx.IsValid or fx:IsValid() then fx:Remove() end
        if not ok then error(attached, 0) end
    end
end

function M.Status(target, kind, duration)
    local ok, message = pcall(apply, target, kind, duration)
    if not ok then print("[Pal-Craft] status FX: "..tostring(message)) end
end

return M
