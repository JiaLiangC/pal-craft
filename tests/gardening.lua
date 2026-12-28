local H, S = require("harness"), require("support")
local flowers = require("palcraft/flowers")
local garden = require("palcraft/gardening")
local layout = require("palcraft/garden_layout")
local record = require("palcraft/record")
local items = require("palcraft/items")
local quick = require("palcraft/quick")

local function list(data) return table.concat(data.career.garden.known, ",") end

H.test("Garden: individual v4 catalogues replay deterministically, reject invalid species and unlock once", function()
    local legacy = S.data("A", "butterfly")
    local original = list(legacy)
    legacy.career.garden = nil
    local clean = assert(record.Validate(legacy))
    H.equal(list(clean), original)
    clean.owner = "B"
    H.equal(list(record.Validate(clean)), original)
    H.equal(#clean.career.garden.known, 3)
    H.equal(flowers.Knows(clean.career.garden, "wild"), true)
    local older = S.data("A", "butterfly", 5)
    older.id, older.career.garden = clean.id, S.copy(clean.career.garden)
    local adult = record.Validate(older)
    H.equal(#adult.career.garden.known, 4)
    H.equal(list(record.Validate(older)), list(adult))
    H.equal(list(record.Validate(adult)), list(adult))
    H.equal(list(adult):sub(1, #original), original)
    local bad = S.copy(clean)
    bad.career.garden.known[2] = bad.career.garden.known[1]
    H.equal(record.Validate(bad), nil)
    bad.career.garden.known[2] = "wild"
    H.equal(record.Validate(bad), nil)
    bad.career.garden = adult.career.garden
    H.equal(record.Validate(bad), nil)
    bad = S.data("A", "moonmoth")
    bad.career.garden = clean.career.garden
    H.equal(record.Validate(bad), nil)
    local pool = {}
    for i = 1, 1000 do
        local c = {}
        assert(flowers.Normalize({ id = "test_" .. i, species = "butterfly", level = 5 }, c))
        assert(flowers.Clean(c.garden))
        for _, id in ipairs(c.garden.known) do pool[id] = true end
    end
    H.equal(#flowers.Pool, 18)
    for _, flower in ipairs(flowers.Pool) do H.equal(pool[flower.id], true) end
end)

H.test("Garden: breeding locks three varieties alongside inherited skill and selected traits", function()
    local p = S.player()
    S.base(p, 3)
    local inst = S.entity("pc_flesh_nursery")
    inst:AddComponent("container")
    local container = inst.components.container
    container:WidgetSetup(inst.prefab)
    inst:AddComponent("pal_nursery")
    local nursery = inst.components.pal_nursery
    nursery.owner = p.userid
    local a, b = S.data(p.userid, "butterfly", 5), S.data(p.userid, "butterfly", 12)
    assert(require("palcraft/pal_skills").Learn(a, "fragrant_company"))
    b.abilities = { "frugal" }
    container:GiveItem(S.sphere(nil, nil, a), 1)
    container:GiveItem(S.sphere(nil, nil, b), 2)
    container:GiveItem(S.item("royal_jelly"), 3)
    H.equal(nursery:Begin(p), true)
    local child = nursery.offspring
    H.equal(#child.career.garden.known, 3)
    H.equal(#child.abilities, 2)
    H.equal(child.learned_skills[2], "fragrant_company")
    local inherited = 0
    for _, id in ipairs(child.career.garden.known) do
        if flowers.Knows(a.career.garden, id) or flowers.Knows(b.career.garden, id) then inherited = inherited + 1 end
    end
    H.equal(inherited >= 2, true)
    local replacement = require("components/pal_nursery")(inst)
    replacement:OnLoad(nursery:OnSave())
    H.equal(list(replacement.offspring), list(child))
    H.equal(list(TheWorld.components.pal_society.breeding_locks[nursery.id].offspring), list(child))
    replacement:Finish()
    H.equal(list(container:GetItemInSlot(5).components.pal_capture.record), list(child))
end)

H.test("Garden: visible butterfly width is calibrated independently of growth, shiny and moonmoths", function()
    local appearance = require("palcraft/appearance")
    local b = S.pet("butterfly", S.player())
    local sprite
    b.AnimState.SetScale = function(_, x, y) H.near(x, y) sprite = x end
    for _, row in ipairs({ { "stage1", false, 75, 3 }, { "morphed", false, 75, 3 },
        { "stage1", true, 76, 3 }, { "evolved", false, 74.5, 3.5 }, { "ascended", true, 74.5, 3.5 } }) do
        appearance.Apply(b, { stage = row[1], shiny = row[2] })
        H.near(b.scale, appearance.Scales[row[1]])
        H.near(b.scale * sprite * row[3] / 122, row[4])
    end
    appearance.Apply(b, { stage = "evolved", everstone = true, shiny = true, scale = .72 })
    H.near(b.scale, .72)
    H.near(b.scale * sprite * 76 / 122, 3)
    appearance.Apply(b, { stage = "cub" })
    H.near(sprite, 1)
    H.near(b.scale, .72)
    local moth = S.pet("moonmoth")
    moth.AnimState.SetScale = function() error("moonmoths must not receive butterfly sizing") end
    appearance.Apply(moth, { stage = "morphed" })
end)

H.test("Garden: mixed insect offspring filter attack-only traits without rewriting parents or locked eggs", function()
    local function begin(left, right, advanced, roll, species)
        local p = S.player()
        S.base(p, 3)
        local inst = S.entity("pc_flesh_nursery")
        inst:AddComponent("container")
        local box = inst.components.container
        box:WidgetSetup(inst.prefab)
        inst:AddComponent("pal_nursery")
        local nursery = inst.components.pal_nursery
        nursery.owner = p.userid
        local a, b = S.data(p.userid, species or "moonmoth"), S.data(p.userid, "butterfly")
        a.abilities, b.abilities = left, right
        box:GiveItem(S.sphere(nil, nil, a), 1)
        box:GiveItem(S.sphere(nil, nil, b), 2)
        box:GiveItem(S.item(advanced and "royal_jelly" or "honey", advanced and 1 or 3), 3)
        nursery.selection[1] = { id = a.id, ability = left[1] }
        S.roll(roll, function() nursery:Begin(p) end)
        H.equal(box:GetItemInSlot(2).components.pal_capture.record.abilities[1], right[1])
        return nursery
    end
    local n = begin({ "tough_claws", "glutton" }, { "sturdy" }, true, .9)
    H.equal(n.offspring.species, "butterfly")
    H.equal(table.concat(n.offspring.abilities, ","), "glutton,sturdy")
    S.reset()
    n = begin({ "tough_claws" }, { "frugal" }, false, .9)
    H.equal(n.offspring.abilities[1], "frugal")
    S.reset()
    n = begin({ "tough_claws" }, { "frugal", "glutton" }, true, .9)
    H.equal(table.concat(n.offspring.abilities, ","), "frugal,glutton")
    S.reset()
    n = begin({ "planar_bond" }, { "tough_claws" }, false, .9)
    H.equal(n.offspring.abilities[1], "swift_foot")
    local locked = n:OnSave()
    locked.offspring.abilities = { "tough_claws" }
    n:OnLoad(locked)
    H.equal(record.Validate(n.offspring).abilities[1], "tough_claws")
    S.reset()
    n = begin({ "tough_claws" }, { "frugal" }, false, .1)
    H.equal(n.offspring.species, "moonmoth")
    H.equal(n.offspring.abilities[1], "tough_claws")
    S.reset()
    n = begin({ "tough_claws" }, { "frugal" }, true, .9, "bee")
    H.equal(n.offspring, nil)
end)

local function installPlants()
    local definitions, original = {}, CreateEntity
    for _, def in ipairs({ dofile("scripts/prefabs/pc_garden_flowers.lua") }) do definitions[def.name] = def end
    CreateEntity = function()
        local inst = original()
        inst.Transform.SetTwoFaced = function() end
        return inst
    end
    SpawnPrefab = function(id)
        if definitions[id] then
            local inst = definitions[id].fn()
            inst.prefab = id
            return inst
        elseif id == "planted_flower" then
            local inst = CreateEntity()
            inst.prefab = "flower"
            inst:AddTag("flower")
            inst:AddComponent("pickable")
            inst.components.pickable:SetUp("petals")
            inst.components.pickable.remove_when_picked = true
            inst.components.pickable.onpickedfn = function(_, picker) picker.components.sanity:DoDelta(5) end
            return inst
        end
        return S.spawn(id)
    end
end
local function setup(level, materials)
    installPlants()
    local p = S.player()
    local b = S.pet("butterfly", p, level)
    if materials and materials > 0 then
        p.components.inventory:GiveItem(S.item("seeds", materials))
        p.components.inventory:GiveItem(S.item("petals", materials))
    end
    return p, b, b.components.pal_genetics
end
local function plants()
    return TheSim:FindEntities(0, 0, 0, 40, { "pc_garden_plant" })
end
local function advance(b)
    local job = b.components.pal_worker.quick
    local point = job and job.points[job.cursor]
    if point then b.Transform:SetPosition(point.x, 0, point.z) end
    S.advance(3)
    return quick.Step(b, 3)
end

H.test("Garden: both availability and planting ignore cursor and overflow, including during maintenance", function()
    local p,b=setup(20,0)
    local inv=p.components.inventory
    inv:GiveItem(S.item("petals",2))
    inv.activeitem=S.item("seeds",3)
    inv.activeitem.components.inventoryitem.owner=p
    inv.overflow={slots={S.item("seeds",5)}}
    local req={kind="single",flower="wild",x=2,z=0}
    H.equal(garden.Snapshot(p,b).supplies,0)
    H.equal(garden.Start(p,b,req),false)
    inv:GiveItem(S.item("seeds",1))
    H.equal(garden.Snapshot(p,b).supplies,1)
    assert(garden.Start(p,b,req))
    advance(b)
    H.equal(#plants(),1)
    plants()[1]:Remove()
    assert(garden.Start(p,b,{kind="maintain"}))
    advance(b)
    H.equal(#plants(),0)
    H.equal(inv.activeitem.components.stackable:StackSize(),3)
    H.equal(inv.overflow.slots[1].components.stackable:StackSize(),5)
    inv:GiveItem(S.item("seeds",1))
    advance(b)
    H.equal(#plants(),1)
    H.equal(inv.activeitem.components.stackable:StackSize(),3)
end)

H.test("Garden: automatic assignment stores no bogus duty name and preserves career history", function()
    local p,b=setup(12,0)
    local _,base=S.base(p,3)
    local career=b.components.pal_career
    local plan=require("palcraft/work_plan")
    career:Log("assigned","garden")
    local id=career.profile.id
    plan.Apply(base,p,b,plan.Encode("auto",{},nil,nil))
    H.equal(b.components.pal_worker.plan.role,"auto")
    H.equal(career.profile.duty_role,nil)
    local saved=assert(career:OnSave())
    H.equal(saved.id,id)
    H.equal(saved.duty_mode,"auto")
    saved.duty_role="auto"
    career:OnLoad(saved)
    H.equal(career:OnSave().id,id)
    H.equal(career:OnSave().duty_role,nil)
    saved.duty_mode="only"
    H.equal(require("palcraft/career_data").Clean(saved),nil)
end)

H.test("Garden: all eighteen original flowers are live prefabs; only common and fine flowers feed bees", function()
    installPlants()
    for _, f in ipairs(flowers.Pool) do
        local plant = SpawnPrefab(f.prefab)
        H.equal(plant.bank, f.prefab)
        H.equal(plant.build, f.prefab)
        H.equal(plant.animation, "idle")
        H.equal(plant:HasTag("flower") == true, f.tier <= 2)
        H.equal(plant.components.pickable.product, "petals")
        H.equal(plant.components.pickable.remove_when_picked, true)
        H.equal(plant.Light ~= nil, f.tier >= 3)
        if f.tier >= 3 then H.equal(plant.lit, false) end
        if f.tier == 4 then
            TheNet.IsDedicated = function() return false end
            TheWorld.state.isday = false
            plant.worldwatch.isday()
            plant:PushEvent("pc_flower_glow_dirty")
            H.equal(plant.lit, true)
            H.near(plant.light_override, .22)
            plant:OnEntitySleep()
            H.equal(plant.lit, false) H.equal(plant.light_override, 0)
            TheNet.IsDedicated = function() return true end
        end
    end
end)

H.test("Garden: starting a field order keeps the checked camp preset even with a different adventure build", function()
    local p, b = setup(20, 2)
    local skills = require("palcraft/pal_skills")
    assert(skills.Learn(b, "pollen_mist"))
    assert(skills.SetPreset(b, "adventure"))
    H.equal(skills.IsEquipped(b, "pollen_mist"), true)
    H.equal(skills.IsEquipped(b, "flower_design"), false)
    local plan = { kind = "ring", x = 0, z = 0, flower = "wild", radius = 2 }
    H.equal(garden.Start(p, b, plan), false)
    assert(skills.SetPreset(b, "camp"))
    H.equal(skills.IsEquipped(b, "flower_design"), true)
    H.equal(garden.Start(p, b, plan), true)
    H.equal(skills.ActivePreset(b), "camp")
    H.equal(advance(b), true)
    H.equal(#plants(), 1)
    H.equal(items.Count(p.components.inventory, "seeds"), 1)
    H.equal(p.components.pal_garden.bed.cursor, 2)
    assert(skills.SetPreset(b, "adventure"))
    H.equal(skills.IsEquipped(b, "pollen_mist"), true)
    H.equal(advance(b), false)
    H.equal(items.Count(p.components.inventory, "seeds"), 1)
end)

H.test("Garden: one vanilla flower without sow skill, exact costs, owner-only harvest and no sanity", function()
    local p, b, genes = setup(1, 2)
    local skills = require("palcraft/pal_skills")
    assert(skills.Learn(b, "fragrant_company"))
    assert(skills.EquipSkill(b, 1, "fragrant_company"))
    local request = { kind = "single", flower = "wild", x = 4, z = 0 }
    H.equal(garden.Start(p, b, request), true)
    quick.Step(b, .5)
    H.equal(#plants(), 0)
    H.equal(b.components.locomotor.destination.x, 4)
    H.equal(advance(b), true)
    H.equal(#plants(), 1)
    H.equal(items.Count(p.components.inventory, "seeds"), 1)
    H.equal(items.Count(p.components.inventory, "petals"), 1)
    H.equal(genes.career.garden.used, 1)
    H.equal(garden.Start(p, b, request), false)
    H.equal(garden.Start(p, b, { kind = "resume" }), false)
    local plant = plants()[1]
    H.equal(plant.prefab, "flower")
    local eligible = require("palcraft/pal_alife_policies").FarmTarget
    for _, kind in ipairs({ "gather", "harvest", "tend", "plant", "water" }) do
        H.equal(eligible(plant, kind), false)
    end
    H.equal(eligible(plant, "extinguish"), true)
    H.equal(eligible(S.entity("flower"), "gather"), true)
    local picker = S.pet("rabbit", p)
    local worker = picker.components.pal_worker
    worker.job = { kind = "gather", target = plant, field = true }
    H.equal(worker:Complete(), false)
    H.equal(plant:IsValid(), true)
    H.equal(picker.components.pal_genetics.growth.xp, 0)
    H.equal(items.Count(picker.components.inventory, "petals"), 0)
    picker:Remove()
    local saved = plant.components.pal_garden_plant:OnSave()
    H.equal(saved.add_component_if_missing, true)
    plant:Remove()
    local restored = SpawnPrefab("planted_flower")
    restored.components.pickable.OnLoad = function() restored:AddTag("pickable") end
    restored:AddTag("pickable")
    restored:AddComponent("pal_garden_plant")
    restored.components.pal_garden_plant:OnLoad(saved)
    restored.components.pickable:OnLoad({})
    H.equal(restored:HasTag("pickable") == true, false)
    restored:AddTag("pickable")
    restored.components.pal_garden_plant:LoadPostPass()
    H.equal(restored:HasTag("pickable") == true, false)
    H.equal(restored:HasTag("noquickpick"), true)
    H.equal(restored:HasTag("flower"), true)
    local env, available = require("t12").environment(), {}
    local picked, old = {}, ACTIONS
    ACTIONS = { PICK = picked }
    for _, action in ipairs(env.componentactions) do
        if action.kind == "SCENE" and action.name == "pal_garden_plant" then
            action.fn(restored, p, available, true)
            H.equal(#available, 0)
            action.fn(restored, p, available, false)
        end
    end
    ACTIONS = old
    H.equal(available[1], picked)
    H.equal(restored.components.pickable:Pick(S.player("visitor")), false)
    H.equal(restored.components.pickable:Pick(b), false)
    H.equal(restored.components.pickable:Pick(p), true)
    H.equal(items.Count(p.components.inventory, "petals"), 2)
    H.equal(p.components.sanity.current, 100)
    request.kind = "scatter"
    H.equal(garden.Start(p, b, request), false)
end)

H.test("Garden: a reversal on spawn failure, owner, range, unknown, movement and permission checks", function()
    local p, b, genes = setup(12, 2)
    local req = { kind = "single", flower = "wild", x = 0, z = 0 }
    local visitor = S.player("visitor")
    H.equal(garden.Start(visitor, b, req), false)
    req.x = 0/0
    H.equal(garden.Start(p, b, req), false)
    req.x = 25
    H.equal(garden.Start(p, b, req), false)
    req.x, req.flower = 0, "unknown"
    H.equal(garden.Start(p, b, req), false)
    req.flower, req.kind = "wild", "hive"
    H.equal(garden.Start(p, b, req), false)
    S.entity("beebox")
    H.equal(garden.Start(p, b, req), true)
    req.kind = "single"
    H.equal(garden.Start(p, b, req), true)
    local spawn = SpawnPrefab
    SpawnPrefab = function() return nil end
    H.equal(advance(b), false)
    SpawnPrefab = spawn
    H.equal(items.Count(p.components.inventory, "petals"), 2)
    H.equal(items.Count(p.components.inventory, "seeds"), 2)
    H.equal(genes.career.garden.used, 0)
    H.equal(garden.Start(p, b, { kind = "resume" }), true)
    TheWorld.state.isnight = true
    advance(b)
    H.equal(#plants(), 0)
    TheWorld.state.isnight = false
    local _, base = S.base(visitor)
    advance(b)
    H.equal(#plants(), 0)
    H.equal(garden.Start(p, b, req), false)
    base:SetMember(p.userid, true)
    H.equal(garden.Start(p, b, req), true)
    TheWorld.Map.CanPlantAtPoint = function() return false end
    advance(b)
    H.equal(#plants(), 0)
    H.equal(items.Count(p.components.inventory, "seeds"), 2)
    TheWorld.Map.CanPlantAtPoint = nil
    TheWorld.Map.IsDeployPointClear = function() return false end
    H.equal(garden.Start(p, b, req), false)
    TheWorld.Map.IsDeployPointClear = nil
    for _ = 1, garden.DENSITY do S.entity("flower", 3, 0):AddTag("flower") end
    H.equal(garden.Start(p, b, req), false)
end)

H.test("Garden: payment re-entry cannot plant or charge the same point twice", function()
    local p, b, genes = setup(5, 2)
    assert(garden.Start(p, b, { kind = "single", flower = "wild", x = 2, z = 0 }))
    local nested = false
    p.components.inventory:GetItemInSlot(1):ListenForEvent("stacksizechange", function()
        if not nested then
            nested = true
            garden.Step(b, 3)
        end
    end)
    advance(b)
    H.equal(nested, true)
    H.equal(#plants(), 1)
    H.equal(garden.Snapshot(p, b).supplies, 1)
    H.equal(genes.career.garden.used, 1)
    H.equal(p.components.pal_garden.bed.cursor, 2)
end)

H.test("Garden: a changed order, newly occupied point or revoked permission refunds both materials", function()
    for _, change in ipairs({ "handoff", "occupied", "revoked", "quota", "danger" }) do
        S.reset()
        local p, b, genes = setup(5, 1)
        local _, base = S.base(S.player("other"), 3)
        base:SetMember(p.userid, true)
        assert(garden.Start(p, b, { kind = "single", flower = "wild", x = 2, z = 0 }))
        local book, changed, enemy = p.components.pal_garden, false
        p:ListenForEvent("itemlose", function()
            if changed then return end
            changed = true
            if change == "handoff" then
                book.job = {}
                b.components.pal_worker.quick = book.job
            elseif change == "occupied" then S.entity("flower", 2, 0):AddTag("flower")
            elseif change == "revoked" then base:SetMember(p.userid, false)
            elseif change == "quota" then genes.career.garden.used = flowers.DAILY
            else
                enemy = S.entity("hound", 2, 0)
                enemy:AddComponent("health")
                enemy:AddTag("_combat")
                enemy:AddTag("hostile")
            end
        end)
        advance(b)
        H.equal(changed, true)
        H.equal(#plants(), 0)
        H.equal(book.bed.cursor, 1)
        H.equal(genes.career.garden.used, change == "quota" and flowers.DAILY or 0)
        H.equal(items.Count(p.components.inventory, "seeds"), 1)
        H.equal(items.Count(p.components.inventory, "petals"), 1)
        if change == "handoff" then H.equal(b.components.pal_worker.quick, book.job) end
        if enemy then
            enemy:Remove()
            advance(b)
            H.equal(#plants(), 1)
            H.equal(book.bed.cursor, 2)
        end
    end
end)

H.test("Garden: a transferred payment during flower creation is not taken back or counted", function()
    local p, b, genes = setup(5, 1)
    local seed = p.components.inventory:GetItemInSlot(1)
    local other = S.player("visitor")
    assert(garden.Start(p, b, { kind = "single", flower = "wild", x = 2, z = 0 }))
    local spawn = SpawnPrefab
    SpawnPrefab = function(id)
        if id == "planted_flower" then assert(other.components.inventory:GiveItem(seed)) end
        return spawn(id)
    end
    advance(b)
    SpawnPrefab = spawn
    H.equal(other.components.inventory:GetItemInSlot(1), seed)
    H.equal(seed:IsValid(), true)
    H.equal(items.Count(p.components.inventory, "petals"), 1)
    H.equal(genes.career.garden.used, 0)
    H.equal(#plants(), 0)
end)

H.test("Garden: secure mixed drawing, save, interrupt, resume, protect occupied slots and maintain original", function()
    local p, b, genes = setup(20, 5)
    local a, c = genes.career.garden.known[1], genes.career.garden.known[2]
    local plan = { kind = "free", x = 0, z = 0, flower = a, mix = c, save = true,
        path = { { x = 0, z = 0 }, { x = 2, z = 0 }, { x = 4, z = 0 } } }
    H.equal(garden.Start(p, b, plan), true)
    advance(b)
    H.equal(plants()[1].prefab, flowers.ByID[a].prefab)
    H.equal(require("palcraft/pal_alife_policies").FarmTarget(plants()[1], "gather"), false)
    local saved = p.components.pal_garden:OnSave()
    H.equal(saved.bed.cursor, 2)
    H.equal(saved.template.mix, c)
    b.components.pal_worker:SetFollowOnly(true)
    p:AddComponent("pal_garden")
    p.components.pal_garden:OnLoad(saved)
    local other = S.pet("butterfly", p, 20)
    local known = {}
    for _, f in ipairs(flowers.Pool) do if f.id ~= a and #known < 4 then known[#known + 1] = f.id end end
    other.components.pal_genetics.career.garden.known = known
    local ok, why = garden.Start(p, other, { kind = "resume" })
    H.equal(ok, false)
    H.equal(why:find(flowers.ByID[a].name, 1, true) ~= nil, true)
    other.components.pal_worker:SetStandby(true)
    H.equal(garden.Start(p, b, { kind = "resume", x = 22, z = 22 }), true)
    advance(b)
    local existing = S.entity("flower", 4, 0)
    existing:AddTag("flower")
    advance(b)
    H.equal(#plants(), 2)
    H.equal(p.components.pal_garden.bed.cursor, 4)
    local snapshot = garden.Snapshot(p, b)
    H.equal(snapshot.planted, 2)
    H.equal(snapshot.count, 3)
    H.equal(snapshot.cursor, 4)
    H.equal(items.Count(p.components.inventory, "seeds"), 3)
    for _, plant in ipairs(plants()) do if plant.x == 2 then plant:Remove() end end
    H.equal(#plants(), 1)
    H.equal(garden.Snapshot(p, b).planted, 1)
    H.equal(garden.Start(p, b, { kind = "maintain", flower = "wild", x = 12, z = 13 }), true)
    for _ = 1, 3 do advance(b) end
    H.equal(#plants(), 2)
    H.equal(existing:IsValid(), true)
    for _, plant in ipairs(plants()) do
        H.equal(plant.prefab, flowers.ByID[plant.x == 0 and a or c].prefab)
    end
    H.equal(genes.career.garden.used, 3)
    H.equal(garden.Snapshot(p, b).planted, 2)
    H.equal(items.Count(p.components.inventory, "seeds"), 2)
    H.equal(record.FromInst(b).career.garden.used, 3)
    local savedAgain = p.components.pal_garden:OnSave()
    savedAgain.bed.shard = "foreign"
    p.components.pal_garden:OnLoad(savedAgain)
    H.equal(garden.Start(p, b, { kind = "maintain" }), false)
    H.equal(p.components.pal_garden.template.flower, a)
end)

H.test("Garden: retry transient blockers, skip permanent ones, count only matching living owned blooms", function()
    local p, b = setup(20, 4)
    local plan = { kind = "free", x = 0, z = 0, flower = "wild",
        path = { { x = 0, z = 0 }, { x = 2, z = 0 } } }
    assert(garden.Start(p, b, plan))
    local blocker = S.entity("deer", 0, 0)
    blocker:AddTag("animal")
    local blocked = true
    TheWorld.Map.IsDeployPointClear = function() return not blocked end
    advance(b)
    H.equal(garden.Snapshot(p, b).cursor, 1)
    H.equal(items.Count(p.components.inventory, "seeds"), 4)
    blocked = false
    advance(b)
    local flower = assert(plants()[1])
    H.equal(garden.Snapshot(p, b).planted, 1)
    flower.components.pal_garden_plant.owner = "other"
    H.equal(garden.Snapshot(p, b).planted, 0)
    flower.components.pal_garden_plant.owner = p.userid
    flower.prefab = flowers.Pool[1].prefab
    H.equal(garden.Snapshot(p, b).planted, 0)
    flower.prefab = "flower"
    blocker.Transform:SetPosition(2, 0, 0)
    blocked = true
    advance(b)
    advance(b)
    local s = garden.Snapshot(p, b)
    H.equal(s.cursor, 3)
    H.equal(s.planted, 1)
    H.equal(s.supplies, 3)
    H.equal(advance(b), false)
    H.equal(garden.Start(p, b, { kind = "resume" }), false)
    blocked = false
    assert(garden.Start(p, b, { kind = "maintain" }))
    advance(b)
    advance(b)
    H.equal(garden.Snapshot(p, b).planted, 2)
    H.equal(items.Count(p.components.inventory, "seeds"), 2)
    H.equal(items.Count(p.components.inventory, "petals"), 2)
    TheWorld.Map.IsDeployPointClear = nil
end)

H.test("Garden: limits, supply refill, danger, recovery and daily reset never duplicate a point", function()
    local p, b, genes = setup(5, 1)
    local req = { kind = "scatter", x = 0, z = 0, flower = "wild", radius = 2 }
    H.equal(garden.Start(p, b, req), true)
    local hostile = S.entity("hound", 0, 0)
    hostile:AddComponent("health")
    hostile:AddTag("_combat")
    hostile:AddTag("hostile")
    advance(b)
    H.equal(#plants(), 0)
    H.equal(b.components.combat.target, nil)
    hostile:Remove()
    advance(b)
    H.equal(#plants(), 1)
    advance(b)
    H.equal(#plants(), 1)
    H.equal(p.components.pal_garden.bed.cursor, 2)
    p.components.inventory:GiveItem(S.item("seeds", 4))
    p.components.inventory:GiveItem(S.item("petals", 4))
    genes.career.garden.used = flowers.DAILY - 1
    advance(b)
    H.equal(#plants(), 2)
    H.equal(record.FromInst(b).career.garden.used, flowers.DAILY)
    advance(b)
    H.equal(#plants(), 2)
    H.equal(items.Count(p.components.inventory, "seeds"), 3)
    TheWorld.state.cycles = 1
    advance(b)
    H.equal(#plants(), 3)
    H.equal(genes.career.garden.used, 1)
    H.equal(genes.career.garden.day, 1)
    TheWorld.state.cycles = 0
    advance(b)
    H.equal(genes.career.garden.used, 2)
    H.equal(genes.career.garden.day, 1)
end)

H.test("Garden: deterministic bounded templates reject malformed drawings and early evolution", function()
    local p, b = setup(12, 12)
    for _, shape in ipairs(layout.Shapes) do
        for _, radius in ipairs({ 2, 4, 6, 8 }) do
            local plan = { kind = shape.id, x = 1, z = 2, radius = radius, flower = "wild", rotation = 3 }
            if shape.id == "free" then plan.path = { { x = 0, z = 0 }, { x = 0, z = 3 } } end
            local points = layout.Points(assert(layout.Clean(plan)))
            H.equal(#points >= 1 and #points <= layout.MAX_POINTS, true)
            for i, pt in ipairs(points) do
                for j = 1, i - 1 do
                    assert((points[j].x - pt.x)^2 + (points[j].z - pt.z)^2 >= layout.SPACING^2)
                end
            end
        end
    end
    local request = { kind = "free", x = 0, z = 0, flower = "wild", path = { { x = 0, z = 0 } } }
    H.equal(garden.Start(p, b, request), false)
    for _, p2 in ipairs({ { x = .1, z = 0 }, { x = 8, z = 8 }, { x = math.huge, z = 0 }, {}, "malformed" }) do
        request.path[2] = p2
        H.equal(layout.Clean(request), nil)
    end
    request.path[2], request.path[13] = nil, { x = 2, z = 0 }
    H.equal(layout.Clean(request), nil)
    request.path[13], request.path[3] = nil, { x = 2, z = 0 }
    H.equal(layout.Clean(request), nil)
    request.kind, request.path = "ring", nil
    request.mix = b.components.pal_genetics.career.garden.known[1]
    H.equal(garden.Start(p, b, request), false)
    request.mix = nil
    H.equal(garden.Start(p, b, request), true)
end)

H.test("Garden: radial drawer, preview-only entities, freehand undo and confirmed RPC payload", function()
    require("ui_support")()
    local p = ThePlayer
    local b = S.pet("butterfly", p, 20)
    p.components.inventory:GiveItem(S.item("seeds", 4))
    p.components.inventory:GiveItem(S.item("petals", 4))
    local handlers, payload = {}
    local env = { modname = "garden-test", AddModRPCHandler = function(_, name, fn) handlers[name] = fn end }
    local field = require("palcraft/field_order")
    field.Install(env)
    local data = quick.Snapshot(p, b)
    local ns, json = env.modname, require("json")
    local oldRPC, oldSend = MOD_RPC, SendModRPCToServer
    MOD_RPC = { [ns] = { PC_GARDEN = "PC_GARDEN" } }
    SendModRPCToServer = function(command, id, raw)
        H.equal(command, "PC_GARDEN")
        H.equal(id, data.id)
        payload = raw
    end
    local menu = require("widgets/pc_radial_menu")(data, nil, function() end)
    menu:Drawer("work", menu.command)
    for button in pairs(menu.drawer.children) do
        if button.pc_caption == "花谱 · 种花与维护" then button.onclick() end
    end
    local book = assert(TheFrontEnd.active)
    local ui = require("palcraft/forgeui")
    local fractional = ui.Button(book, "主花", 0, 0, 128.8, 40, function() end)
    ui.Style(fractional, "混色", true)
    H.equal(fractional.pc_caption, "混色")
    book.shapes.free.onclick()
    book.mix.onclick()
    book.save.onclick()
    book.preview.onclick()
    local picker = TheFrontEnd.active
    local oldKeys = { CONTROL_PRIMARY, CONTROL_SECONDARY, KEY_ENTER }
    CONTROL_PRIMARY, CONTROL_SECONDARY, KEY_ENTER = 0, 1, 13
    local x = 0
    TheInput.GetWorldPosition = function() return Vector3(x, 0, 0) end
    local function click(position)
        x = position
        picker:OnUpdate(.5)
        picker:OnControl(CONTROL_PRIMARY, true)
        picker:OnControl(CONTROL_PRIMARY, false)
    end
    click(0)
    click(2)
    click(2.1)
    H.equal(#picker.plan.path, 2)
    H.equal(picker.marks[1]:HasTag("FX"), true)
    H.equal(picker.marks[1].persists, false)
    H.equal(picker.marks[1].components.pickable, nil)
    H.equal(payload, nil)
    picker:OnControl(CONTROL_SECONDARY, false)
    H.equal(#picker.plan.path, 1)
    click(4)
    picker:OnRawKey(KEY_ENTER, false)
    picker:OnDestroy()
    for _, mark in ipairs(picker.marks) do H.equal(mark:IsValid(), false) end
    MOD_RPC, SendModRPCToServer = oldRPC, oldSend
    CONTROL_PRIMARY, CONTROL_SECONDARY, KEY_ENTER = unpack(oldKeys, 1, 3)
    local decoded = json.decode(payload)
    H.equal(decoded.kind, "free")
    H.equal(decoded.path[2].x, 4)
    H.equal(decoded.save, true)
    H.equal(decoded.mix, data.garden.garden.known[1])
    H.equal(p.components.pal_garden, nil)
    handlers.PC_GARDEN(p, data.id, "{}")
    H.equal(p.components.pal_garden, nil)
    S.advance(.5)
    handlers.PC_GARDEN(p, data.id, payload)
    H.equal(p.components.pal_garden.template.path[2].x, 4)
    local job = b.components.pal_worker.quick
    handlers.PC_GARDEN(p, data.id, payload)
    H.equal(b.components.pal_worker.quick, job)
end)

H.test("Garden: screenshot scene refuses a normal world and audits eight actual material transactions", function()
    installPlants()
    local p = S.player()
    p.Physics = { Teleport = function(_, x, y, z) p.Transform:SetPosition(x, y, z) end }
    local q = { player = p, x = 0, z = 0, entities = {}, evidence = {} }
    local cleared = false
    function q.Clear() cleared = true end
    function q.Spawn(id, x, z) return S.entity(id, x, z) end
    function q.Fill(_, prefab, amount) return p.components.inventory:GiveItem(S.item(prefab, amount)) end
    function q.Pet(id, level, _, x, z)
        local pet = S.pet(id, p, level)
        pet.Transform:SetPosition(x, 0, z)
        function pet:RestartBrain() self.restarted = true end
        return pet
    end
    function q.Track() end
    local sandbox = setmetatable({ PCShots = q, print = function() end }, { __index = _G })
    sandbox._G = sandbox
    local load = setfenv(assert(loadfile("tools/game_review_garden.lua")), sandbox)
    TheNet.IsDedicatedOfflineCluster = function() return true end
    TheNet.GetServerName = function() return "normal player world" end
    H.equal(pcall(load), false)
    H.equal(cleared, false)
    TheNet.GetServerName = function() return "PalCraftScreenshotQA" end
    load()
    q.ActionGarden()
    H.equal(q.garden.pet.restarted, true)
    H.equal(pcall(q.GardenAudit, 8), false)
    for _ = 1, 8 do advance(q.garden.pet) end
    H.equal(q.GardenAudit(8), 8)
    H.equal(q.evidence.garden_seeds, 8)
    H.equal(q.evidence.garden_petals, 8)
    p.components.inventory:GiveItem(S.item("seeds"))
    H.equal(pcall(q.GardenAudit, 8), false)
end)
