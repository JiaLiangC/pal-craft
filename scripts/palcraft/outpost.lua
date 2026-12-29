-- A field store is never a camp warehouse. Only a designated carrier may withdraw.
local M = {}
local places = require("palcraft/place_names")
local function stores(base, zone)
    if not base:IsMember(zone.builder) or zone.base ~= base.id or zone.unbound
        or zone.inst:GetDistanceSqToInst(base.inst) <= base.radius ^ 2 then return {} end
    return require("palcraft/logistics").FieldStorage(base, zone.inst)
end

local function selected(base, zone)
    if zone.source == nil or zone.source == zone.destination then return nil end
    for _, inst in ipairs(stores(base, zone)) do
        local policy = inst.components.pal_storage_owner
        -- The sign authorizes this haul only. Never enable general withdrawals
        -- from a vanilla chest if a camp is later built around it.
        if policy and policy.id == zone.source then return inst end
    end
end

function M.Choices(base, zone)
    local result = {}
    for _, box in ipairs(stores(base, zone)) do
        local entry = require("palcraft/logistics").DescribeBox(base, box)
        entry.field = true
        result[#result + 1] = entry
    end
    return result
end

function M.Describe(base, zone)
    local hint = "自己送回基地，或选牌旁 3 格内自己的木箱或龙鳞箱，由同区专职搬运伙伴取货。"
    if zone.source then
        local box = selected(base, zone)
        if not box then return "暂存：不可用", "箱子已拆、已归入营地或已禁用取货。点此重新选择。" end
        return "交接：" .. places.Name(box.components.pal_storage_owner), hint
    end
    return "自己送回基地", hint
end

function M.Disable(base, zone)
    zone.source = nil
end

function M.Next(base, zone, requested)
    local choices, index = stores(base, zone), 1
    for i, inst in ipairs(choices) do
        if inst.components.pal_storage_owner.id == zone.source then index = i + 1 end
    end
    local linked = {}
    for station in require("palcraft/registry").Stations() do
        local other = station:IsValid() and station.components.pal_workplace
        if other and other ~= zone and other.source then linked[other.source] = true end
    end
    while choices[index] and linked[choices[index].components.pal_storage_owner.id] do index = index + 1 end
    local next_store = choices[index]
    if requested and requested ~= "next" then
        if requested == "" then
            M.Disable(base, zone)
            return "采集伙伴会自己送回基地。原箱物资保留。"
        end
        if linked[requested] then return "这个暂存箱已被其他区域使用。" end
        next_store = nil
        for _, box in ipairs(choices) do
            if box.components.pal_storage_owner.id == requested then next_store = box break end
        end
        if not next_store then return "暂存箱已失效，请重新选择。" end
    end
    if not next_store then
        if not zone.source then return "请在营地外、木牌旁 3 格内放自己的木箱或龙鳞箱。" end
        M.Disable(base, zone)
        return "已停止暂存和自动取货，箱中物资保留。"
    end
    local policy = next_store.components.pal_storage_owner
    M.Disable(base, zone)
    zone.source = policy.id
    return "采集伙伴会先存进「" .. places.Name(policy) .. "」。点「谁来搬」选伙伴，基地箱旁不用立牌。"
end

function M.IsDrop(base, pet, target)
    local zone = require("palcraft/logistics").Zone(base, pet)
    return zone ~= nil and not zone:Contains(zone.haulers, pet.components.pal_career.profile.id) and selected(base, zone) == target
end

function M.DropTarget(base, zone, item)
    local logistics = require("palcraft/logistics")
    local source = selected(base, zone)
    if not source then return nil, "暂存箱无法使用，请检查授权或重选箱子。" end
    if not logistics.FieldAccepts(base, zone.inst, source, item) then return nil, "暂存箱已满或拒收，等待搬运。" end
    return source
end

local function roomFor(base, pet, dest, item)
    local logistics = require("palcraft/logistics")
    if not dest then return 0 end
    if logistics.IsLiveFish(item) then
        local _, room = logistics.Accepts(base, dest, item)
        return math.min(room, logistics.Quantity(item))
    end
    return require("palcraft/work_leases").DeliveryRoom(base, dest, item, pet)
end

local function pick(base, pet, source)
    local logistics = require("palcraft/logistics")
    local reserve = source.components.pal_storage_owner.reserve or 0
    local reason
    for _, item in pairs(source.components.container.slots) do
        if logistics.CanWithdrawItem(source,item) then
            local free = logistics.WithdrawableCount(source,item.prefab) - reserve
            local dest, unavailable = base:StorageFor(item, pet)
            local room = roomFor(base, pet, dest, item)
            if room > 0 and free > 0 then return item, math.min(room, free), dest end
            reason = free > 0 and unavailable or reason
                or (free <= 0 and "暂存箱已达到保留量。" or "营地收货箱已满或过滤规则拒收。")
        end
    end
    return nil, reason
end

function M.CanHaul(base, pet, zone)
    local w = pet and pet:IsValid() and pet.components.pal_worker
    return w and zone and w.base == base.inst and not w.standby and not w.followonly
        and w:Level("haul") > 0 and require("palcraft/work_preferences").Allowed(w, "haul")
        and w:CanTakeOrder() and base:IsMember(pet.components.pal_companion.owner)
        and zone:Contains(zone.haulers, pet.components.pal_genetics.id)
        and require("palcraft/logistics").Zone(base, pet) == zone and zone:Allows(pet)
end

function M.Hauler(base, zone)
    local fallback
    for _,id in ipairs(zone.haulers) do
        local pet = require("palcraft/registry").Pal(id)
        if base.workers[pet] and M.CanHaul(base, pet, zone) then
            if pet.pal_species.id == "beefalo" then return id end
            fallback = fallback or id
        end
    end
    return fallback
end

function M.Job(base, pet, zone)
    if not M.CanHaul(base, pet, zone) then return nil end
    local source = selected(base, zone)
    if not source then return nil, "暂存箱不可用，请检查取用授权。" end
    if not base:CanReserve(source) or (source._pal_work_cooldown or 0) > GetTime() then return nil end
    local item, reason = pick(base, pet, source)
    if not item then return nil, reason end
    return { kind = "haul", target = source, outpost = true }
end

local function returnParcel(pet, target, storage, slot, item, parcel, amount, owner)
    local items = require("palcraft/items")
    local function free()
        return parcel and parcel:IsValid() and not parcel.components.inventoryitem.owner
    end
    if parcel and parcel:IsValid() and parcel.components.inventoryitem.owner == pet
        and pet:IsValid() and pet.components.inventory:GetItemSlot(parcel)
        and require("palcraft/logistics").Quantity(parcel) == amount then
        parcel = items.DetachFrom(pet.components.inventory, parcel)
    end
    if not free() then return end
    if target:IsValid() and target.components.container == storage and require("palcraft/access").Owner(target) == owner then
        local stack = item ~= parcel and item:IsValid() and item.components.stackable
        if stack and storage:GetItemSlot(item) and (not stack.CanStackWith or stack:CanStackWith(parcel)) then
            parcel = stack:Put(parcel)
        end
        if free() and target:IsValid() and target.components.container == storage
            and storage:GiveItem(parcel, slot, nil, false) then return end
    end
    if free() and (target:IsValid() or pet:IsValid()) then items.Drop(parcel, target:IsValid() and target or pet) end
end

function M.Load(base, pet, target)
    local logistics = require("palcraft/logistics")
    local leases = require("palcraft/work_leases")
    local items = require("palcraft/items")
    local zone = base and pet and pet:IsValid() and logistics.Zone(base, pet)
    if not zone or not target or target._pal_loading or not M.CanHaul(base, pet, zone)
        or selected(base, zone) ~= target or pet:GetDistanceSqToInst(target) > 9 then return false end
    local w = pet.components.pal_worker
    if w._loading_relay or w.pending_release or w:Cargo() or not leases.Valid(w) then return false end
    local function ownsSource()
        local claim = base.reservations[target]
        if w._work_lease and w._work_lease.claim then
            return claim == w._work_lease.claim and claim.pet == pet and claim.expires > GetTime()
        end
        return base:CanReserve(target)
    end
    if not ownsSource() then return false end
    local item, room, dest = pick(base, pet, target)
    if not item then return false, room end
    local amount = math.min(room, w:Capacity() - w:LoadCount())
    if amount < 1 then return false end

    local source, destination, storage = zone.source, zone.destination, target.components.container
    local policy, owner = target.components.pal_storage_owner, require("palcraft/access").Owner(target)
    local epoch = policy._pc_withdraw_epoch
    local slot, prefab = storage:GetItemSlot(item), item.prefab
    local job, plan, lease, virtual = w.job, w.plan, w._work_lease, w.virtual
    local handoff = base.handoffs and base.handoffs[source]
    local parcel
    -- Both splitting the stack and accepting it can dispatch synchronous events.
    local function authorized(loaded)
        if not base.inst:IsValid() or not target:IsValid() or target.components.container ~= storage
            or target.components.pal_storage_owner ~= policy or policy._pc_withdraw_epoch ~= epoch
            or require("palcraft/access").Owner(target) ~= owner
            or not zone.inst:IsValid() or zone.source ~= source or zone.destination ~= destination
            or w.job ~= job or w.plan ~= plan or w._work_lease ~= lease or w.virtual ~= virtual
            or w.pending_release or not M.CanHaul(base, pet, zone) or not leases.Valid(w) or not ownsSource()
            or selected(base, zone) ~= target or pet:GetDistanceSqToInst(target) > 9
            or logistics.Quantity(parcel) ~= amount or parcel.prefab ~= prefab then return false end
        local owner = parcel.components.inventoryitem.owner
        if loaded then
            if owner ~= pet or w:Cargo() ~= parcel or w:LoadCount() > w:Capacity() then return false end
        elseif owner or w:Cargo() or w:LoadCount() + amount > w:Capacity() then return false end
        return logistics.WithdrawableCount(target,prefab) >= (policy.reserve or 0)
            and base:StorageFor(parcel, pet) == dest and roomFor(base, pet, dest, parcel) >= amount
    end
    w._loading_relay, target._pal_loading = true, true
    local ok, accepted = pcall(function()
        parcel = items.DetachFrom(storage, item, amount)
        return authorized(false) and pet.components.inventory:GiveItem(parcel) and authorized(true)
    end)
    local returned, err = true
    if not ok or not accepted then
        returned, err = pcall(returnParcel, pet, target, storage, slot, item, parcel, amount, owner)
    end
    w._loading_relay, target._pal_loading = nil, nil
    if not ok then error(accepted, 0) end
    if not returned then error(err, 0) end
    if not accepted then return false end

    w.batch_started = nil
    if handoff and base.handoffs and base.handoffs[source] == handoff
        and handoff.prefab == prefab and handoff.remaining > 0 then
        handoff.remaining = math.max(0, handoff.remaining - amount)
        local producer = require("palcraft/registry").Pal(handoff.collector)
        if producer and producer:IsValid() and producer.components.pal_worker.base == base.inst then
            producer.components.pal_worker:NoteActivity("handoff", zone.inst)
            w:NoteActivity("handoff", zone.inst)
            w.haul_source_id = handoff.collector
            require("palcraft/pal_world_loop").TriggerDuoHandshake(producer, pet)
            base:MarkActivity("handoff", zone.inst)
            producer.components.pal_worker.route_open = true
        end
    end
    return true, parcel
end

function M.RecordDrop(base, pet, zone, target, prefab, count)
    if not zone or selected(base, zone) ~= target or count <= 0 then return false end
    base.handoffs = base.handoffs or {}
    local id = require("palcraft/logistics").ID(target)
    local collector = pet.components.pal_companion:GetRecord()
    if not collector then return false end
    local entry = base.handoffs[id]
    if not entry or entry.collector ~= collector.id or entry.prefab ~= prefab then
        entry = { collector = collector.id, prefab = prefab, remaining = 0 }
        base.handoffs[id] = entry
    end
    entry.remaining = entry.remaining + count
    return true
end

return M
