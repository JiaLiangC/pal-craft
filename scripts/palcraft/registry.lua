local members = {}
local bases = {}
local stations = {}
local care_stations
local supplies = {}
local identities, owners = {}, {}
local M = {}

function M.Add(inst)
    members[inst] = true
end

function M.Members() return pairs(members) end
function M.Bases() return pairs(bases) end
function M.Supplies() return pairs(supplies) end
function M.AddSupply(inst) supplies[inst] = true end
function M.RemoveSupply(inst) supplies[inst] = nil end
function M.Owned(userid) return pairs(owners[userid] or {}) end
function M.AddBase(inst) bases[inst] = true end
function M.RemoveBase(inst) bases[inst] = nil end
function M.AddStation(inst) stations[inst], care_stations = true, nil end
function M.RemoveStation(inst) stations[inst], care_stations = nil, nil end
function M.Stations() return pairs(stations) end
-- Share the index, never the answer: food, free seats and permission are
-- checked for each candidate, including when another pet just took a seat.
function M.CareStations()
    if not care_stations then
        care_stations = {}
        for station in pairs(stations) do
            local c = station:IsValid() and station.components
            if c and (c.pal_feeder or c.pal_rest) then care_stations[#care_stations+1] = station end
        end
    end
    return ipairs(care_stations)
end
function M.Pal(id)
    local inst = id ~= nil and identities[id] or nil
    return inst ~= nil and inst:IsValid() and not inst.components.health:IsDead() and inst or nil
end
function M.IndexCareer(inst, id)
    if inst._pal_registry_id ~= nil and identities[inst._pal_registry_id] == inst then identities[inst._pal_registry_id] = nil end
    inst._pal_registry_id = id
    identities[id] = inst
end
function M.IndexOwner(inst, userid)
    if inst._pal_registry_owner ~= nil and owners[inst._pal_registry_owner] ~= nil then owners[inst._pal_registry_owner][inst] = nil end
    inst._pal_registry_owner = userid
    if userid ~= nil then owners[userid] = owners[userid] or {} owners[userid][inst] = true end
end
function M.Peers(inst)
    local base = inst.components.pal_worker.base
    if base ~= nil and base:IsValid() then return pairs(base.components.pal_base_terminal.workers) end
    return pairs(owners[inst._pal_registry_owner] or {})
end
function M.Station(id)
    if id == nil then return nil end
    for inst in pairs(stations) do
        if inst:IsValid() and inst.components.pal_workplace.id == id then return inst end
    end
end
function M.Base(id)
    for inst in pairs(bases) do
        if inst:IsValid() and inst.components.pal_base_terminal.id == id then return inst end
    end
end
function M.NearestBase(inst, userid)
    return require("palcraft/access").BaseFor(inst, userid)
end

function M.Remove(inst)
    members[inst] = nil
    if inst._pal_registry_id ~= nil and identities[inst._pal_registry_id] == inst then identities[inst._pal_registry_id] = nil end
    if inst._pal_registry_owner ~= nil and owners[inst._pal_registry_owner] ~= nil then owners[inst._pal_registry_owner][inst] = nil end
end

function M.Count(userid)
    local count = 0
    for inst in pairs(members) do
        if inst:IsValid() and inst.components.pal_companion.owner == userid
            and not inst.components.health:IsDead() then
            count = count + 1
        end
    end
    return count
end

local function available(inst)
    return inst:IsValid() and not inst.components.health:IsDead()
end

function M.CountFollowing(userid, exclude)
    local count = 0
    for inst in M.Owned(userid) do
        local worker = inst.components.pal_worker
        if inst ~= exclude and available(inst) and worker ~= nil and not worker.standby
            and (worker.followonly or worker.base == nil or not worker.base:IsValid()) then count = count + 1 end
    end
    return count
end

function M.CountStationed(userid, base, exclude)
    local count = 0
    local context = base ~= nil and (base.inst or base) or nil
    for inst in pairs(members) do
        local worker = inst.components.pal_worker
        if inst ~= exclude and available(inst) and (userid == nil or inst.components.pal_companion.owner == userid)
            and worker ~= nil and not worker.standby and not worker.followonly
            and worker.base ~= nil and worker.base:IsValid() and (context == nil or worker.base == context) then count = count + 1 end
    end
    return count
end

function M.FollowerLimit(userid)
    local tuning = require("palcraft/tuning")
    local limit = tuning.BASE_LEVELS[1].followers
    for inst in pairs(bases) do
        local base = inst:IsValid() and inst.components.pal_base_terminal or nil
        if base and userid ~= nil and (base.owner == userid or base.members and base.members[userid]) then
            local tier = tuning.BASE_LEVELS[base.level]
            if tier then limit = math.max(limit, tier.followers) end
        end
    end
    return math.min(limit, tuning.COMPANION_LIMIT)
end

function M.ReconcileFollowers(userid)
    local following = {}
    for inst in M.Owned(userid) do
        local worker = inst.components.pal_worker
        if available(inst) and worker ~= nil and worker.followonly and not worker.standby then
            following[#following + 1] = inst
        end
    end
    table.sort(following, function(a, b)
        local first, second = a._pal_registry_id, b._pal_registry_id
        if first ~= nil and second ~= nil and first ~= second then return first < second end
        if first ~= nil and second == nil then return true end
        if first == nil and second ~= nil then return false end
        return a.GUID < b.GUID
    end)
    for index = M.FollowerLimit(userid) + 1, #following do
        local inst = following[index]
        local worker = inst.components.pal_worker
        worker:CancelJob()
        worker:ExitRoutine()
        worker.followonly, worker.standby = false, true
        inst._pal_followonly:set(false)
        if inst.components.pal_companion ~= nil then
            local companion = inst.components.pal_companion
            companion:Bind(companion:GetOwnerPlayer())
            companion:UpdateAdventureAbilities()
        end
        if inst.components.locomotor ~= nil then inst.components.locomotor:Stop() end
        if inst.components.pal_career ~= nil then inst.components.pal_career:SetStatus("standby", "随行编制已满，可重新安排驻守。") end
    end
end

return M
