local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local M = { Steps = { "谁", "干什么", "去哪片", "送到哪" } }
local roles = { auto = true, chop = true, mine = true, fish = true, gather = true, harvest = true, haul = true, plant = true,
    water = true, tend = true, apiary = true, kindle = true, smelt = true, cool = true, extinguish = true, guard = true }
function M.IsWorkRole(role)
    return roles[role] == true
end
function M.Encode(role, pal, area, destination)
    return table.concat({ role, pal.station_id or "", area and area.id or "", area and area.destination or "", destination or "" }, ":")
end
local function parse(payload)
    if type(payload) == "table" then return logistics.Copy(payload) end
    if type(payload) ~= "string" or #payload > 512 then return nil end
    local role, previous, area, oldbox, destination = payload:match("^(%a+):([%w_%-]*):([%w_%-]*):([%w_%-]*):([%w_%-]*)$")
    return role and { role = role, previous = previous, area = area, oldbox = oldbox, destination = destination }
end
function M.Build(base, player, pal, plan)
    local result = { steps = M.Steps, step = pal and 2 or 1, partners = {}, areas = {}, warehouses = {}, plan = logistics.Copy(plan or {}) }
    for pet in pairs(base.workers) do
        if pet:IsValid() and pet.components.pal_companion.owner == player.userid then
            local data = pet.components.pal_companion:GetRecord()
            if data then result.partners[#result.partners + 1] = { id = data.id, name = data.nickname } end
        end
    end
    result.areas = M.Areas(base)
    for _, box in ipairs(logistics.Warehouses(base)) do result.warehouses[#result.warehouses + 1] = logistics.DescribeBox(base, box) end
    if pal then
        local worker = pal.components.pal_worker
        result.pal_id, result.last_plan = pal.components.pal_companion:GetRecord().id, logistics.Copy(worker.last_plan)
        result.roles = {}
        for role in pairs(roles) do if role == "auto" or worker:Level(role) > 0 then result.roles[#result.roles + 1] = role end end
        table.sort(result.roles)
        if result.plan.role then result.step = result.plan.area ~= nil and 4 or 3 end
    end
    return result
end
function M.Apply(base, player, pet, payload)
    local function blocked(text, step, action) return text, { status = "blocked", message = text, step = step, action = action or "work_plan" } end
    if not logistics.CanManage(base, player) or not pet or not pet:IsValid() or not pet.components.pal_companion
        or pet.components.pal_companion.owner ~= player.userid then return blocked("请在自己的营地为自己的伙伴派工", 1) end
    local plan, worker = parse(payload), pet.components.pal_worker
    if not plan or not roles[plan.role] or plan.role ~= "auto" and worker:Level(plan.role) <= 0 then return blocked("请选择伙伴会做的工作", 2) end
    local allowed, reason = worker:CanTakeOrder()
    if not allowed then return blocked(reason, 2) end
    local zone
    if plan.area and plan.area ~= "" then
        local post = registry.Station(plan.area)
        if not logistics.ManagedArea(base, post) then return blocked("工作木牌已失效，请重新选择区域", 3) end
        zone = post.components.pal_workplace
    end
    local destination = plan.destination
    if destination and destination ~= "" and not logistics.Find(base, destination) then return blocked("上次收货箱被拆了，请选新的收货箱", 4, "warehouse") end
    if zone and plan.oldbox and (zone.destination or "") ~= plan.oldbox then return blocked("收货箱刚刚变更，请重新选择", 4, "warehouse") end
    local mode = plan.role == "guard" and "combat" or plan.role == "auto" and pet.pal_species.default_mode or "work"
    if mode == "work" and pet.pal_species.cargo <= 0 then return blocked("伙伴不具备生活工种", 2) end
    local skills = require("palcraft/pal_skills")
    local pack_full = "战斗背包放不下，请先清空超出的驮包栏位"
    local allowed_mode, reason = skills.CanSetMode(pet, mode)
    if not allowed_mode then return blocked(reason == "PACK_FULL" and pack_full or "当前无法切换岗位", 2) end
    local ok, failure = worker:SetFollowOnly(false, base.inst, mode)
    if not ok and failure == "PACK_FULL" then return blocked(pack_full, 2) end
    if not ok then return blocked(failure == "BASE_FULL" and "营地岗位已满，先升级监工台" or "请先回到营地", 1) end
    skills.SetMode(pet, mode)
    local career = pet.components.pal_career
    if career then
        career.profile.duty_role = plan.role ~= "auto" and plan.role or nil
        career.profile.duty_mode = plan.role == "auto" and "auto" or "only"
        if zone then zone:Assign(pet, false)
        elseif career.ClearArea then career:ClearArea() end
    end
    worker.plan = { role = plan.role, area = zone and zone.id or "", destination = destination or "" }
    worker.last_plan = logistics.Copy(worker.plan)
    worker.route_open = false
    if zone then zone.route_scan = nil end
    base.nextscan = 0
    base:Dispatch()
    local state = worker.job and "departed" or worker.status == "blocked" and "blocked" or "resting"
    local text = state == "departed" and "已出发干活" or state == "resting" and "库存达标休息" or worker.status_text
    return text, { status = state, message = text, action = worker.fix_action }
end
function M.Areas(base)
    local result = {}
    for station in registry.Stations() do
        local zone = station:IsValid() and station.components.pal_workplace
        if zone and zone.configurable and base:IsMember(zone.builder) and (zone.base == base.id or not registry.Base(zone.base)) then
            local sources = logistics.ManagedArea(base, station) and require("palcraft/outpost").Choices(base, zone) or {}
            local x, _, z = station.Transform:GetWorldPosition()
            result[#result + 1] = { id = zone.id, name = zone.route_name or "野外工作木牌", x = x, z = z,
                radius_tiles = zone.radius_tiles, source = zone.source, destination = zone.destination,
                haulers = logistics.Copy(zone.haulers), workers = logistics.Copy(zone.primary), sources = sources,
                bound = logistics.ManagedArea(base, station), forest_mode = zone.forest_mode }
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end
function M.HandleArea(base, player, op, value, stationid)
    local station = registry.Station(stationid)
    local zone = station and station.components.pal_workplace
    if not logistics.CanManage(base, player) or not zone or not zone.configurable or not base:IsMember(zone.builder)
        or zone.builder ~= player.userid and base.owner ~= player.userid then return "请由木牌建造者或营地主人调整路线" end
    if op == "route_bind" then
        if zone.base ~= base.id and registry.Base(zone.base) then return "木牌已归属其他营地" end
        zone.base, zone.unbound, zone.route_scan = base.id, false, nil return "工作区已绑定本营地"
    end
    if not logistics.ManagedArea(base, station) then return "请先绑定工作区" end
    if op == "route_source" then return require("palcraft/outpost").Next(base, zone, value)
    elseif op == "route_destination" then
        if value ~= "" and not logistics.Find(base, value) then return "请重新选择授权收货箱" end
        zone.destination = value ~= "" and value or nil
    elseif op == "route_name" then
        local name = require("palcraft/place_names").Clean(value)
        if not name then return "请输入有效工作区名称" end
        zone.route_name = name require("palcraft/place_names").Sync(zone)
    elseif op == "route_radius" then
        if not zone:SetRadius(tonumber(value)) then return "请选择5、8、12或18格范围" end
    elseif op == "route_forest" then
        if value ~= "protect" and value ~= "work" then return "请选择工作区或禁伐区" end
        zone.forest_mode = value
    elseif op == "route_unbind" then
        require("palcraft/outpost").Disable(base, zone) zone:Clear() zone.base, zone.unbound = nil, true
    elseif op == "route_assign" or op == "route_unassign" then
        local pet = registry.Pal(value)
        if not pet or pet.components.pal_companion.owner ~= player.userid then return "请选择自己的搬运伙伴" end
        local worker, career = pet.components.pal_worker, pet.components.pal_career
        if op == "route_unassign" then
            zone:Unassign(value)
            if worker.plan and worker.plan.area == zone.id then worker.plan.area = "" end
            if career.profile.station == zone.id then career.profile.station = nil end
            worker:CancelJob() return "已解除搬运安排"
        end
        if worker:Level("haul") <= 0 then return "伙伴不会搬运" end
        local ok, why = worker:SetFollowOnly(false, base.inst, "work")
        if not ok then return why end
        require("palcraft/pal_skills").SetMode(pet, "work")
        career.profile.duty_role, career.profile.duty_mode = "haul", "only"
        zone:Assign(pet, false)
        worker.plan = { role = "haul", area = zone.id, destination = zone.destination or "" }
        worker.last_plan = logistics.Copy(worker.plan)
    else return "请选择有效的路线操作" end
    zone.route_scan, base.nextscan = nil, 0
    return "路线已更新"
end
function M.Continue(base, player, pet)
    local worker = pet and pet.components.pal_worker
    if not worker or not worker.last_plan then return "还没有上次工作，请按四步派工", { status = "blocked", step = 2 } end
    return M.Apply(base, player, pet, worker.last_plan)
end
return M
