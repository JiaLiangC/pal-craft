local M={}
-- Interrogate the actual nursery decision boundaries with a controlled RNG.
-- Use real v4 parents, slot checks and payment. Only the timer and society
-- bookkeeping are simulated; each probability probe gets a fresh payment.
local function breeding(S,n,advanced,gem,parents,shiny)
    local nursery=require("components/pal_nursery")
    local inventory=require("supply_runtime")
    local function noop() end
    local player={userid="sim",GetDistanceSqToInst=function()return 0 end,IsValid=function()return true end}
    local station=inventory.store("pc_dark_terminal")
    station.components.pal_base_terminal={inst=station,id="sim",owner=player.userid,radius=16}
    S.registry.AddBase(station)
    local inst,bag=inventory.store("pc_flesh_nursery")
    inst.ListenForEvent=noop
    local obj=nursery(inst)
    inst.components.pal_nursery=obj
    obj.owner=player.userid
    obj.Schedule=function(self,t)self.duration=t end
    for slot,species in ipairs({"firehound","icehound"}) do
        local ball=inventory.portion(1,"pc_pal_sphere")
        local roll={nature="steady",abilities={"swift_foot"},shiny=parents>=slot}
        local parent=assert(S.record.New(species,player.userid,{id="parent"..slot,roll=roll}))
        ball.components.pal_capture={record=parent}
        assert(bag:GiveItem(ball,slot))
    end
    local rng=math.random
    local cost
    TheWorld.components.pal_society.RecordMutation=noop
    local function probe(x,misses)
        obj.offspring=nil
        bag.canbeopened=true
        local ingredient=inventory.portion(advanced and 1 or 3,advanced and "royal_jelly" or "honey")
        assert(bag:GiveItem(ingredient,3))
        local catalyst=gem and inventory.portion(1,"opalpreciousgem")
        if catalyst then assert(bag:GiveItem(catalyst,4)) end
        obj.Misses=function()return misses end
        math.random=function(a,b)
            if a then return b and rng(a,b) or rng(a) end
            return x
        end
        assert(obj:Begin(player))
        assert(not ingredient:IsValid() and (not catalyst or not catalyst:IsValid()),"unpaid nursery result")
        cost={[ingredient.prefab]=ingredient.components.stackable:StackSize()}
        if catalyst then cost[catalyst.prefab]=1 end
        if shiny then return obj.offspring.shiny end
        return obj.offspring.species=="frostfirehound"
    end
    local lo,hi,pity=0,1
    for _=1,48 do
        local mid=(lo+hi)/2
        if probe(mid,0) then lo=mid else hi=mid end
    end
    if not shiny then
        for i=1,100 do if probe(1-1e-12,i-1) then pity=i break end end
    end
    math.random=rng
    S.registry.RemoveBase(station)
    assert(lo>0,"unreachable breeding outcome")
    local sum,hist=0,{}
    for _=1,n do
        local k=1
        while k~=pity and rng()>=lo do k=k+1 end
        sum=sum+k
        hist[k]=(hist[k] or 0)+1
    end
    for i=1,math.max(1,pity or 1) do hist[i]=hist[i] or 0 end
    local avg=sum/n
    for key,v in pairs(cost) do cost[key]=v*avg end
    return {attempts=avg,days=avg*obj.duration/S.dst.day,cost=cost,pity=pity,probability=lo,histogram=pity and hist or nil}
end

function M.run(S,c)
    local n=math.floor(S.number(c.samples,10000,1,100000))
    local hp=S.number(c.hp,0.3,0,1)
    local cap=require("components/pal_capture")
    local out={samples=n,rows={},balls={}}
    for id in pairs(S.tuning.SPHERES) do table.insert(out.balls,id) end
    table.sort(out.balls)
    local parents=S.number(c.shinyParents,1,0,2)
    for _,species in ipairs(S.species.Ordered) do
        local d=S.species.Get(species)
        local target={components={},pal_fed=c.fed,wet=c.wet or c.rain,HasTag=function()return false end,
            pal_world_context={night=c.night,dusk=c.dusk,cave=c.cave,moonisland=c.moonisland,fullmoon=c.fullmoon,rain=c.rain},
            sg={HasStateTag=function(_,tag)return c.status==tag end}}
        local row={species=species,cells={}}
        for _,ball in ipairs(out.balls) do
            local obj=setmetatable({inst={prefab=ball}},cap)
            local ok,why=obj:CanCaptureKind(d,{owner="sim"})
            local cell={ball=ball,rate=0,chance=0}
            if d.bred_only then cell.reason="仅繁育"
            elseif not ok then cell.reason=why
            else
                local p=S.record.Chance(hp,S.rules.StatusMultiplier(target),
                    S.tuning.CAPTURE_BASE*obj:CaptureMultiplier(target,d),S.tuning.CAPTURE_CAP)
                local successes=0
                for _=1,n do if math.random()<p then successes=successes+1 end end
                cell.rate,cell.chance=successes/n,p
                if p>0 then
                    cell.balls,cell.sanity,cell.cost=1/p,S.tuning.CAPTURE_SANITY_COST/p,{}
                    local function expand(id,count)
                        local sphere=S.tuning.SPHERES[id]
                        if not sphere then cell.cost[id]=(cell.cost[id] or 0)+count return end
                        for _,pair in ipairs(sphere.cost) do expand(pair[1],count*pair[2]) end
                    end
                    expand(ball,cell.balls)
                end
            end
            table.insert(row.cells,cell)
        end
        table.insert(out.rows,row)
    end
    out.breeding={basicShiny=breeding(S,n,false,false,parents,true),advancedShiny=breeding(S,n,true,false,parents,true),
        hybrid=breeding(S,n,true,false,parents,false),gem=breeding(S,n,true,true,parents,false)}
    return out
end
return M
