local flowers = require("palcraft/flowers")
local layout = require("palcraft/garden_layout")
local logistics = require("palcraft/logistics")
local rules = require("palcraft/rules")
local access = require("palcraft/access")
local registry = require("palcraft/registry")
local M = { COST = { petals = 1, seeds = 1 }, DENSITY = 12, RECHECK = 20 }
local exclude = { "FX", "INLIMBO" }
local blooms = { "flower", "pc_flower" }
local gardenTags, movingTags = { "pc_garden_plant" }, { "player", "_combat", "animal", "insect" }

local function distanceSq(inst, point)
    local x, _, z = inst.Transform:GetWorldPosition()
    return (x - point.x)^2 + (z - point.z)^2
end
local function permitted(point, userid)
    for inst in registry.Bases() do
        local base = inst.components.pal_base_terminal
        if inst:IsValid() and distanceSq(inst, point) <= base.radius^2 and not access.CanUse(base, userid) then return false end
    end
    return true
end
function M.Anchor(plan, userid)
    if plan.kind ~= "hive" and plan.kind ~= "border" then return true end
    if userid and not permitted(plan, userid) then return false end
    for _, target in ipairs(TheSim:FindEntities(plan.x, 0, plan.z, 1.25, nil, exclude)) do
        if plan.kind == "hive" and (target.prefab == "beebox" or target.prefab == "beebox_hermit")
            or plan.kind == "border" and target:HasTag("structure") then
            if not userid then return true end
            local owner = access.Owner(target)
            return not owner or owner == userid or access.CanUse(access.BaseFor(target, userid), owner)
        end
    end
    return false
end
local function ground(point, pet, userid)
    local x, z, map = point.x, point.z, TheWorld.Map
    if not rules.SafeGround(x, 0, z) or map.CanPlantAtPoint and not map:CanPlantAtPoint(x, 0, z)
        or map.IsFarmableSoilAtPoint and map:IsFarmableSoilAtPoint(x, 0, z) then return false, "地形不可种" end
    if userid and not permitted(point, userid) then return false, "没有营地权限" end
    if map.IsDeployPointClear and not map:IsDeployPointClear(Vector3(x, 0, z), pet, layout.SPACING) then
        return false, "位置被占用"
    end
    return true
end

local FLOWER_RADIUS, MATCH_RADIUS = 4, .2
local function expectedFlower(point)
    return point.flower == "wild" and "flower" or flowers.ByID[point.flower].prefab
end

function M.OpenPoint(point, pet, userid)
    local ok, reason = ground(point, pet, userid)
    if not ok then return false, reason end
    local nearby = TheSim:FindEntities(point.x, 0, point.z, FLOWER_RADIUS, nil, exclude, blooms)
    if #nearby >= M.DENSITY then return false, "附近花朵过密" end
    for _, plant in ipairs(nearby) do
        if distanceSq(plant, point) < layout.SPACING^2 then return false, "位置已有花" end
    end
    return true
end

-- One client-side census for the whole footprint. Never pass this cache to
-- OpenPoint: the server must re-query terrain, ownership and spacing at commit.
function M.PreviewQuery(plan, points)
    local reach = plan.kind == "free" and 8 or 0
    for _, pt in ipairs(points) do
        reach = math.max(reach, math.sqrt((pt.x-plan.x)^2 + (pt.z-plan.z)^2))
    end
    local nearby = {}
    for _, plant in ipairs(TheSim:FindEntities(plan.x, 0, plan.z, reach+FLOWER_RADIUS, nil, exclude, blooms)) do
        local x, _, z = plant.Transform:GetWorldPosition()
        nearby[#nearby+1] = { x=x, z=z, prefab=plant.prefab }
    end
    return function(point)
        local expected, count, close = expectedFlower(point), 0, false
        for _, plant in ipairs(nearby) do
            local dist = (plant.x-point.x)^2 + (plant.z-point.z)^2
            if dist <= MATCH_RADIUS^2 and (plant.prefab == expected
                or point.flower == "wild" and plant.prefab == "planted_flower") then
                return "seen"
            end
            if dist <= FLOWER_RADIUS^2 then count = count + 1 end
            if dist < layout.SPACING^2 then close = true end
        end
        if count >= M.DENSITY then return "blocked", "附近花朵过密" end
        if close then return "blocked", "邻花过近或品种不同" end
        local ok, reason = ground(point)
        if not ok then return "blocked", reason end
        return "open"
    end
end

local function capabilities(pet)
    local genes = pet.components.pal_genetics
    if not genes or not genes.career or not genes.career.garden then return nil end
    local equipped, g = require("palcraft/pal_skills").IsEquipped, genes.growth
    return { garden = genes.career.garden, level = g.level, sow = equipped(pet, "flower_sow"),
        maintain = g.level >= 5 and equipped(pet, "flower_maintain"),
        design = g.level >= 12 and (g.stage == "evolved" or g.stage == "ascended")
            and equipped(pet, "flower_design") }
end
-- Inventory.Visit also sees the active mouse item, even without overflow.
-- Offer only real main slots to both the quote and the material escrow.
local function mainSlots(player)
    local inv = player.components.inventory
    return { holder = inv, itemslots = inv.itemslots, GiveItem = function(_, item) return inv:GiveItem(item) end }
end
local function supplies(player)
    local inv, count = mainSlots(player), require("palcraft/items").Count
    return math.min(count(inv, "petals", false), count(inv, "seeds", false))
end
-- The saved cursor is an itinerary, not proof that a flower is still there.
-- Count only matching, owned plants, including DST's planted_flower -> flower.
local function plantedCount(points, userid)
    local total = 0
    for _, pt in ipairs(points) do
        local expected = expectedFlower(pt)
        for _, plant in ipairs(TheSim:FindEntities(pt.x, 0, pt.z, MATCH_RADIUS, gardenTags, exclude)) do
            local owned = plant.components.pal_garden_plant
            if owned and owned.owner == userid and plant.prefab == expected then
                total = total + 1
                break
            end
        end
    end
    return total
end
function M.Snapshot(player, pet)
    local info = capabilities(pet)
    if not info then return nil end
    info.garden = flowers.Clean(info.garden)
    info.remaining = flowers.Remaining(info.garden, TheWorld.state.cycles)
    info.supplies = supplies(player)
    local book = player.components.pal_garden
    local bed = book and book:Current()
    if bed then
        info.bed, info.cursor = layout.Clean(bed.plan), bed.cursor
        local points = layout.Points(bed.plan)
        info.count, info.planted = #points, plantedCount(points, player.userid)
    end
    info.template = book and book.template and layout.Clean(book.template)
    local job = pet.components.pal_worker.quick
    info.active = job and job.kind == "garden" or false
    return info
end

local function isOwner(player, pet)
    return rules.AlivePlayer(player) and pet and pet:IsValid() and pet.pal_species and pet.pal_species.id == "butterfly"
        and pet.components.pal_companion and pet.components.pal_companion.owner == player.userid
        and pet.components.health and not pet.components.health:IsDead() and pet.components.pal_worker ~= nil
end
function M.Start(player, pet, raw)
    if not TheWorld.ismastersim or not isOwner(player, pet) or player:GetDistanceSqToInst(pet) > 36 then
        return false, "请靠近自己的蝴蝶"
    end
    local info, worker = capabilities(pet), pet.components.pal_worker
    if not info or type(raw) ~= "table" then return false, "没有可用花谱" end
    local ok, reason = worker:CanTakeOrder()
    if not ok then return false, reason end
    local book, plan, bed = player.components.pal_garden
    local maintain = raw.kind == "maintain"
    if maintain or raw.kind == "resume" then
        bed = book and book:Current()
        if not bed then return false, "此处没有登记花圃" end
        plan = bed.plan
    else
        plan = layout.Clean(raw)
        if not plan then return false, "花圃布局无效" end
    end
    local blocked = layout.Blocked(plan, info, maintain)
    if blocked then return false, blocked end
    if raw.save and (not info.design or info.level < 20 or bed) then return false, "保存模板需 Lv.20 花艺造景" end
    if distanceSq(player, plan) > layout.MAX_REACH^2 or not rules.SafeGround(plan.x, 0, plan.z) then
        return false, "花圃中心请选择六格内的陆地"
    end
    if not M.Anchor(plan, player.userid) then return false, "请对准可用的蜂箱或建筑" end
    local points = layout.Points(plan)
    local start = not maintain and bed and bed.cursor or 1
    if start > #points then return false, "点位已巡完，需要补栽请用花圃维护" end
    if not maintain then
        if flowers.Remaining(info.garden, TheWorld.state.cycles) < 1 then return false, "今天已经种满了" end
        if supplies(player) < 1 then return false, "主背包需要种子和花瓣各一份" end
        if not bed then
            local legal
            for _, point in ipairs(points) do
                legal, reason = M.OpenPoint(point, pet, player.userid)
                if legal then break end
            end
            if not legal then return false, reason or "没有可栽种的空位" end
        end
    end
    -- This is a work order even though it needs follower movement. Keep the
    -- exact preset that passed the skill check instead of silently swapping it.
    local skills = require("palcraft/pal_skills")
    local preset = skills.ActivePreset(pet)
    ok, reason = worker:SetFollowOnly(true)
    if not ok then return false, reason end
    ok, reason = skills.SetPreset(pet, preset)
    if not ok then return false, reason end
    if not book then player:AddComponent("pal_garden") book = player.components.pal_garden end
    if not bed then bed = book:Register(plan, raw.save == true) end
    local job = { kind = "garden", bed = bed, points = points, cursor = start, maintain = maintain }
    book.job, worker.quick = job, job
    worker:SetStatus("departed", maintain and "巡查登记花圃" or "飞往花圃")
    return true, maintain and "已开始维护，只补原品种" or "花圃已登记，逐株扣料"
end

-- An itemlose callback can reassign this butterfly or change the site.
local function plant(player, pet, job, point, garden, impact)
    local book, worker = player.components.pal_garden, pet.components.pal_worker
    local bed, cursor, saved = job.bed, job.cursor, job.bed.cursor
    local plan, x, z, flower = bed.plan, point.x, point.z, point.flower
    local escrow = logistics.Extract({ { inst = player, component = mainSlots(player) } }, M.COST)
    if not escrow then return nil, "缺种子或花瓣，放进主背包后继续" end
    local function current()
        if not isOwner(player, pet) or worker.quick ~= job or worker.virtual or not worker:CanTakeOrder()
            or player.components.pal_garden ~= book or book.job ~= job or book:Current() ~= bed
            or job.bed ~= bed or bed.plan ~= plan or bed.cursor ~= saved or job.cursor ~= cursor or job.points[cursor] ~= point
            or point.x ~= x or point.z ~= z or point.flower ~= flower
            or impact and (not pet.sg or pet.sg.statemem ~= impact or not worker.working) then return false end
        local info, state = capabilities(pet), TheWorld.state
        if not info or info.garden ~= garden or layout.Blocked(bed.plan, info, job.maintain)
            or flowers.Remaining(garden, state.cycles) <= 0 or state.isnight or state.isdusk or state.isday == false
            or distanceSq(player, bed.plan) > layout.MAX_REACH^2 or distanceSq(pet, point) > 1.4^2
            or worker.retreat_until and worker.retreat_until > GetTime()
            or pet.components.pal_sanity and not pet.components.pal_sanity:CanAct()
            or not M.Anchor(bed.plan, player.userid) then return false end
        return true
    end
    local plant, interrupted
    local ok, committed = pcall(function()
        interrupted = true
        if not current() or not M.OpenPoint(point, pet, player.userid) then return false end
        pet._pal_flight_scan = nil
        if require("palcraft/talents").Threatened(pet) then return false end
        interrupted = false
        plant = SpawnPrefab(flowers.ByID[flower].prefab)
        if not plant or not plant.components.pickable then return end
        plant:AddComponent("pal_garden_plant")
        plant.components.pal_garden_plant.owner = player.userid
        plant.Transform:SetPosition(x, 0, z)
        if not plant:IsValid() or not current() then return false end
        for _, row in ipairs(escrow) do
            local item = row.item
            if logistics.Quantity(item) ~= row.amount or item.prefab ~= row.prefab
                or not item.components.inventoryitem or item.components.inventoryitem.owner then return false end
        end
        return true
    end)
    if not ok or not committed then
        if plant and plant:IsValid() then plant:Remove() end
        logistics.Rollback(escrow)
        return nil, "花位或材料已变化，未种植，请核对后继续", interrupted
    end
    logistics.ConsumeEscrow(escrow)
    return plant
end
local function stopWork(pet)
    local worker, sg = pet.components.pal_worker, pet.sg
    worker.working = false
    if sg and sg:HasStateTag("palworking") then sg:GoToState("idle") end
end
local function pause(pet, player, reason, stop)
    local worker, move = pet.components.pal_worker, pet.components.locomotor
    stopWork(pet)
    worker.quick.heading = nil
    if stop then worker.quick = nil end
    if player and pet:GetDistanceSqToInst(player) > 6^2 then move:GoToPoint(player:GetPosition(), nil, true)
    else move:Stop() end
    worker:SetStatus("resting", reason)
    return not stop
end
local function advance(pet, job, recovering)
    if not recovering then stopWork(pet) end
    job.waited = nil
    job.cursor, job.elapsed, job.travel, job.heading = job.cursor + 1, 0, 0, nil
    job.bed.cursor = math.max(job.bed.cursor, job.cursor)
    if job.maintain and job.cursor > #job.points then
        job.cursor, job.next_check = 1, GetTime() + M.RECHECK
    end
    return true
end
-- Both the brain and the contact callback must pass the same owner, point,
-- daylight, quota and escrow checks. Only the latter can commit a timed job.
local function step(pet, dt, impact)
    local c = pet.components
    local player, worker = c.pal_companion:GetOwnerPlayer(), c.pal_worker
    local job = worker.quick
    if not job or job.kind ~= "garden" or not TheWorld.ismastersim then return false end
    if job.planting then return true end
    local sg = pet.sg
    local active = sg and sg.statemem and sg.statemem.garden == job
    if not impact and active and sg.statemem.hit then return true end
    if not isOwner(player, pet) then return pause(pet, nil, "主人不在身边", true) end
    local book, info = player.components.pal_garden, capabilities(pet)
    if not book or book.job ~= job or book:Current() ~= job.bed or not info then
        return pause(pet, player, "花圃已交接", true)
    end
    local plan = job.bed.plan
    local blocked = layout.Blocked(plan, info, job.maintain)
    if blocked then return pause(pet, player, blocked, true) end
    local point = job.points[job.cursor]
    if not point then
        local count = plantedCount(job.points, player.userid)
        local note = count == #job.points and "花圃已种满" or (job.skipped or "花圃有空缺") .. "，可维护补栽"
        return pause(pet, player, note .. " · 实种 " .. count .. "/" .. #job.points, true)
    end
    if worker.retreat_until and worker.retreat_until > GetTime() or require("palcraft/talents").Threatened(pet) then
        stopWork(pet)
        job.heading = nil
        return true
    end
    local state = TheWorld.state
    if state.isnight or state.isdusk or state.isday == false then return pause(pet, player, "天亮后继续种花") end
    if c.pal_sanity and not c.pal_sanity:CanAct() then return pause(pet, player, "休息后继续种花") end
    if distanceSq(player, plan) > layout.MAX_REACH^2 then return pause(pet, player, "回到花圃六格内继续") end
    if job.next_check and GetTime() < job.next_check then return pause(pet, player, "花圃巡查中，只补原品种") end
    if not M.Anchor(plan, player.userid) then return pause(pet, player, "蜂箱或建筑已不可用", true) end
    local open, reason = M.OpenPoint(point, pet, player.userid)
    if not open then
        -- Give a passing creature time to move; never wait indefinitely on
        -- buildings or spend material while the site is occupied.
        if reason == "位置被占用" and not job.maintain and (job.waited or 0) < 3 then
            for _, other in ipairs(TheSim:FindEntities(point.x, 0, point.z, layout.SPACING, nil, exclude, movingTags)) do
                if other ~= pet then
                    job.waited = (job.waited or 0) + dt
                    stopWork(pet)
                    worker:SetStatus("resting", "等候让出花位 " .. job.cursor .. "/" .. #job.points)
                    return true
                end
            end
        end
        job.skipped = reason
        return advance(pet, job)
    end
    if flowers.Remaining(info.garden, state.cycles) <= 0 then return pause(pet, player, "今日种花已满，明早继续") end
    if supplies(player) < 1 then return pause(pet, player, "主背包装入种子和花瓣后继续") end

    if distanceSq(pet, point) > 1.4^2 then
        stopWork(pet)
        job.travel = (job.travel or 0) + dt
        if job.travel > 20 then
            job.skipped = "无法到达"
            return advance(pet, job)
        end
        if not c.locomotor.dest or job.heading ~= job.cursor then
            c.locomotor:GoToPoint(Vector3(point.x, 0, point.z), nil, true)
            job.heading = job.cursor
        end
        worker:SetStatus("departed", "前往花圃 " .. job.cursor .. "/" .. #job.points)
        return true
    end
    if active and not impact then return true end
    if sg and sg:HasStateTag("busy") and not sg:HasStateTag("palworking") then return true end
    local growth = require("palcraft/pal_growth")
    if not impact then
        c.locomotor:Stop()
        worker.working = true
        worker:SetStatus("working", "栽种" .. flowers.ByID[point.flower].name)
        local speed = growth.WorkSpeed(growth.GetStats(pet, "flower"))
        if sg and sg.SetTimeout then
            sg:GoToState("work", { garden = job, point = point, period = math.max(.5, 2 / speed) })
            return true
        end
        if sg and sg.currentstate.name ~= "work" then sg:GoToState("work") end
        job.elapsed = (job.elapsed or 0) + dt * speed
        if job.elapsed < 2 then return true end
    end
    job.planting = true
    local ok, planted, why, interrupted = pcall(plant, player, pet, job, point, info.garden, impact)
    job.planting = nil
    if not ok then error(planted, 0) end
    if worker.quick ~= job and not planted then return false end
    if not planted then return pause(pet, player, why, not interrupted) end
    local garden = info.garden
    garden.used = flowers.DAILY - flowers.Remaining(garden, state.cycles) + 1
    garden.day = math.max(garden.day, state.cycles)
    if impact then impact.target = planted end
    advance(pet, job, impact ~= nil or worker.quick ~= job)
    worker:NoteActivity("flower", planted)
    c.pal_companion:AddBond("work", 2)
    growth.AddXp(pet, 2, "contribution")
    pet:PushEvent("pal_work_completed", { kind = "flower", target = planted })
    return true
end

function M.Step(pet, dt)
    return step(pet, dt)
end

function M.Impact(pet, mem)
    local worker, sg = pet.components.pal_worker, pet.sg
    local job = worker.quick
    if not sg or sg.statemem ~= mem or not mem.hit or mem.applied or not job or job ~= mem.garden
        or job.cursor ~= mem.garden_cursor or job.points[job.cursor] ~= mem.point or not worker.working
        or worker.virtual or pet:IsAsleep() or not worker:CanTakeOrder() then return false end
    mem.applied = true
    step(pet, 0, mem)
    return mem.target ~= nil
end
return M
