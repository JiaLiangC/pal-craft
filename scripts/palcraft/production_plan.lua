-- A quote over one camp's authorized inventory, never a second inventory.
local logistics = require("palcraft/logistics")
local strings = require("palcraft/strings")
local ledger = require("palcraft/production_ledger")
local M = {}

local thresholds = {
    log = { start = 40, target = 80 }, rocks = { start = 20, target = 50 },
    fish = { start = 4, target = 8 }, meatballs = { start = 4, target = 10 },
}
-- Only meatballs have an automatic kitchen order. Manual costs are advice,
-- not permission to craft, unlock tech or spend the player's inventory.
local recipes = {
    meatballs = { cost = { smallmeat = 1, berries = 3 } },
    pc_pal_ration = { cost = { berries = 3, seeds = 3 }, batch = 4, manual = true },
    healingsalve = { cost = { ash = 2, rocks = 1, spidergland = 1 }, manual = true },
}

local function label(id)
    if id == "fish" then return "活鱼" end
    return strings.ItemName(id)
end

local function keys(map)
    local ids = {}
    for id in pairs(map) do ids[#ids+1] = id end
    table.sort(ids)
    return ids
end

function M.Target(base, id)
    local order = ledger.Active(base,id)
    if order then return order.target end
    local spec = thresholds[id]
    return base.production_targets[id] or id == "log" and base.wood_target or spec and spec.target
end

local function transit(base, id, diagnose)
    local jobs = require("palcraft/camp_jobs")
    local count, hold, exclude = 0, nil, nil
    for pet in pairs(base.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        local member = w and w.base == base.inst and not w.followonly and not w.pending_release
            and base:IsMember(pet.components.pal_companion.owner)
        local palId = w and pet.components.pal_genetics.id
        if palId and base.alife_agents and base.alife_agents[palId] and (not member or not w.virtual) then
            exclude = exclude or {}
            exclude[palId] = true
        end
        if member and not w.virtual then
            local amount = jobs.InTransit(pet, id)
            count = count + amount
            if diagnose and amount > 0 and w.status == "blocked" then
                if w.fix_action == "warehouse" then hold = "检查收货仓与权限"
                elseif base.delivery_wait and base.delivery_wait[pet] then hold = hold or "卸货排队，请等待" end
            end
        end
    end
    for palId, agent in pairs(base.alife_agents or {}) do
        local lot = agent.escrow
        if lot and not (exclude and exclude[palId]) and not (lot.meta and lot.meta.tribute)
            and (id ~= "fish" and lot.item_id == id or id == "fish" and logistics.IsLiveFish(lot.item_id)) then
            count = count + lot.count
        end
    end
    return count, hold
end

-- The UI must not flip the production latch just by opening a tab.
local function demand(base, id, stock, expiring)
    local target = M.Target(base, id)
    if base.production_targets[id] == 0 then return 0, false end
    if not target or target <= 0 then return math.huge, false end
    local spec = thresholds[id]
    local start = spec and target == spec.target and spec.start or target / 2
    local active = stock < start or stock < target and (ledger.Active(base,id) ~= nil or base.production_active[id] == true)
    local gap = active and target - stock or 0
    if id == "meatballs" then gap = math.max(gap, logistics.FreshMealGap(target, stock, expiring)) end
    return gap, active
end

-- Reuse only the ordered candidate list on this dispatch board. Available
-- stock, permissions and expiry are evaluated for the item being quoted.
local function warehouses(base, board)
    if not board then return logistics.Warehouses(base) end
    board.boxes = board.boxes or logistics.Warehouses(base)
    return board.boxes
end

function M.ProductRoom(base, id, current, board)
    if base.production_targets[id] == 0 then base.production_active[id] = false return 0 end
    if ledger.Dependent(base,id) then
        -- A finished batch discharges its input demand on the next quote.
        -- Do not subtract pending here: the current worker may own that job.
        local rows = board and board.materials
        if not rows then
            rows = {}
            local quote = M.Orders(base, board)
            for _, row in ipairs(quote.rows) do rows[row.id] = row end
            if board then board.materials = rows end
        end
        local row = rows[id]
        -- The quote already combines the active reserve and recipe demand.
        -- Update only the dispatch latch; looking at the same quote never does.
        if not ledger.Active(base,id) and M.Target(base,id) then
            local held = row and row.stock + row.transit or logistics.UsableStock(base,id,warehouses(base,board)) + transit(base,id)
            local _, active = demand(base,id,held,0)
            base.production_active[id] = active
        end
        return row and math.max(0, row.target - row.stock - row.transit) or 0
    end
    local stock, expiring
    if current and id ~= "meatballs" then stock = current
    else stock, expiring = logistics.UsableStock(base, id, warehouses(base,board)) end
    local gap, active = demand(base, id, stock + transit(base, id), expiring)
    if not ledger.Active(base,id) then base.production_active[id] = active end
    return gap
end

local function readyBatches(cost, available, batches)
    local ready = batches
    for id, n in pairs(cost) do ready = math.min(ready, math.floor((available[id] or 0) / n)) end
    return ready
end

function M.KitchenCapacity(base, boxes)
    local have = {}
    for id in pairs(recipes.meatballs.cost) do have[id] = logistics.UsableStock(base, id, boxes) end
    return readyBatches(recipes.meatballs.cost, have, math.huge)
end

-- Merge every incoming edge before charging additional batches. Roots and
-- material edges share one balance per prefab, including partial batches.
function M.Resolve(targets, inventory, catalog)
    catalog = catalog or recipes
    local rows, visiting, remaining = {}, {}, {}
    local function rowFor(id)
        if not rows[id] then
            local lot = inventory[id] or {}
            rows[id] = { id = id, target = 0, stock = lot.stock or 0, transit = lot.transit or 0,
                pending = lot.pending or 0, hold = lot.hold, need = 0, batches = 0, ready = 0 }
            remaining[id] = math.max(0, rows[id].stock - (targets[id] or 0))
        end
        return rows[id]
    end
    local function expand(id, count, material)
        local row = rowFor(id)
        if material then row.material = true end
        if visiting[id] then return "配方循环：" .. label(id) end
        row.target = row.target + count
        row.need = math.max(0, row.target - row.stock - row.transit - row.pending)
        local recipe = catalog[id]
        if not recipe or row.need == 0 then return end
        if recipe.locked then row.block = "配方未解锁" return row.block end
        local batches = math.ceil(row.need / (recipe.batch or 1))
        local extra = batches - row.batches
        if extra <= 0 then return row.block end
        row.batches = batches
        visiting[id] = true
        for _, input in ipairs(keys(recipe.cost)) do
            local reason = expand(input, extra * recipe.cost[input], true)
            if reason then row.block = reason end
        end
        visiting[id] = nil
        return row.block
    end
    for _, id in ipairs(keys(targets)) do
        if targets[id] > 0 then expand(id, targets[id]) end
    end

    -- Allocate complete batches from physical stock only. A missing second
    -- ingredient must not strand the first ingredient on a blocked line.
    local report = { rows = {}, blocked = 0 }
    local missing, nextStep, waiting, blocked = {}, nil, nil, nil
    for _, id in ipairs(keys(rows)) do
        local row, recipe = rows[id], catalog[id]
        local name = label(id)
        if row.block then
            row.reason = row.block
            report.blocked = report.blocked + 1
        elseif row.need == 0 then
            if row.stock < row.target then
                row.reason = row.transit > 0 and "等待运抵" or "已接单，等待交付"
                waiting = waiting or name .. "：" .. row.reason
            else row.reason = "现货充足" end
        elseif recipe then
            row.ready = readyBatches(recipe.cost, remaining, row.batches)
            for input, n in pairs(recipe.cost) do remaining[input] = remaining[input] - n * row.ready end
            if row.ready == 0 then
                row.reason = "等待原料"
                report.blocked = report.blocked + 1
            else
                row.reason = (recipe.manual and "手作备料" or "开锅备料") .. "够 " .. row.ready .. " 批"
                nextStep = nextStep or name .. "：" .. row.reason
            end
        else
            row.reason = "还缺 " .. row.need
            if row.material then missing[#missing+1] = name .. "×" .. row.need end
        end
        if row.hold and row.stock < row.target then
            row.reason = row.hold
            blocked = blocked or name .. "：" .. row.hold
        end
        report.rows[#report.rows+1] = row
    end
    report.materials = table.concat(missing, "、")
    report.summary = blocked or nextStep or (#missing > 0 and "补料：" .. report.materials) or waiting
    if not report.summary then
        for _, row in ipairs(report.rows) do
            if row.need > 0 then report.summary = label(row.id) .. "：" .. row.reason break end
        end
    end
    report.summary = report.summary or "库存达标，等待消耗"
    return report
end

local function snapshot(base, targets, board, standing)
    board = board or require("palcraft/camp_jobs").Open(base)
    local boxes = warehouses(base,board)
    local inventory = setmetatable({}, { __index = function(t, id)
        local stock, expiring = logistics.UsableStock(base, id, boxes)
        local claimed = board.preparing * (recipes.meatballs.cost[id] or 0)
        local amount, hold = transit(base, id, true)
        local lot = { stock = math.max(0, stock - claimed), expiring = expiring,
            transit = amount, hold = hold, pending = board.pending[id] or 0 }
        t[id] = lot
        return lot
    end })
    if standing or not targets then
        targets = targets or ledger.Targets(base)
        local function include(id)
            -- The order page includes competing reserves (e.g. the sowing
            -- seed target) but must not create unrelated production orders.
            if standing and not targets[id] and not ledger.Dependent(base,id) then return end
            local lot = inventory[id]
            local held = lot.stock + lot.transit
            local gap = demand(base, id, held, lot.expiring)
            if gap > 0 and gap < math.huge then targets[id] = held + gap
            elseif lot.transit > 0 and lot.stock < M.Target(base, id) then
                targets[id] = targets[id] or math.min(held, M.Target(base, id))
            end
        end
        for id in pairs(thresholds) do include(id) end
        for id in pairs(base.production_targets) do if not thresholds[id] then include(id) end end
    end
    return M.Resolve(targets, inventory)
end

function M.Orders(base, board)
    return snapshot(base, ledger.Targets(base), board, true)
end

function M.Snapshot(base, targets)
    return snapshot(base, targets)
end

return M
