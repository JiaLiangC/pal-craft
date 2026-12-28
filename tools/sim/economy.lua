local runtime=require("camp_runtime")
local M={}
-- Bare daily throughput at work=1 is an input from a map/route survey.
local jobs={
    {"chop","pigman","log",12,"work_chant","forest_foreman","lumber_pro"},
    {"harvest","bunnyman","produce",24,"replant","moon_gardener","flower_veil"},
    {"kindle","firehound","meatballs",8,"hearth_cook","hearth_chef","frugal"},
    {"mine","rocky","rocks",8,"rock_smash","rock_miner","lumber_pro"},
    {"apiary","bee","honey",4,"honey_tend","apiary_steward","flower_veil"},
    {"haul","beefalo","cargo",48,"bulk_haul","caravan_leader","swift_foot"},
}
local function period(day, season, meals)
    return {first=day,season=season,opening=meals,cooked=0,foodUsed=0,waste=0,tributeMeals=0,missing=0,
        offered=0,received=0,storageLimited=0,haulLimited=0}
end
local function simulate(S,c,bare,offline,horizon)
    local level=S.number(c.level,5,1,5)
    local workers=S.tuning.BASE_LEVELS[level].workers
    local dst=S.dst
    local bonuses={}
    for _,d in ipairs(S.district.Districts) do
        if not bare and (not c.districts or c.districts[d.id]) then
            for k,v in pairs(d.bonuses) do bonuses[k]=v end
        end
    end
    local crew,lines={},{}
    local ledger={agents={}}
    local stock={log=24,rocks=16,honey=10,charcoal=40,gold=0,meatballs=40,produce=24,
        nightmarefuel=20,livinglog=10,pc_ley_essence=0,capacity=S.number(c.capacity,5000,40,100000)}
    for k,v in pairs(c.initial or {}) do assert(stock[k] and k~="capacity") stock[k]=S.number(v,0,0,100000) end
    local count=0
    local meat=S.number(c.meatPerDay,12,0,1000)
    local greenhouse=S.number(c.winterFarm,0.5,0,1)
    for i,job in ipairs(jobs) do
        local role,id,key,rate,skill,branch,trait=unpack(job)
        local n=math.floor(S.number((c.staff or {})[role],math.floor((workers+6-i)/6),0,workers))
        count=count+n
        local form=(c.petLevel or 20)>=12 and ((c.forms or {})[role] or branch) or nil
        local p=S.pet({species=id,level=c.petLevel,form=form,offset=(c.offsets or {})[role],
            gear="pc_precision_gear",traits={trait,"gourmet"},skills={skill}},i,bare,true)
        -- Farm plants and bee boxes are the same proximity test as ecology.Context.
        if trait=="flower_veil" then p.pal_world_context={flower_area=c.flowerArea~=false} end
        if n>0 then crew[role]=p end
        lines[role]={p=p,n=n,key=key,rate=S.number((c.rates or {})[role],rate,0,100)}
    end
    assert(count>0 and count<=workers,"invalid staffing")
    local rt=runtime.open(S,stock,crew)
    local surveyCookClock=rt.cookClock(1)
    local base,v=rt.base,rt.vein
    base.district_cache={bonuses=bonuses}
    local function bonus(k)return S.district.GetBonus(base,k) end
    local out={days={},seasons={},horizon=horizon,jobs={},workers=count,crates=0,waste=0,cooked=0,missing=0,gross=0,offTicks=0,
        repairs=0,regens=0,peakWeek=0,riftEvents=0,foodUsed=0,work=0}
    local flow=period(1,nil,stock.meatballs)
    local limits={kitchen=0,produce=0,meat=0,storage=0,unfed=0}
    out.flow,out.mealLimits=flow,limits
    out.shortHalves,out.longestShort=0,0
    local seasonFlow,streak=nil,0
    out.flowers,out.restFraction=0,rt.rest()
    local lots={{n=stock.meatballs,age=0}}
    local function consume(n)
        local need=n
        for _,batch in ipairs(lots) do
            local take=math.min(need,batch.n)
            batch.n=batch.n-take
            need=need-take
            if need<=0 then break end
        end
        stock.meatballs=math.max(0,stock.meatballs-(n-need))
        return need
    end
    local seasonIndex,seasonDay=1,1
    local food=dst.foods.meatballs
    local hunger=S.tuning.HUNGER_PER_DAY/food.hunger
    local dayUse={}
    for day=1,horizon do
        local season=dst.seasons[seasonIndex]
        if seasonDay==1 then
            seasonFlow=period(day,season.name,stock.meatballs)
            out.seasons[#out.seasons+1]=seasonFlow
        end
        local today=period(day,season.name,stock.meatballs)
        local winter,summer=season.name=="winter",season.name=="summer"
        local temperature=(c.temperatures or {})[season.name] or (winter and -10 or summer and 75 or 20)
        TheWorld.state={cycles=day-1,season=season.name,temperature=temperature,lunar_rift=day>=(c.riftDay or 71)}
        local spent=0
        local rift=TheWorld.state.lunar_rift and seasonDay==1
        local defense=S.world_loop.CheckRiftDefense(base.inst)
        if rift then out.riftEvents=out.riftEvents+1 end
        for half=1,2 do
            local step=(day-1)*2+half
            S.time=step*S.offscreen.HALF_DAY_SECONDS
            local asleep=math.floor(step*offline+1e-6)>math.floor((step-1)*offline+1e-6)
            if asleep then out.offTicks=out.offTicks+1 end
            for i=#lots,1,-1 do
                local batch=lots[i]
                batch.age=batch.age+season.decay/2*(1-bonus("aroma_chance")*(1-rt.aroma))
                if batch.age>=food.days then
                    out.waste=out.waste+batch.n
                    today.waste=today.waste+batch.n
                    stock.meatballs=math.max(0,stock.meatballs-batch.n)
                    table.remove(lots,i)
                elseif batch.n==0 then table.remove(lots,i) end
            end
            local feed=count*hunger/2
            local fed=stock.meatballs>=feed
            local pending={}
            for _,job in ipairs(jobs) do
                local role=job[1]
                local line=lines[role]
                local p=line.p
                p.components.pal_genetics.career.meal_day=fed and day-1 or nil
                local stats=S.growth.GetStats(p,role)
                local boost=role=="haul" and bonus("urgent_speed") or role=="chop" and crew.haul and bonus("loading_speed") or 0
                local speed=S.growth.WorkSpeed(stats,1+boost)
                local clock=role=="kindle" and rt.cookClock(speed) or nil
                local throughput=clock and clock/surveyCookClock or speed
                if step==1 and line.n>0 then
                    out.jobs[role]={aptitude=stats.aptitude,index=stats.work_index,base=stats.base_work,speed=speed,
                        throughput=throughput,clock=clock,baseClock=clock and rt.cookClock(stats.base_work)}
                end
                local rate=line.rate*throughput
                if temperature<=0 and role=="apiary" then rate=0 end
                if temperature<=0 and role=="harvest" then rate=rate*greenhouse end
                if rift and half==1 and role=="harvest" and #defense.guards==0 then rate=0 end
                if fed then out.work=out.work+line.n*speed end
                line.daily=fed and rate or 0
                pending[role]=line.n*line.daily/2
            end
            if asleep then runtime.sleep(ledger,lines,pending,TheWorld.state,S.time-S.offscreen.HALF_DAY_SECONDS) end
            local need=feed
            local short=consume(need)
            spent=spent+need
            out.foodUsed=out.foodUsed+need-short
            out.missing=out.missing+short
            today.foodUsed=today.foodUsed+need-short
            today.missing=today.missing+short
            if short>1e-8 then
                streak=streak+1
                out.firstShort=out.firstShort or day
                out.shortHalves=out.shortHalves+1
                out.longestShort=math.max(out.longestShort,streak)
            else streak=0 end
            local cargo=crew.haul and pending.haul or math.huge
            for _,role in ipairs({"harvest","chop","mine","apiary"}) do
                local key=lines[role].key
                -- Attribute each constrained unit once: space first, then the
                -- remaining shared transport budget in normal delivery order.
                local room=math.min(pending[role],math.max(0,stock.capacity-stock[key]))
                local amount=math.min(room,cargo)
                today.offered=today.offered+pending[role]
                today.storageLimited=today.storageLimited+(pending[role]-room)
                today.haulLimited=today.haulLimited+(room-amount)
                today.received=today.received+amount
                cargo=cargo-amount
                stock[key]=stock[key]+amount
                out.gross=out.gross+amount
                if role=="mine" then stock.gold=stock.gold+amount*(c.goldPerRock or 0.05) end
                if role=="apiary" and amount>0 and not asleep then out.flowers=out.flowers+rt.garden() end
            end
            local target=math.min(stock.capacity,c.mealTarget or count*4)
            local recipe=rt.ingredients
            local expiring=0
            for _,batch in ipairs(lots) do
                if batch.age>food.days*.75 then expiring=expiring+batch.n end
            end
            local freshGap=S.logistics.FreshMealGap(target,stock.meatballs,expiring)
            local wanted=math.floor(math.max(freshGap,target-stock.meatballs))
            local produce=stock.produce/recipe.berries
            local protein=meat/2/recipe.smallmeat
            local space=stock.capacity-stock.meatballs
            local possible=math.min(pending.kindle,produce,protein,space)
            local cooked=math.max(0,math.floor(math.min(possible,wanted)))
            if cooked<wanted then
                local cause=not fed and "unfed" or possible==space and "storage" or
                    possible==protein and "meat" or possible==produce and "produce" or "kitchen"
                limits[cause]=limits[cause]+1
            end
            stock.produce=stock.produce-recipe.berries*cooked
            stock.meatballs=stock.meatballs+cooked
            out.cooked=out.cooked+cooked
            today.cooked=today.cooked+cooked
            lots[#lots+1]={age=0,n=cooked}
            local fuel=temperature<=0 and 2 or temperature>=70 and 1 or 0
            local burn=math.min(stock.log,fuel)
            stock.log=stock.log-burn
            stock.charcoal=math.max(0,stock.charcoal-(fuel-burn))
            if crew.mine and (c.vein or level==5 and c.vein~=false) then
                if v.due and v.due<=GetTime() then
                    v.due=nil
                    v:timerdone({name="pal_vein_regrow"})
                    if v.components.workable:CanBeWorked() then out.regens=out.regens+1 end
                end
                if v.components.workable:CanBeWorked() and fed then v:mine() end
                if v.durability<=70 and not asleep then
                    local recipe=rt.recipe()
                    if recipe and crew.kindle and S.logistics.Extract({},recipe.cost) then
                        out.smeltSeconds=(out.smeltSeconds or 0)+recipe.seconds*(1-bonus("smelt_time_reduction"))
                        stock[recipe.output]=stock[recipe.output]+1
                        local before=v.durability
                        v:periodic()
                        if v.durability>before then out.repairs=out.repairs+1 end
                    end
                end
            end
        end
        if level>=2 and crew.haul and c.tribute~=false then
            for _,category in ipairs({"timber","meals","honey_ore"}) do
                local def=S.world_loop.TributeCategories[category]
                local ok=true
                for k,n in pairs(def.cost) do if stock[k]<n+(k=="meatballs" and count*3*hunger or 0) then ok=false end end
                if ok and rt.tribute(category) then
                    out.crates=out.crates+1
                    for k,n in pairs(def.cost) do
                        if k=="meatballs" then today.tributeMeals=today.tributeMeals+n-consume(n)
                        else stock[k]=stock[k]-n end
                    end
                end
            end
        end
        out.peakWeek=math.max(out.peakWeek,S.world_loop.GetTributeWeek("sim").count)
        dayUse[day]=spent
        local avg=(spent+(dayUse[day-1] or 0)+(dayUse[day-2] or 0))/math.min(day,3)
        local days=stock.meatballs/math.max(0.01,avg)
        local fuel=stock.log+stock.charcoal
        for _,key in ipairs({"cooked","foodUsed","waste","tributeMeals","missing","offered","received","storageLimited","haulLimited"}) do
            seasonFlow[key]=seasonFlow[key]+today[key]
            flow[key]=flow[key]+today[key]
        end
        seasonFlow.last,seasonFlow.closing,seasonFlow.complete=day,stock.meatballs,seasonDay==season.days
        assert(math.abs(today.opening+today.cooked-today.foodUsed-today.waste-today.tributeMeals-stock.meatballs)<1e-6,
            "meal balance mismatch at day "..day)
        out.days[day]={day=day,season=season.name,temperature=temperature,wood=stock.log,stone=stock.rocks,
            cooked=today.cooked,foodUsed=today.foodUsed,missing=today.missing,waste=today.waste,
            tributeMeals=today.tributeMeals,haulLimited=today.haulLimited,storageLimited=today.storageLimited,
            meals=stock.meatballs,honey=stock.honey,fuel=fuel,gold=stock.gold,durability=v.durability,
            winter=math.min(days,fuel/4),summer=math.min(days,fuel/2),gross=out.gross,rift=rift}
        seasonDay=seasonDay+1
        if seasonDay>season.days then seasonDay=1 seasonIndex=seasonIndex % #dst.seasons + 1 end
    end
    flow.last,flow.closing=horizon,stock.meatballs
    out.wasteRate=out.waste/math.max(1,out.cooked+((c.initial or {}).meatballs or 40))
    rt.restore()
    return out
end
function M.run(S,c)
    local horizon=S.number(c.days,100,1,1000)
    assert(horizon%1==0,"economy days must be a whole number")
    local result=simulate(S,c,false,S.number(c.offline,0.5,0,1),horizon)
    local online=simulate(S,c,false,0,horizon)
    local bare=simulate(S,c,true,0,horizon)
    result.online=online.gross
    result.onlineCurve={}
    for i,d in ipairs(online.days) do result.onlineCurve[i]=d.gross end
    result.delta=result.gross-online.gross
    result.efficiency=online.work/math.max(1,bare.work)
    result.yieldRatio=online.gross/math.max(1,bare.gross)
    return result
end
return M
