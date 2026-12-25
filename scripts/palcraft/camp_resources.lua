-- Keep the scan's array for storage, districts and A-Life. Only job probes use
-- the secondary index. Membership is a hint, never permission to do the job.
local logistics = require("palcraft/logistics")
local M = {}

local function classify(index, target)
    local c = target.components
    local function add(kind)
        local bucket = index[kind]
        if not bucket then bucket = {} index[kind] = bucket end
        bucket[target] = true
    end
    if c.burnable or target:HasTag("smolder") then add("extinguish") end
    if c.inventoryitem then add("haul") end
    if c.pickable then add(target:HasTag("farm_plant") and "harvest" or "gather") end
    if c.fishable then add("fish") end
    if c.workable then
        local action = c.workable.GetWorkAction and c.workable:GetWorkAction()
        if action == ACTIONS.CHOP then add("chop")
        elseif action == ACTIONS.MINE then add("mine")
        elseif not action then add("chop") add("mine") end
    end
    if c.pal_furnace then add("smelt") end
    if c.stewer then add("kindle") end
    if target:HasTag("fridge") or target.prefab == "icebox" then add("cool") end
    if c.harvestable then add("apiary") end
    if c.farmplanttendable then add("tend") end
    if target.prefab == "farm_soil" then add("plant") end
    if target:HasTag("farm_plant") then add("water") end
end

local function unwatch(index, target)
    if target:IsValid() then
        index.owner:RemoveEventCallback("onremove", index.forget, target)
        if index.watched[target] then
            index.owner:RemoveEventCallback("enterlimbo", index.hide, target)
            index.owner:RemoveEventCallback("exitlimbo", index.show, target)
        end
    end
    index.watched[target] = nil
end

function M.Clear(site)
    local index = site.resource_index
    if not index then return end
    for target in pairs(index.watched) do unwatch(index, target) end
    site.resource_index = nil
end

local function refresh(site, targets)
    local index = site.resource_index
    if not index then
        index = { owner = site.inst, watched = {} }
        site.resource_index = index
        index.hide = function(target)
            for _, bucket in pairs(index.buckets) do bucket[target] = nil end
        end
        index.show = function(target)
            local radius = site.radius or site.radius_tiles * 4
            if target:IsValid() and index.owner:GetDistanceSqToInst(target) <= radius ^ 2 then
                classify(index.buckets, target)
            end
        end
        index.forget = function(target)
            index.hide(target)
            unwatch(index, target)
        end
    end
    index.targets, index.buckets = targets, {}
    local keep = {}
    for _, target in ipairs(targets) do
        if target:IsValid() and not target:IsInLimbo() then
            classify(index.buckets, target)
            keep[target] = true
            if index.watched[target] == nil then
                local item = target.components.inventoryitem ~= nil
                index.watched[target] = item
                site.inst:ListenForEvent("onremove", index.forget, target)
                if item then
                    site.inst:ListenForEvent("enterlimbo", index.hide, target)
                    site.inst:ListenForEvent("exitlimbo", index.show, target)
                end
            end
        end
    end
    for target in pairs(index.watched) do if not keep[target] then unwatch(index, target) end end
    return index
end

function M.Candidates(base, zone, worker, role, station)
    local targets = logistics.Targets(base, zone)
    local site = zone or base
    local index = site.resource_index
    if not index or index.targets ~= targets then index = refresh(site, targets) end
    if station then return index.buckets[role] or {} end
    local result = {}
    for kind, bucket in pairs(index.buckets) do
        local enabled = role == "auto" or role == kind or kind == "extinguish" or role == "chop" and kind == "haul"
        if enabled and (worker:Level(kind) > 0 or kind == "haul" and
            (worker:Level("gather") > 0 or worker:Level("chop") > 0)) then
            for target in pairs(bucket) do result[target] = true end
        end
    end
    return result
end

return M
