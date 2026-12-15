local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local M = { OFFSCREEN_DISTANCE = 60, HALF_DAY_SECONDS = 240, EFFICIENCY_FACTOR = 0.85 }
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
    return c.pickable and c.pickable:CanBePicked()
end
local function nodeState(node, kind)
    local c = node.components
    if kind == "chop" or kind == "mine" then return c.workable and c.workable:GetWorkLeft() end
    if kind == "apiary" then return c.harvestable and c.harvestable.produce end
    return c.pickable and (c.pickable.numtoharvest or 1)
end
local function rate(base, route)
    local current, samples, total = TheWorld.state.cycles or 0, 0, 0
    for _, entry in ipairs((base.route_history or {})[route.id] or {}) do
        if entry.complete and entry.day < current and entry.day >= current - 3 then samples, total = samples + 1, total + entry.received end
    end
    if samples == 3 then return total / 3 * M.EFFICIENCY_FACTOR end
    return math.max(0, route.bare_rate or 0) * 0.7
end
local function signature(base, route)
    local parts = { route.id, route.destination or "", route.source or "" }
    for _, id in ipairs(route.workers or {}) do
        local worker = workerReady(base, id)
        parts[#parts + 1] = id .. "=" .. tostring(worker and worker.activity_serial or 0)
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
    if not route.open or not route.workers or #route.workers == 0 then return false, "路线尚未真实通畅" end
    for _, id in ipairs(route.workers) do if not workerReady(base, id) then return false, "采集或运输伙伴已离岗" end end
    local collector = workerReady(base, route.workers[1])
    if route.source then
        local hauler = route.workers[2] and workerReady(base, route.workers[2])
        if not hauler or hauler.inst.pal_species.id ~= "beefalo" or not collector or collector:Level(route.kind) <= 0 then
            return false, "接力路线需要采集伙伴与运输牛同时在岗"
        end
    end
    local box = logistics.Find(base, route.destination)
    if not valid(box) then return false, "收货箱已拆或授权改变" end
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

function M.EnterSleep(base_inst, now_time)
    local base = terminal(base_inst)
    if not base or base.offscreen then return false end
    for _, player in ipairs(AllPlayers or {}) do
        if player:IsValid() and not player:HasTag("playerghost") and player:GetDistanceSqToInst(base.inst) <= M.OFFSCREEN_DISTANCE ^ 2 then return false end
    end
    now_time = tonumber(now_time) or now()
    local routes = base.BuildOffscreenRoutes and base:BuildOffscreenRoutes() or base.offscreen_routes or {}
    local state = { started = now_time, elapsed = 0, halves = 0, routes = {}, pending = {}, food = {},
        nodes = {}, node_order = {}, materials = {}, tool_uses = {}, dedup = {}, room = {}, remainders = {}, plant_points = {}, committed = false }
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
            route.sleep_signature, route.sleep_rate = signature(base, route), rate(base, route)
        end
    end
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
            local values = require("components/pal_feeder").FoodValues(worker.inst, item)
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
    for _, route in ipairs(state.routes) do
        local ok, destination = routeValid(base, route)
        if not ok then return stopped(state, destination) end
        if not state.waking and not crewOffline(base, route) then return stopped(state, "路线已重新加载，停止摘要结算") end
        if signature(base, route) ~= route.sleep_signature then return stopped(state, "路线已变更") end
        local roomkey = route.destination .. ":" .. route.prefab
        local field = route.source and findFieldBox(base, route)
        local budget = route.sleep_rate * M.HALF_DAY_SECONDS / 480 + (state.remainders[route.id] or 0)
        local amount = math.floor(budget)
        local room = capacity(base, destination, route.prefab) - (state.room[roomkey] or 0) - (roomReservations[roomkey] or 0)
        if room <= 0 then return stopped(state, "仓库已满，已停止离屏结算") end
        if field then
            local policy = field.components.pal_storage_owner
            local maximum = policy.limit > 0 and policy.limit or field.components.container:GetNumSlots() * 40
            local min = policy.reserve or 0
            local stock = require("palcraft/items").Count(field.components.container, route.prefab)
            local bound = math.max(0, math.min(maximum - min, maximum - stock))
            amount = math.min(amount, bound)
            if bound <= 0 then return stopped(state, "中转箱已满或达到保留边界") end
        elseif route.source then return stopped(state, "中转箱授权已变更") end
        amount = math.min(amount, room)
        if route.prefab == "log" and base.wood_target and base.wood_target > 0 then
            local pending = 0
            for _, other in ipairs(state.routes) do if other.prefab == "log" then pending = pending + (state.pending[other.id] or 0) end end
            for _, row in ipairs(draft.routes) do if row.route.prefab == "log" then pending = pending + row.amount end end
            amount = math.min(amount, math.max(0, base.wood_target - logistics.Stock(base, "log") - pending))
            if amount <= 0 then return stopped(state, "木材库存达标休息") end
        end
        if amount > 0 then
            local yielded, nodecount, resourceRemaining, smallest = 0, 0, false, math.huge
            for _, node in ipairs(route.resources or {}) do
                local inst, output = node.inst, node.yield or 0
                if not state.nodes[inst] and not usedNodes[inst] and nodeAvailable(inst, route.kind)
                    and nodeState(inst, route.kind) == node.workleft and (route.kind ~= "chop" or workerReady(base, route.workers[1]):CanChop(inst)) then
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
            if yielded <= 0 and not resourceRemaining then return stopped(state, "真实林矿余量不足，已停止离屏结算") end
            if yielded <= 0 and room < smallest then return stopped(state, "剩余仓位不足一批，已停止离屏结算") end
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
    end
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
    if not state or state.committed or state.stopped then return false end
    dt = tonumber(dt) or 0
    if dt < 0 or dt ~= dt or dt == math.huge then return false end
    state.elapsed = state.elapsed + dt
    local due = math.floor(state.elapsed / M.HALF_DAY_SECONDS)
    while state.halves < due and not state.stopped do if not advance(base, state) then break end end
    return not state.stopped
end

function M.WakeAndCommit(base_inst, now_time)
    local base = terminal(base_inst)
    local state = base and base.offscreen
    if not state or state.committed or state.committing then return false, "NO_PENDING_SUMMARY" end
    now_time = tonumber(now_time) or now()
    state.waking = true
    M.TickOffscreen(base, math.max(0, now_time - state.started - state.elapsed))
    state.elapsed = math.max(state.elapsed, now_time - state.started)
    state.committing = true
    local function abort(reason)
        base.offscreen = nil
        base.offscreen_summary = { days = state.elapsed / 480, received = {}, reason = reason, committed = false }
        return false, reason
    end
    for _, route in ipairs(state.routes) do
        local ok, reason = routeValid(base, route)
        if not ok or signature(base, route) ~= route.sleep_signature then return abort(ok and "路线已变更" or reason) end
        if route.source and not findFieldBox(base, route) then return abort("中转箱已失效") end
    end
    for _, node in ipairs(state.node_order) do
        if not nodeAvailable(node.inst, node.route.kind) or nodeState(node.inst, node.route.kind) ~= node.workleft
            or node.route.kind == "chop" and not workerReady(base, node.route.workers[1]):CanChop(node.inst) then return abort("林矿已被采集或进入禁伐区") end
        if node.plant_point then
            local seed = SpawnPrefab("pinecone")
            local canplant = seed and seed.components.deployable and seed.components.deployable:CanDeploy(Vector3(node.plant_point.x, node.plant_point.y, node.plant_point.z), nil, workerReady(base, node.route.workers[1]).inst)
            if seed then seed:Remove() end
            if not canplant then return abort("补种落点已被占用") end
        end
    end
    local deposits = {}
    for _, route in ipairs(state.routes) do
        if (state.pending[route.id] or 0) > 0 then deposits[#deposits + 1] = { destination = route.destination, prefab = route.prefab, amount = state.pending[route.id] } end
    end
    local canstore, reason = logistics.ValidateDeposits(base, deposits)
    if not canstore then return abort(reason) end
    local escrow = logistics.Extract(logistics.OffscreenSources(base), state.materials)
    if not escrow then return abort("口粮或原料已变化，未扣材料") end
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
                elseif route.kind == "apiary" then
                    require("palcraft/field_skills").HarvestBee(collector, inst, function(item)
                        output[#output + 1] = { item = item, route = route } caught[item] = true
                    end)
                    require("palcraft/field_skills").TendGarden(collector, inst)
                else inst.components.pickable:Pick(collector) end
            end)
            if dropper then dropper.SpawnLootPrefab = original end
            if not done then error(failure) end
            for _, item in pairs(collector.components.inventory.itemslots) do
                local gained = item.prefab == route.prefab and logistics.Quantity(item) - (before[item] or 0) or 0
                if gained > 0 and not caught[item] then
                    local parcel = require("palcraft/items").TakeAmount(item, gained)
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
                local parcel = quantity > 0 and room >= quantity and require("palcraft/items").TakeAmount(item, quantity)
                if accepted and parcel and box.components.container:GiveItem(parcel) then
                    totals[row.route.prefab] = (totals[row.route.prefab] or 0) + quantity
                    routeTotals[row.route.id] = (routeTotals[row.route.id] or 0) + quantity
                    deposited[box] = deposited[box] or {}
                    deposited[box][row.route.prefab] = (deposited[box][row.route.prefab] or 0) + quantity
                elseif quantity > 0 then
                    if parcel and parcel:IsValid() then require("palcraft/items").Drop(parcel, base.inst) end
                    error("入库被阻止，已撤销本批仓库入账")
                end
            end
        end
    end)
    if ok then logistics.ConsumeEscrow(escrow, base)
    else
        for box, cost in pairs(deposited) do
            local rollback = logistics.Extract({ { inst = box, component = box.components.container } }, cost)
            for _, row in ipairs(rollback or {}) do require("palcraft/items").Drop(row.item, base.inst) end
        end
        logistics.Rollback(escrow)
        totals = {}
    end
    for prefab, count in pairs(totals) do logistics.Record(base, "received", prefab, count) end
    if ok then
        local growth = logistics.Optional("pal_growth")
        if growth and growth.AddXp then for id, meals in pairs(state.food) do local worker = workerReady(base, id) if worker then growth.AddXp(worker.inst, math.min(45, meals * 2), "contribution") end end end
    end
    base.offscreen_summary = { days = state.elapsed / 480, halves = state.halves, received = totals,
        food = logistics.Copy(state.food), committed = ok, reason = ok and state.reason or tostring(err) }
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
        for _, key in ipairs({ "id", "kind", "prefab", "workers", "destination", "source", "inputs", "open", "bare_rate", "sleep_signature", "sleep_rate" }) do row[key] = logistics.Copy(route[key]) end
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
return M
