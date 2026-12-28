local H,S = require("harness"),require("support")
local core = require("palcraft/pal_alife_core")
local P = require("palcraft/pal_alife_policies")
local host = require("palcraft/pal_alife")
local logistics = require("palcraft/logistics")
local items = require("palcraft/items")

local function scene(kind)
    local p = S.player()
    local inst,b = S.base(p,3)
    local box,pet = S.box(p,b),S.pet(kind or "beefalo",p)
    local w,id = pet.components.pal_worker,pet.components.pal_genetics.id
    assert(w:SetFollowOnly(false,inst))
    w.plan = {role="haul",destination=logistics.ID(box)}
    w.route_open = true
    pet.components.locomotor.walkspeed = 4
    pet.sg = {currentstate={name="idle"},HasStateTag=function() return false end,
        GoToState=function(self,state) self.currentstate.name = state end}
    for x=360,0,-9 do
        pet.x=x
        host.RecordOnlineStep(b,pet,x==0)
    end
    local cargo = S.item("log",3)
    cargo._alife_route = id
    pet.components.inventory:GiveItem(cargo)
    pet.x,p.x = 360,600
    return b,pet,w,id,p,box
end
H.test("AL01: adaptive shore breadcrumbs and safe landing",function()
    local b,pet,w,id = scene()
    TheWorld.Map.IsOceanAtPoint = function(_,x,y,z) return x>0 and x<16 and z<10 end
    for _,p in ipairs({{0,0},{0,9},{0,12},{8,12},{16,12},{16,0}}) do
        pet.x,pet.z = p[1],p[2]
        host.RecordOnlineStep(b,pet,p[1]==16 and p[2]==0)
    end
    local path = b.alife_graph[id].path
    for i=0,100 do
        local x,z = core.SamplePolyline(path,i/100)
        H.equal(TheWorld.Map:IsOceanAtPoint(x,0,z),false)
    end
    local wall = S.entity("wall",0,0)
    wall:AddTag("wall")
    local saved = FindWalkableOffset
    FindWalkableOffset = function(o,angle,r,n,allow,ignore,check)
        if check({x=o.x-r,z=o.z}) then return {x=-r,z=0} end
    end
    local point = host.Landing({x=1,z=0})
    FindWalkableOffset = saved
    H.equal(point.x < -2,true)
    pet:AddComponent("container")
    pet.components.container:GiveItem(S.item("goldnugget"))
    H.equal(host.CanVirtualize(pet),false)
    pet.components.container:GetItemInSlot(1):Remove()
    pet.components.container.openlist = { [pet]=true }
    H.equal(host.CanVirtualize(pet),false)
    pet.components.container.openlist = {}
    pet.components.combat.target = wall
    H.equal(host.CanVirtualize(pet),false)
    pet.components.combat.target = nil
    pet.components.health:SetPercent(.1)
    H.equal(host.CanVirtualize(pet),false)
    pet.components.health:SetPercent(1)
    H.equal(host.CanVirtualize(pet),true)
end)

H.test("AL02: both couriers materialize walking at 50, latch until 68",function()
    for _,kind in ipairs({"beefalo","pigman"}) do
        local b,pet,w,id,p = scene(kind)
        host.Tick(b,40)
        local a = b.alife_agents[id]
        H.near(a.pos.x,200)
        H.equal(a.escrow.count,3)
        p.x = 150
        host.Tick(b,0)
        H.equal(a.lod,0)
        H.equal(w.job.kind,"deliver")
        H.equal(pet.components.locomotor.destination.x,189)
        H.equal(pet.sg.currentstate.name,"walk")
        H.equal(pet._pal_gear:value(),"")
        H.equal(pet._pc_cargo_layer,kind=="beefalo" and "slot_cargo_half" or nil)
        if kind=="beefalo" then
            H.equal(pet.layers.SADDLE,true)
            H.equal(pet.overrides.swap_saddle.source,"pc_parcel_half")
        end
        H.equal(w:Cargo().prefab,"log")
        for _,d in ipairs({52,65,52,65,67,68,65,52}) do
            p.x = 200-d
            host.Tick(b,0)
            if d == 68 then H.equal(a.lod,1) H.equal(pet._pc_cargo_layer,nil) end
        end
        H.equal(a.lod,1)
        pet:PushEvent("attacked")
        host.Tick(b,0)
        H.equal(a.lod,0)
        S.reset()
    end
end)

H.test("AL03: observers at three stops share a single moving agent",function()
    local b,pet,w,id,owner = scene()
    local home,field,mid = S.player("A"),S.player("B"),S.player("C")
    field.x,mid.x = 360,180
    host.Tick(b,0)
    H.equal(w.virtual,nil)
    pet.x=290
    host.Tick(b,15)
    local a = b.alife_agents[id]
    H.equal(a.lod,0)
    H.near(pet.x,230)
    pet.x=112
    host.Tick(b,10)
    H.equal(a.lod,1)
    mid:AddTag("playerghost")
    host.Tick(b,6)
    H.equal(a.lod,0)
    H.near(pet.x,48)
    H.equal(items.Count(pet.components.inventory,"log"),3)
    S.reset()
    b,pet,w,id,owner = scene()
    pet.components.locomotor.walkspeed = .5
    for i=1,150 do host.Tick(b,2) end
    a = b.alife_agents[id]
    H.equal(a.lod,2)
    H.equal(a.pending,60)
    owner.x=210
    host.Tick(b,0)
    H.equal(a.pending,0)
    H.near(pet.x,210)
    H.equal(a.lod,0)
end)

H.test("AL03: forced exits settle pending travel and berry decay exactly once",function()
    for _,mode in ipairs({"natural","standby","remove"}) do
        S.reset()
        local b,pet,w,id,p = scene()
        local lot = w:Cargo()
        lot.prefab = "berries"
        lot.components.perishable = {perishremainingtime=500}
        local spawn = SpawnPrefab
        SpawnPrefab = function(name)
            local item = spawn(name)
            if name == "berries" then item.components.perishable = {} end
            return item
        end
        pet.components.locomotor.walkspeed = .5
        for i=1,150 do host.Tick(b,2) end
        local a = b.alife_agents[id]
        H.equal(a.pending,60)
        if mode == "natural" then p.x=210 host.Tick(b,0)
        elseif mode == "standby" then assert(w:SetStandby(true))
        else host.ReleaseAll(b) end
        H.equal(a.pending,0)
        H.near(pet.x,210)
        H.near(w:Cargo().components.perishable.perishremainingtime,200)
        SpawnPrefab = spawn
    end
end)

H.test("AL03: revoked workers remain bound until a safe landing is available",function()
    local b,pet,w,id,p = scene()
    b.owner,b.members[p.userid] = "other",true
    host.Tick(b,2)
    TheWorld.Map.IsPassableAtPoint = function() return false end
    assert(b:SetMember(p.userid,false))
    b:Dispatch()
    H.equal(w.base,b.inst)
    H.equal(w.pending_release,true)
    H.equal(b.workers[pet],true)
    H.equal(b.alife_agents[id].escrow.count,3)
    TheWorld.Map.IsPassableAtPoint = function() return true end
    b.task.fn()
    H.equal(w.base,nil)
    H.equal(w.virtual,nil)
    H.equal(w.standby,true)
    H.equal(b.alife_agents[id],nil)
    H.equal(items.Count(pet.components.inventory,"log"),3)
end)

H.test("AL03: squad detach rolls back staged lots before committing a group",function()
    local b,pet,w,id,p = scene()
    local other = S.pet("pigman",p)
    local ow,oid = other.components.pal_worker,other.components.pal_genetics.id
    assert(ow:SetFollowOnly(false,b.inst))
    ow.plan,ow.route_open = {role="haul"},true
    b.alife_graph[oid] = logistics.Copy(b.alife_graph[id])
    local running = true
    pet.brain = {Start=function() running=true end,Stop=function() running=false end}
    pet.x,other.x = 30,5
    host.Tick(b,0)
    p.x=0
    S.spawn("pc_pal_archive").components.pal_archive.owner = p.userid
    b.squads[p.userid] = {{ids={id,oid}}}
    local apply = require("palcraft/management").ApplySquad
    TheWorld.Map.IsPassableAtPoint = function(_,x) return x>20 end
    H.equal(apply(b,p,1),false)
    H.equal(running,false)
    H.equal(b.alife_agents[id].escrow.count,3)
    H.equal(w:Cargo(),nil)
    H.equal(w.base,b.inst)
    H.equal(ow.virtual,true)
    TheWorld.Map.IsPassableAtPoint = function() return true end
    assert(apply(b,p,1))
    H.equal(running,true)
    H.equal(pet:HasTag("NOCLICK"),false)
    H.equal(w.virtual,nil)
    H.equal(w.base,nil)
    H.equal(w.followonly,true)
    H.equal(items.Count(pet.components.inventory,"log"),3)
    H.equal(next(b.alife_agents),nil)
    H.equal(next(b.alife_graph),nil)
end)

H.test("AL04: Radiant schedules respond to ecology, equipment and seasons",function()
    local a = {state="working",role="chop"}
    local function check(w,m,result) H.equal(P.EvaluateSchedule(a,w,m),result) end
    check({phase="dusk"},{hunger=64},"eating")
    check({phase="dusk"},{hunger=65},"working")
    check({phase="night"},{species="pigman"},"sleeping")
    check({phase="night"},{species="pigman",spa={x=1,z=0}},"spa")
    for _,id in ipairs({"cave_bat","shadow_monkey","spider_warrior","bunnyman"}) do
        check({phase="night"},{species=id},"working")
    end
    check({phase="night"},{abilities={"night_owl"}},"working")
    check({islightning=true},{species="pigman"},"sheltering")
    check({islightning=true},{abilities={"lightning_rod"}},"working")
    check({blizzard=true},{},"sheltering")
    check({temperature=75},{},"sheltering")
    check({temperature=75},{abilities={"flame_body"}},"working")
    for _,id in ipairs({"firehound","frostfirehound"}) do
        check({season="winter",temperature=-5},{species=id},"working")
        H.equal(a.thermal,"heat")
    end
    check({season="summer"},{species="icehound"},"working")
    H.equal(a.thermal,"cool")
    check({rift_shadow=true,israining=true},{gear="pc_lunar_collar"},"working")
    check({rift_shadow=true,israining=true},{},"sheltering")
    a.role = "guard"
    check({rift_lunar=true},{modifiers={faction="shadow"}},"patrolling")
    a.role = "gather"
    check({rift_lunar=true},{},"rush_harvest")
end)

H.test("AL05: itemlose revoking membership during capture cannot hide a detached worker",function()
    local b,pet,w,id,p = scene()
    b.owner,b.members[p.userid] = "other",true
    local cargo = w:Cargo()
    pet:ListenForEvent("itemlose",function()
        assert(b:SetMember(p.userid,false))
    end)
    H.equal(host.VirtualizeAgent(b,pet,{}),false)
    H.equal(w.base,nil)
    H.equal(w.virtual,nil)
    H.equal(pet:HasTag("NOCLICK"),false)
    H.equal(b.alife_agents[id],nil)
    H.equal(w:Cargo(),cargo)
    H.equal(w:CargoCount(),3)
end)

H.test("AL05: removing the terminal from itemget hands off the lot once",function()
    local b,pet,w,id = scene()
    host.Tick(b,0)
    local a = b.alife_agents[id]
    pet:ListenForEvent("itemget",function() b:OnRemoveFromEntity() end)
    H.equal(host.MaterializeAgent(b,pet,a),false)
    H.equal(w.virtual,nil)
    H.equal(w.base,nil)
    H.equal(a.escrow,nil)
    H.equal(w:CargoCount(),3)
    local total = 0
    for _,item in pairs(Ents) do
        if item.prefab == "log" then total = total + logistics.Quantity(item) end
    end
    H.equal(total,3)
end)

H.test("AL05: an itemget error after a real handoff cannot reissue the lot",function()
    local b,pet,w,id,p = scene()
    host.Tick(b,0)
    local a = b.alife_agents[id]
    pet:ListenForEvent("itemget",function(_,event)
        assert(p.components.inventory:GiveItem(event.item))
        error("handoff callback failed")
    end)
    local ok = pcall(host.MaterializeAgent,b,pet,a)
    H.equal(ok,false)
    H.equal(a.escrow,nil)
    H.equal(items.Count(p.components.inventory,"log"),3)
    assert(host.MaterializeAgent(b,pet,a,true))
    H.equal(w:Cargo(),nil)
end)

H.test("AL05: restoring a pack lot waits for its original bag and cannot be re-entered by itemget",function()
    local b,pet,w,id = scene()
    pet:AddComponent("container")
    local pack = pet.components.container
    assert(pack:GiveItem(w:Cargo()))
    host.Tick(b,0)
    local a = b.alife_agents[id]
    pet.components.container = nil
    H.equal(host.MaterializeAgent(b,pet,a),false)
    H.equal(items.Count(pet.components.inventory,"log"),0)
    H.equal(a.escrow.count,3)
    pet.components.container = pack
    local nested
    pet:ListenForEvent("itemget",function()
        if nested == nil then
            nested = true
            nested = host.MaterializeAgent(b,pet,a)
        end
    end)
    assert(host.MaterializeAgent(b,pet,a))
    H.equal(nested,false)
    H.equal(a.escrow,nil)
    H.equal(items.Count(pack,"log"),3)
end)

H.test("AL05: proxy delivery leaves the promised quantity for the live carrier",function()
    local b,pet,w,id,p,box = scene()
    box.components.pal_storage_owner.limit = 5
    local courier = S.pet("beefalo",p)
    local other = courier.components.pal_worker
    assert(other:SetFollowOnly(false,b.inst))
    assert(courier.components.inventory:GiveItem(S.item("log",4)))
    assert(other:Assign({kind="deliver",target=box}))
    host.Tick(b,100)
    H.equal(items.Count(box.components.container,"log"),1)
    H.equal(b.alife_agents[id].escrow.count,2)
    H.equal(other:Unload(b,box),4)
    H.equal(items.Count(box.components.container,"log"),5)
end)

H.test("AL05: a receiving callback may revoke the worker, not discard a partial delivery",function()
    local b,pet,w,id,p,box = scene()
    b.owner,b.members[p.userid] = "other",true
    box.components.pal_storage_owner.limit = 1
    box:ListenForEvent("itemget",function()
        assert(b:SetMember(p.userid,false))
    end)
    host.Tick(b,100)
    H.equal(items.Count(box.components.container,"log"),1)
    H.equal(b.alife_state.received.log,1)
    H.equal(w.pending_release,true)
    H.equal(b.alife_agents[id].escrow.count,2)
    b:Dispatch()
    H.equal(w.base,nil)
    H.equal(b.alife_agents[id],nil)
    H.equal(w:CargoCount(),2)
end)

H.test("AL05: ten sleep/save/restore/wake cycles preserve every lot",function()
    local b,pet,w,id,p = scene()
    local function mass()
        return core.TotalMass({agents=b.alife_agents},"log")+items.Count(pet.components.inventory,"log")
    end
    for i=1,10 do
        p.x=600
        host.Tick(b,0)
        H.equal(mass(),3)
        H.equal(w:Cargo(),nil)
        local saved = b:OnSave()
        b:OnLoad(saved)
        host.Rebind(b,pet)
        H.equal(mass(),3)
        p.x=360
        pet.components.inventory.full = true
        host.Tick(b,0)
        H.equal(mass(),3)
        pet.components.inventory.full = false
        host.Tick(b,0)
        H.equal(mass(),3)
        H.equal(b.alife_agents[id].escrow,nil)
    end
    pet:AddComponent("container")
    local pack = pet.components.container
    pack:GiveItem(w:Cargo())
    p.x=600
    host.Tick(b,0)
    H.equal(b.alife_agents[id].escrow.count,3)
    H.equal(items.Count(pack,"log"),0)
    pack.full = true
    p.x=360
    host.Tick(b,0)
    H.equal(b.alife_agents[id].escrow.count,3)
    pack.full=false
    host.Tick(b,0)
    H.equal(b.alife_agents[id].escrow,nil)
    H.equal(items.Count(pack,"log"),3)
    p.x=600
    host.Tick(b,0)
    b:OnRemoveFromEntity()
    H.equal(w.virtual,nil)
    H.equal(items.Count(pack,"log"),3)
end)

H.test("AL04: shared rest capacity, overnight recovery and return to duty",function()
    for _,spa in ipairs({false,true}) do
        S.reset()
        local b,pet,w,id,p = scene("pigman")
        local home = S.station(b,"home",nil,5)
        home:AddComponent("pal_rest")
        local rest = home.components.pal_rest
        rest.owner,rest.spa = p.userid,spa
        if spa then for i=1,2 do assert(rest:Claim(S.pet("pigman",p))) end end
        local hp,needs = pet.components.health,pet.components.pal_sanity
        hp:SetPercent(.3)
        needs.mood = 10
        TheWorld.state.isnight,TheWorld.state.nightsegs = true,3
        host.Tick(b,45)
        H.equal(w.rest_target,home)
        H.equal(rest:CanRest(S.pet("pigman",p)),false)
        H.near(hp:GetPercent(),.55)
        TheWorld.state.timeinphase = .5
        rest:Tick(45)
        H.near(hp:GetPercent(),.55)
        host.Tick(b,45)
        H.near(hp:GetPercent(),.8)
        H.near(needs.mood,spa and 85 or 65)
        TheWorld.state.isnight=false
        host.Tick(b,2)
        H.equal(rest.sleepers[pet],nil)
        H.equal(b.alife_agents[id].schedule,"carrying_a_to_b")
        H.near(b.alife_agents[id].pos.x,352)
        TheWorld.state.isnight=true
        host.Tick(b,2)
        if spa then
            rest:OnRemoveFromEntity()
            H.equal(next(rest.sleepers),nil)
            H.equal(w.rest_target,nil)
        else
            assert(w:SetStandby(true))
        end
        H.equal(rest.sleepers[pet],nil)
    end
end)

H.test("AL06: icebox decay changes at the unload boundary regardless of step size",function()
    for _,step in ipairs({12,2,.5}) do
        local a = {state="carrying_a_to_b",role="haul",speed=1,destination="box",
            waypoints={{x=0,z=0},{x=2,z=0}},escrow={item_id="berries",count=1,meta={remaining=10}}}
        local box = {storage="icebox",count=0}
        local s = {agents={a},sources={},sinks={box=box}}
        for i=1,12/step do P.StepLedger(s,step) end
        H.equal(box.item_id,"berries")
        H.equal(box.count,1)
        H.equal(box.meta.remaining,2)
    end
end)

local function forest()
    local path = {{x=0,z=0},{x=118,z=0}}
    local function route()
        return {role="chop",state="working",speed=1,waypoints=path,batch=3,food="ration",
            source="north",destination="store",replant=true,meta={species="pigman"}}
    end
    return {agents={worker=route()},sources={north={item_id="log",count=3000}},
        relays={relay={item_id="log",count=0}},sinks={store={item_id="log",count=0},
        pinecone={item_id="pinecone",count=1000,reserve=2},ration={item_id="ration",count=1000}}}
end
H.test("AL06: five days conserve timber and seeds, maintenance and perish rates",function()
    local s = forest()
    s.sinks.ice = {item_id="food",count=1,storage="icebox",meta={remaining=1500}}
    s.sinks.salt = {item_id="food",count=1,storage="saltbox",meta={remaining=1500}}
    s.sinks.food = {item_id="food",count=1,meta={remaining=1500}}
    s.sources.mine = {item_id="rocks",count=0}
    s.veins = {{source="mine",durability=70}}
    s.sinks.pc_ley_essence = {count=1}
    s.sinks.purplegem = {count=3}
    P.StepLedger(s,2400)
    H.equal(s.sinks.store.count,30)
    H.equal(s.sources.north.count,2970)
    H.equal(core.TotalMass(s,"log"),3000)
    H.equal(s.sinks.pinecone.count,990)
    H.equal(#s.saplings,10)
    H.equal(s.saplings[1].stage,3)
    H.equal(s.saplings[10].stage,1)
    H.equal(s.veins[1].durability,90)
    H.equal(s.sinks.pc_ley_essence.count,0)
    H.equal(s.sinks.purplegem.count,3)
    H.equal(s.sinks.food.item_id,"spoiled_food")
    H.equal(s.sinks.ice.meta.remaining,300)
    H.equal(s.sinks.salt.meta.remaining,900)
    s.sinks.store.limit = 30
    P.StepLedger(s,240)
    H.equal(s.sources.north.count,2970)
    s.sinks.store.limit,s.sinks.pinecone.count = nil,2
    P.StepLedger(s,240)
    H.equal(s.sinks.ration.count,990)
    local pair=forest()
    local worker = pair.agents.worker
    worker.to_relay,worker.destination,worker.speed = true,"relay",10
    local bull = S.copy(worker)
    bull.source,bull.destination,bull.replant,bull.to_relay,bull.from_relay="relay","store",false,false,true
    pair.agents.bull = bull
    P.StepLedger(pair,240)
    H.equal(pair.sinks.ration.count,998)
    H.equal(core.TotalMass(pair,"log"),3000)

    -- Real component path: native drops and deployed seeds are authoritative.
    local owner = S.player()
    local inst,b = S.base(owner,3)
    local pet = S.pet("pigman",owner)
    local w,id = pet.components.pal_worker,pet.components.pal_genetics.id
    assert(w:SetFollowOnly(false,inst))
    local output,supplies = S.box(owner,b),S.box(owner,b)
    w.plan,w.route_open = {role="chop",destination=logistics.ID(output)},true
    b.alife_graph[id] = {path={{x=18,z=0},{x=0,z=0}}}
    local planted = 0
    for i=1,3 do
        local tree = S.entity("evergreen",18,i)
        tree:AddTag("tree")
        tree.components.growable = {stage=3}
        tree:AddComponent("workable")
        tree:AddComponent("lootdropper")
        tree.components.workable:SetWorkLeft(10)
        tree.components.workable:SetWorkAction(ACTIONS.CHOP)
        tree.components.workable:SetOnFinishCallback(function(e)
            e:AddTag("stump")
            for j=1,3 do e.components.lootdropper:SpawnLootPrefab("log") end
        end)
        local cone = S.item("pinecone")
        cone.components.deployable = {CanDeploy=function() return true end,Deploy=function()
            planted=planted+1
            cone:Remove()
            return true
        end}
        supplies.components.container:GiveItem(cone)
    end
    supplies.components.pal_storage_owner.reserve = 1
    supplies.components.container:GiveItem(S.item("pc_pal_ration",30))
    pet.x,owner.x=18,600
    b:LongUpdate(2400)
    H.equal(planted,2)
    H.equal(items.Count(supplies.components.container,"pinecone"),1)
    H.equal(items.Count(output.components.container,"log"),6)
    H.equal(host.SyncWorldEvolution(b),true)
    H.equal(b.offscreen_summary.received.log,6)
end)

local function husks()
    local n = 0
    for _,item in pairs(Ents) do if item.prefab == "lunarplant_husk" then n = n+1 end end
    return n
end

H.test("AL07: only an explicit simulation event can resolve a lunar outbreak, once per ID",function()
    local a = {role="guard",lod=1,state="working",pos={x=0,z=0},meta={species="hound",
        health=200,spa={x=9,z=9},modifiers={faction="shadow"}}}
    local s = {agents={hound=a},farm={pos={x=4,z=6}}}
    local world = {rift_lunar=true}
    P.StepLedger(s,2,world)
    H.equal(a.schedule,"patrolling")
    H.equal(a.meta.health,200)
    H.equal(P.SimulateLunarDefense(s,world,""),nil)
    H.equal(P.SimulateLunarDefense(s,{},"wave-a"),nil)
    local event = P.SimulateLunarDefense(s,world,"wave-a")
    H.equal(event.guard,"hound")
    H.equal(event.drop,"lunarplant_husk")
    H.equal(event.loss >= 1 and event.loss <= 5,true)
    H.equal(a.meta.health,200-event.loss)
    H.equal(a.schedule,"spa")
    H.equal(a.pos.x,9)
    s = logistics.Copy(s)
    s.farm = {pos={x=4,z=6}}
    P.StepLedger(s,480,world)
    H.equal(s.agents.hound.schedule,"patrolling")
    H.equal(P.SimulateLunarDefense(s,world,"wave-a"),nil)
    H.equal(s.agents.hound.meta.health,200-event.loss)
    H.equal(P.SimulateLunarDefense(s,world,"wave-b").guard,"hound")
    H.equal(s.events,nil)
    H.equal(husks(),0)
end)

H.test("AL07: rift and crop alone never create combat during repeated sleep and return",function()
    local b,pet,w,id,p = scene("hound")
    w:Cargo():Remove()
    w.plan.role="guard"
    pet.components.pal_genetics.gear="pc_dreadstone_collar"
    pet.x=4
    local crop = S.entity("farm_plant_carrot",5)
    crop:AddTag("farm_plant")
    local hp = pet.components.health.currenthealth
    TheWorld.components.riftspawner = {IsLunarPortalActive=function() return true end}
    for _=1,2 do
        p.x=600
        host.Tick(b,2)
        H.equal(b.alife_agents[id].schedule,"patrolling")
        host.Tick(b,480)
        H.equal(b.alife_agents[id].recovering,nil)
        H.equal(#(b.alife_state.events or {}),0)
        p.x=0
        host.Tick(b,0)
        H.equal(pet.components.health.currenthealth,hp)
        H.equal(husks(),0)
        H.equal(crop:IsValid(),true)
        H.equal(b.offscreen_summary,nil)
    end
    local enemy = S.entity("lunarthrall_plant",6)
    pet.components.combat.target = enemy
    p.x=600
    host.Tick(b,480)
    H.equal(b.alife_agents[id].lod,0)
    H.equal(pet.components.combat.target,enemy)
    H.equal(pet.components.health.currenthealth,hp)
    H.equal(husks(),0)
end)

H.test("AL07: loading a legacy anonymous queue cannot damage a guard or mint drops",function()
    local b,pet,_,id,_,box = scene("hound")
    box.components.container:GiveItem(S.item("log",3))
    pet.components.health:SetPercent(.6)
    local hp = pet.components.health.currenthealth
    local saved = b:OnSave()
    saved.alife_state.farm = {tilled=true,crop=true}
    saved.alife_state.received = {log=3}
    saved.alife_state.events = {
        {guard=id,loss=4,drop="lunarplant_husk"},
        {guard=id,loss=4,drop="lunarplant_husk",hit=true},
        {guard=id,loss=4,drop="lunarplant_husk",event_id="unverified"},
        {kind="other"},
    }
    b:OnLoad(saved)
    H.equal(#b.alife_state.events,2)
    H.equal(b.alife_state.events[1].event_id,"unverified")
    H.equal(host.SyncWorldEvolution(b),true)
    H.equal(b.offscreen_summary.received.log,3)
    H.equal(b.offscreen_summary.defended,0)
    local again = b:OnSave()
    b:OnLoad(again)
    H.equal(host.SyncWorldEvolution(b),false)
    H.equal(#b.alife_state.events,2)
    H.equal(b.alife_state.events[2].kind,"other")
    H.equal(b.alife_state.farm.crop,true)
    H.equal(pet.components.health.currenthealth,hp)
    H.equal(items.Count(box.components.container,"log"),3)
    H.equal(husks(),0)
end)

H.test("AL08: isolated Lua and host agree over 100 days including seasonal changes",function()
    local env = {assert=assert,ipairs=ipairs,pairs=pairs,type=type,math=math,table=table,unpack=unpack,
        tostring=tostring,string=string,tonumber=tonumber,setmetatable=setmetatable,next=next}
    local cache = {}
    function env.require(name)
        if not cache[name] then
            local chunk = assert(loadfile("scripts/"..name..".lua"))
            cache[name]=setfenv(chunk,env)()
        end
        return cache[name]
    end
    local engine = env.require("palcraft/pal_alife_core")
    local policies = env.require("palcraft/pal_alife_policies")
    local function weather(t)
        local season = ({"autumn","winter","spring","summer"})[math.floor(t/480/25)%4+1]
        return {season=season,phase=t%480<240 and "day" or "night",temperature=season=="winter" and -5 or 20}
    end
    local x,y=forest(),forest()
    engine.Step(x,48000,weather,policies)
    for i=1,24000 do host.Step(y,2,weather) end
    H.equal(x.sinks.store.count,225)
    H.equal(x.sinks.store.count,y.sinks.store.count)
    H.equal(core.TotalMass(y,"log"),3000)
end)

H.test("AL09: stationary observers see arrival and departure, interception keeps freight",function()
    local b,pet,w,id,p,box = scene()
    p.x=180
    for i=1,17 do host.Tick(b,2) end
    H.equal(w.virtual,nil)
    H.equal(w.job.kind,"deliver")
    pet.x=110
    host.Tick(b,2)
    H.equal(w.virtual,true)
    p.x=0
    for i=1,7 do host.Tick(b,2) end
    H.equal(w.virtual,nil)
    pet.x=0
    H.equal(w:Complete(),true)
    H.equal(pet._pal_gear:value(),"")
    H.equal(pet._pc_cargo_layer,nil)
    H.equal(items.Count(box.components.container,"log"),3)
    S.reset()
    b,pet,w,id,p=scene()
    host.Tick(b,30)
    local guest = S.player("guest")
    H.equal(host.InterceptAgent(b,pet,guest,{role="stay"}),false)
    H.equal(b.alife_agents[id].escrow.count,3)
    b.members.guest=true
    H.equal(host.InterceptAgent(b,pet,guest,{role="stay"}),true)
    H.equal(b.alife_agents[id],nil)
    H.equal(w.standby,true)
    host.Tick(b,480)
    H.equal(items.Count(pet.components.inventory,"log"),3)
    S.reset()
    b,pet,w,id,p,box=scene()
    w:Cargo():Remove()
    local loop = require("palcraft/pal_world_loop")
    local king = S.entity("pigking",200)
    king:AddTag("king")
    p.x,pet.x=0,0
    pet.components.pal_companion:RefreshOwner()
    box.components.container:GiveItem(S.item("log",40))
    local crate = assert(loop.PackTributeCrate(p,box,"timber"))
    assert(loop.DispatchTribute(p,crate,pet,king))
    p.x=600
    host.Tick(b,10)
    H.equal(b.alife_agents[id].escrow.meta.tribute.id,w.tribute_delivery.id)
    host.Tick(b,45)
    H.equal(loop.GetTributeWeek(p.userid).count,1)
    H.equal(w.tribute_delivery,nil)
end)

local function camp(species,role)
    local b,pet,w,id,p,box = scene(species)
    w:Cargo():Remove()
    w.plan.role,w.route_open,pet.x,b.alife_graph[id] = role,false,0,nil
    return b,pet,w,id,p,box
end

H.test("AL10: pond, rod, transit and fish target balance exactly",function()
    local b,pet,w,id,p,box = camp("otter","fish")
    box.prefab = "fish_box"
    local pond = S.entity("pond",20)
    pond.components.fishable = {fishleft=4,HookFish=function(self)
        self.fishleft = self.fishleft-1
        return "pondfish"
    end}
    local rod = S.item("fishingrod",false)
    rod.components.fishingrod = {}
    rod.components.finiteuses = {uses=3,GetUses=function(self) return self.uses end,
        Use=function(self,n) self.uses = self.uses-n end}
    w.work_tool = rod
    pet.components.inventory:GiveItem(rod)
    box.components.container:GiveItem(S.item("pc_pal_ration",8))
    b.production_targets.fish,w.route_open = 2,true
    for _,x in ipairs({20,10,0}) do pet.x=x host.RecordOnlineStep(b,pet,x==0) end
    pet.x = 20
    b:Scan()
    H.equal(#b:BuildOffscreenRoutes(),1)
    for i=1,90 do
        host.Tick(b,2)
        local lot = b.alife_agents[id].escrow
        H.equal(pond.components.fishable.fishleft+items.Count(box.components.container,"pondfish")+(lot and lot.count or 0),4)
    end
    H.equal(pond.components.fishable.fishleft,2)
    H.equal(rod.components.finiteuses.uses,1)
    H.equal(items.Count(box.components.container,"pondfish"),2)
    H.equal(#b:BuildOffscreenRoutes(),0)
    b.production_targets.fish = 8
    rod.components.finiteuses.uses = 0
    H.equal(#b:BuildOffscreenRoutes(),0)
    rod.components.finiteuses.uses = 1
    pond.components.fishable.fishleft = 0
    H.equal(#b:BuildOffscreenRoutes(),0)
    pond.components.fishable.fishleft = 2
    host.Tick(b,480)
    H.equal(rod.components.finiteuses.uses,0)
    H.equal(pond.components.fishable.fishleft,1)
    H.equal(items.Count(box.components.container,"pondfish"),3)
    assert(host.Detach(pet))
    w.route_open = true
    rod.components.finiteuses.uses = 2
    assert(host.EnterSleep(b,0))
    assert(host.WakeAndCommit(b,240))
    H.equal(pond.components.fishable.fishleft,0)
    H.equal(rod.components.finiteuses.uses,1)
    H.equal(items.Count(box.components.container,"pondfish"),4)
end)

for _, mode in ipairs({"online","offline"}) do
    H.test("AL: rejected hive harvest grants no tending or receipts " .. mode,function()
        local b,bee,w,id,p,box = camp("bee","apiary")
        local hive = S.entity("beebox",8)
        hive:AddTag("beebox")
        local attempts, tended = 0, 0
        hive.components.harvestable = {produce=1, product="honey",
            CanBeHarvested=function() return true end,
            Harvest=function() attempts = attempts + 1 return false end}
        local crop = S.entity("farm_plant_carrot",4)
        crop:AddTag("farm_plant")
        crop:AddTag("tendable_farmplant")
        crop.components.farmplanttendable = {TendTo=function() tended = tended + 1 end}
        S.tilled["4:0"] = true
        assert(box.components.container:GiveItem(S.item("pc_pal_ration",8)))
        b:Scan()
        if mode == "online" then
            assert(w:Assign({kind="apiary",target=hive}))
            H.equal(w:Complete(),false)
            H.equal(bee.events and bee.events.pal_work_completed,nil)
        else
            w.route_open = true
            assert(host.EnterSleep(b,0))
            H.equal(host.WakeAndCommit(b,240),false)
            H.equal(next(b.offscreen_summary.food),nil)
        end
        H.equal(attempts,1)
        H.equal(tended,0)
        H.equal(items.Count(box.components.container,"honey"),0)
        H.equal(items.Count(box.components.container,"pc_pal_ration"),8)
    end)
    H.test("AL: apiary tends only tilled, non-weed crops " .. mode,function()
        local b,bee,w,id,p,box = camp("bee","apiary")
        local hive = S.entity("beebox",8)
        hive:AddTag("beebox")
        hive.components.harvestable = {produce=1,product="honey",
            CanBeHarvested=function(self) return self.produce > 0 end,
            Harvest=function(self)
                self.produce = 0
                local honey = S.item("honey")
                honey.x = 8
                honey:AddTag("_inventoryitem")
            end}
        local tended = {}
        for x=4,6 do
            local crop = S.entity(x == 5 and "weed_forgetmelots" or "farm_plant_carrot",x)
            crop:AddTag("farm_plant")
            crop:AddTag("tendable_farmplant")
            crop.components.farmplanttendable = {TendTo=function() tended[x] = true end}
            S.tilled[x..":0"] = x ~= 6
        end
        box.components.container:GiveItem(S.item("pc_pal_ration",8))
        b:Scan()
        if mode == "online" then
            assert(w:Assign({kind="apiary",target=hive}))
            assert(w:Complete())
        else
            w.route_open = true
            assert(host.EnterSleep(b,0))
            assert(host.WakeAndCommit(b,240))
        end
        H.equal(tended[4],true)
        H.equal(tended[5],nil)
        H.equal(tended[6],nil)
    end)
end

H.test("AL11: empty fish bins reject station production before any charges",function()
    for _,kind in ipairs({"smelt","kindle"}) do
        local a = {state="working",role=kind,recipe="stone",destination="bin"}
        local slots = {bin={prefab="fish_box",authorized=true,count=0,limit=10},
            rocks={count=3},charcoal={count=1},smallmeat={count=1},berries={count=3}}
        H.equal(P.resolve_work(a,nil,{sinks=slots},{},1),false)
        H.equal(slots.bin.count,0)
        H.equal(slots.rocks.count,3)
        H.equal(slots.charcoal.count,1)
        H.equal(slots.smallmeat.count,1)
        H.equal(slots.berries.count,3)
    end
end)

H.test("AL11: stationary smelting protects inputs and output space",function()
    for _,r in ipairs({
        {"stone","rocks",3,1,"cutstone",12}, {"moon","moonglass",3,1,"moonrocknugget",24},
        {"ancient","thulecite_pieces",6,1,"thulecite",36}, {"ley","nightmarefuel",2,4,"pc_ley_essence",36},
    }) do
        local a = {state="working",role="smelt",recipe=r[1]}
        local slots = {[r[2]]={count=r[3]+1,reserve=1},charcoal={count=r[4]+1,reserve=1},
            livinglog={count=2,reserve=1},[r[5]]={count=0,limit=0}}
        local s = {agents={a},sinks=slots}
        P.StepLedger(s,r[6],{})
        H.equal(slots[r[2]].count,r[3]+1)
        slots[r[5]].limit = 2
        P.StepLedger(s,r[6]*2,{})
        H.equal(slots[r[5]].count,1)
        H.equal(slots[r[2]].count,1)
        H.equal(slots.charcoal.count,1)
        H.equal(a.state,"working")
        slots[r[2]].count,slots.charcoal.count,slots.livinglog.count = r[3]+1,r[4]+1,2
        a.frugal_recipe = true
        P.StepLedger(s,r[6],{random=function() return .1 end})
        H.equal(slots.charcoal.count,2)
        H.equal(slots[r[5]].count,2)
    end
    local b,pet,w,id,p,box = camp("lavae","smelt")
    local forge = S.box(p,b,"pc_pal_furnace",8)
    forge._pal_progress = S.net(0)
    forge:AddComponent("pal_furnace")
    local furnace,out = forge.components.pal_furnace,forge.components.container
    local src = box.components.container
    box.components.pal_storage_owner.reserve = 1
    for name,n in pairs({rocks=4,charcoal=6,nightmarefuel=3,livinglog=2}) do src:GiveItem(S.item(name,n)) end
    out.full = true
    host.Tick(b,24)
    H.equal(b.alife_agents[id].stationary,true)
    H.equal(b.alife_agents[id].pos.x,8)
    H.equal(items.Count(src,"rocks"),4)
    out.full = false
    out:GiveItem(S.item("rocks",1))
    forge.components.pal_storage_owner.reserve = 1
    host.Tick(b,2)
    H.equal(items.Count(out,"rocks"),1)
    H.equal(items.Count(src,"rocks"),4)
    out:GetItemInSlot(1):Remove()
    host.Tick(b,2)
    H.equal(items.Count(out,"cutstone"),1)
    furnace.selected_recipe = "ley"
    host.Tick(b,90)
    H.equal(items.Count(out,"pc_ley_essence"),1)
    for _,name in ipairs({"rocks","nightmarefuel","livinglog","charcoal"}) do H.equal(items.Count(src,name),1) end
    p.x = 8
    host.Tick(b,0)
    H.equal(w.virtual,nil)
    H.equal(pet.sg.currentstate.name,"work")
end)

H.test("AL12: aromatic meals obey reserves and retry one held harvest",function()
    local slots = {smallmeat={count=2,reserve=1},berries={count=4,reserve=1},
        meatballs={count=0,limit=1,meta={remaining=100}}}
    local a = {state="working",role="kindle",frugal_recipe=true}
    local s = {agents={a},sinks=slots}
    P.StepLedger(s,15,{aroma_chance=1,random=function() return .1 end})
    H.equal(slots.smallmeat.count,1)
    H.equal(slots.berries.count,2)
    H.equal(slots.meatballs.aroma,true)
    P.StepLedger(s,20,{})
    H.near(slots.meatballs.meta.remaining,83)
    H.equal(slots.meatballs.count,1)
    local b,pet,w,id,p,box = camp("firehound","kindle")
    local pot = S.entity("cookpot",5)
    pot:AddComponent("container")
    local src = box.components.container
    src:GiveItem(S.item("smallmeat",2))
    src:GiveItem(S.item("berries",4))
    box.components.pal_storage_owner.reserve = 1
    pot.components.stewer = {
        IsCooking=function(self) return self.busy end, IsDone=function(self) return self.done end,
        StartCooking=function(self)
            for _,item in pairs(pot.components.container.slots) do item:Remove() end
            self.busy = true
        end,
        LongUpdate=function(self,dt) if dt > 0 then self.busy,self.done = false,true end end,
        Harvest=function(self,worker)
            self.done = false
            return worker.components.inventory:GiveItem(S.item("meatballs"))
        end,
    }
    b:Scan()
    local mark = b.MarkActivity
    function b:MarkActivity(...)
        mark(self,...)
        if self.activities.cooked then self.district_cache.bonuses.aroma_chance = 1 end
    end
    host.Tick(b,2)
    H.equal(items.Count(src,"smallmeat"),1)
    H.equal(items.Count(src,"berries"),1)
    src.full = true
    host.Tick(b,10)
    H.equal(b.alife_agents[id].escrow.item_id,"meatballs")
    H.equal(items.Count(src,"meatballs"),0)
    local saved = b:OnSave()
    host.Init(b,saved)
    host.Rebind(b,pet)
    src.full = false
    host.Tick(b,30)
    H.equal(b.alife_agents[id].escrow,nil)
    H.equal(items.Count(src,"meatballs"),1)
    for _,item in pairs(src.slots) do
        if item.prefab == "meatballs" then H.equal(item._pal_camp_aroma,true) end
    end
end)

H.test("AL13: soil, seed authorization, actual moisture and tending",function()
    local farm = {tilled=true}
    local s = {agents={},farm=farm,sinks={seeds={count=2,reserve=1}}}
    local plant = {state="working",role="plant"}
    H.equal(P.resolve_work(plant,nil,{farm={tilled=true,crop=true},sinks=s.sinks},{},1),false)
    H.equal(s.sinks.seeds.count,2)
    H.equal(P.resolve_work(plant,nil,s,{},1),true)
    for _,role in ipairs({"water","tend"}) do s.agents[role]={state="working",role=role} end
    P.StepLedger(s,4,{})
    H.equal(s.sinks.seeds.count,1)
    H.equal(farm.crops_planted,1)
    H.equal(farm.moisture,20)
    H.equal(farm.tended,true)

    local b,pet,w,id,p,box = camp("grassgekko","plant")
    local soil,other = S.entity("farm_soil",4),S.entity("farm_soil",9)
    S.tilled["4:0"] = true
    soil:AddTag("soil")
    other:AddTag("soil")
    local planted,watered,tended = 0,0,0
    local function plant(_,target,worker)
        H.equal(target,soil)
        H.equal(worker,pet)
        planted = planted+1
        target:Remove()
        return true
    end
    for i=1,2 do
        local seed = S.item("seeds",false)
        seed.components.farmplantable = {Plant=plant}
        box.components.container:GiveItem(seed)
    end
    local policy = box.components.pal_storage_owner
    policy.reserve,policy.auto = 1,false
    host.Tick(b,2)
    H.equal(planted,0)
    policy.auto = true
    host.Tick(b,10)
    H.equal(planted,1)
    H.equal(items.Count(box.components.container,"seeds"),1)
    assert(host.Detach(pet))
    local crop = S.entity("farm_plant_carrot",4)
    crop:AddTag("farm_plant")
    crop:AddTag("tendable_farmplant")
    crop.components.farmplanttendable = {TendTo=function(_,worker)
        H.equal(worker.pal_species.id,"butterfly")
        tended=tended+1
        crop:RemoveTag("tendable_farmplant")
    end}
    TheWorld.components.farming_manager = {AddSoilMoistureAtPoint=function(_,x,y,z,n)
        H.equal(x,4)
        watered=watered+n
    end}
    w.plan.role="water"
    b:Scan()
    host.Tick(b,4)
    H.equal(watered,10)
    w:SetStandby(true)
    S.advance(31)
    local butterfly = S.pet("butterfly",p)
    local tender = butterfly.components.pal_worker
    assert(tender:SetFollowOnly(false,b.inst))
    tender.plan = {role="tend"}
    host.Tick(b,4)
    H.equal(tended,1)
end)

H.test("AL14: cooling follows duty, weather, rest and release",function()
    local a = {state="working",role="cool",destination="cold",meta={species="penguin"}}
    local cold = {storage="icebox",count=1,meta={remaining=100}}
    local other = {storage="icebox",count=1,meta={remaining=100}}
    local s = {agents={a},sinks={cold=cold,other=other}}
    P.StepLedger(s,10,{})
    H.near(cold.meta.remaining,97.5)
    H.near(other.meta.remaining,95)
    P.StepLedger(s,10,{phase="night"})
    P.StepLedger(s,10,{blizzard=true})
    a.meta.hunger=0
    P.StepLedger(s,10,{})
    H.near(cold.meta.remaining,82.5)
    local b,pet,w,id,p = camp("penguin","cool")
    local fridge = S.box(p,b,"icebox",7)
    local preserver = {perish_rate_multiplier=.5,SetPerishRateMultiplier=function(self,m) self.perish_rate_multiplier=m end}
    fridge.components.preserver = preserver
    local function check(rate,expected)
        host.Tick(b,2)
        H.near(preserver.perish_rate_multiplier,rate)
        H.equal(b.alife_agents[id].schedule,expected)
    end
    check(.25,"working")
    TheWorld.state.phase="night"
    check(.5,"sleeping")
    TheWorld.state.phase="day"
    check(.25,"working")
    TheWorld.state.blizzard=true
    check(.5,"sheltering")
    TheWorld.state.blizzard=false
    check(.25,"working")
    assert(host.Detach(pet))
    H.near(preserver.perish_rate_multiplier,.5)
    preserver.perish_rate_multiplier=.45
    check(.25,"working")
    host.ReleaseAll(b)
    H.near(preserver.perish_rate_multiplier,.45)
    H.equal(fridge._pal_cooler,nil)

    local spa = S.station(b,"home","pc_shadow_spa",6)
    spa:AddComponent("pal_rest")
    spa.components.pal_rest.owner,spa.components.pal_rest.spa = p.userid,true
    local bee = S.pet("bee",p)
    local healer = bee.components.pal_worker
    assert(healer:SetFollowOnly(false,b.inst))
    healer.plan,healer.route_open = {role="apiary"},true
    bee.x=12
    host.RecordOnlineStep(b,bee)
    bee.x=0
    host.RecordOnlineStep(b,bee,true)
    local honey = S.box(p,b)
    honey.components.pal_storage_owner.reserve=1
    honey.components.container:GiveItem(S.item("honey",2))
    pet.components.health:SetPercent(.5)
    TheWorld.state.phase="night"
    check(.45,"spa")
    H.equal(pet.components.health:GetPercent()>.5,true)
    H.equal(items.Count(honey.components.container,"honey"),1)
    local hp = pet.components.health.currenthealth
    S.advance(20)
    host.Tick(b,20)
    H.near(pet.components.health.currenthealth,hp+pet.components.health.maxhealth*.5*20/120)
    H.equal(items.Count(honey.components.container,"honey"),1)
    p.x=6
    host.Tick(b,0)
    H.equal(pet.sg.currentstate.name,"pal_resting")
end)

local function remoteField()
    local b,pet,w,id,p,box = scene("pigman")
    w:Cargo():Remove()
    local _,zone = S.station(b,"area",nil,360,0)
    local field = S.box(p,b,nil,361,0)
    zone.source,zone.destination,zone.haulers = logistics.ID(field),logistics.ID(box),{id}
    w.plan.area = zone.id
    box.components.container:GiveItem(S.item("pc_pal_ration",20))
    return b,pet,w,id,p,box,field,zone
end

H.test("AL15: an item consumed on loading cannot start a second proxy lot",function()
    local b,pet,w,id,p,box,field = remoteField()
    assert(field.components.container:GiveItem(S.item("berries",2)))
    local consumed = 0
    pet:ListenForEvent("itemget",function(_,event)
        if event.item.prefab == "berries" then
            consumed = consumed + logistics.Quantity(event.item)
            event.item:Remove()
        end
    end)
    host.Tick(b,2)
    H.equal(consumed,2)
    H.equal(b.alife_agents[id].escrow,nil)
    H.equal(w:Cargo(),nil)
    H.equal(items.Count(field.components.container,"berries"),0)
    H.equal(items.Count(box.components.container,"berries"),0)
end)

H.test("AL15: sleeping terminal dispatches a remote hauler after loading",function()
    local b,pet,w,id,p,box,field = remoteField()
    field.components.container:GiveItem(S.item("berries",2))
    b.inst.IsAsleep = function() return true end
    b.inst:OnEntitySleep()
    H.equal(w.virtual,true)
    local visitor = S.player("remote")
    visitor.x = 360
    b.task.fn()
    H.equal(b.alife_agents[id].lod,0)
    H.equal(w.job.kind,"haul")
    assert(w:Complete())
    H.equal(w.job,nil)
    S.advance(2)
    b.task.fn()
    H.equal(b.sleeping,true)
    H.equal(w.job.kind,"deliver")
    H.equal(w.job.target,box)
    pet.x=box.x
    assert(w:Complete())
    H.equal(items.Count(box.components.container,"berries"),2)
end)

H.test("AL15: full batches reach a limited relay and then the warehouse",function()
    for _,kind in ipairs({"chop","mine"}) do
        S.reset()
        local b,pet,w,id,p,box,field,zone = remoteField()
        local chop = kind=="chop"
        local n,key = chop and 3 or 2,chop and "log" or "rocks"
        local producer = S.pet(chop and "pigman" or "rocky",p)
        local gather = producer.components.pal_worker
        assert(gather:SetFollowOnly(false,b.inst))
        gather.plan,gather.route_open = {area=zone.id,role=kind},true
        b.replant = false
        producer.x = 350
        b.alife_graph[producer.components.pal_genetics.id] = {path={{x=350,z=0},{x=361,z=0}}}
        local node = S.entity(chop and "evergreen" or "rock1",350)
        if chop then node:AddTag("tree") node.components.growable = {stage=3} end
        node:AddComponent("workable")
        node:AddComponent("lootdropper")
        node.components.workable:SetWorkLeft(5)
        node.components.workable:SetWorkAction(chop and ACTIONS.CHOP or ACTIONS.MINE)
        local harvested = 0
        node.components.workable:SetOnFinishCallback(function(e)
            harvested = harvested+1
            e:AddTag("stump")
            for i=1,n do e.components.lootdropper:SpawnLootPrefab(key) end
        end)
        field.components.pal_storage_owner.limit = n-1
        host.Tick(b,200)
        H.equal(harvested,0)
        field.components.pal_storage_owner.limit = n
        host.Tick(b,20)
        H.equal(harvested,1)
        H.equal(b.alife_agents[id].escrow.count,n)
        host.Tick(b,100)
        H.equal(items.Count(field.components.container,key),0)
        H.equal(items.Count(box.components.container,key),n)
    end
end)

H.test("AL15: assigned pig hauls a reserved field lot and records handoff",function()
    local b,pet,w,id,p,box = scene("pigman")
    w:Cargo():Remove()
    local sign,zone = S.station(b,"area",nil,360,0)
    local field = S.box(p,b,nil,361,0)
    field.components.pal_storage_owner.reserve = 1
    zone.source,zone.destination = logistics.ID(field),logistics.ID(box)
    w.plan.area = zone.id
    local producer = S.pet("crow",p)
    local gather = producer.components.pal_worker
    assert(gather:SetFollowOnly(false,b.inst))
    gather.plan,gather.route_open = {area=zone.id,role="gather"},true
    local bush = S.entity("berrybush",356)
    bush.components.pickable = {product="berries",CanBePicked=function() return true end}
    local relay = require("palcraft/outpost")
    field.components.container:GiveItem(S.item("berries",3))
    box.components.container:GiveItem(S.item("pc_pal_ration",10))
    assert(relay.RecordDrop(b,producer,zone,field,"berries",2))
    H.equal(relay.Job(b,pet,zone),nil)
    zone.haulers = {id}
    H.equal(b:BuildOffscreenRoutes()[1].workers[2],id)
    local bull = S.pet("beefalo",p)
    local bw = bull.components.pal_worker
    assert(bw:SetFollowOnly(false,b.inst))
    bw.plan = {role="haul",area=zone.id}
    zone.haulers[2] = bull.components.pal_genetics.id
    H.equal(b:BuildOffscreenRoutes()[1].workers[2],zone.haulers[2])
    bw:SetStandby(true)
    host.Tick(b,2)
    H.equal(w.last_activity.kind,"handoff")
    H.equal(gather.last_activity.kind,"handoff")
    H.equal(b.handoffs[zone.source].remaining,0)
    H.equal(b.alife_agents[id].escrow.count,2)
    host.Tick(b,100)
    H.equal(items.Count(field.components.container,"berries"),1)
    H.equal(items.Count(box.components.container,"berries"),2)
end)

H.test("AL isolation: synthetic policy, four slots, no game identifiers or imports",function()
    local f = assert(io.open("scripts/palcraft/pal_alife_core.lua"))
    local code = f:read("*a")
    f:close()
    for _,id in ipairs({"require","pigman","beefalo","cave_bat","log","pinecone","ley_essence","rift","night_owl",
        "TheWorld","TheSim","SpawnPrefab","Vector3","ACTIONS","fish","smelt","cook","furnace","fridge","farm",
        "kindle","plant","water","tend","cool","haul"}) do
        H.equal(code:find(id,1,true),nil)
    end
    local a = {state="working",speed=2,waypoints={{x=0,z=0},{x=0,z=6},{x=8,z=6}}}
    local s={agents={a},sources={{item_id="widget_a",count=7}},relays={{count=0}},sinks={{count=0,limit=1}}}
    local fake = {resolve_work=function(agent,next_id)
        if agent.state=="working" then return core.MoveToEscrow(s.sources[1],agent,2) end
        if agent.state=="unloading" then return core.CommitEscrow(agent,s.relays[1]) end
    end}
    core.Step(s,6,{},fake)
    H.near(a.pos.x,2)
    H.near(a.pos.z,6)
    for _,x in ipairs({50,65,68,55,50}) do
        a.lod = core.EvaluateLOD(a.pos,{{x=x+2,z=6}},a.lod,function() return true end)
        H.equal(a.lod,(x==68 or x==55) and 1 or 0)
    end
    a.lod=1
    core.Step(s,5,{},fake)
    H.equal(s.relays[1].count,2)
    H.equal(core.MoveToEscrow(s.relays[1],a,2),true)
    H.equal(core.CommitEscrow(a,s.sinks[1]),false)
    H.equal(core.ReturnEscrow(a,s.sources[1]),true)
    H.equal(core.TotalMass(s,"widget_a"),7)
    local fixed = {state="working",stationary=true,durations={working=3}}
    local elapsed = {}
    core.AdvancePhase(fixed,8,function(_,next_id,t)
        H.equal(next_id,"working")
        elapsed[#elapsed+1] = t
    end)
    H.equal(#elapsed,2)
    H.equal(elapsed[2],6)
    H.equal(fixed.progress,2)
end)
