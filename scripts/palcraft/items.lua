local M = {}
function M.Visit(component, visit, include_overflow)
    if not component then return end
    local seen = {}
    local function scan(source)
        for _, item in pairs(source.slots or source.itemslots or {}) do
            if item:IsValid() and not seen[item] then seen[item] = true visit(item, source) end
        end
        local active = source.GetActiveItem and source:GetActiveItem() or source.activeitem
        if active and active:IsValid() and not seen[active] then seen[active] = true visit(active, source) end
    end
    scan(component)
    local overflow = include_overflow ~= false and component.GetOverflowContainer and component:GetOverflowContainer()
    if overflow then scan(overflow) end
end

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

-- DST's itemlose can transfer a stack before the old container clears owner.
-- A nil owner after RemoveItem is therefore not sufficient proof of custody.
function M.DetachFrom(holder, item, count)
    if not item or not item:IsValid() then return nil end
    if not holder:GetItemSlot(item) and (not holder.GetActiveItem or holder:GetActiveItem() ~= item) then return nil end
    local stack = item.components.stackable
    if count and stack and stack:StackSize() > count then
        local owner = item.components.inventoryitem.owner
        local part = stack:Get(count)
        if not part or part == item or not part:IsValid() then return nil end
        -- DST Stackable:Get parents the split to its source without assigning a slot.
        -- Match Container:RemoveItem_Internal, but never detach a callback's new deposit.
        local inv = part.components.inventoryitem
        if not inv then return nil end
        if inv.owner then
            if inv.owner ~= owner or holder:GetItemSlot(part)
                or holder.GetActiveItem and holder:GetActiveItem() == part then return nil end
            inv:OnRemoved()
        end
        if part:IsValid() and not inv.owner then return part end
        return nil
    end
    local moved = false
    local function transferred() moved = true end
    item:ListenForEvent("onputininventory", transferred)
    local ok, part = pcall(holder.RemoveItem, holder, item, true)
    item:RemoveEventCallback("onputininventory", transferred)
    if not ok then error(part, 0) end
    if moved or part ~= item or not item:IsValid() or item.components.inventoryitem.owner then return nil end
    return part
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

function M.Count(container, prefab, include_overflow)
    local count = 0
    M.Visit(container, function(item)
        if item.prefab == prefab then
            count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1)
        end
    end, include_overflow)
    return count
end

function M.Consume(container, prefab, count)
    if M.Count(container, prefab) < count then return false end
    local candidates = {}
    M.Visit(container, function(item) if item.prefab == prefab then candidates[#candidates + 1] = item end end)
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
