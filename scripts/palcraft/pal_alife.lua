local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local core = require("palcraft/pal_alife_core")
local policy = require("palcraft/pal_alife_policies")
local items = require("palcraft/items")
local ecology = require("palcraft/ecology")
local growth = require("palcraft/pal_growth")
local preferences = require("palcraft/work_preferences")
local ledger = require("palcraft/production_ledger")
local M = { OFFSCREEN_DISTANCE = 60, HALF_DAY_SECONDS = policy.HALF, EFFICIENCY_FACTOR = core.EFFICIENCY_FACTOR }
local function now() return GetTime() end
local function terminal(inst) return inst and (inst.components and inst.components.pal_base_terminal or inst) end
local function valid(inst) return inst and inst:IsValid() end
local function stopped(state, reason) state.stopped, state.reason = true, reason return false, reason end
local function workerReady(base, id)
    local pet = registry.Pal(id)
    local worker = pet and pet.components.pal_worker
    return pet and worker and worker.base == base.inst and not worker.standby and not worker.followonly
        and not pet.components.health:IsDead() and not (pet.components.combat and pet.components.combat.target)
        and base:IsMember(pet.components.pal_companion.owner) and worker or nil
end
function M.CanProduce(pet, kind)
    local w = pet.components.pal_worker
    if not w or not preferences.Allowed(w, kind) then return false end
    local role = w and w.plan and w.plan.role
    if role and role ~= "auto" and role ~= kind then return false end
    local area = w and w.plan and w.plan.area
    if area and area ~= "" then
        local zone = valid(w.base) and logistics.Zone(terminal(w.base), pet)
        if not zone or zone.id ~= area then return false end
    end
    return w and not w.standby and not w.followonly and not pet._pal_defense and w:CanTakeOrder()
        and w:Level(kind) > 0 and growth.GetStats(pet).mode == "work"
end
local function currentOrder(base, route)
    local goal = route.production_goal
    if not goal then
        local product = route.kind == "fish" and "fish" or route.prefab
        return route.production_token == nil and not ledger.EnabledGoal(base,product)
    end
    return (goal == route.prefab or goal == "fish" and logistics.IsLiveFish(route.prefab))
        and ledger.Valid(base,goal,route.production_token)
end
local function canWorkNode(base, route, inst)
    if not currentOrder(base,route) then return false end
    local w = workerReady(base, route.workers[1])
    if not w or not preferences.Allowed(w,route.kind) or not logistics.InRange(base, w.inst, inst) then return false end
    if route.kind == "apiary" then return base:CanUseFacility(w.inst, inst, "apiary") end
    if route.kind == "chop" then return w:CanChop(inst) end
    if route.kind == "mine" then
        return inst.components.workable:GetWorkAction() == ACTIONS.MINE
            and not inst:HasTag("wall") and (not inst:HasTag("structure") or inst.prefab == "pc_pal_vein")
            and (not w.plan or logistics.Zone(base, w.inst) or inst.prefab == "pc_pal_vein")
            and ecology.AllowsTarget(w.inst, "mine", inst)
    end
    return true
end
local function crewOffline(base, route)
    for _, id in ipairs(route.workers or {}) do
        local worker = workerReady(base, id)
        if not worker then return false end
        for _, player in ipairs(AllPlayers or {}) do
            if player:IsValid() and not player:HasTag("playerghost") and worker.inst:GetDistanceSqToInst(player) <= M.OFFSCREEN_DISTANCE ^ 2 then return false end
        end
    end
    return true
end
local function nodeAvailable(node, kind)
    if not valid(node) or node:IsInLimbo() then return false end
    if node:HasTag("burnt") or node:HasTag("stump") or node:HasTag("fire") then return false end
    local c = node.components
    if kind == "chop" or kind == "mine" then return c.workable and c.workable:CanBeWorked() end
    if kind == "apiary" then return c.harvestable and c.harvestable:CanBeHarvested() end
    if kind == "fish" then return c.fishable and c.fishable.HookFish and (c.fishable.fishleft or 0) >= 1 end
    return c.pickable and c.pickable:CanBePicked() and require("palcraft/pal_alife_policies").FarmTarget(node,kind)
end
local function nodeState(node, kind)
    local c = node.components
    if kind == "chop" or kind == "mine" then return c.workable and c.workable:GetWorkLeft() end
    if kind == "apiary" then return c.harvestable and c.harvestable.produce end
    if kind == "fish" then return c.fishable and c.fishable.fishleft end
    return c.pickable and (c.pickable.numtoharvest or 1)
end
local function rate(base, route)
    return policy.RouteRate((base.route_history or {})[route.id],TheWorld.state.cycles or 0,route.bare_rate)
end
-- Measured deliveries already share each worker's day. New product types
-- share only the unused part of one fallback day, including relay haulers.
local function allocateRates(base, routes, restoring)
    local workloads, cold = {}, {}
    for _, route in ipairs(routes) do
        local speed, estimated
        if restoring then
            -- Old summaries stored the full fallback rate on each product.
            -- Keep measured and already apportioned rates at their saved value.
            speed = route.sleep_rate or 0
            estimated = speed > 0 and math.abs(speed - policy.RouteRate(nil, 0, route.bare_rate)) < 1e-8
        else
            speed, estimated = rate(base, route)
        end
        route.sleep_rate = speed
        if estimated then cold[#cold + 1] = route end
        for _, id in ipairs(route.workers) do
            local load = workloads[id] or { measured = 0, estimated = 0, limit = 0 }
            workloads[id] = load
            if estimated then
                load.estimated = load.estimated + speed
                load.limit = math.max(load.limit, speed)
            else
                load.measured = load.measured + speed
            end
        end
    end
    for _, route in ipairs(cold) do
        local share = 1
        for _, id in ipairs(route.workers) do
            local load = workloads[id]
            share = math.min(share, math.max(0, load.limit - load.measured) / load.estimated)
        end
        route.sleep_rate = route.sleep_rate * share
    end
    if restoring then return end -- Pending nodes still reference the saved routes.
    for i = #routes, 1, -1 do
        if routes[i].sleep_rate <= 0 then table.remove(routes, i) end
    end
end
local function signature(base, route)
    local parts = { route.id, route.destination or "", route.source or "" }
    for _, id in ipairs(route.workers or {}) do
        local worker = workerReady(base, id)
        parts[#parts + 1] = id .. "=" .. tostring(worker and worker.activity_serial or 0)
        local destination = worker and worker.plan and worker.plan.destination
        if destination and destination ~= "" then parts[#parts+1] = "to="..destination end
    end
    local box = logistics.Find(base, route.destination)
    local policy = box and box.components.pal_storage_owner
    if policy then
        parts[#parts + 1] = table.concat({ policy.owner or "", policy.filter, policy.reserve, policy.limit, tostring(policy.auto) }, ",")
    end
    local zone = route.sign and valid(route.sign) and route.sign.components.pal_workplace
    if zone then parts[#parts + 1] = table.concat({ zone.source or "", zone.destination or "", zone.forest_mode or "", tostring(zone.unbound) }, ",") end
    if zone then
        for _, box in ipairs(logistics.FieldStorage(base, route.sign)) do
            if logistics.ID(box) == route.source then
                local p = box.components.pal_storage_owner
                parts[#parts + 1] = table.concat({ p.owner or "", p.filter, p.reserve, p.limit }, ",")
            end
        end
    end
    return table.concat(parts, ":")
end
local function routeValid(base, route)
    if not currentOrder(base,route) then return false, "补库委托已更新，需重新派工" end
    if not route.open or not route.workers or #route.workers == 0 then return false, "路线尚未真实通畅" end
    local collector
    for i, id in ipairs(route.workers) do
        local worker = workerReady(base, id)
        if not worker or not M.CanProduce(worker.inst, i == 1 and route.kind or "haul") then
            return false, "采集或运输伙伴已离岗"
        end
        if i == 1 then collector = worker end
    end
    if route.work_area ~= nil then
        local area = logistics.Zone(base, collector.inst)
        if (area and area.id or "") ~= route.work_area then return false, "工作区已更换" end
    end
    if route.source then
        local hauler = route.workers[2] and workerReady(base, route.workers[2])
        local zone = valid(route.sign) and route.sign.components.pal_workplace
        if not hauler or hauler:Level("haul") <= 0 or not zone or collector:Level(route.kind) <= 0
            or route.managed and not require("palcraft/outpost").CanHaul(base,hauler.inst,zone) then
            return false, "接力路线需要采集伙伴与搬运伙伴同时在岗"
        end
    end
    local box = logistics.Find(base, route.destination)
    if route.kind == "fish" then
        local bin, reason
        if valid(box) and logistics.IsLiveFish(route.prefab) then
            bin, reason = base:FishStorage(route.prefab, box, collector.inst)
        end
        if not bin then
            collector:SetStatus("blocked", reason or logistics.FISH_HINT, "warehouse")
            return false, reason or logistics.FISH_HINT
        end
    end
    if not valid(box) then return false, "收货箱已拆或授权改变" end
    if route.kind == "fish" and (not collector:HasRod() or route.tool ~= collector.work_tool) then
        return false, "钓竿不可用"
    end
    if route.tool then
        local tool = route.tool
        if not valid(tool) or not tool.components.finiteuses or tool.components.finiteuses:GetUses() < 1
            or tool.components.inventoryitem and tool.components.inventoryitem:GetGrandOwner() ~= collector.inst then return false, "工具已耗尽或已移走" end
    end
    return true, box
end
local function findFieldBox(base, route)
    if not route.source or not route.sign or not valid(route.sign) then return nil end
    for _, box in ipairs(logistics.FieldStorage(base, route.sign)) do if logistics.ID(box) == route.source then return box end end
end
local function capacity(base, box, prefab)
    if not valid(box) or not box.components.container then return 0 end
    local probe = SpawnPrefab(prefab)
    if not probe then return 0 end
    local accepted = logistics.Accepts(base, box, probe)
    local room, container = 0, box.components.container
    if accepted then
        for slot = 1, container:GetNumSlots() do
            local stored = container:GetItemInSlot(slot)
            if not stored and container:CanTakeItemInSlot(probe, slot) then room = room + (probe.components.stackable and probe.components.stackable.maxsize or 1)
            elseif stored and stored.prefab == prefab and stored.components.stackable then room = room + stored.components.stackable.maxsize - logistics.Quantity(stored) end
        end
    end
    local policy = box.components.pal_storage_owner
    if policy and policy.limit > 0 then room = math.min(room, policy.limit - require("palcraft/items").Count(box.components.container, prefab)) end
    probe:Remove()
    return math.max(0, room)
end

local function newBatch(started)
    return { started = started, elapsed = 0, halves = 0, routes = {}, pending = {}, food = {},
        nodes = {}, node_order = {}, materials = {}, tool_uses = {}, dedup = {}, room = {}, remainders = {}, plant_points = {}, committed = false }
end
local function product(route)
    if route.production_goal then return route.production_goal end
    if route.kind == "fish" then return "fish" end
    if route.prefab == "log" or route.prefab == "rocks" then return route.prefab end
end
local function productRooms(base, state)
    local rooms = {}
    for _, route in ipairs(state.routes) do
        local key = product(route)
        if key then rooms[key] = (rooms[key] or base:ProductRoom(key)) - (state.pending[route.id] or 0) end
    end
    return rooms
end
function M.EnterSleep(base_inst, now_time)
    local base = terminal(base_inst)
    if not base or base.offscreen then return false end
    -- Never open the explicit batch transaction over a live route.
    if next(base.alife_agents or {}) then return false end
    for _, player in ipairs(AllPlayers or {}) do
        if player:IsValid() and not player:HasTag("playerghost") and player:GetDistanceSqToInst(base.inst) <= M.OFFSCREEN_DISTANCE ^ 2 then return false end
    end
    now_time = tonumber(now_time) or now()
    local routes = base.BuildOffscreenRoutes and base:BuildOffscreenRoutes() or base.offscreen_routes or {}
    local state = newBatch(now_time)
    for _, route in ipairs(routes) do
        local ok = routeValid(base, route)
        if ok and crewOffline(base, route) and rate(base, route) > 0 then
            if route.inputs and route.inputs.pinecone then
                local seed, resources = SpawnPrefab("pinecone"), {}
                local worker = workerReady(base, route.workers[1])
                for _, resource in ipairs(route.resources or {}) do
                    if seed and seed.components.deployable then
                        local x, y, z = resource.inst.Transform:GetWorldPosition()
                        for i = 0, 15 do
                            local angle, radius = i % 8 * math.pi / 4, i < 8 and 4 or 7
                            local point = Vector3(x + math.cos(angle) * radius, y, z + math.sin(angle) * radius)
                            local distinct = true
                            for _, reserved in ipairs(state.plant_points) do
                                if (reserved.x - point.x) ^ 2 + (reserved.z - point.z) ^ 2 < 16 then distinct = false break end
                            end
                            if distinct and seed.components.deployable:CanDeploy(point, nil, worker.inst) then
                                resource.plant_point = { x = point.x, y = point.y, z = point.z }
                                state.plant_points[#state.plant_points + 1] = resource.plant_point
                                resources[#resources + 1] = resource
                                break
                            end
                        end
                    end
                end
                if seed then seed:Remove() end
                route.resources = resources
            end
            state.routes[#state.routes + 1] = route
            local area = logistics.Zone(base, workerReady(base, route.workers[1]).inst)
            route.work_area = area and area.id or ""
            route.sleep_signature = signature(base, route)
        end
    end
    allocateRates(base, state.routes)
    if #state.routes == 0 then return false, "没有可结算的真实路线" end
    base.offscreen = state
    -- EntitySleep is left to the engine. Only the terminal's half-day timer runs.
    return true
end

local function addCost(state, key, count) state.materials[key] = (state.materials[key] or 0) + count end
local function available(base, prefab)
    local n = 0
    for _, source in ipairs(logistics.OffscreenSources(base)) do
        n = n + (source.available and source.available(prefab) or logistics.Available(base, source.inst, prefab))
    end
    return n
end
local function mealFor(base, state, draft, id)
    local worker, choices = workerReady(base, id), {}
    for _, source in ipairs(logistics.OffscreenSources(base)) do
        for _, item in pairs(source.component.slots or source.component.itemslots or {}) do
            local values = logistics.CanWithdrawItem(source.inst,item)
                and require("components/pal_feeder").FoodValues(worker.inst, item)
            if values and values.hunger > 0 then choices[#choices + 1] = { prefab = item.prefab, count = math.ceil(12.5 / values.hunger) } end
        end
    end
    table.sort(choices, function(a, b)
        if (a.prefab == "pc_pal_ration") ~= (b.prefab == "pc_pal_ration") then return a.prefab == "pc_pal_ration" end
        return a.prefab < b.prefab
    end)
    for _, choice in ipairs(choices) do
        if available(base, choice.prefab) - (state.materials[choice.prefab] or 0) - (draft.costs[choice.prefab] or 0) >= choice.count then return choice end
    end
end
local function advance(base, state)
    local half = state.halves + 1
    local draft = { costs = {}, food = {}, routes = {}, nodes = {}, tools = {} }
    local usedNodes, roomReservations = {}, {}
    local rooms = productRooms(base, state)
    local function plan(route)
        local key = product(route)
        local quota = rooms[key] or math.huge
        if state.previous then
            quota = math.min(quota, (state.previous[route.id] or 0) - (state.pending[route.id] or 0))
        end
        if quota <= 0 then return true end
        local ok, destination = routeValid(base, route)
        if not ok then return stopped(state, destination) end
        if not state.waking and not crewOffline(base, route) then return stopped(state, "路线已重新加载，停止摘要结算") end
        if signature(base, route) ~= route.sleep_signature then return stopped(state, "路线已变更") end
        local roomkey = route.destination .. ":" .. route.prefab
        local field = route.source and findFieldBox(base, route)
        local budget = math.min(quota, route.sleep_rate * M.HALF_DAY_SECONDS / 480 + (state.remainders[route.id] or 0))
        local amount = math.floor(budget)
        local room = capacity(base, destination, route.prefab) - (state.room[roomkey] or 0) - (roomReservations[roomkey] or 0)
        if room <= 0 then return true end
        if field then
            local policy = field.components.pal_storage_owner
            local maximum = policy.limit > 0 and policy.limit or field.components.container:GetNumSlots() * 40
            local min = policy.reserve or 0
            local stock = require("palcraft/items").Count(field.components.container, route.prefab)
            local bound = math.max(0, math.min(maximum - min, maximum - stock))
            amount = math.min(amount, bound)
            if bound <= 0 then return true end
        elseif route.source then return stopped(state, "中转箱授权已变更") end
        amount = math.min(amount, room)
        if route.kind == "fish" then
            amount = math.min(amount, route.tool.components.finiteuses:GetUses() - (state.tool_uses[route.tool] or 0))
            if amount <= 0 then return true end
        end
        if amount > 0 then
            local yielded, nodecount, resourceRemaining, smallest = 0, 0, false, math.huge
            for _, node in ipairs(route.resources or {}) do
                local inst, output = node.inst, node.yield or 0
                if not state.nodes[inst] and not usedNodes[inst] and nodeAvailable(inst, route.kind)
                    and nodeState(inst, route.kind) == node.workleft and canWorkNode(base, route, inst) then
                    resourceRemaining = true
                    smallest = math.min(smallest, output)
                    if yielded + output <= amount then
                        yielded = yielded + output
                        nodecount = nodecount + 1
                        usedNodes[inst] = true
                        draft.nodes[#draft.nodes + 1] = { inst = inst, workleft = node.workleft, output = output, route = route, plant_point = node.plant_point }
                    end
                end
            end
            if yielded <= 0 and (not resourceRemaining or math.min(room, quota) < smallest) then return true end
            amount = yielded
            for _, id in ipairs(amount > 0 and route.workers or {}) do
                local key = tostring(half) .. ":" .. id
                if not state.dedup[key] and not draft.food[key] then
                    local meal = mealFor(base, state, draft, id)
                    if not meal then return stopped(state, "缺少适口口粮，保留底线不取用") end
                    draft.food[key] = { id = id, count = meal.count }
                    draft.costs[meal.prefab] = (draft.costs[meal.prefab] or 0) + meal.count
                end
            end
            for prefab, count in pairs(route.inputs or {}) do
                draft.costs[prefab] = (draft.costs[prefab] or 0) + count * nodecount
            end
            if route.tool then
                local uses = nodecount
                draft.tools[route.tool] = (draft.tools[route.tool] or 0) + uses
                if route.tool.components.finiteuses:GetUses() < (state.tool_uses[route.tool] or 0) + draft.tools[route.tool] then return stopped(state, "工具耐久不足") end
            end
            draft.routes[#draft.routes + 1] = { route = route, amount = amount, roomkey = roomkey, remainder = budget - amount }
            roomReservations[roomkey] = (roomReservations[roomkey] or 0) + amount
        else draft.routes[#draft.routes + 1] = { route = route, amount = 0, roomkey = roomkey, remainder = budget } end
        if key then rooms[key] = rooms[key] - amount end
        return true
    end
    for _, route in ipairs(state.routes) do
        if not plan(route) then return false end
    end
    if #draft.routes == 0 then return stopped(state, "库存已达标或资源不足，停止离屏结算") end
    local deposits = {}
    for _, route in ipairs(state.routes) do
        local count = state.pending[route.id] or 0
        for _, row in ipairs(draft.routes) do if row.route == route then count = count + row.amount end end
        if count > 0 then deposits[#deposits + 1] = { destination = route.destination, prefab = route.prefab, amount = count } end
    end
    local canstore, reason = logistics.ValidateDeposits(base, deposits)
    if not canstore then return stopped(state, reason) end
    for prefab, count in pairs(draft.costs) do
        if available(base, prefab) < count + (state.materials[prefab] or 0) then return stopped(state, "口粮、树种或原料已达保留底线") end
    end
    for _, row in ipairs(draft.routes) do
        local route = row.route
        state.pending[route.id] = (state.pending[route.id] or 0) + row.amount
        state.room[row.roomkey] = (state.room[row.roomkey] or 0) + row.amount
        state.remainders[route.id] = math.max(0, row.remainder)
    end
    for _, node in ipairs(draft.nodes) do state.nodes[node.inst] = node state.node_order[#state.node_order + 1] = node end
    for key, meal in pairs(draft.food) do state.dedup[key], state.food[meal.id] = true, (state.food[meal.id] or 0) + meal.count end
    for prefab, count in pairs(draft.costs) do addCost(state, prefab, count) end
    for tool, uses in pairs(draft.tools) do state.tool_uses[tool] = (state.tool_uses[tool] or 0) + uses end
    state.halves = half
    return true
end

function M.TickOffscreen(base_inst, dt)
    local base = terminal(base_inst)
    local state = base and base.offscreen
    if not state or state.committed or state.committing or state.stopped then return false end
    dt = tonumber(dt) or 0
    if dt < 0 or dt ~= dt or dt == math.huge then return false end
    state.elapsed = state.elapsed + dt
    local due = math.floor(state.elapsed / M.HALF_DAY_SECONDS)
    while state.halves < due and not state.stopped do if not advance(base, state) then break end end
    return not state.stopped
end

local function validateBatch(base,batch,state)
    if base.offscreen ~= batch or base.removed or not valid(base.inst) or next(base.alife_agents or {}) then
        return false,"离屏批次已更换或现场已接管"
    end
    for _, route in ipairs(state.routes) do
        if (state.pending[route.id] or 0) > 0 then
            local ok, reason = routeValid(base, route)
            if not ok or signature(base, route) ~= route.sleep_signature then return false, ok and "路线已变更" or reason end
            if route.source and not findFieldBox(base, route) then return false, "中转箱已失效" end
        end
    end
    for _, node in ipairs(state.node_order) do
        if not nodeAvailable(node.inst, node.route.kind) or nodeState(node.inst, node.route.kind) ~= node.workleft
            or not canWorkNode(base, node.route, node.inst) then return false, "资源已变化或超出工作范围" end
        if node.plant_point then
            local seed = SpawnPrefab("pinecone")
            local canplant = seed and seed.components.deployable and seed.components.deployable:CanDeploy(Vector3(node.plant_point.x, node.plant_point.y, node.plant_point.z), nil, workerReady(base, node.route.workers[1]).inst)
            if seed then seed:Remove() end
            if not canplant then return false, "补种落点已被占用" end
        end
    end
    for tool,uses in pairs(state.tool_uses) do
        if not valid(tool) or not tool.components.finiteuses or tool.components.finiteuses:GetUses() < uses then return false, "工具耐久不足" end
    end
    local deposits = {}
    for _, route in ipairs(state.routes) do
        if (state.pending[route.id] or 0) > 0 then deposits[#deposits + 1] = { destination = route.destination, prefab = route.prefab, amount = state.pending[route.id] } end
    end
    return logistics.ValidateDeposits(base,deposits)
end

-- A later delivery may fail after this one merged into an existing stack.
-- Track only the observed increase on the exact item; never debit a namesake.
local function deposit(box,parcel,amount,receipts)
    local bag, before = box.components.container, {}
    local prefab = parcel.prefab
    for _, item in pairs(bag.slots) do
        if item.prefab == prefab then before[item] = logistics.Quantity(item) end
    end
    local given = bag:GiveItem(parcel,nil,nil,false)
    if not valid(box) or box.components.container ~= bag then return false end
    local gained, delta = {}, 0
    for _, item in pairs(bag.slots) do
        if item.prefab == prefab and (item == parcel or before[item]) then
            local after = logistics.Quantity(item)
            local added = after - (before[item] or 0)
            if added > 0 then
                delta = delta + added
                gained[#gained+1] = {box=box,bag=bag,item=item,after=after,added=added,prefab=prefab}
            end
        end
    end
    if delta > amount then return false end
    for _, row in ipairs(gained) do receipts[#receipts+1] = row end
    return given and delta == amount
end

local function undoDeposits(base,receipts)
    for i=#receipts,1,-1 do
        local row = receipts[i]
        if valid(row.box) and row.box.components.container == row.bag
            and logistics.Find(base,logistics.ID(row.box)) == row.box
            and logistics.CanWithdrawItem(row.box,row.item) and row.item.prefab == row.prefab
            and logistics.Quantity(row.item) == row.after then
            local item = items.DetachFrom(row.bag,row.item,row.added)
            if item then items.Drop(item,base.inst) end
        end
    end
end

function M.WakeAndCommit(base_inst, now_time)
    local base = terminal(base_inst)
    local state = base and base.offscreen
    if not state or state.committed or state.committing or state.waking then return false, "NO_PENDING_SUMMARY" end
    local batch = state
    now_time = tonumber(now_time) or now()
    state.waking = true
    M.TickOffscreen(base, math.max(0, now_time - state.started - state.elapsed))
    state.elapsed = math.max(state.elapsed, now_time - state.started)
    state.committing = true
    -- Stock may have been delivered or a target lowered while the batch slept.
    -- Re-plan only the uncommitted work, so meals, seed costs and tool uses
    -- follow the remaining whole nodes instead of charging discarded routes.
    for _, room in pairs(productRooms(base, state)) do
        if room < 0 then
            local original = state
            state = newBatch(original.started)
            state.waking, state.committing, state.elapsed = true, true, original.elapsed
            state.routes, state.previous = original.routes, original.pending
            for _ = 1, original.halves do
                if not advance(base, state) then break end
            end
            break
        end
    end
    local function abort(reason)
        if base.offscreen ~= batch then return false, reason end
        base.offscreen = nil
        base.offscreen_summary = { days = state.elapsed / 480, received = {}, reason = reason, committed = false }
        return false, reason
    end
    local canstore, reason = validateBatch(base,batch,state)
    if not canstore then return abort(reason) end
    local escrow = logistics.Extract(logistics.OffscreenSources(base), state.materials)
    if not escrow then return abort("口粮或原料已变化，未扣材料") end
    -- Detaching food dispatches synchronous callbacks. Revalidate before
    -- harvesting a real node, while every input can still be returned.
    if #escrow > 0 then
        canstore,reason = validateBatch(base,batch,state)
        if canstore then
            for _, room in pairs(productRooms(base,state)) do
                if room < 0 then canstore,reason = false,"补库需求已变化" break end
            end
        end
        if not canstore then
            logistics.Rollback(escrow)
            return abort(reason)
        end
    end
    local output, totals, routeTotals, deposited = {}, {}, {}, {}
    -- Everything above is reversible. From here a synchronous commit consumes each
    -- real node once and captures its actual vanilla loot, never synthesizing ore.
    state.committed = true
    local ok, err = pcall(function()
        for _, node in ipairs(state.node_order) do
            local inst, route = node.inst, node.route
            local collector = workerReady(base, route.workers[1]).inst
            local before, caught = {}, {}
            for _, item in pairs(collector.components.inventory.itemslots) do before[item] = logistics.Quantity(item) end
            local dropper = inst.components.lootdropper
            local original = dropper and dropper.SpawnLootPrefab
            if original then
                dropper.SpawnLootPrefab = function(component, ...)
                    local item = original(component, ...)
                    if item and item.prefab == route.prefab then output[#output + 1] = { item = item, route = route } caught[item] = true end
                    return item
                end
            end
            local done, failure = pcall(function()
                if route.kind == "chop" or route.kind == "mine" then inst.components.workable:WorkedBy(collector, node.workleft)
                elseif route.kind == "fish" then
                    if not require("palcraft/field_skills").Fish(collector,inst,route.tool) then error("钓鱼失败") end
                    state.tool_uses[route.tool] = nil
                elseif route.kind == "apiary" then
                    if not base:CanUseFacility(collector, inst, "apiary") then error("蜂箱已不可用", 0) end
                    local harvested = require("palcraft/field_skills").HarvestBee(collector, inst, function(item)
                        output[#output + 1] = { item = item, route = route } caught[item] = true
                    end)
                    if not harvested then error("蜂箱采收失败，已退回本批口粮", 0) end
                    require("palcraft/field_skills").TendGarden(collector, inst)
                else inst.components.pickable:Pick(collector) end
            end)
            if dropper then dropper.SpawnLootPrefab = original end
            if not done then error(failure) end
            for _, item in pairs(collector.components.inventory.itemslots) do
                local gained = item.prefab == route.prefab and logistics.Quantity(item) - (before[item] or 0) or 0
                if gained > 0 and not caught[item] then
                    local parcel = items.DetachFrom(collector.components.inventory,item,gained)
                    if parcel then output[#output + 1] = { item = parcel, route = route } end
                end
            end
            if node.plant_point then
                local seed
                for _, row in ipairs(escrow) do
                    if valid(row.item) and row.item.prefab == "pinecone" then seed = require("palcraft/items").TakeOne(row.item) break end
                end
                if not seed or not seed.components.deployable:Deploy(Vector3(node.plant_point.x, node.plant_point.y, node.plant_point.z), workerReady(base, route.workers[1]).inst) then
                    if seed and seed:IsValid() then require("palcraft/items").Drop(seed, base.inst) end
                    error("补种被阻止，实际产物保留在林区")
                end
                logistics.Record(base, "used", "pinecone", 1)
            end
        end
        for tool, uses in pairs(state.tool_uses) do if valid(tool) then tool.components.finiteuses:Use(uses) end end
        for _, row in ipairs(output) do
            local box, item = logistics.Find(base, row.route.destination), row.item
            if valid(item) then
                local quota = math.max(0, (state.pending[row.route.id] or 0) - (routeTotals[row.route.id] or 0))
                local quantity = math.min(logistics.Quantity(item), quota)
                local accepted, room = logistics.Accepts(base, box, item)
                local parcel = accepted and quantity > 0 and room >= quantity and not item.components.inventoryitem.owner
                    and items.TakeAmount(item,quantity)
                if parcel and deposit(box,parcel,quantity,deposited) then
                    totals[row.route.prefab] = (totals[row.route.prefab] or 0) + quantity
                    routeTotals[row.route.id] = (routeTotals[row.route.id] or 0) + quantity
                elseif quantity > 0 then
                    if parcel and valid(parcel) and not parcel.components.inventoryitem.owner then items.Drop(parcel,base.inst) end
                    error("入库被阻止，已撤销本批仓库入账")
                end
            end
        end
    end)
    if ok then logistics.ConsumeEscrow(escrow, base)
    else
        undoDeposits(base,deposited)
        logistics.Rollback(escrow)
        totals = {}
    end
    for prefab, count in pairs(totals) do logistics.Record(base, "received", prefab, count) end
    if ok then
        local growth = logistics.Optional("pal_growth")
        if growth and growth.AddXp then for id, meals in pairs(state.food) do local worker = workerReady(base, id) if worker then growth.AddXp(worker.inst, math.min(45, meals * 2), "contribution") end end end
    end
    local reason = state.reason
    if not ok then reason = tostring(err) end
    base.offscreen_summary = { days = state.elapsed / 480, halves = state.halves, received = totals,
        food = ok and logistics.Copy(state.food) or {}, committed = ok, reason = reason }
    base.offscreen = nil
    base.inst:PushEvent("pal_offscreen_summary", base.offscreen_summary)
    return ok, logistics.Copy(base.offscreen_summary)
end

function M.Save(base_inst)
    local base, refs = terminal(base_inst), {}
    local state = base and base.offscreen
    if not state or state.committed then return nil, refs end
    local saved = {}
    for _, key in ipairs({ "elapsed", "halves", "pending", "food", "materials", "dedup", "room", "remainders", "stopped", "reason" }) do saved[key] = logistics.Copy(state[key]) end
    saved.elapsed = math.max(saved.elapsed or 0, now() - state.started)
    saved.routes, saved.node_order, saved.tool_uses = {}, {}, {}
    local function ref(inst)
        if valid(inst) then refs[#refs + 1] = inst.GUID return inst.GUID end
    end
    for _, route in ipairs(state.routes) do
        local row = {}
        for _, key in ipairs({ "id", "kind", "prefab", "workers", "destination", "source", "managed", "inputs",
            "open", "bare_rate", "work_area", "sleep_signature", "sleep_rate", "production_goal", "production_token" }) do
            row[key] = logistics.Copy(route[key])
        end
        row.sign, row.tool, row.resources = ref(route.sign), ref(route.tool), {}
        for _, resource in ipairs(route.resources) do
            local guid = ref(resource.inst)
            if guid then row.resources[#row.resources + 1] = { guid = guid, yield = resource.yield, workleft = resource.workleft, plant_point = logistics.Copy(resource.plant_point) } end
        end
        saved.routes[#saved.routes + 1] = row
    end
    for _, node in ipairs(state.node_order) do
        saved.node_order[#saved.node_order + 1] = { guid = ref(node.inst), workleft = node.workleft, output = node.output, route = node.route.id, plant_point = logistics.Copy(node.plant_point) }
    end
    for tool, uses in pairs(state.tool_uses) do local guid = ref(tool) if guid then saved.tool_uses[guid] = uses end end
    return saved, refs
end
function M.Load(base_inst, saved, ents)
    local base = terminal(base_inst)
    if not base or type(saved) ~= "table" then return false end
    local state, routes = {}, {}
    for _, key in ipairs({ "elapsed", "halves", "pending", "food", "materials", "dedup", "room", "remainders", "stopped", "reason" }) do state[key] = logistics.Copy(saved[key]) end
    state.started, state.routes, state.nodes, state.node_order, state.tool_uses = now() - (state.elapsed or 0), {}, {}, {}, {}
    local function entity(guid) return guid and ents[guid] and ents[guid].entity end
    for _, row in ipairs(saved.routes or {}) do
        local route = logistics.Copy(row)
        route.sign, route.tool, route.resources = entity(row.sign), entity(row.tool), {}
        for _, resource in ipairs(row.resources or {}) do
            local inst = entity(resource.guid)
            if not inst then return false end
            route.resources[#route.resources + 1] = { inst = inst, workleft = resource.workleft, yield = resource.yield, plant_point = resource.plant_point }
        end
        state.routes[#state.routes + 1], routes[route.id] = route, route
    end
    allocateRates(base, state.routes, true)
    for _, row in ipairs(saved.node_order or {}) do
        local inst = entity(row.guid)
        if not inst or not routes[row.route] then return false end
        local node = { inst = inst, workleft = row.workleft, output = row.output, route = routes[row.route], plant_point = row.plant_point }
        state.nodes[inst], state.node_order[#state.node_order + 1] = node, node
    end
    for guid, uses in pairs(saved.tool_uses or {}) do local tool = entity(guid) if not tool then return false end state.tool_uses[tool] = uses end
    base.offscreen = state
    return true
end
local function position(inst)
    local x, _, z = inst.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function identity(pet) return pet.components.pal_genetics.id end
local function ground(x,z)
    local map = TheWorld.Map
    return map:IsPassableAtPoint(x,0,z) and not map:IsOceanAtPoint(x,0,z)
        and not (map.IsPointNearHole and map:IsPointNearHole(Vector3(x,0,z)))
end
local function safe(x,z)
    if not ground(x,z) then return false end
    for _, e in ipairs(TheSim:FindEntities(x,0,z,12,nil,{"INLIMBO"},{"wall","fire","epic","burning"})) do
        local p = position(e)
        if e:HasTag("epic") or (p.x-x)^2+(p.z-z)^2 <= 4 then return false end
    end
    return true
end
function M.Landing(p)
    local origin = Vector3(p.x,0,p.z)
    local function check(q) return safe(q.x,q.z) end
    if FindWalkableOffset then
        for _, radius in ipairs({.5, 3, 6, 10}) do
            local offset = FindWalkableOffset(origin,0,radius,12,true,true,check)
            if offset and safe(p.x+offset.x,p.z+offset.z) then
                return Vector3(p.x+offset.x,0,p.z+offset.z)
            end
        end
    end
    if check(origin) then return origin end
end

local function clearSegment(p,q)
    local n = math.ceil(math.sqrt((q.x-p.x)^2+(q.z-p.z)^2))
    for i = 1,n-1 do
        if not ground(p.x+(q.x-p.x)*i/n,p.z+(q.z-p.z)*i/n) then return false end
    end
    return true
end
local function project(path,p)
    local best, arc, walked = math.huge,0,0
    for i = 2,#path do
        local u,v = path[i-1],path[i]
        local dx,dz = v.x-u.x,v.z-u.z
        local length = math.sqrt(dx*dx+dz*dz)
        if length > 0 then
            local t = math.min(1,math.max(0,((p.x-u.x)*dx+(p.z-u.z)*dz)/length^2))
            local d = (u.x+t*dx-p.x)^2+(u.z+t*dz-p.z)^2
            if d < best then best,arc = d,walked+t*length end
            walked = walked+length
        end
    end
    return walked > 0 and arc/walked or 0, best
end

-- A completed outbound leg is authoritative in both directions. Do not
-- overwrite it with a partial leg after waking in the middle of a journey.
function M.RecordOnlineStep(base,pet,finish)
    base = terminal(base)
    local w, id, p = pet.components.pal_worker,identity(pet),position(pet)
    if not base or not id or w.virtual or not ground(p.x,p.z) then return false end
    local graph = base.alife_graph
    local route = graph[id] or {}
    graph[id] = route
    if route.resuming then
        if finish then route.resuming = nil end
        return false
    end
    local path = route.recording or {}
    route.recording = path
    if path[1] and not clearSegment(path[#path],p) then
        if not route.previous or not clearSegment(path[#path],route.previous) or not clearSegment(route.previous,p) then
            route.recording = nil
            return false
        end
        core.RecordWaypoint(path,route.previous.x,route.previous.z,0)
    end
    route.previous = p
    local last = path[#path]
    if last then
        local d = math.sqrt((last.x-p.x)^2+(last.z-p.z)^2)
        while d > core.WAYPOINT_STEP+1 do
            local t = core.WAYPOINT_STEP/d
            core.RecordWaypoint(path,last.x+(p.x-last.x)*t,last.z+(p.z-last.z)*t,0)
            last,d = path[#path],d-core.WAYPOINT_STEP
        end
    end
    local added = core.RecordWaypoint(path,p.x,p.z,finish and 0 or nil)
    if finish and #path > 1 then
        route.path, route.recording = path,nil
    end
    return added
end

local function manifest(pet)
    local c = pet.components
    local cargo, holder
    for _, bag in ipairs({c.inventory,c.container}) do
        for _, item in pairs(bag.itemslots or bag.slots) do
            if item ~= c.pal_worker.work_tool then
                local delivery = c.pal_worker.tribute_delivery
                local sealed = delivery and item._pal_tribute and delivery.id == item._pal_tribute.id
                if cargo or not sealed and item._alife_route ~= identity(pet) then return false end
                cargo,holder = item,bag
            end
        end
    end
    return true,cargo,holder
end
local capturing = setmetatable({}, { __mode = "k" })
function M.CanVirtualize(pet)
    if not valid(pet) or capturing[pet] then return false end
    local c = pet.components
    local w,pack = c.pal_worker,c.container
    if not w or w.standby or w.followonly or w.scavenge or w.quick or w.returning or w.pending_release
        or w._unloading or w._loading_relay
        or not w:CanTakeOrder() or c.health:GetPercent() <= .15 or (w.hit_until or 0) > now()
        or pet._pal_evolving or pet._pal_reviving or pet:HasTag("frozen") or pet:HasTag("burning")
        or c.pal_sanity.invalid and not w.virtual
        or pack and (pack.IsOpen and pack:IsOpen() or pack.openlist and next(pack.openlist))
        or pet.sg and pet.sg.HasStateTag and (pet.sg:HasStateTag("hit") or pet.sg:HasStateTag("frozen")) then return false end
    local role = w.plan and w.plan.role
    if role == "auto" then role = w.job and policy.Stations[w.job.kind] and w.job.kind or w.productive_role end
    local ok, item, holder = manifest(pet)
    if not ok then return false end
    -- Committed cargo still needs a handoff even if new gathering is disabled.
    if not item and role and role ~= "guard" and not w.tribute_delivery and not M.CanProduce(pet, role) then return false end
    return true, item, holder
end

local function capture(a, pet)
    local ok,item,bag = manifest(pet)
    if not ok or a.escrow or capturing[pet] then return false end
    if not item then return true end
    local w = pet.components.pal_worker
    local base = valid(w.base) and terminal(w.base)
    if not base or base.removed then return false end
    local owner, plan, job = pet.components.pal_companion.owner, w.plan, w.job
    local agent, virtual = base.alife_agents[a.id], w.virtual
    if virtual and agent ~= a then return false end
    local perish = item.components.perishable
    local meta = { record = item.GetSaveRecord and item:GetSaveRecord(), tribute = logistics.Copy(item._pal_tribute),
        remaining = perish and perish.perishremainingtime, spoiled = perish and perish.onperishreplacement,
        aroma = item._pal_camp_aroma, bag = bag == pet.components.container }
    local slot = { item_id = item.prefab,count = logistics.Quantity(item),meta = meta }
    local index = bag:GetItemSlot(item)
    capturing[pet] = true
    local success,removed = pcall(items.DetachFrom,bag,item)
    capturing[pet] = nil
    if success and not removed then return false end
    -- itemlose can revoke membership, detach a proxy or give the item to a
    -- different owner. Never hide the worker or serialize stale quantities.
    local function rollback()
        if valid(item) and not item.components.inventoryitem.owner then
            if not valid(pet) or not bag:GiveItem(item,index,nil,false) then
                if valid(item) then items.Drop(item,valid(pet) and pet or base.inst) end
            end
        end
        if not success then error(removed,0) end
        return false
    end
    if not success or removed ~= item or not valid(item) or item.components.inventoryitem.owner
        or item.prefab ~= slot.item_id or logistics.Quantity(item) ~= slot.count
        or not meta.tribute and item._alife_route ~= a.id or not valid(pet) or identity(pet) ~= a.id
        or not valid(base.inst) or base.removed or w.base ~= base.inst or not base.workers[pet]
        or w.virtual ~= virtual or base.alife_agents[a.id] ~= agent or w.job ~= job or w.plan ~= plan
        or pet.components.pal_companion.owner ~= owner
        or not base:IsMember(owner) and not (virtual and w.pending_release)
        or not virtual and (not M.CanVirtualize(pet) or w:Cargo())
        or not core.MoveToEscrow(slot,a) then return rollback() end
    item:Remove()
    return true
end
local function spawnLot(lot)
    local meta = lot.meta or {}
    local item
    if meta.record and SpawnSaveRecord then item = SpawnSaveRecord(meta.record)
    else item = SpawnPrefab(lot.item_id) end
    if not item then return end
    if meta.aroma then require("palcraft/field_skills").TagAroma(item) end
    if meta.tribute and not item._pal_tribute and not item:SetTribute(meta.tribute) then item:Remove() return end
    local stack = item.components.stackable
    if stack and stack.SetStackSize then stack:SetStackSize(lot.count)
    elseif stack then stack.count = lot.count
    elseif lot.count ~= 1 then item:Remove() return end
    local perish = item.components.perishable
    if perish and meta.remaining then perish.perishremainingtime = meta.remaining end
    return item
end
-- GiveItem emits itemget before returning. Do not expose the same escrow
-- to a nested wake/detach while the first transfer is still reversible.
local restoring = setmetatable({}, { __mode = "k" })
local function restore(a,pet)
    if restoring[a] then return false end
    if not a.escrow then return true end
    local lot = a.escrow
    local bag = pet.components.inventory
    if lot.meta and lot.meta.bag then bag = pet.components.container end
    if not bag then return false end
    local item = spawnLot(lot)
    if not item then return false end
    item._alife_route = identity(pet)
    -- Never let a partial stack merge commit half of a lot.
    local slot
    for i = 1,bag:GetNumSlots() do
        if not bag:GetItemInSlot(i) and (not bag.CanTakeItemInSlot or bag:CanTakeItemInSlot(item,i)) then slot = i break end
    end
    if not slot or bag.AcceptsStacks and not bag:AcceptsStacks() and lot.count > 1 then
        item:Remove()
        return false
    end
    local transfer = {}
    restoring[a] = transfer
    local ok,accepted = pcall(bag.GiveItem,bag,item,slot,nil,false)
    restoring[a] = nil
    if transfer.landing then
        -- ReleaseAll has already shown the pet and retired this agent.
        if valid(item) and not item.components.inventoryitem.owner then
            item.Transform:SetPosition(transfer.landing.x,0,transfer.landing.z)
        end
        if not ok then error(accepted,0) end
        return false
    end
    if not ok or not accepted then
        if not valid(item) or item.components.inventoryitem.owner or bag:GetItemInSlot(slot) == item then
            a.escrow = nil
        else item:Remove() end
        if not ok then error(accepted,0) end
        return false
    end
    a.escrow = nil
    return true,function()
        if not valid(item) or item.components.inventoryitem.owner ~= pet
            or logistics.Quantity(item) ~= lot.count or not items.DetachFrom(bag,item) then return end
        item:Remove()
        a.escrow = lot
    end
end

local function hide(pet)
    local w = pet.components.pal_worker
    w:ForgetDecisions()
    w.virtual = true
    pet.components.pal_sanity.invalid = true
    w:CancelJob()
    if pet.components.locomotor then pet.components.locomotor:Stop() end
    if pet.brain and pet.brain.Stop then pet.brain:Stop() end
    if pet.Physics and pet.Physics.SetActive then pet.Physics:SetActive(false) end
    pet:AddTag("NOCLICK")
    if pet.Hide then pet:Hide() end
end

-- An old caller may still pass a loaded flag. Only restored goods count.
function M.DisplayCargo(pet)
    require("palcraft/motion_slots").RefreshCargo(pet)
end
local function teleport(pet,p)
    if pet.Physics and pet.Physics.Teleport then pet.Physics:Teleport(p.x,0,p.z)
    else pet.Transform:SetPosition(p.x,0,p.z) end
end

function M.VirtualizeAgent(base,pet,players)
    base = terminal(base)
    local ok,item = M.CanVirtualize(pet)
    if not ok or base.offscreen or base.removed then return false end
    local w,id = pet.components.pal_worker,identity(pet)
    if w.base ~= base.inst or w.virtual or not base:IsMember(pet.components.pal_companion.owner) then return false end
    local route = base.alife_graph[id]
    local role = w.plan and w.plan.role
    if role == "auto" then role = w.job and policy.Stations[w.job.kind] and w.job.kind or w.productive_role end
    local path = route and route.path
    local p = position(pet)
    if w.tribute_delivery then
        local king = w.tribute_delivery.king
        if not valid(king) or not item or not item._pal_tribute then return false end
        local goal = position(king)
        if not clearSegment(p,goal) then return false end
        role,path = "tribute",{p,goal}
    elseif policy.Stations[role] then
        local target = not item and base:StationTarget(pet,role)
        if not target or core.EvaluateLOD(position(target),players,0,true) == 0 then return false end
        p,path = position(target),nil
    elseif not role or role ~= "guard" and (not path or not w.route_open) then return false end
    local phase,distance = project(path or {},p)
    if role ~= "guard" and not policy.Stations[role] and distance > core.WAYPOINT_STEP^2 then return false end
    local a = base.alife_agents[id] or { id = id }
    if not capture(a,pet) then return false end
    a.lod,a.pos,a.phase,a.role,a.waypoints = 1,p,phase,role,path
    a.stationary = policy.Stations[role]
    a.durations = a.stationary and {working=core.LOD1_TICK} or role == "fish" and {working=8} or nil
    if role == "fish" then
        a.rate = rate(base,{id=id..":fish",bare_rate=24})
        a.capacity = w:Capacity()
    end
    a.speed = pet.components.locomotor.walkspeed or 4
    a.state = item and "carrying_a_to_b" or phase > 0 and "returning_b_to_a" or "working"
    a.route_pos,a.schedule,a.progress = nil,nil,0
    a.absent,a.pending = 0,0
    if route then route.recording = nil end
    base.alife_agents[id] = a
    hide(pet)
    if a.stationary then teleport(pet,p) end
    return true,a
end
-- Keep the physical journey on the recorded shore as well. Native pathfinding
-- handles dynamic obstacles between adjacent breadcrumbs and the final target.
function M.RoutePoint(w,job,goal)
    local path = job.alife_path
    if not path then return goal end
    local pos = position(w.inst)
    while path[job.alife_index] do
        local q = path[job.alife_index]
        if (pos.x-q.x)^2+(pos.z-q.z)^2 > 9 then
            return Vector3(q.x,0,q.z)
        end
        job.alife_index = job.alife_index+job.alife_direction
        w.lastdistance,w.lastmove = nil,now()
    end
    job.alife_path = nil
    return goal
end

local function resume(base,pet,a)
    local w,sg = pet.components.pal_worker,pet.sg
    local state = a.schedule or a.state
    local motion
    if state == "sleeping" or state == "spa" or state == "sheltering" then
        w.rest_requested = true
        -- RecoveryStep must acquire a real seat before entering pal_resting.
        -- A full facility can instead leave us walking to the next one.
        w:RecoveryStep()
    elseif state == "eating" then motion = "eat"
    else
        local job = base:JobFor(pet)
        local exclusive = job and job.kind ~= "guard" and job.kind ~= "deliver"
        local reserved = exclusive and base:Reserve(job.target,pet)
        if job and (not exclusive or reserved) and w:Assign(job) then
            local lease = w._work_lease
            local p = job.seed_source and job.seed_source:GetPosition() or lease and lease.slot or job.point or job.target:GetPosition()
            local here = position(pet)
            if a.waypoints and not job.seed_source and
                (a.state == "carrying_a_to_b" or a.state == "returning_b_to_a") then
                local forward = a.state == "carrying_a_to_b"
                local dist = a.phase*core.PolylineLength(a.waypoints)
                local walked = 0
                for i=2,#a.waypoints do
                    local prev,q = a.waypoints[i-1],a.waypoints[i]
                    walked = walked + math.sqrt((prev.x-q.x)^2+(prev.z-q.z)^2)
                    if walked >= dist then
                        job.alife_path,job.alife_direction = a.waypoints,forward and 1 or -1
                        job.alife_index = forward and i or i-1
                        p = M.RoutePoint(w,job,p)
                        break
                    end
                end
            end
            if pet.FacePoint then pet:FacePoint(p.x,0,p.z) end
            local arrival = lease and not job.alife_path and not job.seed_source and lease.arrival or 3
            if (p.x-here.x)^2+(p.z-here.z)^2 > arrival^2 then
                pet.components.locomotor:GoToPoint(p,nil,true)
                if arrival < 3 then pet.components.locomotor.arrive_dist = arrival end
                motion = "walk"
            elseif not job.seed_source and not job.alife_path then
                w.working,motion = true,"work"
                if job.kind == "cool" then w:SetCooler(job.target) end
            end
        elseif reserved then
            base:ReleaseTarget(job.target,pet)
        end
    end
    if motion and sg then
        local states = sg.sg and sg.sg.states
        if states and not states[motion] then motion = "idle" end
        if not states or states[motion] then sg:GoToState(motion) end
    end
    if w:Cargo() then
        M.DisplayCargo(pet,true)
        pet:PushEvent("pal_cargo_changed",{item=w:Cargo()})
        if pet.components.talker and (a.greet or 0) <= now() then
            pet.components.talker:Say("借过，送货回营！")
            a.greet = now()+30
        end
    end
end
local function show(pet,p)
    pet.components.pal_worker.virtual = nil
    pet.components.pal_sanity.invalid = nil
    teleport(pet,p)
    if pet.Physics and pet.Physics.SetActive then pet.Physics:SetActive(true) end
    pet:RemoveTag("NOCLICK")
    if pet.Show then pet:Show() end
    if pet.brain and pet.brain.Start then pet.brain:Start() end
end

local flush
local function prepareWake(base,pet,a)
    local w = pet.components.pal_worker
    if restoring[a] or capturing[pet] or w._unloading or w._loading_relay then return end
    flush(base,pet,a)
    local p = M.Landing(a.pos)
    if not p then return end
    local ok,undo = restore(a,pet)
    if ok then return p,undo end
end

local function wake(base,pet,a,p,intercept)
    if a.stationary then pet.components.pal_worker:CancelJob() end
    pet.components.pal_worker:ExitRoutine()
    a.lod = 0
    local route = base.alife_graph[a.id]
    if route then route.resuming = pet.components.pal_worker:Cargo() ~= nil end
    show(pet,p)
    if not intercept and not pet.components.pal_worker.pending_release
        and base:IsMember(pet.components.pal_companion.owner) then resume(base,pet,a) end
end

function M.MaterializeAgent(base,pet,a,intercept)
    base = terminal(base)
    if not a or a.lod == 0 or base.alife_agents[identity(pet)] ~= a then return false end
    local p = prepareWake(base,pet,a)
    if not p then return false end
    if a.stationary then pet.components.pal_worker:SetCooler(nil) end
    wake(base,pet,a,p,intercept)
    return true
end

-- Terminal removal cannot leave a hidden worker or a lot owned by a dead base.
function M.ReleaseAll(base)
    for id,a in pairs(base.alife_agents) do
        local pet = registry.Pal(id)
        local transfer = restoring[a]
        if valid(pet) and not transfer and not capturing[pet] and not pet.components.pal_worker._unloading
            and not pet.components.pal_worker._loading_relay then
            flush(base,pet,a)
        end
        if valid(pet) and a.stationary then pet.components.pal_worker:CancelJob() end
        if a.lod ~= 0 then
            local p = M.Landing(a.pos) or position(base.inst)
            if transfer then
                -- The live object is inside GiveItem. Its caller owns both
                -- acceptance and fallback; do not spawn another copy below.
                transfer.landing, a.escrow = p, nil
            end
            if valid(pet) then
                if not transfer then restore(a,pet) end
                pet.components.pal_worker:ExitRoutine()
                show(pet,p)
            end
            if a.escrow then
                local cargo = spawnLot(a.escrow)
                if cargo then teleport(cargo,p) a.escrow = nil end
            end
        end
    end
    base.alife_agents,base.alife_graph = {},{}
end

-- Stage only reversible inventory transfers until every squad member is ready.
function M.Detach(pet,batch,requested_mode)
    local w = pet.components.pal_worker
    local base = valid(w.base) and terminal(w.base)
    if not base then w:SetCooler(nil) return true end
    local id = identity(pet)
    if not id then return true end
    local a = base.alife_agents[id]
    local p,undo
    if a and a.lod ~= 0 then
        p,undo = prepareWake(base,pet,a)
        if not p then return false end
        -- Restored escrow might occupy a slot that the requested mode lacks.
        if requested_mode then
            local ok, reason = require("palcraft/pal_skills").CanSetMode(pet, requested_mode)
            if not ok then
                if undo then undo() end
                return false, reason
            end
        end
    end
    local function commit()
        w:SetCooler(nil)
        if p then wake(base,pet,a,p,true) end
        base.alife_agents[id],base.alife_graph[id] = nil,nil
        w.route_open = false
    end
    if batch then batch[#batch+1] = {commit=commit,undo=undo} else commit() end
    return true
end

function M.InterceptAgent(base,pet,actor,order)
    base = terminal(base)
    if not valid(pet) or not valid(actor) or not actor.userid or actor:HasTag("playerghost")
        or actor.userid ~= pet.components.pal_companion.owner and not base:IsMember(actor.userid) then return false end
    local w = pet.components.pal_worker
    local role = type(order) == "table" and order.role
    if not preferences.Allowed(w,role) then return false end
    if w.base ~= base.inst or not base.alife_agents[identity(pet)] or not w:CanTakeOrder() or not role
        or role ~= "auto" and role ~= "stay" and w:Level(role) <= 0
        or order.destination and order.destination ~= "" and not logistics.Find(base,order.destination)
        or order.area and order.area ~= "" and not logistics.ManagedArea(base,registry.Station(order.area)) then return false end
    local mode = role == "guard" and "combat" or role == "auto" and pet.pal_species.default_mode or "work"
    local skills = require("palcraft/pal_skills")
    if role ~= "stay" then
        local ok, reason = skills.CanSetMode(pet, mode)
        if not ok then return false, reason end
    end
    local detached, reason = M.Detach(pet, nil, role ~= "stay" and mode or nil)
    if not detached then return false, reason end
    w:CancelJob()
    w:InterruptRest()
    if role == "stay" then return w:SetStandby(true) end
    w.plan = {role=role,area=order.area or "",destination=order.destination or ""}
    w.last_plan,w.standby = logistics.Copy(w.plan),false
    skills.SetMode(pet,mode)
    local career = pet.components.pal_career
    if career then
        career.profile.duty_role,career.profile.duty_mode = role ~= "auto" and role or nil,role == "auto" and "auto" or "only"
        local station = registry.Station(w.plan.area)
        if station then station.components.pal_workplace:Assign(pet,false)
        elseif career.ClearArea then career:ClearArea() end
    end
    base.nextscan = 0
    base:Dispatch()
    return true
end

local function observe()
    local result = {}
    for _, player in ipairs(AllPlayers or {}) do
        if valid(player) and not player:HasTag("playerghost")
            and not (player.components.health and player.components.health:IsDead()) then
            result[#result+1] = position(player)
        end
    end
    return result
end
local function snapshot(pet)
    local c = pet.components
    local stats = require("palcraft/pal_growth").GetStats(pet)
    local m = {species=pet.pal_species.id, abilities=c.pal_genetics.abilities,
        modifiers=require("palcraft/pal_gear").GetModifiers(pet),
        hunger=c.pal_sanity.hunger, mood=c.pal_sanity.mood, health_percent=c.health:GetPercent(),
        health=c.health.currenthealth,damage=stats.damage,planar_damage=stats.planar_damage,
        faction=stats.faction,element=stats.element}
    local access = require("palcraft/access")
    for station in registry.Stations() do
        if valid(station) and access.CanShare(station,pet) then
            local rest,feeder = station.components.pal_rest,station.components.pal_feeder
            if rest and rest:CanRest(pet) then
                local point = position(station)
                point.id = station.components.pal_workplace.id
                m[rest.spa and "spa" or "bed"] = point
            end
            if feeder and feeder:HasFoodFor(pet) then m.feeder = position(station) end
        end
    end
    return m
end

local function payMeal(base,pet,meal)
    if meal then
        local feeder = require("components/pal_feeder")
        for station in registry.Stations() do
            if valid(station) and station.components.pal_feeder and require("palcraft/access").CanShare(station,pet) then
                local policy = station.components.pal_storage_owner
                local pack = station.components.container
                for _, item in pairs(pack.slots) do
                    if items.Count(pack,item.prefab) > (policy and policy.reserve or 0) then
                        local needs = pet.components.pal_sanity
                        needs.invalid = nil
                        local ok,fed = pcall(feeder.Feed,pet,item)
                        needs.invalid = true
                        if not ok then error(fed) end
                        if fed then return true end
                    end
                end
            end
        end
        return false
    end
    local choice = mealFor(base,{materials={}},{costs={}},identity(pet))
    local cost = choice and logistics.Extract(logistics.OffscreenSources(base),{[choice.prefab]=choice.count})
    if not cost then return false end
    logistics.ConsumeEscrow(cost,base)
    return true
end

local function collect(base,pet,a,pay)
    local w = pet.components.pal_worker
    if a.escrow or w:Cargo() or not w.route_open or not M.CanProduce(pet, a.role) then return false end
    if a.role == "haul" then
        local zone = logistics.Zone(base,pet)
        local job = zone and require("palcraft/outpost").Job(base,pet,zone)
        if not job or not job.outpost or not pay() then return false end
        teleport(pet,position(job.target))
        local loaded, parcel = require("palcraft/outpost").Load(base,pet,job.target)
        if not loaded then return false end
        local cargo = w:Cargo()
        if not cargo or cargo ~= parcel or not w.virtual or base.alife_agents[a.id] ~= a then return false end
        cargo._alife_route = a.id
        return capture(a,pet)
    end
    if not base.nextscan or now() >= base.nextscan then base:Scan() end
    for _, route in ipairs(base:BuildOffscreenRoutes()) do
        if route.workers[1] == a.id and routeValid(base,route) then
            local field = findFieldBox(base,route)
            local dest = logistics.Find(base,route.destination)
            a.rate,a.capacity = rate(base,route),w:Capacity()
            for _, resource in ipairs(route.resources) do
                local node,n = resource.inst,resource.yield
                local key = product(route)
                if (a.credit or 0) < n or capacity(base,dest,route.prefab) < n
                    or route.source and not field or key and base:ProductRoom(key) < n then return false end
                if field then
                    local probe = spawnLot({item_id=route.prefab,count=n})
                    if not probe then return false end
                    local ok,room = logistics.FieldAccepts(base,route.sign,field,probe)
                    probe:Remove()
                    if not ok or room < n then return false end
                end
                if nodeAvailable(node,route.kind) and base:CanReserve(node) then
                    local seed
                    if route.inputs.pinecone then
                        seed = logistics.Extract(logistics.Sources(base),route.inputs)
                        if not seed then return false end
                        local cone = seed[1].item
                        local deploy = cone.components.deployable
                        local origin,canPlant = position(node),false
                        for i=0,23 do
                            local angle,r = i%8*math.pi/4,4+math.floor(i/8)*2
                            local point = Vector3(origin.x+math.cos(angle)*r,0,origin.z+math.sin(angle)*r)
                            if deploy and not require("palcraft/forestry").ProtectedPoint(base,point.x,point.z)
                                and deploy:CanDeploy(point,nil,pet) then canPlant = true break end
                        end
                        if not canPlant or not pet.components.inventory:GiveItem(cone) then
                            logistics.Rollback(seed,pet)
                            return false
                        end
                    end
                    if not pay() then logistics.Rollback(seed,pet) return false end
                    teleport(pet,position(node))
                    w.job = {kind=route.kind,target=node}
                    w.alife_harvest = {prefab=route.prefab,amount=resource.workleft}
                    local ok = w:Complete()
                    w.alife_harvest = nil
                    if seed and valid(seed[1].item) then logistics.Rollback(seed,pet) end
                    if not ok or not w:Cargo() then return false end
                    if route.tool and route.kind ~= "fish" then route.tool.components.finiteuses:Use(1) end
                    w:Cargo()._alife_route = a.id
                    a.credit = a.credit-n
                    return capture(a,pet)
                end
            end
        end
    end
    return false
end
local function unload(base,pet,a)
    if not a.escrow then return false end
    if a.role == "tribute" then
        local worker,companion = pet.components.pal_worker,pet.components.pal_companion
        local player = companion:GetOwnerPlayer()
        local delivery = worker.tribute_delivery
        if not player or not delivery or not valid(delivery.king) or not restore(a,pet) then return false end
        teleport(pet,a.pos)
        if not require("palcraft/pal_world_loop").SubmitTribute(player,worker:Cargo()) then
            capture(a,pet)
            return false
        end
        worker.tribute_delivery = nil
        return true
    end
    local probe = spawnLot(a.escrow)
    if not probe then return false end
    local target, reason = base:StorageFor(probe,pet)
    if not target then pet.components.pal_worker:SetStatus("blocked", reason, "warehouse") end
    probe:Remove()
    if not target or not restore(a,pet) then return false end
    local w = pet.components.pal_worker
    local cargo = w:Cargo()
    if not cargo then return false end
    if not valid(target) then capture(a,pet) return false end
    if target.prefab ~= "fish_box" then teleport(pet,position(target)) end
    local prefab, warehouse = cargo.prefab, base:IsStorage(target)
    local count = w:Unload(base,target)
    if count > 0 and warehouse then
        local totals = base.alife_state.received
        totals[prefab] = (totals[prefab] or 0)+count
    end
    if w:Cargo() then
        if w.virtual and base.alife_agents[a.id] == a then capture(a,pet) end
        return false
    end
    return count > 0
end

local function station(base,pet,a,dt)
    if a.escrow then return unload(base,pet,a) end
    local w = pet.components.pal_worker
    if not M.CanProduce(pet, a.role) then return false end
    if a.role == "cool" then return false end
    if a.role == "plant" and not base:SeedSource() then return false end
    local target = base:StationTarget(pet,a.role)
    if not target then w:CancelJob() return false end
    if w.job and w.job.target ~= target then w:CancelJob() end
    if not w.job then
        if not base:Reserve(target,pet) then return false end
        w.job = {kind=a.role,target=target}
    end
    a.pos = position(target)
    teleport(pet,a.pos)
    local worked = w:StationStep(a.role,target,dt)
    local cargo = w:Cargo()
    if cargo then
        cargo._alife_route = a.id
        if not capture(a,pet) then return false end
        return unload(base,pet,a)
    end
    return worked
end
function M.Init(base,saved)
    saved = saved or {}
    base.alife_graph = logistics.Copy(saved.alife_graph or {})
    base.alife_agents = logistics.Copy(saved.alife_agents or {})
    base.alife_state = logistics.Copy(saved.alife_state or {time=0,received={}})
    -- Older saves queued synthetic husks without a real encounter ID. Keep
    -- actual farm state and receipts, but never replay those damage/drop pairs.
    local events = base.alife_state.events
    for i = type(events) == "table" and #events or 0, 1, -1 do
        local event = events[i]
        if type(event) == "table" and event.drop == "lunarplant_husk" and event.guard and event.loss
            and not event.id and not event.event_id then
            table.remove(events, i)
        end
    end
    base.alife_clock = now()
end
function M.Rebind(base,pet)
    local a = base.alife_agents[identity(pet)]
    if a and a.lod ~= 0 then hide(pet) end
end

function M.SyncWorldEvolution(base)
    base = terminal(base)
    local s = base.alife_state
    if not next(s.received) then return false end
    local total = 0
    for _,n in pairs(s.received) do total = total+n end
    base.offscreen_summary = {committed=true, received=s.received, defended=0}
    s.received = {}
    base.inst:PushEvent("pal_offscreen_summary",base.offscreen_summary)
    for _,p in ipairs(AllPlayers or {}) do
        if valid(p) and base:IsMember(p.userid) and p.components.talker then
            p.components.talker:Say(string.format("离屏入库 %d 件",total))
        end
    end
    return true
end

function M.Step(s,dt,ctx)
    return core.Step(s,dt,ctx or TheWorld.state,policy)
end

-- A distant route can defer work only while its entire path is unobserved.
-- Flush before changing weather, approaching the route, or testing a wake.
local function distant(a,players)
    for _,p in ipairs(players) do
        local _,d = project(a.waypoints or {},p)
        if d <= core.SLEEP_RADIUS^2 then return false end
        for _,point in pairs({a.pos,a.meta and a.meta.bed,a.meta and a.meta.spa,a.meta and a.meta.feeder}) do
            if (p.x-point.x)^2+(p.z-point.z)^2 <= core.SLEEP_RADIUS^2 then return false end
        end
    end
    return true
end
local function treat(pets,healer,patient)
    local spa = registry.Station(healer.meta.spa.id)
    if not spa or patient.meta.spa.id ~= healer.meta.spa.id then return false end
    local worker,other = pets[healer.id],pets[patient.id]
    teleport(worker,healer.pos)
    teleport(other,patient.pos)
    return require("palcraft/field_skills").Treat(worker,other,spa)
end

local function restAt(pet,a,point,fraction)
    local w = pet.components.pal_worker
    local target = point and registry.Station(point.id)
    if w.rest_target and w.rest_target ~= target then w:ExitRoutine() end
    if not point then return end
    local rest = valid(target) and target.components.pal_rest
    if not rest or not rest:Claim(pet) then
        if w.rest_target then w:ExitRoutine() end
        a.pos,a.route_pos = a.route_pos or a.pos,nil
        a.schedule = "sleeping"
        return
    end
    w.rest_target = target
    rest:Recover(pet,fraction)
    local c = pet.components
    a.meta.health,a.meta.health_percent,a.meta.mood = c.health.currenthealth,c.health:GetPercent(),c.pal_sanity.mood
end

local function context(pets,base,world)
    return {
        world=world,
        rest=function(a,point,fraction) restAt(pets[a.id],a,point,fraction) end,
        treat=function(a,b) return treat(pets,a,b) end,
        feed=function(a,meal) return payMeal(base,pets[a.id],meal) end,
        collect=function(a,pay) return collect(base,pets[a.id],a,pay) end,
        station=function(a,dt) return station(base,pets[a.id],a,dt) end,
        unload=function(a) return unload(base,pets[a.id],a) end,
    }
end
local function climate()
    local state,world = TheWorld.state,{}
    for _,key in ipairs({"phase","isnight","isdusk","season","israining","islightning","issnowing",
        "temperature","blizzard","heatwave","thunderstorm","isacidrain","rift_shadow","rift_lunar","lunar_rift","lunarrifts","shadow_rift","shadowrifts"}) do
        world[key] = state[key]
    end
    world.night_seconds = math.max(1,state.nightsegs or state.clocksegs and state.clocksegs.night or 4)*policy.DAY/16
    local spawner = TheWorld.components and TheWorld.components.riftspawner
    if spawner then
        if spawner.IsLunarPortalActive then world.rift_lunar = spawner:IsLunarPortalActive() end
        if spawner.IsShadowPortalActive then world.rift_shadow = spawner:IsShadowPortalActive() end
    end
    return world
end
flush = function(base,pet,a)
    if (a.pending or 0) == 0 then return end
    local pending = {agents={[a.id]=a},time=base.alife_state.time-a.pending}
    M.Step(pending,a.pending,context({[a.id]=pet},base,a.climate))
    a.pending,a.climate = 0,nil
end

local function projectStation(base,pet,a,world)
    local w = pet.components.pal_worker
    a.meta = snapshot(pet)
    local duty = policy.ProjectSchedule(a,world,base.alife_state)
    if duty ~= "working" then
        w:CancelJob()
    elseif a.role == "cool" then
        local target = base:StationTarget(pet,a.role)
        w:SetCooler(target)
        if target then a.pos = position(target) end
    end
end

function M.Tick(base,dt)
    base = terminal(base)
    local s,players = base.alife_state,observe()
    if base.offscreen or not base.owner then return end
    local active,pets,world = {},{},climate()
    for pet in pairs(base.workers) do
        local w = valid(pet) and pet.components.pal_worker
        if w and w.base == base.inst and not w.pending_release and (w.plan or w.virtual or w.tribute_delivery) then
            local id = identity(pet)
            local a = base.alife_agents[id]
            local virtual = a and a.lod ~= 0
            local lazy = virtual and not a.stationary and a.role ~= "guard" and not w.rest_target
                and not world.isnight and world.phase ~= "night" and pet.components.health:GetPercent() >= .35
                and pet.components.pal_sanity.mood >= 20 and (a.absent or 0) >= core.LOD2_STEP
                and distant(a,players) and M.CanVirtualize(pet)
            if virtual and (a.pending or 0)>0 then
                if not lazy or a.pending+dt >= core.LOD2_STEP or world.phase ~= a.climate.phase
                    or world.isnight ~= a.climate.isnight or world.season ~= a.climate.season
                    or world.israining ~= a.climate.israining or world.issnowing ~= a.climate.issnowing
                    or world.rift_lunar ~= a.climate.rift_lunar or world.rift_shadow ~= a.climate.rift_shadow
                    or world.islightning ~= a.climate.islightning then flush(base,pet,a) end
            end
            if virtual and a.stationary and M.CanProduce(pet, a.role) then projectStation(base,pet,a,world) end
            local p = virtual and a.pos or position(pet)
            local lod = core.EvaluateLOD(p,players,virtual and a.lod or 0,
                base:IsMember(pet.components.pal_companion.owner) and M.CanVirtualize(pet))
            if lod == 0 then
                if virtual then M.MaterializeAgent(base,pet,a) end
            else
                if not virtual then
                    local ok,agent = M.VirtualizeAgent(base,pet,players)
                    a = ok and agent or nil
                end
                if a and lazy and dt < core.LOD2_STEP then
                    a.lod,a.pending = 2,(a.pending or 0)+dt
                    a.climate = a.climate or world
                elseif a then
                    a.absent = (a.absent or 0)+dt
                    a.lod = (lazy or dt > core.LOD2_STEP) and 2 or 1
                    if a.stationary then
                        if not virtual then projectStation(base,pet,a,world) end
                    else a.meta = snapshot(pet) end
                    active[id],pets[id] = a,pet
                end
            end
        end
    end
    if next(active) then
        s.agents = active
        M.Step(s,dt,context(pets,base,world))
        s.agents = nil
        for id,a in pairs(active) do
            if core.EvaluateLOD(a.pos,players,a.lod,true) == 0 then M.MaterializeAgent(base,pets[id],a) end
        end
    else s.time = s.time+dt end
    if core.EvaluateLOD(position(base.inst),players,1,true) == 0 then M.SyncWorldEvolution(base) end
end
return M
