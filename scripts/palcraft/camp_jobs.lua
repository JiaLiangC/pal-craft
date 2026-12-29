-- One dispatch is a short-lived board: only accepted jobs and their real
-- reservations survive it. No speculative work or stock is saved.
local utility = require("palcraft/utility_ai")
local logistics = require("palcraft/logistics")
local leases = require("palcraft/work_leases")
local production = require("palcraft/production_plan")
local ledger = require("palcraft/production_ledger")
local M = { BATCH = 6 }
local SHORTLIST = 5

local function matches(goal, item)
    if goal == "fish" then return logistics.IsLiveFish(item) end
    return item.prefab == goal
end

local function tagged(slots, pet, id, goal)
    local n = 0
    for _, item in pairs(slots) do
        if item:IsValid() and item._alife_route == id and item.components.inventoryitem
            and item.components.inventoryitem.owner == pet
            and matches(goal,item) then
            n = n + logistics.Quantity(item)
        end
    end
    return n
end

function M.InTransit(pet, goal)
    local c = pet.components
    local id = c.pal_genetics and c.pal_genetics.id
    if not id then return 0 end
    return (c.inventory and tagged(c.inventory.itemslots, pet, id, goal) or 0)
        + (c.container and tagged(c.container.slots, pet, id, goal) or 0)
end

local function inPot(pot)
    return pot.IsCooking and pot:IsCooking() or pot.IsDone and pot:IsDone()
end

local function promise(board, goal, preparing)
    if not goal then return end
    board.pending[goal] = (board.pending[goal] or 0) + 1
    if preparing then board.preparing = board.preparing + 1 end
end

-- An exclusive claim can outlive a player harvesting the same resource.
-- Only a job that can still produce its stated output covers demand.
local function outstanding(base, pet, job)
    local kind, target = job.kind, job.target
    local c, goal = target.components, job.production_goal
    if not base:CanUseFacility(pet, target, kind) then return end
    if kind == "kindle" and c.stewer and inPot(c.stewer) then
        return c.stewer.product == "meatballs" and "meatballs" or nil
    end
    if job.production_base ~= base.id or not goal then return end
    if kind == "kindle" then
        if goal == "meatballs" and c.stewer and c.container and not next(c.container.slots) then return goal,true end
    elseif kind == "apiary" then
        if c.harvestable and c.harvestable:CanBeHarvested()
            and (c.harvestable.product or "honey") == goal then return goal end
    elseif kind == "gather" or kind == "harvest" then
        if c.pickable and c.pickable:CanBePicked() and not target:HasTag("pc_garden_plant")
            and (c.pickable.product or target.plant_def and target.plant_def.product) == goal then return goal end
    elseif kind == "fish" then
        if c.fishable and (c.fishable.fishleft or 0) > 0 then return goal end
    elseif kind == "chop" or kind == "mine" then
        local action = kind == "chop" and ACTIONS.CHOP or ACTIONS.MINE
        if c.workable and c.workable:CanBeWorked() and c.workable:GetWorkAction() == action then return goal end
    end
end

function M.Open(base)
    local board = { room = {}, pending = {}, bids = {}, preparing = 0 }
    local claimed = {}
    for pet in pairs(base.workers) do
        local worker = pet:IsValid() and pet.components.pal_worker
        local job = worker and not worker.virtual and worker.job
        if job and (job.production_goal or job.kind == "kindle") and not job.field
            and worker.base == base.inst and not worker._committing
            and not worker.followonly and not worker.pending_release and not worker.standby
            and not pet.components.health:IsDead() and (not worker.deadline or worker.deadline > GetTime())
            and base:IsMember(pet.components.pal_companion.owner)
            and job.target and job.target:IsValid() and not job.target:IsInLimbo() and not claimed[job.target]
            and leases.Valid(worker) and ledger.CurrentJob(base,job) then
            local goal, preparing = outstanding(base,pet,job)
            if goal and M.InTransit(pet, goal) == 0 then
                claimed[job.target] = true
                promise(board, goal, preparing)
            end
        end
    end
    if board.preparing > 0 then
        board.boxes = logistics.Warehouses(base)
        board.kitchen = production.KitchenCapacity(base, board.boxes)
        local lost = math.max(0, board.preparing - board.kitchen)
        board.pending.meatballs = board.pending.meatballs - lost
        board.preparing = board.preparing - lost
    end
    return board
end

function M.Room(board, base, goal)
    if board.room[goal] == nil then board.room[goal] = base:ProductRoom(goal,nil,board) end
    -- Reserve a minimum of one unit per open ticket, not an invented loot roll.
    local gap = board.room[goal] - (board.pending[goal] or 0)
    if goal == "meatballs" and gap > 0 then
        if not board.kitchen then
            board.boxes = board.boxes or logistics.Warehouses(base)
            board.kitchen = production.KitchenCapacity(base, board.boxes)
        end
        gap = math.min(gap, board.kitchen - board.preparing)
    end
    return math.max(0, gap)
end

-- Existing food always gets tended/collected. Only opening a new pot
-- needs a free batch of ingredients and a demand slot on this board.
function M.Kitchen(board, base, target)
    if inPot(target.components.stewer) then return true end
    local container = target.components.container
    if not container or next(container.slots) then return false end
    return M.Room(board, base, "meatballs") > 0, "meatballs"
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
            bid.eta = eta
            bid.score = bid.score + distance - 4 * eta
            bid.job = { kind = bid.kind, target = bid.target }
            if bid.goal then
                bid.job.production_goal, bid.job.production_base = bid.goal, base.id
                bid.job.production_token = ledger.Token(base,bid.goal)
            end
        end
    end
    table.sort(list, better)
    return list[1] and list[1].job
end

local function assign(base, worker, job)
    local target, pet = job.target, worker.inst
    if not ledger.CurrentJob(base,job) then return false end
    if worker.job or worker.base ~= base.inst or not base.workers[pet] or worker.pending_release
        or not pet:IsValid() or not target:IsValid() or target:IsInLimbo() then return false end
    local claim
    -- Delivery shares capacity and approach slots, not an exclusive box lock.
    if job.kind == "deliver" then
        if not base:CanReserve(target) then return false end
    elseif job.kind ~= "guard" then
        if not base:Reserve(target, pet) then return false end
        claim = base.reservations[target]
    end
    -- Assign can synchronously cancel, replace or move this worker. A true
    -- return alone must not book stock or consume another ticket's claim.
    local ok, accepted = pcall(worker.Assign,worker,job)
    if ok and accepted and worker.job == job and worker.base == base.inst
        and base.workers[pet] and pet:IsValid() and target:IsValid() and not target:IsInLimbo()
        and (not claim or base.reservations[target] == claim)
        and ledger.CurrentJob(base,job) and leases.Valid(worker) then return true end
    if worker.job == job and pet:IsValid() then worker:CancelJob("blocked") end
    if claim and base.reservations[target] == claim
        and not (worker._work_lease and worker._work_lease.claim == claim) then
        base:ReleaseTarget(target,pet)
    end
    if not ok then error(accepted,0) end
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
        local w = winner:IsValid() and winner.components.pal_worker
        if w and w:CanWork() and assign(base, w, chosen.job) then
            if w.last_bids and w.job == chosen.job then w.last_bids.winner = chosen.target.GUID end
            promise(board, chosen.goal, chosen.goal == "meatballs")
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
        local w = awake[pet]
        if not pet:IsValid() or not base.workers[pet] or w.base ~= base.inst or w.job or w.pending_release then return end
        local job, bids = base:JobFor(pet, board)
        -- Keep only this round's finalists, never world references or a second path probe.
        local trace = w.last_bids or { rows={} }
        w.last_bids = trace
        trace.base, trace.round, trace.winner, trace.direct = base.id, round, nil, nil
        local rows = trace.rows
        local n = bids and #bids or 0
        for i=1,n do
            local b, row = bids[i], rows[i] or {}
            row.kind, row.prefab, row.guid = b.kind, b.target.prefab, b.target.GUID
            row.tier, row.score, row.eta = b.tier, b.score, b.eta
            rows[i] = row
        end
        for i=#rows,n+1,-1 do rows[i] = nil end
        if not job then return end
        if bids then board.bids[pet] = bids
        elseif assign(base, awake[pet], job) then
            trace.direct = job.kind
            waiting[pet] = nil
            promise(board, job.production_goal, job.production_goal == "meatballs")
        end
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
