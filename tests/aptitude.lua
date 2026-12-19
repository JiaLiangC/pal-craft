local H, S = require("harness"), require("support")
local aptitude = require("palcraft/aptitude")
local species = require("palcraft/species")
local growth = require("palcraft/pal_growth")
local combat = require("palcraft/pal_combat")
local skills = require("palcraft/pal_skills")
local record = require("palcraft/record")

local function row(id, form, offset)
    return { species = id, form = form, stage = form and "evolved" or "stage1",
        level = form and 12 or 1, career = { aptitude_offset = offset or 0 } }
end

H.test("Aptitude: every branch and all 41 legal offsets conserve the same 200 points", function()
    local branches, fighters = 0, 0
    for _, id in ipairs(species.Ordered) do
        local def = species.Get(id)
        if def.can_fight then fighters = fighters + 1 end
        local function check(form)
            local baseline = (form or def).aptitude
            local previous = 0
            for delta = -20, 20 do
                local pet = row(id, form and form.id, delta)
                local p = aptitude.Profile(pet)
                H.equal(p.production + p.combat + p.support, 200)
                H.equal(p.production >= previous and p.production <= 180, true)
                H.equal(p.production - baseline.production, p.applied_offset)
                H.equal(p.offset, delta)
                H.equal(math.abs(p.applied_offset) <= math.abs(delta), true)
                H.equal(p.combat == 0, id == "butterfly")
                if id == "butterfly" then
                    H.equal(p.flower + p.farm, p.production)
                    H.equal(p.support, baseline.support - p.applied_offset)
                else
                    H.equal(p.combat, baseline.combat - p.applied_offset)
                    H.equal(p.support, baseline.support)
                    H.equal(p.combat >= 20 and p.combat <= 180, true)
                end
                previous = p.production
            end
        end
        check()
        for _, form in ipairs(def.forms) do branches = branches + 1 check(form) end
    end
    H.equal(#species.Ordered, 27)
    H.equal(branches, 44)
    H.equal(fighters, 26)
end)

H.test("Aptitude: id roll survives records, old saves are neutral, forged offsets are rejected", function()
    local pet = S.data("KU_budget", "pigman", 1)
    H.equal(aptitude.Profile(pet).offset, aptitude.RollOffset(pet.id))
    local original = aptitude.Profile(pet).production
    pet.shiny, pet.nature, pet.abilities = true, "brave", { "huge_power", "tough_claws" }
    H.equal(aptitude.Profile(assert(record.Validate(pet))).production, original)
    pet.career.aptitude_offset = nil
    H.equal(aptitude.Profile(assert(record.Validate(pet))).production, 140)
    for _, invalid in ipairs({ 21, -21, 1.5, 0 / 0, "15" }) do
        pet.career.aptitude_offset = invalid
        H.equal(record.Validate(pet), nil)
    end
end)

H.test("Aptitude: branch replaces baseline, raw offset survives clipping, ascension and packing", function()
    local base = row("pigman", nil, 15)
    H.equal(aptitude.Profile(base).production, 155)
    H.equal(aptitude.Profile(base, "moon_pig").production, 75)
    H.equal(aptitude.Profile(base, "moon_pig").combat, 125)
    H.equal(aptitude.Profile(base, "forest_foreman").production, 180)
    H.equal(aptitude.Profile(base, "forest_foreman").applied_offset, 10)
    H.equal(aptitude.Profile(base, "forest_foreman").offset, 15)
    local player = S.player()
    local pet = S.pet("pigman", player, 20)
    local g = pet.components.pal_genetics
    g.career.aptitude_offset = 15
    H.equal(growth.SetEverstone(pet, true), true)
    H.equal(skills.SetMode(pet, "combat"), true)
    H.equal(aptitude.Profile(pet).combat, 20)
    H.equal(skills.SetMode(pet, "work"), true)
    pet.pal_evolution_context = { materials = { purebrilliance = 1 }, progress = { alterguardian_phase3 = true } }
    player.components.inventory:GiveItem(S.item("purebrilliance"))
    H.equal(growth.Ascend(pet, "lunar"), true)
    local packed = assert(record.FromInst(pet))
    H.equal(packed.career.ascended_from, "forest_foreman")
    H.equal(packed.career.aptitude_offset, 15)
    H.equal(aptitude.Profile(packed).production, 180)
    H.equal(record.ApplyTo(pet, packed), true)
    H.equal(aptitude.Profile(pet).combat, 20)
    packed.career.ascended_from = "ash_hound"
    H.equal(record.Validate(packed), nil)
end)

H.test("Aptitude: job weights stay fixed, flower and farm are disjoint, water is not a third pool", function()
    local pig = row("pigman")
    H.equal(aptitude.Rank(pig, "chop"), 3)
    H.equal(aptitude.Rank(pig, "haul"), 2)
    H.equal(aptitude.Rank(pig, "mine"), 0)
    H.equal(aptitude.WorkIndex(pig, "mine"), nil)
    H.equal(aptitude.WorkIndex(pig, "guard"), nil)
    H.near(aptitude.WorkIndex(pig, "chop"), 140 * 120 / 110)
    H.near(aptitude.WorkIndex(pig, "haul"), 140 * 100 / 110)
    pig.career.mode = "combat"
    H.near(aptitude.WorkIndex(pig, "chop"), 140 * 120 / 110)
    H.equal(aptitude.WorkIndex("bee", "apiary"), 100)
    H.equal(aptitude.WorkIndex("butterfly", "flower"), 120)
    H.equal(aptitude.WorkIndex("butterfly", "tend"), 40)
    H.equal(aptitude.WorkIndex("butterfly", "water"), 40)
    H.equal(aptitude.WorkIndex("butterfly", "plant"), nil)
    H.equal(aptitude.Rank("butterfly", "water"), 1)
    H.equal(aptitude.Rank("butterfly", "tend"), 2)
    H.equal(aptitude.Rank("butterfly", "guard"), 0)
end)

H.test("Aptitude: production changes action time only; vertical boosts use the same naked baseline", function()
    local a, b = row("firehound", "hearth_chef"), row("firehound", "ash_hound")
    local chef, fighter = growth.GetStats(a, "kindle"), growth.GetStats(b, "kindle")
    H.equal(chef.aptitude.production, 150)
    H.equal(fighter.aptitude.combat, 170)
    H.equal(chef.work > fighter.work, true)
    H.equal(chef.damage < fighter.damage, true)
    H.equal(chef.health, fighter.health)
    H.equal(chef.cargo, fighter.cargo)
    H.equal(chef.move, fighter.move)
    H.equal(chef.hunger, fighter.hunger)
    a.abilities, a.gear, a.skills = { "glutton", "gourmet" }, "pc_precision_gear", { "hearth_cook" }
    a.career.meal_day = TheWorld.state.cycles
    local full = growth.GetStats(a, "kindle")
    H.near(full.work, chef.work * 1.2 * 1.15 * 1.3 * 1.2)
    H.near(growth.WorkSpeed(full, 1.2), chef.work * 2.2)
    H.near(growth.WorkSpeed(full, 1), full.work)
end)

H.test("Aptitude: equipment, planar finishers, wet hits and multi-hit skills cannot bypass weak combat", function()
    local enemy = { element = "grass", wet = true, faction = "lunar", pal_world_context = {} }
    combat.Buff(enemy, "test", { vulnerability = .15 }, 4)
    local function hit(pet, skill, multiplier)
        local def = species.Get(pet.species)
        local hits = skill and skills.Skills[skill].hits or 1
        local damage, parts = combat.ComputeDamage(pet, enemy, def.damage / hits, skill, multiplier)
        H.near(damage, parts.physical + parts.planar)
        H.equal(damage * hits <= growth.GetStats(pet).base_damage * (skill and 2.8 or 2.3) + 1e-8, true)
        return damage * hits, parts
    end
    local worker, fighter = row("firehound", "hearth_chef"), row("firehound", "ash_hound")
    for _, pet in ipairs({ worker, fighter }) do
        pet.gear, pet.abilities = "pc_void_fang", { "glutton", "planar_bond" }
        pet.career.mode = "combat"
    end
    local plain, base = hit(worker)
    H.equal(plain > 0 and plain < hit(fighter), true)
    H.equal(hit(worker, "void_raid") > 0, true)
    H.equal(hit(worker, "void_raid") < hit(fighter, "void_raid"), true)
    H.equal(hit(worker, "flame_combo") < hit(fighter, "flame_combo"), true)
    local _, bounce = combat.ComputeDamage(worker, enemy, species.Get("firehound").damage * .3)
    H.near(bounce.raw_physical, base.raw_physical * .3)
    H.near(bounce.raw_planar, base.raw_planar * .3)
    local _, area = hit(worker, nil, .3)
    H.near(area.raw_physical, base.raw_physical * .3)
    H.near(area.raw_planar, base.raw_planar)
    local _, electric = hit(row("lightninggoat"), nil, 1.5)
    H.near(electric.element_multiplier, 1.5)
    local butterfly = row("butterfly", "flower_rambler", -20)
    butterfly.career.mode, butterfly.gear, butterfly.abilities = "combat", "pc_void_fang", { "planar_bond" }
    H.equal(growth.GetStats(butterfly).mode, "work")
    H.equal(hit(butterfly), 0)
    H.equal(hit(butterfly, "void_raid"), 0)
    H.equal(combat.EffectScale(butterfly), 0)
end)

H.test("Aptitude: explicit focus switches only eligible workers after full validation; retreat includes everyone", function()
    local owner = S.player()
    local butterfly, rabbit, dog = S.pet("butterfly", owner), S.pet("rabbit", owner), S.pet("hound", owner)
    local target = S.entity("spider", 2)
    target:AddComponent("health")
    target:AddComponent("combat")
    H.equal(combat.ApplyOrder(owner.userid, "focus", owner), false)
    H.equal(growth.GetStats(rabbit).mode, "work")
    H.equal(dog.components.combat.target, nil)
    local ok, count = combat.ApplyOrder(owner.userid, "focus", target)
    H.equal(ok, true)
    H.equal(count, 2)
    H.equal(rabbit.components.combat.target, target)
    H.equal(dog.components.combat.target, target)
    H.equal(growth.GetStats(rabbit).mode, "combat")
    H.equal(growth.GetStats(butterfly).mode, "work")
    H.equal(butterfly.pal_combat_order, nil)
    H.equal(butterfly.components.combat.target, nil)
    H.equal(combat.ApplyOrder(owner.userid, "retreat"), true)
    H.equal(butterfly.pal_combat_order.type, "retreat")
end)

H.test("Aptitude: a full pack vetoes combat and branch changes before any preset change or payment", function()
    local owner = S.player()
    local rabbit, rocky = S.pet("rabbit", owner), S.pet("rocky", owner, 11)
    local g = rocky.components.pal_genetics
    g.growth.level, g.growth.xp = 12, growth.XpThresholds[12]
    local bag, cargo = S.inventory(rocky, 4), S.item("berries")
    rocky.components.container, bag.slots[4] = bag, cargo
    local ok, reason = combat.ApplyOrder(owner.userid, "protect")
    H.equal(ok, false)
    H.equal(reason, "PACK_FULL")
    H.equal(growth.GetStats(rabbit).mode, "work")
    H.equal(growth.GetStats(rocky).mode, "work")
    local ctx = { materials = { marble = 1 } }
    owner.components.inventory:GiveItem(S.item("marble"))
    ok, reason = growth.Evolve(rocky, "rock_guard", ctx)
    H.equal(ok, false)
    H.equal(reason, "PACK_FULL")
    H.equal(bag.slots[4], cargo)
    H.equal(ctx.materials.marble, 1)
    H.equal(owner.components.inventory:Has("marble", 1), true)
    H.equal(g.growth.stage, "morphed")
    bag.slots[1], bag.slots[4] = cargo, nil
    H.equal(growth.Evolve(rocky, "rock_guard", ctx), true)
    H.equal(growth.GetStats(rocky).mode, "combat")
    H.equal(aptitude.Profile(rocky).form, "rock_guard")
end)

H.test("Aptitude: every eligible species can equip and land a real attack, not just a preview", function()
    local fighters = 0
    for _, id in ipairs(species.Ordered) do
        S.reset()
        local owner = S.player()
        local pet = S.pet(id, owner, 5)
        pet.components.pal_genetics:InstallCombat()
        local enemy = S.entity("spider", 2)
        enemy:AddComponent("health")
        enemy:AddComponent("combat")
        local skill = "instinct_strike"
        if id == "butterfly" then
            H.equal(pet.pal_species.combat_role, "none")
            H.equal(skills.Learn(pet, skill), false)
            H.equal(combat.ApplyOrder(owner.userid, "protect"), false)
            H.equal(pet.components.pal_companion:Assist(enemy), false)
            H.equal(pet.components.combat:CalcDamage(enemy), 0)
        else
            if not skills.Compatible(pet, skill) then skill = skills.DefaultSkillFor(id, "stage1") end
            H.equal(skills.Skills[skill].power ~= nil, true)
            if not skills.Knows(pet, skill) then H.equal(skills.Learn(pet, skill), true) end
            H.equal(combat.ApplyOrder(owner.userid, "protect"), true)
            if not skills.IsEquipped(pet, skill) then H.equal(skills.EquipSkill(pet, 1, skill), true) end
            H.equal(pet.components.pal_companion:Assist(enemy), true)
            H.equal(pet.components.combat:CalcDamage(enemy) > 0, true)
            local hp = enemy.components.health.currenthealth
            H.equal(skills.TriggerSkill(pet, skill, enemy), true)
            H.equal(enemy.components.health.currenthealth < hp, true)
            fighters = fighters + 1
        end
    end
    H.equal(fighters, 26)
end)

H.test("Aptitude: combat healing and shared shields use combat, not care or utility points", function()
    local owner = S.player()
    local bee = S.pet("bee", owner, 20)
    local g = bee.components.pal_genetics
    g.career.aptitude_offset = 0
    local function support(form)
        g.growth.form = form
        owner.components.health:SetPercent(.1)
        combat.Support(bee, skills.Skills.honey_aid)
        combat.Support(bee, skills.Skills.shadow_curtain)
        return owner.components.health:GetPercent(), owner._pal_combat_buffs.shadow_curtain, growth.GetStats(bee).care
    end
    local farmHeal, farmCover, farmCare = support("apiary_steward")
    local medHeal, medCover, medCare = support("holy_honey_healer")
    H.equal(farmHeal > .1 and farmHeal < medHeal, true)
    H.equal(farmCover.planar_defense < medCover.planar_defense, true)
    H.equal(farmCover.heavy_block < medCover.heavy_block, true)
    H.equal(farmCare, medCare)
end)

H.test("Combat: retreat and standby suppress owner assists, direct hits and skills until explicitly resumed", function()
    local owner = S.player()
    local pet = S.pet("hound", owner)
    local c = pet.components
    c.pal_genetics:InstallCombat()
    local enemy = S.entity("spider", 2)
    enemy:AddComponent("health")
    enemy:AddComponent("combat")
    local function blocked()
        H.equal(combat.CanTarget(pet, enemy), false)
        H.equal(c.pal_companion:Assist(enemy), false)
        H.equal(combat.TrySynergy(owner, enemy, "combo"), false)
        H.equal(skills.TriggerSkill(pet, "pack_pounce", enemy), false)
        H.equal(c.pal_genetics.skill_cooldowns.pack_pounce, nil)
        H.equal(c.combat:CalcDamage(enemy), 0)
        H.equal(c.combat.target, nil)
        H.equal(enemy.components.health.currenthealth, 100)
    end
    assert(combat.ApplyOrder(owner.userid, "focus", enemy))
    assert(combat.ApplyOrder(owner.userid, "retreat"))
    blocked()
    assert(combat.ApplyOrder(owner.userid, "focus", enemy))
    H.equal(c.combat.target, enemy)
    assert(combat.ApplyOrder(owner.userid, "retreat"))
    assert(c.pal_worker:SetFollowOnly(true))
    H.equal(pet.pal_combat_order, nil)
    H.equal(c.pal_companion:Assist(enemy), true)
    assert(c.pal_worker:SetStandby(true))
    blocked()
    assert(c.pal_worker:SetFollowOnly(true))
    H.equal(c.pal_companion:Assist(enemy), true)
    H.equal(skills.TriggerSkill(pet, "pack_pounce", enemy), true)
    H.equal(enemy.components.health.currenthealth < 100, true)
end)

local function firehoundBench(form)
    S.reset()
    local owner = S.player()
    local pet = S.pet("firehound", owner, 11)
    local c, inv = pet.components, owner.components.inventory
    local g = c.pal_genetics
    g:InstallCombat()
    g.career.aptitude_offset, g.career.origin = 0, "born"
    g.growth.level, g.growth.xp = 20, growth.XpThresholds[20]
    inv:GiveItem(S.item("redgem", 1))
    assert(growth.Evolve(pet, form, { materials = { redgem = 1 } }))
    assert(g:SetAbilities({ "glutton", "tough_claws" }))
    local gear = S.spawn("pc_void_fang")
    inv:GiveItem(gear)
    H.equal(c.pal_bond:Equip(owner, gear.prefab, gear), false)
    local use = require("components/pal_capture").UseItemOn
    local moves = { "void_raid", "despair_hammer", "firestorm" }
    local books = {}
    for i, id in ipairs(moves) do
        books[i] = S.spawn("pc_skillbook_" .. id)
        inv:GiveItem(books[i])
        H.equal(use(owner, pet, books[i]), false)
        H.equal(books[i]:IsValid(), true)
    end
    TheWorld.components.pal_society.boss_personal[owner.userid] = {
        daywalker = { count = 1 }, stalker_atrium = { count = 1 },
        shadowthrall = { count = 1 }, dragonfly = { count = 1 } }
    assert(c.pal_bond:Equip(owner, gear.prefab, gear))
    H.equal(gear:IsValid(), false)
    assert(skills.SetMode(pet, "combat"))
    for i, id in ipairs(moves) do
        assert(use(owner, pet, books[i]))
        H.equal(books[i]:IsValid(), false)
        assert(skills.EquipSkill(pet, i, id))
    end
    local saved = assert(record.FromInst(pet))
    H.equal(table.concat(saved.skills, ","), table.concat(moves, ","))
    local target = S.entity("deerclops", 1)
    target:AddTag("epic") target:AddTag("_combat")
    target:AddComponent("health") target:AddComponent("combat")
    local hp = target.components.health
    hp:SetMaxHealth(1000000) hp:SetPercent(1)
    local total, casts = 0, {}
    function target.components.combat:GetAttacked(attacker, physical, weapon, _, special)
        local damage = physical + (special and special.planar or 0)
        hp:DoDelta(-damage)
        total = total + damage
        attacker:PushEvent("onhitother", { target = target, damage = damage, weapon = weapon })
    end
    pet:ListenForEvent("pal_skill_used", function(_, data)
        casts[data.skill] = (casts[data.skill] or 0) + 1
    end)
    g:WatchOwner()
    assert(combat.ApplyOrder(owner.userid, "focus", target))
    -- Independent component harness: 150 owner hits and 30 pet attacks in
    -- [0,60), with the owner hit delivered before a simultaneous 2s tick.
    for frame = 0, 149 do
        S.time = frame * .4
        owner:PushEvent("onhitother", { target = target })
        if frame % 5 == 0 then
            if frame > 0 then g:Tick() end
            local physical, planar = c.combat:CalcDamage(target)
            target.components.combat:GetAttacked(pet, physical, nil, nil, planar)
        end
    end
    H.near(1000000 - hp.currenthealth, total)
    -- All three direct attacks share the same six-second rhythm. Neither
    -- the combo nor the periodic tick may insert a bonus cast between them.
    H.equal(casts.void_raid, 4)
    H.equal(casts.despair_hammer, 3)
    H.equal(casts.firestorm, 3)
    return total
end
H.test("Aptitude: both firehound builds are obtainable but the chef cannot match the fighter", function()
    local chef = firehoundBench("hearth_chef")
    local fighter = firehoundBench("ash_hound")
    H.equal(chef > 0 and chef < fighter, true)
end)

H.test("Combat: native attacks and public hits share one mitigation pass with legacy fallback", function()
    for _, internal in ipairs({ true, false }) do
        S.reset()
        local pet = S.pet("rocky", S.player(), 5)
        local c, calls = pet.components, {}
        local attacker, weapon = S.entity("spider"), S.item("spear")
        local sp = { planar = 8 }
        local entry = internal and "GetAttacked_Internal" or "GetAttacked"
        c.combat[entry] = function(self, source, amount, tool, stimuli, special, native, extra)
            H.equal(self, c.combat)
            H.equal(source, attacker)
            H.equal(tool, weapon)
            H.equal(stimuli, "physical")
            H.equal(special, sp)
            calls[#calls + 1] = { amount = amount, native = native }
            return "original", extra
        end
        if internal then
            function c.combat:GetAttacked(source, amount, tool, stimuli, special)
                self:GetAttacked_Internal(source, amount, tool, stimuli, special, nil)
            end
        end
        c.pal_genetics:InstallCombat()
        c.pal_genetics:InstallCombat()
        combat.Buff(pet, "cover", { reduction = .25 }, 10)
        c.combat:GetAttacked(attacker, 40, weapon, "physical", sp)
        local result, extra = c.combat[entry](c.combat, attacker, 40, weapon, "physical", sp, true, "tail")
        H.equal(result, "original")
        H.equal(extra, "tail")
        H.equal(#calls, 2)
        H.equal(calls[1].native, nil)
        H.equal(calls[2].native, true)
        H.near(calls[1].amount, 30)
        H.near(calls[2].amount, 30)
        pet._pal_calculated_damage = true
        c.combat:GetAttacked(attacker, 30, weapon, "physical", sp)
        H.near(calls[3].amount, 30)
    end
end)
