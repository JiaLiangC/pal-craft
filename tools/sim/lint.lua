local M={}
local combat=require("combat")
local fmt=string.format

-- Use the actual owner-assist gate and ordered mode switch, not a preselected
-- damage target. The pressure builds are probes, not the default team.
local function dutySweep(S)
    local result={protect=0,workers=0,workingHits=0,rows={},pressure={}}
    for _,id in ipairs(S.species.Ordered) do
        local def=S.species.Get(id)
        local attack="instinct_strike"
        if not S.skills.Compatible({species=id,stage="morphed",level=5},attack) and def.can_fight then
            attack=S.skills.DefaultSkillFor(id,"stage1")
        end
        local party={{species=id,level=5,skills={attack}}}
        local guard=combat.encounter(S,{boss="deerclops",scenario="protect"},party,true,false)
        local a=guard.actors[2]
        local row={species=id,damage=a.damage,skillHits=a.skillHits,mode=a.mode,skill=a.skillHits>0 and attack or nil}
        if a.skillHits>0 and a.damage>0 then result.protect=result.protect+1 end
        if def.cargo>0 then
            local farm=combat.encounter(S,{boss="deerclops",scenario="farm"},party,true,false)
            result.workers=result.workers+1
            row.farmDamage=farm.pets
            if farm.pets>0 then result.workingHits=result.workingHits+1 end
        end
        result.rows[#result.rows+1]=row
    end
    local function probe(row,conf)
        local party={row}
        local full=combat.encounter(S,conf,party,true,false)
        local bare=combat.encounter(S,conf,party,true,true)
        result.pressure[row.form]={sustain=full.pets/bare.pets,burst=full.burst/bare.burst,dps=full.pets/60}
    end
    for _,form in ipairs({"hearth_chef","ash_hound"}) do
        probe({species="firehound",form=form,gear="pc_void_fang",traits={"glutton","tough_claws"},
            skills={"void_raid","despair_hammer","firestorm"}},{boss="deerclops",scenario="protect"})
    end
    probe({species="mole",form="vein_seeker",offset=-20,gear="pc_void_fang",traits={"glutton","lunar_grace"},
        skills={"void_raid","abyss_devour"}},{boss="mutateddeerclops",scenario="protect",fullmoon=true})
    return result
end

-- Optional longer sequence audit. The normal grid measures a single hit;
-- these pair the actual same-form, same-offset encounters for 60 seconds.
local function sequenceAudit(S,ids,level,moon)
    assert(level==1 or level==5 or level==11 or level==20,"choose sequence level 1, 5, 11 or 20")
    local out={tested=0,excess=0,sustain=0,burst=0,level=level,moon=moon}
    local pools={
        {"void_raid","despair_hammer","abyss_devour","firestorm","flame_combo","instinct_strike"},
        {"enlightened_beam","lunar_stomp","crystal_burst","cold_breath","ice_shatter","instinct_strike"},
        {"void_raid","despair_hammer","firestorm","ice_shatter","pack_pounce","flame_combo","instinct_strike"},
    }
    local function compare(row,boss)
        local conf={boss=boss,scenario="protect",fullmoon=moon}
        local full=combat.encounter(S,conf,{row},true,false)
        local bare=combat.encounter(S,conf,{row},true,true)
        assert(bare.pets>0 and bare.burst>0,"missing baseline: "..row.species)
        local sustain,burst=full.pets/bare.pets,full.burst/bare.burst
        out.tested=out.tested+1
        if sustain>S.tuning.COMBAT_SUSTAIN_CAP+1e-7 or burst>S.tuning.COMBAT_BURST_CAP+1e-7 then out.excess=out.excess+1 end
        if sustain>out.sustain then
            out.sustain=sustain
            out.worst=table.concat({row.species,row.form or "base",row.offset,boss,table.concat(row.skills,"+")}," / ")
        end
        out.burst=math.max(out.burst,burst)
    end
    for _,id in ipairs(S.species.Ordered) do
        local def=S.species.Get(id)
        if def.can_fight then
            for _,form in ipairs(level==20 and def.forms or {{}}) do
                for i,pool in ipairs(pools) do
                    local row={species=id,level=level,form=form.id,stage=level==20 and "ascended" or level==1 and "stage1" or "morphed",
                        gear=i==2 and "pc_lunar_blade" or "pc_void_fang",traits={"glutton",moon and "lunar_grace" or "tough_claws"},skills={}}
                    for _,skill in ipairs(pool) do
                        if S.skills.Compatible(row,skill) and #row.skills<S.skills.SlotCount(row) then row.skills[#row.skills+1]=skill end
                    end
                    for _,offset in ipairs({-20,0,20}) do
                        row.offset=offset
                        for _,boss in ipairs(ids) do compare(row,boss) end
                    end
                end
            end
        end
    end
    return out
end

-- Cross product for individual skill hits. Reject illegal role combinations
-- before damage calculation. Sustained measurements use the event loop below.
local function sweep(S,ids)
    local rows={tested=0,legal=0,hits=0,peak=0,branches=0}
    local targets={}
    for _,id in ipairs(ids) do
        local b=S.dst.bosses[id]
        targets[id]={prefab=id,planar_defense=b.defense,faction=b.faction}
    end
    local get=S.growth.GetStats
    S.growth.GetStats=function(p)return p.stats end
    for _,id in ipairs(S.species.Ordered) do
        local stages={{"stage1",1},{"morphed",5}}
        for _,form in ipairs(S.species.Get(id).forms) do
            stages[#stages+1]={"evolved",12,form.id}
            stages[#stages+1]={"ascended",20,form.id}
            rows.branches=rows.branches+1
        end
        for _,stage in ipairs(stages) do
            for _,gear in ipairs(S.gear.Ordered) do
                local p,g=S.pet({species=id,stage=stage[1],level=stage[2],form=stage[3],gear=gear},1,false)
                for _,key in ipairs(S.skills.Ordered) do
                    rows.tested=rows.tested+#ids
                    local skill=S.skills.Skills[key]
                    if S.skills.Compatible(p,key) then
                        rows.legal=rows.legal+#ids
                        g.skills={key}
                        g.career.mode=skill.category=="life" and "work" or "combat"
                        p.stats=get(p)
                        local profile=p.stats.aptitude
                        assert(profile.production+profile.combat+profile.support==200,"budget overflow")
                        assert(p.stats.work>0 and p.stats.health>0,"invalid stats")
                        if skill.power then
                            for _,target in ipairs(ids) do
                                local damage=S.combat.ComputeDamage(p,targets[target],p.pal_species.damage/(skill.hits or 1),key)
                                local ratio=damage*(skill.hits or 1)/p.stats.base_damage
                                rows.hits=rows.hits+1
                                if ratio>rows.peak then
                                    rows.peak=ratio
                                    rows.example=table.concat({id,stage[3] or stage[1],gear,key,target}," / ")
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
    out.duty=dutySweep(S)
    local duty=out.duty
    local legal=duty.protect==26 and duty.workingHits==0
    for _,row in ipairs(duty.rows) do
        if row.species=="butterfly" and (row.damage~=0 or row.mode~="work") then legal=false end
    end
    check(legal and "PASS" or "FAIL","农忙与护主",
        fmt("护主实击 %d / %d 种，农忙出手 %d / %d 种",duty.protect,#duty.rows,duty.workingHits,duty.workers))
    for _,id in ipairs({"hearth_chef","ash_hound","vein_seeker"}) do
        local r=duty.pressure[id]
        local alert=r.sustain>S.tuning.COMBAT_SUSTAIN_CAP or r.burst>S.tuning.COMBAT_BURST_CAP
        local note=id=="vein_seeker" and "满月双招对晶化巨鹿" or "双攻击特性与三招对独眼巨鹿"
        check(alert and "WARN" or "PASS","极端单宠 / "..id,
            fmt("%s，60 秒 %.3f×，前 6 秒 %.3f×，DPS %.2f",note,r.sustain,r.burst,r.dps))
    end
    if c.sequenceLevel then
        local seq=sequenceAudit(S,ids,c.sequenceLevel,c.fullmoon==true)
        out.sequence=seq
        check(seq.excess==0 and "PASS" or "FAIL","轮转压力",
            fmt("校验 %d 组，超限 %d，最高持续 %.3f×、爆发 %.3f×",seq.tested,seq.excess,seq.sustain,seq.burst))
    end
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
    check(out.grid.peak>S.tuning.COMBAT_BURST_CAP+1e-9 and "FAIL" or "PASS","单技能极值",fmt("%.2f× 同级裸攻，含位面与克制，%s",out.grid.peak,out.grid.example))
    local floors=c.floors or {15,45,30,30}
    for _,id in ipairs(ids) do
        local b=S.dst.bosses[id]
        local party=S.defaultParty(b.faction=="shadow")
        local conf={boss=id,dodge=c.dodge}
        local fight=combat.encounter(S,conf,party,false,false)
        local share=fight.actors[1].damage/(fight.actors[1].damage+fight.pets)
        local fast=fight.win and fight.time<floors[b.tier]
        local detail=fmt("%s %.1fs，主角 %.1f%%，预警线 %gs",fight.win and "击杀" or "未击杀",fight.time,100*share,floors[b.tier])
        if fast then
            -- Bound the effect of adding pets without giving either side a
            -- luckier dodge series. Never suppress the original warning.
            local clean={boss=id,dodge=1,aoeExposure=0}
            local solo=combat.encounter(S,clean,{},false,false,false,1)
            local group=combat.encounter(S,clean,party,false,false,false,1)
            local soloFast=solo.win and solo.time<floors[b.tier]
            detail=detail..fmt("；无伤单刷 %s / 带宠 %s%s",
                solo.win and fmt("%.1fs",solo.time) or "未击杀",group.win and fmt("%.1fs",group.time) or "未击杀",
                soloFast and "（单刷也偏快）" or "")
        end
        check(share<0.35 and "FAIL" or (fast or not fight.win) and "WARN" or "PASS","讨伐 / "..id,detail)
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
