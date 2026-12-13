local access = require("palcraft/access")
local catalog = require("palcraft/career_data")
local registry = require("palcraft/registry")
local tuning = require("palcraft/tuning")
local places = require("palcraft/place_names")
local M = {}

local field_roles = { chop = true, mine = true, plant = true, harvest = true, water = true,
    gather = true, apiary = true, tend = true, haul = true, guard = true }

function M.IsFieldRole(role) return field_roles[role] == true end

M.CleanName = places.Clean

function M.Managed(base, station)
    if station == nil or not station:IsValid() then return false end
    local zone = station.components.pal_workplace
    if zone == nil or zone.base ~= base.id or zone.unbound then return false end
    if zone.builder and not access.CanUse(base, zone.builder) then return false end
    local owner = access.Owner(station)
    if owner ~= nil and not access.CanUse(base, owner) then return false end
    return station:GetDistanceSqToInst(base.inst) <= base.radius ^ 2
        or (zone.configurable and zone.builder == base.owner)
end

function M.Zone(base, pet)
    local career = pet.components.pal_career
    local station = career and career:GetStation() or nil
    if station ~= nil and station.components.pal_workplace.configurable and M.Managed(base, station) then
        return station.components.pal_workplace
    end
end

function M.InPoint(base, pet, x, z)
    local zone = M.Zone(base, pet)
    local origin = zone and zone.inst or base.inst
    local ox, _, oz = origin.Transform:GetWorldPosition()
    local radius = zone and zone.radius_tiles * 4 or base.radius
    local inside = (x - ox) ^ 2 + (z - oz) ^ 2 <= radius ^ 2
    if not inside then return false end
    -- Only an owned sign can extend work beyond camp. Legacy signs stay local.
    if zone ~= nil and zone.builder ~= base.owner then
        local bx, _, bz = base.inst.Transform:GetWorldPosition()
        return (x - bx) ^ 2 + (z - bz) ^ 2 <= base.radius ^ 2
    end
    return true
end

function M.InRange(base, pet, target)
    local x, _, z = target.Transform:GetWorldPosition()
    return M.InPoint(base, pet, x, z)
end

function M.Refresh(base, pet)
    local zone = M.Zone(base, pet)
    if zone ~= nil then zone.route_scan = nil end
    base.nextscan = 0
end

-- Scan only staffed signs, sharing one bounded list among workers on that sign.
function M.Targets(base, zone)
    if zone == nil or not field_roles[zone.role] then return base.candidates end
    if zone.route_scan == nil or GetTime() >= zone.route_scan then
        zone.route_targets = base:ScanTargets(zone.inst, zone.radius_tiles * 4)
        zone.route_scan = GetTime() + tuning.BASE_SCAN
    end
    return zone.route_targets
end

M.Name = places.Name

function M.Snapshot(base)
    local result = {}
    for station in registry.Stations() do
        local zone = station.components.pal_workplace
        if station:IsValid() and zone.configurable then
            local managed = M.Managed(base, station)
            local free = zone.builder == base.owner and registry.Base(zone.base) == nil
            if managed or free then
                local x, _, z = station.Transform:GetWorldPosition()
                local haulers = {}
                for _, id in ipairs(zone.haulers) do
                    local pet = registry.Pal(id)
                    haulers[#haulers + 1] = { id = id, name = pet and pet.components.pal_career:Name() or "离岗" }
                end
                local wood = nil
                if managed and zone.route_targets ~= nil then
                    wood = 0
                    for _, target in ipairs(zone.route_targets) do
                        if target:IsValid() and target.prefab == "log" and target.components.inventoryitem ~= nil
                            and target.components.inventoryitem.owner == nil and zone:Includes(target) then
                            wood = wood + (target.components.stackable and target.components.stackable:StackSize() or 1)
                        end
                    end
                end
                local label, hint = require("palcraft/outpost").Describe(base, zone)
                result[#result + 1] = { id = zone.id, name = M.Name(zone), role = zone.role, bound = managed,
                    location = places.Location(base, station), custom_name = zone.route_name,
                    source = zone.source, source_label = label, source_hint = hint,
                    sources = managed and require("palcraft/outpost").Choices(base, zone) or {},
                    x = x, z = z, distance = math.floor(math.sqrt(station:GetDistanceSqToInst(base.inst)) * 2.5) / 10,
                    radius_tiles = zone.radius_tiles, configurable = true, forest_mode = zone.forest_mode,
                    destination = zone.destination, haulers = haulers, wood = wood, can_unbind = zone.builder == base.owner }
            end
        end
    end
    table.sort(result, function(a, b)
        if a.bound ~= b.bound then return a.bound end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.id < b.id
    end)
    while #result > 64 do result[#result] = nil end
    return result
end

local function toggleHauler(base, zone, id)
    local pet = catalog.ValidID(id) and registry.Pal(id) or nil
    if pet == nil or not access.CanUse(base, pet.components.pal_companion.owner)
        or pet.components.pal_sanity:IsShadow() then return "找不到可用的伙伴，请先放出伙伴。" end
    local worker, career = pet.components.pal_worker, pet.components.pal_career
    if worker.base ~= base.inst and (worker.base ~= nil or pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2) then
        return "请让伙伴先回到本营地，再安排搬运。"
    end
    if zone:Contains(zone.haulers, id) then
        zone:Unassign(id)
        if career.profile.station == zone.id then career:SetDuty(nil, "auto") end
        return "已解除区域搬运，伙伴恢复自动分工。"
    end
    if worker:Level("haul") <= 0 then return "这位伙伴不会搬运，可安排猪人、乌鸦或皮弗娄牛。" end
    if #zone.haulers >= 2 then return "这里已有两名搬运伙伴，请先撤下一位。" end
    if worker.base ~= base.inst or worker.standby or worker.returning or worker.quick ~= nil then
        local ok, reason = worker:SetFollowOnly(false, base.inst)
        if not ok then return require("palcraft/strings").Messages[reason] or "请先检查驻地人数和后勤余量。" end
    end
    local ok, reason = zone:Assign(pet, false, true)
    if not ok then return reason end
    M.Refresh(base, pet)
    return career:Name() .. "负责" .. M.Name(zone) .. "的搬运，装满或附近没货时返程。"
end

function M.Handle(base, player, op, value, stationid)
    if player.userid ~= base.owner then return "请让营地主人设置野外工作区。" end
    local station = catalog.ValidID(stationid) and registry.Station(stationid) or nil
    local zone = station and station.components.pal_workplace or nil
    if zone == nil or not zone.configurable then return "请选择自己建造的岗位牌。" end
    if op == "route_bind" then
        if zone.builder ~= player.userid or (zone.base ~= base.id and registry.Base(zone.base) ~= nil) then
            return "只能绑定自己建造、尚未归属其他营地的岗位牌。"
        end
        if not M.IsFieldRole(zone.role) and station:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then
            zone:Clear()
            zone.role = "plant"
        end
        zone.base, zone.unbound, zone.route_scan = base.id, false, nil
        return "已绑定" .. M.Name(zone) .. "。选工种、派伙伴，再选收货箱；不选时自动入库。"
    end
    if op == "route_name" and (M.Managed(base, station)
        or (zone.builder == player.userid and registry.Base(zone.base) == nil)) then
        local name = M.CleanName(value)
        if not name then return "岗位牌名称不能为空，最多 12 个汉字。" end
        zone.route_name = name
        places.Sync(zone)
        return "岗位牌已改名为「" .. name .. "」。"
    end
    if not M.Managed(base, station) then return "请先在工作区域中绑定这块岗位牌。" end
    if op == "route_source" then
        return require("palcraft/outpost").Next(base, zone, value)
    elseif op == "route_unbind" then
        if zone.builder ~= player.userid then return "旧岗位牌没有建造者记录，请重建后再跨营地绑定。" end
        require("palcraft/outpost").Disable(base, zone)
        zone:Clear()
        zone.base, zone.unbound, zone.destination, zone.route_targets = nil, true, nil, nil
        return "已解除绑定。工作人员恢复自动分工，已拾取的货物随伙伴带回。"
    elseif op == "route_dest" then
        if value == "" then zone.destination = nil return "已恢复自动选择仓库。" end
        local dest = catalog.ValidID(value) and require("palcraft/logistics").Find(base, value)
        if not dest then return "找不到收货箱，请选择本营地的可用仓库。" end
        zone.destination = value
        return "收货箱已指定为「" .. places.Name(dest.components.pal_storage_owner) .. "」。"
    elseif op == "route_haul" then
        return toggleHauler(base, zone, value)
    end
    return "未找到这个工作区操作。"
end

return M
