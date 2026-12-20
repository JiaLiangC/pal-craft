-- Short physical lunges; the stategraph still owns timing, hits and damage.
local M = {}
local profiles = {
    sig_cleave = { speed = 6.5, duration = .18 },
    sig_pounce = { speed = 11.0, duration = .22 },
    sig_charge = { speed = 9.5, duration = .24 },
}
local stop_events = { "newstate", "onremove", "death", "attacked", "gotosleep", "entitysleep", "freeze" }
local pathcaps = { ignorewalls = false, ignorecreep = true, allowocean = false }
local TICK = FRAMES or 1/30

local function valid(inst)
    return inst and (not inst.IsValid or inst:IsValid()) and inst.Transform
end

local function available(inst)
    if not valid(inst) then return false end
    local components = inst.components or {}
    return not (inst.IsInLimbo and inst:IsInLimbo())
        and not (inst.IsAsleep and inst:IsAsleep())
        and not (components.health and components.health:IsDead())
        and not (components.sleeper and components.sleeper:IsAsleep())
        and not (components.freezable and components.freezable:IsFrozen())
end

local function bounded(value, default, low, high)
    value = tonumber(value)
    if not value or value ~= value then return default end
    return math.max(low, math.min(high, value))
end

local function radius(inst)
    return bounded(inst.GetPhysicsRadius and inst:GetPhysicsRadius(0)
        or (inst.Physics and inst.Physics.GetRadius and inst.Physics:GetRadius()), .3, 0, 3)
end

-- Keep native collisions enabled. Check the full body corridor, not just its end.
local function clearPath(x, y, z, dx, dz, distance, bodyradius)
    local map = TheWorld and TheWorld.Map
    local pathfinder = TheWorld and TheWorld.Pathfinder
    if not map or not map.IsPassableAtPoint or not pathfinder or not pathfinder.IsClear then return false end
    for _, side in ipairs({ -bodyradius, 0, bodyradius }) do
        local sx, sz = x - dz * side, z + dx * side
        local ex, ez = sx + dx * distance, sz + dz * distance
        if not pathfinder:IsClear(sx, y, sz, ex, y, ez, pathcaps) then return false end
        local samples = math.max(1, math.ceil(distance / .2))
        for i = 0, samples do
            local step = distance * i / samples
            local px, pz = sx + dx * step, sz + dz * step
            if not map:IsPassableAtPoint(px, y, pz)
                or (map.IsOceanAtPoint and map:IsOceanAtPoint(px, y, pz)) then return false end
        end
    end
    return true
end

function M.Stop(inst)
    if not inst then return false end
    local active = inst._pc_motion_dash
    inst._pc_motion_dash = nil
    if active then
        for _, task in ipairs(active.tasks) do task:Cancel() end
        for _, event in ipairs(stop_events) do inst:RemoveEventCallback(event, active.stop) end
        inst:RemoveEventCallback("pal_motion_cue", active.cue)
    end
    local physics = inst.Physics
    if physics then
        if physics.ClearMotorVelOverride then physics:ClearMotorVelOverride() end
        -- ClearMotorVelOverride alone does not clear a regular SetMotorVel.
        if physics.SetMotorVel then physics:SetMotorVel(0, 0, 0) end
        if physics.Stop then physics:Stop() end
    end
    local locomotor = inst.components and inst.components.locomotor
    if locomotor and locomotor.StopMoving then locomotor:StopMoving() end
    return active ~= nil
end

function M.Begin(inst, clip, target, opts)
    if not inst then return false end
    if inst._pc_motion_dash then M.Stop(inst) end
    local profile = profiles[clip]
    if not profile or not TheWorld or not TheWorld.ismastersim or not available(inst)
        or not available(target) or not inst.Physics or not inst.Physics.SetMotorVel
        or not inst.DoTaskInTime or not inst.DoPeriodicTask then return false end
    if inst.AnimState and inst.AnimState.IsCurrentAnimation and not inst.AnimState:IsCurrentAnimation(clip) then
        return false
    end
    opts = opts or {}
    local x, y, z = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local dx, dz = tx - x, tz - z
    local distance = math.sqrt(dx*dx + dz*dz)
    local bodyradius = radius(inst)
    local stopdistance = math.max(bounded(opts.stop_distance, 1, 1, 3), bodyradius + radius(target) + .15)
    if distance <= stopdistance then return false end
    dx, dz = dx/distance, dz/distance
    local duration = bounded(opts.duration, profile.duration, .08, profile.duration)
    -- Reserve one simulation tick of travel for timer quantisation.
    local travel = math.min(distance - stopdistance, bounded(opts.max_distance, 2.3, .1, 2.3))
    local speed = math.min(bounded(opts.speed, profile.speed, .1, profile.speed), travel / (duration + TICK))
    travel = speed * (duration + TICK)
    if travel < .08 or not clearPath(x, y, z, dx, dz, travel, bodyradius + .08) then return false end
    local rotation = math.deg(math.atan2(-dz, dx))
    local locomotor = inst.components and inst.components.locomotor
    if locomotor and locomotor.StopMoving then locomotor:StopMoving() end
    inst.Transform:SetRotation(rotation)

    local active = { tasks = {}, started = GetTime(), statemem = inst.sg and inst.sg.statemem }
    active.stop = function(_, data)
        -- DST emits the entering state's newstate after its onenter callback.
        if data and data.statename and inst.sg and inst.sg.statemem == active.statemem then return end
        M.Stop(inst)
    end
    active.cue = function(_, cue)
        if cue and (cue.id == "impact" or cue.id == "recover") then M.Stop(inst) end
    end
    inst._pc_motion_dash = active
    for _, event in ipairs(stop_events) do inst:ListenForEvent(event, active.stop) end
    inst:ListenForEvent("pal_motion_cue", active.cue)
    inst.Physics:SetMotorVel(speed, 0, 0)

    local skill = opts.skill and require("palcraft/pal_skills").Skills[opts.skill]
    local element = opts.faction or opts.element or (skill and (skill.faction or (skill.heal and "heal") or skill.element))
        or (inst._pc_appearance and inst._pc_appearance.faction)
    local facings = opts.facings
    if not facings and inst.pal_species then
        local motion = require("palcraft/motion_catalog")[inst.pal_species.id]
        facings = motion and motion.facings
    end
    local function ghost()
        if inst._pc_motion_dash ~= active or not available(inst) or not SpawnPrefab
            or not Prefabs or not Prefabs.pc_fx_afterimage then return end
        local fx = SpawnPrefab("pc_fx_afterimage")
        if fx and (not fx.ConfigureGhost or not fx:ConfigureGhost(inst,
            { clip = clip, element = element, facings = facings or 2, owner = inst })) then fx:Remove() end
    end
    for _, delay in ipairs({ .02, .09, .16 }) do
        if delay < duration then active.tasks[#active.tasks + 1] = inst:DoTaskInTime(delay, ghost) end
    end
    active.tasks[#active.tasks + 1] = inst:DoTaskInTime(duration, active.stop)
    active.tasks[#active.tasks + 1] = inst:DoPeriodicTask(TICK, function()
        if inst._pc_motion_dash ~= active then return end
        if not available(inst) or not available(target) then M.Stop(inst) return end
        local px, py, pz = inst.Transform:GetWorldPosition()
        local qx, _, qz = target.Transform:GetWorldPosition()
        local moved = math.sqrt((px-x)^2 + (pz-z)^2)
        local remaining = travel - moved
        local turn = (inst.Transform:GetRotation() - rotation + 180) % 360 - 180
        if GetTime() - active.started >= duration or remaining <= .03 or math.abs(turn) > 10
            or (qx-px)^2 + (qz-pz)^2 <= stopdistance^2
            or not clearPath(px, py, pz, dx, dz, math.min(remaining, speed * TICK + .12), bodyradius + .08) then
            M.Stop(inst)
        end
    end)
    return true
end

return M
