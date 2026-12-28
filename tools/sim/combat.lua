local M={}
local function noop() end
local warehouse=require("supply_runtime")
-- Keep nominally simultaneous timers together without rounding damage or
-- cooldowns. One nanosecond is well below DST's frame resolution.
local function stamp(t) return math.floor(t*1e9+.5)/1e9 end
local function basicAttack(a)
    a.attacks=a.attacks+1
    if GetTime()<6 then a.burstAttacks=a.burstAttacks+1 end
end
local function actor(name,hp,queue,trace)
    local a
    local h={currenthealth=hp,maxhealth=hp}
    function h:IsDead() return self.currenthealth<=0 end
    function h:IsInvincible() return false end
    function h:GetPercent() return self.currenthealth/self.maxhealth end
    function h:DoDelta(n,_,cause)
        local before=self.currenthealth
        self.currenthealth=math.max(0,math.min(hp,before+n))
        if n<=0 then return end
        local effective=self.currenthealth-before
        if cause=="pal_healing" or cause=="pal_honey_boost" then
            local caster=assert(trace.caster,"healing without a caster")
            caster.healing=caster.healing+effective
            caster.overheal=caster.overheal+n-effective
            a.received=a.received+effective
            if cause=="pal_honey_boost" then caster.honeyHealing=caster.honeyHealing+effective end
        elseif cause=="pal_bat_drain" or cause=="pal_lifesteal" or cause=="pal_gear_regen" then
            a.recovery=a.recovery+effective
        end
    end
    a={prefab=name,h=h,damage=0,burst=0,taken=0,skillHits=0,events={},casts={},attacks=0,burstAttacks=0,
        healing=0,honeyHealing=0,overheal=0,received=0,recovery=0,intercepts=0,components={health=h,
        combat={SetTarget=function(c,t)c.target=t end,CanTarget=function(_,t)return not t.h:IsDead() end}},
        Transform={GetWorldPosition=function() return 0,0,0 end}}
    function a:IsAsleep() return false end
    function a:IsInLimbo() return false end
    function a:GetDistanceSqToInst() return 0 end
    function a:IsValid() return true end
    function a:HasTag(k) return k==self.tag end
    function a:ListenForEvent(k,fn,src)
        local e=(src or self).events
        e[k]=e[k] or {}
        table.insert(e[k],fn)
    end
    function a:PushEvent(k,data)
        if k=="pal_skill_hit" then self.skillHits=self.skillHits+1 end
        if k=="pal_skill_used" then self.casts[data.skill]=(self.casts[data.skill] or 0)+1 end
        for _,fn in ipairs(self.events[k] or {}) do fn(self,data) end
    end
    function a:DoTaskInTime(dt,fn)
        -- A bloom schedules ticks on the patient, not on the caster.
        queue[#queue+1]={time=stamp(GetTime()+dt),fn=fn,caster=trace.caster}
    end
    return a
end

local function watchControl(S,target)
    local control={slowSeconds=0,interrupts=0,tauntHits=0}
    local since
    local function finish()
        if since then control.slowSeconds=control.slowSeconds+S.time-since end
        since=nil
    end
    target.components.locomotor={
        SetExternalSpeedMultiplier=function(_,_,key,factor)
            if key=="pal_slow" and factor<1 then since=since or S.time end
        end,
        RemoveExternalSpeedMultiplier=function(_,_,key)
            if key=="pal_slow" then finish() end
        end,
    }
    -- Count accepted hit-state transitions only. Never invent a stun duration,
    -- a missed attack or DPS for crowd control in a stationary simulation.
    target.sg={sg={states={hit=true}},currentstate={name="idle"},statemem={},GoToState=function(self,state)
        if self.sg.states[state] then
            self.currentstate,self.statemem={name=state},{}
            if state=="hit" then control.interrupts=control.interrupts+1 end
        end
    end}
    return control,finish
end

-- Constant world context within one encounter. All mutable combat buffs
-- remain in pal_combat; only immutable growth rows are cached.
local function encounter(S,c,party,bench,bare,trace,run)
    local dst=S.dst
    local id=c.boss or "dragonfly"
    local b=assert(dst.bosses[id] or dst.mobs[id],"unknown boss")
    local hero=assert(dst.heroes[c.hero or "wilson"])
    local weapon=assert(dst.weapons[c.weapon or "sword_lunarplant"])
    local armor=assert(dst.armor[c.armor or "armor_lunarplant"])
    local uses,durability=weapon.uses,armor.durability
    local dodge=S.number(c.dodge,0.8,0,1)
    -- Honey-saving rolls in the real supply code must not perturb the player's
    -- dodge series. Start each paired comparison at the same encounter seed.
    local seed=((S.cfg.seed or 42)+(run or 1)*65537)%2147483646+1
    local function attackRoll()
        if not run then return math.random() end
        seed=seed*48271%2147483647
        return seed/2147483647
    end
    local queue,pets,curve={},{},{}
    local attribution={}
    local boss=actor(id,bench and 1e12 or b.hp,queue,attribution)
    boss.tag,boss.faction,boss.planar_defense,boss.wet=dst.bosses[id] and "epic" or "hostile",b.faction,b.defense,c.rain
    if b.defense>0 then boss.components.planardefense={GetDefense=function()return b.defense end} end
    local control,finishControl=watchControl(S,boss)
    local owner=actor(c.hero or "wilson",hero.hp,queue,attribution)
    owner.userid,owner.tag="sim","player"
    local team={owner}
    S.time=0
    TheWorld.state={cycles=0,israining=c.rain,isnight=c.night,moonphase=c.fullmoon and "full" or nil,
        temperature=c.temperature or 20}
    local close=not bench and warehouse.open(S,c,owner)
    TheSim={FindEntities=function() return {boss} end}
    local registry=S.registry
    local previous=registry.Owned
    registry.Owned=function()
        local i=0
        return function() i=i+1 return pets[i] end
    end
    local genetics=require("components/pal_genetics")
    local companion=require("components/pal_companion")
    local scenario=c.scenario or "focus"
    assert(scenario=="focus" or scenario=="farm" or scenario=="protect","invalid combat scenario")
    local original=S.growth.GetStats
    local trigger=S.skills.TriggerSkill
    S.skills.TriggerSkill=function(inst,...)
        local previous=attribution.caster
        attribution.caster=inst
        local ok,value=trigger(inst,...)
        attribution.caster=previous
        return ok,value
    end
    S.growth.GetStats=function(a,role)
        if a==owner or a==boss then return end
        if not role and a.cached then return a.cached end
        return original(a,role)
    end
    local function receive(a,physical,planar)
        local before=a.h.currenthealth
        a.h:DoDelta(-physical-planar)
        local damage=before-a.h.currenthealth
        a.taken=a.taken+damage
        a:PushEvent("attacked",{attacker=boss,damage=damage})
    end
    for i,row in ipairs(party) do
        local p,g=S.pet(row,i,bare)
        if scenario~="focus" then
            g.career.mode=scenario=="farm" and "work" or p.pal_species.default_mode
            g.career.preset=scenario=="farm" and "camp" or "adventure"
            g.learned_skills=g.skills
        end
        local stats=original(p)
        local a=actor(row.species,stats.health,queue,attribution)
        a.tag,a.pal_species,a.components.pal_genetics="pal_companion",p.pal_species,g
        setmetatable(g,genetics)
        g.inst=a
        function g:RefreshStats() a.cached=original(a) end
        a.components.pal_companion={inst=a,owner="sim",GetOwnerPlayer=function()return owner end}
        a.components.pal_worker={followonly=scenario~="farm",CancelJob=noop,ExitRoutine=noop,
            Level=function(_,role)return p.pal_species.work_roles[role] or 0 end}
        if scenario=="focus" and p.pal_species.can_fight then
            a.pal_combat_order={type="focus",target=boss}
            a.components.combat.target=boss
        end
        function a.components.combat:GetAttacked(...)
            self:GetAttacked_Internal(...)
        end
        function a.components.combat:GetAttacked_Internal(_,physical,_,_,sp)
            receive(a,physical,math.max(0,(sp and sp.planar or 0)-stats.planar_defense))
            return true
        end
        a.components.combat.CalcDamage=noop
        g:RefreshStats()
        g:InstallCombat()
        g:WatchOwner()
        team[i+1],pets[i]=a,a
    end
    if scenario=="protect" then S.combat.ApplyOrder(owner.userid,"protect") end
    if scenario~="focus" then
        for _,a in ipairs(pets) do companion.Assist(a.components.pal_companion,boss) end
    end
    local shieldUntil,shieldAt=0,b.hp
    local shielded,revived=false,false
    local rageEnds
    function boss.components.combat:GetAttacked(attacker,physical,_,_,sp)
        if boss.h:IsDead() then return false end
        if b.soldierShield and S.time<shieldUntil then return false end
        if b.planarEntity then physical=S.absorb(physical) end
        local dmg=physical*(1-b.reduction)+math.max(0,(sp and sp.planar or 0)-b.defense)
        if S.time<shieldUntil then dmg=dmg*(1-b.phases.ALTERGUARDIAN_PHASE1_SHIELDABSORB) end
        dmg=math.min(boss.h.currenthealth,dmg)
        boss.h:DoDelta(-dmg)
        if not bench and id=="alterguardian_phase1" and shieldAt-boss.h.currenthealth>=b.phases.ALTERGUARDIAN_PHASE1_SHIELDTRIGGER then
            shieldAt,shieldUntil=boss.h.currenthealth,S.time+(c.shieldSeconds or 3)
        end
        if not bench and b.soldierShield and not shielded and boss.h.currenthealth<=b.phases.STALKER_ATRIUM_PHASE2_HEALTH then
            shielded,shieldUntil=true,S.time+(c.soldierSeconds or 8)
        end
        if not bench and id=="klaus" and boss.h:IsDead() and not revived and c.revive~=false then
            boss.h:DoDelta(b.hp*b.phases.KLAUS_HEALTH_REZ)
            revived=true
        end
        attacker.damage=attacker.damage+dmg
        if S.time<6 then attacker.burst=attacker.burst+dmg end
        attacker:PushEvent("onhitother",{target=boss,damage=dmg,weapon=attacker==owner and {prefab=c.weapon} or nil})
        return true
    end
    local function swing()
        local w=uses==0 and dst.weapons.none or weapon
        local mult=hero.multiplier
        if c.hero=="wanda" and c.weapon=="nightsword" and uses~=0 then mult=dst.resources.WANDA_SHADOW_DAMAGE_NORMAL end
        local bonus=b.faction=="shadow" and (w.vsShadow or 1) or b.faction=="lunar" and (w.vsLunar or 1) or 1
        local dmg=w.damage
        if w.perish then
            local freshness=math.max(0,(c.freshness or 1)-S.time/w.perish)
            dmg=dmg*(w.minimum+(1-w.minimum)*freshness)
        end
        boss.components.combat:GetAttacked(owner,dmg*mult*bonus,nil,nil,{planar=w.planar*bonus})
        if uses and uses>0 then uses=uses-1 end
    end
    local function enemy()
        local target=boss.components.combat.target
        local taunt=target and target._pal_combat_buffs and target._pal_combat_buffs.taunt
        if not taunt or target.h:IsDead() or taunt.until_time<=S.time then target=owner end
        local phase=boss.h:GetPercent()
        if id=="dragonfly" and not rageEnds and phase<=(c.rageAt or 0.5) then
            rageEnds=S.time+b.phases.DRAGONFLY_ENRAGE_DURATION
        end
        local rage=rageEnds and S.time<rageEnds
        local damage=rage and b.phases.DRAGONFLY_FIRE_DAMAGE or b.damage
        for _,a in ipairs(team) do
            local primary=a==target
            local exposed=primary or (b.aoe>0 and b.aoe>=(c.spacing or 2) and attackRoll()<(c.aoeExposure or 0.5))
            if exposed and not a.h:IsDead() then
                local hit=damage*(primary and 1 or b.scale)
                if a==owner then
                    if attackRoll()>=dodge then
                        hit=hit*b.player
                        local worn=durability>0
                        local absorbed=worn and hit*armor.reduction or 0
                        durability=durability-absorbed
                        local r,p=S.combat.Defense(owner)
                        receive(owner,(hit-absorbed)*(1-hero.reduction)*(1-r),math.max(0,b.planar-(worn and armor.defense or 0)-p))
                    end
                elseif a.components.combat.target then
                    if primary then
                        a.intercepts=a.intercepts+1
                        control.tauntHits=control.tauntHits+1
                    end
                    a.components.combat:GetAttacked_Internal(boss,hit,nil,nil,{planar=b.planar},true)
                end
            end
        end
        if id=="antlion" then return phase<0.5 and b.phases.ANTLION_MIN_ATTACK_PERIOD or b.period end
        return rage and b.phases.DRAGONFLY_FIRE_ATTACK_PERIOD or b.period
    end
    local attack,petAttack,tick,enemyAttack,sample=0,0,2,bench and math.huge or stamp(b.period),trace and 0 or math.huge
    local ownerStep,petStep=0,0
    local limit=bench and 60 or S.number(c.timeout,300,1,900)
    local function snapshot()
        local point={t=S.time,boss=boss.h.currenthealth,hp={}}
        for i,a in ipairs(team) do point.hp[i]=a.h.currenthealth end
        curve[#curve+1]=point
    end
    while not boss.h:IsDead() and not owner.h:IsDead() do
        local time=math.min(attack,petAttack,tick,enemyAttack,sample)
        for _,task in ipairs(queue) do time=math.min(time,task.time) end
        -- Windows are [0,6) and [0,60). At ties: pending effects, owner
        -- (including synergy), pet skill tick, pet basic attack, enemy.
        if time>=limit then S.time=limit break end
        S.time=time
        if time==sample then snapshot() sample=sample+1 end
        for i=#queue,1,-1 do
            if queue[i].time<=time then
                local task=table.remove(queue,i)
                attribution.caster=task.caster
                task.fn()
                attribution.caster=nil
            end
        end
        if time==attack then
            basicAttack(owner)
            swing()
            ownerStep=ownerStep+1
            attack=stamp(ownerStep*dst.attackPeriod)
        end
        if time==tick then
            for _,a in ipairs(pets) do a.components.pal_genetics:Tick() end
            tick=tick+2
        end
        if time==petAttack then
            for _,a in ipairs(pets) do
                if not a.h:IsDead() and a.components.combat.target then
                    local phys,sp=a.components.combat:CalcDamage(boss)
                    basicAttack(a)
                    boss.components.combat:GetAttacked(a,phys,nil,nil,sp)
                end
            end
            petStep=petStep+1
            petAttack=stamp(petStep*S.tuning.COMPANION_ATTACK_PERIOD)
        end
        if time==enemyAttack and not boss.h:IsDead() then enemyAttack=stamp(enemyAttack+enemy()) end
    end
    if trace then snapshot() end
    finishControl()
    S.skills.TriggerSkill=trigger
    S.growth.GetStats,registry.Owned=original,previous
    local out={win=boss.h:IsDead(),time=S.time,curve=curve,actors={},pets=0,burst=0,
        control=control,supply=close and close() or nil,healing=0,honeyHealing=0,recovery=0,allAlive=true}
    for i,a in ipairs(team) do
        if i>1 then out.pets=out.pets+a.damage out.burst=out.burst+a.burst end
        out.healing=out.healing+a.healing
        out.honeyHealing=out.honeyHealing+a.honeyHealing
        out.recovery=out.recovery+a.recovery
        if a.h:IsDead() then out.allAlive=false end
        out.actors[i]={id=a.prefab,damage=a.damage,taken=a.taken,alive=a.h:IsDead() and 0 or 1,burst=a.burst,
            attacks=a.attacks,burstAttacks=a.burstAttacks,casts=a.casts,
            healing=a.healing,honeyHealing=a.honeyHealing,received=a.received,overheal=a.overheal,
            recovery=a.recovery,intercepts=a.intercepts,
            aptitude=a.cached and a.cached.aptitude,mode=a.cached and a.cached.mode,skillHits=a.skillHits}
    end
    return out
end
function M.prepare(S)
    local fn=assert(loadstring("return function(damage) return "..S.dst.planarFormula.." end"))
    setfenv(fn,{math={sqrt=math.sqrt}})
    S.absorb=fn()
end
M.encounter=encounter
function M.run(S,c)
    M.prepare(S)
    local party=c.pets or S.defaultParty(false)
    assert(#party<=3,"max three pets")
    local runs=math.floor(S.number(c.runs,24,1,200))
    local out={boss=c.boss or "dragonfly",scenario=c.scenario or "focus",runs=runs,actors={},wins=0,
        samples={},control={slowSeconds=0,interrupts=0,tauntHits=0},healing=0,honeyHealing=0,
        recovery=0,allAliveRate=0}
    local total,ttk,duration=0,0,0
    for n=1,runs do
        local r=encounter(S,c,party,false,false,n==1,n)
        if n==1 then
            out.curve=r.curve
            out.supply={mode=r.supply.mode,initial=r.supply.initial,reserve=r.supply.reserve,
                limit=r.supply.limit,totalUsed=0}
        end
        out.samples[n]={time=r.time,win=r.win,heroAlive=r.actors[1].alive==1,allAlive=r.allAlive,
            healing=r.healing,honeyHealing=r.honeyHealing,recovery=r.recovery,control=r.control,
            used=r.supply.used,left=r.supply.left,logged=r.supply.logged}
        out.supply.totalUsed=out.supply.totalUsed+r.supply.used
        duration=duration+r.time
        if r.allAlive then out.allAliveRate=out.allAliveRate+1 end
        for _,key in ipairs({"healing","honeyHealing","recovery"}) do out[key]=out[key]+r[key]/runs end
        for key,value in pairs(r.control) do out.control[key]=out.control[key]+value/runs end
        if r.win then out.wins=out.wins+1 ttk=ttk+r.time end
        for i,row in ipairs(r.actors) do
            local a=out.actors[i] or {id=row.id,survival=0,aptitude=row.aptitude}
            for _,key in ipairs({"damage","taken","healing","honeyHealing","overheal","received","recovery","intercepts"}) do
                a[key]=(a[key] or 0)+row[key]/runs
            end
            total=total+row.damage/runs
            a.survival=a.survival+row.alive
            out.actors[i]=a
        end
    end
    out.supply.meanUsed=out.supply.totalUsed/runs
    out.supply.meanLeft=out.supply.initial-out.supply.meanUsed
    out.control.slowCoverage=duration>0 and out.control.slowSeconds*runs/duration or 0
    out.allAliveRate=out.allAliveRate/runs
    for _,a in ipairs(out.actors) do a.survival=a.survival/runs end
    out.heroSurvival=out.actors[1].survival
    if #party>0 then
        out.petSurvival=0
        for i=2,#out.actors do out.petSurvival=out.petSurvival+out.actors[i].survival/#party end
    end
    local full,bare=encounter(S,c,party,true,false),encounter(S,c,party,true,true)
    out.fixedControl=full.control
    out.dps,out.burstDps=0,0
    for i,a in ipairs(out.actors) do
        a.share=total>0 and a.damage/total or 0
        a.dps,a.burstDps=full.actors[i].damage/60,full.actors[i].burst/6
        a.fixedAttacks,a.fixedBurstAttacks,a.fixedCasts=full.actors[i].attacks,full.actors[i].burstAttacks,full.actors[i].casts
        if i>1 then a.mode,a.skillHits=full.actors[i].mode,full.actors[i].skillHits end
        out.dps,out.burstDps=out.dps+a.dps,out.burstDps+a.burstDps
    end
    out.winRate=out.wins/runs
    if out.wins>0 then out.ttk=ttk/out.wins end
    if bare.pets>0 then out.sustain=full.pets/bare.pets out.burst=full.burst/bare.burst end
    out.comparison={}
    for _,id in ipairs({"pigman","beefalo","hound","bee","rocky","shadow_monkey","moonmoth","cave_bat","saladmander"}) do
        out.comparison[id]=encounter(S,c,{S.full(id,false)},true,false).pets/60
    end
    return out
end
return M
