local registry = require("palcraft/registry")
local balance = require("palcraft/balance")
local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local M, cache = {}, {}

local function findPlayer(userid, preferred)
    if preferred ~= nil and preferred:IsValid() and preferred.userid == userid then return preferred end
    for _, player in ipairs(AllPlayers) do if player.userid == userid and player:IsValid() then return player end end
end
function M.Sources(userid, preferred)
    local result, player = {}, findPlayer(userid, preferred)
    if player ~= nil and player.components.inventory ~= nil then
        result[#result + 1] = { inst = player, component = player.components.inventory, slots = player.components.inventory.itemslots }
        local overflow = player.components.inventory:GetOverflowContainer()
        if overflow ~= nil then result[#result + 1] = { inst = overflow.inst, component = overflow, slots = overflow.slots } end
    end
    for supply in registry.Supplies() do
        if supply:IsValid() and supply.components.pal_supply:GetOwner() == userid and supply.components.container ~= nil then
            result[#result + 1] = { inst = supply, component = supply.components.container, slots = supply.components.container.slots }
        end
    end
    return result
end
function M.Count(sources, prefab)
    local count = 0
    for _, source in ipairs(sources) do
        for _, item in pairs(source.slots or {}) do
            if item:IsValid() and item.prefab == prefab then
                count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1)
            end
        end
    end
    return count
end
function M.Invalidate(userid) cache[userid] = nil end
function M.Spend(userid, cost, preferred)
    local sources, escrow = M.Sources(userid, preferred), {}
    for prefab, count in pairs(cost) do if M.Count(sources, prefab) < count then return false end end
    local function rollback()
        for _, entry in ipairs(escrow) do
            if entry.item:IsValid() then
                if not entry.source.inst:IsValid() or not entry.source.component:GiveItem(entry.item) then
                    entry.item.Transform:SetPosition(entry.position:Get())
                end
            end
        end
    end
    for prefab, wanted in pairs(cost) do
        local candidates = {}
        for _, source in ipairs(sources) do
            for _, item in pairs(source.slots or {}) do
                if item:IsValid() and item.prefab == prefab then candidates[#candidates + 1] = { item = item, source = source } end
            end
        end
        for _, candidate in ipairs(candidates) do
            local available = candidate.item.components.stackable ~= nil and candidate.item.components.stackable:StackSize() or 1
            for _ = 1, math.min(wanted, available) do
                local position = candidate.source.inst:GetPosition()
                local single = items.TakeOne(candidate.item)
                if single == nil then rollback() return false end
                escrow[#escrow + 1] = { item = single, source = candidate.source, position = position }
                wanted = wanted - 1
            end
            if wanted <= 0 then break end
        end
        if wanted > 0 then rollback() return false end
    end
    for _, entry in ipairs(escrow) do entry.item:Remove() end
    M.Invalidate(userid)
    return true
end
function M.Budget(userid, preferred, force)
    local previous = cache[userid]
    if not force and previous ~= nil and GetTime() - previous.time < 5 then return previous end
    local sources, housing = M.Sources(userid, preferred), 1
    for base in registry.Bases() do
        if base:IsValid() and base.components.pal_base_terminal.owner == userid then housing = housing + 2 end
    end
    for home in registry.Stations() do
        local workplace = home.components.pal_workplace
        local base = registry.Base(workplace.base)
        if home:IsValid() and workplace.role == "home" and base ~= nil
            and base.components.pal_base_terminal.owner == userid then housing = housing + 1 end
    end
    local food = M.Count(sources, "pc_pal_ration")
    local food_capacity = math.floor(food / balance.FOOD_PER_POINT)
    local result = { time = GetTime(), food = food, housing = housing, food_capacity = food_capacity,
        capacity = math.min(housing, food_capacity, tuning.SUPPORT_LIMIT), used = 0, allowed = {} }
    local pals = {}
    for pet in registry.Owned(userid) do
        if pet:IsValid() and not pet.components.health:IsDead()
            and (pet.components.pal_sanity == nil or not pet.components.pal_sanity:IsShadow())
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted) then pals[#pals + 1] = pet end
    end
    table.sort(pals, function(a, b)
        local ca, cb = a.components.pal_career, b.components.pal_career
        local sa, sb = ca ~= nil and ca:GetStation() or nil, cb ~= nil and cb:GetStation() or nil
        local pa, pb = sa ~= nil and sa.components.pal_workplace.priority or 2, sb ~= nil and sb.components.pal_workplace.priority or 2
        if pa ~= pb then return pa > pb end
        local wa, wb = balance.Species(a.pal_species.id).points, balance.Species(b.pal_species.id).points
        if wa ~= wb then return wa < wb end
        local ia, ib = ca ~= nil and ca.profile.id or tostring(a.GUID), cb ~= nil and cb.profile.id or tostring(b.GUID)
        return ia < ib
    end)
    local allocated = 0
    for _, pet in ipairs(pals) do
        local points = balance.Species(pet.pal_species.id).points
        result.used = result.used + points
        if allocated + points <= result.capacity then result.allowed[pet] = true allocated = allocated + points end
    end
    cache[userid] = result
    return result
end
function M.PrepareRelease(player, record)
    local kind = balance.Species(record.species)
    local budget = M.Budget(record.owner, player, true)
    if budget.used + kind.points > math.min(budget.housing, tuning.SUPPORT_LIMIT) then return nil, "SUPPORT_CAP" end
    local cost = { pc_pal_ration = kind.points }
    if record.upkeep == nil or record.upkeep.licensed ~= record.owner then
        for prefab, count in pairs(kind.license or {}) do cost[prefab] = (cost[prefab] or 0) + count end
    end
    local sources = M.Sources(record.owner, player)
    if budget.food - cost.pc_pal_ration < (budget.used + kind.points) * balance.FOOD_PER_POINT then return nil, "RATION_CAP" end
    for prefab, count in pairs(cost) do if M.Count(sources, prefab) < count then return nil, "LICENSE_COST" end end
    return cost
end
return M
