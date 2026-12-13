local rules = require("palcraft/rules")
local registry = require("palcraft/registry")
local forestry = require("palcraft/forestry")
local strings = require("palcraft/strings")
local catalog = require("palcraft/career_data")
local routes = require("palcraft/routes")
local access = require("palcraft/access")
local M = {}

local function owned(player, pet)
    return rules.AlivePlayer(player) and pet and pet:IsValid() and pet.components.pal_companion
        and pet.components.pal_companion.owner == player.userid and not pet.components.health:IsDead()
        and not pet.components.pal_sanity:IsShadow()
end

local function near(player, pet)
    return pet:GetDistanceSqToInst(player) <= 6 ^ 2
end

local function campFor(player, pet)
    local inst = pet.components.pal_worker.base
    if not inst or not inst:IsValid() then inst = access.BaseFor(pet, player.userid) end
    return inst and access.CanUse(inst, player.userid) and inst.components.pal_base_terminal or nil
end

local function allowed(player, pet, baseid)
    if not owned(player, pet) then return false end
    if not baseid or baseid == "" then return near(player, pet) end
    local base = require("palcraft/management").Authorize(player, baseid)
    return base ~= nil and (pet.components.pal_worker.base == base.inst
        or (near(player, pet) and campFor(player, pet) == base))
end

local function suitable(pet, target, kind)
    if not target or not target:IsValid() or target:IsInLimbo() then return false end
    if kind == "haul" then
        local item = target.components.inventoryitem
        if not (item and not item.owner and item.canbepickedup and forestry.IsWood(target)) then return false end
    else
        local work = target.components.workable
        if not work or not work:CanBeWorked() or work:GetWorkAction() ~= ACTIONS.CHOP
            or not forestry.Mature(target) then return false end
    end
    for inst in registry.Bases() do
        if inst:IsValid() then
            local base = inst.components.pal_base_terminal
            if kind == "chop" and forestry.Protected(base, target) then return false end
            if inst:GetDistanceSqToInst(target) <= base.radius ^ 2
                and not access.CanUse(base, pet.components.pal_companion.owner) then return false end
        end
    end
    return true
end

local function nearest(pet, kind, x, z, radius)
    local found, distance
    local tag = kind == "chop" and "CHOP_workable" or "_inventoryitem"
    for _, target in ipairs(TheSim:FindEntities(x, 0, z, radius, { tag }, { "INLIMBO", "FX", "NOCLICK" })) do
        local d = target:GetDistanceSqToInst(pet)
        if (not distance or d < distance) and suitable(pet, target, kind) then found, distance = target, d end
    end
    return found
end

local function blocked(player, pet, kind)
    local w = pet.components.pal_worker
    if not near(player, pet) then return "临时工作需要在伙伴身边下令，请先靠近它。" end
    if (kind ~= "haul" and kind ~= "chop") or w:Level(kind) < 1 then return "这位伙伴不擅长这项工作。" end
    local ok, reason = w:CanTakeOrder()
    if not ok then return reason end
    if w:LoadCount() > 0 then return "伙伴正在运货，请等它卸货后再派临时工作。" end
    if not w.base and w.standby and registry.CountFollowing(player.userid, pet) >= registry.FollowerLimit(player.userid) then
        return strings.Messages.FOLLOWER_LIMIT
    end
end

local function start(player, pet, kind, area)
    local reason = blocked(player, pet, kind)
    if reason then return reason end
    local x, _, z = player.Transform:GetWorldPosition()
    local found = nearest(pet, kind, area and area.x or x, area and area.z or z, area and area.radius or 16)
    if not found then
        if area then return kind == "chop" and "范围内没有能砍的成熟树。避开禁伐区，换片树林试试。"
            or "范围内没有可拾取的木头或树种，请重新选择。" end
        return kind == "chop" and "周围 4 格没有可砍的成熟树。" or "周围 4 格没有木头或树种。"
    end
    local w = pet.components.pal_worker
    w:SetStandby(false)
    w:InterruptRest()
    w.quick = { target = found, kind = kind, player = player, deadline = GetTime() + (area and 180 or 45),
        progress = 0, area = area, felled = 0 }
    if area and kind == "chop" then return "开始伐木，最多砍 8 棵成熟树。木头留在树旁。" end
    return kind == "chop" and "就近砍一棵成熟树，木头留在树旁。" or "捡一叠木材或树种，送到你脚边。"
end

function M.StartAt(player, pet, kind, x, z, tiles)
    if not owned(player, pet) or not near(player, pet) then return "请靠近自己的伙伴再选范围。" end
    if (kind ~= "chop" and kind ~= "haul") or type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z
        or not (tiles == 2 or tiles == 4 or tiles == 6 or tiles == 8) then return "请重新选择工作范围。" end
    local px, _, pz = player.Transform:GetWorldPosition()
    if (px - x)^2 + (pz - z)^2 > 24^2 then return "目标中心离你太远，请走到 6 格以内。" end
    return start(player, pet, kind, { x = x, z = z, radius = tiles * 4 })
end

function M.Step(pet, dt)
    local c = pet.components
    local w, career = c.pal_worker, c.pal_career
    local task = w.quick
    if not task then return false end
    local function finish(text)
        w.quick, w.working = nil, false
        c.locomotor:Stop()
        if pet.sg.currentstate.name == "work" then pet.sg:GoToState("idle") end
        career:SetStatus(w.followonly and "follow" or "idle", text)
        if c.talker then c.talker:Say(text) end
        return false
    end
    local target = task.cargo and task.player or task.target
    if GetTime() >= task.deadline or not rules.AlivePlayer(task.player) or task.player.userid ~= c.pal_companion.owner
        or pet:GetDistanceSqToInst(task.player) > (task.area and 64 or 32) ^ 2 or not c.pal_sanity:CanAct() then
        if task.cargo and task.cargo:IsValid() and task.cargo.components.inventoryitem.owner == pet then
            require("palcraft/items").Drop(task.cargo, pet)
        end
        return finish("临时指令结束，请检查原地物品。")
    end
    if not task.cargo and not suitable(pet, target, task.kind) then return finish("目标已变，恢复原安排。") end
    if pet:GetDistanceSqToInst(target) > 2.5 ^ 2 then
        w.working = false
        if pet.sg.currentstate.name == "work" then pet.sg:GoToState("idle") end
        career:SetStatus("commute", task.cargo and "把木材送给你" or "临时指令")
        if not c.locomotor.dest or task.cargo or task.last_target ~= target then
            task.last_target = target
            c.locomotor:GoToPoint(target:GetPosition(), nil, true)
        end
        return true
    end
    c.locomotor:Stop()
    if task.cargo then
        if not task.cargo:IsValid() or task.cargo.components.inventoryitem.owner ~= pet then return finish("货物已移走。") end
        require("palcraft/items").Drop(task.cargo, task.player)
        return finish("已送到脚边，恢复原安排。")
    end
    if pet.sg:HasStateTag("busy") and not pet.sg:HasStateTag("palworking") then return true end
    if pet.sg.currentstate.name ~= "work" then pet.sg:GoToState("work") end
    w.working = true
    career:Work(task.kind, dt)
    task.progress = task.progress + dt * career:Efficiency(task.kind)
    if task.progress < 2 then return true end
    task.progress = 0
    if task.kind == "chop" then
        target.components.workable:WorkedBy(pet, w:Level("chop"))
        if not target:IsValid() or target:HasTag("stump") then
            task.felled = task.felled + 1
            local a = task.area
            if a and task.felled < 8 then
                task.target = nearest(pet, "chop", a.x, a.z, a.radius)
                if task.target then return true end
            end
            return finish("砍好了 " .. task.felled .. " 棵，木头在树旁。")
        end
    else
        if not w:Pickup(target) then return finish("装不下了，先卸货。") end
        task.cargo = w:Cargo()
        if not task.cargo then return finish("没有捡到木材。") end
    end
    return true
end

local function placement(player, pet, base)
    local w = pet.components.pal_worker
    if not base then return "请先带伙伴走到已授权的监工台附近。" end
    if w.base == base.inst then return end
    local budget = require("palcraft/economy").Budget(player.userid, base.inst)
    if budget.workers >= base:WorkerLimit() then return "驻守名额已满，先调走一只伙伴或升级基地。" end
    local need = require("palcraft/balance").Species(pet.pal_species.id).points
    local free = math.max(0, base:SupportCapacity() - budget.used)
    if free < need then return "后勤还差 " .. (need - free) .. " 点，先腾出名额或升级基地。" end
end

local function zoneBlock(player, pet, base, zone, haul)
    if zone.forest_mode == "protect" and zone.role == "chop" then return "这里是禁伐区，请先在工作区域恢复伐木。" end
    if haul and base.owner ~= player.userid then
        return "区域搬运需由基地主人安排。"
    end
    local roster = haul and zone.haulers or zone.primary
    if not zone:Contains(roster, pet.components.pal_career.profile.id) and #roster >= (haul and 2 or zone.capacity) then
        return "区域岗位已满，请在监工台调整编制。"
    end
end

local function assign(player, pet, op, value)
    local c = pet.components
    local w, base = c.pal_worker, campFor(player, pet)
    local reason = placement(player, pet, base)
    if reason then return reason end
    local zone, haul = nil, op == "carrier"
    if op == "site" or haul then
        local station = catalog.ValidID(value) and registry.Station(value) or nil
        if not routes.Managed(base, station) or not station.components.pal_workplace.configurable then
            return "工作区已变更，请重新选择。"
        end
        zone = station.components.pal_workplace
        reason = zoneBlock(player, pet, base, zone, haul)
        if reason then return reason end
        value = haul and "haul" or zone.role
    elseif op == "escort" then value = "guard"
    elseif op == "auto" then value = nil end
    if op ~= "auto" and (not catalog.RoleNames[value] or w:Level(value) < 1) then
        return "这位伙伴不擅长这项工作。"
    end
    local ok, code = w:SetFollowOnly(false, base.inst)
    if not ok then return strings.Messages[code] or "无法驻守，请检查营地名额。" end
    local message
    if zone then
        ok, message = zone:Assign(pet, false, haul)
        if ok then message = "已安排去" .. routes.Name(zone) .. "：" .. catalog.RoleNames[value] .. "。" end
    else
        ok, message = c.pal_career:SetDuty(value, op == "auto" and "auto" or "only")
        if ok and value == "guard" then
            c.pal_upkeep.data.escort = op == "escort"
            pet._pal_escort = nil
            if op == "escort" then message = "优先护送本营地的搬运伙伴。" end
        end
    end
    if not ok then return message end
    routes.Refresh(base, pet)
    base:Dispatch()
    if w:NightRestDue() then return message .. "今晚先回家休息，下一班再开工。" end
    return message .. " " .. c.pal_career:StatusText()
end

local function ration(player)
    local inv = player.components.inventory
    if not inv then return end
    local bag = inv:GetOverflowContainer()
    for _, slots in ipairs({ inv.itemslots or {}, bag and bag.slots or {} }) do
        for _, item in pairs(slots) do
            if item:IsValid() and item.prefab == "pc_pal_ration" and item.components.inventoryitem:GetGrandOwner() == player then
                return item
            end
        end
    end
end

function M.Handle(player, pet, op, value, baseid)
    if not allowed(player, pet, baseid) then return "请靠近自己的伙伴或所属监工台再下令。" end
    local w = pet.components.pal_worker
    if (op == "bag" or op == "follow" or op == "feed" or op == "station") and not near(player, pet) then
        return "请先走到伙伴身边。"
    end
    if op == "bag" and pet.components.container then
        if pet.components.container:Open(player) == false then return "请靠近后再打开驮包。" end
        return nil
    elseif op == "feed" then
        local food = ration(player)
        local needs = pet.components.pal_sanity
        if not food then return "背包里没有伙伴饲料，拿适口食物右键也能投喂。" end
        if needs.hunger >= 100 then return "已经吃饱了，饲料留到下次吧。" end
        if not needs:FoodValues(food) or not needs:Feed(food, player, true) then return "不吃这种饲料，请试试喜欢的食物。" end
        return "已喂一份伙伴饲料。"
    elseif op == "rest" then
        local _, message = w:RequestRest()
        return message
    elseif op == "site" or op == "carrier" or op == "duty" or op == "auto" or op == "escort" then
        return assign(player, pet, op, value)
    elseif op == "chop" or op == "haul" then
        return start(player, pet, op)
    elseif op == "stay" then
        w:SetStandby(true)
        return "原地待命。右键伙伴可恢复。"
    elseif op == "home" then
        local ok, reason = w:ReturnHome()
        return ok and "回到监工台后待命。" or reason
    elseif op == "resume" and w.base and w.base:IsValid() then
        w:SetStandby(false)
        return "已恢复基地工作。"
    elseif op == "station" or op == "follow" or op == "resume" then
        local ok, reason = w:SetFollowOnly(op ~= "station")
        if not ok then return strings.Messages[reason] or "附近没有可加入的基地。" end
        if op == "follow" then w:InterruptRest(true) end
        return w.followonly and "现在跟着你走。" or "已加入附近基地，右键监工台可派工。"
    end
    return "指令无效，请重新选择。"
end

function M.Snapshot(player, pet, terminal)
    local c = pet.components
    local w, career = c.pal_worker, c.pal_career
    local base = campFor(player, pet)
    local followers, slots = registry.CountFollowing(player.userid, pet), registry.FollowerLimit(player.userid)
    local localOnly = not near(player, pet) and "走到伙伴身边才能执行这条指令。" or nil
    local blockedAtBase = placement(player, pet, base)
    local info = { id = career.profile.id, species = pet.pal_species.id, name = career:Name(),
        hp = math.ceil(c.health.currenthealth), hunger = math.floor(c.pal_sanity.hunger), sanity = math.floor(c.pal_sanity.sanity),
        duty = w.standby and "待命" or w.followonly and "随行" or career:DutySnapshot().label,
        status = career:StatusText(), bag = c.container ~= nil, stationed = w.base ~= nil and w.base:IsValid(),
        followers = registry.CountFollowing(player.userid), slots = slots, home = terminal and terminal.id,
        paused = w.standby or w.returning or w.quick ~= nil or w.rest_left ~= nil,
        sites = {}, blocked = { bag = localOnly, follow = localOnly or (followers >= slots and strings.Messages.FOLLOWER_LIMIT or nil),
            station = localOnly or blockedAtBase, duty = blockedAtBase, feed = localOnly,
            rest = c.combat.target and "正在交战，请先脱离危险。" or nil } }
    if not info.stationed then info.blocked.resume = info.blocked.follow end
    if not localOnly then
        local food = ration(player)
        if c.pal_sanity.hunger >= 100 then info.blocked.feed = "已经吃饱了，留到下次再喂。"
        elseif not food then info.blocked.feed = "背包缺少伙伴饲料。也可以拿适口食物右键伙伴。"
        elseif not c.pal_sanity:FoodValues(food) then info.blocked.feed = "这种饲料不适合它，换成喜欢的食物。" end
    end
    local x, _, z = player.Transform:GetWorldPosition()
    for _, kind in ipairs({ "chop", "haul" }) do
        if w:Level(kind) > 0 then
            local reason = blocked(player, pet, kind)
            info.blocked[kind == "chop" and "area" or "collect"] = reason
            if not reason and not nearest(pet, kind, x, z, 16) then
                reason = kind == "chop" and "周围 4 格内没有能砍的成熟树，请靠近树林或指定范围。"
                    or "周围 4 格内没有可拾取的木头或树种。"
            end
            info.blocked[kind] = reason
        end
    end
    if base and not blockedAtBase then
        for _, site in ipairs(routes.Snapshot(base)) do
            if site.bound then
                local zone = registry.Station(site.id).components.pal_workplace
                for _, haul in ipairs({ false, true }) do
                    local role = haul and "haul" or site.role
                    if w:Level(role) > 0 and (not haul or site.role ~= "haul") then
                        info.sites[#info.sites + 1] = { id = site.id, name = site.name, role = role, carrier = haul,
                            distance = site.distance, blocked = zoneBlock(player, pet, base, zone, haul) }
                    end
                end
            end
            if #info.sites >= 48 then break end
        end
    end
    return info
end

function M.Install(env)
    local ns, json = env.modname, require("json")
    function M.Open(player, pet, terminal)
        if not allowed(player, pet, terminal and terminal.id) then return false end
        local info = M.Snapshot(player, pet, terminal)
        SendModRPCToClient(CLIENT_MOD_RPC[ns].PC_COMMAND_MENU, player.userid, json.encode(info))
        return true
    end
    env.AddModRPCHandler(ns, "PC_ORDER", function(player, id, op, value, baseid)
        if not rules.AlivePlayer(player) or not require("palcraft/career_data").ValidID(id)
            or type(op) ~= "string" or #op > 12 or (player._pc_order_next or 0) > GetTime() then return end
        player._pc_order_next = GetTime() + .25
        if type(value) ~= "string" or #value > 96 or type(baseid) ~= "string" or #baseid > 96 then return end
        local text = M.Handle(player, registry.Pal(id), op, value, baseid)
        if text and player.components.talker then player.components.talker:Say(text) end
    end)
    env.AddClientModRPCHandler(ns, "PC_COMMAND_MENU", function(payload)
        if not TheFrontEnd or type(payload) ~= "string" or #payload > 24000 then return end
        local ok, data = pcall(json.decode, payload)
        if ok and type(data) == "table" and data.id then
            TheFrontEnd:PushScreen(require("screens/pcquickorders")(data, function(op, value)
                SendModRPCToServer(MOD_RPC[ns].PC_ORDER, data.id, op, value or "", data.home or "")
            end))
        end
    end)
end
return M
