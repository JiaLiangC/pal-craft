local registry = require("palcraft/registry")
local items = require("palcraft/items")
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
    local count = 0
    for _, target in ipairs(base.candidates) do
        if target:IsValid() and base.inst:GetDistanceSqToInst(target) <= base.radius ^ 2 then
            if base:IsStorage(target) then count = count + items.Count(target.components.container, "log")
            elseif target.prefab == "log" and target.components.inventoryitem ~= nil
                and target.components.inventoryitem.owner == nil then
                count = count + (target.components.stackable ~= nil and target.components.stackable:StackSize() or 1)
            end
        end
    end
    for pet in pairs(base.workers) do
        if pet:IsValid() and pet.components.inventory ~= nil then
            for _, item in pairs(pet.components.inventory.itemslots) do
                if item:IsValid() and item.prefab == "log" then
                    count = count + (item.components.stackable ~= nil and item.components.stackable:StackSize() or 1)
                end
            end
        end
    end
    return count
end

function M.Allowed(base, pet, target, stock)
    if target == nil or not target:IsValid() or not target:HasTag("tree") or target:HasTag("stump")
        or target:HasTag("burnt") or target:HasTag("burning") then return false, "sapling" end
    local growth = target.components.growable
    local stage = growth ~= nil and growth.stages ~= nil and growth.stages[growth.stage] or nil
    if growth == nil or (stage ~= nil and stage.name ~= "tall" and stage.name ~= "large")
        or (stage == nil and growth.stage ~= 3) then return false, "sapling" end
    if base.inst:GetDistanceSqToInst(target) > base.radius ^ 2 then return false, "out_of_zone" end
    if M.Protected(base, target) then return false, "protected" end
    local career = pet.components.pal_career
    if career ~= nil then
        local allowed, reason = career:JobAllowed("chop", target)
        if not allowed then return false, reason end
    end
    if (base.wood_target or 80) > 0 and (stock or M.Stock(base)) >= (base.wood_target or 80) then return false, "wood_target" end
    return true
end

function M.Replant(base, pet, prefab, x, z)
    if base.replant == false or SEEDS[prefab] == nil then return false end
    local seed
    for _, source in ipairs(base.candidates) do
        if source:IsValid() and base:IsSeedStorage(source) then
            for _, item in pairs(source.components.container.slots) do
                if item:IsValid() and item.prefab == SEEDS[prefab] and item.components.deployable ~= nil then seed = item break end
            end
        end
        if seed ~= nil then break end
    end
    if seed == nil then return false end
    local bx, _, bz = base.inst.Transform:GetWorldPosition()
    -- A stump still occupies the felled tree's position. Use the native planting check nearby.
    local career = pet.components.pal_career
    local post = career ~= nil and career:GetStation() or nil
    local zone = post ~= nil and post.components.pal_workplace or nil
    for i = 0, 23 do
        local angle, radius = i % 8 * math.pi / 4, 4 + math.floor(i / 8) * 2
        local point = Vector3(x + math.cos(angle) * radius, 0, z + math.sin(angle) * radius)
        local in_zone = true
        if zone ~= nil and zone.configurable then
            local sx, _, sz = post.Transform:GetWorldPosition()
            in_zone = (point.x - sx) ^ 2 + (point.z - sz) ^ 2 <= (zone.radius_tiles * 4) ^ 2
        end
        if (point.x - bx) ^ 2 + (point.z - bz) ^ 2 <= base.radius ^ 2
            and in_zone and not M.ProtectedPoint(base, point.x, point.z) and seed.components.deployable:CanDeploy(point, nil, pet) then
            local single = items.TakeOne(seed)
            if single == nil then return false end
            if single.components.deployable:Deploy(point, pet) then
                if pet.components.pal_career ~= nil then pet.components.pal_career:AddMetric("materials_consumed", 1) end
                return true
            end
            if single:IsValid() then items.Drop(single, pet) end
            return false
        end
    end
    return false
end
return M
