local H, S = require("harness"), require("support")
local talents = require("palcraft/talents")
local species = require("palcraft/species")
local skills = require("palcraft/pal_skills")
local field = require("palcraft/field_skills")

H.test("Talents: wild butterflies skip combat-only traits, not dual-use traits or existing v4 history", function()
    local traits = require("palcraft/pal_traits")
    local blocked = { "tough_claws", "planar_bond", "loyal_guard", "healer" }
    for _, id in ipairs(blocked) do
        H.equal(traits.AllowsAbility("butterfly", id), false)
        H.equal(traits.AllowsAbility("moonmoth", id), true)
    end
    local seen = {}
    for i = 1, 20 do
        local roll = traits.RollWild("butterfly", { random = function(n) return (i - 1) % n + 1 end })
        local id = roll.abilities[1]
        H.equal(traits.AllowsAbility("butterfly", id), true)
        seen[id] = true
    end
    H.equal(seen.glutton, true)
    H.equal(seen.huge_power, true)
    H.equal(traits.RollWild("butterfly", { fullmoon = true }).abilities[1], "lunar_grace")
    local old = S.data(nil, "butterfly")
    old.abilities = { "tough_claws" }
    H.equal(require("palcraft/record").Validate(old).abilities[1], "tough_claws")
end)

H.test("Talents: all species have distinct innate identities and legal learnsets for every form", function()
    local ids, paths = {}, {}
    H.equal(#species.Ordered, 27)
    for _, id in ipairs(species.Ordered) do
        local t = talents.Get(id)
        H.equal(ids[t.id], nil)
        ids[t.id] = true
        H.equal(t.name ~= "" and t.description ~= "" and t.primary ~= "" and t.secondary ~= "", true)
        H.equal(#t.pool >= 5 and #t.pool <= 8, true)
        local path = table.concat(t.defaults, ",")
        H.equal(paths[path], nil)
        paths[path] = id
        local recommended, attack = {}, false
        for _, skill in ipairs(t.pool) do
            H.equal(recommended[skill], nil)
            recommended[skill] = true
            H.equal(field.SkillNames[skill], skills.Skills[skill].name)
            local available = false
            for _, form in ipairs(species.Get(id).forms) do
                if skills.Compatible({ species = id, stage = "evolved", level = 12, form = form.id }, skill) then available = true end
            end
            H.equal(available, true)
            if skills.Skills[skill].power then attack = true end
        end
        H.equal(attack, id ~= "butterfly")
        H.equal(skills.Compatible({ species = id, stage = "morphed", level = 5 }, "instinct_strike"), id ~= "butterfly")
        for _, form in ipairs(species.Get(id).forms) do
            local branch = { species = id, stage = "evolved", level = 12, form = form.id }
            local known = {}
            for _, stage in ipairs({ "stage1", "morphed", "evolved" }) do
                local skill = talents.DefaultSkillFor(id, stage, form.id)
                H.equal(recommended[skill], true)
                H.equal(known[skill], nil)
                known[skill] = true
                H.equal(skills.Compatible(branch, skill), true)
                if stage == "evolved" then H.equal(skill, t.branches[form.id]) end
            end
        end
    end
end)

H.test("Talents: ecology and current form restrict specialty moves without granting extra slots", function()
    H.equal(skills.Compatible({ species = "butterfly" }, "flower_design"), false)
    H.equal(skills.Compatible({ species = "hound", form = "flame_wolf" }, "cold_breath"), false)
    H.equal(skills.Compatible({ species = "hound", form = "lunar_wolf" }, "firestorm"), false)
    H.equal(skills.Compatible({ species = "hound", form = "lunar_wolf" }, "cold_breath"), true)
    H.equal(skills.Compatible({ species = "pigman" }, "replant"), true)
    H.equal(skills.Compatible({ species = "grassgekko" }, "instinct_strike"), true)
    for _, id in ipairs({ "spider_warrior", "cave_bat", "lightninggoat" }) do
        H.equal(skills.Compatible({ species = id }, "cold_breath"), false)
    end
    H.equal(skills.Compatible({ species = "cave_bat" }, "web_ambush"), false)
    H.equal(skills.Compatible({ species = "spider_warrior" }, "echo_strike"), false)
    for _, skill in ipairs(skills.Ordered) do
        if skills.Skills[skill].category ~= "life" then H.equal(skills.Compatible({ species = "butterfly" }, skill), false) end
    end
end)

H.test("Talents: work dispatch prefers ripe berries, respects claims and protects the seed reserve", function()
    local player = S.player()
    local _, base = S.base(player)
    local rabbit = S.pet("rabbit", player)
    local nearby, berries = S.entity("sapling", 1), S.entity("berrybush_juicy", 15)
    local ripe = true
    nearby.components.pickable = { CanBePicked = function() return true end }
    berries.components.pickable = { CanBePicked = function() return ripe end }
    base.candidates = { nearby, berries }
    H.equal(base:JobFor(rabbit).target, berries)
    H.equal(base:Reserve(berries, player), true)
    H.equal(base:JobFor(rabbit).target, nearby)
    base:ReleaseTarget(berries, player)
    ripe = false
    H.equal(base:JobFor(rabbit).target, nearby)
    local pig, tree = S.pet("pigman", player), S.entity("evergreen")
    H.equal(talents.Preference(pig, "chop", tree, base) < 0, true)
    local seed = S.item("pinecone")
    seed.components.deployable = {}
    pig.components.inventory:GiveItem(seed)
    H.equal(talents.Preference(pig, "chop", tree, base) > 0, true)
    H.equal(seed.components.stackable:StackSize(), 1)
end)

H.test("Talents: penguin targets an expiring fridge and restores the original rate when released", function()
    local player = S.player()
    local _, base = S.base(player)
    local penguin = S.pet("penguin", player)
    local function fridge(x, freshness)
        local box, meat = S.entity("icebox", x), S.item("meat")
        box:AddTag("fridge")
        box:AddComponent("container")
        meat.components.perishable = { GetPercent = function() return freshness end }
        box.components.container:GiveItem(meat)
        box.components.preserver = { perish_rate_multiplier = .4,
            SetPerishRateMultiplier = function(self, rate) self.perish_rate_multiplier = rate end }
        return box
    end
    local nearby, urgent = fridge(1, .9), fridge(12, .1)
    base.candidates, base.nextscan = { nearby, urgent }, 100
    H.equal(base:StationTarget(penguin, "cool"), urgent)
    local w = penguin.components.pal_worker
    w:SetCooler(urgent)
    H.equal(urgent.components.preserver.perish_rate_multiplier, .25)
    w:SetCooler(nil)
    H.equal(urgent.components.preserver.perish_rate_multiplier, .4)
    urgent._pal_cooler = player
    H.equal(base:StationTarget(penguin, "cool"), nearby)
end)

H.test("Talents: species priorities distinguish agriculture, heat, harvest and logistics jobs", function()
    local player = S.player()
    local _, base = S.base(player)
    local function preferred(id, role, first, second)
        local pet = S.pet(id, player)
        pet.Transform.GetRotation = function() return 0 end
        H.equal(talents.Preference(pet, role, first, base) > talents.Preference(pet, role, second, base), true)
    end
    local young, mature = S.entity("farm_plant"), S.entity("farm_plant")
    young.components.growable, mature.components.growable = { stage = 1 }, { stage = 4 }
    preferred("leif", "tend", young, mature)
    local pot, empty = S.entity("cookpot"), S.entity("cookpot")
    pot.components.stewer = { IsDone = function() return true end }
    empty.components.stewer = { IsCooking = function() return false end }
    preferred("firehound", "kindle", pot, empty)
    local hot, idle = S.entity("pc_pal_furnace"), S.entity("pc_pal_furnace")
    hot.components.pal_furnace = { progress = 2, CanSmelt = function() return true end }
    idle.components.pal_furnace = { progress = 0, CanSmelt = function() return true end }
    preferred("lavae", "smelt", hot, idle)
    preferred("rook", "chop", S.entity("evergreen", 6), S.entity("evergreen", -6))
    preferred("rocky", "mine", S.entity("rock2"), S.entity("rock1"))
    preferred("beefalo", "haul", S.item("rocks", 30), S.item("rocks", 2))
    preferred("crow", "haul", S.item("healingsalve"), S.item("rocks"))
    preferred("shadow_monkey", "haul", S.item("voidcloth"), S.item("rocks"))
    base.storage_samples = { chest = { berries = true } }
    preferred("catcoon", "haul", S.item("berries"), S.item("rocks"))
    H.equal(talents.Preference(S.pet("grassgekko", player), "plant", S.entity("farm_soil"), base) > 0, true)
    H.equal(talents.Preference(S.pet("otter", player), "fish", S.entity("pond"), base) > 0, true)
    H.equal(talents.Preference(S.pet("otter", player, 12), "harvest", mature, base) > 0, true)
    local night, goat = S.pet("bunnyman", player), S.pet("lightninggoat", player)
    H.equal(talents.Preference(night, "harvest", mature, base), 0)
    H.equal(talents.Preference(goat, "haul", S.item("bandage"), base), 0)
    TheWorld.state.isnight, TheWorld.state.israining = true, true
    H.equal(talents.Preference(night, "harvest", mature, base) > 0, true)
    H.equal(talents.Preference(goat, "haul", S.item("bandage"), base) > 0, true)
    local bee, box = S.pet("bee", player), S.entity("beebox")
    talents.AfterWork(bee, "apiary", box, base)
    H.equal(talents.Preference(bee, "apiary", box, base) < talents.Preference(bee, "apiary", S.entity("beebox"), base), true)
end)

local function learn(pet, id)
    H.equal(skills.Learn(pet, id), true)
    H.equal(skills.EquipSkill(pet, 1, id), true)
end

H.test("Talents: farm care affects at most one other legal crop and does not bypass reservations", function()
    local player = S.player()
    local terminal, base = S.base(player)
    local pet = S.pet("butterfly", player)
    local worker = pet.components.pal_worker
    worker.base, worker.followonly = terminal, false
    local function crop(x)
        local target = S.entity("farm_plant_carrot", x)
        S.tilled[x .. ":0"] = true
        target:AddTag("tendable_farmplant")
        target:AddTag("farm_plant")
        target.times = 0
        target.components.farmplanttendable = { TendTo = function() target.times = target.times + 1 end }
        return target
    end
    local first, second, third, claimed, outside = crop(0), crop(1), crop(2), crop(3), crop(6)
    base:Reserve(claimed, player)
    talents.AfterWork(pet, "tend", first, base)
    H.equal(second.times + third.times, 0)
    learn(pet, "farm_care")
    worker.job = { kind = "tend", target = first }
    worker:Complete()
    H.equal(first.times, 1)
    H.equal(second.times + third.times, 1)
    H.equal(claimed.times + outside.times, 0)
end)

H.test("Talents: ice patrol protects structures and only chains to local smoldering targets", function()
    local player = S.player()
    local _, base = S.base(player)
    local pet = S.pet("icehound", player)
    local function fire(x)
        local t = S.entity("sapling", x)
        t:AddTag("smolder")
        t.components.burnable = { Extinguish = function() t:RemoveTag("smolder") end }
        return t
    end
    local primary, other, outside = fire(1), fire(2), fire(10)
    primary:AddTag("structure")
    H.equal(talents.Preference(pet, "extinguish", primary, base) > talents.Preference(pet, "extinguish", other, base), true)
    talents.AfterWork(pet, "extinguish", primary, base)
    H.equal(other:HasTag("smolder"), false)
    H.equal(outside:HasTag("smolder"), true)
    local burning = fire(1)
    burning.components.burnable.IsBurning = function() return true end
    talents.AfterWork(pet, "extinguish", primary, base)
    H.equal(burning:HasTag("smolder"), true)
end)

H.test("Talents: crop replant consumes a real authorized seed only for the original clear plot", function()
    local player = S.player()
    local terminal, base = S.base(player)
    local box, pet = S.box(player, base), S.pet("bunnyman", player, 12)
    local worker, policy = pet.components.pal_worker, box.components.pal_storage_owner
    worker.base, worker.followonly = terminal, false
    local seed, origin = S.item("seeds", false), Vector3(1, 0, 0)
    local success, planted = false, 0
    seed.components.farmplantable = { Plant = function(_, hole)
        if not success then return false end
        planted = planted + 1
        seed:Remove()
        hole:Remove()
        return true
    end }
    box.components.container:GiveItem(seed)
    S.tilled["1:0"], S.tilled["3:0"] = true, true
    local elsewhere = S.entity("farm_soil", 3)
    local hole = S.entity("farm_soil", 1)
    local function try()
        talents.AfterWork(pet, "harvest", nil, base, origin)
        H.equal(seed.components.inventoryitem.owner, box)
        H.equal(planted, 0)
    end
    try()
    success = true
    hole:AddTag("NOCLICK")
    try()
    hole:RemoveTag("NOCLICK")
    policy.reserve = 1
    try()
    policy.reserve, policy.auto = 0, false
    try()
    policy.auto = true
    local other = S.entity("farm_plant_carrot", 1)
    other:AddTag("farm_plant")
    try()
    other.components.pickable = { CanBePicked = function() return true end, Pick = function() other:Remove() end }
    worker.job = { kind = "harvest", target = other }
    H.equal(worker:Complete(), true)
    H.equal(planted, 1)
    H.equal(hole:IsValid(), false)
    H.equal(elsewhere:IsValid(), true)
    H.equal(seed:IsValid(), false)
    talents.AfterWork(pet, "harvest", nil, base, origin)
    H.equal(planted, 1)
end)

H.test("Talents: tidy pickup uses authorized samples and skips other workers' reservations", function()
    local player = S.player()
    local terminal, base = S.base(player)
    local box, pet = S.box(player, base), S.pet("catcoon", player, 5)
    local worker = pet.components.pal_worker
    worker.base, worker.followonly, worker.working = terminal, false, true
    box.components.container:GiveItem(S.item("berries"))
    local wrong, claimed, right = S.item("flint"), S.item("berries"), S.item("berries")
    for _, item in ipairs({ wrong, claimed, right }) do item:AddTag("_inventoryitem") end
    base:Reserve(claimed, player)
    S.advance(5)
    field.Tick(pet, true, player)
    H.equal(worker:Cargo(), right)
    H.equal(claimed.components.inventoryitem.owner, nil)
    H.equal(wrong.components.inventoryitem.owner, nil)
end)

H.test("Talents: sorting prefers authorized samples, preserves explicit destinations and never forces a cat to misfile", function()
    local player = S.player()
    local _, base = S.base(player)
    local near, match = S.box(player, base, nil, 2), S.box(player, base, nil, 8)
    local crow, rabbit, cat = S.pet("crow", player, 5), S.pet("rabbit", player), S.pet("catcoon", player)
    local cargo = S.item("berries")
    match.components.container:GiveItem(S.item("berries"))
    H.equal(base:StorageFor(cargo, crow), match)
    H.equal(base:StorageFor(cargo, rabbit), match)
    H.equal(base:StorageFor(cargo, cat), match)
    local flint = S.item("flint")
    H.equal(base:StorageFor(flint, cat), nil)
    H.equal(base:StorageFor(flint, rabbit), near)
    crow.components.pal_worker.plan = { destination = require("palcraft/logistics").ID(near) }
    H.equal(base:StorageFor(cargo, crow), near)
    crow.components.pal_worker.plan = nil
    match.components.pal_storage_owner.owner = "KU_unrelated"
    H.equal(base:StorageFor(cargo, crow), near)
    H.equal(base:StorageFor(cargo, cat), nil)
end)

H.test("Talents: a rested worker clears stale status and planting waits for unreserved seeds", function()
    local player = S.player()
    local terminal, base = S.base(player)
    local box, pet = S.box(player, base), S.pet("grassgekko", player)
    local w = pet.components.pal_worker
    w.base, w.followonly, w.plan = terminal, false, { role = "plant" }
    w.in_routine = true
    w:SetStatus("resting", "rest")
    H.equal(w:RecoveryStep(), false)
    H.equal(w.status, "idle")
    H.equal(w.in_routine, nil)
    H.equal(w.status_text, nil)
    local hole = S.entity("farm_soil", 2)
    S.tilled["2:0"] = true
    base.candidates, base.nextscan = { hole }, 100
    H.equal(base:JobFor(pet), nil)
    H.equal(w.status, "blocked")
    H.equal(w.fix_action, "warehouse")
    local seed = S.item("seeds", false)
    seed.components.farmplantable = {}
    box.components.container:GiveItem(seed)
    box.components.pal_storage_owner.reserve = 1
    H.equal(base:JobFor(pet), nil)
    box.components.pal_storage_owner.reserve = 0
    H.equal(base:JobFor(pet).target, hole)
    H.equal(seed.components.inventoryitem.owner, box)
end)

H.test("Talents: failed picks and protected garden flowers do not become completed gathering jobs", function()
    local pet = S.pet("rabbit")
    local w, hits = pet.components.pal_worker, 0
    local plant = S.entity("flower")
    plant.components.pickable = { CanBePicked = function() return true end, Pick = function()
        hits = hits + 1
        return false
    end }
    plant:AddTag("pc_garden_plant")
    w.job = { kind = "gather", target = plant }
    H.equal(w:Complete(), false)
    H.equal(hits, 0)
    plant:RemoveTag("pc_garden_plant")
    w.job = { kind = "gather", target = plant }
    H.equal(w:Complete(), false)
    H.equal(hits, 1)
end)

local function hostile(x)
    local enemy = S.entity("hound", x)
    enemy:AddTag("_combat")
    enemy:AddTag("hostile")
    for _, name in ipairs({ "health", "combat", "locomotor" }) do enemy:AddComponent(name) end
    return enemy
end

H.test("Talents: butterfly flees without fighting; pollen lasts three seconds and observes shared cooldown", function()
    local player = S.player()
    local pet, enemy = S.pet("butterfly", player), hostile(2)
    pet.components.pal_companion:Bind(player)
    local move = pet.components.locomotor
    move.RemoveExternalSpeedMultiplier = function(self, _, key) self.removed = key end
    learn(pet, "pollen_mist")
    H.equal(talents.Threatened(pet), true)
    local worker = pet.components.pal_worker
    local job = { kind = "tend", target = S.entity("farm_plant") }
    worker.in_routine, worker.working, worker.job = true, true, job
    pet.components.combat.target = enemy
    H.equal(talents.Flee(pet), true)
    H.equal(worker.in_routine, nil)
    H.equal(worker.working, false)
    H.equal(worker.job, job)
    H.equal(pet.components.combat.target, nil)
    H.equal(move.destination.x < 0, true)
    H.equal(move.multiplier, 1.25)
    H.equal(pet._pal_combat_buffs.pollen_mist.until_time, 3)
    H.equal(enemy.components.health.currenthealth, 100)
    H.equal(talents.PollenMist(pet), false)
    S.advance(3)
    S.runTasks(pet)
    H.equal(move.removed, "pal_pollen_mist")
    H.equal(talents.PollenMist(pet), false)
    enemy:Remove()
    S.advance(1)
    H.equal(talents.Flee(pet), false)
    H.equal(talents.Threatened(pet), false)
end)

H.test("Talents: fragrant company requires flowers and is capped per owner across pets, polls and loadouts", function()
    local player = S.player()
    local a, b = S.pet("butterfly", player), S.pet("butterfly", player)
    for _, pet in ipairs({ a, b }) do
        pet.components.pal_companion:Bind(player)
        learn(pet, "fragrant_company")
    end
    H.equal(talents.FragrantCompany(a, player), false)
    local flower = S.entity("flower")
    flower:AddTag("flower")
    S.advance(4)
    a.components.pal_companion:UpdateAdventureAbilities()
    b.components.pal_companion:UpdateAdventureAbilities()
    H.equal(player.components.sanity.current, 101)
    H.equal(skills.EquipSkill(a, 1, "flower_sow"), true)
    H.equal(skills.EquipSkill(a, 1, "fragrant_company"), true)
    H.equal(skills.CanUseSkill(a, "fragrant_company"), false)
    H.equal(talents.FragrantCompany(b, player), false)
    S.advance(30)
    H.equal(talents.FragrantCompany(b, player), true)
    H.equal(player.components.sanity.current, 102)
    S.advance(30)
    player.x = 6
    H.equal(talents.FragrantCompany(a, player), false)
    player.x = 0
    hostile(3)
    H.equal(talents.FragrantCompany(a, player), false)
end)

H.test("Talents: nearby threats, hunting tracks, rifts and ores produce distinct, rate-limited reports", function()
    local player = S.player()
    local hound, bat = S.pet("hound", player), S.pet("cave_bat", player)
    local mole, bird = S.pet("mole", player), S.pet("tallbird", player)
    H.equal(talents.Adventure(hound, player), false)
    S.entity("dirtpile", 5)
    H.equal(talents.Adventure(hound, player), true)
    H.equal(player.message:find("猎物", 1, true) ~= nil, true)
    H.equal(talents.Adventure(hound, player), false)
    hostile(12)
    H.equal(talents.Adventure(bird, player), true)
    H.equal(player.message:find("敌情", 1, true) ~= nil, true)
    S.advance(30)
    S.entity("shadowrift_portal", 16)
    H.equal(talents.Adventure(bat, player), true)
    H.equal(player.message:find("裂隙", 1, true) ~= nil, true)
    local ore = S.entity("rock2", 8)
    ore:AddTag("MINE_workable")
    ore:AddComponent("workable")
    ore.components.workable:SetWorkLeft(3)
    S.advance(30)
    H.equal(talents.Adventure(mole, player), true)
    H.equal(player.message:find("矿脉", 1, true) ~= nil, true)
    H.equal(require("palcraft/ecology").AllowsTarget(mole, "mine", ore), false)
    H.equal(require("palcraft/ecology").AllowsTarget(S.pet("rocky", player), "mine", ore), true)
    mole.components.pal_worker.job = { kind = "mine", target = ore }
    H.equal(mole.components.pal_worker:Complete(), false)
    H.equal(ore.components.workable:GetWorkLeft(), 3)
end)

H.test("Talents: tripwire slows an engaged pursuer without damage, never stacks or snares a boss", function()
    local player = S.player()
    local spider, enemy = S.pet("spider_warrior", player), hostile(3)
    spider.components.pal_companion:Bind(player)
    spider.components.combat.target = enemy
    spider.components.pal_genetics.skills = {}
    H.equal(talents.Adventure(spider, player), true)
    H.equal(enemy.components.locomotor.multiplier < 1, true)
    H.equal(enemy.components.health.currenthealth, 100)
    H.equal(talents.Adventure(spider, player), false)
    S.advance(13)
    enemy:AddTag("epic")
    H.equal(talents.Adventure(spider, player), false)
end)

H.test("Talents: storm hauling is not immunity to acid, starvation or low health", function()
    local schedule = require("palcraft/pal_alife_policies").EvaluateSchedule
    local goat = { role = "haul", meta = { species = "lightninggoat" } }
    local storm = { thunderstorm = true, israining = true }
    H.equal(schedule(goat, storm), "working")
    H.equal(schedule({ role = "guard", meta = goat.meta }, storm), "sheltering")
    H.equal(schedule({ role = "haul", meta = { species = "beefalo" } }, storm), "sheltering")
    goat.meta.hunger = 10
    H.equal(schedule(goat, storm), "eating")
    goat.meta.health_percent = .2
    H.equal(schedule(goat, storm), "sleeping")
    goat.meta.health_percent, goat.meta.hunger, storm.rift_shadow = 1, 100, true
    H.equal(schedule(goat, storm), "sheltering")
end)

H.test("Talents: thermal companion uses only one mode and a cold-chain saddle preserves food off haul duty", function()
    local player = S.player()
    local pet = S.pet("frostfirehound", player)
    local companion = pet.components.pal_companion
    companion:Bind(player)
    local heater = { SetThermics = function(self, warm, cool) self.warm, self.cool = warm, cool end }
    pet.components.heater = heater
    for _, temperature in ipairs({ 0, 70 }) do
        TheWorld.state.temperature = temperature
        companion:UpdateAdventureAbilities()
        H.equal(heater.warm, temperature == 0)
        H.equal(heater.cool, temperature == 70)
    end
    local penguin = S.pet("penguin", player, 12)
    H.near(require("palcraft/pal_growth").GetStats(penguin, "cool").perish, .5)
end)

H.test("Talents: rift natives retain permanent light, purification, heat response and night drain without moves", function()
    local player = S.player()
    local moth = S.pet("moonmoth", player)
    moth.components.locomotor.RemoveExternalSpeedMultiplier = function() end
    moth.components.pal_companion:Bind(player)
    moth.entity:AddLight()
    moth.components.pal_genetics.skills = {}
    player:AddTag("acidrain")
    moth.components.pal_genetics:Tick()
    H.equal(moth.lit, true)
    H.equal(player:HasTag("acidrain"), false)
    local lizard = S.pet("saladmander", player)
    lizard.components.pal_genetics.skills = {}
    for _, heated in ipairs({ false, true }) do
        lizard.pal_world_context = { temperature = 20, near_heat = heated }
        lizard.components.pal_genetics:Tick()
        H.equal(require("palcraft/pal_growth").GetStats(lizard).element, heated and "fire" or "grass")
    end
    local bat = S.pet("cave_bat", player)
    bat.components.pal_genetics:InstallCombat()
    bat.components.pal_genetics.skills = {}
    bat.components.health.currenthealth = 50
    local enemy = hostile(2)
    bat:PushEvent("onhitother", { target = enemy, damage = 20 })
    H.equal(bat.components.health.currenthealth, 50)
    bat.pal_world_context = { night = true }
    bat:PushEvent("onhitother", { target = enemy, damage = 20 })
    H.equal(bat.components.health.currenthealth, 52)
end)
