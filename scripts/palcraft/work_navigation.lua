-- Local work approaches only. Locomotor still owns path generation and collisions.
local M = {}
local rules = require("palcraft/rules")
local caps = { ignorewalls = false, ignorecreep = true, allowocean = false }
local offsets = { 0, 1, -1, 2, -2, 3, -3, 4 }
local historyLimit, historyTTL = 96, 90

local function cell(p, size)
    return math.floor(p.x / size) .. ":" .. math.floor(p.z / size)
end

local function routeKey(pet, from, to)
    local species = pet.pal_species
    return (species and species.id or pet.prefab) .. ":" .. cell(from, 8) .. ">" .. cell(to, 8)
end

local function clear(a, b)
    local finder = TheWorld.Pathfinder
    return not finder or not finder.IsClear or finder:IsClear(a.x, 0, a.z, b.x, 0, b.z, caps)
end

function M.Estimate(base, pet, target)
    if not target or not target:IsValid() then return nil end
    local from, to = pet:GetPosition(), target:GetPosition()
    local speed = math.max(1, pet.components.locomotor.runspeed or 6)
    local direct = math.sqrt(pet:GetDistanceSqToInst(target)) / speed
    local h = base._work_routes
    local entry = h and h.entries[routeKey(pet, from, to)]
    -- A blocked line is not an unreachable destination: a detour may exist.
    local penalty = clear(from, to) and 0 or 2
    if entry and entry.expires > GetTime() then penalty = math.max(penalty, entry.delay) end
    return direct + penalty
end

local function record(w, path, failed)
    local base = w.base and w.base:IsValid() and w.base.components.pal_base_terminal
    if not base or not path.key then return end
    local h = base._work_routes or { keys = {}, entries = {}, next = 1 }
    base._work_routes = h
    local previous = h.entries[path.key]
    if not previous then
        local old = h.keys[h.next]
        if old then h.entries[old] = nil end
        h.keys[h.next] = path.key
        h.next = h.next % historyLimit + 1
    end
    local delay = failed and 6 or math.min(6, math.max(0, GetTime() - path.start - path.direct))
    if previous and previous.expires > GetTime() then delay = (previous.delay + delay) * .5 end
    h.entries[path.key] = { delay = delay, expires = GetTime() + historyTTL }
end

-- The requested point is for movement only. Never move the entity or extend strike range.
function M.Slot(pet, target, radius, occupied, skip)
    local finder = TheWorld.Pathfinder
    if not finder or not finder.IsClear then return nil end
    local from, center = pet:GetPosition(), target:GetPosition()
    local body = target.GetPhysicsRadius and target:GetPhysicsRadius(0) or 0
    local first = math.atan2(from.z - center.z, from.x - center.x)
    local best, cost
    for _, step in ipairs(offsets) do
        local angle = first + step * math.pi / 4
        local dx, dz = math.cos(angle), math.sin(angle)
        local p = Vector3(center.x + radius * dx, 0, center.z + radius * dz)
        -- A solid target can block the line to its own centre. Only the
        -- approach up to its near surface must be clear.
        local edge = body > 0 and Vector3(center.x + body * dx, 0, center.z + body * dz) or center
        if (not skip or (p.x - skip.x)^2 + (p.z - skip.z)^2 > 1)
            and (not occupied or not occupied(p)) and rules.SafeGround(p.x, 0, p.z)
            and clear(p, edge) then
            local d = (p.x - from.x)^2 + (p.z - from.z)^2
            local score = d + (clear(from, p) and 0 or 16)
            if not cost or score < cost then best, cost = p, score end
            if step == 0 and score == d then break end
        end
    end
    return best
end

function M.Arrived(w)
    if w._work_path then record(w, w._work_path, false) end
    w._work_path = nil
end

function M.Advancing(w, target, point, here, distance)
    local now, path = GetTime(), w._work_path
    if not path or path.target ~= target or (point.x-path.x)^2 + (point.z-path.z)^2 > 1 then
        path = { target = target, x = point.x, z = point.z, start = now, seen = {},
            direct = math.sqrt(distance) / math.max(1, w.inst.components.locomotor.runspeed or 6) }
        if not w.job.alife_path and not w.job.seed_source and not w.job.point and target == w.job.target then
            path.key = routeKey(w.inst, here, target:GetPosition())
        end
        w._work_path = path
        w.lastdistance, w.lastmove = nil, now
    end
    -- A U-turn can increase straight-line distance. Revisiting the same two
    -- cells, however, cannot keep a blocked job alive indefinitely.
    local key = cell(here, 2)
    if not w.lastdistance or distance < w.lastdistance - .2 or not path.seen[key] then
        path.seen[key] = true
        w.lastdistance, w.lastmove = math.min(w.lastdistance or distance, distance), now
        w.deadline = now + 120
    elseif now - w.lastmove >= 20 then
        record(w, path, true)
        w._work_path = nil
        return false
    end
    return true
end

return M
