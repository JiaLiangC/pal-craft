local M={}
local combat=require("combat")
local fmt=string.format

-- Cross product for individual skill hits. Reject illegal role combinations
-- before damage calculation. Sustained measurements use the event loop below.
local function sweep(S,ids)
    local rows={tested=0,legal=0,hits=0,peak=0}
    local targets={}
    for _,id in ipairs(ids) do
        local b=S.dst.bosses[id]
        targets[id]={prefab=id,planar_defense=b.defense,faction=b.faction}
    end
    local get=S.growth.GetStats
    S.growth.GetStats=function(p)return p.stats end
    for _,id in ipairs(S.species.Ordered) do
        for _,stage in ipairs({{"stage1",1},{"morphed",5},{"evolved",12},{"ascended",20}}) do
            for _,gear in ipairs(S.gear.Ordered) do
                local p,g=S.pet({species=id,stage=stage[1],level=stage[2],gear=gear},1,false)
                for _,key in ipairs(S.skills.Ordered) do
                    rows.tested=rows.tested+#ids
                    local skill=S.skills.Skills[key]
                    if S.skills.Compatible(p,key) then
                        rows.legal=rows.legal+#ids
                        g.skills={key}
                        g.career.mode=skill.category=="life" and "work" or "combat"
                        p.stats=get(p)
                        assert(p.stats.work>0 and p.stats.health>0,"invalid stats")
                        if skill.power then
                            for _,target in ipairs(ids) do
                                local damage=S.combat.ComputeDamage(p,targets[target],p.pal_species.damage/(skill.hits or 1),key)
                                local ratio=damage*(skill.hits or 1)/p.stats.base_damage
                                rows.hits=rows.hits+1
                                if ratio>rows.peak then
                                    rows.peak=ratio
                                    rows.example=table.concat({id,stage[1],gear,key,target}," / ")
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    S.growth.GetStats=get
    return rows
end

function M.run(S,c)
    combat.prepare(S)
    local out={checks={},summary={PASS=0,WARN=0,FAIL=0}}
    local function check(status,name,msg)
        table.insert(out.checks,{status=status,name=name,detail=msg})
        out.summary[status]=out.summary[status]+1
    end
    local ids={}
    for id in pairs(S.dst.bosses) do table.insert(ids,id) end
    table.sort(ids)
    TheWorld.state={cycles=0}
    out.grid=sweep(S,ids)
    local hp,atk=0,0
    for _,d in pairs(S.species.All) do
        if d.tier~=4 then hp=math.max(hp,d.health) atk=math.max(atk,d.damage) end
    end
    for _,id in ipairs(S.species.Ordered) do
        local d=S.species.Get(id)
        if d.tier==4 then
            check((d.health>hp or d.damage>atk) and "FAIL" or "PASS","白值 / "..id,
                fmt("生命 %g / 攻击 %g，老宠单项上限 %g / %g",d.health,d.damage,hp,atk))
        end
    end
    check(out.grid.peak>2.8 and "WARN" or "PASS","单技能极值",fmt("%.2f× 同级裸攻，含位面与克制，%s",out.grid.peak,out.grid.example))
    local floors=c.floors or {15,45,30,30}
    for _,id in ipairs(ids) do
        local b=S.dst.bosses[id]
        local party=S.defaultParty(b.faction=="shadow")
        local conf={boss=id,dodge=c.dodge}
        local fight=combat.encounter(S,conf,party,false,false)
        local share=fight.actors[1].damage/(fight.actors[1].damage+fight.pets)
        local fast=fight.win and fight.time<floors[b.tier]
        check(share<0.35 and "FAIL" or (fast or not fight.win) and "WARN" or "PASS","讨伐 / "..id,
            fmt("%s %.1fs，主角 %.1f%%，预警线 %gs",fight.win and "击杀" or "未击杀",fight.time,100*share,floors[b.tier]))
        local full=combat.encounter(S,conf,party,true,false)
        local bare=combat.encounter(S,conf,party,true,true)
        local sustained,burst=full.pets/bare.pets,full.burst/bare.burst
        check((sustained>2.3 or burst>2.8) and "FAIL" or sustained<1.8 and "WARN" or "PASS",
            "同级倍率 / "..id,fmt("60 秒 %.3f×，前 6 秒 %.3f×",sustained,burst))
    end
    for _,id in ipairs({"pigman","beefalo","hound","bee","rocky"}) do
        local wins,total=0,0
        for _,boss in ipairs({"stalker_atrium","alterguardian_phase3"}) do
            local shadow=boss=="stalker_atrium"
            local party={S.full(id,shadow)}
            for _,ally in ipairs({"rocky","bee","hound"}) do
                if id~=ally and #party<3 then table.insert(party,S.full(ally,shadow)) end
            end
            for _=1,8 do
                local result=combat.encounter(S,{boss=boss,dodge=c.dodge},party,false,false)
                if result.win then wins=wins+1 end
                total=total+1
            end
        end
        check(wins==0 and "FAIL" or wins<total/2 and "WARN" or "PASS","老宠组队 / "..id,fmt("织影者与天体三阶段共胜 %d / %d 场",wins,total))
    end
    local e=require("economy").run(S,c.economy or {})
    check(e.efficiency>2.2 and "FAIL" or e.efficiency<1.8 and "WARN" or "PASS","营地工效",
        fmt("同级 %.3f×，受库存和运输限制后毛产量 %.3f×",e.efficiency,e.yieldRatio))
    local safe=e.peakWeek<=3
    for _,category in pairs(S.world_loop.TributeCategories) do
        local sum=0
        for _,v in pairs(category.cost) do sum=sum+v end
        if sum<=0 then safe=false end
        for _,id in ipairs(category.rewards) do
            if not S.tuning.SPHERES[id] or S.tuning.SPHERES[id].bosses_all then safe=false end
        end
    end
    for _,key in ipairs(S.world_loop.TributeBooks) do if (S.skills.Skills[key].tier or 1)>1 then safe=false end end
    check(safe and "PASS" or "FAIL","猪王贡箱",fmt("共 %d 箱，周峰值 %d 箱，检查投入与奖励等级",e.crates,e.peakWeek))
    local stress=require("economy").run(S,{meatPerDay=0,initial={nightmarefuel=0,meatballs=0}})
    check(e.regens>10+3*e.repairs and "FAIL" or "PASS","矿脉",fmt("再生 %d 次，精华维护 %d 次",e.regens,e.repairs))
    check(stress.cooked>0 and "FAIL" or (e.missing>0 or e.wasteRate>0.2) and "WARN" or "PASS","食物收支",
        fmt("缺 %.1f 份，浪费 %.1f%%，无肉场景产出 %d 份",e.missing,100*e.wasteRate,stress.cooked))
    return out
end
return M
