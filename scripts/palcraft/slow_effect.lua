-- Existing consumers read a single projection even while sources hand off.
local visuals = require("palcraft/fx_lifecycle")
local sources = require("palcraft/effect_sources")

local function clear(target)
    target._pal_slow_until = nil
    if target._pal_combat_buffs then target._pal_combat_buffs.pal_slow = nil end
    local move = target.components and target.components.locomotor
    if move and move.RemoveExternalSpeedMultiplier then move:RemoveExternalSpeedMultiplier(target, "pal_slow") end
    if not target._pc_slows then visuals.Status(target, "slow", 0) end
end

local function changed(target, group, previous)
    local factor, last, revision = group.value, group.expires, group.revision
    target._pal_slow_until = last
    target._pal_combat_buffs = target._pal_combat_buffs or {}
    target._pal_combat_buffs.pal_slow = { slow = factor, until_time = last }
    if previous ~= factor then
        target.components.locomotor:SetExternalSpeedMultiplier(target, "pal_slow", factor)
    end
    -- A modifier or status callback can synchronously cleanse or reapply.
    if target._pc_slows ~= group or group.revision ~= revision then return end
    local remaining = last - GetTime()
    if group.fx_until ~= last then
        group.fx_until = last
        visuals.Status(target, "slow", remaining)
    end
    if target.PushEvent and target._pc_slows == group and group.revision == revision then
        target:PushEvent("pal_combat_buff", { id = "pal_slow", duration = remaining, effect = {slow = factor} })
    end
end

return sources.New({
    field = "_pc_slows",
    combine = math.min,
    eligible = function(target)
        local c = target.components
        return c and c.locomotor and (not target.IsValid or target:IsValid())
            and not (target.IsInLimbo and target:IsInLimbo()) and not (c.health and c.health:IsDead())
    end,
    accepts = function(factor) return type(factor) == "number" and factor >= 0 and factor < 1 end,
    changed = changed,
    removed = clear,
})
