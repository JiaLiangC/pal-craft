local H = require("harness")
local S = require("support")
local combat = require("palcraft/pal_combat")
local skills = require("palcraft/pal_skills")
local slows = require("palcraft/slow_effect")

local function enemy()
    local target = S.entity("spider", 1)
    target:AddComponent("health")
    target:AddComponent("combat")
    target:AddComponent("locomotor")
    local move = target.components.locomotor
    function move:RemoveExternalSpeedMultiplier(_, id)
        H.equal(id, "pal_slow")
        self.multiplier = nil
    end
    return target, move
end

H.test("Effects: the strongest slow wins without resetting weaker lifetimes", function()
    local target, move = enemy()
    local a, b = S.entity("a"), S.entity("b")
    slows.Apply(target, a, "web", .8, 10)
    S.advance(2)
    H.near(move.multiplier, .8)
    S.advance(1)
    slows.Apply(target, b, "web", .5, 4)
    S.advance(2)
    H.near(move.multiplier, .5)
    H.near(target._pal_slow_until, 10)
    S.advance(3)
    S.runTasks(target)
    H.near(move.multiplier, .8)
    H.near(target._pal_combat_buffs.pal_slow.slow, .8)
    S.advance(3)
    S.runTasks(target)
    H.equal(move.multiplier, nil)
    H.equal(target._pal_slow_until, nil)
    H.equal(target._pal_combat_buffs.pal_slow, nil)
    H.equal(#target.listeners.death, 0)
end)

H.test("Effects: refresh, simultaneous expiry and old callbacks cannot clear a new slow", function()
    local target, move = enemy()
    local caster = S.entity("caster")
    slows.Apply(target, caster, "ice", .5, 4)
    local obsolete = target._pc_slows.task.fn
    slows.Apply(target, caster, "web", .8, 4)
    H.near(move.multiplier, .5)
    H.equal(#target._pc_slows, 2)
    slows.Apply(target, caster, "ice", .6, 4)
    H.equal(#target._pc_slows, 2)
    H.near(move.multiplier, .6)
    combat.Cleanse(target)
    H.equal(move.multiplier, nil)
    slows.Apply(target, caster, "web", .7, 4)
    obsolete()
    H.near(move.multiplier, .7)
    target:PushEvent("enterlimbo")
    H.equal(move.multiplier, nil)
    slows.Apply(target, caster, "web", .7, 4)
    target:PushEvent("death")
    H.equal(target._pc_slows, nil)
    H.equal(move.multiplier, nil)
end)

H.test("Effects: removing one source cannot revive its cancelled wakeup at the same deadline", function()
    local target, move = enemy()
    local a, b = S.entity("a"), S.entity("b")
    slows.Apply(target,a,"web",.8,8)
    local old = target._pc_slows.task
    slows.Apply(target,b,"web",.4,3)
    H.equal(old.cancelled,true)
    assert(slows.Remove(target,b,"web"))
    H.equal(slows.Remove(target,b,"web"),false)
    local current = target._pc_slows.task
    old.fn()
    H.equal(target._pc_slows.task,current)
    H.near(move.multiplier,.8)
    local value, last = slows.Read(target)
    H.near(value,.8)
    H.near(last,8)
    S.advance(8)
    H.equal(slows.Read(target),nil)
    H.equal(target._pc_slows.task,current)
    S.runTasks(target)
    H.equal(move.multiplier,nil)
    H.equal(target._pc_slows,nil)
end)

H.test("Effects: synchronous cleanse and recast publish only the current projection", function()
    local target, move = enemy()
    local caster = S.entity("caster")
    local set = move.SetExternalSpeedMultiplier
    local events = {}
    target:ListenForEvent("pal_combat_buff",function(_,event) events[#events+1] = event.effect.slow end)
    function move:SetExternalSpeedMultiplier(source,id,n)
        set(self,source,id,n)
        if n == .5 then
            slows.Clear(target)
            slows.Apply(target,caster,"ice",.7,4)
        end
    end
    slows.Apply(target,caster,"web",.5,4)
    H.equal(#events,1)
    H.near(events[1],.7)
    H.near(move.multiplier,.7)
    local old = target._pc_slows.task
    target:Remove()
    H.equal(old.cancelled,true)
    old.fn()
    H.equal(target._pc_slows,nil)
    H.equal(move.multiplier,nil)
end)

H.test("Effects: another effect group has independent deadlines and removal reasons", function()
    local target = enemy()
    local caster = S.entity("caster")
    local ended = {}
    local marks = require("palcraft/effect_sources").New({
        field="_test_marks", combine=math.max,
        accepts=function(value) return value > 0 end, eligible=function() return true end,
        changed=function() end, removed=function(_,reason) ended[#ended+1] = reason end,
    })
    marks.Apply(target,caster,"a",1,5)
    marks.Apply(target,caster,"b",2,2)
    slows.Apply(target,caster,"a",.7,3)
    H.equal(marks.Read(target),2)
    S.advance(2)
    S.runTasks(target)
    H.equal(marks.Read(target),1)
    slows.Clear(target)
    H.equal(#ended,0)
    S.advance(3)
    S.runTasks(target)
    H.equal(ended[1],"expired")
    marks.Apply(target,caster,"a",1,2)
    marks.Clear(target)
    H.equal(ended[2],"cleansed")
    H.equal(#target.listeners.death,0)
end)

H.test("Effects: conditional power replaces base once, not once per matching condition", function()
    local caster = S.pet("hound", S.player(), 12)
    local target = enemy()
    local g = caster.components.pal_genetics.growth
    g.stage, g.form = "evolved", "lunar_wolf"
    local function damage(id)
        local _, row = combat.ComputeDamage(caster, target, caster.pal_species.damage, id)
        return row.physical
    end
    local base = damage("ice_shatter")
    H.equal(base > 0, true)
    target:AddTag("frozen")
    H.near(damage("ice_shatter"), base * 1.5)
    slows.Apply(target, caster, "web", .7, 2)
    H.near(damage("ice_shatter"), base * 1.5)
    target:RemoveTag("frozen")
    H.near(damage("ice_shatter"), base * 1.5)
    S.advance(2)
    H.near(damage("ice_shatter"), base)
    g.form = "pack_leader"
    base = damage("shadow_fang")
    H.equal(base > 0, true)
    target._pal_mark, target.high_armor = GetTime()+2, true
    H.near(damage("shadow_fang"), base * 1.35)
    target.high_armor = false
    S.advance(2)
    H.near(damage("shadow_fang"), base)
end)

H.test("Effects: a rejected or blocked hit cannot spend cover, redirect, or steal kill credit", function()
    local pet = S.pet("hound", S.player())
    assert(skills.SetMode(pet,"combat"))
    local target, guard = enemy(), enemy()
    target._pal_guard = { inst=guard, until_time=8, share=.2 }
    combat.Buff(target,"shield",{heavy_block=.4},8)
    target._pal_last_player, pet._pal_boss_target = "prior", guard
    local parts = { physical=30, raw_physical=50, planar=0, heavy_block="shield" }
    local c = target.components.combat
    c.GetAttacked_Internal = function() return false end
    for _,reason in ipairs({"rejected","blocked","error"}) do
        c.GetAttacked = function()
            if reason == "rejected" then return false end
            if reason == "error" then error("refused") end
            target:PushEvent("blocked", {attacker=pet})
        end
        local ok, landed = pcall(combat.DealDamage, pet, target, parts)
        H.equal(ok, reason ~= "error")
        if ok then H.equal(landed, false) end
        H.equal(target._pal_last_player,"prior")
        H.equal(pet._pal_boss_target,guard)
        H.equal(target._pal_combat_buffs.shield.spent,nil)
        H.equal(guard.components.health.currenthealth,100)
        H.equal(#target.listeners.blocked,0)
    end
    c.GetAttacked = function() target.components.health:DoDelta(-30) end
    local landed,actual = combat.DealDamage(pet,target,parts)
    H.equal(landed,true)
    H.near(actual,30)
    H.equal(target._pal_combat_buffs.shield.spent,true)
    H.near(guard.components.health.currenthealth,90)
end)

H.test("Effects: thorns use resolved damage, including zero after redirection", function()
    local pet, source = S.pet("rocky", S.player(), 5), enemy()
    assert(skills.SetMode(pet, "combat"))
    pet.components.pal_genetics.skills = {"thorn_aura"}
    combat.OnAttacked(pet, {attacker=source, damage=50, damageresolved=0})
    H.near(source.components.health.currenthealth, 100)
    H.equal(source._pal_slow_until, nil)
    combat.OnAttacked(pet, {attacker=source, damage=50, damageresolved=10})
    H.near(source.components.health.currenthealth, 100 - 2 * combat.EffectScale(pet))
    H.equal(source._pal_slow_until, GetTime()+2)
end)

H.test("Effects: death ends existing bloom even when revived before the next tick", function()
    local patient = S.player()
    local bee = S.pet("bee", patient, 5)
    local health = patient.components.health
    local deathListeners = #(patient.listeners.death or {})
    health:SetPercent(.1)
    local bloom = skills.Skills.life_bloom
    local recipients = combat.Support(bee,bloom,{patient})
    H.equal(recipients[patient],true)
    H.equal(combat.Support(bee,bloom,{patient})[patient],nil)
    S.advance(2)
    S.runTasks(patient)
    H.equal(health:GetPercent()>.1,true)
    health:SetPercent(0)
    patient:PushEvent("death")
    health:SetPercent(.2)
    S.advance(6)
    S.runTasks(patient)
    H.near(health:GetPercent(),.2)
    H.equal(patient._pal_hot_until.life_bloom,nil)
    H.equal(#patient.listeners.death,deathListeners)
end)

H.test("Effects: a native hit transfers once even when both companions guard each other", function()
    local p, source = S.player(), enemy()
    local ally, guard = S.pet("hound", p), S.pet("beefalo", p)
    for _, pet in ipairs({ally, guard}) do
        pet.components.pal_genetics:InstallCombat()
        pet.components.health:SetPercent(1)
    end
    local a, b = ally.components.health, guard.components.health
    local left, right = a.currenthealth, b.currenthealth
    ally._pal_guard = {inst=guard, until_time=4, share=.2}
    guard._pal_guard = {inst=ally, until_time=4, share=.2}
    ally.components.combat:GetAttacked(source, 10)
    H.near(left - a.currenthealth, 8)
    H.near(right - b.currenthealth, 2)
    S.advance(4)
    ally.components.combat:GetAttacked(source, 10)
    H.near(left - a.currenthealth, 18)
    H.near(right - b.currenthealth, 2)
end)

H.test("Effects: owner cover respects internal rejection, shields once and leaves native armor intact", function()
    local p, source = S.player(), enemy()
    p:AddComponent("combat")
    local c, hits, reject = p.components.combat, {}, true
    function c:GetAttacked_Internal(_, damage, weapon, stimuli, special)
        if reject then return false, "blocked" end
        hits[#hits+1] = { damage, special.planar }
        p.components.health:DoDelta(-damage)
        return true, "accepted"
    end
    local payload = {planar=10}
    local function hit()
        return c:GetAttacked_Internal(source, 20, nil, nil, payload)
    end
    combat.Buff(p,"veil",{heavy_block=.4, planar_defense=4},6)
    local ok, reason = hit()
    H.equal(ok,false)
    H.equal(reason,"blocked")
    H.equal(p._pal_combat_buffs.veil.spent,nil)
    reject = false
    assert(hit() and hit())
    H.near(hits[1][1],12)
    H.near(hits[2][1],20)
    H.near(hits[2][2],6)
    H.near(payload.planar,10)
    S.advance(6)
    assert(hit())
    H.near(hits[3][2],10)
end)

H.test("Effects: revival penalty is not a missing heal and taunt alone grants no interception", function()
    local p = S.player()
    p:AddComponent("combat")
    local guard = S.pet("beefalo",p)
    guard.components.health:SetPercent(1)
    local health = p.components.health
    health:SetPercent(.4)
    function health:GetMaxWithPenalty() return self.maxhealth * .4 end
    function health:IsHurt() return self.currenthealth < self:GetMaxWithPenalty() end
    H.equal(combat.SupportTargets(guard,skills.Skills.life_bloom),nil)
    health:SetPercent(.3)
    H.equal(combat.SupportTargets(guard,skills.Skills.life_bloom)[1],p)
    combat.Taunt(guard,3,4)
    H.equal(p._pal_guard,nil)
    combat.Taunt(guard,3,4,.2)
    local before, share = guard.components.health.currenthealth, p._pal_guard.share
    p.components.combat:GetAttacked(enemy(),10)
    H.near(guard.components.health.currenthealth, before - 10 * share)
    H.near(health.currenthealth, 30 - 10 * (1 - share))
end)

H.test("Effects: refresh and replacement invalidate old mark and buff callbacks even with equal expiry", function()
    local target, caster = enemy(), S.pet("hound",S.player())
    local effects = require("palcraft/effect_sources")
    combat.SkillEffects(caster,target,skills.Skills.pack_pounce)
    combat.Buff(target,"vulnerability",{vulnerability=.15},4,caster)
    local mark = effects.Current(target,"mark")
    local shred = effects.Current(target,"buff:vulnerability")
    combat.SkillEffects(caster,target,skills.Skills.pack_pounce)
    combat.Buff(target,"vulnerability",{vulnerability=.2},4,caster)
    H.equal(mark.task.cancelled,true)
    H.equal(shred.task.cancelled,true)
    mark.task.fn()
    shred.task.fn()
    H.near(target._pal_mark,mark.expires)
    H.near(target._pal_combat_buffs.vulnerability.vulnerability,.2)
    combat.Cleanse(target)
    H.near(target._pal_mark,mark.expires)
    target:PushEvent("enterlimbo")
    H.equal(target._pc_effect_slots,nil)
    H.equal(target._pal_mark,nil)
    H.equal(target._pal_combat_buffs.vulnerability,nil)
    H.equal(#target.listeners.onremove,0)
end)

H.test("Effects: a scheduler without cancellation handles still rejects an obsolete wakeup", function()
    local target = enemy()
    local callbacks = {}
    function target:DoTaskInTime(_, fn) callbacks[#callbacks+1] = fn end
    local a, b = S.entity("first"), S.entity("second")
    slows.Apply(target,a,"web",.8,4)
    local old = callbacks[1]
    slows.Apply(target,b,"ice",.6,2)
    assert(slows.Remove(target,b,"ice"))
    local count = #callbacks
    old()
    H.equal(#callbacks,count)
    H.near(slows.Read(target),.8)
end)

H.test("Effects: only the current guardian owns a link and source death ends it immediately", function()
    local p = S.player()
    p:AddComponent("combat")
    p.components.health:SetPercent(.4)
    local first, nextGuard = S.pet("beefalo",p), S.pet("beefalo",p)
    local effects = require("palcraft/effect_sources")
    combat.Taunt(first,3,4,.2)
    local old = effects.Current(p,"guard")
    combat.Taunt(nextGuard,3,4,.2)
    old.task.fn()
    first:PushEvent("death")
    H.equal(p._pal_guard.inst,nextGuard)
    nextGuard:PushEvent("death")
    H.equal(p._pal_guard,nil)
    H.equal(effects.Current(p,"guard"),nil)
    p.components.combat:GetAttacked(enemy(),10)
    H.near(p.components.health.currenthealth,30)
end)

H.test("Effects: a stale calculated heavy hit cannot claim a replacement shield", function()
    local pet = S.pet("hound",S.player())
    assert(skills.SetMode(pet,"combat"))
    local target = enemy()
    combat.Buff(target,"veil",{heavy_block=.4},6)
    local original = target._pal_combat_buffs.veil
    local parts = {physical=30, raw_physical=50, planar=0, heavy_block="veil", heavy_instance=original}
    combat.Buff(target,"veil",{heavy_block=.4},6)
    H.equal(combat.DealDamage(pet,target,parts),false)
    H.equal(target._pal_combat_buffs.veil.spent,nil)
    H.equal(original.spent,nil)
    H.equal(target.components.health.currenthealth,100)
    S.advance(6)
    S.runTasks(target)
    H.equal(target._pal_combat_buffs.veil,nil)
end)

H.test("Effects: attached bloom keeps six patient-owned beats, including the last before natural expiry", function()
    local patient = S.player()
    local first, other = S.pet("bee",patient,5), S.pet("bee",patient,5)
    local health, bloom = patient.components.health, skills.Skills.life_bloom
    local calls, delta = 0, health.DoDelta
    health:SetPercent(.1)
    function health:DoDelta(n, ...)
        calls = calls+1
        if calls == 6 then
            H.equal(combat.Support(other,bloom,{patient})[patient],nil)
        end
        return delta(self,n,...)
    end
    assert(combat.Support(first,bloom,{patient})[patient])
    local effect = require("palcraft/effect_sources").Current(patient,"hot:life_bloom")
    local repeatFirst = effect.pending[1].fn
    first:Remove()
    H.equal(calls,0)
    for i=1,6 do
        S.advance(1)
        S.runTasks(patient)
        repeatFirst()
        H.equal(calls,i)
    end
    H.equal(patient._pal_hot_until.life_bloom,nil)
    assert(combat.Support(other,bloom,{patient})[patient])
    patient:PushEvent("enterlimbo")
    S.advance(7)
    S.runTasks(patient)
    H.equal(calls,6)
end)
