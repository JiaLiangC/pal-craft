local H, S = require("harness"), require("support")
local record, species = require("palcraft/record"), require("palcraft/species")
H.test("T01: all 27 species use blueprint stats, one budget and strict v4 records", function()
    H.equal(#species.Ordered, 27)
    for _, id in ipairs(species.Ordered) do
        local def = species.Get(id)
        H.equal(def.budget, "standard") H.equal(def.health >= 110 and def.health <= 480, true)
        H.equal(def.damage >= 10 and def.damage <= 38, true)
        for _, level in ipairs({ 1, 5, 12, 20 }) do H.equal(record.Validate(S.data(nil, id, level)) ~= nil, true) end
    end
    for _, row in ipairs({ { "moonmoth", 160, 16 }, { "saladmander", 230, 32 }, { "shadow_monkey", 220, 31 }, { "cave_bat", 210, 28 } }) do
        H.equal(species.Get(row[1]).health, row[2]) H.equal(species.Get(row[1]).damage, row[3])
    end
end)
H.test("T01: rejects historical versions, unknown fields, NaN, infinity and inconsistent levels", function()
    for _, row in ipairs({ { "version", 1 }, { "version", 2 }, { "version", 3 }, { "version", 5 },
        { "species", "deerclops" }, { "health", 0 }, { "health", 1.01 }, { "health", 0/0 }, { "xp", math.huge },
        { "level", 20 }, { "xp_today", 121 }, { "nature", "timid" }, { "bond", {} }, { "upkeep", {} }, { "traits", {} },
        { "gear", "pc_nonsense" }, { "everstone", 1 }, { "owner", "" }, { "stage", "first" }, { "tail", 1 } }) do
        local d = S.data() d[row[1]] = row[2] H.equal(record.Validate(d), nil)
    end
end)
H.test("T01: nested records reject duplicate traits, sparse skills and bad XP budgets", function()
    local d = S.data() d.abilities = { "swift_foot", "swift_foot" } H.equal(record.Validate(d), nil)
    d = S.data() d.skills[3] = "tidy_pickup" H.equal(record.Validate(d), nil)
    d = S.data() d.medals = { "dragonfly", "dragonfly" } H.equal(record.Validate(d), nil)
    d = S.data() d.career.xp_budget = { day = 0, time = 1, contribution = 0, milestone = 0 } H.equal(record.Validate(d), nil)
end)
H.test("T01: record copies do not alias skills, medals or career and preserve shell binding", function()
    local d = S.data() d.career.shell_id = "shell-test" d.medals = { "deerclops" }
    local c = assert(record.Validate(d)) c.skills[1] = "sample_sort" c.medals[1] = "klaus" c.career.shell_id = "other"
    H.equal(d.skills[1], "work_chant") H.equal(d.medals[1], "deerclops") H.equal(d.career.shell_id, "shell-test")
end)
H.test("T01: live component, genetics, ball and record share a single source of growth", function()
    local p = S.player() local pet = S.pet("pigman", p)
    require("palcraft/pal_growth").AddXp(pet, 45, "contribution")
    local d = assert(pet.components.pal_companion:GetRecord())
    H.equal(d.xp, 45) H.equal(d.level, 2)
    H.equal(d.id, pet.components.pal_career.profile.id)
    local _, ball = S.sphere(p, nil, d)
    H.equal(ball.record.xp, 45) H.equal(ball.record.bond, 25)
end)
