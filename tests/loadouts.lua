local H, S = require("harness"), require("support")
local skills, record = require("palcraft/pal_skills"), require("palcraft/record")
local species = require("palcraft/species")

H.test("Loadouts: every ordinary worker except butterfly can learn a suitable attack", function()
    local count = 0
    for id, def in pairs(species.All) do
        local data = S.data(nil, id)
        local attack
        for _, skill in ipairs(skills.Ordered) do
            local d = skills.Skills[skill]
            if d.category == "combat" and d.power and skills.Compatible(data, skill) then attack = skill break end
        end
        H.equal(attack ~= nil, id ~= "butterfly", id)
        if attack then
            if not skills.IsEquipped(data, attack) then H.equal(skills.Learn(data, attack), true) end
            local learned = #data.learned_skills
            H.equal(skills.SetMode(data, "combat"), true)
            H.equal(skills.ActivePreset(data), "adventure")
            H.equal(skills.EquipSkill(data, 1, attack), true)
            H.equal(#data.learned_skills, learned)
            H.equal(assert(record.Validate(data)).skills[1], attack)
        else
            H.equal(skills.Learn(data, "instinct_strike"), false)
            H.equal(skills.BeginDefense(data), false)
        end
        for _, form in ipairs(def.forms) do
            local skill = skills.DefaultSkillFor(id, "evolved", form.id)
            H.equal(skills.Compatible({ species = id, form = form.id, stage = "evolved", level = 12 }, skill), true, form.id)
        end
        count = count + 1
    end
    H.equal(count, 27)
    H.equal(skills.DefaultSkillFor("cave_bat", "stage1"), "echo_strike")
    H.equal(skills.Compatible({ species = "crow" }, "echo_strike"), false)
end)

H.test("Loadouts: independent selections share one learned pool, equipment and cooldown", function()
    local pet = S.pet("pigman", S.player(), 5)
    local g = pet.components.pal_genetics
    H.equal(skills.Learn(pet, "instinct_strike"), true)
    H.equal(skills.Learn(pet, "tidy_pickup"), true)
    H.equal(skills.EquipSkill(pet, 1, "tidy_pickup"), true)
    local known = table.concat(g.learned_skills, ",")
    H.equal(skills.SetPreset(pet, "adventure"), true)
    H.equal(g.skills[1], "instinct_strike")
    H.equal(skills.EquipSkill(pet, 2, "instinct_strike"), false)
    H.equal(skills.EquipSkill(pet, 2, "tidy_pickup"), true)
    H.equal(skills.SetMode(pet, "combat"), true)
    H.equal(skills.CommitCooldown(pet, "instinct_strike"), true)
    local deadline = g.skill_cooldowns.instinct_strike
    for i = 1, 10 do
        H.equal(skills.SetMode(pet, "work"), true)
        H.equal(table.concat(g.skills, ","), "tidy_pickup,timber_combo")
        H.equal(skills.IsEquipped(pet, "instinct_strike"), false)
        H.equal(skills.SetMode(pet, "combat"), true)
        H.equal(table.concat(g.skills, ","), "instinct_strike,tidy_pickup")
    end
    H.equal(table.concat(g.learned_skills, ","), known)
    H.equal(g.skill_cooldowns.instinct_strike, deadline)
    local saved = assert(record.FromInst(pet))
    H.equal(saved.career.skill_cooldowns.instinct_strike, 6)
    S.time = S.time + 30
    H.equal(record.ApplyTo(pet, saved), true)
    H.equal(skills.CanUseSkill(pet, "instinct_strike"), false)
    S.time = S.time + 6
    H.equal(skills.CanUseSkill(pet, "instinct_strike"), true)
    H.equal(skills.SetPreset(pet, "camp"), true)
    H.equal(table.concat(g.skills, ","), "tidy_pickup,timber_combo")
    H.equal(skills.SetPreset(pet, "invalid"), false)
end)

H.test("Loadouts: defense is transient even on save, not a second equipment or cooldown state", function()
    local pet = S.pet("firehound", S.player(), 5)
    local g = pet.components.pal_genetics
    local previous = table.concat(g.skills, ",")
    local growth = require("palcraft/pal_growth")
    local pack = growth.GetStats(pet).pack
    H.equal(skills.BeginDefense(pet), true)
    H.equal(skills.BeginDefense(pet), true)
    H.equal(growth.GetStats(pet).mode, "combat")
    H.equal(growth.GetStats(pet).pack, pack)
    H.equal(skills.ActivePreset(pet), "adventure")
    H.equal(skills.SetPreset(pet, "camp"), false)
    H.equal(skills.EquipSkill(pet, 1, "hearth_cook"), false)
    H.equal(skills.CommitCooldown(pet, "instinct_strike"), true)
    local snapshot = assert(g:OnSave())
    H.equal(snapshot.career.preset, "camp")
    H.equal(table.concat(snapshot.skills, ","), previous)
    H.equal(skills.ActivePreset(pet), "adventure")
    H.equal(skills.EndDefense(pet), true)
    H.equal(table.concat(g.skills, ","), previous)
    H.equal(growth.GetStats(pet).mode, "work")
    H.equal(skills.BeginDefense(pet), true)
    g:OnLoad(snapshot)
    H.equal(skills.IsDefending(pet), false)
    H.equal(skills.ActivePreset(pet), "camp")
    H.equal(growth.GetStats(pet).mode, "work")
    H.equal(g.skill_cooldowns.instinct_strike, GetTime() + 6)
end)

H.test("Loadouts: capped slots and branch revisions keep legal positions without gifting skills", function()
    local data = S.data(nil, "hound", 12)
    data.stage, data.form = "morphed", "base"
    data.skills = { "agile_escape", "pack_pounce" }
    H.equal(skills.SlotCount(data), 2)
    H.equal(skills.EquipSkill(data, 3, "shadow_fang"), false)
    H.equal(skills.Learn(data, "flame_combo"), false)
    data.stage, data.form = "evolved", "flame_wolf"
    skills.UnlockDefaults(data)
    H.equal(table.concat(data.skills, ","), "agile_escape,pack_pounce,flame_combo")
    H.equal(skills.SetPreset(data, "camp"), true)
    H.equal(skills.EquipSkill(data, 1, "flame_combo"), false)
    data.form = "lunar_wolf"
    data.rift_affinity = "lunar"
    local migrated = assert(record.Validate(data))
    H.equal(#migrated.skills, 2)
    H.equal(#migrated.career.reserve_skills, 2)
    H.equal(table.concat(migrated.learned_skills, ","), table.concat(data.learned_skills, ","))
    H.equal(skills.LockReason(migrated, "flame_combo"), "需要进化为炽焰狼王")
    skills.UnlockDefaults(migrated)
    H.equal(skills.SetPreset(migrated, "adventure"), true)
    H.equal(table.concat(migrated.skills, ","), "agile_escape,pack_pounce,cold_breath")
    H.equal(#migrated.learned_skills, #data.learned_skills + 1)
    H.equal(skills.EquipSkill(migrated, 3, "flame_combo"), false)
    H.equal(record.Validate(migrated) ~= nil, true)
end)

H.test("Loadouts: v4 skill history, new identity offsets, strict reserve validation and deep copies", function()
    local data = assert(record.New("rabbit", "KU_old", { id = "legacy-01" }))
    H.equal(data.career.aptitude_offset, require("palcraft/aptitude").RollOffset(data.id))
    data.career = { mode = "work" }
    data.skills, data.learned_skills = { "tidy_pickup" }, { "sample_sort", "tidy_pickup", "shadow_fang" }
    local old = assert(record.Validate(data))
    H.equal(old.career.aptitude_offset, 0)
    H.equal(old.skills[1], "tidy_pickup")
    H.equal(skills.SetMode(old, "combat"), true)
    H.equal(skills.SetMode(old, "work"), true)
    H.equal(old.skills[1], "tidy_pickup")
    H.equal(table.concat(old.learned_skills, ","), "sample_sort,tidy_pickup,shadow_fang")
    local clone = assert(record.Validate(old))
    clone.career.reserve_skills[1] = "changed"
    H.equal(old.career.reserve_skills[1] ~= "changed", true)
    for _, malformed in ipairs({
        { preset = "other" }, { aptitude_offset = 21 }, { aptitude_offset = 1.5 }, { aptitude_offset = -21 },
        { ascended_from = "moon_pig" }, { reserve_skills = { "sample_sort" } },
        { preset = "camp", reserve_skills = { "instinct_strike" } },
        { preset = "camp", reserve_skills = { [2] = "sample_sort" } },
        { preset = "camp", reserve_skills = { "sample_sort", "sample_sort" } },
        { preset = "camp", reserve_skills = { "sample_sort", "tidy_pickup" } },
        { preset = "camp", reserve_skills = { "nonexistent" } },
        { skill_cooldowns = { instinct_strike = 7 } },
    }) do
        data.career = malformed
        H.equal(record.Validate(data), nil)
    end
end)

H.test("Loadouts: butterfly growth, book sources, garden and defensive skills stay distinct", function()
    local data = S.data(nil, "butterfly")
    H.equal(data.skills[1], "flower_sow")
    H.equal(#data.career.garden.known, 3)
    H.equal(skills.Learn(data, "flower_maintain"), false)
    H.equal(skills.Learn(data, "flower_design"), false)
    for _, id in ipairs({ "flower_sow", "flower_maintain", "flower_design", "farm_care", "instinct_strike", "echo_strike" }) do
        H.equal(skills.Books["pc_skillbook_" .. id], nil)
    end
    for _, id in ipairs({ "pollen_mist", "fragrant_company" }) do
        H.equal(skills.LearnFromBook(data, "pc_skillbook_" .. id), true)
        H.equal(skills.LearnFromBook(data, "pc_skillbook_" .. id), false)
    end
    H.equal(skills.Learn(data, "farm_care"), true)
    H.equal(skills.SetPreset(data, "adventure"), true)
    H.equal(data.skills[1], "pollen_mist")
    H.equal(skills.SetMode(data, "combat"), false)
    H.equal(skills.SetPreset(data, "camp"), true)
    H.equal(data.skills[1], "flower_sow")
    data.level, data.stage, data.xp = 5, "morphed", require("palcraft/pal_growth").XpThresholds[5]
    skills.UnlockDefaults(data)
    H.equal(#data.career.garden.known, 4)
    H.equal(data.skills[2], "flower_maintain")
    H.equal(skills.Learn(data, "flower_design"), false)
    data.level, data.stage, data.form, data.xp = 12, "evolved", "flower_rambler", require("palcraft/pal_growth").XpThresholds[12]
    skills.UnlockDefaults(data)
    H.equal(data.skills[3], "flower_design")
    H.equal(#data.learned_skills, 6)
    local clean = assert(record.Validate(data))
    H.equal(table.concat(clean.skills, ","), "flower_sow,flower_maintain,flower_design")
    H.equal(skills.SetPreset(clean, "adventure"), true)
    H.equal(clean.skills[1], "pollen_mist")
    H.equal(clean.skills[2], "fragrant_company")
end)

H.test("Loadouts: profile exposes only one set of cards and guards stale drawers and temporary defense", function()
    require("ui_support")()
    local p = S.player()
    local pet = S.pet("pigman", p, 5)
    local row = require("palcraft/snapshot").Pal(assert(record.FromInst(pet)), pet, p)
    row.preset, row.level, row.stage = "camp", 12, "morphed"
    row.aptitude = require("palcraft/aptitude").Profile(pet)
    local action, args
    local profile = require("widgets/pccompanionprofile")(row, function(name, values) action, args = name, values end)
    local function button(text)
        for _, b in ipairs(profile.focus_buttons) do
            if b.text and b.text:find(text, 1, true) then return b end
        end
    end
    assert(button("天赋")).onclick()
    H.equal(profile.drawer, "talent")
    H.equal(profile:Back(), true)
    assert(button("切到冒险")).onclick()
    H.equal(action, "skill_preset")
    H.equal(args.preset, "adventure")
    local cards = {}
    for _, b in ipairs(profile.focus_buttons) do
        if b.text == "" and b.pc_width < 200 then cards[#cards + 1] = b end
    end
    H.equal(#cards, 3)
    H.equal(cards[2].pc_enabled, true)
    H.equal(cards[3].pc_enabled, false)
    cards[1].onclick()
    H.equal(profile.drawer, "skills")
    local changed = {}
    for k, v in pairs(row) do changed[k] = v end
    changed.preset = "adventure"
    profile:SetPal(changed)
    H.equal(profile.drawer, nil)
    H.equal(assert(button("切到营地")).pc_enabled, true)
    changed.defending = true
    profile:SetPal(changed)
    H.equal(assert(button("临时防卫")).pc_enabled, false)
end)

H.test("Loadouts: shared combat cooldown blocks actual repeated hits in either preset", function()
    for _, row in ipairs({ { "rabbit", "instinct_strike" }, { "cave_bat", "echo_strike" } }) do
        local owner = S.player("KU_" .. row[1])
        local pet = S.pet(row[1], owner)
        pet.components.pal_companion:Bind(owner)
        local id = row[2]
        if not skills.IsEquipped(pet, id) then H.equal(skills.Learn(pet, id), true) end
        H.equal(skills.SetMode(pet, "combat"), true)
        H.equal(skills.EquipSkill(pet, 1, id), true)
        local target = S.entity("spider", 2)
        target:AddComponent("health")
        target:AddComponent("combat")
        local health = target.components.health
        local function hit()
            local hp = health.currenthealth
            local ok, dealt, deferred = skills.TriggerSkill(pet, id, target)
            H.equal(ok, true)
            H.equal(deferred, id == "echo_strike")
            if deferred then
                H.equal(dealt, 0) H.equal(health.currenthealth, hp)
                S.advance(pet.events.pal_projectile_launched.duration)
                S.runTasks(pet)
            end
        end
        local before = health.currenthealth
        hit()
        H.equal(health.currenthealth < before, true)
        local after = health.currenthealth
        H.equal(skills.SetPreset(pet, "camp"), true)
        H.equal(skills.EquipSkill(pet, 1, id), true)
        local ok, why = skills.TriggerSkill(pet, id, target)
        H.equal(ok, false)
        H.equal(why, "COOLDOWN")
        H.equal(health.currenthealth, after)
        S.time = pet.components.pal_genetics.skill_cooldowns[id]
        hit()
        H.equal(health.currenthealth < after, true)
    end
end)

H.test("Loadouts: equipped passive freshness works beyond the old hauling role", function()
    for _, row in ipairs({ { "penguin", "cool" }, { "icehound", "extinguish" }, { "otter", "fish" } }) do
        local d = S.data(nil, row[1], 12)
        if row[1] == "otter" then d.form = "pond_fisher" end
        if not skills.IsEquipped(d, "fresh_saddle") then
            H.equal(skills.Learn(d, "fresh_saddle"), true)
            H.equal(skills.EquipSkill(d, 1, "fresh_saddle"), true)
        end
        H.equal(skills.GetWorkModifiers(d, row[2]).perish, .5)
    end
end)

H.test("Loadouts: mentors cannot teach dormant history, restart known lessons or award duplicate graduation XP", function()
    local p = S.player()
    local camp = S.base(p, 4)
    local teacher, pupil = S.pet("pigman", p, 20), S.pet("pigman", p)
    local tg, pg = teacher.components.pal_genetics, pupil.components.pal_genetics
    local wa, wb = teacher.components.pal_worker, pupil.components.pal_worker
    H.equal(wa:SetFollowOnly(false, camp), true)
    H.equal(wb:SetFollowOnly(false, camp), true)
    local world = require("palcraft/pal_world_loop")
    H.equal(world.RegisterMentor(p.userid, teacher, true), true)
    local function teach(serial, skill)
        wa.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        wb.last_activity = { kind = "chop", site = 7, time = GetTime(), serial = serial }
        return world.MentorTeach(teacher, pupil, skill)
    end
    local ok, why = teach(1, "work_chant")
    H.equal(ok, false)
    H.equal(why, "KNOWN")
    H.equal(teach(1, "replant"), true)
    H.equal(teach(2, "replant"), true)
    H.equal(teach(3, "replant"), true)
    H.equal(skills.Knows(pupil, "replant"), true)
    local xp = pg.growth.xp
    H.equal(teach(4, "replant"), true)
    H.equal(pg.growth.xp, xp)
    tg.learned_skills[#tg.learned_skills + 1] = "horn_intercept"
    pg.growth.stage, pg.growth.form, pg.growth.rift_affinity = "evolved", "moon_pig", "lunar"
    pg.growth.level, pg.growth.xp = 12, require("palcraft/pal_growth").XpThresholds[12]
    H.equal(skills.Compatible(pupil, "horn_intercept"), true)
    H.equal(skills.Compatible(teacher, "horn_intercept"), false)
    ok, why = teach(5, "horn_intercept")
    H.equal(ok, false)
    H.equal(why, "SKILL_INCOMPATIBLE")
end)

H.test("Loadouts: permanent changes reject overflowing packs before job changes or evolution payment", function()
    local p = S.player()
    local _, base = S.base(p, 4)
    local pet = S.pet("rocky", p, 5)
    local w, g = pet.components.pal_worker, pet.components.pal_genetics
    pet:AddComponent("container")
    local bag = pet.components.container
    bag.maxslots = 4
    local cargo = S.item("log")
    H.equal(bag:GiveItem(cargo, 4), true)
    local allowed, reason = skills.SetMode(pet, "combat")
    H.equal(allowed, false)
    H.equal(reason, "PACK_FULL")
    H.equal(skills.ActivePreset(pet), "camp")
    H.equal(skills.SetPreset(pet, "adventure"), true)
    H.equal(skills.BeginDefense(pet), true)
    H.equal(bag:GetItemInSlot(4), cargo)
    H.equal(skills.EndDefense(pet), true)
    H.equal(skills.ActivePreset(pet), "adventure")
    local _, reply = require("palcraft/work_plan").Apply(base, p, pet, { role = "guard" })
    H.equal(reply.status, "blocked")
    H.equal(w.followonly, true)
    H.equal(w.base, nil)
    H.equal(bag:GetItemInSlot(4), cargo)
    local growth = require("palcraft/pal_growth")
    g.growth.level, g.growth.xp = 12, growth.XpThresholds[12]
    local marble = S.item("marble")
    H.equal(p.components.inventory:GiveItem(marble), true)
    allowed, reason = growth.Evolve(pet, "rock_guard", { inventory = p.components.inventory })
    H.equal(allowed, false)
    H.equal(reason, "PACK_FULL")
    H.equal(g.growth.stage, "morphed")
    H.equal(marble:IsValid(), true)
    H.equal(p.components.inventory:GetItemInSlot(1), marble)
    H.equal(bag:GetItemInSlot(4), cargo)
    g.career.mode = "combat"
    g:RefreshStats()
    H.equal(bag:GetItemInSlot(4), cargo)
    H.equal(bag:GetNumSlots(), 4)
    g.career.mode = "work"
    bag:RemoveItem(cargo, true)
    H.equal(skills.CanSetMode(pet, "combat"), true)
end)

H.test("Loadouts: restoring escrow rechecks combat capacity and rolls back the same lot", function()
    local p = S.player()
    local camp, base = S.base(p, 4)
    local pet = S.pet("beefalo", p)
    local w, id = pet.components.pal_worker, pet.components.pal_genetics.id
    H.equal(w:SetFollowOnly(false, camp), true)
    pet:AddComponent("container")
    local bag = pet.components.container
    bag.maxslots = 6
    local retained = S.item("rocks")
    H.equal(bag:GiveItem(retained, 1), true)
    local lot = { item_id = "log", count = 1, meta = { bag = true } }
    local agent = { id = id, pos = { x = 0, z = 0 }, lod = 1, escrow = lot }
    base.alife_agents[id] = agent
    H.equal(skills.CanSetMode(pet, "combat"), true)
    local ok, reason = require("palcraft/pal_alife").Detach(pet, nil, "combat")
    H.equal(ok, false)
    H.equal(reason, "PACK_FULL")
    H.equal(base.alife_agents[id], agent)
    H.equal(agent.escrow, lot)
    H.equal(bag:GetItemInSlot(1), retained)
    H.equal(bag:GetItemInSlot(2), nil)
end)

H.test("Loadouts: profile RPC returns the active preset and rejects stale, duplicate or foreign book requests", function()
    local env = require("t12").environment()
    require("ui_support")()
    local network, json = require("palcraft/network"), require("json")
    local p = S.player()
    local camp, base = S.base(p, 3)
    local pet = S.pet("butterfly", p)
    local g = pet.components.pal_genetics
    H.equal(pet.components.pal_worker:SetFollowOnly(false, camp), true)
    local first, second = S.spawn("pc_skillbook_pollen_mist"), S.spawn("pc_skillbook_pollen_mist")
    H.equal(p.components.inventory:GiveItem(first), true)
    H.equal(p.components.inventory:GiveItem(second), true)
    local row = require("palcraft/snapshot").Pal(record.FromInst(pet), pet, p)
    H.equal(row.preset, "camp")
    H.equal(row.talent.name, "繁花使者")
    H.equal(row.aptitude.combat, 0)
    H.equal(row.garden_names, require("palcraft/flowers").Names(g.career.garden))
    H.equal(#row.skill_choices, 2)
    H.equal(network.Validate("skill_preset", { preset = "winter" }), false)
    H.equal(network.Validate("skill_replace", { preset = "winter", slot = 1, skill_id = "pollen_mist" }), false)
    local profile = require("widgets/pccompanionprofile")(row)
    for _, button in ipairs(profile.focus_buttons) do
        if button.text == "营地 · 切到冒险" then button.onclick() end
    end
    H.equal(env.request.id, "PC_UI_SKILL_PRESET")
    env.rpc[env.request.id](p, env.request.args[1])
    local reply = json.decode(env.sent.args[1])
    H.equal(reply.ok, true)
    H.equal(reply.snapshot.pals[1].preset, "adventure")
    local function replace(player, preset, item, slot)
        S.time = S.time + 1
        H.equal(network.Request("skill_replace", { base_id = base.id, pal_id = g.id }, {
            preset = preset, slot = slot or 1, skill_id = "pollen_mist", book_guid = item.GUID }), true)
        env.rpc[env.request.id](player, env.request.args[1])
        return json.decode(env.sent.args[1])
    end
    H.equal(replace(p, "camp", first).ok, false)
    H.equal(replace(S.player("KU_other"), "adventure", first).ok, false)
    H.equal(replace(p, "adventure", first, 2).ok, false)
    H.equal(first:IsValid(), true)
    H.equal(skills.Knows(pet, "pollen_mist"), false)
    local learned = replace(p, "adventure", first)
    H.equal(learned.ok, true)
    H.equal(learned.snapshot.pals[1].skills[1], "pollen_mist")
    H.equal(#learned.snapshot.pals[1].skill_choices, 2)
    H.equal(first:IsValid(), false)
    H.equal(replace(p, "adventure", second).ok, false)
    H.equal(second:IsValid(), true)
    H.equal(skills.SetPreset(pet, "camp"), true)
    H.equal(g.skills[1], "flower_sow")
end)

H.test("Loadouts: cautious movement grants no shield and cannot refresh agile escape during cooldown", function()
    local combat = require("palcraft/pal_combat")
    local pet = S.pet("hound", S.player(), 5)
    local g = pet.components.pal_genetics
    g.career.cautious = true
    pet.pal_combat_order = { type = "guard" }
    pet.components.health:SetPercent(.3)
    pet.components.combat:SetTarget(S.entity("spider", 1))
    combat.UpdateOrder(pet)
    H.equal(pet.components.combat.target, nil)
    H.near(combat.Defense(pet), 0)
    H.equal(g.skill_cooldowns.agile_escape, nil)
    combat.OnAttacked(pet, {})
    H.near(combat.Defense(pet), .3)
    H.equal(pet._pal_combat_buffs.escape, nil)
    local deadline = GetTime() + 20
    for t = 1, 19 do
        S.time = S.time + 1
        combat.UpdateOrder(pet)
        combat.OnAttacked(pet, {})
        H.near(combat.Defense(pet), t < 3 and .3 or 0)
        H.equal(g.skill_cooldowns.agile_escape, deadline)
    end
    S.time = S.time + 1
    combat.OnAttacked(pet, {})
    H.near(combat.Defense(pet), .3)
end)

H.test("Loadouts: books and borrowed mentors require the pupil's own Boss progress", function()
    local world = require("palcraft/pal_world_loop")
    local p, q = S.player("KU_master"), S.player("KU_pupil")
    local camp, base = S.base(p, 4)
    base:SetMember(q.userid, true)
    local teacher, pupil = S.pet("bee", p, 20), S.pet("bee", q)
    local wa, wb = teacher.components.pal_worker, pupil.components.pal_worker
    H.equal(wa:SetFollowOnly(false, camp), true)
    H.equal(wb:SetFollowOnly(false, camp), true)
    local society = TheWorld.components.pal_society
    society.boss_personal[p.userid] = { beequeen = { count = 1 } }
    H.equal(skills.Learn(teacher, "life_bloom"), true)
    H.equal(world.RegisterMentor(p.userid, teacher, true), true)
    local function teach(serial)
        wa.last_activity = { kind = "apiary", site = 8, time = GetTime(), serial = serial }
        wb.last_activity = { kind = "apiary", site = 8, time = GetTime(), serial = serial }
        return world.MentorTeach(teacher, pupil, "life_bloom")
    end
    local function offered()
        for _, row in ipairs(require("palcraft/snapshot").Mentor(pupil, q).choices) do
            if row.skill_id == "life_bloom" then return true end
        end
        return false
    end
    H.equal(skills.LearnFromBook(pupil, "pc_skillbook_life_bloom"), false)
    H.equal(offered(), false)
    local ok, why = teach(1)
    H.equal(ok, false)
    H.equal(why, "beequeen")
    H.equal(society.lessons[pupil.components.pal_genetics.id], nil)
    H.equal(skills.Knows(pupil, "life_bloom"), false)
    society.boss_personal[q.userid] = { beequeen = { count = 1 } }
    H.equal(skills.CanLearnFromBook(pupil, "pc_skillbook_life_bloom"), true)
    H.equal(offered(), true)
    for serial = 1, 3 do H.equal(teach(serial), true) end
    H.equal(skills.Knows(pupil, "life_bloom"), true)
end)

H.test("Loadouts: nursery checks the signed recipient's progress and skips blocked inherited skills", function()
    local p, q = S.player("KU_parent"), S.player("KU_recipient")
    local _, base = S.base(p, 3)
    base:SetMember(q.userid, true)
    local progress = TheWorld.components.pal_society.boss_personal
    progress[p.userid] = { worm_boss = { count = 1 } }
    local function breed()
        local inst = S.entity("pc_flesh_nursery")
        inst:AddComponent("container")
        local bag = inst.components.container
        bag:WidgetSetup(inst.prefab)
        inst:AddComponent("pal_nursery")
        local nursery = inst.components.pal_nursery
        nursery.owner = p.userid
        local a, b = S.data(p.userid, "hound"), S.data(q.userid, "hound")
        H.equal(skills.Learn(a, "abyss_devour"), true)
        H.equal(skills.Learn(a, "instinct_strike"), true)
        bag:GiveItem(S.sphere(nil, nil, a), 1)
        bag:GiveItem(S.sphere(nil, nil, b), 2)
        bag:GiveItem(S.item("honey", 3), 3)
        H.equal(nursery:AuthorizeParent(p, 1, q.userid), true)
        H.equal(nursery:AuthorizeParent(q, 2, q.userid), true)
        AllPlayers = { p }
        H.equal(nursery:Begin(p), true)
        AllPlayers = { p, q }
        H.equal(nursery.offspring.owner, q.userid)
        return nursery.offspring
    end
    local blocked = breed()
    H.equal(skills.Knows(blocked, "abyss_devour"), false)
    H.equal(skills.Knows(blocked, "instinct_strike"), true)
    progress[q.userid] = { worm_boss = { count = 1 } }
    local eligible = breed()
    H.equal(skills.Knows(eligible, "abyss_devour"), true)
    H.equal(skills.Knows(eligible, "instinct_strike"), false)
    H.equal(#eligible.learned_skills, 2)
end)

H.test("Loadouts: empty identities never grant progress; native growth, alternatives and legal v4 history stay valid", function()
    local world = require("palcraft/pal_world_loop")
    local progress = TheWorld.components.pal_society.boss_personal
    progress[""] = { beequeen = { count = 1 } }
    H.equal(next(world.GetBossProgress("")), nil)
    H.equal(next(world.GetBossProgress(nil)), nil)
    H.equal(next(world.GetBossProgress(7)), nil)
    local moonmoth = S.data(nil, "moonmoth")
    H.equal(moonmoth.skills[1], "lunar_shelter")
    H.equal(skills.IsEquipped(moonmoth, "lunar_shelter"), true)
    local hound = S.data(nil, "hound")
    H.equal(skills.CanLearn(hound, "agile_escape"), false)
    H.equal(skills.CanLearnFromBook(hound, "pc_skillbook_agile_escape"), false)
    hound.level, hound.stage = 5, "morphed"
    H.equal(skills.CanLearn(hound, "agile_escape"), true)
    H.equal(skills.CanLearnFromBook(hound, "pc_skillbook_agile_escape"), true)
    skills.UnlockDefaults(hound)
    H.equal(skills.IsEquipped(hound, "agile_escape"), true)
    local old = S.data(nil, "bee")
    old.skills, old.learned_skills, old.career = { "life_bloom" }, { "life_bloom" }, { mode = "combat" }
    H.equal(skills.IsEquipped(assert(record.Validate(old)), "life_bloom"), true)
end)

H.test("Loadouts: automatic duty resumes old mentor courses and both partners need a fresh demonstration", function()
    local world, snapshot = require("palcraft/pal_world_loop"), require("palcraft/snapshot")
    local owner, guest = S.player(), S.player("KU_guest")
    local camp, base = S.base(owner, 4)
    base:SetMember(guest.userid, true)
    local teacher, pupil = S.pet("pigman", guest, 20), S.pet("pigman", owner)
    local wa, wb = teacher.components.pal_worker, pupil.components.pal_worker
    local tid, pid = teacher.components.pal_genetics.id, pupil.components.pal_genetics.id
    H.equal(wa:SetFollowOnly(false, camp), true)
    H.equal(wb:SetFollowOnly(false, camp), true)
    wa.plan, wb.plan = { role = "auto" }, { role = "auto" }
    H.equal(world.RegisterMentor(guest.userid, teacher, true), true)
    local society = TheWorld.components.pal_society
    society.lessons[pid] = { replant = { mentor = tid, count = 1, last = 0 } }
    local menu = snapshot.Mentor(pupil, owner)
    H.equal(menu.available, true)
    H.equal(menu.progress, 1)
    wa:NoteActivity("chop", camp)
    wb:NoteActivity("chop", camp)
    pupil._pal_defense = { kind = "evacuate" }
    H.equal(world.MentorTeach(teacher, pupil, "replant"), false)
    H.equal(snapshot.Mentor(pupil, owner).available, false)
    pupil._pal_defense = nil
    H.equal(world.MentorTeach(teacher, pupil, "replant"), true)
    H.equal(world.MentorTeach(teacher, pupil, "timber_combo"), false)
    society:OnLoad(society:OnSave())
    wa:NoteActivity("chop", camp)
    local ok, why = world.MentorTeach(teacher, pupil, "replant")
    H.equal(ok, false)
    H.equal(why, "NEW_DEMONSTRATION_REQUIRED")
    H.equal(society.lessons[pid].replant.count, 2)
    wb:NoteActivity("chop", camp)
    H.equal(world.MentorTeach(teacher, pupil, "replant"), true)
    H.equal(skills.Knows(pupil, "replant"), true)
    H.equal(pupil.components.pal_genetics.growth.xp, 20)
    wa:NoteActivity("chop", camp)
    wb:NoteActivity("chop", camp)
    base.members[guest.userid] = nil
    H.equal(snapshot.Mentor(pupil, owner).available, false)
    H.equal(world.MentorTeach(teacher, pupil, "timber_combo"), false)
end)

H.test("Loadouts: actual guard duties teach a reachable attack to all 26 fighters, never the butterfly", function()
    local world, plans = require("palcraft/pal_world_loop"), require("palcraft/work_plan")
    local fighters = 0
    for id in pairs(species.All) do
        S.reset()
        local p = S.player()
        local _, base = S.base(p, 4)
        local teacher, pupil = S.pet("tallbird", p, 20), S.pet(id, p)
        local _, reply = plans.Apply(base, p, pupil, { role = "guard" })
        if id == "butterfly" then
            H.equal(reply.status, "blocked")
            H.equal(skills.CanLearn(pupil, "instinct_strike"), false)
        else
            H.equal(reply.status ~= "blocked", true, id)
            plans.Apply(base, p, teacher, { role = "guard" })
            H.equal(world.RegisterMentor(p.userid, teacher, true), true)
            if not skills.Knows(pupil, "instinct_strike") then
                for _ = 1, 3 do
                    base:Dispatch()
                    for _, pet in ipairs({ teacher, pupil }) do
                        local worker = pet.components.pal_worker
                        H.equal(worker.job and worker.job.kind, "guard", id)
                        H.equal(worker:Complete(), true)
                    end
                    H.equal(world.MentorTeach(teacher, pupil, "instinct_strike"), true, id)
                    S.time = S.time + 2
                end
            end
            H.equal(skills.EquipSkill(pupil, 1, "instinct_strike"), true)
            local target = S.entity("spider", 2)
            target:AddComponent("health")
            target:AddComponent("combat")
            local before = target.components.health.currenthealth
            H.equal(skills.TriggerSkill(pupil, "instinct_strike", target), true)
            H.equal(target.components.health.currenthealth < before, true)
            local _, sphere = S.sphere(nil, nil, assert(record.FromInst(pupil)))
            H.equal(sphere.record.career.skill_cooldowns.instinct_strike, 6)
            H.equal(sphere.record.skills[1], "instinct_strike")
            H.equal(sphere.record.career.preset, "adventure")
            fighters = fighters + 1
        end
    end
    H.equal(fighters, 26)
end)

H.test("Loadouts: squad changes select adventure only on success and leave cargo capacity and saved sets intact", function()
    local registry = require("palcraft/registry")
    local p, base, box, capture, previous, nextdata = require("t12").swap_scene()
    H.equal(skills.Learn(nextdata, "instinct_strike"), true)
    H.equal(skills.SetPreset(nextdata, "adventure"), true)
    H.equal(skills.EquipSkill(nextdata, 1, "instinct_strike"), true)
    H.equal(skills.SetPreset(nextdata, "camp"), true)
    nextdata.career.skill_cooldowns = { instinct_strike = 4 }
    local outgoing = registry.Pal(previous)
    H.equal(skills.SetPreset(outgoing, "camp"), true)
    local give = p.components.inventory.GiveItem
    p.components.inventory.GiveItem = function(self, item, ...)
        local binding = item.components.pal_capture and item.components.pal_capture.binding
        if binding and binding.id == nextdata.id then return false end
        return give(self, item, ...)
    end
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), false)
    H.equal(skills.ActivePreset(outgoing), "camp")
    H.equal(skills.ActivePreset(box.entries[1].record), "camp")
    H.equal(capture.inst.components.inventoryitem.owner, p)
    p.components.inventory.GiveItem = give
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), true)
    local pet = assert(registry.Pal(nextdata.id))
    local g = pet.components.pal_genetics
    H.equal(skills.ActivePreset(pet), "adventure")
    H.equal(g.skills[1], "instinct_strike")
    H.equal(g.skill_cooldowns.instinct_strike, GetTime() + 4)
    H.equal(require("palcraft/pal_growth").GetStats(pet).mode, "work")
    H.equal(pet.components.pal_worker:SetFollowOnly(false, base.inst), true)
    H.equal(g.skills[1], "bulk_haul")
    if not pet.components.container then pet:AddComponent("container") end
    local bag, cargo = pet.components.container, S.item("log")
    bag.maxslots = 6
    H.equal(bag:GiveItem(cargo, 6), true)
    S.advance(8)
    H.equal(box:Act(p, "squad_swap", { slot = 1 }), true)
    H.equal(skills.ActivePreset(pet), "adventure")
    H.equal(bag:GetItemInSlot(6), cargo)
    H.equal(skills.CanSetMode(pet, "combat"), false)
end)

H.test("Loadouts: emergency work locks player edits without disabling the active skill or return to duty", function()
    local defense, snapshot = require("palcraft/defense"), require("palcraft/snapshot")
    for _, row in ipairs({ { "icehound", "fire", "frost_firefight" }, { "butterfly", "evacuate", "flower_sow" } }) do
        local pet = S.pet(row[1])
        pet._pal_defense = { kind = row[2], switched = false }
        H.equal(skills.IsDefending(pet), true)
        H.equal(skills.SetPreset(pet, "adventure"), false)
        H.equal(skills.EquipSkill(pet, 1, row[3]), false)
        H.equal(skills.CanUseSkill(pet, row[3]), true)
        local saved = assert(record.FromInst(pet))
        local preview = snapshot.Pal(saved, pet)
        H.equal(preview.defending, true)
        H.equal(preview.preset, "camp")
        H.equal(skills.IsDefending(saved), false)
        defense.Stop(pet)
        H.equal(skills.IsDefending(pet), false)
        H.equal(skills.SetPreset(pet, "adventure"), true)
    end
end)

local function studyScene(stamped)
    local p = S.player()
    local camp, base = S.base(p, 4)
    local pet = S.pet("pigman", p)
    H.equal(pet.components.pal_worker:SetFollowOnly(false, camp), true)
    pet.x = 11
    local book = S.spawn(stamped and "pc_skill_book" or "pc_skillbook_tidy_pickup")
    if stamped then H.equal(book:SetSkillBook("tidy_pickup", 1, "tribute"), true) end
    H.equal(p.components.inventory:GiveItem(book), true)
    local bond = pet.components.pal_bond
    local function study() return bond:Study(p, book, base, 1, "camp") end
    return p, pet, book, study, bond
end

H.test("Loadouts: study refunds the original book on interrupted removal, refresh or consumption", function()
    for _, failure in ipairs({ "before", "nil", "detached", "itemlose", "refresh", "onremove", "refund", "origin" }) do
        S.reset()
        local p, pet, book, study, bond = studyScene(failure == "itemlose")
        local inventoryitem = book.components.inventoryitem
        local take, lookup = inventoryitem.RemoveFromOwner, p.components.inventory.GetItemInSlot
        if failure == "before" then inventoryitem.RemoveFromOwner = function() error("before detach") end
        elseif failure == "nil" then inventoryitem.RemoveFromOwner = function() return nil end
        elseif failure == "detached" then inventoryitem.RemoveFromOwner = function(self) take(self, true) return nil end
        elseif failure == "itemlose" then p:ListenForEvent("itemlose", function() error("after detach") end)
        elseif failure == "refresh" then pet.components.pal_genetics.RefreshStats = function() error("stats") end
        else
            book:ListenForEvent("onremove", function() error("before destruction") end)
            if failure == "refund" then p:ListenForEvent("itemget", function() error("after refund") end) end
            if failure == "origin" then p.components.inventory.GetItemInSlot = function() error("invalid return slot") end end
        end
        H.equal(study(), false, failure)
        p.components.inventory.GetItemInSlot = lookup
        H.equal(bond.busy, nil, failure)
        H.equal(book:IsValid(), true, failure)
        H.equal(inventoryitem:GetGrandOwner(), p, failure)
        H.equal(p.components.inventory:GetItemInSlot(1), book, failure)
        H.equal(skills.Knows(pet, "tidy_pickup"), false, failure)
        H.equal(pet.components.pal_genetics.skills[1], "work_chant", failure)
        H.equal(record.FromInst(pet) ~= nil, true, failure)
    end
end)

H.test("Loadouts: study never overwrites a switched preset or a changed seat during escrow", function()
    for _, change in ipairs({ "preset", "seat", "permission", "defense" }) do
        S.reset()
        local p, pet, book, study, bond = studyScene(true)
        H.equal(skills.Learn(pet, "bulk_haul"), true)
        p:ListenForEvent("itemlose", function()
            if change == "preset" then skills.SetPreset(pet, "adventure")
            elseif change == "seat" then skills.EquipSkill(pet, 1, "bulk_haul")
            elseif change == "permission" then pet.components.pal_worker.base = nil
            else pet._pal_defense = { kind = "evacuate" } end
        end)
        H.equal(study(), false)
        H.equal(bond.busy, nil)
        H.equal(book.components.inventoryitem:GetGrandOwner(), p)
        H.equal(skills.Knows(pet, "tidy_pickup"), false)
        H.equal(skills.ActivePreset(pet), change == "preset" and "adventure" or "camp")
        H.equal(pet.components.pal_genetics.skills[1], change == "seat" and "bulk_haul" or "work_chant")
    end
end)

H.test("Loadouts: committed books are not duplicated when skill listeners or post-removal callbacks throw", function()
    for _, failure in ipairs({ "pal_skills_changed", "pal_skill_learned", "after_remove" }) do
        S.reset()
        local p, pet, book, study, bond = studyScene(failure == "pal_skill_learned")
        local learned, changed = 0, 0
        pet:ListenForEvent("pal_skill_learned", function()
            learned = learned + 1
            if failure == "pal_skill_learned" then error("learned listener") end
        end)
        pet:ListenForEvent("pal_skills_changed", function()
            changed = changed + 1
            if failure == "pal_skills_changed" then error("slot listener") end
        end)
        if failure == "after_remove" then
            local remove = book.Remove
            book.Remove = function(self) remove(self) error("already destroyed") end
        end
        H.equal(study(), true)
        H.equal(book:IsValid(), false)
        H.equal(bond.busy, nil)
        H.equal(changed, 1)
        H.equal(learned, 1)
        H.equal(p.components.inventory:GetItemInSlot(1), nil)
        H.equal(skills.Knows(pet, "tidy_pickup"), true)
        H.equal(pet.components.pal_genetics.skills[1], "tidy_pickup")
        H.equal(#assert(record.FromInst(pet)).learned_skills, 2)
    end
end)

H.test("Loadouts: a failed study restores the original overflow slot when the main inventory is full", function()
    local p, pet, book, study, bond = studyScene(true)
    local inv, bag = p.components.inventory, S.item("backpack", false)
    inv:RemoveItem(book)
    bag:AddComponent("container")
    H.equal(inv:GiveItem(bag), true)
    inv.overflow = bag.components.container
    H.equal(inv.overflow:GiveItem(book, 3), true)
    inv.full = true
    local interrupted = true
    bag:ListenForEvent("itemlose", function()
        if interrupted then error("detached from overflow") end
    end)
    H.equal(study(), false)
    H.equal(bond.busy, nil)
    H.equal(inv.overflow:GetItemInSlot(3), book)
    H.equal(book.components.inventoryitem:GetGrandOwner(), p)
    H.equal(skills.Knows(pet, "tidy_pickup"), false)
    interrupted = false
    H.equal(study(), true)
    H.equal(inv.overflow:GetItemInSlot(3), nil)
    H.equal(book:IsValid(), false)
    H.equal(skills.Knows(pet, "tidy_pickup"), true)
end)

H.test("Loadouts: reentrant refresh cannot copy a staged attack into another preset", function()
    local p = S.player()
    p.pal_boss_progress = { dragonfly = true }
    local pet = S.pet("firehound", p)
    local g, bond = pet.components.pal_genetics, pet.components.pal_bond
    local book = S.spawn("pc_skillbook_firestorm")
    H.equal(p.components.inventory:GiveItem(book), true)
    local refresh, switched, nested = g.RefreshStats
    g.RefreshStats = function()
        if switched == nil then
            switched = skills.SetPreset(pet, "adventure")
            nested = bond:Study(p, book, nil, 1, "camp")
        end
        error("refresh interrupted")
    end
    H.equal(bond:Study(p, book, nil, 1, "camp"), false)
    g.RefreshStats = refresh
    H.equal(switched, false)
    H.equal(nested, false)
    H.equal(bond.busy, nil)
    H.equal(g._studying, nil)
    H.equal(skills.ActivePreset(pet), "camp")
    H.equal(assert(record.FromInst(pet)).skills[1], "hearth_cook")
    H.equal(skills.Knows(pet, "firestorm"), false)
    H.equal(book.components.inventoryitem:GetGrandOwner(), p)
    H.equal(skills.SetPreset(pet, "adventure"), true)
    H.equal(skills.IsEquipped(pet, "firestorm"), false)
    H.equal(bond:Study(p, book, nil, 1, "adventure"), true)
    H.equal(book:IsValid(), false)
    H.equal(assert(record.FromInst(pet)).skills[1], "firestorm")
end)

local function gearScene()
    local p, other = S.player(), S.player("KU_neighbour")
    local camp, base = S.base(p, 4)
    base:SetMember(other.userid, true)
    local pet = S.pet("pigman", p)
    H.equal(pet.components.pal_worker:SetFollowOnly(false, camp), true)
    pet.x = 11
    local box = S.box(p, base, nil, 4, 0)
    local function choices()
        return require("palcraft/snapshot").Pal(assert(record.FromInst(pet)), pet, p, base).gear_choices
    end
    local function equip(item, source, actor, terminal)
        local args = { gear_id = item.prefab, item_guid = item.GUID, box_id = source and require("palcraft/logistics").ID(source) }
        H.equal(require("palcraft/network").Validate("gear_equip", args), true)
        return require("palcraft/ui_actions").Handle(actor or p, "gear_equip", {
            base_id = terminal or base.id, pal_id = pet.components.pal_genetics.id, args = args })
    end
    return p, other, base, pet, box, choices, equip
end

H.test("Loadouts: one real gear choice prefers inventory then the closest authorized personal store", function()
    local p, other, base, pet, box, choices, equip = gearScene()
    local foreign = S.box(other, base, nil, 1, 0)
    local near = S.box(p, base, nil, 2, 0)
    local name = "pc_work_gear"
    near.components.pal_storage_owner.route_name = "林场"
    local theirs, nearest, far = S.spawn(name), S.spawn(name), S.spawn(name)
    foreign.components.container:GiveItem(theirs)
    near.components.container:GiveItem(nearest)
    box.components.container:GiveItem(far)
    for slot = 2, 9 do box.components.container:GiveItem(S.spawn(name), slot) end
    H.equal(#choices(), 1)
    H.equal(choices()[1].guid, nearest.GUID)
    H.equal(choices()[1].location, "林场")
    H.equal(choices()[1].box_id, near.components.pal_storage_owner.id)
    local carried = S.spawn(name)
    p.components.inventory:GiveItem(carried)
    H.equal(#choices(), 1)
    H.equal(choices()[1].guid, carried.GUID)
    H.equal(choices()[1].box_id, nil)
    H.equal(choices()[1].location, "背包")
    p.components.inventory:RemoveItem(carried)
    near.components.pal_storage_owner.auto = false
    H.equal(choices()[1].box_id, box.components.pal_storage_owner.id)
    H.equal(equip(theirs, foreign), nil)
    H.equal(equip(nearest, near), nil)
    H.equal(equip(far, near), nil)
    H.equal(equip(far, box, other), nil)
    H.equal(equip(far, box, nil, "stale-camp"), nil)
    H.equal(equip(far), nil)
    local backpack = S.item("backpack", false)
    backpack:AddComponent("container")
    other.components.inventory:GiveItem(backpack)
    backpack.components.container:GiveItem(carried)
    H.equal(equip(carried), nil)
    H.equal(equip(carried, box), nil)
    H.equal(carried.components.inventoryitem:GetGrandOwner(), other)
    H.equal(pet.components.pal_genetics.gear, nil)
    H.equal(equip(far, box) ~= nil, true)
    H.equal(far:IsValid(), false)
    H.equal(require("palcraft/items").Count(box.components.container, name), 8)
    H.equal(equip(far, box), nil)
    H.equal(require("palcraft/items").Count(box.components.container, name), 8)
    H.equal(theirs.components.inventoryitem.owner, foreign)
    H.equal(nearest.components.inventoryitem.owner, near)
    H.equal(pet.components.pal_genetics.gear, name)
end)

H.test("Loadouts: reserve, pending withdrawals, inventory space and Boss progression gate warehouse swaps", function()
    local p, _, base, pet, box, choices, equip = gearScene()
    local storage, source = box.components.pal_storage_owner, box.components.container
    local old, first, second = S.spawn("pc_warm_bell"), S.spawn("pc_work_gear"), S.spawn("pc_work_gear")
    p.components.inventory:GiveItem(old)
    H.equal(equip(old) ~= nil, true)
    source:GiveItem(first)
    source:GiveItem(second)
    storage.reserve = 1
    base.withdrawals = { [storage.id] = { pc_work_gear = 1 } }
    H.equal(#choices(), 0)
    H.equal(equip(first, box), nil)
    base.withdrawals[storage.id] = nil
    H.equal(#choices(), 1)
    p.components.inventory.full = true
    local reply, why = equip(first, box)
    H.equal(reply, nil)
    H.equal(why, "INVENTORY_FULL")
    H.equal(first.components.inventoryitem.owner, box)
    H.equal(pet.components.pal_genetics.gear, "pc_warm_bell")
    p.components.inventory.full = nil
    H.equal(equip(first, box) ~= nil, true)
    H.equal(p.components.inventory:Has("pc_warm_bell", 1), true)
    H.equal(first:IsValid(), false)
    H.equal(equip(second, box), nil)
    H.equal(second.components.inventoryitem.owner, box)
    local locked = S.spawn("pc_void_fang")
    source:GiveItem(locked)
    storage.reserve = 0
    local locked_choice
    for _, choice in ipairs(choices()) do if choice.guid == locked.GUID then locked_choice = choice end end
    H.equal(type(locked_choice.reason), "string")
    H.equal(equip(locked, box), nil)
    H.equal(locked.components.inventoryitem.owner, box)
    H.equal(pet.components.pal_genetics.gear, "pc_work_gear")
end)

H.test("Loadouts: interrupted warehouse equip restores both original physical counts and prior stats", function()
    for _, failure in ipairs({ "take", "detach", "revoke", "reserve", "pending", "transfer", "remove", "deliver", "notify", "consume" }) do
        S.reset()
        local p, other, base, pet, box, _, equip = gearScene()
        local previous, next_item = S.spawn("pc_work_gear"), S.spawn("pc_warm_bell")
        local storage, source = box.components.pal_storage_owner, box.components.container
        p.components.inventory:GiveItem(previous)
        H.equal(equip(previous) ~= nil, true)
        source:GiveItem(next_item, 2)
        local work = require("palcraft/pal_growth").GetStats(pet).work
        if failure == "take" then
            next_item.components.inventoryitem.RemoveFromOwner = function() return nil end
        elseif failure == "notify" then
            pet:ListenForEvent("pal_gear_changed", function() error("interrupted equip") end)
        elseif failure == "consume" then
            next_item:ListenForEvent("onremove", function() error("interrupted consumption") end)
        elseif failure == "deliver" then
            p:ListenForEvent("itemget", function() error("old gear handoff interrupted") end)
        else
            box:ListenForEvent("itemlose", function()
                if failure == "detach" then error("interrupted withdrawal")
                elseif failure == "revoke" then storage.auto = false
                elseif failure == "reserve" then storage.reserve = 1
                elseif failure == "pending" then base.withdrawals = { [storage.id] = { pc_warm_bell = 1 } }
                elseif failure == "transfer" then storage.owner = other.userid
                elseif failure == "remove" then box:Remove() end
            end)
        end
        local reply = equip(next_item, box)
        H.equal(reply, nil, failure)
        H.equal(next_item:IsValid(), true, failure)
        if failure == "remove" or failure == "transfer" then
            H.equal(next_item.components.inventoryitem:GetGrandOwner(), p, failure)
        else
            H.equal(source:GetItemInSlot(2), next_item, failure)
        end
        H.equal(pet.components.pal_bond.busy, nil, failure)
        H.equal(pet.components.pal_genetics.gear, "pc_work_gear", failure)
        H.equal(pet._pal_gear:value(), "pc_work_gear", failure)
        H.near(require("palcraft/pal_growth").GetStats(pet).work, work)
        local old, incoming = 0, 0
        for _, item in pairs(Ents) do
            if item.prefab == "pc_work_gear" then old = old + 1 end
            if item.prefab == "pc_warm_bell" then incoming = incoming + 1 end
        end
        H.equal(old, 0, failure)
        H.equal(incoming, 1, failure)
    end
end)

H.test("Loadouts: warehouse gear is scoped to the specified camp, exact item and current membership", function()
    local p, _, base, pet, box, choices, equip = gearScene()
    local item = S.item("pc_work_gear", 3)
    local storage = box.components.pal_storage_owner
    box.components.container:GiveItem(item)
    storage.reserve = 1
    base.withdrawals = { [storage.id] = { pc_work_gear = 1 } }
    H.equal(#choices(), 1)
    box:AddTag("burnt")
    H.equal(#choices(), 0)
    H.equal(equip(item, box), nil)
    box:RemoveTag("burnt")
    local other_camp = S.base(p, 3)
    other_camp.x = 4
    H.equal(#choices(), 0)
    H.equal(equip(item, box), nil)
    other_camp.x = 500
    H.equal(#choices(), 1)
    H.equal(equip(item, box) ~= nil, true)
    H.equal(item.components.stackable:StackSize(), 2)
    H.equal(#choices(), 0)
    H.equal(equip(item, box), nil)
    H.equal(item.components.stackable:StackSize(), 2)
    H.equal(pet.components.pal_genetics.gear, "pc_work_gear")
end)

H.test("Loadouts: swaps and manual removal use free backpack space, reject a full pack and recover on delivery errors", function()
    local p, _, base, pet, box, _, equip = gearScene()
    local inv, pack = p.components.inventory, S.item("backpack", false)
    pack:AddComponent("container")
    local overflow = pack.components.container
    inv:GiveItem(pack)
    inv.overflow = overflow
    local old, new = S.spawn("pc_work_gear"), S.spawn("pc_warm_bell")
    inv:GiveItem(old)
    H.equal(equip(old) ~= nil, true)
    inv.full = true
    box.components.container:GiveItem(new)
    H.equal(equip(new, box) ~= nil, true)
    H.equal(overflow:GetItemInSlot(1).prefab, "pc_work_gear")
    H.equal(overflow:GetItemInSlot(1).components.inventoryitem:GetGrandOwner(), p)
    local bond = pet.components.pal_bond
    overflow.full = true
    local ok, why = bond:Unequip(p, nil, base)
    H.equal(ok, false)
    H.equal(why, "INVENTORY_FULL")
    H.equal(pet.components.pal_genetics.gear, "pc_warm_bell")
    H.equal(bond.busy, nil)
    overflow.full = false
    local interrupted = true
    pack:ListenForEvent("itemget", function() if interrupted then error("interrupted return") end end)
    H.equal(bond:Unequip(p, nil, base), false)
    H.equal(pet.components.pal_genetics.gear, "pc_warm_bell")
    H.equal(require("palcraft/items").Count(inv, "pc_warm_bell"), 0)
    H.equal(bond.busy, nil)
    interrupted = false
    H.equal(bond:Unequip(p, nil, base), true)
    H.equal(pet.components.pal_genetics.gear, nil)
    H.equal(require("palcraft/items").Count(inv, "pc_warm_bell"), 1)
    H.equal(require("palcraft/items").Count(inv, "pc_work_gear"), 1)
    H.equal(bond:Unequip(p, nil, base), false)
end)

H.test("Loadouts: failed split extraction rejoins its original stack and cannot turn into a free pickup", function()
    local p, _, _, pet, box, _, equip = gearScene()
    local source = box.components.container
    local stack = S.item("pc_work_gear", 3)
    source:GiveItem(stack, 4)
    source.GetItemSlot = nil
    local interrupted = true
    pet:ListenForEvent("pal_gear_changed", function() if interrupted then error("failed equip") end end)
    H.equal(equip(stack, box), nil)
    H.equal(source:GetItemInSlot(4), stack)
    H.equal(stack.components.stackable:StackSize(), 3)
    H.equal(require("palcraft/items").Count(p.components.inventory, "pc_work_gear"), 0)
    H.equal(pet.components.pal_genetics.gear, nil)
    interrupted = false
    H.equal(equip(stack, box) ~= nil, true)
    H.equal(stack.components.stackable:StackSize(), 2)
    H.equal(pet.components.pal_genetics.gear, "pc_work_gear")
end)
