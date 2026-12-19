-- Only the container, stack and positional interfaces are simulated. Ownership,
-- guard reserves, quotas, escrow and settlement use the server modules.
local M = {}
local items = require("palcraft/items")
local supply = require("palcraft/battle_supply")
local registry = require("palcraft/registry")

local function portion(count)
    local stack, inventory = { count = count, maxsize = 40 }, {}
    local item = { prefab = "honey", components = { stackable = stack, inventoryitem = inventory } }
    function item:IsValid() return not self.removed end
    function item:Remove() self.removed = true end
    function stack:StackSize() return self.count end
    function stack:Get(n)
        assert(n > 0 and n < self.count, "invalid split")
        self.count = self.count - n
        return portion(n)
    end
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
        IsInLimbo = function() return false end, GetDistanceSqToInst = function() return 0 end }
end

function M.open(S, c, owner)
    local mode = c.supplyMode or "off"
    local initial = S.number(c.honey, 10, 0, 1000)
    local reserve = S.number(c.honeyReserve, 0, 0, 1000)
    local limit = S.number(c.supplyLimit, 4, 0, 20)
    assert(initial % 1 == 0 and reserve % 1 == 0 and limit % 1 == 0, "integer supplies required")
    local terminal, box = stationary("pc_dark_terminal"), stationary("treasurechest")
    local base = { id = "sim_base", inst = terminal, owner = owner.userid, radius = 16,
        candidates = { box }, ledger = {} }
    function base:IsMember(userid) return userid == self.owner end
    terminal.components.pal_base_terminal = base
    box.components.pal_storage_owner = { id = "sim_box", owner = owner.userid, auto = true, reserve = reserve }
    local container = { slots = {} }
    box.components.container = container
    function container:GiveItem(item)
        local i = 1
        while self.slots[i] do i = i + 1 end
        self.slots[i] = item
        local inv = item.components.inventoryitem
        inv.owner, inv.slot = box, i
        return true
    end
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
