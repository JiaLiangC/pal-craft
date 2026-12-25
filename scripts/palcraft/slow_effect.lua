-- One movement modifier per target. Each caster/skill owns only its own expiry.
local visuals = require("palcraft/fx_lifecycle")
local M = {}
local EPSILON = 1e-8

local function cancel(group)
    group.wakeup = nil
    if group.task then group.task:Cancel() group.task = nil end
end

function M.Clear(target)
    local group = target._pc_slows
    if group then
        cancel(group)
        if group.exit then
            target:RemoveEventCallback("death", group.exit)
            target:RemoveEventCallback("enterlimbo", group.exit)
            target:RemoveEventCallback("onremove", group.exit)
        end
    end
    target._pc_slows, target._pal_slow_until = nil, nil
    if target._pal_combat_buffs then target._pal_combat_buffs.pal_slow = nil end
    local move = target.components and target.components.locomotor
    if move and move.RemoveExternalSpeedMultiplier then move:RemoveExternalSpeedMultiplier(target, "pal_slow") end
    visuals.Status(target, "slow", 0)
end

local function refresh(target, group)
    local now = GetTime()
    local factor, first, last = 1, math.huge, 0
    for i = #group, 1, -1 do
        local entry = group[i]
        if entry.expires <= now + EPSILON then
            table.remove(group, i)
        else
            factor = math.min(factor, entry.factor)
            first = math.min(first, entry.expires)
            last = math.max(last, entry.expires)
        end
    end
    local move = target.components and target.components.locomotor
    if not move or #group == 0 then return M.Clear(target) end

    -- Wake once for the earliest deadline. Group identity also protects a
    -- reapplication after a cleanse at exactly the same timestamp.
    if group.wakeup ~= first then
        cancel(group)
        group.wakeup = first
        group.task = target:DoTaskInTime(first - now, function()
            if target._pc_slows ~= group or group.wakeup ~= first then return end
            group.task, group.wakeup = nil, nil
            refresh(target, group)
        end)
    end

    -- Existing HUD, shatter and supply readers see uninterrupted coverage.
    local previous = group.factor
    local changed = target._pal_slow_until ~= last
    group.factor, target._pal_slow_until = factor, last
    target._pal_combat_buffs = target._pal_combat_buffs or {}
    target._pal_combat_buffs.pal_slow = { slow = factor, until_time = last }
    if previous ~= factor then move:SetExternalSpeedMultiplier(target, "pal_slow", factor) end
    if changed then visuals.Status(target, "slow", last - now) end
    if target.PushEvent and (changed or previous ~= factor) then
        target:PushEvent("pal_combat_buff", { id = "pal_slow", duration = last - now, effect = {slow = factor} })
    end
end

function M.Apply(target, caster, skill, factor, duration)
    if not (factor >= 0 and factor < 1 and duration > 0) then return end
    local group = target._pc_slows
    if not group then
        group = {}
        target._pc_slows = group
        if target.ListenForEvent and target.RemoveEventCallback then
            group.exit = function()
                if target._pc_slows == group then M.Clear(target) end
            end
            target:ListenForEvent("death", group.exit)
            target:ListenForEvent("enterlimbo", group.exit)
            target:ListenForEvent("onremove", group.exit)
        end
    end
    local source = caster.GUID or caster
    local row
    for _, item in ipairs(group) do
        if item.source == source and item.skill == skill then row = item break end
    end
    if not row then
        row = { source = source, skill = skill }
        group[#group+1] = row
    end
    row.factor, row.expires = factor, GetTime() + duration
    refresh(target, group)
end

return M
