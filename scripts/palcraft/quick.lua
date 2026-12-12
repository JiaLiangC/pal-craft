local rules = require("palcraft/rules")
local registry = require("palcraft/registry")
local forestry = require("palcraft/forestry")
local strings = require("palcraft/strings")
local M = {}

local function allowed(player, pet)
    return rules.AlivePlayer(player) and pet and pet:IsValid() and pet.components.pal_companion
        and pet.components.pal_companion.owner == player.userid and not pet.components.health:IsDead()
        and not pet.components.pal_sanity:IsShadow() and pet:GetDistanceSqToInst(player) <= 6 ^ 2
end

local function suitable(pet, target, kind)
    if not target or not target:IsValid() or target:IsInLimbo() then return false end
    for inst in registry.Bases() do
        if inst:IsValid() then
            local base = inst.components.pal_base_terminal
            if kind == "chop" and forestry.Protected(base, target) then return false end
            if inst:GetDistanceSqToInst(target) <= base.radius ^ 2
                and not require("palcraft/access").CanUse(base, pet.components.pal_companion.owner) then return false end
        end
    end
    if kind == "haul" then
        local item = target.components.inventoryitem
        return item and not item.owner and item.canbepickedup and forestry.IsWood(target)
    end
    local work = target.components.workable
    if not work or not work:CanBeWorked() or work:GetWorkAction() ~= ACTIONS.CHOP
        or not forestry.Mature(target) then return false end
    return true
end

local function start(player, pet, kind)
    local w = pet.components.pal_worker
    if w:Level(kind) < 1 then return "这位伙伴不擅长这项工作。" end
    if w.standby or w.returning then return "先点「恢复」结束待命或返程。" end
    if w.quick then return "临时指令正在执行，点「恢复」可取消。" end
    if w:NeedsRecovery() or not pet.components.pal_sanity:CanAct() then return "伙伴需要休息或补给，稍后再试。" end
    if w:LoadCount() > 0 then return "伙伴已有货物。请先卸货或等它送到仓库。" end
    local x, y, z = player.Transform:GetWorldPosition()
    local found, distance
    local tag = kind == "chop" and "CHOP_workable" or "_inventoryitem"
    for _, target in ipairs(TheSim:FindEntities(x, y, z, 16, { tag }, { "INLIMBO", "FX", "NOCLICK" })) do
        local d = target:GetDistanceSqToInst(player)
        if (not distance or d < distance) and suitable(pet, target, kind) then found, distance = target, d end
    end
    if not found then return kind == "chop" and "周围 4 格没有可砍的成熟树。" or "周围 4 格没有木头或树种。" end
    w:CancelJob()
    w:ExitRoutine()
    w.quick = { target = found, kind = kind, player = player, deadline = GetTime() + 45, progress = 0 }
    return kind == "chop" and "就近砍一棵成熟树，木头留在树旁。" or "捡一叠木材或树种，送到你脚边。"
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
        or pet:GetDistanceSqToInst(task.player) > 32 ^ 2 or not c.pal_sanity:CanAct() then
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
        c.locomotor:GoToPoint(target:GetPosition(), nil, true)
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
        if not target:IsValid() or target:HasTag("stump") then return finish("砍好了，木头在树旁。") end
    else
        if not w:Pickup(target) then return finish("装不下了，先卸货。") end
        task.cargo = w:Cargo()
        if not task.cargo then return finish("没有捡到木材。") end
    end
    return true
end

function M.Handle(player, pet, op)
    if not allowed(player, pet) then return "靠近自己的伙伴再下令。" end
    local w = pet.components.pal_worker
    if op == "bag" and pet.components.container then
        if pet.components.container:Open(player) == false then return "请靠近后再打开驮包。" end
        return nil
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
        return w.followonly and "现在跟着你走。" or "已加入附近基地，右键监工台可派工。"
    end
    return "指令无效，请重新选择。"
end

function M.Install(env)
    local ns, json = env.modname, require("json")
    function M.Open(player, pet)
        if not allowed(player, pet) then return false end
        local c = pet.components
        local w, career = c.pal_worker, c.pal_career
        local info = { id = career.profile.id, species = pet.pal_species.id, name = career:Name(),
            hp = math.ceil(c.health.currenthealth), hunger = math.floor(c.pal_sanity.hunger), sanity = math.floor(c.pal_sanity.sanity),
            duty = w.standby and "待命" or w.followonly and "随行" or career:DutySnapshot().label,
            status = career:StatusText(), bag = c.container ~= nil, stationed = w.base ~= nil and w.base:IsValid(),
            followers = registry.CountFollowing(player.userid), slots = registry.FollowerLimit(player.userid) }
        SendModRPCToClient(CLIENT_MOD_RPC[ns].PC_COMMAND_MENU, player.userid, json.encode(info))
        return true
    end
    env.AddModRPCHandler(ns, "PC_ORDER", function(player, id, op)
        if not rules.AlivePlayer(player) or not require("palcraft/career_data").ValidID(id)
            or type(op) ~= "string" or #op > 12 or (player._pc_order_next or 0) > GetTime() then return end
        player._pc_order_next = GetTime() + .25
        local text = M.Handle(player, registry.Pal(id), op)
        if text and player.components.talker then player.components.talker:Say(text) end
    end)
    env.AddClientModRPCHandler(ns, "PC_COMMAND_MENU", function(payload)
        if not TheFrontEnd or type(payload) ~= "string" or #payload > 4096 then return end
        local ok, data = pcall(json.decode, payload)
        if ok and type(data) == "table" and data.id then
            TheFrontEnd:PushScreen(require("screens/pcquickorders")(data, function(op)
                SendModRPCToServer(MOD_RPC[ns].PC_ORDER, data.id, op)
            end))
        end
    end)
end
return M
