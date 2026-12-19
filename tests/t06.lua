local H, S = require("harness"), require("support")
H.test("T06: public protect order maps to the combat guard state", function()
    local p = S.player() local pet = S.pet("hound", p)
    H.equal(require("palcraft/field_order").Apply(p, "protect"), true)
    H.equal(pet.pal_combat_order.type, "guard")
end)
local combat = require("palcraft/pal_combat")
H.test("T06: only ordinary butterflies reject attacks while v4 history remains usable", function()
    local skills,record=require("palcraft/pal_skills"),require("palcraft/record")
    for _,id in ipairs({"butterfly","rabbit","mole"}) do
        local data=S.data("KU_legacy",id,1)
        data.skills,data.learned_skills,data.career.mode={"void_raid"},{"void_raid"},"combat"
        local can_fight = id ~= "butterfly"
        H.equal(skills.Compatible(data,"void_raid"),can_fight)
        local saved=assert(record.Validate(data))
        H.equal(saved.career.mode,can_fight and "combat" or "work")
        H.equal(saved.learned_skills[1],"void_raid")
        H.equal(saved.skills[1],can_fight and "void_raid" or skills.DefaultSkillFor(id,"stage1"))
        H.equal(skills.SetMode(saved,"combat"),can_fight)
        H.equal(record.Validate(saved)~=nil,true)
    end
    H.equal(skills.Compatible({species="pigman"},"void_raid"),true)
end)
H.test("T06: attack finishers share a six-second window but not support cooldowns",function()
    local skills=require("palcraft/pal_skills")
    local p=S.pet("hound",S.player(),20)
    local g=p.components.pal_genetics
    g.skills={"void_raid","despair_hammer","abyss_devour"}
    g.skill_cooldowns.void_raid=GetTime()+skills.Skills.void_raid.cooldown
    g.last_finisher="void_raid"
    H.equal(skills.CanUseSkill(p,"despair_hammer"),false)
    H.equal(skills.AutoOrder(g)[1],"despair_hammer")
    g.last_finisher="despair_hammer"
    H.equal(skills.AutoOrder(g)[1],"abyss_devour")
    H.equal(g.skills[1],"void_raid")
    g.skills[1]="shadow_curtain"
    H.equal(skills.CanUseSkill(p,"despair_hammer"),false)
    S.time=S.time+6
    H.equal(skills.CanUseSkill(p,"despair_hammer"),true)
    local worker=S.pet("bee",S.player(),1)
    worker.components.pal_genetics.gear="pc_void_fang"
    local stats=require("palcraft/pal_growth").GetStats(worker)
    H.near(stats.planar_damage,stats.base_damage*.4)
end)
H.test("T06: a direct skill shares the swing with basic damage, never with support or another attack", function()
    local skills = require("palcraft/pal_skills")
    local p = S.pet("firehound",S.player(),20)
    local g = p.components.pal_genetics
    assert(skills.SetMode(p,"combat"))
    g.abilities,g.gear = {"glutton","tough_claws"},"pc_void_fang"
    g.skills = {"void_raid","agile_escape","firestorm"}
    local enemy = {element="dark"}
    local stats = require("palcraft/pal_growth").GetStats(p)
    local function strike(id)
        local _,parts=combat.ComputeDamage(p,enemy,p.pal_species.damage,id)
        return parts.raw_physical,parts.raw_planar
    end
    local regular,extra=strike()
    H.equal(regular>stats.base_damage,true)
    H.equal(extra>0,true)
    local special,planar=strike("void_raid")
    H.near(special,stats.base_damage*skills.Skills.void_raid.power)
    H.equal(planar<=stats.base_damage*.3+1e-8,true)
    assert(skills.CommitCooldown(p,"void_raid"))
    H.equal(skills.CanUseSkill(p,"agile_escape"),true)
    H.equal(skills.CanUseSkill(p,"firestorm"),false)
    local order=skills.AutoOrder(g)
    H.equal(order[1],"firestorm")
    H.equal(order[2],"agile_escape")
    H.equal(order[3],"void_raid")
    g.skills[1]="instinct_strike"
    S.advance(1.99)
    local hit,same=strike()
    H.near(hit,stats.base_damage)
    H.near(same,0)
    S.advance(.01)
    local nextHit,restored=strike()
    H.near(nextHit,regular)
    H.near(restored,extra)
    H.equal(skills.CanUseSkill(p,"instinct_strike"),false)
    S.advance(4)
    H.equal(skills.CanUseSkill(p,"firestorm"),true)
    assert(skills.CommitCooldown(p,"firestorm"))
    S.advance(3)
    g.skills[1]="void_raid"
    H.equal(skills.CanUseSkill(p,"void_raid"),false)
    S.advance(3)
    H.equal(skills.CanUseSkill(p,"void_raid"),true)
    H.equal(skills.CanUseSkill(p,"firestorm"),false)
end)
H.test("T06: fractional cast times reopen at the exact swing and rotation deadlines", function()
    local skills = require("palcraft/pal_skills")
    local p = S.pet("cave_bat",S.player(),5)
    assert(skills.SetMode(p,"combat"))
    local g = p.components.pal_genetics
    g.skills = {"echo_strike","instinct_strike"}
    S.time=.4
    assert(skills.CommitCooldown(p,"instinct_strike"))
    S.time=2.3999
    H.equal(skills.RecentAttack(p,2),true)
    S.time=2.4
    H.equal(skills.RecentAttack(p,2),false)
    S.time=6.8
    assert(skills.CommitCooldown(p,"echo_strike"))
    S.time=12.7999
    H.equal(skills.CanUseSkill(p,"instinct_strike"),false)
    S.time=12.8
    H.equal(skills.CanUseSkill(p,"instinct_strike"),true)
end)
H.test("T06: six elements use +25/-15 percent and lunar shadow oppose at +20 percent", function()
    local n = 0 for _ in pairs(combat.Elements) do n = n + 1 end H.equal(n, 6)
    local grass = { element = "grass", pal_world_context = {} }
    H.near(combat.ElementMultiplier("fire", grass), 1.25)
    H.near(combat.ElementMultiplier("grass", { element = "fire", pal_world_context = {} }), .85)
    H.near(combat.ElementMultiplier("thunder", { wet = true, pal_world_context = {} }), 1.25)
    H.near(combat.FactionMultiplier("lunar", "shadow"), 1.2) H.near(combat.FactionMultiplier("shadow", "lunar"), 1.2)
    H.near(combat.FactionMultiplier("lunar", "lunar"), 1)
end)
H.test("T06: follower capacity is 1/1/2/3/3 regardless of offline owners", function()
    local p = S.player() local _, base = S.base(p) local registry = require("palcraft/registry")
    for level, expected in ipairs({ 1, 1, 2, 3, 3 }) do base.level = level H.equal(registry.FollowerLimit(p.userid), expected) end
    AllPlayers = {} H.equal(registry.FollowerLimit(p.userid), 3)
end)
H.test("T06: combat wheel commands validate targets, positions and ownership", function()
    local p = S.player() local pet = S.pet("hound", p) local enemy = S.entity("spider", 3)
    enemy:AddComponent("health") enemy:AddComponent("combat")
    H.equal(combat.ApplyOrder(p.userid, "guard"), true) H.equal(pet.pal_combat_order.radius, 5)
    H.equal(combat.ApplyOrder(p.userid, "focus", enemy), true) H.equal(pet.components.combat.target, enemy)
    H.equal(combat.ApplyOrder(p.userid, "focus", p), false)
    H.equal(combat.ApplyOrder(p.userid, "hold", { x = 0/0, z = 0 }), false)
    H.equal(combat.ApplyOrder(p.userid, "hold", { x = 4, z = 2 }), true)
    H.equal(combat.ApplyOrder(p.userid, "cautious", true), true) H.equal(pet.components.pal_genetics.career.cautious, true)
    H.equal(combat.ApplyOrder("KU_other", "retreat"), false)
    H.equal(combat.ApplyOrder(p.userid, "retreat"), true)
end)
H.test("T06: actual combat damage includes gear planar damage and respects defense caps", function()
    local p = S.player() p.pal_boss_progress = { stalker_atrium = true, shadowthrall = true }
    local pet = S.pet("hound", p, 20) require("palcraft/pal_gear").Equip(pet, "pc_void_fang")
    local enemy = S.entity("spider") enemy:AddTag("lunar_aligned") enemy:AddComponent("health") enemy:AddComponent("combat")
    local _, parts = combat.ComputeDamage(pet, enemy, pet.pal_species.damage)
    H.near(parts.raw_planar, 14.4)
    pet._pal_combat_buffs = { test = { until_time = 100, reduction = .99 } }
    H.near(combat.Defense(pet), .5)
    pet._pal_combat_buffs.test.shell = true H.near(combat.Defense(pet), .65)
end)
H.test("T06: owner combo hooks automatically trigger one skill and enforce the synergy cooldown", function()
    local p = S.player() local pet = S.pet("hound", p)
    local enemy = S.entity("spider", 2) enemy:AddComponent("health") enemy:AddComponent("combat") enemy:AddTag("_combat")
    pet.components.pal_genetics:WatchOwner()
    p:PushEvent("onhitother", { target = enemy }) H.equal(pet._pal_synergy_after, 0)
    p:PushEvent("onhitother", { target = enemy }) H.equal(pet._pal_synergy_after, 8)
    local hp = enemy.components.health.currenthealth p:PushEvent("onhitother", { target = enemy })
    H.equal(enemy.components.health.currenthealth, hp)
end)
H.test("T06: electric interrupts use a four-second per-target cooldown and spare Bosses", function()
    local pet = S.pet("lightninggoat") local enemy = S.entity("spider") enemy:AddComponent("health") enemy:AddComponent("combat")
    TheWorld.state.israining = true local field = require("palcraft/field_skills")
    H.equal(field.OnElementHit(pet, enemy, "thunder"), true)
    H.equal(field.OnElementHit(pet, enemy, "thunder"), false) S.advance(4)
    H.equal(field.OnElementHit(pet, enemy, "thunder"), true)
    enemy:AddTag("epic") S.advance(4) H.equal(field.OnElementHit(pet, enemy, "thunder"), false)
end)
