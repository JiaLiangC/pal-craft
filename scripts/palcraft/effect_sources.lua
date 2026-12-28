-- One finite-duration group per target and effect. Each (caster, skill)
-- refreshes only its own contribution. Presentation and modifiers are adapters.
local M = {}
local exits = { "death", "enterlimbo", "onremove" }
local EPSILON = 1e-8
local function nowTime() return GetTime and GetTime() or 0 end

local function watch(inst, finish)
    if not inst.ListenForEvent or not inst.RemoveEventCallback then return end
    local listeners = {}
    for _, event in ipairs(exits) do
        local reason = event
        local function exit() finish(reason) end
        listeners[event] = exit
        inst:ListenForEvent(event,exit)
    end
    return function()
        for event, fn in pairs(listeners) do inst:RemoveEventCallback(event,fn) end
    end
end

local function cancel(group)
    local task = group.task
    group.task, group.wakeup = nil, nil
    group.generation = (group.generation or 0)+1
    if task then task:Cancel() end
end

local function sourceID(caster)
    return type(caster) == "table" and caster.GUID or caster
end

local function find(group, caster, skill)
    local source = sourceID(caster)
    for i, row in ipairs(group) do
        if row.source == source and row.skill == skill then return i end
    end
end

function M.New(spec)
    local field = assert(spec.field)
    local api = {}

    local function clear(target, group, reason)
        if not group or target[field] ~= group then return false end
        target[field] = nil
        cancel(group)
        if group.unwatch then group.unwatch() end
        if not target[field] then spec.removed(target,reason) end
        return true
    end

    -- Read-only aggregation does not run cleanup or reschedule the target.
    local function aggregate(group, now, prune)
        local value, first, last
        for i = #group, 1, -1 do
            local row = group[i]
            if row.expires <= now + EPSILON then
                if prune then table.remove(group,i) end
            else
                if value == nil then value = row.value else value = spec.combine(value,row.value) end
                first = math.min(first or row.expires,row.expires)
                last = math.max(last or row.expires,row.expires)
            end
        end
        return value, last, first
    end

    local function refresh(target, group, reason)
        if target[field] ~= group then return end
        if not spec.eligible(target) then return clear(target,group,"invalid") end
        local now = GetTime()
        local value, last, first = aggregate(group,now,true)
        if not first then return clear(target,group,reason) end

        -- The offline simulator queues callbacks but returns no task handle.
        -- A fresh generation also rejects an old callback with the same deadline.
        if group.wakeup ~= first then
            cancel(group)
            group.wakeup = first
            local generation = group.generation
            group.task = target:DoTaskInTime(first-now,function()
                if target[field] ~= group or group.generation ~= generation then return end
                group.task, group.wakeup = nil, nil
                refresh(target,group,"expired")
            end)
        end
        if value ~= group.value or last ~= group.expires then
            local previous, expiry = group.value, group.expires
            group.value, group.expires, group.revision = value, last, group.revision+1
            spec.changed(target,group,previous,expiry)
        end
    end

    function api.Apply(target, caster, skill, value, duration)
        if not (target and caster and type(duration) == "number" and duration > 0 and duration < math.huge
            and spec.accepts(value) and spec.eligible(target)) then return end
        local group = target[field]
        if not group then
            group = {revision=0}
            target[field] = group
            group.unwatch = watch(target,function(reason) clear(target,group,reason) end)
        end
        local i = find(group,caster,skill) or #group+1
        group[i] = {source=sourceID(caster), skill=skill, value=value, expires=GetTime()+duration}
        refresh(target,group,"expired")
    end

    function api.Read(target)
        if target[field] and spec.eligible(target) then
            local value, last = aggregate(target[field],GetTime(),false)
            return value, last
        end
    end

    function api.Remove(target, caster, skill)
        local group = target[field]
        local i = group and find(group,caster,skill)
        if not i then return false end
        table.remove(group,i)
        refresh(target,group,"removed")
        return true
    end

    function api.Clear(target)
        return clear(target,target[field],"cleansed")
    end
    return api
end

-- Exclusive slots replace the entire prior instance, unlike a strongest-wins
-- group. A periodic slot remains occupied through its final legal tick.
function M.Current(target, key)
    local entry = target._pc_effect_slots and target._pc_effect_slots[key]
    if entry and (entry.tick or entry.expires > nowTime()) then return entry end
end

local function stop(target, key, entry, reason)
    local slots = target._pc_effect_slots
    if not slots or not entry or slots[key] ~= entry then return false end
    slots[key] = nil
    if not next(slots) then target._pc_effect_slots = nil end
    if entry.unwatch then entry.unwatch() end
    if entry.release then entry.release() end
    if entry.task then entry.task:Cancel() end
    for _, task in pairs(entry.pending or {}) do
        if task ~= true then task:Cancel() end
    end
    if entry.removed then entry.removed(target,entry,reason) end
    return true
end

function M.Detach(target,key)
    return stop(target,key,target._pc_effect_slots and target._pc_effect_slots[key],"cleansed")
end

local function valid(inst)
    local health = inst.components and inst.components.health
    return (not inst.IsValid or inst:IsValid()) and not (inst.IsInLimbo and inst:IsInLimbo())
        and not (health and health:IsDead()) and not (inst.HasTag and inst:HasTag("playerghost"))
end

-- A tether ends protection when its source leaves. Attached healing and
-- ordinary debuffs retain the original source ID without following its lifetime.
function M.Attach(target,key,duration,entry)
    if not (type(duration) == "number" and duration > 0 and duration < math.huge)
        or not valid(target) or entry.tether and not valid(entry.tether) then return end
    if entry.tick and (duration%1 ~= 0 or not target.DoTaskInTime) then return end
    local previous = target._pc_effect_slots and target._pc_effect_slots[key]
    if previous then
        if entry.unique and M.Current(target,key) then return end
        stop(target,key,previous,"replaced")
        -- Old cleanup can itself grant a new effect.
        if target._pc_effect_slots and target._pc_effect_slots[key] or not valid(target) then return end
    end
    local slots = target._pc_effect_slots or {}
    target._pc_effect_slots, slots[key] = slots, entry
    entry.expires = nowTime()+duration
    entry.source = sourceID(entry.source or target)
    local function finish(reason) return stop(target,key,entry,reason) end
    entry.unwatch = watch(target,finish)
    if entry.tether then
        entry.release = watch(entry.tether,function(reason) finish("source_"..reason) end)
    end
    if entry.tick then
        entry.pending = {}
        -- Preserve the original second 1..N tasks; never schedule an extra
        -- expiry that can race the last tick or pay the same beat twice.
        for i = 1,duration do
            local beat = i
            entry.pending[beat] = target:DoTaskInTime(beat,function()
                if slots[key] ~= entry or not entry.pending[beat] then return end
                entry.pending[beat] = nil
                if not valid(target) then return finish("invalid") end
                local ok, err = pcall(entry.tick,beat)
                if not ok then finish("error") error(err,0) end
                if beat == duration then finish("expired") end
            end) or true
        end
    elseif target.DoTaskInTime then
        entry.task = target:DoTaskInTime(duration,function()
            entry.task = nil
            finish("expired")
        end)
    end
    return entry
end

return M
