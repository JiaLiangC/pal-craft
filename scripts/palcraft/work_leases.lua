-- Short-lived, server-only promises. Inventory and permissions remain authoritative.
local logistics = require("palcraft/logistics")
local navigation = require("palcraft/work_navigation")
local M = {}

local function freeSource(lease)
    if not lease.stock then return end
    local stock, name = lease.stock, lease.job.seed_name
    stock[name] = stock[name] - 1
    if stock[name] == 0 then stock[name] = nil end
    lease.stock = nil
end

local function release(w, lease)
    freeSource(lease)
    if lease.claim and lease.base.reservations[lease.job.target] == lease.claim then
        lease.base:ReleaseTarget(lease.job.target, w.inst)
    end
    if lease.base._work_leases[w] == lease then lease.base._work_leases[w] = nil end
    if w._work_lease == lease then w._work_lease = nil end
end

function M.Release(w)
    if w._work_lease then release(w, w._work_lease) end
end

function M.Sweep(base)
    for w, lease in pairs(base._work_leases or {}) do
        if not w.inst:IsValid() or w._work_lease ~= lease or w.job ~= lease.job or w.virtual or w.base ~= base.inst
            or not lease.job.target:IsValid() or GetTime() >= lease.expires then
            release(w, lease)
        end
    end
end

-- Count incoming items against the same bin's limit and free stacks. A different
-- prefab may need an entire empty slot, even if the other parcel is just one item.
function M.DeliveryRoom(base, box, item, pet)
    if not box or not box:IsValid() or not item or not item:IsValid() then return 0 end
    local pending, other, busy = 0, 0, 0
    for w, l in pairs(base._work_leases or {}) do
        if w.inst ~= pet and l.cargo and l.job.target == box and l.expires > GetTime() then
            busy = busy + 1
            if l.cargo.prefab == item.prefab then pending = pending + l.amount
            else other = other + 1 end
        end
    end
    local ok, room = logistics.Accepts(base, box, item, pending)
    if not ok then return 0 end
    -- A proxy consumes capacity, not a physical approach slot.
    local worker = pet and pet.components.pal_worker
    if busy >= 2 and not (worker and worker.virtual) then return 0, "queue" end
    -- Native CanAcceptCount assumes one incoming stack on an empty slot;
    -- pending + this parcel can exceed that stack's real maximum.
    if other > 0 or pending > 0 then
        local c, empty, stackRoom = box.components.container, 0, 0
        local stacks = not c.AcceptsStacks or c:AcceptsStacks()
        for i = 1, c:GetNumSlots() do
            local old = c:GetItemInSlot(i)
            if not old and c:CanTakeItemInSlot(item, i) then empty = empty + 1
            elseif stacks and old and old.prefab == item.prefab and old.components.stackable then
                local s = old.components.stackable
                if not s.CanStackWith or s:CanStackWith(item) then
                    stackRoom = stackRoom + (s.RoomLeft and s:RoomLeft() or math.max(0, (s.maxsize or 0) - s:StackSize()))
                end
            end
        end
        local size = stacks and item.components.stackable and item.components.stackable.maxsize or 1
        room = math.min(room, stackRoom + math.max(0, empty - other) * size)
    end
    if room <= pending then return 0, busy > 0 and "queue" or nil end
    return math.min(logistics.Quantity(item), room - pending)
end

function M.HasRoom(base, box, item, pet)
    local n, reason = M.DeliveryRoom(base, box, item, pet)
    return n > 0, reason
end

local function occupied(base, worker, point)
    for other, l in pairs(base._work_leases or {}) do
        if other ~= worker and l.slot and l.expires > GetTime()
            and (point.x-l.slot.x)^2 + (point.z-l.slot.z)^2 < 1.5^2 then return true end
    end
    return false
end

function M.Acquire(w, job, range)
    local base = w.base and w.base:IsValid() and w.base.components.pal_base_terminal
    if not base or job.field or w.virtual or job.kind == "guard" then return true end
    local lease = { base = base, job = job, expires = GetTime() + 120 }
    local box, pet = job.target, w.inst
    local delivery = job.kind == "deliver"
    if delivery then
        local claim = base.reservations[box]
        if claim and claim.pet ~= pet and not base:CanReserve(box) then return false end
        local item = w:Cargo()
        if not item then return false end
        lease.cargo = item
        if box.prefab == "fish_box" or require("palcraft/outpost").IsDrop(base, pet, box) then
            -- Boats and distant transfer bins have their own access/position rules.
            if not claim or claim.pet ~= pet or claim.expires <= GetTime() then
                if not base:Reserve(box, pet) then return false end
            end
            lease.amount = logistics.Quantity(item)
        else
            if claim and claim.pet == pet then base:ReleaseTarget(box, pet) end
            lease.amount = M.DeliveryRoom(base, box, item, pet)
            if lease.amount <= 0 then return false end
            lease.shared = true
        end
    end
    if job.seed_source then
        local id, name = logistics.ID(job.seed_source), job.seed_name
        if not id or logistics.Available(base, job.seed_source, name) < 1 then return false end
        lease.sourceID = id
    end
    if job.kind == "chop" or job.kind == "mine" or lease.shared then
        lease.radius = delivery and 2 or range - .22
        lease.slot = navigation.Slot(pet, box, lease.radius, function(p) return occupied(base, w, p) end)
        if not lease.slot and TheWorld.Pathfinder and TheWorld.Pathfinder.IsClear then return false end
        if lease.slot then lease.arrival = delivery and .4 or .2 end
    end
    lease.claim = not lease.shared and base.reservations[box] or nil
    if lease.claim and (lease.claim.pet ~= pet or lease.claim.expires <= GetTime()) then return false end
    if not lease.claim and not lease.cargo and not lease.slot and not lease.sourceID then return true end
    if lease.sourceID then
        base.withdrawals = base.withdrawals or {}
        local stock = base.withdrawals[lease.sourceID] or {}
        base.withdrawals[lease.sourceID] = stock
        stock[job.seed_name] = (stock[job.seed_name] or 0) + 1
        lease.stock = stock
    end
    base._work_leases = base._work_leases or {}
    base._work_leases[w], w._work_lease = lease, lease
    job.leased = true
    return true
end

-- Try the far side once before giving up on a blocked approach. Do not
-- reset the time budget merely because the chosen point changed.
function M.Approach(w)
    local l, path = w._work_lease, w._work_path
    if not l or not l.slot then return end
    if not l.replanned and path and path.target == l.job.target and w.lastmove
        and GetTime() - w.lastmove >= 8 then
        l.replanned = true
        local p = navigation.Slot(w.inst, path.target, l.radius, function(q)
            return occupied(l.base, w, q)
        end, l.slot)
        if p then
            l.slot, path.x, path.z = p, p.x, p.z
            local here = w.inst:GetPosition()
            w.lastdistance = (here.x-p.x)^2 + (here.z-p.z)^2
        end
    end
    return l.slot
end

function M.InPosition(w)
    local l = w._work_lease
    if not l or not l.slot then return true end
    local p = w.inst:GetPosition()
    return (p.x-l.slot.x)^2 + (p.z-l.slot.z)^2 <= l.arrival^2
end

function M.TakeSource(w)
    local lease = w._work_lease
    if not lease or not lease.stock or lease.job ~= w.job or not M.Valid(w)
        or lease.sourceID ~= logistics.ID(w.job.seed_source) then return false end
    -- Extract will recheck permissions, guard stock and all other workers' claims.
    freeSource(lease)
    return true
end

function M.Valid(w, detached)
    local job, lease = w.job, w._work_lease
    if not job or not job.leased then return true end
    return lease ~= nil and lease.job == job and lease.base.inst == w.base and w.base:IsValid()
        and lease.base._work_leases[w] == lease and lease.expires > GetTime()
        and (not lease.claim or lease.base.reservations[job.target] == lease.claim
            and lease.claim.pet == w.inst and lease.claim.expires > GetTime())
        and (not lease.cargo or lease.cargo:IsValid() and (detached or w:Cargo()) == lease.cargo)
end

return M
