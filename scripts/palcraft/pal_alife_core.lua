-- Lua 5.1 only. All persisted values are data; callbacks live on the caller.
local M = { WAKE_RADIUS = 50, SLEEP_RADIUS = 68, LOD1_TICK = 2,
    LOD2_STEP = 240, WAYPOINT_STEP = 9, EFFICIENCY_FACTOR = .85 }

local function distance(a, b)
    return math.sqrt((a.x - b.x)^2 + (a.z - b.z)^2)
end

function M.PolylineLength(path)
    local length = 0
    for i = 2, #path do length = length + distance(path[i-1], path[i]) end
    return length
end

function M.RecordWaypoint(path, x, z, min_step)
    local p, last = { x = x, z = z }, path[#path]
    local d = last and distance(last, p) or 0
    if last and (d == 0 or d < (min_step or M.WAYPOINT_STEP)) then return false end
    p.arc = last and (last.arc or M.PolylineLength(path)) + d or 0
    path[#path+1] = p
    return true, p.arc
end

function M.SamplePolyline(path, phase)
    if #path == 0 then return nil end
    local remain = M.PolylineLength(path) * math.max(0, math.min(1, phase))
    local dx, dz = 0, 0
    for i = 2, #path do
        local a, b = path[i-1], path[i]
        local d = distance(a, b)
        if d > 0 then
            dx, dz = (b.x-a.x)/d, (b.z-a.z)/d
            if remain <= d then return a.x+dx*remain, a.z+dz*remain, dx, dz end
            remain = remain - d
        end
    end
    return path[#path].x, path[#path].z, dx, dz
end

-- phase always measures distance from A. Stop exactly at each boundary so
-- callers can veto a transfer without losing the previous leg or its cargo.
local next_state = { carrying_a_to_b = "unloading", unloading = "returning_b_to_a",
    returning_b_to_a = "working", working = "carrying_a_to_b" }
local function boundary(a)
    local forward = a.state == "carrying_a_to_b"
    if forward or a.state == "returning_b_to_a" then
        local length, speed = M.PolylineLength(a.waypoints or {}), a.speed or 0
        if length == 0 or speed <= 0 then return math.huge end
        local phase = a.phase or (forward and 0 or 1)
        return (forward and 1-phase or phase) * length / speed
    end
    local delay = math.max(.001, (a.durations or {})[a.state] or M.LOD1_TICK)
    return math.max(0, delay - (a.progress or 0))
end
function M.AdvancePhase(a, dt, transition)
    local path, remaining = a.waypoints or {}, dt
    while remaining > 0 and next_state[a.state] do
        local forward = a.state == "carrying_a_to_b"
        if forward or a.state == "returning_b_to_a" then
            local length, speed = M.PolylineLength(path), a.speed or 0
            if length == 0 or speed <= 0 then return end
            local phase = a.phase or (forward and 0 or 1)
            local duration = (forward and 1-phase or phase) * length / speed
            local sign = forward and 1 or -1
            a.phase = duration <= remaining and (forward and 1 or 0) or phase + sign * remaining * speed / length
            local x, z, dx, dz = M.SamplePolyline(path, a.phase)
            a.pos, a.dir_x, a.dir_z = { x = x, z = z }, dx*sign, dz*sign
            if duration > remaining then return end
            remaining = remaining - duration
        else
            local due = boundary(a)
            if remaining < due then a.progress = (a.progress or 0) + remaining return end
            remaining, a.progress = remaining - due, 0
        end
        local next_id = a.stationary and a.state == "working" and "working" or next_state[a.state]
        if transition and transition(a, next_id, dt - remaining) == false then return end
        a.state = next_id
    end
end

function M.EvaluateLOD(pos, observers, current, can_virtualize)
    if type(can_virtualize) == "function" then can_virtualize = can_virtualize(pos) end
    if not can_virtualize then return 0 end
    local nearest = math.huge
    for _, p in pairs(observers or {}) do
        if not p.dead and not p.ghost and p.alive ~= false then
            nearest = math.min(nearest, (p.x-pos.x)^2 + (p.z-pos.z)^2)
        end
    end
    if nearest <= M.WAKE_RADIUS^2 then return 0 end
    if nearest >= M.SLEEP_RADIUS^2 then return current == 2 and 2 or 1 end
    return current or 0
end

-- Each slot owns one homogeneous lot. A failed operation changes neither
-- slot. Metadata is immutable; split lots retain their original attributes.
local function transfer(src, dst, n)
    if not src or not dst or src == dst or not src.item_id then return false end
    n = n or src.count
    if not n or n <= 0 or n % 1 ~= 0 or (src.count or 0) - n < (src.reserve or 0)
        or (dst.count or 0)+n > (dst.limit or math.huge)
        or dst.item_id and dst.item_id ~= src.item_id then return false end
    if (dst.count or 0) == 0 then
        dst.item_id, dst.meta = src.item_id, nil
        if src.meta then
            dst.meta = {}
            for k,v in pairs(src.meta) do dst.meta[k] = v end
        end
    end
    dst.count, src.count = (dst.count or 0)+n, src.count-n
    return true
end

function M.MoveToEscrow(source, agent, count)
    if agent.escrow and agent.escrow.count > 0 then return false end
    local lot = {}
    if not transfer(source, lot, count) then return false end
    agent.escrow = lot
    return true
end

function M.CommitEscrow(agent, sink)
    if not transfer(agent.escrow, sink) then return false end
    agent.escrow = nil
    return true
end
M.ReturnEscrow = M.CommitEscrow

function M.TotalMass(state, item_id)
    local total = 0
    local function count(slot)
        if slot and slot.item_id == item_id then total = total + slot.count end
    end
    for _, key in ipairs({ "sources", "relays", "sinks" }) do
        for _, slot in pairs(state[key] or {}) do count(slot) end
    end
    for _, a in pairs(state.agents or {}) do count(a.escrow) end
    return total
end

-- Callback order is stable even when several agents compete for one slot.
-- A context function can supply time-varying snapshots at slice boundaries.
function M.Step(state, dt, world_ctx, policies)
    assert(type(dt) == "number" and dt >= 0 and dt < math.huge)
    local ids = {}
    for id in pairs(state.agents or {}) do ids[#ids+1] = id end
    table.sort(ids, function(a,b) return tostring(a) < tostring(b) end)
    state.time = state.time or 0
    while dt > 0 do
        local ctx = world_ctx or {}
        if type(ctx) == "function" then ctx = ctx(state.time, state) end
        -- Interacting agents need a shared clock for intermediate transfers.
        local quantum = #ids > 1 and M.LOD1_TICK or M.LOD2_STEP
        local span = math.min(dt, M.LOD2_STEP - state.time % M.LOD2_STEP, ctx.step or quantum)
        -- All slots age under their current owner until the first transition.
        for _,id in ipairs(ids) do
            local a = state.agents[id]
            if a and a.lod ~= 0 and next_state[a.state] then
                local due = boundary(a)
                if due > 1e-9 then span = math.min(span,due)
                else
                    span = math.min(span,math.max(.001,(a.durations or {})[next_state[a.state]] or M.LOD1_TICK))
                end
            end
        end
        assert(span > 0)
        if policies.resolve_decay then policies.resolve_decay(state, span, ctx) end
        for _, id in ipairs(ids) do
            local a = state.agents[id]
            if a and a.lod ~= 0 then
                local active = true
                if policies.select_schedule then active = policies.select_schedule(a, ctx, state, span) ~= false end
                if active then
                    M.AdvancePhase(a, span, function(agent, next_id, elapsed)
                        if policies.resolve_work then
                            return policies.resolve_work(agent, next_id, state, ctx, elapsed)
                        end
                    end)
                end
            end
        end
        if policies.resolve_event then policies.resolve_event(state, span, ctx) end
        state.time, dt = state.time + span, dt - span
    end
    return state
end
return M
