local H = require("harness")
local S = require("support")
local motion = require("motion_runtime")
local skills = require("palcraft/pal_skills")
local combat = require("palcraft/pal_combat")

local function setup(kind, id)
    local owner = S.player()
    local pet = S.pet(kind, owner)
    local c = pet.components
    c.pal_companion:Bind(owner)
    assert(skills.SetMode(pet, "combat"))
    c.pal_genetics.skills = { id }
    local enemy = S.entity("spider", 1)
    enemy:AddComponent("combat")
    enemy:AddComponent("health")
    c.combat.target = enemy
    return pet, enemy, motion.attach(pet), owner
end

local function finish(sg)
    while sg.wait and sg.currentstate.name ~= "idle" do sg:Advance() end
end

local function ready(pet, id)
    local deadline = pet.components.pal_genetics.skill_cooldowns[id]
    return not deadline or deadline <= S.time
end

H.test("Skill cast: an active request pays and hits once at contact, not on entry", function()
    local pet, enemy, sg = setup("hound", "pack_pounce")
    assert(require("palcraft/field_skills").Trigger(pet, "pack_pounce", enemy))
    H.equal(sg.currentstate.name, "pal_cast")
    local cast = sg.statemem.cast
    H.equal(cast.clip, "cast")
    H.equal(ready(pet, cast.skill), true)
    H.equal(skills.RequestSkill(pet, cast.skill, enemy), false)
    local hits = 0
    local clip = require("palcraft/animations").Clip(pet,"jump")
    local contact, duration = clip.impact/30, clip.frames/30
    pet:ListenForEvent("pal_skill_hit", function()
        hits = hits + 1
        H.equal(pet.AnimState.at, clip.impact-clip.preframes)
        H.near(S.time, contact)
    end)
    while S.time < contact-.01 do
        H.equal(enemy.components.health.currenthealth, 100)
        sg:Advance()
    end
    H.equal(hits, 1)
    H.equal(enemy.components.health.currenthealth < 100, true)
    H.equal(cast.release(pet, cast), false)
    H.near(pet.components.pal_genetics.skill_cooldowns[cast.skill], 6+contact)
    finish(sg)
    H.near(S.time, duration)
    H.equal(sg.currentstate.name, "idle")
    H.equal(hits, 1)
end)

H.test("Skill cast: only an accepted first direct hit activates both web partners", function()
    for _, accepted in ipairs({ false, true }) do
        S.reset()
        local pet, target, _, owner = setup("hound", "pack_pounce")
        local partner = S.pet("spider_warrior", owner)
        target._pal_web_partner, target._pal_web_until = partner, GetTime() + 4
        local dog, spider = pet.components.pal_worker, partner.components.pal_worker
        local oldDog, oldSpider = dog.activity_serial or 0, spider.activity_serial or 0
        for _, event in ipairs({
            { hit=1, primary=false }, { hit=2, primary=true }, { hit=2, projectile=true },
            { hit=1, primary=true, healing=true },
        }) do
            event.skill, event.target = "pack_pounce", target
            pet:PushEvent("pal_skill_hit", event)
        end
        H.equal(dog.activity_serial or 0, oldDog)
        H.equal(spider.activity_serial or 0, oldSpider)
        if not accepted then target.components.combat.GetAttacked = function() return false end end
        local ok, damage, projectile, landed = skills.TriggerSkill(pet, "pack_pounce", target, true)
        H.equal(ok, true) H.equal(projectile, false) H.equal(landed, accepted)
        H.equal(damage > 0, accepted) H.equal(ready(pet, "pack_pounce"), false)
        H.equal((dog.activity_serial or 0) - oldDog, accepted and 1 or 0)
        H.equal((spider.activity_serial or 0) - oldSpider, accepted and 1 or 0)
        if accepted then
            H.equal(dog.last_activity.kind, "combat") H.equal(spider.last_activity.site, target.GUID)
        end
    end
end)

H.test("Skill cast: a rejected direct hit pays once without a successful SG impact", function()
    local pet, target, sg = setup("hound", "pack_pounce")
    local attempts, uses, hits, impacts = 0, 0, 0, 0
    target.components.combat.GetAttacked = function() attempts = attempts + 1 return false end
    pet:ListenForEvent("pal_skill_used", function() uses = uses + 1 end)
    pet:ListenForEvent("pal_skill_hit", function() hits = hits + 1 end)
    pet:ListenForEvent("pal_motion_cue", function(_, cue)
        if cue.id == "impact" then impacts = impacts + 1 end
    end)
    assert(skills.RequestSkill(pet, "pack_pounce", target))
    local cast = sg.statemem.cast
    finish(sg)
    H.equal(cast.released, true) H.equal(cast.primary_hit, false)
    H.equal(attempts, 1) H.equal(uses, 1) H.equal(hits, 0) H.equal(impacts, 0)
    H.equal(target.components.health.currenthealth, 100)
    H.equal(ready(pet, cast.skill), false)
    H.equal(cast.release(pet, cast), false)
end)

H.test("Skill cast: changes during wind-up cannot claim a hit, cooldown or saved callback", function()
    for _, invalidate in ipairs({
        function(p) p.sg:GoToState("hit") end,
        function(p) p.asleep = true end,
        function(p) p.components.pal_worker.virtual = true end,
        function(p) p.components.combat.target = nil end,
        function(p) p.components.pal_worker.standby = true end,
        function(p) p.components.pal_companion.owner = "changed" end,
        function(p) p.components.pal_genetics.skills = {} end,
        function(p) p.components.pal_genetics.gear = "pc_gear_fang_badge" end,
        function(p) skills.SetPreset(p, "camp") end,
        function(p) p.pal_combat_order = {type="retreat"} end,
        function(_, t) t.x = 2.5 end,
        function(_, t) t.asleep = true end,
        function(_, t) t.untargetable = true end,
        function(_, t) t.components.health.invincible = true end,
    }) do
        S.reset()
        local pet, enemy, sg = setup("hound", "pack_pounce")
        pet.components.pal_genetics:Tick()
        local cast = assert(sg.statemem.cast)
        invalidate(pet, enemy)
        finish(sg)
        H.equal(enemy.components.health.currenthealth, 100)
        H.equal(ready(pet, cast.skill), true)
        H.equal(cast.release(pet, cast), false)
    end
end)

H.test("Skill cast: shared direct cooldown and heat are rechecked at contact", function()
    local pet, enemy, sg = setup("saladmander", "flame_combo")
    pet._pal_heated = true
    assert(skills.RequestSkill(pet, "flame_combo", enemy))
    pet._pal_heated = false
    finish(sg)
    H.equal(ready(pet, "flame_combo"), true)
    pet._pal_heated = true
    assert(skills.RequestSkill(pet, "flame_combo", enemy))
    pet.components.pal_genetics.skill_cooldowns.instinct_strike = S.time + 6
    finish(sg)
    H.equal(ready(pet, "flame_combo"), true)
    H.equal(enemy.components.health.currenthealth, 100)
    S.advance(6)
    local schedule = pet.DoTaskInTime
    function pet:DoTaskInTime(delay, fn)
        local task = schedule(self, delay, fn)
        task.at = math.floor((S.time+delay)*30+1+1e-6)/30
        return task
    end
    local hits, uses, first_time = 0, 0
    pet:ListenForEvent("pal_skill_hit", function()
        hits = hits + 1
        if hits == 1 then H.equal(pet.AnimState.at, 12) first_time = require("palcraft/motion_timeline").HitOrigin(pet)
        else H.near(S.time-first_time, .20) end
    end)
    pet:ListenForEvent("pal_skill_used", function() uses = uses + 1 end)
    assert(skills.RequestSkill(pet, "flame_combo", enemy))
    while hits == 0 do sg:Advance() end
    H.equal(hits, 1)
    S.time = first_time + .199 S.runTasks(pet) H.equal(hits, 1)
    S.advance(.001) S.runTasks(pet) H.equal(hits, 2)
    finish(sg)
    H.equal(hits, 2)
    H.equal(uses, 1)
    H.equal(ready(pet, "flame_combo"), false)
end)

H.test("Skill cast: attack lockstep drains only this swing's request", function()
    local pet, enemy, sg = setup("hound", "pack_pounce")
    local count = 0
    function pet.components.combat:DoAttack() count = count + 1 end
    motion.graph.doattack(pet)
    pet.components.pal_genetics:Tick()
    H.equal(sg.statemem.next_cast.skill, "pack_pounce")
    H.equal(skills.RequestSkill(pet, "pack_pounce", enemy), false)
    sg:GoToState("hit")
    sg:GoToState("idle")
    motion.graph.doattack(pet)
    finish(sg)
    H.equal(count, 1)
    H.equal(ready(pet, "pack_pounce"), true)
    motion.graph.doattack(pet)
    pet.components.pal_genetics:Tick()
    while sg.currentstate.name == "attack" do sg:Advance() end
    H.equal(count, 2)
    H.equal(sg.currentstate.name, "pal_cast")
    H.equal(ready(pet, "pack_pounce"), true)
    finish(sg)
    H.equal(ready(pet, "pack_pounce"), false)
end)

H.test("Skill cast: interrupted two-beat combo never replays its second hit or cooldown", function()
    for _, interrupt in ipairs({ "newstate", "death", "entitysleep", "removed_target" }) do
        S.reset()
        local pet, enemy, sg = setup("saladmander", "flame_combo")
        pet._pal_heated = true
        local hits, uses = 0, 0
        pet:ListenForEvent("pal_skill_hit", function() hits = hits + 1 end)
        pet:ListenForEvent("pal_skill_used", function() uses = uses + 1 end)
        assert(skills.RequestSkill(pet, "flame_combo", enemy))
        while hits == 0 do sg:Advance() end
        H.equal(hits, 1) H.equal(uses, 1)
        local health = enemy.components.health.currenthealth
        local deadline = pet.components.pal_genetics.skill_cooldowns.flame_combo
        if interrupt == "removed_target" then enemy:Remove() else pet:PushEvent(interrupt) end
        S.advance(.19) S.runTasks(pet)
        H.equal(hits, 1) H.equal(uses, 1)
        H.equal(enemy.components.health.currenthealth, health)
        H.equal(pet.components.pal_genetics.skill_cooldowns.flame_combo, deadline)
    end
end)

H.test("Skill cast: synergy's eight seconds start at successful release only", function()
    local pet, enemy, sg, owner = setup("hound", "pack_pounce")
    H.equal(combat.TrySynergy(owner, enemy, "combo"), true)
    H.equal(pet._pal_synergy_after, 0)
    owner.x = 6
    finish(sg)
    H.equal(pet._pal_synergy_after, 0)
    H.equal(ready(pet, "pack_pounce"), true)
    owner.x = 0
    local at = S.time
    assert(combat.TrySynergy(owner, enemy, "combo"))
    finish(sg)
    H.near(pet._pal_synergy_after, at + require("palcraft/animations").Clip(pet,"jump").impact/30 + 8)
end)

H.test("Skill cast: healing re-selects eligible patients; a full group costs nothing", function()
    local pet, enemy, sg, owner = setup("bee", "honey_aid")
    local growth = pet.components.pal_genetics.growth
    growth.form, growth.stage = "holy_honey_healer", "evolved"
    H.equal(skills.RequestSkill(pet, "honey_aid", enemy), false)
    owner.components.health:SetPercent(.2)
    assert(skills.RequestSkill(pet, "honey_aid", enemy))
    H.equal(sg.statemem.cast.clip, "guard")
    H.equal(sg.statemem.cast.target, nil)
    owner.components.health:SetPercent(1)
    finish(sg)
    H.equal(ready(pet, "honey_aid"), true)
    owner.components.health:SetPercent(.2)
    assert(skills.RequestSkill(pet, "honey_aid", enemy))
    H.equal(owner.components.health.currenthealth, 20)
    finish(sg)
    H.equal(owner.components.health.currenthealth > 20, true)
end)

H.test("Skill cast: release starts a server shot and pays the cooldown before impact", function()
    local pet, enemy, sg = setup("spider_warrior", "web_ambush")
    enemy:AddComponent("locomotor")
    enemy.x = 6.1
    H.equal(skills.RequestSkill(pet, "web_ambush", enemy), false)
    local shot, firedAt, hits = nil, nil, 0
    pet:ListenForEvent("pal_projectile_launched", function(_, data)
        H.equal(shot, nil)
        shot, firedAt = data, GetTime()
    end)
    pet:ListenForEvent("pal_skill_hit", function(_, data)
        hits = hits + 1
        H.equal(data.projectile, true) H.equal(data.target, enemy)
    end)
    enemy.x = 6
    assert(skills.RequestSkill(pet, "web_ambush", enemy))
    local cast = sg.statemem.cast
    H.equal(shot, nil) H.equal(ready(pet, "web_ambush"), true)
    while sg.currentstate.name == "pal_cast" and sg.wait and not shot do sg:Advance() end
    H.equal(cast.projectile, true) H.equal(shot.skill, "web_ambush")
    H.near(shot.duration, .264)
    local deadline = pet.components.pal_genetics.skill_cooldowns.web_ambush
    H.near(deadline, firedAt + skills.Skills.web_ambush.cooldown)
    H.equal(cast.release(pet, cast), false)
    H.equal(hits, 0) H.equal(enemy.components.health.currenthealth, 100)
    H.equal(enemy._pal_web_partner, nil) H.equal(enemy._pal_web_until, nil)
    finish(sg)
    -- The SG clock advances independently of the caster's scheduled tasks.
    S.time = math.max(S.time, firedAt + shot.duration)
    S.runTasks(pet)
    H.equal(hits, 1)
    H.equal(enemy.components.health.currenthealth < 100, true)
    H.equal(enemy._pal_slow_until > GetTime(), true)
    H.equal(enemy._pc_slows[1].skill,"web_ambush")
    H.equal(enemy.components.locomotor.multiplier < 1,true)
    H.equal(enemy._pal_web_partner, pet) H.near(enemy._pal_web_until, GetTime() + 4)
    H.equal(pet.components.pal_genetics.skill_cooldowns.web_ambush, deadline)
end)

H.test("Skill cast: web launch and rejected arrival cannot mark a cooperation target", function()
    local pet, target = setup("spider_warrior", "web_ambush")
    local attempts = 0
    target.components.combat.GetAttacked = function() attempts = attempts + 1 return false end
    local ok, damage, deferred = skills.TriggerSkill(pet, "web_ambush", target)
    H.equal(ok, true) H.equal(deferred, true) H.equal(damage, 0)
    H.equal(pet.events.pal_skill_used.skill, "web_ambush")
    H.equal(target._pal_web_partner, nil)
    S.advance(pet.events.pal_projectile_launched.duration) S.runTasks(pet)
    H.equal(attempts, 1) H.equal(target._pal_slow_until, nil)
    H.equal(target._pal_web_partner, nil) H.equal(target._pal_web_until, nil)
    H.equal(ready(pet, "web_ambush"), false)
end)

H.test("Skill cast: no server clock rejects a projectile without spending cooldown", function()
    local pet, enemy = setup("cave_bat", "echo_strike")
    pet.DoTaskInTime = nil
    local ok, why = skills.TriggerSkill(pet, "echo_strike", enemy, true)
    H.equal(ok, false) H.equal(why, "NO_CLOCK")
    H.equal(ready(pet, "echo_strike"), true)
    H.equal(enemy.components.health.currenthealth, 100)
    H.equal(pet.events and pet.events.pal_projectile_launched, nil)
    H.equal(pet.events and pet.events.pal_skill_used, nil)
end)

H.test("Skill cast: auras and shields use actions; escapes stay immediate", function()
    local pet, enemy, sg = setup("beefalo", "rock_shell")
    assert(skills.RequestSkill(pet, "rock_shell"))
    H.equal(sg.statemem.cast.clip, "guard")
    finish(sg)
    H.equal(ready(pet, "rock_shell"), false)
    S.reset()
    pet, enemy, sg = setup("bee", "life_bloom")
    pet.components.health:SetPercent(.5)
    assert(skills.RequestSkill(pet, "life_bloom"))
    H.equal(sg.statemem.cast.clip, "guard")
    finish(sg)
    H.equal(ready(pet, "life_bloom"), false)
    S.reset()
    pet, enemy, sg = setup("hound", "agile_escape")
    pet.components.health:SetPercent(.25)
    assert(skills.RequestSkill(pet, "agile_escape"))
    H.equal(sg.currentstate.name, "idle")
    H.equal(ready(pet, "agile_escape"), false)
end)
