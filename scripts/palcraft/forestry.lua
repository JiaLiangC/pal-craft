local registry = require("palcraft/registry")
local items = require("palcraft/items")
local logistics = require("palcraft/logistics")
local routes = require("palcraft/routes")
local M = {}
local SEEDS = { evergreen = "pinecone", evergreen_sparse = "pinecone", deciduoustree = "acorn",
    twiggytree = "twiggy_nut", palmconetree = "palmcone_seed" }
local WOOD = { log = true, pinecone = true, acorn = true, twiggy_nut = true, palmcone_seed = true }

function M.IsWood(target) return target ~= nil and WOOD[target.prefab] == true end

function M.ProtectedPoint(base, x, z)
    for station in registry.Stations() do
        local zone = station.components.pal_workplace
        if station:IsValid() and zone.base == base.id and zone.configurable and zone.role == "chop"
            and zone.forest_mode == "protect" then
            local sx, _, sz = station.Transform:GetWorldPosition()
            if (sx - x) ^ 2 + (sz - z) ^ 2 <= (zone.radius_tiles * 4) ^ 2 then return true end
        end
    end
    return false
end
function M.Protected(base, target)
    local x, _, z = target.Transform:GetWorldPosition()
    return M.ProtectedPoint(base, x, z)
end

function M.Stock(base)
    return logistics.Stock(base, "log")
end

function M.Mature(target)
    if target == nil or not target:IsValid() or not target:HasTag("tree") or target:HasTag("stump")
        or target:HasTag("burnt") or target:HasTag("burning") then return false end
    local growth = target.components.growable
    if growth == nil then return false end
    local stage = growth.stages and growth.stages[growth.stage] or nil
    return stage ~= nil and (stage.name == "tall" or stage.name == "large")
        or stage == nil and growth.stage == 3
end

function M.Allowed(base, pet, target, stock)
    if not M.Mature(target) then return false, "sapling" end
    if not routes.InRange(base, pet, target) then return false, "out_of_zone" end
    if M.Protected(base, target) then return false, "protected" end
    local career = pet.components.pal_career
    if career ~= nil then
        local allowed, reason = career:JobAllowed("chop", target)
        if not allowed then return false, reason end
    end
    if (base.wood_target or 80) > 0 and (stock or M.Stock(base)) >= (base.wood_target or 80) then return false, "wood_target" end
    return true
end

local function match(slots, name)
    for _, item in pairs(slots) do
        if item:IsValid() and item.prefab == name and item.components.deployable ~= nil then return item end
    end
end

local function available(base, source, name)
    if source and source:IsValid() and logistics.Available(base, source, name) > 0 then
        return match(source.components.container.slots, name)
    end
end

function M.SeedSource(base, pet, target)
    local seed = SEEDS[target.prefab]
    if base.replant == false or not seed then return end
    local inventory = pet.components.inventory
    if not inventory or match(inventory.itemslots, seed) or not pet.components.pal_worker:HasRoom() then return end
    -- Pack on departure. An empty-handed forester already at the worksite uses fallen cones.
    if pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then return end
    for _, source in ipairs(logistics.Warehouses(base)) do
        if available(base, source, seed) then return source end
    end
end

function M.FetchSeed(base, pet, source, target)
    local name = SEEDS[target.prefab]
    local worker = pet.components.pal_worker
    if not name or not base.replant or not worker:HasRoom() or not source:IsValid()
        or pet:GetDistanceSqToInst(source) > 3 ^ 2 then return false end
    local single = items.TakeOne(available(base, source, name))
    if not single then return false end
    if not pet.components.inventory:GiveItem(single) then
        if single:IsValid() and single.components.inventoryitem.owner == nil then items.Drop(single, pet) end
        return false
    end
    worker.seed_reserve = single
    return true
end

local function getSeed(base, pet, name, x, z)
    local inventory = pet.components.inventory
    local carried = inventory and match(inventory.itemslots, name)
    if carried then return carried end
    for _, stock in ipairs(logistics.Warehouses(base)) do
        if pet:GetDistanceSqToInst(stock) <= 4 ^ 2 then
            local seed = available(base, stock, name)
            if seed then return seed end
        end
    end
    if TheSim ~= nil then
        local found = TheSim:FindEntities(x, 0, z, 4, { "treeseed" }, { "INLIMBO", "NOCLICK" })
        for _, item in ipairs(found) do
            local inv = item.components.inventoryitem
            if item:IsValid() and item.prefab == name and item.components.deployable and inv
                and inv.owner == nil and inv.canbepickedup and routes.InRange(base, pet, item)
                and not M.Protected(base, item) and base:CanReserve(item) then return item end
        end
    end
end

function M.Replant(base, pet, prefab, x, z)
    local name = SEEDS[prefab]
    if base.replant == false or name == nil then return false end
    local seed = getSeed(base, pet, name, x, z)
    local bond = pet.components.pal_bond
    local grove = bond and bond.data.specialty == "grove"
    if seed == nil then
        pet._pc_seed_missing = name
        pet._pc_seed_until = GetTime() + 30
        return false
    end
    pet._pc_seed_missing = nil
    for i = -1, grove and 39 or 23 do
        local angle, radius = i % 8 * math.pi / 4, i < 0 and 0 or 4 + math.floor(i / 8) * 2
        local point = Vector3(x + math.cos(angle) * radius, 0, z + math.sin(angle) * radius)
        if routes.InPoint(base, pet, point.x, point.z) and not M.ProtectedPoint(base, point.x, point.z)
            and seed.components.deployable:CanDeploy(point, nil, pet) then
            local single = items.TakeOne(seed)
            if single == nil then return false end
            if single.components.deployable:Deploy(point, pet) then
                logistics.Record(base, "used", name, 1)
                if pet.components.pal_career ~= nil then pet.components.pal_career:AddMetric("materials_consumed", 1) end
                return true
            end
            if single:IsValid() then items.Drop(single, pet) end
            return false
        end
    end
    return false
end

function M.AfterChop(base, pet, target, prefab, x, z)
    if target:IsValid() and not target:HasTag("stump") then return end
    routes.Refresh(base, pet)
    if not routes.InPoint(base, pet, x, z) or M.ProtectedPoint(base, x, z) then return end
    if target:IsValid() then
        local work = target.components.workable
        if work and work:CanBeWorked() and work:GetWorkAction() == ACTIONS.DIG then
            work:WorkedBy(pet, work:GetWorkLeft())
        end
    end
    M.Replant(base, pet, prefab, x, z)
end
return M
