local H = require("harness")
local S = require("support")
local records = require("palcraft/record")
local traits = require("palcraft/traits")

H.test("version one records migrate with full initial hunger and sanity", function()
    local data = records.Validate(S.data())
    H.equal(data.version, 3)
    H.equal(data.hunger, 100)
    H.equal(data.sanity, 100)
    H.equal(#data.traits, 0)
end)

H.test("genetics accepts four distinct slots and rejects duplicates or unknown traits", function()
    H.equal(traits.Clean({ "nimble", "nimble" }), nil)
    H.equal(traits.Clean({ "unknown" }), nil)
    H.equal(traits.Clean({ "nimble", "glutton", "fragile", "picky", "planar" }), nil)
    H.equal(#traits.Clean({ "nimble", "glutton", "fragile", "planar" }), 4)
    for _ = 1, 20 do
        local offspring = traits.Breed({ "shadowworker", "nimble" }, { "perpetual", "picky" })
        H.equal(traits.Clean(offspring) ~= nil, true)
    end
end)

H.test("records preserve breakdown time and reject unbounded needs or strike data", function()
    local data = S.data()
    data.version, data.hunger, data.sanity, data.breakdown, data.strike = 2, 12, 0, 43, 8
    local clean = records.Validate(data)
    H.equal(clean.breakdown, 43)
    H.equal(clean.strike, 8)
    data.strike = 100
    H.equal(records.Validate(data), nil)
    data.strike, data.hunger = 0, -1
    H.equal(records.Validate(data), nil)
end)

H.test("work mode tables retain the requested speed, hunger and sanity tradeoffs", function()
    local modes = require("palcraft/tuning").MODES
    H.near(modes[1].speed, 0.8)
    H.near(modes[1].sanity, 24)
    H.near(modes[2].sanity, -12)
    H.near(modes[3].speed, 1.6)
    H.near(modes[3].hunger, 1.8)
    H.near(modes[3].sanity, -48)
end)

H.test("species cover both capture tiers and the dual elemental mutation", function()
    local species = require("palcraft/species")
    H.equal(species.FromWild("grassgekko").tier, 1)
    H.equal(species.FromWild("otter").skills.harvest, 3)
    H.equal(species.FromWild("rocky").tier, 2)
    H.equal(species.FromWild("deerclops"), nil)
    H.equal(species.FromWild("frostfirehound"), nil)
    H.equal(species.Get("frostfirehound").skills.kindle, 2)
    H.equal(species.Get("frostfirehound").skills.cool, 2)
end)
