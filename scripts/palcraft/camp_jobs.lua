-- One dispatch is a short-lived board: only accepted jobs and their real
-- reservations survive it. No speculative work or stock is saved.
local utility = require("palcraft/utility_ai")
local logistics = require("palcraft/logistics")
local leases = require("palcraft/work_leases")
local M = { BATCH = 6 }
local SHORTLIST = 5

local function tagged(slots, id, goal)
    local n = 0
    for _, item in pairs(slots) do
        if item:IsValid() and item._alife_route == id
            and (item.prefab == goal or goal == "fish" and logistics.IsLiveFish(item.prefab)) then
            n = n + logistics.Quantity(item)
        end
    end
    return n
end

function M.InTransit(pet, goal)
    local c = pet.components
    local id = c.pal_genetics and c.pal_genetics.id
    if not id then return 0 end
    return (c.inventory and tagged(c.inventory.itemslots, id, goal) or 0)
        + (c.container and tagged(c.container.slots, id, goal) or 0)
end

function M.Open(base)
    local board = { room = {}, pending = {}, bids = {} }
    for pet in pairs(base.workers) do
        local worker = pet:IsValid() and pet.components.pal_worker
        local job = worker and not worker.virtual and worker.job
        if job and job.production_base == base.id and job.production_goal and worker.base == base.inst
            and not worker.followonly and not worker.pending_release and job.target and job.target:IsValid()
            and leases.Valid(worker) and M.InTransit(pet, job.production_goal) == 0 then
            local goal = job.production_goal
            board.pending[goal] = (board.pending[goal] or 0) + 1
        end
    end
    return board
end

function M.Room(board, base, goal)
    if board.room[goal] == nil then board.room[goal] = base:ProductRoom(goal) end
    -- Reserve a minimum of one unit per open ticket, not an invented loot roll.
    return math.max(0, board.room[goal] - (board.pending[goal] or 0))
end

local function better(a, b)
    return utility.Better(a.target, a.score, b.target, b.score, a.tier, b.tier)
end

function M.Offer(list, target, kind, tier, score, goal, drop)
    local pos = #list + 1
    while pos > 1 do
        local old = list[pos - 1]
        if not utility.Better(target, score, old.target, old.score, tier, old.tier) then break end
        pos = pos - 1
    end
    if pos > SHORTLIST then return end
    table.insert(list, pos, { target = target, kind = kind, tier = tier, score = score, goal = goal, drop = drop })
    list[SHORTLIST + 1] = nil
end

local function duration(worker, bid, clocks)
    local kind = bid.kind
    if not clocks[kind] then
        local growth = require("palcraft/pal_growth")
        local speed = growth.WorkSpeed(growth.GetStats(worker.inst, kind))
        clocks[kind] = math.max(.5, (kind == "fish" and 8 or 2) / speed)
    end
    local seconds = clocks[kind]
    if kind == "chop" or kind == "mine" then
        local tool = bid.target.components.workable
        local left = tool.GetWorkLeft and tool:GetWorkLeft() or 1
        seconds = seconds * math.max(1, math.ceil(left / math.max(1, worker:Level(kind))))
    end
    if bid.drop then
        local speed = worker.inst.components.locomotor.runspeed or 6
        seconds = seconds + math.sqrt(bid.target:GetDistanceSqToInst(bid.drop)) / math.max(1, speed) + clocks[kind]
    end
    return seconds
end

function M.Rank(base, pet, list)
    if #list == 0 then return end
    local nav = require("palcraft/work_navigation")
    local clocks = {}
    for i = #list, 1, -1 do
        local bid = list[i]
        local travel = nav.Estimate(base, pet, bid.target)
        if not travel then
            table.remove(list, i)
        else
            -- Replace, rather than stack, the straight-line penalty.
            local distance = math.sqrt(pet:GetDistanceSqToInst(bid.target))
            local eta = travel + duration(pet.components.pal_worker, bid, clocks)
            bid.score = bid.score + distance - 4 * eta
            bid.job = { kind = bid.kind, target = bid.target }
            if bid.goal then bid.job.production_goal, bid.job.production_base = bid.goal, base.id end
        end
    end
    table.sort(list, better)
    return list[1] and list[1].job
end

local function assign(base, worker, job)
    local target, pet = job.target, worker.inst
    if worker.job or not target:IsValid() or target:IsInLimbo() then return false end
    if job.kind == "guard" then return worker:Assign(job) end
    -- Delivery shares capacity and approach slots, not an exclusive box lock.
    if job.kind == "deliver" then return base:CanReserve(target) and worker:Assign(job) end
    if not base:Reserve(target, pet) then return false end
    if worker:Assign(job) then return true end
    base:ReleaseTarget(target, pet)
    return false
end

local function choice(base, board, bids)
    local first
    for _, bid in ipairs(bids) do
        if bid.target:IsValid() and not bid.target:IsInLimbo() and base:CanReserve(bid.target)
            and (not bid.goal or M.Room(board, base, bid.goal) > 0) then
            if not first then first = bid
            elseif bid.tier == first.tier then return first, first.score - bid.score
            else break end
        end
    end
    return first, math.huge
end

-- Give a contested target to the worker who loses most by taking its next
-- option. Re-evaluate only the shortlists after each successful reservation.
local function match(base, board)
    while next(board.bids) do
        local winner, chosen, loss
        for pet, bids in pairs(board.bids) do
            local bid, regret = choice(base, board, bids)
            if bid and (not chosen or bid.tier > chosen.tier or bid.tier == chosen.tier and
                (regret > loss or regret == loss and utility.Better(pet, bid.score, winner, chosen.score))) then
                winner, chosen, loss = pet, bid, regret
            end
        end
        if not winner then break end
        board.bids[winner] = nil
        local w = winner.components.pal_worker
        if w:CanWork() and assign(base, w, chosen.job) and chosen.goal then
            board.pending[chosen.goal] = (board.pending[chosen.goal] or 0) + 1
        end
    end
end

local function guid(a, b) return a.GUID < b.GUID end

function M.Dispatch(base, awake, budget)
    local ready, immediate, waiting = {}, {}, {}
    local previous = base.delivery_wait or {}
    local round = (base.dispatch_round or 0) + 1
    for pet, w in pairs(awake) do
        if not w.job and w:CanWork() then
            if w.tribute_delivery or w:Cargo() then waiting[pet] = previous[pet] or round end
            local priority = waiting[pet] or w.plan and w.plan.role and w.plan.role ~= "auto"
            local queue = priority and immediate or ready
            queue[#queue + 1] = pet
        end
    end
    base.delivery_wait, base.dispatch_round = waiting, round
    if #immediate == 0 and #ready == 0 then return end
    -- FIFO across dispatches: a fast low-GUID hauler cannot lap a waiting one.
    table.sort(immediate, function(a, b)
        local ta, tb = waiting[a] or math.huge, waiting[b] or math.huge
        if ta ~= tb then return ta < tb end
        return guid(a, b)
    end)
    table.sort(ready, guid)
    local board = M.Open(base)
    local function propose(pet)
        local job, bids = base:JobFor(pet, board)
        if not job then return end
        if bids then board.bids[pet] = bids
        elseif assign(base, awake[pet], job) then waiting[pet] = nil end
    end
    for _, pet in ipairs(immediate) do propose(pet) end
    local first = 1
    if budget and base.dispatch_cursor then
        for i, pet in ipairs(ready) do
            if pet.GUID > base.dispatch_cursor then first = i break end
        end
    end
    for i = 1, math.min(#ready, budget or #ready) do
        local pet = ready[(first + i - 2) % #ready + 1]
        if budget then base.dispatch_cursor = pet.GUID end
        propose(pet)
    end
    match(base, board)
end

return M
