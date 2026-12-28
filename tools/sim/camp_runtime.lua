-- Adapters for server-side inventory, entity and timer interfaces.
local M={}
local function noop() end
local function yes() return true end
local function no() return false end
local function mock()
    return setmetatable({}, {__index=function() return noop end})
end
local function netvar()
    local value=0
    return {set=function(_,v)value=v end,value=function()return value end}
end
local function item(id)
    return {prefab=id,IsValid=yes,Remove=noop,Transform=mock(),SetSkillBook=yes,
        components={stackable={maxsize=40}}}
end
local function vein(stock)
    ACTIONS={MINE="mine",CHOP="chop"}
    Asset,MakePlacer,MakeObstaclePhysics=noop,noop,noop
    TheNet={IsDedicated=yes}
    net_byte,net_tinybyte,net_bool,net_ushortint,net_float,net_entity=netvar,netvar,netvar,netvar,netvar,netvar
    Prefab=function(_,fn)return fn end
    CreateEntity=function()
        local a={entity=mock(),AnimState=mock(),Transform=mock(),Light=mock(),AddTag=noop,AddComponent=noop,
            IsValid=yes,IsAsleep=no,WatchWorldState=noop,DoTaskInTime=noop,
            GetPosition=function()return {x=0,y=0,z=0} end,
            ListenForEvent=function(self,key,fn)self[key]=fn end,
            DoPeriodicTask=function(self,dt,fn)
                -- The two-second presentation poll must not replace vein maintenance.
                if dt==240 then self.periodic=fn end
            end}
        a.components={inspectable={},workable={SetWorkAction=noop,SetOnWorkCallback=noop,
            SetWorkLeft=function(w,n)w.left=n end,CanBeWorked=function(w)return w.left>0 end,
            SetOnFinishCallback=function(_,fn)a.mine=fn end},
            timer={TimerExists=function()return a.due~=nil end,StartTimer=function(_,_,dt)a.due=GetTime()+dt end},
            lootdropper={SpawnLootPrefab=function(_,k)stock[k]=(stock[k] or 0)+1 end}}
        return a
    end
    local a=require("prefabs/pc_pal_vein")()
    a.core_built=true
    a.components.workable:SetWorkLeft(6)
    return a
end

function M.open(S,stock,workers)
    local log,reg,access=S.logistics,S.registry,require("palcraft/access")
    local saved={}
    local function bind(t,k,v)
        saved[#saved+1]={t,k,t[k]}
        t[k]=v
    end
    local function restore() for _,v in ipairs(saved) do v[1][v[2]]=v[3] end end
    local base={workers={},radius=100,IsMember=yes}
    base.inst={components={pal_base_terminal=base},IsValid=yes}
    for _,p in pairs(workers) do
        base.workers[p]=true
        p.components.health={IsDead=no}
        p.components.pal_worker={base=base.inst,inst=p,CanChop=yes,Level=function(_,k)return p.pal_species.work_roles[k] or 0 end}
        p.components.pal_companion={owner="sim",GetRecord=function()return p.components.pal_genetics end}
        p.IsValid,p.AddTag,p.RemoveTag=yes,noop,noop
    end
    bind(reg,"Pal",function(id)return workers[id] end)
    bind(reg,"Base",function()return base.inst end)
    bind(access,"BaseFor",function()return base.inst end)
    bind(access,"CanUse",yes)
    bind(log,"Sources",function()return {} end)
    bind(log,"Extract",function(_,cost)
        for k,n in pairs(cost) do if (stock[k] or 0)<n then return end end
        for k,n in pairs(cost) do stock[k]=stock[k]-n end
        return {}
    end)
    bind(log,"ConsumeEscrow",noop)
    SpawnPrefab=item
    TheSim={FindEntities=function(_,x,y,z,radius,must)
        return must and must[1]=="king" and {item("pigking")} or {}
    end}
    local society=TheWorld.components.pal_society
    society.tribute_weeks,society.tribute_crates,society.tribute_redeemed={},{},{}
    local player={userid="sim",components={inventory={GiveItem=noop}},Transform={GetWorldPosition=function()return 0,0,0 end}}
    local function tribute(category)
        local id=category..GetTime()
        local crate=item("pc_tribute_crate")
        crate._pal_tribute={category=category,id=id,owner="sim",base="camp"}
        crate.components.inventoryitem={GetGrandOwner=function()return player end}
        society.tribute_crates[id]=true
        return S.world_loop.SubmitTribute(player,crate)
    end
    local furnace=require("components/pal_furnace")
    bind(log,"Available",function(_,_,k)return stock[k] or 0 end)
    local function recipe()
        return furnace.Recipe({selected_recipe="ley",Sources=function()return {{base=base}} end})
    end
    -- Ask the real kitchen which resources it would withdraw.
    local field=require("palcraft/field_skills")
    local ingredients
    local extract=log.Extract
    log.Extract=function(_,cost)ingredients=cost end
    local cook={components={pal_worker={base=base.inst,CancelJob=noop,SetStatus=noop}}}
    field.Cook(cook,{components={stewer={IsCooking=no},container={slots={}}}},0)
    log.Extract=extract
    -- A native pot already advances by one second per second. Measure the
    -- worker's extra progress through the actual station and recipe handler.
    local extra=0
    local pot={components={stewer={IsCooking=yes,LongUpdate=function(_,dt)extra=extra+dt end}}}
    local function cookClock(speed)
        extra=0
        assert(field.Cook(cook,pot,speed))
        return 1+extra
    end
    local mealProbe=item("meatballs")
    mealProbe.AddTag,mealProbe.PushEvent=noop,noop
    mealProbe.components.perishable={GetPercent=function()return 1 end,SetPercent=noop}
    field.TagAroma(mealProbe,base)
    local function garden()
        local count=0
        local spawn=SpawnPrefab
        SpawnPrefab=function(id)
            if id=="flower" then count=count+1 end
            return item(id)
        end
        field.TendGarden(workers.apiary,player)
        SpawnPrefab=spawn
        return count
    end
    bind(S.rules,"SafeGround",yes)
    Vector3=function(x,y,z)return {x=x,y=y,z=z,Get=function()return x,y,z end} end
    bind(access,"CanShare",yes)
    local function rest()
        local dummy={IsValid=yes,GetDistanceSqToInst=function()return 0 end,components={
            pal_companion={AddMood=noop},combat={},health={IsDead=no,maxhealth=1,
                DoDelta=function(h,n)h.gain=n end}}}
        local rest=require("components/pal_rest")
        local bed=setmetatable({inst=base.inst,improved=true,arrivals={},sleepers={[dummy]={progress=0,phase=0}}},rest)
        TheWorld.state.isnight,TheWorld.state.timeinphase=true,1
        bed:Tick(0)
        TheWorld.state.isnight=false
        return dummy.components.health.gain
    end
    return {base=base,vein=vein(stock),tribute=tribute,recipe=recipe,restore=restore,cookClock=cookClock,
        ingredients=ingredients,garden=garden,rest=rest,aroma=mealProbe.components.perishable.localPerishMultiplyer}
end

local core=require("palcraft/pal_alife_core")
local policy=require("palcraft/pal_alife_policies")

-- Survey rates include travel. Accumulate fractional work per worker, then
-- let the economy apply shared freight, recipe and stock constraints once.
function M.sleep(ledger,lines,pending,world,start)
    ledger.time=start
    for role,line in pairs(lines) do
        local g=line.p.components.pal_genetics
        for i=1,line.n do
            local id=role..":"..i
            local a=ledger.agents[id]
            if not a then
                a={id=id,role=role,stationary=true,state="working",capacity=math.huge,
                    durations={working=policy.HALF},meta={species=g.species,gear=g.gear,abilities=g.abilities}}
                ledger.agents[id]=a
            end
            a.rate=line.daily*core.EFFICIENCY_FACTOR
        end
        pending[role]=0
    end
    local function settle(a)
        pending[a.role]=pending[a.role]+a.credit
        a.credit=0
        return true
    end
    policy.StepLedger(ledger,policy.HALF,{world=world,step=policy.HALF,collect=settle,station=settle})
end
return M
