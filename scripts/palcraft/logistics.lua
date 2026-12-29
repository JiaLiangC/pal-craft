local access = require("palcraft/access")
local catalog = require("palcraft/career_data")
local items = require("palcraft/items")
local registry = require("palcraft/registry")
local places = require("palcraft/place_names")
local S = require("palcraft/strings")
local M = {}

M.FISH_HINT = "请先在船上建造并授权锡鱼宾（鱼仓）存放活鱼"
M.FISH_UNAUTHORIZED = "请先授权船上的锡鱼宾（鱼仓）存放活鱼"
M.FISH_FILTERED = "锡鱼宾（鱼仓）过滤条件拦截了活鱼"
M.FISH_FULL = "锡鱼宾（鱼仓）已满，请腾出空位或增建鱼仓"
local live = { pondfish=true, pondeel=true, wobster_sheller_land=true, wobster_moonglass_land=true }
function M.IsLiveFish(item)
    local name = type(item) == "string" and item or item and item.prefab
    if name and (live[name] or name:match("^oceanfish_.+_inv$")) then return true end
    return type(item) == "table" and item.HasTag ~= nil and (item:HasTag("oceanfish")
        or item:HasTag("pondfish") or (item:HasTag("fish") and item.components.murderable ~= nil))
end

function M.CatchPrefab(pond)
    local fish = pond.components.fishable.fish
    return fish and fish.pondeel and "pondeel" or "pondfish"
end

local field_chests = { treasurechest = true, dragonflychest = true, fish_box = true }
local function warehouseType(name)
    return field_chests[name] == true or name == "pc_pal_supply_crate" or name == "icebox" or name == "saltbox"
end
local registered = setmetatable({}, { __mode = "k" })
local filters = { "all", "wood", "seeds", "ore", "food", "supply", "fuel", "other", "closed" }
local labels = { all = "全部", wood = "木材", seeds = "种子", ore = "矿石", food = "食物",
    supply = "补给品", fuel = "燃料", other = "杂物", closed = "暂停收货" }
local limits = { 0, 4, 8, 12, 20, 40, 80, 160 }
local categories = {}
for category, prefabs in pairs({
    wood = { "log", "boards", "livinglog", "twigs", "charcoal" },
    seeds = { "pinecone", "acorn", "twiggy_nut", "palmcone_seed", "seeds" },
    ore = { "flint", "rocks", "nitre", "goldnugget", "marble", "cutstone", "moonrocknugget",
        "moonglass", "thulecite", "thulecite_pieces", "ice", "rock_avocado_fruit" },
    supply = { "pc_pal_ration", "pc_ley_essence" },
}) do
    for _, prefab in ipairs(prefabs) do categories[prefab] = category end
end
local function category(item)
    if categories[item.prefab] ~= nil then return categories[item.prefab] end
    if item.components.farmplantable ~= nil or item:HasTag("treeseed") then return "seeds" end
    if item:HasTag("pal_supply_item") then return "supply" end
    return item.components.edible ~= nil and "food" or "other"
end
local function validNumber(value)
    if type(value) == "number" and value == value and value % 1 == 0 and value >= 0 and value <= 9999 then return value end
end
function M.DefaultAuto(inst) return inst.prefab == "pc_pal_supply_crate" end
function M.Restore(component, saved)
    component.filter = labels[saved.filter] ~= nil and saved.filter or "all"
    component.reserve, component.limit = validNumber(saved.reserve) or 0, validNumber(saved.limit) or 0
    component.auto = saved.auto == true or (saved.auto == nil and M.DefaultAuto(component.inst))
    if catalog.ValidID(saved.id) then component.id = saved.id end
end
function M.Register(inst, prefab)
    if warehouseType(prefab or inst.prefab) then registered[inst] = true end
end
function M.Unregister(inst) registered[inst] = nil end
function M.IsWarehouse(inst)
    return inst ~= nil and inst:IsValid() and warehouseType(inst.prefab)
        and inst.components.container ~= nil
end
function M.ID(inst)
    if inst == nil then return nil end
    local storage = inst.components.pal_storage_owner
    return storage ~= nil and storage.id or nil
end
function M.ManagedArea(base, station)
    local zone = station and station:IsValid() and station.components.pal_workplace
    return zone and zone.configurable and zone.base == base.id and not zone.unbound and base:IsMember(zone.builder) or false
end
function M.Zone(base, pet)
    local worker = pet.components.pal_worker
    local career = pet.components.pal_career
    local station = worker and worker.plan and registry.Station(worker.plan.area)
        or career and career.GetStation and career:GetStation()
    return M.ManagedArea(base, station) and station.components.pal_workplace or nil
end
function M.Targets(base, zone)
    if not zone then return base.candidates end
    if not zone.route_scan or GetTime() >= zone.route_scan then
        zone.route_targets, zone.route_scan = base:ScanTargets(zone.inst, zone.radius_tiles * 4), GetTime() + 12
    end
    return zone.route_targets
end
function M.InRange(base, pet, target)
    local zone = M.Zone(base, pet)
    return target and target:IsValid() and (zone and zone:Includes(target) or not zone and base.inst:GetDistanceSqToInst(target) <= base.radius ^ 2)
end

local function fieldStore(base, sign, inst)
    return sign ~= nil and sign:IsValid() and base.owner ~= nil and M.IsWarehouse(inst)
        and field_chests[inst.prefab] == true and not inst:IsInLimbo()
        and not inst:HasTag("burnt") and not inst.components.container.readonlycontainer
        and access.CanUse(base, access.Owner(inst)) and sign:GetDistanceSqToInst(inst) <= 12 ^ 2
        and access.BaseFor(inst, base.owner) == nil
end
function M.FieldStorage(base, sign)
    local result = {}
    for inst in pairs(registered) do
        if fieldStore(base, sign, inst) then result[#result + 1] = inst end
    end
    table.sort(result, function(a, b)
        local da, db = sign:GetDistanceSqToInst(a), sign:GetDistanceSqToInst(b)
        return da < db or (da == db and M.ID(a) < M.ID(b))
    end)
    return result
end

-- A building belongs to one terminal even where two authorized bases overlap.
local function localStore(base, inst)
    if not M.IsWarehouse(inst) or inst:IsInLimbo() or not base.inst:IsValid()
        or base.inst:GetDistanceSqToInst(inst) > base.radius ^ 2 then return false end
    local owner = access.Owner(inst)
    if owner == nil or not access.CanUse(base, owner) then return false end
    return access.BaseFor(inst, owner) == base.inst
end
function M.Warehouses(base)
    local result, seen = {}, {}
    local function add(inst)
        if not seen[inst] and localStore(base, inst) then
            seen[inst] = true
            result[#result + 1] = inst
        end
    end
    for inst in pairs(registered) do add(inst) end
    for _, inst in ipairs(base.candidates or {}) do add(inst) end
    for inst in registry.Supplies() do add(inst) end
    table.sort(result, function(a, b)
        local da, db = base.inst:GetDistanceSqToInst(a), base.inst:GetDistanceSqToInst(b)
        return da < db or (da == db and (M.ID(a) or "") < (M.ID(b) or ""))
    end)
    return result
end
function M.Find(base, id)
    if not catalog.ValidID(id) then return end
    for _, inst in ipairs(M.Warehouses(base)) do if M.ID(inst) == id then return inst end end
end
function M.Stock(base, prefab)
    local count = 0
    for _, inst in ipairs(M.Warehouses(base)) do
        if prefab == "fish" then
            if inst.prefab == "fish_box" and M.AllowsWithdrawal(base, inst) then
                for _, item in pairs(inst.components.container.slots) do
                    if M.IsLiveFish(item) then count = count + M.Quantity(item) end
                end
            end
        else count = count + items.Count(inst.components.container, prefab) end
    end
    return count
end
function M.AllowsWithdrawal(base, inst)
    if not localStore(base, inst) or access.Owner(inst) == nil or inst:HasTag("burnt")
        or inst.components.container.readonlycontainer then return false end
    local storage = inst.components.pal_storage_owner
    if storage == nil or storage.auto == nil then return M.DefaultAuto(inst) end
    return storage.auto == true
end
-- A stale slot or a locked item cannot back either a quote or its reserve.
function M.CanWithdrawItem(inst, item)
    local inv = item and item:IsValid() and item.components.inventoryitem
    return inv and inv.owner == inst and not inv.islockedinslot
end
function M.WithdrawableCount(inst, prefab)
    local n = 0
    items.Visit(inst.components.container, function(item)
        if item.prefab == prefab and M.CanWithdrawItem(inst,item) then n = n + M.Quantity(item) end
    end, false)
    return n
end
-- Stock after the owner's floor and in-flight claims, before the guard reserve.
function M.Unreserved(base, inst, prefab)
    if not M.AllowsWithdrawal(base, inst) then return 0 end
    local storage = inst.components.pal_storage_owner
    local reserved = base.withdrawals and base.withdrawals[M.ID(inst)] or {}
    return math.max(0, M.WithdrawableCount(inst, prefab) - (storage and storage.reserve or 0)
        - ((reserved or {})[prefab] or 0))
end
function M.Available(base, inst, prefab)
    local free=M.Unreserved(base,inst,prefab)
    if free<=0 then return 0 end
    return math.max(0, free-require("palcraft/battle_supply").GuardFloor(base,inst,prefab))
end
-- Available clamps negative stock to zero. At commit we must distinguish
-- exactly meeting a floor from violating one raised by an itemlose callback.
function M.AboveFloor(base, box, prefab, guard)
    local pending = base.withdrawals and base.withdrawals[M.ID(box)]
    local policy = box.components.pal_storage_owner
    local protected = (policy and policy.reserve or 0) + (pending and pending[prefab] or 0)
    if not guard then protected = protected + require("palcraft/battle_supply").GuardFloor(base, box, prefab) end
    return M.WithdrawableCount(box, prefab) >= protected
end
function M.Priority(inst, item)
    local storage = inst.components.pal_storage_owner
    return storage ~= nil and storage.filter == category(item) and 500 or 0
end
local function acceptsItem(inst, item, pending)
    if inst and M.IsLiveFish(item) ~= (inst.prefab == "fish_box") then return false, 0 end
    if inst == nil or not inst:IsValid() or not inst.components.container
        or inst:HasTag("burnt") or inst.components.container.readonlycontainer
        or item == nil or not item:IsValid() or item:HasTag("irreplaceable")
        or item:HasTag("pal_sphere") or item.components.container ~= nil then return false, 0 end
    local storage, container = inst.components.pal_storage_owner, inst.components.container
    if inst.prefab == "fish_box" and not (storage and storage.auto) then return false, 0, M.FISH_UNAUTHORIZED end
    local filter = storage and storage.filter or "all"
    if filter ~= "all" and filter ~= category(item)
        and not (filter == "fuel" and item.components.fuel ~= nil) then
        return false, 0, inst.prefab == "fish_box" and M.FISH_FILTERED or nil
    end
    local room = (item.components.stackable and item.components.stackable:StackSize() or 1) + (pending or 0)
    if storage ~= nil and (storage.limit or 0) > 0 then
        room = math.min(room, storage.limit - items.Count(container, item.prefab))
    end
    if room <= 0 then return false, 0 end
    if container.CanAcceptCount ~= nil then
        room = math.min(room, container:CanAcceptCount(item, room))
        return room > 0, math.max(0, room)
    end
    for slot = 1, container:GetNumSlots() do
        if container:CanTakeItemInSlot(item, slot) then
            local stored = container:GetItemInSlot(slot)
            if stored == nil then return true, room end
            local stack = stored.components.stackable
            if stored.prefab == item.prefab and stack and not stack:IsFull() then
                return true, math.min(room, (stack.maxsize or stack:StackSize() + 1) - stack:StackSize())
            end
        end
    end
    return false, 0
end

function M.Accepts(base, inst, item, pending)
    if not localStore(base, inst) then return false, 0 end
    return acceptsItem(inst, item, pending)
end
function M.FieldAccepts(base, sign, inst, item)
    if not fieldStore(base, sign, inst) then return false, 0 end
    return acceptsItem(inst, item)
end

-- Prefer the bin closest to being usable when several bins reject the catch.
local priority = { [M.FISH_HINT]=0, [M.FISH_UNAUTHORIZED]=1, [M.FISH_FILTERED]=2, [M.FISH_FULL]=3 }
function M.FishDestination(base, item, destination)
    local reason = M.FISH_HINT
    for _, box in ipairs(M.Warehouses(base)) do
        if box.prefab == "fish_box" and (not destination or box == destination) then
            local ok, _, rejected = M.Accepts(base, box, item)
            if ok then return box end
            rejected = rejected or M.FISH_FULL
            if priority[rejected] > priority[reason] then reason = rejected end
        end
    end
    return nil, reason
end

local fields = { "used", "received", "produced" }
local function validEntry(key, count)
    return type(key) == "string" and #key <= 80 and key:match("^[%w_]+$") ~= nil
        and type(count) == "number" and count > 0 and count <= 1000000000 and count == math.floor(count)
end
function M.CleanLedger(saved)
    local result = {}
    if type(saved) ~= "table" then return result end
    for i = 1, math.min(7, #saved) do
        local row = saved[i]
        if type(row) == "table" and type(row.day) == "number" and row.day >= 1 and row.day <= 10000000
            and row.day == math.floor(row.day) and (#result == 0 or row.day < result[#result].day) then
            local clean = { day = row.day, complete = row.complete == true, observed_from_start = row.observed_from_start == true }
            for _, key in ipairs(fields) do
                clean[key] = {}
                if type(row[key]) == "table" then
                    for prefab, count in pairs(row[key]) do
                        if validEntry(prefab, count) then clean[key][prefab] = count end
                    end
                end
            end
            result[#result + 1] = clean
        end
    end
    return result
end
local function today() return (TheWorld.state.cycles or 0) + 1 end
function M.TouchDay(base)
    base.ledger = base.ledger or {}
    local book, day = base.ledger, today()
    if book[1] and book[1].day == day then return end
    local previous = book[1]
    if previous and previous.day == day - 1 then previous.complete = previous.observed_from_start == true end
    table.insert(book, 1, { day = day, received = {}, used = {}, produced = {}, complete = false,
        observed_from_start = previous and previous.day == day - 1 or (TheWorld.state.time or 1) < 0.001 })
    while #book > 7 do table.remove(book) end
end
function M.Record(base, event, prefab, count)
    if base == nil or not validEntry(prefab, count)
        or (event ~= "received" and event ~= "used" and event ~= "produced") then return end
    M.TouchDay(base)
    local book = base.ledger
    local totals = book[1][event]
    totals[prefab] = math.min(1000000000, (totals[prefab] or 0) + count)
    if event=="received" then require("palcraft/camp_progress").Deposit(base,prefab) end
end

function M.Copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = M.Copy(v) end
    return result
end

function M.Optional(name)
    local ok, module = pcall(require, "palcraft/" .. name)
    return ok and module or nil
end

function M.Quantity(item)
    return item and item:IsValid() and (item.components.stackable and item.components.stackable:StackSize() or 1) or 0
end

function M.CanManage(base, player)
    return base and base.inst and base.inst:IsValid() and player and player:IsValid() and player.userid and access.CanUse(base, player.userid)
        and (not player.components.health or not player.components.health:IsDead())
        and not player:HasTag("playerghost") and player:GetDistanceSqToInst(base.inst) <= 12 ^ 2
end

function M.Category(item) return category(item) end

-- Escrow detaches real items first. Callers can roll back until all outputs exist.
local function detached(item)
    return item and item:IsValid() and item.components.inventoryitem and not item.components.inventoryitem.owner
end

local function feederAvailable(base,box)
    return box:IsValid() and box.components.pal_feeder and box.components.container
        and not box.components.container.readonlycontainer and not box:HasTag("burnt")
        and access.BaseFor(box,access.Owner(box)) == base.inst and access.CanUse(base,access.Owner(box))
end

local function currentSource(source, stamp)
    if not stamp then return true end
    local box = source.inst
    return box:IsValid() and box.components.container == source.component
        and box.components.pal_storage_owner == stamp.policy and M.ID(box) == stamp.id
        and access.Owner(box) == stamp.owner
        and (not stamp.policy or stamp.policy._pc_withdraw_epoch == stamp.epoch)
        and (source.feeder and feederAvailable(source.feeder,box)
            or source.base and M.AllowsWithdrawal(source.base,box))
end

function M.SourceStillValid(row)
    local source = row.source
    if not currentSource(source,row.stamp) then return false end
    if source.feeder then
        local storage = source.inst.components.pal_storage_owner
        return M.WithdrawableCount(source.inst,row.prefab) >= (storage and storage.reserve or 0)
    end
    return not source.base or M.AboveFloor(source.base,source.inst,row.prefab)
end

-- A callback on any earlier stack can transfer a later one, or take back
-- a detached payment. Do not follow stale item references into a new bag.
function M.Extract(sources, cost, refund)
    local escrow, needed, candidates = {}, M.Copy(cost), {}
    local function abort()
        local undo = refund or M.Rollback
        undo(escrow)
        return nil
    end
    for _, source in ipairs(sources) do
        if source.inst and source.inst:IsValid() then
            local stamp
            if source.base or source.feeder then
                local policy = source.inst.components.pal_storage_owner
                stamp = {owner=access.Owner(source.inst), id=M.ID(source.inst), policy=policy,
                    epoch=policy and policy._pc_withdraw_epoch}
            end
            items.Visit(source.component, function(item)
                if needed[item.prefab] and (not source.item or item == source.item)
                    and M.CanWithdrawItem(source.inst,item) then
                    candidates[#candidates + 1] = {source=source, item=item, stamp=stamp}
                end
            end, false)
        end
    end
    for prefab, amount in pairs(needed) do
        if type(amount) ~= "number" or amount < 0 or amount ~= math.floor(amount) then return nil end
        local total = 0
        for _, source in ipairs(sources) do
            local quota = source.available and source.available(prefab) or source.base and M.Available(source.base, source.inst, prefab)
                or items.Count(source.component, prefab, false)
            total = total + quota
        end
        if total < amount then return nil end
    end
    for _, entry in ipairs(candidates) do
        local source, item = entry.source, entry.item
        local wanted = needed[item.prefab] or 0
        if wanted > 0 and source.inst:IsValid() and M.CanWithdrawItem(source.inst,item)
            and not source.component.readonlycontainer then
            if not currentSource(source,entry.stamp) then return abort() end
            local free = source.available and source.available(item.prefab)
                or source.base and M.Available(source.base, source.inst, item.prefab) or wanted
            local amount = math.min(wanted, free, M.Quantity(item))
            if amount > 0 then
                local holder = source.component.holder or source.component
                if holder ~= source.inst.components.inventory and holder ~= source.inst.components.container then return abort() end
                local prefab, origin = item.prefab, source.inst:GetPosition()
                local ok, part = pcall(items.DetachFrom, holder, item, amount)
                if not ok or not detached(part) then return abort() end
                escrow[#escrow + 1] = { item = part, source = source, prefab = prefab, amount = amount,
                    origin = origin, stamp = entry.stamp }
                needed[prefab] = wanted - amount
            end
        end
    end
    for _, remaining in pairs(needed) do if remaining > 0 then return abort() end end
    for _, row in ipairs(escrow) do
        local source = row.source
        if not detached(row.item) or row.item.prefab ~= row.prefab or M.Quantity(row.item) ~= row.amount then return abort() end
        if not M.SourceStillValid(row) then return abort() end
    end
    return escrow
end

function M.Rollback(escrow, carrier)
    for _, row in ipairs(escrow or {}) do
        local item, source = row.item, row.source
        if carrier and carrier:IsValid() and item:IsValid() and item.components.inventoryitem.owner == carrier
            and (not row.amount or M.Quantity(item) == row.amount) then
            item = items.DetachFrom(carrier.components.inventory, item)
        end
        if detached(item) then
            local holder = source.component.holder or source.component
            local sameOwner = not row.stamp or source.inst:IsValid() and access.Owner(source.inst)==row.stamp.owner
            if sameOwner and source.inst:IsValid() and (holder == source.inst.components.inventory or holder == source.inst.components.container) then
                holder:GiveItem(item, nil, nil, false)
            end
            if detached(item) then
                if row.origin then item.Transform:SetPosition(row.origin.x, row.origin.y or 0, row.origin.z)
                elseif source.inst:IsValid() then items.Drop(item, source.inst) end
            end
        end
    end
end

function M.ConsumeEscrow(escrow, base)
    for _, row in ipairs(escrow or {}) do
        if detached(row.item) then
            M.Record(base, "used", row.item.prefab, M.Quantity(row.item))
            row.item:Remove()
        end
    end
end

function M.Sources(base, player)
    local result = {}
    for _, box in ipairs(M.Warehouses(base)) do
        if M.AllowsWithdrawal(base, box) then result[#result + 1] = { inst = box, component = box.components.container, base = base } end
    end
    if player and M.CanManage(base, player) and player.components.inventory then
        result[#result + 1] = { inst = player, component = player.components.inventory }
        local overflow = player.components.inventory:GetOverflowContainer()
        if overflow then result[#result + 1] = { inst = overflow.inst, component = overflow } end
    end
    return result
end

function M.Spend(base, player, cost)
    local escrow = M.Extract(M.Sources(base, player), cost)
    if not escrow then return false end
    if base.removed or not base.inst:IsValid() or player and not M.CanManage(base, player) then
        M.Rollback(escrow)
        return false
    end
    M.ConsumeEscrow(escrow, base)
    return true
end

function M.DailyAverage(base, event, prefab)
    local day, sum, samples = today(), 0, 0
    for _, row in ipairs(base.ledger or {}) do
        if row.complete and row.day < day and row.day >= day - 3 then
            sum, samples = sum + ((row[event] or {})[prefab] or 0), samples + 1
        end
    end
    return samples == 3 and sum / 3 or nil, samples
end

function M.OffscreenSources(base)
    local sources = M.Sources(base)
    for feeder in registry.Supplies() do
        if feederAvailable(base,feeder) then
            local box, container = feeder, feeder.components.container
            sources[#sources + 1] = { inst = box, component = container, feeder = base, available = function(prefab)
                local policy = box.components.pal_storage_owner
                return math.max(0, M.WithdrawableCount(box,prefab) - (policy and policy.reserve or 0))
            end }
        end
    end
    return sources
end

-- Simulate stack placement across every product sharing a chest. Per-product
-- capacity checks alone would reserve the same empty slot more than once.
function M.ValidateDeposits(base, deposits)
    local groups = {}
    for _, entry in ipairs(deposits) do
        local id = entry.destination
        groups[id] = groups[id] or {}
        groups[id][entry.prefab] = (groups[id][entry.prefab] or 0) + entry.amount
    end
    for id, counts in pairs(groups) do
        local box = M.Find(base, id)
        if not box then return false, "收货箱授权已改变" end
        local container, slots = box.components.container, {}
        for slot = 1, container:GetNumSlots() do
            local item = container:GetItemInSlot(slot)
            if item then slots[slot] = { prefab = item.prefab, count = M.Quantity(item), maximum = item.components.stackable and item.components.stackable.maxsize or 1 } end
        end
        local prefabs = {}
        for prefab in pairs(counts) do prefabs[#prefabs + 1] = prefab end
        table.sort(prefabs)
        for _, prefab in ipairs(prefabs) do
            local probe = SpawnPrefab(prefab)
            if not probe then return false, "产物不可用" end
            local ok = M.Accepts(base, box, probe)
            local policy, wanted = box.components.pal_storage_owner, counts[prefab]
            if not ok or policy and policy.limit > 0 and items.Count(container, prefab) + wanted > policy.limit then probe:Remove() return false, "收货箱已满或停止收货" end
            local maximum = probe.components.stackable and probe.components.stackable.maxsize or 1
            for slot = 1, container:GetNumSlots() do
                local current = slots[slot]
                if current and current.prefab == prefab then
                    local amount = math.min(wanted, current.maximum - current.count)
                    current.count, wanted = current.count + amount, wanted - amount
                end
            end
            for slot = 1, container:GetNumSlots() do
                if wanted > 0 and not slots[slot] and container:CanTakeItemInSlot(probe, slot) then
                    local amount = math.min(wanted, maximum)
                    slots[slot], wanted = { prefab = prefab, count = amount, maximum = maximum }, wanted - amount
                end
            end
            probe:Remove()
            if wanted > 0 then return false, "共用仓位不足" end
        end
    end
    return true
end

function M.SampleAllows(base, box, item)
    base.storage_samples = base.storage_samples or {}
    local id = M.ID(box)
    if not id then return false end
    local samples = base.storage_samples[id] or {}
    base.storage_samples[id] = samples
    for _, stored in pairs(box.components.container.slots) do
        if not stored:HasTag("pal_sphere") and not stored:HasTag("pal_gear") and not stored.components.container then samples[stored.prefab] = true end
    end
    return samples[item.prefab] == true
end

M.Presets = {
    pioneer = { log = 80, rocks = 50, meatballs = 10, seeds = 3 },
    winter = { log = 160, charcoal = 40, meatballs = 20, pc_pal_ration = 40 },
    expedition = { meatballs = 20, pc_pal_ration = 40, healingsalve = 8 },
}

local function goal(average, days, fallback)
    return average and average>0 and math.ceil(average * days) or fallback
end

function M.UsableStock(base, prefab, warehouses)
    local usable, expiring = 0, 0
    for _, box in ipairs(warehouses or M.Warehouses(base)) do
        local available, stale = 0, 0
        if prefab == "fish" then
            if box.prefab == "fish_box" then
                local counted = {}
                for _, item in pairs(box.components.container.slots) do
                    if M.IsLiveFish(item) and not counted[item.prefab] then
                        counted[item.prefab] = true
                        available = available + M.Available(base, box, item.prefab)
                    end
                end
            end
        else
            available = M.Available(base, box, prefab)
        end
        usable = usable + available
        if available>0 then
            for _, item in pairs(box.components.container.slots) do
                if item.prefab == prefab and M.CanWithdrawItem(box,item) and item.components.perishable
                    and item.components.perishable:GetPercent() < .25 then
                    stale = stale + M.Quantity(item)
                end
            end
            expiring = expiring + math.min(available, stale)
        end
    end
    return usable, expiring
end

-- A same-age batch can spoil before stock drops below the reorder point.
-- Replace only the missing fresh reserve, not the whole expiring batch.
function M.FreshMealGap(target, stock, expiring)
    if target<=0 or expiring<=0 then return 0 end
    return math.max(0,math.ceil(target/4)-math.max(0,stock-expiring))
end

function M.SeasonSupply(base, preset, days)
    local result = { preset = preset or "pioneer", items = {}, sample_days = 3 }
    days = tonumber(days) or 3
    days = math.max(1, math.min(100, days))
    result.horizon = days
    local warehouses = M.Warehouses(base)
    for prefab, target in pairs(M.Presets[result.preset] or M.Presets.pioneer) do
        local usable, expiring = M.UsableStock(base, prefab, warehouses)
        local average, samples = M.DailyAverage(base, "used", prefab)
        local row = { prefab = prefab, available = usable, expiring = expiring, daily_use = average, samples = samples,
            status = not average and "样本不足" or average == 0 and "暂无消耗" or "已实测",
            days = average and average > 0 and usable / average or nil,
            target = goal(average,days,target) }
        row.gap = math.max(0,row.target - usable,
            prefab=="meatballs" and M.FreshMealGap(row.target,usable,expiring) or 0)
        result.items[#result.items + 1] = row
        if row.days and (not result.days or row.days < result.days) then result.days, result.urgent = row.days, prefab end
    end
    table.sort(result.items, function(a, b) return a.prefab < b.prefab end)
    return result
end
function M.SupplyGoals(row, preset)
    local goals = {}
    for _,days in ipairs({3,5,15}) do
        goals[tostring(days)] = goal(row.daily_use,days,M.Presets[preset][row.prefab])
    end
    return goals
end

function M.ApplySupply(base, preset, days)
    local preview = M.SeasonSupply(base,preset,days)
    base.supply_preset, base.supply_days, base.supply_preview = preset, preview.horizon, preview
    for _,row in ipairs(preview.items) do
        base.production_targets[row.prefab] = row.target
        base.production_active[row.prefab] = row.gap > 0
    end
end
local function summarize(counts, limit)
    local keys, total, summary = {}, 0, {}
    for prefab, count in pairs(counts) do keys[#keys + 1], total = prefab, total + count end
    table.sort(keys, function(a, b) return counts[a] > counts[b] or (counts[a] == counts[b] and a < b) end)
    for i = 1, math.min(limit, #keys) do
        local key = keys[i]
        summary[i] = S.ItemName(key) .. "x" .. counts[key]
    end
    if #keys > limit then summary[#summary + 1] = "另" .. (#keys - limit) .. "种" end
    return #keys > 0 and table.concat(summary, "、") or "暂无", total
end
function M.DescribeBox(base, inst)
    local storage, container = inst.components.pal_storage_owner, inst.components.container
    local counts, used, expiring = {}, 0, 0
    for _, item in pairs(container.slots) do
        if item:IsValid() then
            used = used + 1
            counts[item.prefab] = (counts[item.prefab] or 0) + (item.components.stackable and item.components.stackable:StackSize() or 1)
            if item.components.perishable and item.components.perishable:GetPercent() < 0.25 then expiring = expiring + M.Quantity(item) end
        end
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    return { id = storage.id, prefab = inst.prefab, name = places.Name(storage), owner = access.Owner(inst),
        location = places.Location(base, inst), custom_name = storage.box_name,
        x = x, z = z, distance = math.floor(math.sqrt(base.inst:GetDistanceSqToInst(inst)) * 2.5) / 10,
        filter = storage.filter, filter_name = labels[storage.filter], auto = M.AllowsWithdrawal(base, inst),
        reserve = storage.reserve, limit = storage.limit, used = used, slots = container:GetNumSlots(), expiring = expiring,
        samples = M.Copy(base.storage_samples and base.storage_samples[storage.id] or {}),
        summary = used > 0 and summarize(counts, 4) or "空箱" }
end
function M.Snapshot(base)
    local snapshot = { warehouses = {}, history = {} }
    for _, inst in ipairs(M.Warehouses(base)) do
        if M.ID(inst) ~= nil then
            snapshot.warehouses[#snapshot.warehouses + 1] = M.DescribeBox(base, inst)
        end
    end
    local day = today()
    for _, row in ipairs(base.ledger or {}) do
        if row.day <= day and row.day > day - 7 then
            local info = { day = row.day }
            for _, key in ipairs(fields) do info[key], info[key .. "_count"] = summarize(row[key], 8) end
            snapshot.history[#snapshot.history + 1] = info
        end
    end
    return snapshot
end
local function choice(list, current, value)
    for i, option in ipairs(list) do
        if value == "next" and current == option then return list[i % #list + 1] end
        if value == tostring(option) then return option end
    end
end
function M.Handle(base, player, op, value, id)
    if player == nil or not access.CanUse(base, player.userid) then return "没有这个基地的管理权限。" end
    local inst = M.Find(base, id)
    if not inst and op ~= "warehouse_auto" and base:IsMember(player.userid) then
        for sign in registry.Stations() do
            if sign:IsValid() and sign.components.pal_workplace.configurable and base:IsMember(sign.components.pal_workplace.builder)
                and sign:GetDistanceSqToInst(base.inst) > base.radius ^ 2
                and M.ManagedArea(base, sign) then
                for _, box in ipairs(M.FieldStorage(base, sign)) do
                    if M.ID(box) == id then inst = box break end
                end
                if inst then break end
            end
        end
    end
    if inst == nil then return "仓库已移走或不在当前基地。" end
    local owner, storage = access.Owner(inst), inst.components.pal_storage_owner
    if player.userid ~= (owner or base.owner) then return "只有建造者能改这个仓库的规则。" end
    if op == "warehouse_name" then
        local name = places.Clean(value)
        if not name then return "箱名不能为空，最多 12 个汉字。" end
        storage.box_name = name
        places.Sync(storage)
        return "收货箱已改名为「" .. name .. "」。"
    elseif op == "warehouse_filter" then
        local nextFilter = choice(filters, storage.filter, value)
        if nextFilter == nil then return "请选择有效的收货分类。" end
        storage.filter = nextFilter
        return nextFilter == "closed" and "伙伴暂停向这个箱子送货。" or ("收货分类：" .. labels[nextFilter] .. "。手动存放不受影响。")
    elseif op == "warehouse_reserve" or op == "warehouse_limit" then
        local field = op == "warehouse_reserve" and "reserve" or "limit"
        local amount = choice(limits, storage[field], value)
        if amount == nil then return "请选择有效的库存数量。" end
        storage[field] = amount
        if storage.limit > 0 and storage.reserve >= storage.limit then return "保留量不低于上限，自动入库的物资将全部留存。" end
        if field == "reserve" then return "每种物品保留 " .. amount .. " 件，超出部分才能自动取用。" end
        return amount == 0 and "已取消入库上限。" or ("每种物品最多收 " .. amount .. " 件，已有物品不移走。")
    elseif op == "warehouse_auto" then
        if owner == nil then return "旧箱子没有建造者记录，只收货。自动取用请使用自己的箱子。" end
        storage.auto = not storage.auto
        if not storage.auto then require("palcraft/battle_supply").Revoke(storage) end
        return storage.auto and "已允许基地自动取用，保留量仍然生效。" or "已禁止自动取用，伙伴仍可按分类送货。"
    elseif op == "warehouse_samples" then
        local samples, count = {}, 0
        if value == "remember" then
            for _, item in pairs(inst.components.container.slots) do
                if not item.components.container and not item.components.equippable and not item:HasTag("pal_sphere") and not item:HasTag("pal_gear") then samples[item.prefab] = true end
            end
        else
            for prefab in tostring(value):gmatch("[^,]+") do
                if not prefab:match("^[%w_]+$") or #prefab > 80 then return "样品名称无效" end
                count = count + 1 if count > 32 then return "样品最多32种" end
                samples[prefab] = true
            end
        end
        base.storage_samples = base.storage_samples or {} base.storage_samples[storage.id] = samples
        return "样品清单已保存，箱子取空后仍记得"
    end
    return "请重新选择仓库操作。"
end
return M
