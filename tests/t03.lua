local H, S = require("harness"), require("support")
local growth = require("palcraft/pal_growth")
H.test("T03: daily XP has three budgets totaling 120, early completion tops up time", function()
    local pet = S.pet("pigman")
    H.equal(growth.AddXp(pet, 999, "contribution"), 45)
    H.equal(growth.AddXp(pet, 1, { type = "time", completed = true }), 45)
    H.equal(growth.AddXp(pet, 999, "milestone"), 30)
    H.equal(growth.AddXp(pet, 999, "contribution"), 0)
    H.equal(growth.AddXp(pet, -1), 0) H.equal(growth.AddXp(pet, math.huge), 0)
    H.equal(pet.components.pal_genetics.growth.xp, 120)
    TheWorld.state.cycles = 1 H.equal(growth.AddXp(pet, 40, "contribution"), 40)
    H.equal(pet.components.pal_genetics.growth.level, 5)
    H.equal(pet.components.pal_genetics.growth.stage, "morphed")
    H.equal(#pet.components.pal_genetics.skills, 2)
end)
H.test("T03: natural evolution reaches Lv20 at 1600 XP without food inflation", function()
    local pet = S.pet("pigman") local hunger = growth.GetStats(pet).hunger
    for day = 0, 20 do
        TheWorld.state.cycles = day
        for _, source in ipairs({ "time", "contribution", "milestone" }) do growth.AddXp(pet, 1000, source) end
    end
    local d = assert(pet.components.pal_companion:GetRecord())
    H.equal(d.level, 20) H.equal(d.xp, 1600) H.equal(d.stage, "evolved") H.equal(#d.skills, 3)
    H.equal(growth.GetStats(pet).hunger, hunger) H.equal(growth.AddXp(pet, 100), 0)
end)
H.test("T03: catalyst, weather and bond routes enforce all conditions and consume materials once", function()
    local cases = { { "hound", "flame_wolf", { redgem = 1 } }, { "lightninggoat", "thunder_king", {} }, { "beefalo", "iron_horn_guard", {} } }
    for _, row in ipairs(cases) do
        local d = S.data(nil, row[1], 12) d.stage, d.form, d.skills = "morphed", "base", { d.skills[1], d.skills[2] }
        local pet = S.pet(row[1]) H.equal(pet.components.pal_companion:ApplyRecord(d), true)
        local ctx = { materials = S.copy(row[3]), form_id = row[2] }
        if row[1] == "lightninggoat" then H.equal(growth.CanEvolve(pet, ctx), false) ctx.thunderstorm = true
        elseif row[1] == "beefalo" then H.equal(growth.CanEvolve(pet, ctx), false) pet.components.pal_bond:Set(75) end
        H.equal(growth.Evolve(pet, row[2], ctx), true)
        H.equal(growth.Evolve(pet, row[2], ctx), false)
        H.equal(pet.components.pal_genetics.growth.stage, "evolved")
        if row[3].redgem then H.equal(ctx.materials.redgem, 0) end
    end
end)
H.test("T03: evolved old partners ascend only after finale and retain levels and medals", function()
    local p = S.player() local pet = S.pet("hound", p, 20)
    pet.components.pal_genetics.medals = { "deerclops" }
    pet.pal_evolution_context = { materials = { horrorfuel = 1 }, progress = {} }
    H.equal(growth.Ascend(pet, "shadow"), false)
    pet.pal_evolution_context.progress.stalker_atrium = true
    p.components.inventory:GiveItem(S.item("horrorfuel"))
    H.equal(growth.Ascend(pet, "shadow"), true)
    local d = assert(pet.components.pal_companion:GetRecord())
    H.equal(d.stage, "ascended") H.equal(d.level, 20) H.equal(d.medals[1], "deerclops") H.equal(d.rift_affinity, "shadow")
end)
H.test("T03: everstone preserves high stage stats, skills and cub appearance", function()
    local pet = S.pet("pigman", nil, 20) local g = pet.components.pal_genetics
    g.career.origin = "born" local stats = growth.GetStats(pet)
    H.equal(growth.SetEverstone(pet, true), true) H.near(growth.GetVisualScale(pet), .72)
    H.near(growth.GetStats(pet).damage, stats.damage) H.equal(#g.skills, 3) H.equal(g.growth.stage, "evolved")
    growth.SetEverstone(pet, false) H.near(growth.GetVisualScale(pet), 1.12)
end)
