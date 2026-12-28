local registry = require("palcraft/registry")
local logistics = require("palcraft/logistics")
local utility = require("palcraft/utility_ai")
local preferences = require("palcraft/work_preferences")
local M = { Quadrants = {
    { id = "orders", label = "指令", actions = { "scavenge", "follow", "stay", "home", "continue" } },
    { id = "work", label = "派工", actions = { "work_plan", "station" } },
    { id = "care", label = "互动", actions = { "feed", "pet", "rest" } },
    { id = "details", label = "档案与驮包", actions = { "details", "bag" } },
} }
local function owned(player, pet)
    return player and player:IsValid() and not player:HasTag("playerghost") and pet and pet:IsValid()
        and pet.components.pal_companion and pet.components.pal_companion.owner == player.userid and not pet.components.health:IsDead()
end
local function allowed(player, pet, baseid)
    if not owned(player, pet) then return false end
    if player:GetDistanceSqToInst(pet) <= 6 ^ 2 then return true end
    local base = baseid and require("palcraft/management").Authorize(player, baseid)
    return base and pet.components.pal_worker.base == base.inst or false
end
local function safeField(pet, target)
    if target:HasTag("pc_garden_plant") then return false end
    for baseinst in registry.Bases() do
        if baseinst:IsValid() then
            local base = baseinst.components.pal_base_terminal
            if target:HasTag("tree") and require("palcraft/forestry").Protected(base, target) then return false end
            if baseinst:GetDistanceSqToInst(target) <= base.radius ^ 2 and not base:IsMember(pet.components.pal_companion.owner) then return false end
        end
    end
    return true
end
function M.InField(pet, target)
    local quick = pet.components.pal_worker.quick
    local player = pet.components.pal_companion:GetOwnerPlayer()
    if not quick or not player or pet:GetDistanceSqToInst(player) > 56 ^ 2 then return false end
    local x, _, z = player.Transform:GetWorldPosition()
    local p = target:GetPosition()
    return (p.x - (quick.x or x)) ^ 2 + (p.z - (quick.z or z)) ^ 2 <= (quick.radius or 40) ^ 2
        and safeField(pet, target)
end
function M.PrepareField(pet)
    local worker, skills = pet.components.pal_worker, require("palcraft/pal_skills")
    local ok, reason = worker:CanTakeOrder()
    if not ok then return false, reason end
    ok, reason = skills.CanSetMode(pet, "work")
    if not ok then return false, reason end
    -- Detaching may restore cargo. Recheck the work pack before committing that handoff.
    ok, reason = worker:SetFollowOnly(true, nil, "work")
    if not ok then return false, reason end
    return skills.SetMode(pet, "work")
end
function M.StartAt(player, pet, kind, x, z, tiles)
    if not owned(player, pet) or player:GetDistanceSqToInst(pet) > 6 ^ 2 then return "请靠近自己的伙伴" end
    if kind ~= "chop" and kind ~= "haul" then return "请选择伐木或拾取" end
    if pet.components.pal_worker:Level(kind) <= 0 then return "伙伴不会这项工作" end
    local worker = pet.components.pal_worker
    if not preferences.Allowed(worker,kind) then return "请先解除工种禁止" end
    local ok, reason = M.PrepareField(pet)
    if not ok then return reason end
    worker.quick = { kind = kind, x = x, z = z, radius = tiles * 4 }
    worker.scavenge = false
    return "已前往选定区域，满载后跟上主人"
end
function M.Step(pet, dt)
    local worker = pet.components.pal_worker
    local player = pet.components.pal_companion:GetOwnerPlayer()
    local quick = worker.quick
    if quick and quick.kind == "garden" then return require("palcraft/gardening").Step(pet, dt) end
    if not player or not quick or pet.components.health:IsDead() then return false end
    if worker.retreat_until and worker.retreat_until > GetTime() then return true end
    if pet:GetDistanceSqToInst(player) > 56 ^ 2 then
        worker:CancelJob() pet.components.locomotor:GoToPoint(player:GetPosition(), nil, true) return true
    end
    worker:FindThreat()
    if worker.retreat_until and worker.retreat_until > GetTime() then return true end
    if worker.job then return worker:Step(dt) end
    if not worker:HasRoom() then
        pet.components.locomotor:GoToPoint(player:GetPosition(), nil, true)
        worker:SetStatus("resting", "驮包已满，靠近伙伴打开取货", "bag") return true
    end
    local px, _, pz = player.Transform:GetWorldPosition()
    local x, z, radius = quick.x or px, quick.z or pz, quick.radius or 40
    local selected, best, kind
    for _, target in ipairs(TheSim:FindEntities(x, 0, z, radius, nil, { "INLIMBO", "FX", "NOCLICK", "player", "pal_companion" })) do
        if not utility.Avoid(worker, target) and safeField(pet, target) then
            local c, action = target.components, nil
            local mixed = quick.kind == "scavenge"
            if (mixed or quick.kind == "haul") and worker:CanPickup(target) then action = "haul"
            elseif mixed and c.pickable and c.pickable:CanBePicked()
                and (target:HasTag("pickable") or target:HasTag("grass") or target:HasTag("sapling")) then action = "gather"
            elseif (mixed or quick.kind == "chop") and worker:Level("chop") > 0 and c.workable
                and c.workable:GetWorkAction() == ACTIONS.CHOP and require("palcraft/forestry").Mature(target) then
                action = "chop"
            end
            if action and preferences.Allowed(worker,action) then
                -- A field order chooses the nearest eligible object. Camp bid
                -- bonuses would make a distant tree outrank fruit beside us.
                local score = -pet:GetDistanceSqToInst(target)
                if utility.Better(target, score, selected, best) then selected, best, kind = target, score, action end
            end
        end
    end
    if selected then
        local ok, reason = worker:Assign({ kind = kind, target = selected, field = true })
        if ok then return true end
        worker.quick, worker.scavenge = nil, nil
        if worker.status ~= "blocked" then worker:SetStatus("blocked", reason or "野外派工失败，请重新下令") end
        return false
    end
    if pet:GetDistanceSqToInst(player) > 6 ^ 2 then pet.components.locomotor:GoToPoint(player:GetPosition(), nil, true) else pet.components.locomotor:Stop() end
    return true
end
function M.HeldInteract(player, pet, item, confirmed, base_inst)
    if not item or not item:IsValid() or not item.components.inventoryitem or item.components.inventoryitem:GetGrandOwner() ~= player then return false, "ITEM_NOT_HELD" end
    if pet and pet:HasTag("pal_stray") then
        if item.components.pal_capture then return require("palcraft/pal_world_loop").AdoptStray(pet, player, item) end
        return require("palcraft/pal_world_loop").MeetStrayWish(pet, player, item)
    end
    local base = base_inst and base_inst.components.pal_base_terminal
    local remote = base and logistics.CanManage(base, player) and pet and pet.components.pal_worker
        and (pet.components.pal_worker.base == base_inst or pet:GetDistanceSqToInst(base_inst) <= base.radius ^ 2)
    if not owned(player, pet) or not remote and pet:GetDistanceSqToInst(player) > 6 ^ 2 then return false, "NO_PERMISSION" end
    if item:HasTag("pal_gear") then
        return pet.components.pal_bond:Equip(player, item.prefab, item, base)
    end
    if item:HasTag("pal_skillbook") or item._pal_skill_book then
        return pet.components.pal_bond:Study(player, item, base)
    end
    local capture = item.components.pal_capture
    if capture and not capture.record and not capture.binding and not capture._flight then
        local data = pet.components.pal_companion:GetRecord()
        local bag = logistics.Optional("sphere_bag")
        local existing = bag and bag.Find and bag.Find(player, function(sphere)
            return sphere.components.pal_capture and sphere.components.pal_capture.binding and sphere.components.pal_capture.binding.id == data.id
        end)
        if existing then return false, "ORIGINAL_SPHERE_PRESENT" end
        local shell = require("palcraft/career_data").ID("shell")
        data.career = data.career or {} data.career.shell_id = shell
        if not pet.components.pal_companion:ApplyRecord(data) then return false, "INVALID_RECORD" end
        capture:SetRecord(nil, { id = data.id, shell_id = shell, owner = data.owner, nickname = data.nickname, species = data.species })
        return true
    end
    local preview = require("components/pal_capture").PreviewEvolution(player, pet, item)
    if preview and (#preview.forms > 0 or #preview.ascensions > 0) then
        preview.pal_id, preview.item_guid = pet.components.pal_genetics.id, item.GUID
        require("palcraft/network").Reply(player, { version = 4, request_id = 0, ok = true, evolution_preview = preview })
        return true, "PREVIEW"
    end
    return pet.components.pal_sanity:Feed(item, player, true)
end
function M.Handle(player, pet, op, value, baseid)
    if not allowed(player, pet, baseid) then return "请靠近自己的伙伴或所属监工台" end
    local worker = pet.components.pal_worker
    if op == "recall" then
        local ball = require("palcraft/sphere_bag").Find(player, function(item)
            local link = item.components.pal_capture.binding
            return link and link.id == pet.components.pal_genetics.id
        end)
        if not ball then return "请先用空球补绑" end
        local _, manifest = require("palcraft/recall").Manifest(pet)
        local ok, why = ball.components.pal_capture:Recall(player, pet, type(value) == "table" and value.unload and manifest or nil)
        return ok and "伙伴已回球，货物留在脚下" or why
    end
    if op == "scavenge" then local ok, reason = worker:StartScavenge() return ok and "跟着拾荒：主人10格工作圈，遇敌后退" or reason
    elseif op == "follow" then local ok, reason = worker:SetFollowOnly(true) return ok and "已随行" or reason
    elseif op == "stay" then worker:SetStandby(true) return "原地待命"
    elseif op == "station" then local ok, reason = worker:SetFollowOnly(false) return ok and "已加入营地，可按四步派工" or reason
    elseif op == "home" then local ok, reason = worker:ReturnHome() return ok and "已返回营地" or reason
    elseif op == "rest" then local _, reason = worker:RequestRest() return reason
    elseif op == "continue" or op == "resume" then
        local baseinst = worker.base or require("palcraft/access").BaseFor(pet, player.userid)
        if not baseinst then return "请先加入营地" end
        return require("palcraft/work_plan").Continue(baseinst.components.pal_base_terminal, player, pet)
    elseif op == "feed" then
        if pet:GetDistanceSqToInst(player) > 6 ^ 2 then return "请走到伙伴身边" end
        for _, item in pairs(player.components.inventory.itemslots) do
            if require("components/pal_feeder").Feed(pet, item, player) then return "吃饱了" end
        end
        return "请准备适口食物，也可手持食物直接喂"
    elseif op == "pet" then
        if pet:GetDistanceSqToInst(player) > 3 ^ 2 then return "请靠近伙伴" end
        pet.components.pal_companion:AddBond("pet", 1) pet:PushEvent("pal_petted", { player = player }) return "轻轻摸摸"
    elseif op == "bag" then
        if pet:GetDistanceSqToInst(player) > 6 ^ 2 then return "请靠近伙伴" end
        if not pet.components.container then pet:AddComponent("container") end
        pet.components.container:WidgetSetup("pc_pal_pack_" .. require("palcraft/pal_growth").GetStats(pet).pack)
        pet.components.container:Open(player) return nil
    elseif op == "details" or op == "work_plan" then return require("palcraft/management").OpenProfile(player, pet, op == "work_plan") end
    return "请选择四象限菜单中的操作"
end
function M.Snapshot(player, pet, terminal)
    if not owned(player, pet) then return { closed = true } end
    local data, worker = pet.components.pal_companion:GetRecord(), pet.components.pal_worker
    return { id = data.id, name = data.nickname, species_id = data.species, level = data.level, shiny = data.shiny, record = data, quadrants = logistics.Copy(M.Quadrants),
        garden = data.species == "butterfly" and require("palcraft/gardening").Snapshot(player, pet) or nil,
        following = worker.followonly == true, fighting = pet.components.combat.target ~= nil, cargo_count = require("palcraft/items").InventoryCount(pet),
        scavenge = worker.scavenge == true, status = worker.status, status_text = worker.status_text,
        followers = registry.CountFollowing(player.userid), slots = worker:FollowerLimit(), home = terminal and terminal.id,
        bag = true, last_plan = logistics.Copy(worker.last_plan), blocked = {} }
end
function M.Install(env)
    require("palcraft/pal_world_loop").Install(env)
    local ns, json = env.modname, require("json")
    M.Open = function(player, pet, terminal)
        if not allowed(player, pet, terminal and terminal.id) then return false end
        SendModRPCToClient(CLIENT_MOD_RPC[ns].PC_COMMAND_MENU, player.userid, json.encode(M.Snapshot(player, pet, terminal)))
        return true
    end
    env.AddModRPCHandler(ns, "PC_ORDER", function(player, id, op, value, baseid)
        if not player or type(id) ~= "string" or #id > 128 or type(op) ~= "string" or #op > 32
            or type(value) ~= "string" or #value > 512 or type(baseid) ~= "string" or #baseid > 128
            or (player._pc_order_next or 0) > GetTime() then return end
        player._pc_order_next = GetTime() + 0.25
        local text = M.Handle(player, registry.Pal(id), op, value, baseid)
        if type(text) == "string" and player.components.talker then player.components.talker:Say(text) end
    end)
    env.AddClientModRPCHandler(ns, "PC_COMMAND_MENU", function(payload)
        if not TheFrontEnd or type(payload) ~= "string" or #payload > 32000 then return end
        local ok, data = pcall(json.decode, payload)
        if ok and type(data) == "table" and data.id then TheFrontEnd:PushScreen(require("screens/pcquickorders")(data, function(op, value)
            SendModRPCToServer(MOD_RPC[ns].PC_ORDER, data.id, op, value or "", data.home or "")
        end)) end
    end)
end
return M
