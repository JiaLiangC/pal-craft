local M={}
local function noop() end
local function actor(name,hp,queue)
    local h={currenthealth=hp,maxhealth=hp}
    function h:IsDead() return self.currenthealth<=0 end
    function h:GetPercent() return self.currenthealth/self.maxhealth end
    function h:DoDelta(n) self.currenthealth=math.max(0,math.min(hp,self.currenthealth+n)) end
    local a={prefab=name,h=h,damage=0,burst=0,taken=0,events={},components={health=h,
        combat={SetTarget=function(c,t)c.target=t end}},Transform={GetWorldPosition=function() return 0,0,0 end}}
    function a:IsAsleep() return false end
    function a:IsValid() return true end
    function a:HasTag(k) return k==self.tag end
    function a:ListenForEvent(k,fn,src)
        local e=(src or self).events
        e[k]=e[k] or {}
        table.insert(e[k],fn)
    end
    function a:PushEvent(k,data)
        for _,fn in ipairs(self.events[k] or {}) do fn(self,data) end
    end
    function a:DoTaskInTime(dt,fn)
        queue[#queue+1]={time=GetTime()+dt,fn=fn}
    end
    return a
end

-- Constant world context within one encounter. All mutable combat buffs
-- remain in pal_combat; only immutable growth rows are cached.
local function encounter(S,c,party,bench,bare,trace)
    local dst=S.dst
    local id=c.boss or "dragonfly"
    local b=assert(dst.bosses[id] or dst.mobs[id],"unknown boss")
    local hero=assert(dst.heroes[c.hero or "wilson"])
    local weapon=assert(dst.weapons[c.weapon or "sword_lunarplant"])
    local armor=assert(dst.armor[c.armor or "armor_lunarplant"])
    local uses,durability=weapon.uses,armor.durability
    local dodge=S.number(c.dodge,0.8,0,1)
    local queue,pets,curve={},{},{}
    local boss=actor(id,bench and 1e12 or b.hp,queue)
    boss.tag,boss.faction,boss.planar_defense,boss.wet="epic",b.faction,b.defense,c.rain
    boss.components.locomotor={SetExternalSpeedMultiplier=noop,RemoveExternalSpeedMultiplier=noop}
    local owner=actor(c.hero or "wilson",hero.hp,queue)
    owner.userid,owner.tag="sim","player"
    local team={owner}
    local honey=S.number(c.honey,10,0,1000)
    owner.components.inventory={Has=function(_,_,n)return honey>=n end,ConsumeByName=function(_,_,n)honey=honey-n end}
    S.time=0
    TheWorld.state={cycles=0,israining=c.rain,isnight=c.night,temperature=c.temperature or 20}
    TheSim={FindEntities=function() return {boss} end}
    local registry=S.registry
    local previous=registry.Owned
    registry.Owned=function()
        local i=0
        return function() i=i+1 return pets[i] end
    end
    local genetics=require("components/pal_genetics")
    local original=S.growth.GetStats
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
        local stats=original(p)
        local a=actor(row.species,stats.health,queue)
        a.tag,a.pal_species,a.components.pal_genetics="pal_companion",p.pal_species,g
        setmetatable(g,genetics)
        g.inst=a
        function g:RefreshStats() a.cached=original(a) end
        a.components.pal_companion={owner="sim",GetOwnerPlayer=function()return owner end}
        a.components.pal_worker={followonly=true}
        a.pal_combat_order={type="focus",target=boss}
        a.components.combat.target=boss
        function a.components.combat:GetAttacked(_,physical,_,_,sp)
            receive(a,physical,math.max(0,(sp and sp.planar or 0)-stats.planar_defense))
            return true
        end
        a.components.combat.CalcDamage=noop
        g:RefreshStats()
        g:InstallCombat()
        g:WatchOwner()
        team[i+1],pets[i]=a,a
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
        if not target or target.h:IsDead() or not target._pal_combat_buffs or target._pal_combat_buffs.taunt.until_time<=S.time then target=owner end
        local phase=boss.h:GetPercent()
        if id=="dragonfly" and not rageEnds and phase<=(c.rageAt or 0.5) then
            rageEnds=S.time+b.phases.DRAGONFLY_ENRAGE_DURATION
        end
        local rage=rageEnds and S.time<rageEnds
        local damage=rage and b.phases.DRAGONFLY_FIRE_DAMAGE or b.damage
        for _,a in ipairs(team) do
            local primary=a==target
            local exposed=primary or (b.aoe>0 and b.aoe>=(c.spacing or 2) and math.random()<(c.aoeExposure or 0.5))
            if exposed and not a.h:IsDead() then
                local hit=damage*(primary and 1 or b.scale)
                if a==owner then
                    if math.random()>=dodge then
                        hit=hit*b.player
                        local worn=durability>0
                        local absorbed=worn and hit*armor.reduction or 0
                        durability=durability-absorbed
                        local r,p=S.combat.Defense(owner)
                        receive(owner,(hit-absorbed)*(1-hero.reduction)*(1-r),math.max(0,b.planar-(worn and armor.defense or 0)-p))
                    end
                elseif a.components.combat.target then
                    a.components.combat:GetAttacked(boss,hit,nil,nil,{planar=b.planar})
                end
            end
        end
        if id=="antlion" then return phase<0.5 and b.phases.ANTLION_MIN_ATTACK_PERIOD or b.period end
        return rage and b.phases.DRAGONFLY_FIRE_ATTACK_PERIOD or b.period
    end
    local attack,petAttack,tick,enemyAttack,sample=0,0,2,bench and math.huge or b.period,trace and 0 or math.huge
    local limit=bench and 60 or S.number(c.timeout,300,1,900)
    local function snapshot()
        local point={t=S.time,boss=boss.h.currenthealth,hp={}}
        for i,a in ipairs(team) do point.hp[i]=a.h.currenthealth end
        curve[#curve+1]=point
    end
    while not boss.h:IsDead() and not owner.h:IsDead() do
        local time=math.min(attack,petAttack,tick,enemyAttack,sample)
        for _,task in ipairs(queue) do time=math.min(time,task.time) end
        if time>=limit-1e-7 then S.time=limit break end
        S.time=time
        if time==sample then snapshot() sample=sample+1 end
        for i=#queue,1,-1 do if queue[i].time<=time then table.remove(queue,i).fn() end end
        if time==attack then swing() attack=attack+dst.attackPeriod end
        if time==tick then
            for _,a in ipairs(pets) do a.components.pal_genetics:Tick() end
            tick=tick+2
        end
        if time==petAttack then
            for _,a in ipairs(pets) do
                if not a.h:IsDead() and a.components.combat.target then
                    local phys,sp=a.components.combat:CalcDamage(boss)
                    boss.components.combat:GetAttacked(a,phys,nil,nil,sp)
                end
            end
            petAttack=petAttack+S.tuning.COMPANION_ATTACK_PERIOD
        end
        if time==enemyAttack and not boss.h:IsDead() then enemyAttack=enemyAttack+enemy() end
    end
    if trace then snapshot() end
    S.growth.GetStats,registry.Owned=original,previous
    local out={win=boss.h:IsDead(),time=S.time,curve=curve,actors={},pets=0,burst=0}
    for i,a in ipairs(team) do
        if i>1 then out.pets=out.pets+a.damage out.burst=out.burst+a.burst end
        out.actors[i]={id=a.prefab,damage=a.damage,taken=a.taken,alive=a.h:IsDead() and 0 or 1,burst=a.burst}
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
    local out={boss=c.boss or "dragonfly",runs=runs,actors={},wins=0}
    local total,ttk=0,0
    for n=1,runs do
        local r=encounter(S,c,party,false,false,n==1)
        if n==1 then out.curve=r.curve end
        if r.win then out.wins=out.wins+1 ttk=ttk+r.time end
        for i,row in ipairs(r.actors) do
            local a=out.actors[i] or {id=row.id,damage=0,taken=0,survival=0}
            a.damage=a.damage+row.damage/runs
            total=total+row.damage/runs
            a.taken=a.taken+row.taken/runs
            a.survival=a.survival+row.alive/runs
            out.actors[i]=a
        end
    end
    local full,bare=encounter(S,c,party,true,false),encounter(S,c,party,true,true)
    out.dps,out.burstDps=0,0
    for i,a in ipairs(out.actors) do
        a.share=a.damage/total
        a.dps,a.burstDps=full.actors[i].damage/60,full.actors[i].burst/6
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
