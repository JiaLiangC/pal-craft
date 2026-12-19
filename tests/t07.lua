local H, S = require("harness"), require("support")
H.test("T07: production starts strictly below its product threshold and stops at the high mark", function()
    for _, spec in ipairs({ { "log", 40, 80 }, { "rocks", 20, 50 }, { "fish", 4, 8 }, { "meatballs", 4, 10 } }) do
        S.reset()
        local key, low, high = unpack(spec)
        local p = S.player()
        local _, b = S.base(p, 3)
        local box = S.box(p, b, key == "fish" and "fish_box" or "treasurechest")
        local lot = S.item(key == "fish" and "pondfish" or key, low)
        assert(box.components.container:GiveItem(lot))
        b:Scan()
        H.equal(b:ProductRoom(key), 0)
        b.production_targets[key] = high
        H.equal(b:ProductRoom(key), 0)
        lot.components.stackable.count = low - 1
        H.equal(b:ProductRoom(key), high - low + 1)
        lot.components.stackable.count = high - 1
        H.equal(b:ProductRoom(key), 1)
        lot.components.stackable.count = high
        H.equal(b:ProductRoom(key), 0)
        lot.components.stackable.count = low
        H.equal(b:ProductRoom(key), 0)
        b.production_targets[key] = 12
        lot.components.stackable.count = 6
        H.equal(b:ProductRoom(key), 0)
        lot.components.stackable.count = 5
        H.equal(b:ProductRoom(key), 7)
        b.production_targets[key] = 0
        H.equal(b:ProductRoom(key), 0)
    end
end)

H.test("T07: fresh buffer honors reserves, fresh transit and explicit zero", function()
    local p = S.player()
    local _, b = S.base(p, 3)
    local box, meal = S.box(p, b), S.item("meatballs", 14)
    meal.components.perishable = { GetPercent = function() return .2 end }
    assert(box.components.container:GiveItem(meal))
    box.components.pal_storage_owner.reserve = 4
    b:Scan()
    H.equal(b:ProductRoom("meatballs"), 3)
    b.alife_agents.cook = { escrow = { item_id = "meatballs", count = 2 } }
    H.equal(b:ProductRoom("meatballs"), 1)
    b.production_targets.meatballs = 0
    H.equal(b:ProductRoom("meatballs"), 0)
    H.equal(box.components.pal_storage_owner.reserve, 4)
end)

H.test("T07: confirming pioneer stock refills once without replacing the default low marks", function()
    local p = S.player()
    local _, base = S.base(p, 3)
    local box = S.box(p, base)
    local meals, rocks = S.item("meatballs", 4), S.item("rocks", 20)
    assert(box.components.container:GiveItem(meals))
    assert(box.components.container:GiveItem(rocks))
    base:Scan()
    require("palcraft/logistics").ApplySupply(base, "pioneer", 3)
    H.equal(base:ProductRoom("meatballs"), 6)
    H.equal(base:ProductRoom("rocks"), 30)
    meals.components.stackable.count, rocks.components.stackable.count = 10, 50
    H.equal(base:ProductRoom("meatballs"), 0)
    H.equal(base:ProductRoom("rocks"), 0)
    meals.components.stackable.count, rocks.components.stackable.count = 4, 20
    H.equal(base:ProductRoom("meatballs"), 0)
    H.equal(base:ProductRoom("rocks"), 0)
    meals.components.stackable.count, rocks.components.stackable.count = 3, 19
    H.equal(base:ProductRoom("meatballs"), 7)
    H.equal(base:ProductRoom("rocks"), 31)
end)

H.test("T07: winter stock planning uses 160 logs, counts tagged cargo but not private supplies", function()
    local p = S.player()
    local inst, b = S.base(p, 3)
    local pet = S.pet("pigman", p)
    assert(pet.components.pal_worker:SetFollowOnly(false, inst))
    local box = S.box(p, b)
    for _ = 1, 2 do assert(box.components.container:GiveItem(S.item("log", 40))) end
    b:Scan()
    require("palcraft/logistics").ApplySupply(b, "winter", 3)
    H.equal(b:ProductRoom("log"), 80)
    local cargo = S.item("log", 3)
    assert(pet.components.inventory:GiveItem(cargo))
    H.equal(b:ProductRoom("log"), 80)
    cargo._alife_route = pet.components.pal_genetics.id
    H.equal(b:ProductRoom("log"), 77)
    b.alife_agents.other = { escrow = { item_id = "log", count = 7 } }
    H.equal(b:ProductRoom("log"), 70)
    local tree = S.entity("evergreen", 4)
    tree:AddTag("tree")
    tree.components.growable = { stage = 3 }
    local forestry = require("palcraft/forestry")
    H.equal(forestry.Allowed(b, pet, tree, 80), true)
    H.equal(forestry.Allowed(b, pet, tree, 150), false)
    b.production_targets.log = 0
    H.equal(forestry.Allowed(b, pet, tree, 0), false)
end)
H.test("T07: late stock changes cancel only camp production, not explicit field jobs or delivery", function()
    local p = S.player()
    local inst, base = S.base(p, 3)
    local pet = S.pet("rocky", p)
    local w = pet.components.pal_worker
    assert(w:SetFollowOnly(false, inst))
    local _, zone = S.station(base, "area", nil, 5, 0)
    zone.configurable = true
    local dest = S.box(p, base)
    w.plan = { area = zone.id, role = "mine", destination = require("palcraft/logistics").ID(dest) }
    local node = S.entity("rock1", 4)
    node:AddComponent("workable") node:AddComponent("lootdropper")
    node.components.workable:SetWorkAction(ACTIONS.MINE)
    node.components.workable:SetWorkLeft(1)
    node.components.workable:SetOnFinishCallback(function(e) e.components.lootdropper:SpawnLootPrefab("rocks") end)
    base:Scan()
    assert(w:Assign(base:JobFor(pet)))
    base.production_targets.rocks = 0
    H.equal(w:Complete(), false)
    H.equal(node.components.workable:GetWorkLeft(), 1)
    H.equal(w:Cargo(), nil)
    H.equal(base:JobFor(pet), nil)
    assert(w:Assign({ kind = "mine", target = node, field = true }))
    H.equal(w:Complete(), true)
    H.equal(w:Cargo().prefab, "rocks")
    assert(w:Assign(base:JobFor(pet)))
    H.equal(w.job.kind, "deliver")
    H.equal(w:Complete(), true)
    H.equal(require("palcraft/items").Count(dest.components.container, "rocks"), 1)
end)
H.test("T07: day-one scavenging uses the owner's ten-tile moving circle", function()
    local p = S.player() local pet = S.pet("pigman", p)
    H.equal(pet.components.pal_worker:StartScavenge(), true)
    H.equal(pet.components.pal_worker.scavenge, true)
    local near = S.item("log") near.x = 39
    local far = S.item("log") far.x = 41
    require("palcraft/quick").Step(pet, .5)
    H.equal(pet.components.pal_worker.job.target, near)
    H.equal(far.components.inventoryitem.owner, nil)
    H.equal(S.pet("hound", p).components.pal_worker:StartScavenge(), false)
end)
H.test("T07: six districts require real activity in addition to spatial layout", function()
    local p = S.player() local baseinst, base = S.base(p)
    local district = require("palcraft/pal_district") H.equal(#district.Districts, 6)
    local sign, zone = S.station(base, "area") zone.configurable = true
    local field = S.box(p, base, nil, 8, 0) zone.source = field.components.pal_storage_owner.id
    H.equal(district.EvaluateBase(baseinst).districts[1].active, false)
    base.activities.handoff = { anchor = sign.GUID }
    local result = district.EvaluateBase(baseinst)
    H.equal(result.districts[1].active, true) H.near(result.bonuses.loading_speed, .25)
    H.equal(base.district_seen.golden_forestry, true)
    field.x = 17 H.equal(district.EvaluateBase(baseinst).districts[1].active, false)
end)
H.test("T07: aroma kitchen, garden, recovery, logistics and forge layouts activate", function()
    local p = S.player() local baseinst, base = S.base(p)
    local cook = S.entity("cookpot") cook.components.stewer = {}
    local fridge = S.entity("icebox", 2) fridge:AddTag("fridge")
    local food = S.box(p, base, nil, 3) food.components.pal_storage_owner.filter = "food"
    local hive = S.entity("beebox", 30) hive:AddTag("beebox")
    for i = 1, 4 do S.entity("flower", 30 + i):AddTag("flower") end
    S.entity("farm_soil", 30):AddTag("soil") S.entity("farm_soil", 34):AddTag("soil")
    local spa = S.entity("pc_shadow_spa", 60) spa:AddComponent("pal_rest") spa.components.pal_rest.spa = true
    local bed = S.entity("pc_pal_bed_improved", 62) bed:AddComponent("pal_rest") bed.components.pal_rest.improved = true
    local fuel = S.box(p, base, nil, 5) fuel.components.pal_storage_owner.filter = "fuel"
    local ore = S.box(p, base, nil, 6) ore.components.pal_storage_owner.filter = "ore"
    local forge = S.entity("pc_pal_furnace", 4) forge.components.pal_furnace = {}
    base.activities = { cooked = { anchor = cook.GUID }, apiary = { anchor = hive.GUID }, healed = { anchor = spa.GUID },
        delivered = { anchor = baseinst.GUID }, smelted = { anchor = forge.GUID } }
    local rows = require("palcraft/pal_district").EvaluateBase(baseinst).districts
    for i = 2, 6 do H.equal(rows[i].active, true) end
end)
H.test("T07: classic logger duo requires a real shared handoff and catalog has twelve duos", function()
    local p = S.player() local a, b = S.pet("pigman", p), S.pet("beefalo", p)
    local loop = require("palcraft/pal_world_loop") H.equal(#loop.Duos, 12)
    H.equal(loop.TriggerDuoHandshake(a, b), false)
    a.components.pal_worker.last_activity = { kind = "handoff", site = "same", time = 0 }
    b.components.pal_worker.last_activity = { kind = "handoff", site = "same", time = 0 }
    H.equal(loop.TriggerDuoHandshake(a, b), true)
    H.equal(TheWorld.components.pal_society.duos[p.userid].golden_loggers, true)
    b.x = 90 H.equal(loop.TriggerDuoHandshake(a, b), false)
end)
H.test("T07: stray spawning requires a seen species and adoption creates a valid v4 record", function()
    local p = S.player() local inst, base = S.base(p)
    local fire = S.entity("firepit") fire:AddTag("campfire") fire.components.fueled = { IsEmpty = function() return false end }
    local loop = require("palcraft/pal_world_loop")
    S.roll(0, function() H.equal(loop.TrySpawnStray(inst, 0), false) end)
    loop.MarkSpeciesSeen(p.userid, "pigman") TheWorld.state.cycles = 1
    local stray
    S.roll(0, function() stray = loop.TrySpawnStray(inst, 1) end)
    H.equal(type(stray), "table")
    p.Transform:SetPosition(stray.Transform:GetWorldPosition())
    local food = S.item("meatballs") food:AddComponent("edible") food:AddTag("preparedfood") p.components.inventory:GiveItem(food)
    H.equal(loop.MeetStrayWish(stray, p, food), true)
    p.components.sanity.current = 0 local _, capture = S.sphere(p)
    H.equal(loop.AdoptStray(stray, p, capture.inst), true)
    H.equal(capture.record.version, 4) H.equal(capture.record.stage, "stage1") H.equal(capture.record.bond, 25)
    H.equal(p.components.sanity.current, 0) H.equal(TheWorld.components.pal_society.strays[base.id], nil)
end)

H.test("T07: tilling, occupancy and crop maturity gate dispatch and completion", function()
    local p = S.player()
    local terminal, base = S.base(p)
    local box = S.box(p, base)
    local pet = S.pet("grassgekko", p)
    local w = pet.components.pal_worker
    w.base, w.plan = terminal, {role="plant"}
    local seed = S.item("seeds", false)
    local planted, picked = 0, 0
    seed.components.farmplantable = {Plant=function(_, hole)
        planted = planted+1
        hole:Remove()
        return true
    end}
    box.components.container:GiveItem(seed)
    local soil = S.entity("farm_soil", 4)
    soil:AddTag("soil")
    base:Scan()
    H.equal(base:JobFor(pet),nil)
    S.tilled["4:0"] = true
    for _,tag in ipairs({"NOCLICK","soil_taken"}) do
        soil:AddTag(tag)
        H.equal(base:JobFor(pet),nil)
        soil:RemoveTag(tag)
    end
    local weed = S.entity("weed_forgetmelots",4.5)
    H.equal(base:JobFor(pet),nil)
    weed:Remove()
    w.job = assert(base:JobFor(pet))
    local crop = S.entity("farm_plant_carrot",4)
    crop:AddTag("farm_plant")
    H.equal(base:JobFor(pet),nil)
    H.equal(w:Complete(),false)
    H.equal(planted,0)
    crop.x = 8
    w.job = assert(base:JobFor(pet))
    H.equal(w:Complete(),true)
    H.equal(planted,1)
    local farmer = S.pet("otter",p)
    w = farmer.components.pal_worker
    w.base,w.plan = terminal,{role="harvest"}
    for _,name in ipairs({"berrybush","grass","sapling"}) do
        S.entity(name,2).components.pickable = {CanBePicked=function() return true end,
            Pick=function() error("wild harvest") end}
    end
    local ripe = true
    crop.components.pickable = {CanBePicked=function() return ripe end, Pick=function() picked=picked+1 end}
    base:Scan()
    H.equal(base:JobFor(farmer),nil)
    S.tilled["8:0"] = true
    ripe = false
    H.equal(base:JobFor(farmer),nil)
    ripe = true
    crop:AddTag("farm_plant_killjoy")
    H.equal(base:JobFor(farmer),nil)
    crop:RemoveTag("farm_plant_killjoy")
    w.job = assert(base:JobFor(farmer))
    H.equal(w.job.target,crop)
    H.equal(w:Complete(),true)
    H.equal(picked,1)
end)

H.test("T07: live fish need an authorized boat bin at dispatch and delivery", function()
    local logistics = require("palcraft/logistics")
    local p = S.player()
    local terminal, base = S.base(p)
    local pet = S.pet("otter",p)
    local worker = pet.components.pal_worker
    worker.base,worker.plan = terminal,{role="fish"}
    local pond = S.entity("pond", 3)
    pond.components.fishable = {fishleft=2}
    local ordinary = {}
    for _,name in ipairs({"treasurechest","icebox","pc_pal_supply_crate"}) do
        ordinary[#ordinary+1] = S.box(p,base,name)
    end
    base:Scan()
    H.equal(base:JobFor(pet),nil)
    H.equal(worker.status_text,"请先在船上建造并授权锡鱼宾（鱼仓）存放活鱼")
    local bin = S.box(p,base,"fish_box",4.4)
    base:Scan()
    for _,name in ipairs({"pondfish","pondeel","oceanfish_medium_1_inv","wobster_sheller_land","wobster_moonglass_land"}) do
        local fish = S.item(name,false)
        H.equal(logistics.IsLiveFish(name),true)
        for _,box in ipairs(ordinary) do H.equal(logistics.Accepts(base,box,fish),false) end
        H.equal(base:StorageFor(fish,pet),bin)
        fish:Remove()
    end
    for _,name in ipairs({"log","meatballs"}) do H.equal(logistics.Accepts(base,bin,S.item(name)),false) end
    bin.components.pal_storage_owner.auto = false
    H.equal(base:JobFor(pet),nil)
    H.equal(worker.status_text,logistics.FISH_UNAUTHORIZED)
    bin.components.pal_storage_owner.auto = true
    bin.components.pal_storage_owner.filter = "wood"
    H.equal(base:JobFor(pet),nil)
    H.equal(worker.status_text,logistics.FISH_FILTERED)
    bin.components.pal_storage_owner.filter = "all"
    H.equal(base:JobFor(pet).kind,"fish")
    local fish = S.item("pondfish",false)
    pet.components.inventory:GiveItem(fish)
    bin.components.container.full = true
    H.equal(base:JobFor(pet),nil)
    H.equal(worker.status_text,logistics.FISH_FULL)
    H.equal(worker:Unload(base,ordinary[1]),0)
    H.equal(worker:Cargo(),fish)
    bin.components.container.full = false
    H.equal(worker:Unload(base,bin),1)
    H.equal(worker:Cargo(),nil)
    base.production_targets.fish = 1
    H.equal(logistics.Stock(base,"fish"),1)
    H.equal(base:ProductRoom("fish"),0)
    bin.components.pal_storage_owner.auto = false
    H.equal(logistics.Stock(base,"fish"),0)
    H.equal(base:ProductRoom("fish"),1)
end)

H.test("T07: four-unit waypoint cannot unload into a bin 24 units away",function()
    local p = S.player()
    local terminal,base = S.base(p,3)
    local pet,bin = S.pet("otter",p),S.box(p,base,"fish_box",24)
    local w = pet.components.pal_worker
    assert(w:SetFollowOnly(false,terminal))
    local fish = S.item("pondfish",false)
    pet.components.inventory:GiveItem(fish)
    base:Scan()
    local job = {kind="deliver",target=bin,alife_path={{x=4,z=0}},alife_index=1,alife_direction=1}
    assert(w:Assign(job))
    w:Step(5)
    H.equal(pet.components.locomotor.destination.x,4)
    H.equal(w:Cargo(),fish)
    H.equal(bin.components.container:GetItemInSlot(1),nil)
    pet.x = 4
    w:Step(5)
    H.equal(job.alife_path,nil)
    H.equal(w:Cargo(),fish)
    pet.x = 20
    w:Step(5)
    H.equal(bin.components.container:GetItemInSlot(1),fish)
end)

H.test("T07: field logistics and offline ledger reject invalid bins and crops",function()
    local p = S.player()
    local _,base = S.base(p)
    local sign = S.station(base,"area",nil,base.radius+10)
    local bin = S.box(p,base,"fish_box",base.radius+11)
    local box = S.box(p,base,"treasurechest",base.radius+12)
    local logistics = require("palcraft/logistics")
    local fish = S.item("tagged_catch",false)
    fish:AddTag("fish")
    fish.components.murderable = {}
    H.equal(logistics.FieldAccepts(base,sign,bin,fish),true)
    H.equal(logistics.FieldAccepts(base,sign,box,fish),false)
    H.equal(logistics.FieldAccepts(base,sign,bin,S.item("log")),false)
    bin.components.pal_storage_owner.auto = false
    H.equal(logistics.FieldAccepts(base,sign,bin,fish),false)
    local policy = require("palcraft/pal_alife_policies")
    H.equal(policy.StorageMatches({prefab="treasurechest"},"pondfish"),false)
    H.equal(policy.StorageMatches({prefab="fish_box",authorized=true},"pondfish"),true)
    local a = {state="working",role="plant"}
    local s = {farm={tilled=false},sinks={seeds={count=5}}}
    H.equal(policy.resolve_work(a,nil,s,{},1),false)
    s.farm.tilled,s.farm.weed = true,true
    H.equal(policy.resolve_work(a,nil,s,{},1),false)
    H.equal(s.sinks.seeds.count,5)
end)
