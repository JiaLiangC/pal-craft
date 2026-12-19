-- Cold-restart extension of camp_soak.lua. Players are local test entities;
-- an isolated sidecar keeps their native records without any login/session API.
assert(TheWorld and TheWorld.ismastersim and TheNet:IsDedicated() and TheNet:IsDedicatedOfflineCluster()
    and TheNet:GetServerName() == "PalCraftSoakQA")
local garden = require("palcraft/gardening")
local layout = require("palcraft/garden_layout")
local skills = require("palcraft/pal_skills")
local flowers = require("palcraft/flowers")
local loop = require("palcraft/pal_world_loop")
local items = require("palcraft/items")
local key = "palcraft_soak_profiles"
local check, eq, wait

local function ioResult(request)
    local done, result
    request(function(value) result, done = value, true end)
    for _ = 1, 100 do
        if done then return result end
        wait(.1)
    end
    error("test profile I/O timed out")
end

local function verifyProgress(a, b)
    local s = TheWorld.components.pal_society
    local left, right = loop.GetBossProgress(a.userid), loop.GetBossProgress(b.userid)
    eq(left.deerclops and left.deerclops.count, 1, "owner boss count")
    eq(right.bearger and right.bearger.count, 2, "member boss count")
    eq(left.bearger, nil, "owner did not inherit member kills")
    eq(right.deerclops, nil, "member did not inherit owner kills")
    check(s.collection[a.userid].butterfly, "owner collection")
    check(s.collection[b.userid].rabbit, "member collection")
    eq(s.collection[b.userid].butterfly, nil, "member butterfly privacy")
    eq(s.collection[a.userid].rabbit, nil, "owner rabbit privacy")
    eq(b.components.pal_garden and b.components.pal_garden:Current(), nil, "member garden privacy")
end

local function preset(pet)
    local g = pet.components.pal_genetics
    eq(skills.ActivePreset(pet), "camp", "active garden preset")
    local camp = table.concat(g.skills, ",")
    check(skills.IsEquipped(pet, "flower_design"), "flower design learned")
    check(skills.SetPreset(pet, "adventure"), "adventure preset")
    local adventure = table.concat(g.skills, ",")
    check(skills.IsEquipped(pet, "pollen_mist") and camp ~= adventure, "distinct equipment")
    check(skills.SetPreset(pet, "camp"), "camp preset")
    eq(table.concat(g.skills, ","), camp, "round-trip slots")
    return {id=g.id, camp=camp, adventure=adventure, known=table.concat(g.career.garden.known, ","),
        learned=table.concat(g.learned_skills, ",")}
end

local function inspect(pet, a, b, n)
    local book = check(a.components.pal_garden, "garden book")
    local bed = check(book:Current(), "registered garden")
    eq(bed.cursor, n+1, "next planting index")
    eq(book.template.mix, bed.plan.mix, "saved template")
    eq(pet.components.pal_genetics.career.garden.used, n, "real daily spend")
    for _, item in ipairs({"seeds","petals"}) do
        eq(items.Count(a.components.inventory, item), 5 - n, item .. " charged once")
        eq(items.Count(b.components.inventory, item), 0, item .. " unrelated inventory")
    end
    local points = layout.Points(bed.plan)
    eq(#points, 3, "all planned points preserved")
    eq(#TheSim:FindEntities(bed.plan.x, 0, bed.plan.z, 6, {"pc_garden_plant"}), n, "no stray garden plants")
    for i, point in ipairs(points) do
        local at = TheSim:FindEntities(point.x, 0, point.z, .2, {"pc_garden_plant"})
        eq(#at, i <= n and 1 or 0, "flower count at point " .. i)
        if i <= n then
            eq(at[1].prefab, flowers.ByID[point.flower].prefab, "mixed planting order")
            eq(at[1].components.pal_garden_plant.owner, a.userid, "flower ownership")
            check(not at[1].components.pickable:Pick(b), "member cannot harvest")
            check(at[1]:IsValid(), "flower survived unauthorized pick")
        end
    end
end

local function step(pet, a)
    local job = pet.components.pal_worker.quick
    local pt = job.points[job.cursor]
    pet.Transform:SetPosition(pt.x, 0, pt.z)
    a.Physics:Teleport(pt.x, 0, pt.z - 2)
    eq(pet.components.pal_companion:GetOwnerPlayer(), a, "bound garden owner")
    local before, paid = job.cursor, 0
    local function confirm(_, event)
        if event.id == "impact" and event.clip == "dig" and pet.AnimState:GetCurrentAnimationFrame() == event.frame then
            paid = paid + 1
        end
    end
    pet:ListenForEvent("pal_motion_cue",confirm)
    local ok = garden.Step(pet, .5)
    check(ok, "plant one point: " .. tostring(pet.components.pal_worker.status_text))
    eq(job.cursor, before, "no spend at windup")
    for _ = 1, 60 do
        if pet.sg.currentstate.name ~= "work" then break end
        wait(.1)
    end
    pet:RemoveEventCallback("pal_motion_cue",confirm)
    eq(paid, 1, "one committed planting contact")
    eq(job.cursor, before+1, "one point after recovery")
end

local function prepare(a, b, base, spawn)
    -- These deliberately asymmetric progress fixtures come AFTER the
    -- separate zero-kill industry assertion, not before it.
    check(loop.RecordBossKill("deerclops", a.userid, {}), "owner progress fixture")
    for _ = 1, 2 do check(loop.RecordBossKill("bearger", b.userid, {}), "member progress fixture") end
    local record = require("palcraft/record")
    check(loop.RememberCompanion(record.New("rabbit", b.userid)), "member collection fixture")
    local def = require("palcraft/species").Get("butterfly")
    local data = check(record.New("butterfly", a.userid), "butterfly record")
    data.level, data.xp = 20, require("palcraft/pal_growth").XpThresholds[20]
    data.stage, data.form = "evolved", def.forms[1].id
    data.skills = {"flower_sow", "flower_maintain", "flower_design"}
    data.learned_skills = {"flower_sow", "flower_maintain", "flower_design"}
    local pet = spawn(def.prefab, 2, 1)
    pet:StopBrain()
    check(pet.components.pal_companion:ApplyRecord(data), "evolved garden butterfly")
    pet.components.pal_companion:RefreshOwner()
    check(skills.LearnFromBook(pet, "pc_skillbook_pollen_mist"), "adventure book")
    local saved = preset(pet)
    local known = pet.components.pal_genetics.career.garden.known
    local center = base.inst:GetPosition()
    local plan = {kind="free", flower=known[1], mix=known[2], save=true,
        path={{x=0,z=0},{x=2,z=0},{x=4,z=0}}}
    local clear
    for _, z in ipairs({-9,9,-12,12}) do
        plan.x, plan.z = center.x-2, center.z+z
        clear = true
        for _, pt in ipairs(layout.Points(layout.Clean(plan))) do
            if not garden.OpenPoint(pt, pet, a.userid) then clear = false break end
        end
        if clear then break end
    end
    check(clear, "no clear garden position")
    for _, name in ipairs({"seeds","petals"}) do
        local item = spawn(name, 0, 0)
        item.components.stackable:SetStackSize(5)
        check(a.components.inventory:GiveItem(item), "garden materials " .. name)
    end
    a.Physics:Teleport(plan.x, 0, plan.z - 2)
    pet.Transform:SetPosition(plan.x, 0, plan.z)
    check(garden.Start(a, pet, plan), "start mixed layout")
    step(pet, a)
    inspect(pet, a, b, 1)
    verifyProgress(a, b)
    -- Interrupt after a single committed point. The order belongs to the
    -- player; the animal is stationed in the world until the owner returns.
    check(pet.components.pal_worker:SetFollowOnly(false, base.inst), "station after interruption")
    check(pet.components.pal_worker:SetStandby(true), "standby for restart")
    local profiles = {owner=a:GetSaveRecord(), member=b:GetSaveRecord(), expected=saved}
    eq(profiles.owner.data.pal_garden.bed.cursor, 2, "serialized cursor")
    eq(profiles.member.data.pal_garden and profiles.member.data.pal_garden.bed, nil, "no foreign order")
    eq(profiles.owner.data.pc_boss_progress.bosses.deerclops.count, 1, "serialized owner progress")
    eq(profiles.member.data.pc_boss_progress.bosses.bearger.count, 2, "serialized member progress")
    ioResult(function(done) TheSim:SetPersistentString(key, DataDumper(profiles, nil, true), false, done) end)
    print("SOAK_GARDEN: saved cursor=2/3 spent=1 preset=" .. saved.camp .. " reserve=" .. saved.adventure)
end

local function resume()
    local serialized = ioResult(function(done)
        TheSim:GetPersistentString(key, function(ok, value) done(ok and value) end)
    end)
    local ok, profiles = RunInSandbox(check(serialized, "read native test records"))
    check(ok and profiles and profiles.expected, "decode test records")
    local expected = profiles.expected
    local personal = TheWorld.components.pal_society.boss_personal
    local function counts(table)
        local d, b = table and table.deerclops, table and table.bearger
        return (d and d.count or 0) .. "/" .. (b and b.count or 0)
    end
    print("SOAK_PROGRESS: world owner=" .. counts(personal.local_soak_owner)
        .. " member=" .. counts(personal.local_soak_member) .. " empty=" .. counts(personal[""]))
    local pet = check(require("palcraft/registry").Pal(expected.id), "world butterfly by stable id")
    pet.entity:SetCanSleep(false)
    pet:StopBrain()
    check(pet.components.pal_worker.base, "interrupted butterfly still stationed")
    local function restore(name)
        local player = check(SpawnSaveRecord(profiles[name]), "restore " .. name)
        print("SOAK_PROGRESS: " .. name .. " initial_identity="
            .. (player.userid == nil and "nil" or player.userid == "" and "empty" or "assigned")
            .. " raw=" .. counts(profiles[name].data.pc_boss_progress.bosses)
            .. " restored=" .. counts(player.pal_boss_progress)
            .. " initial_cache=" .. counts(personal[player.userid]))
        eq(personal[""], nil, "no shared empty-user cache")
        eq(counts(player.pal_boss_progress), counts(profiles[name].data.pc_boss_progress.bosses),
            "no foreign progress before binding")
        player.userid = "local_soak_" .. name
        return player
    end
    local b, a = restore("member"), restore("owner")
    wait(.2)
    pet.components.pal_companion:RefreshOwner()
    eq(pet.components.pal_companion:GetOwnerPlayer(), a, "reconnected owner entity")
    for k, value in pairs(preset(pet)) do eq(value, expected[k], "restored " .. k) end
    verifyProgress(a, b)
    inspect(pet, a, b, 1)
    b.Physics:Teleport(a.Transform:GetWorldPosition())
    check(not garden.Start(b, pet, {kind="resume"}), "member cannot resume owner's order")
    check(garden.Start(a, pet, {kind="resume"}), "resume original order")
    check(garden.Start(a, pet, {kind="resume"}), "reissue before second point")
    step(pet, a)
    inspect(pet, a, b, 2)
    check(garden.Start(a, pet, {kind="resume"}), "resume third point")
    step(pet, a)
    inspect(pet, a, b, 3)
    check(not garden.Step(pet, 3), "completed order closes")
    check(not garden.Start(a, pet, {kind="resume"}), "cannot repeat paid points")
    inspect(pet, a, b, 3)
    verifyProgress(a, b)
    print("SOAK_GARDEN: restored presets, flower book, cursor=4 plants=3 spent=3; private progress and replay checks passed")
end

return function(assertion, equal, pause)
    check, eq, wait = assertion, equal, pause
    return {prepare=prepare, resume=resume}
end
