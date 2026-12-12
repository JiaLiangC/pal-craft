local M = {}

function M.TakeOne(item)
    if item == nil or not item:IsValid() then return nil end
    if item.components.stackable ~= nil and item.components.stackable:StackSize() > 1 then
        return item.components.stackable:Get(1)
    end
    if item.components.inventoryitem ~= nil and item.components.inventoryitem.owner ~= nil then
        return item.components.inventoryitem:RemoveFromOwner(true)
    end
    return item
end
function M.TakeAmount(item, count)
    if item == nil or not item:IsValid() then return nil end
    local stack = item.components.stackable
    if stack ~= nil and stack:StackSize() > count then return stack:Get(count) end
    if item.components.inventoryitem ~= nil and item.components.inventoryitem.owner ~= nil then
        return item.components.inventoryitem:RemoveFromOwner(true)
    end
    return item
end

function M.Drop(item, inst)
    if item.components.inventoryitem ~= nil and item.components.inventoryitem.owner ~= nil then
        item.components.inventoryitem:RemoveFromOwner(true)
    end
    item.Transform:SetPosition(inst.Transform:GetWorldPosition())
end

function M.FirstCargo(inst)
    local inventory = inst.components.inventory
    if inventory ~= nil then
        for _, item in pairs(inventory.itemslots) do if item:IsValid() then return item end end
    end
end
function M.InventoryCount(inst)
    local count = 0
    if inst.components.inventory ~= nil then
        for _, item in pairs(inst.components.inventory.itemslots) do
            count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1)
        end
    end
    return count
end

function M.Count(container, prefab)
    local count = 0
    for _, item in pairs(container.slots) do
        if item:IsValid() and item.prefab == prefab then
            count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1)
        end
    end
    return count
end

function M.Consume(container, prefab, count)
    if M.Count(container, prefab) < count then return false end
    local candidates = {}
    for _, item in pairs(container.slots) do
        if item.prefab == prefab then candidates[#candidates + 1] = item end
    end
    for _, item in ipairs(candidates) do
        while count > 0 and item:IsValid() do
            local single = M.TakeOne(item)
            if single == nil then return false end
            single:Remove()
            count = count - 1
        end
        if count == 0 then return true end
    end
    return false
end

return M
