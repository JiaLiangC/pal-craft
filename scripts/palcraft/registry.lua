local members = {}
local bases = {}
local stations = {}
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
function M.AddStation(inst) stations[inst] = true end
function M.RemoveStation(inst) stations[inst] = nil end
function M.Stations() return pairs(stations) end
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
    local best, distance
    for base in pairs(bases) do
        local component = base.components.pal_base_terminal
        if base:IsValid() and component.owner == userid then
            local value = base:GetDistanceSqToInst(inst)
            if value <= component.radius ^ 2 and (distance == nil or value < distance) then
                best, distance = base, value
            end
        end
    end
    return best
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
            and not inst.components.health:IsDead()
            and (inst.components.pal_sanity == nil or not inst.components.pal_sanity:IsShadow()) then
            count = count + 1
        end
    end
    return count
end

return M
