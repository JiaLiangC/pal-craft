-- Only the container, stack and positional interfaces are simulated. Ownership,
-- guard reserves, quotas, escrow and settlement use the server modules.
local M = {}
local items = require("palcraft/items")
local supply = require("palcraft/battle_supply")
local registry = require("palcraft/registry")

local function portion(count,prefab)
    local stack, inventory = { count = count, maxsize = 40 }, {}
    local item = { prefab = prefab or "honey", components = { stackable = stack, inventoryitem = inventory } }
    local listeners = {}
    function item:ListenForEvent(key,fn) listeners[key]=fn end
    function item:RemoveEventCallback(key,fn) if listeners[key]==fn then listeners[key]=nil end end
    function item:PushEvent(key,data) if listeners[key] then listeners[key](self,data) end end
    function item:IsValid() return not self.removed end
    function item:Remove() self.removed = true end
    function stack:StackSize() return self.count end
    function stack:Get(n)
        assert(n > 0 and n < self.count, "invalid split")
        self.count = self.count - n
        local part = portion(n,item.prefab)
        part.components.inventoryitem.owner = inventory.owner
        return part
    end
    function inventory:OnRemoved() self.owner,self.slot=nil,nil end
    function inventory:RemoveFromOwner()
        local slots = self.owner.components.container.slots
        assert(slots[self.slot] == item, "missing supply lot")
        slots[self.slot], self.owner, self.slot = nil, nil, nil
        return item
    end
    return item
end

local function stationary(prefab)
    return { prefab = prefab, x = 0, z = 0, components = {}, IsValid = function() return true end,
        HasTag = function() return false end,
        GetPosition = function() return {x=0,y=0,z=0} end,
        IsInLimbo = function() return false end, GetDistanceSqToInst = function() return 0 end }
end

-- Shared owner/slot semantics for the supply and nursery transactions.
function M.store(prefab)
    local box = stationary(prefab)
    local container = { slots = {}, Close = function() end }
    box.components.container = container
    function container:GetItemSlot(item)
        local inv = item.components.inventoryitem
        if inv and inv.owner == box and self.slots[inv.slot] == item then return inv.slot end
    end
    function container:GetItemInSlot(slot) return self.slots[slot] end
    function container:RemoveItem(item)
        if self:GetItemSlot(item) then return item.components.inventoryitem:RemoveFromOwner(true) end
    end
    function container:GiveItem(item,slot)
        local i = slot or 1
        if slot and self.slots[slot] then return false end
        while self.slots[i] do i = i + 1 end
        self.slots[i] = item
        local inv = item.components.inventoryitem
        inv.owner, inv.slot = box, i
        item:PushEvent("onputininventory",box)
        return true
    end
    return box,container
end
M.portion=portion

function M.open(S, c, owner)
    local mode = c.supplyMode or "off"
    local initial = S.number(c.honey, 10, 0, 1000)
    local reserve = S.number(c.honeyReserve, 0, 0, 1000)
    local limit = S.number(c.supplyLimit, 4, 0, 20)
    assert(initial % 1 == 0 and reserve % 1 == 0 and limit % 1 == 0, "integer supplies required")
    local terminal = stationary("pc_dark_terminal")
    local box, container = M.store("treasurechest")
    local base = { id = "sim_base", inst = terminal, owner = owner.userid, radius = 16,
        candidates = { box }, ledger = {} }
    function base:IsMember(userid) return userid == self.owner end
    terminal.components.pal_base_terminal = base
    box.components.pal_storage_owner = { id = "sim_box", owner = owner.userid, auto = true, reserve = reserve }
    for n = initial, 1, -40 do container:GiveItem(portion(math.min(n, 40))) end
    registry.AddBase(terminal)
    assert(supply.Configure(base, owner, box, "adventure", mode, limit))
    return function()
        registry.RemoveBase(terminal)
        local left = items.Count(container, "honey")
        local used = base.ledger[1] and base.ledger[1].used.honey or 0
        assert(not base.battle_returns and initial == left + used, "honey ledger mismatch")
        assert(left >= math.min(initial, reserve), "honey floor breached")
        return { mode = mode, initial = initial, reserve = reserve, limit = limit,
            used = initial - left, logged = used, left = left }
    end
end

return M
