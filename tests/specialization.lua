local H = require("harness")
local species = require("palcraft/species")
local ecology = require("palcraft/ecology")
local balance = require("palcraft/balance")
local traits = require("palcraft/traits")
local S = require("support")

H.test("all species have at most two jobs and ordinary secondary jobs remain level one", function()
    for _, kind in pairs(species.All) do
        local count, strong = 0, 0
        for _, level in pairs(kind.skills) do count = count + 1 if level > 1 then strong = strong + 1 end end
        H.equal(count <= 2, true)
        H.equal(strong <= (kind.rare and 2 or 1), true)
    end
    H.equal(species.Get("rocky").skills.chop, nil)
    H.equal(species.Get("bee").skills.plant, nil)
    H.equal(species.Get("bunnyman").skills.gather, nil)
end)

H.test("species food preferences and material diets reject inappropriate resources", function()
    H.equal(ecology.CanMaterial("rocky", "rocks"), true)
    H.equal(ecology.CanMaterial("rook", "gears"), true)
    H.equal(ecology.CanMaterial("butterfly", "gears"), false)
    H.equal(ecology.CanMaterial("beefalo", "cutgrass"), true)
    H.equal(ecology.CanMaterial("rabbit", "cutgrass"), false)
    S.reset()
    local cow = S.entity("cow")
    cow.pal_species = species.Get("beefalo")
    local meat = S.entity("meat")
    meat.components.edible = { foodtype = "MEAT" }
    H.equal(ecology.FoodValues(cow, meat), nil)
end)

H.test("secondary growth stays capped and weak mining cannot open hard ore", function()
    H.equal(ecology.WorkCap(1) < ecology.WorkCap(3), true)
    local miner = { pal_species = species.Get("mole") }
    H.equal(ecology.AllowsTarget(miner, "mine", { prefab = "rock2" }), false)
    H.equal(ecology.AllowsTarget(miner, "mine", { prefab = "rock1" }), true)
end)

H.test("supplies and low needs reduce output before the day based strike threshold", function()
    local data = balance.Clean({ version = 2, low = 0 })
    H.near(balance.Efficiency(data, 100, 100), 1)
    data.low = balance.WARNING_TIME
    H.near(balance.Efficiency(data, 100, 100), 0.85)
    H.equal(balance.Efficiency(data, 25, 20) < 0.85, true)
    data.low = balance.STRIKE_TIME
    H.equal(balance.Efficiency(data, 100, 100), 0)
end)

H.test("old upkeep seconds migrate to game days and comic traits retain four slots", function()
    local calendar = require("palcraft/calendar")
    local data = balance.Clean({ version = 1, work = calendar.ToSeconds(1), low = calendar.ToSeconds(0.5) })
    H.equal(data.version, 2)
    H.near(data.work, 1)
    H.near(data.low, 0.5)
    H.equal(#traits.Clean({ "innate_worker", "slacker", "paid_break", "offshift_hero" }), 4)
    H.equal(traits.Clean({ "innate_worker", "slacker", "paid_break", "offshift_hero", "picky" }), nil)
end)
