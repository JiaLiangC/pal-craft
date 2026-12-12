local registry = require("palcraft/registry")
local balance = require("palcraft/balance")
local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local access = require("palcraft/access")
local M = {}
local function valid(inst) return inst ~= nil and inst:IsValid() end
local function findPlayer(userid, preferred)
    if valid(preferred) and preferred.userid == userid then return preferred end
    for _, player in ipairs(AllPlayers) do if player.userid == userid and player:IsValid() then return player end end
end
function M.BaseFor(userid, preferred)
    if not valid(preferred) then return nil end
    if preferred.userid ~= nil then return nil end
    if preferred.components.pal_base_terminal ~= nil then return access.CanUse(preferred, userid) and preferred or nil end
    local worker = preferred.components.pal_worker
    if worker ~= nil then return valid(worker.base) and access.CanUse(worker.base, userid) and worker.base or nil end
    return access.BaseFor(preferred, userid)
end
local function append(result, inst, component)
    if component ~= nil then result[#result + 1] = { inst = inst, component = component, slots = component.slots or component.itemslots } end
end
function M.Sources(userid, preferred)
    local result, base, player = {}, M.BaseFor(userid, preferred), findPlayer(userid, preferred)
    if player ~= nil then
        local nearby = preferred == nil or preferred == player
            or (base ~= nil and base:GetDistanceSqToInst(player) <= base.components.pal_base_terminal.radius ^ 2)
            or (base == nil and valid(preferred) and preferred:GetDistanceSqToInst(player) <= tuning.SUPPLY_RANGE ^ 2)
        if nearby and player.components.inventory ~= nil then
            append(result, player, player.components.inventory)
            local overflow = player.components.inventory:GetOverflowContainer()
            if overflow ~= nil then append(result, overflow.inst, overflow) end
        end
    end
    if base ~= nil then
        for supply in registry.Supplies() do
            if supply:IsValid() and supply.components.container ~= nil
                and access.BaseFor(supply, userid) == base and access.CanShare(base, supply) then append(result, supply, supply.components.container) end
        end
    end
    return result
end
function M.WorkshopSources(inst)
    local result = {}
    append(result, inst, inst.components.container)
    local owner = access.Owner(inst)
    local base = owner ~= nil and access.BaseFor(inst, owner) or nil
    if base ~= nil then
        for supply in registry.Supplies() do
            if supply ~= inst and supply:IsValid() and supply.prefab == "pc_pal_supply_crate"
                and access.BaseFor(supply, owner) == base and access.CanShare(inst, supply) then append(result, supply, supply.components.container) end
        end
    end
    return result
end
function M.Count(sources, prefab)
    local count = 0
    for _, source in ipairs(sources) do
        for _, item in pairs(source.slots or {}) do
            if item:IsValid() and item.prefab == prefab then count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1) end
        end
    end
    return count
end
function M.Invalidate() end
function M.SpendSources(sources, cost)
    local escrow = {}
    for prefab, count in pairs(cost) do if M.Count(sources, prefab) < count then return false end end
    local function rollback()
        for _, entry in ipairs(escrow) do
            if entry.item:IsValid() and (not entry.source.inst:IsValid() or not entry.source.component:GiveItem(entry.item)) then
                entry.item.Transform:SetPosition(entry.position:Get())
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
                local single = items.TakeOne(candidate.item)
                if single == nil then rollback() return false end
                escrow[#escrow + 1] = { item = single, source = candidate.source, position = candidate.source.inst:GetPosition() }
                wanted = wanted - 1
            end
            if wanted <= 0 then break end
        end
        if wanted > 0 then rollback() return false end
    end
    for _, entry in ipairs(escrow) do entry.item:Remove() end
    return true
end
function M.Spend(userid, cost, preferred) return M.SpendSources(M.Sources(userid, preferred), cost) end
function M.Mode(inst)
    local worker = inst.components.pal_worker
    return worker ~= nil and worker:EffectiveMode() or (inst.components.pal_sanity ~= nil and inst.components.pal_sanity.mode or 2)
end
function M.DailyConsumption(inst)
    local worker = inst.components.pal_worker
    local working = worker ~= nil and worker.working
    local fighting = inst.components.combat ~= nil and inst.components.combat.target ~= nil
    local mode = tuning.MODES[M.Mode(inst)] or tuning.MODES[2]
    local hunger = tuning.HUNGER_PER_DAY * balance.Species(inst.pal_species.id).food
        * (working and mode.hunger or (fighting and 1.2 or 0.5))
    if inst.components.pal_genetics ~= nil then hunger = hunger * inst.components.pal_genetics:Multiplier("hunger") end
    return hunger / 12.5
end
function M.Budget(userid, preferred)
    local base = M.BaseFor(userid, preferred)
    local capacity = base ~= nil and base.components.pal_base_terminal:SupportCapacity() or tuning.SUPPORT_LIMIT
    local result = { time = GetTime(), food = M.Count(M.Sources(userid, preferred), "pc_pal_ration"),
        housing = capacity, capacity = capacity, food_capacity = capacity, used = 0, allowed = {},
        daily_consumption = 0, food_balance = 0, food_days = 0, workers = 0 }
    local pals = {}
    for pet in registry.Members() do
        local companion, worker = pet.components.pal_companion, pet.components.pal_worker
        local belongs = base ~= nil and worker ~= nil and worker.base == base
            or (base == nil and companion.owner == userid and (worker == nil or (not worker.standby and (worker.base == nil or worker.followonly))))
        if belongs and pet:IsValid() and not pet.components.health:IsDead()
            and (pet.components.pal_sanity == nil or not pet.components.pal_sanity:IsShadow())
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted) then pals[#pals + 1] = pet end
    end
    table.sort(pals, function(a, b)
        local ca, cb = a.components.pal_career, b.components.pal_career
        local sa, sb = ca ~= nil and ca:GetStation() or nil, cb ~= nil and cb:GetStation() or nil
        local pa, pb = sa ~= nil and sa.components.pal_workplace.priority or 2, sb ~= nil and sb.components.pal_workplace.priority or 2
        if pa ~= pb then return pa > pb end
        return a.GUID < b.GUID
    end)
    local allocated, slots = 0, base ~= nil and base.components.pal_base_terminal:WorkerLimit() or tuning.FOLLOWER_LIMIT
    for index, pet in ipairs(pals) do
        local points = balance.Species(pet.pal_species.id).points
        result.used = result.used + points
        result.daily_consumption = result.daily_consumption + M.DailyConsumption(pet)
        if allocated + points <= capacity and index <= slots then result.allowed[pet] = true allocated = allocated + points end
    end
    local production = 0
    if base ~= nil then
        for station in registry.Supplies() do
            if station:IsValid() and station.components.pal_autosupply ~= nil and access.BaseFor(station, userid) == base then
                production = production + station.components.pal_autosupply:DailyRationProduction()
            end
        end
    end
    result.workers, result.daily_production = #pals, production
    result.food_balance = production - result.daily_consumption
    result.food_days = result.daily_consumption > 0 and result.food / result.daily_consumption or 0
    return result
end
function M.PrepareRelease(player, data, context)
    local cost, kind = {}, balance.Species(data.species)
    if data.upkeep == nil or data.upkeep.licensed ~= data.owner then
        for prefab, count in pairs(kind.license or {}) do cost[prefab] = count end
    end
    local sources = M.Sources(data.owner, context or player)
    for prefab, count in pairs(cost) do if M.Count(sources, prefab) < count then return nil, "LICENSE_COST" end end
    return cost
end
return M
