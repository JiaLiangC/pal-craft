local access = require("palcraft/access")
local registry = require("palcraft/registry")
local M = {}

-- Sleeping at a remembered base must not consume a second worker slot.
function M.Base(worker)
    local c = worker.inst.components
    local owner = c.pal_companion.owner
    local inst = worker.base
    if inst == nil and worker.followonly then
        inst = registry.Base(worker.sleep_base_id)
        if not inst and c.pal_career then
            local home = c.pal_career:GetHome()
            inst = home and registry.Base(home.components.pal_workplace.base)
        end
        if not inst then inst = access.BaseFor(worker.inst, owner) end
    end
    if inst and inst:IsValid() and access.CanUse(inst, owner) then
        local base = inst.components.pal_base_terminal
        worker.sleep_base_id = base.id
        return base
    end
end

function M.NightDue(worker)
    local state = TheWorld.state
    if not state.isnight and not state.isdusk then return false end
    if worker.standby or worker.returning or worker.quick or worker.pending_base_id then return false end
    local pet, c = worker.inst, worker.inst.components
    local exception = pet.pal_species.ecology.nocturnal or c.pal_genetics:Has("perpetual")
    if worker.followonly and (exception or worker.follow_tonight == state.cycles) then return false end
    if exception and c.pal_career and c.pal_career.profile.shift == "night" then return false end
    return M.Base(worker) ~= nil
end

local function usable(worker, base, station)
    if not station or not station:IsValid() or station:GetDistanceSqToInst(base.inst) > base.radius ^ 2
        or (worker.rest_skip and worker.rest_skip[station] or 0) > GetTime() then return false end
    local owner = access.Owner(station)
    if owner == nil or not access.CanUse(base, owner) then return false end
    local work = station.components.pal_workplace
    if work and work.base then return work.base == base.id end
    return access.BaseFor(station, owner) == base.inst
end

local function mealDistance(pet, station, base)
    local container = station.components.container
    if not container then return end
    local c, edible = pet.components, false
    local needs, career = c.pal_sanity, c.pal_career
    for _, food in pairs(container.slots) do
        local values = needs:FoodValues(food)
        if values and (needs.stage ~= "broken" or (values.sanity or 0) >= 15)
            and (not career or career:FoodQuality(food) >= base.rations or needs.hunger < 30 or needs.stage == "broken") then
            if career and food.prefab == career.profile.favorite then return pet:GetDistanceSqToInst(station) * .5 end
            edible = true
        end
    end
    if edible then return pet:GetDistanceSqToInst(station) end
end

local function freeBed(worker, station)
    local work = station.components.pal_workplace
    if not work or work.role ~= "home" then return false end
    local used = #work.residents
    for other in pairs(station._pal_sleepers or {}) do
        if other ~= worker.inst and other:IsValid() and not other.components.health:IsDead()
            and other.components.pal_worker.sleep_bed == station
            and not work:Contains(work.residents, other.components.pal_career.profile.id) then
            used = used + 1
        end
    end
    return used < work.capacity
end

function M.Claim(worker, bed)
    local old = worker.sleep_bed
    if old == bed then return end
    if old and old._pal_sleepers then old._pal_sleepers[worker.inst] = nil end
    worker.sleep_bed = bed
    if bed then
        bed._pal_sleepers = bed._pal_sleepers or setmetatable({}, {__mode = "k"})
        bed._pal_sleepers[worker.inst] = true
    end
end

function M.Destination(worker, base, hungry)
    local pet = worker.inst
    local career = pet.components.pal_career
    local home = career and career:GetHome()
    local best, score, meal
    local urgent = pet.components.pal_sanity.stage == "broken" or worker.recovering
    local function consider(station)
        if not usable(worker, base, station) then return end
        local rest, value, feeding = station.components.pal_rest
        if hungry and station.components.pal_feeder then
            local dist = mealDistance(pet, station, base)
            if dist then value, feeding = dist, true end
        elseif rest then
            local rank
            if rest.spa then
                if urgent then rank = 1 elseif not worker:NightRestDue() then rank = 4 end
            elseif station == home then rank = 2
            elseif freeBed(worker, station) then rank = 3 end
            if rank then value = rank * 100000000 + pet:GetDistanceSqToInst(station) end
        end
        if value and (not score or value < score) then
            best, score, meal = station, value, feeding
        end
    end
    if home then consider(home) end
    for _, station in ipairs(base.candidates) do
        if station:IsValid() and (station.components.pal_rest or (hungry and station.components.pal_feeder)) then
            consider(station)
        end
    end
    M.Claim(worker, best and not meal and not best.components.pal_rest.spa and best or nil)
    return best or base.inst, meal == true
end

return M
