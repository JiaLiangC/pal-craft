local access = require("palcraft/access")
local catalog = require("palcraft/career_data")
local items = require("palcraft/items")
local registry = require("palcraft/registry")
local places = require("palcraft/place_names")
local M = {}

-- Keep existing pc_pal_storage instances usable after retiring their recipe.
local field_chests = { treasurechest = true, dragonflychest = true, pc_pal_storage = true }
local function warehouseType(name)
    return field_chests[name] == true or name == "pc_pal_supply_crate"
end
local registered = setmetatable({}, { __mode = "k" })
local filters = { "all", "wood", "seeds", "ore", "food", "supply", "other", "closed" }
local labels = { all = "全部", wood = "木材", seeds = "种子", ore = "矿石", food = "食物",
    supply = "补给品", other = "杂物", closed = "暂停收货" }
local limits = { 0, 4, 8, 12, 20, 40, 80, 160 }
local categories = {}
for category, prefabs in pairs({
    wood = { "log", "boards", "livinglog", "twigs", "charcoal" },
    seeds = { "pinecone", "acorn", "twiggy_nut", "palmcone_seed", "seeds" },
    ore = { "flint", "rocks", "nitre", "goldnugget", "marble", "cutstone", "moonrocknugget",
        "moonglass", "thulecite", "thulecite_pieces", "ice", "rock_avocado_fruit" },
    supply = { "pc_pal_ration", "pc_pal_spiritfeed", "pc_pal_toolkit" },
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
    for _, n in ipairs(limits) do if value == n then return n end end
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
    local storage = inst.components.pal_storage_owner
    return storage ~= nil and storage.id or nil
end

local function fieldStore(base, sign, inst)
    return sign ~= nil and sign:IsValid() and base.owner ~= nil and M.IsWarehouse(inst)
        and field_chests[inst.prefab] == true and not inst:IsInLimbo()
        and access.Owner(inst) == base.owner and sign:GetDistanceSqToInst(inst) <= 12 ^ 2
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
    if owner ~= nil and not access.CanUse(base, owner) then return false end
    return access.BaseFor(inst, owner or base.owner) == base.inst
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
    for _, inst in ipairs(M.Warehouses(base)) do count = count + items.Count(inst.components.container, prefab) end
    return count
end
function M.AllowsWithdrawal(base, inst)
    if not localStore(base, inst) or access.Owner(inst) == nil then return false end
    local storage = inst.components.pal_storage_owner
    if storage == nil or storage.auto == nil then return M.DefaultAuto(inst) end
    return storage.auto == true
end
function M.Available(base, inst, prefab)
    if not M.AllowsWithdrawal(base, inst) then return 0 end
    local storage = inst.components.pal_storage_owner
    return math.max(0, items.Count(inst.components.container, prefab) - (storage and storage.reserve or 0))
end
function M.Priority(inst, item)
    local storage = inst.components.pal_storage_owner
    return storage ~= nil and storage.filter == category(item) and 500 or 0
end
local function acceptsItem(inst, item)
    if item == nil or not item:IsValid() or item:HasTag("irreplaceable")
        or item:HasTag("pal_sphere") or item.components.container ~= nil then return false, 0 end
    local storage, container = inst.components.pal_storage_owner, inst.components.container
    local filter = storage and storage.filter or "all"
    if filter ~= "all" and filter ~= category(item) then return false, 0 end
    local room = item.components.stackable and item.components.stackable:StackSize() or 1
    if storage ~= nil and (storage.limit or 0) > 0 then
        room = math.min(room, storage.limit - items.Count(container, item.prefab))
    end
    if room <= 0 then return false, 0 end
    if container.CanAcceptCount ~= nil then
        room = math.min(room, container:CanAcceptCount(item))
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

function M.Accepts(base, inst, item)
    if not localStore(base, inst) then return false, 0 end
    return acceptsItem(inst, item)
end
function M.FieldAccepts(base, sign, inst, item)
    if not fieldStore(base, sign, inst) then return false, 0 end
    return acceptsItem(inst, item)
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
            local clean = { day = row.day }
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
function M.Record(base, event, prefab, count)
    if base == nil or not validEntry(prefab, count)
        or (event ~= "received" and event ~= "used" and event ~= "produced") then return end
    local day = today()
    base.ledger = base.ledger or {}
    local book = base.ledger
    if book[1] == nil or book[1].day ~= day then
        for i = #book, 1, -1 do
            if book[i].day <= day - 7 or book[i].day > day then table.remove(book, i) end
        end
        if book[1] == nil or book[1].day ~= day then
            table.insert(book, 1, { day = day, received = {}, used = {}, produced = {} })
        end
    end
    local totals = book[1][event]
    totals[prefab] = math.min(1000000000, (totals[prefab] or 0) + count)
end
local function displayName(prefab)
    return STRINGS.NAMES[string.upper(prefab)] or prefab
end
local function summarize(counts, limit)
    local keys, total, summary = {}, 0, {}
    for prefab, count in pairs(counts) do keys[#keys + 1], total = prefab, total + count end
    table.sort(keys, function(a, b) return counts[a] > counts[b] or (counts[a] == counts[b] and a < b) end)
    for i = 1, math.min(limit, #keys) do
        local key = keys[i]
        summary[i] = displayName(key) .. "×" .. counts[key]
    end
    if #keys > limit then summary[#summary + 1] = "另" .. (#keys - limit) .. "种" end
    return #keys > 0 and table.concat(summary, "、") or "暂无", total
end
function M.DescribeBox(base, inst)
    local storage, container = inst.components.pal_storage_owner, inst.components.container
    local counts, used = {}, 0
    for _, item in pairs(container.slots) do
        if item:IsValid() then
            used = used + 1
            counts[item.prefab] = (counts[item.prefab] or 0) + (item.components.stackable and item.components.stackable:StackSize() or 1)
        end
    end
    local x, _, z = inst.Transform:GetWorldPosition()
    return { id = storage.id, name = places.Name(storage), owner = access.Owner(inst),
        location = places.Location(base, inst), custom_name = storage.box_name,
        x = x, z = z, distance = math.floor(math.sqrt(base.inst:GetDistanceSqToInst(inst)) * 2.5) / 10,
        filter = storage.filter, filter_name = labels[storage.filter], auto = M.AllowsWithdrawal(base, inst),
        reserve = storage.reserve, limit = storage.limit, used = used, slots = container:GetNumSlots(),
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
    if not inst and op ~= "warehouse_auto" and player.userid == base.owner then
        for sign in registry.Stations() do
            if sign:IsValid() and sign.components.pal_workplace.configurable and sign.components.pal_workplace.builder == base.owner
                and sign:GetDistanceSqToInst(base.inst) > base.radius ^ 2
                and require("palcraft/routes").Managed(base, sign) then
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
        return storage.auto and "已允许基地自动取用，保留量仍然生效。" or "已禁止自动取用，伙伴仍可按分类送货。"
    end
    return "请重新选择仓库操作。"
end
return M
