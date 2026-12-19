local root = arg[0]:match("^(.*[/])") or "./"
package.path = root.."?.lua;"..root.."../../scripts/?.lua;"..package.path
local json = require("json")
local cfg = json.decode(io.read("*a"))
local f = assert(io.open(root.."dst_vanilla_snapshot.json"))
local dst = json.decode(f:read("*a"))
f:close()
TUNING = { TOTAL_DAY_TIME = dst.day }
TheWorld = { ismastersim = true, state = {cycles=0}, components = {
    pal_society = {boss_personal={sim={stalker_atrium=true,alterguardian_phase3=true}}, breeding_locks={}}
}}
function Class(init)
    local c = {}
    c.__index = c
    return setmetatable(c, {__call=function(_, ...)
        local obj=setmetatable({},c)
        init(obj,...)
        return obj
    end})
end
local S = {dst=dst, cfg=cfg, time=0, root=root}
function GetTime() return S.time end
for _,id in ipairs({"species","ecology","tuning","pal_growth","pal_traits","pal_skills","pal_gear",
        "pal_combat","pal_district","pal_world_loop","pal_offscreen","registry","logistics","record","rules"}) do
    S[id:gsub("^pal_","")] = require("palcraft/"..id)
end
local optional = io.open(root.."../../scripts/palcraft/pal_alife_core.lua")
if optional then
    optional:close()
    S.alife = require("palcraft/pal_alife_core")
end
local districts = {}
for _,d in ipairs(S.district.Districts) do districts[d.id]=d.bonuses end
local budgets = {}
for id,d in pairs(S.species.All) do
    budgets[id]=d
    for _,form in ipairs(d.forms) do budgets[form.id]=form end
end
local groups = {species=S.species.All, gear=S.gear.Gear, skills=S.skills.Skills, district=districts}
local function apply(t,fields)
    for key,value in pairs(fields) do
        assert(type(t[key])=="number" and type(value)=="number" and value>=0 and value<=10000, "invalid override: "..key)
        if key=="health" or key=="damage" or key=="COMPANION_ATTACK_PERIOD" then assert(value>=0.1,key) end
        t[key]=value
    end
end
for group, rows in pairs(cfg.overrides or {}) do
    if group=="tuning" then apply(S.tuning,rows)
    elseif group=="aptitude" then
        for id,b in pairs(rows) do
            local target=assert(budgets[id],"unknown species or branch")
            local p,c=b.production,b.combat
            local passive=id=="butterfly" or id=="flower_rambler"
            assert(type(p)=="number" and type(c)=="number" and p%1==0 and c%1==0 and p>=20 and p<=180
                and (passive and c==0 or not passive and c>=20) and p+c<=200
                and (b.support==nil or b.support==200-p-c),"invalid aptitude budget: "..id)
            target.aptitude={production=p,combat=c,support=200-p-c}
        end
    else
        for id,fields in pairs(rows) do
            local target=assert(groups[group] and groups[group][id],"unknown override: "..id)
            apply(group=="gear" and target.modifiers or target, fields)
        end
    end
end
function S.number(x,default,low,high)
    if x==nil then return default end
    assert(type(x)=="number" and x>=low and x<=high,"number out of bounds")
    return x
end
function S.pet(row,index,bare,work)
    local d=assert(S.species.Get(row.species),"unknown species")
    local lv=S.number(row.level,20,1,20)
    local stage=row.stage or (lv>=12 and "ascended" or lv>=5 and "morphed" or "stage1")
    assert(lv%1==0 and (stage=="stage1" or stage=="cub" or stage=="morphed" and lv>=5
        or (stage=="evolved" or stage=="ascended") and lv>=12),"invalid stage for level")
    local offset=S.number(row.offset,S.number(cfg.offset,0,-20,20),-20,20)
    assert(offset%1==0,"integer aptitude offset required")
    local g={id=tostring(index),species=d.id,career={mode=work and "work" or "combat",cautious=row.cautious,aptitude_offset=offset},
        growth={level=lv,stage=stage,form=row.form,rift_affinity=stage=="ascended" and row.affinity or nil},
        abilities={},skills={},skill_cooldowns={}}
    local pet={components={pal_genetics=g},pal_species=d,prefab=d.prefab}
    g.inst=pet
    if row.form then
        assert(lv>=12 and (stage=="evolved" or stage=="ascended") and S.species.Form(d.id,row.form),"invalid branch")
    end
    if not bare then
        g.gear=row.gear
        if g.gear then assert(S.gear.Gear[g.gear],"unknown gear") end
        if row.traits and #row.traits>0 then g.abilities=assert(S.traits.CleanAbilities(row.traits),"invalid traits") end
        local equipped={}
        for _,id in ipairs(row.skills or {}) do
            if not equipped[id] and #g.skills<S.skills.SlotCount(pet) and S.skills.Compatible(pet,id) then
                g.skills[#g.skills+1]=id
                equipped[id]=true
            end
        end
    end
    return pet,g
end
function S.full(id,shadow)
    local row={species=id,gear=shadow and "pc_lunar_blade" or "pc_void_fang",
        traits={"tough_claws","planar_bond"},skills={}}
    local best=-1
    for _,form in ipairs(S.species.Get(id).forms) do
        if form.aptitude.combat>best then row.form,best=form.id,form.aptitude.combat end
    end
    local priority=shadow and {"enlightened_beam","lunar_stomp","crystal_burst"} or {"void_raid","despair_hammer","abyss_devour"}
    for _,list in ipairs({priority,{"firestorm","life_bloom","rock_shell","pack_pounce","honey_aid","shadow_curtain","cold_breath"}}) do
        for _,skill in ipairs(list) do
            if #row.skills<3 and S.skills.Compatible(row,skill) then row.skills[#row.skills+1]=skill end
        end
    end
    return row
end
function S.defaultParty(shadow)
    return {S.full("pigman",shadow),S.full("rocky",shadow),S.full("bee",shadow)}
end
function S.seed()
    math.randomseed(S.number(cfg.seed,42,0,2147483647))
end
local function catalog()
    local pets={}
    for id,d in pairs(S.species.All) do
        local function compatible(form)
            local ids={}
            local state={species=id,level=form and 20 or 5,stage=form and "evolved" or "morphed",form=form}
            for _,key in ipairs(S.skills.Ordered) do
                if S.skills.Compatible(state,key) then ids[#ids+1]=key end
            end
            return ids
        end
        local branches={}
        for _,form in ipairs(d.forms) do branches[form.id]=compatible(form.id) end
        pets[id]={name=d.name,forms=d.forms,skills=compatible(),branchSkills=branches,health=d.health,damage=d.damage,tier=d.tier,
            aptitude=d.aptitude,work_roles=d.work_roles}
    end
    return {pets=pets,gear=S.gear.Gear,skills=S.skills.Skills,traits=S.traits.Abilities,districts=S.district.Districts,
        tuning=S.tuning,vanilla=dst,party=S.defaultParty(false),alife=S.alife~=nil}
end
local result={}
local engine=cfg.engine or "combat"
for _,name in ipairs({"catalog","combat","economy","montecarlo","lint"}) do
    if engine=="all" or engine==name then
        S.seed()
        S.time=0
        if name=="catalog" then result[name]=catalog()
        else result[name]=require(name).run(S,cfg[name] or cfg) end
    end
end
assert(next(result),"unknown engine")
print(json.encode(engine=="all" and result or result[engine]))
