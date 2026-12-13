-- A field store is never a camp warehouse. Only a designated carrier may withdraw.
local M = {}
local places = require("palcraft/place_names")
local function stores(base, zone)
    if zone.builder ~= base.owner or zone.base ~= base.id or zone.unbound
        or zone.inst:GetDistanceSqToInst(base.inst) <= base.radius ^ 2 then return {} end
    return require("palcraft/logistics").FieldStorage(base, zone.inst)
end

local function selected(base, zone)
    if zone.source == nil or zone.source == zone.destination then return nil end
    for _, inst in ipairs(stores(base, zone)) do
        local policy = inst.components.pal_storage_owner
        if policy and policy.id == zone.source and policy.auto then return inst end
    end
end

function M.Choices(base, zone)
    local result = {}
    for _, box in ipairs(stores(base, zone)) do
        local storage = box.components.pal_storage_owner
        local x, _, z = box.Transform:GetWorldPosition()
        result[#result + 1] = { id = storage.id, name = places.Name(storage), custom_name = storage.box_name,
            owner = base.owner, x = x, z = z, location = places.Location(base, box),
            distance = math.floor(math.sqrt(base.inst:GetDistanceSqToInst(box)) * 2.5) / 10 }
    end
    return result
end

function M.Describe(base, zone)
    local hint = "在牌旁 3 格内放自己的分类箱，按名称选择并授权取货。"
    if zone.source then
        local box = selected(base, zone)
        if not box then return "暂存：不可用", "箱子已拆、已归入营地或已禁用取货。点此重新选择。" end
        return "暂存：" .. require("palcraft/place_names").Name(box.components.pal_storage_owner), hint
    end
    return #stores(base, zone) == 0 and "暂存：未建箱" or "暂存：未开启", hint
end

function M.Disable(base, zone)
    local current = selected(base, zone)
    if current then current.components.pal_storage_owner.auto = false end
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
            return "已停止暂存，箱中物资保留。"
        end
        if linked[requested] then return "这个暂存箱已被其他区域使用。" end
        next_store = nil
        for _, box in ipairs(choices) do
            if box.components.pal_storage_owner.id == requested then next_store = box break end
        end
        if not next_store then return "暂存箱已失效，请重新选择。" end
    end
    if not next_store then
        if not zone.source then return "请在野外岗位牌旁 3 格内建自己的伙伴分类箱，避开基地范围。" end
        M.Disable(base, zone)
        return "已停止暂存和自动取货，箱中物资保留。"
    end
    local policy = next_store.components.pal_storage_owner
    M.Disable(base, zone)
    zone.source, policy.auto = policy.id, true
    return "已授权暂存箱取货。请指定营地收货箱，并安排区域搬运伙伴。"
end

function M.IsDrop(base, pet, target)
    local zone = require("palcraft/routes").Zone(base, pet)
    return zone ~= nil and not zone:Contains(zone.haulers, pet.components.pal_career.profile.id) and selected(base, zone) == target
end

function M.DropTarget(base, zone, item)
    if not zone.destination then return nil, "请先指定营地收货箱。" end
    if #zone.haulers == 0 then return nil, "请给区域安排搬运伙伴，或关闭野外暂存。" end
    local logistics = require("palcraft/logistics")
    local source, dest = selected(base, zone), logistics.Find(base, zone.destination)
    if not source then return nil, "暂存箱无法使用，请检查授权或重选箱子。" end
    if not dest or not logistics.Accepts(base, dest, item) then return nil, "营地收货箱无法接收，请检查空位和过滤。" end
    if not logistics.FieldAccepts(base, zone.inst, source, item) then return nil, "暂存箱已满或拒收，等待搬运。" end
    return source
end

local function pick(base, zone, source)
    local logistics = require("palcraft/logistics")
    local dest = logistics.Find(base, zone.destination)
    if not dest or dest == source then return nil, "请指定可用的营地收货箱。" end
    local reserve = source.components.pal_storage_owner.reserve or 0
    local reason
    for _, item in pairs(source.components.container.slots) do
        if item:IsValid() and item.components.inventoryitem and item.components.inventoryitem.owner == source then
            local free = require("palcraft/items").Count(source.components.container, item.prefab) - reserve
            local accepted, room = logistics.Accepts(base, dest, item)
            if accepted and free > 0 then return item, math.min(room, free) end
            reason = free <= 0 and "暂存箱已达到保留量。" or "营地收货箱已满或过滤规则拒收。"
        end
    end
    return nil, reason
end

function M.Job(base, pet, zone)
    local source = selected(base, zone)
    if not source then return nil, "暂存箱不可用，请检查取用授权。" end
    if not base:CanReserve(source) or (source._pal_work_cooldown or 0) > GetTime() then return nil end
    local item, reason = pick(base, zone, source)
    if not item then return nil, reason end
    return { kind = "haul", target = source, outpost = true }
end

function M.Load(base, pet, target)
    local zone = base and require("palcraft/routes").Zone(base, pet)
    local worker = pet.components.pal_worker
    if not zone or not zone:Contains(zone.haulers, pet.components.pal_career.profile.id)
        or not target or selected(base, zone) ~= target or pet:GetDistanceSqToInst(target) > 3 ^ 2
        or not zone:Allows(pet) or worker:Cargo() then return false end
    local item, room = pick(base, zone, target)
    if not item then return false end
    local amount = math.min(room, require("palcraft/bond_data").Carry(pet) - worker:LoadCount())
    if amount < 1 then return false end
    local items = require("palcraft/items")
    local parcel = items.TakeAmount(item, amount)
    if not parcel then return false end
    if pet.components.inventory:GiveItem(parcel) then
        worker.batch_started = nil
        return true
    end
    if parcel:IsValid() and not parcel.components.inventoryitem.owner
        and not target.components.container:GiveItem(parcel) and parcel:IsValid() then items.Drop(parcel, target) end
    return false
end

return M
