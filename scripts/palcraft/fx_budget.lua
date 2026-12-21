-- Presentation allowances are local to a world/process and never gate gameplay.
local M = {}
local limits = {
    scatter = { window = .2, count = 18, active = 36 },
    visual = { window = .2, count = 32, active = 48 },
    light = { window = .25, count = 6, active = 6 },
    shake = { window = .3, count = 1, active = 1 },
    connector = { window = .2, count = 6, active = 8 },
}
local world, buckets, sounds, last_shake = nil, {}, {}, nil

local function clock()
    if world ~= TheWorld then
        world, buckets, sounds, last_shake = TheWorld, {}, {}, nil
    end
    return GetTime and GetTime() or 0
end

function M.Acquire(kind, duration)
    local now, limit = clock(), limits[kind]
    if not limit then return end
    local bucket = buckets[kind] or { history = {}, leases = {} }
    buckets[kind] = bucket
    for i = #bucket.history, 1, -1 do
        if now - bucket.history[i] >= limit.window then table.remove(bucket.history, i) end
    end
    for i = #bucket.leases, 1, -1 do
        local lease = bucket.leases[i]
        if lease.released or lease.expires <= now then table.remove(bucket.leases, i) end
    end
    if #bucket.history >= limit.count or #bucket.leases >= limit.active then return end
    local lease = { expires = now + (duration or 1) }
    bucket.history[#bucket.history + 1] = now
    bucket.leases[#bucket.leases + 1] = lease
    return function() lease.released = true end
end

function M.Shake(duration, tier)
    local now = clock()
    local priority = ({ light = 1, medium = 2, heavy = 3 })[tier] or 1
    if last_shake and now-last_shake.time < limits.shake.window then
        -- A real finishing beat may supersede a lighter hit once in this window.
        if priority < 3 or priority <= last_shake.priority then return false end
        last_shake = { time = now, priority = priority }
        return true
    end
    if not M.Acquire("shake", duration or .3) then return false end
    last_shake = { time = now, priority = priority }
    return true
end

function M.Sound(path, inst, interval)
    if not path or not inst then return false end
    local now = clock()
    local x, y, z = 0, 0, 0
    if inst.Transform then x, y, z = inst.Transform:GetWorldPosition() end
    interval = math.max(.06, interval or .06)
    for i = #sounds, 1, -1 do
        local row = sounds[i]
        if now - row.time >= row.interval then table.remove(sounds, i)
        elseif row.path == path and (row.x-x)^2 + (row.y-y)^2 + (row.z-z)^2 < 4^2 then
            return false
        end
    end
    if #sounds >= 128 then return false end
    sounds[#sounds + 1] = { path = path, x = x, y = y, z = z, time = now, interval = interval }
    return true
end

return M
