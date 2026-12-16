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
        H.equal(pet._pal_gear:value(),"pc_large_pack")
        H.equal(w:Cargo().prefab,"log")
        for _,d in ipairs({52,65,52,65,67,68,65,52}) do
            p.x = 200-d
            host.Tick(b,0)
            if d == 68 then H.equal(a.lod,1) end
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

H.test("AL07: shadow guard defeats a lunar outbreak once, syncs damage and loot",function()
    local b,pet,w,id,p = scene("hound")
    local a = {role="guard",lod=1,state="working",pos={x=0,z=0},meta={species="hound",
        health=200,spa={x=9,z=9},modifiers={faction="shadow"}}}
    local s = b.alife_state
    s.agents,s.farm = {[id]=a},{pos={x=4,z=6}}
    P.StepLedger(s,2,{rift_lunar=true})
    H.equal(a.schedule,"spa")
    H.equal(a.pos.x,9)
    local hp = pet.components.health.currenthealth
    H.equal(host.SyncWorldEvolution(b),true)
    H.equal(host.SyncWorldEvolution(b),false)
    H.equal(pet.components.health.currenthealth < hp,true)
    H.equal(pet.components.health.currenthealth >= hp-5,true)
    local drops=0
    for _,item in pairs(Ents) do if item.prefab=="lunarplant_husk" then drops=drops+1 H.equal(item.x,4) end end
    H.equal(drops,1)
    S.reset()
    b,pet,w,id,p = scene("hound")
    w:Cargo():Remove()
    w.plan.role="guard"
    pet.components.pal_genetics.gear="pc_dreadstone_collar"
    pet.x=4
    S.entity("farm_plant_carrot",5):AddTag("farm_plant")
    TheWorld.components.riftspawner = {IsLunarPortalActive=function() return true end}
    host.Tick(b,2)
    H.equal(b.alife_state.farm.defended,true)
    host.Tick(b,480)
    H.equal(#b.alife_state.events,1)
    p.x=0
    host.Tick(b,0)
    H.equal(#b.alife_state.events,0)
    H.equal(b.offscreen_summary.defended,1)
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

H.test("AL isolation: synthetic policy, four slots, no game identifiers or imports",function()
    local f = assert(io.open("scripts/palcraft/pal_alife_core.lua"))
    local code = f:read("*a")
    f:close()
    for _,id in ipairs({"require","pigman","beefalo","cave_bat","log","pinecone","ley_essence","rift","night_owl","TheWorld"}) do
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
end)
