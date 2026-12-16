local M={}
-- Interrogate the actual nursery decision boundaries with a controlled RNG.
-- Stub persistence, inventory and scheduling, keeping Begin's roll and costs.
local function breeding(S,n,advanced,gem,parents,shiny)
    local nursery=require("components/pal_nursery")
    local a={species="firehound",owner="sim",id="a",shiny=parents>=1}
    local b={species="icehound",owner="sim",id="b",shiny=parents>=2}
    local function noop() end
    local player={userid="sim",GetDistanceSqToInst=function()return 0 end}
    local obj=setmetatable({inst={components={container={Close=noop}}},id="test",selection={},
        Parents=function()return a,b,"hound",advanced,gem end,Refresh=noop,
        Schedule=function(self,t)self.duration=t end},nursery)
    local log,rec=S.logistics,S.record
    local extract,consume,new,validate,rng=log.Extract,log.ConsumeEscrow,rec.New,rec.Validate,math.random
    local cost
    log.Extract=function(_,c)cost=c return {} end
    log.ConsumeEscrow=noop
    rec.New=function(id,_,args)return {species=id,shiny=args.roll.shiny} end
    rec.Validate=function(o)return o end
    TheWorld.components.pal_society.RecordMutation=noop
    local function probe(x,misses)
        obj.offspring=nil
        obj.Misses=function()return misses end
        math.random=function()return x end
        assert(obj:Begin(player))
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
    log.Extract,log.ConsumeEscrow,rec.New,rec.Validate,math.random=extract,consume,new,validate,rng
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
