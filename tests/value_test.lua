local H, S = require("harness"), require("support")
local value = require("palcraft/value")
local function total(quote)
    local n = 0
    for _, count in pairs(quote.cost) do n = n + count end
    return n
end

H.test("resurrection time and material counts scale with every level, rarity and permanent upgrades", function()
    S.reset()
    local base = value.Quote("rabbit", {}, {})
    H.near(base.seconds, require("palcraft/calendar").ToSeconds(.25))
    local previous = base
    for lv = 2, 10 do
        local next_quote = value.Quote("rabbit", {xp=(lv-1)*100}, {})
        H.equal(next_quote.level, lv)
        H.equal(next_quote.seconds > previous.seconds, true)
        H.equal(total(next_quote) > total(previous), true)
        previous = next_quote
    end
    for _, next_quote in ipairs({
        value.Quote("bunnyman", {xp=900}, {}),
        value.Quote("frostfirehound", {xp=900}, {}),
        value.Quote("frostfirehound", {xp=900}, {"planar"}),
        value.Quote("frostfirehound", {xp=900, craft=1}, {"planar"}),
    }) do
        H.equal(total(next_quote) > total(previous), true)
        H.equal(next_quote.seconds > previous.seconds, true)
        previous = next_quote
    end
    H.equal(value.Quote("rabbit", {tool="pc_work_gear"}, {}).value, base.value)
end)

H.test("food costs use the same growth premium in simulation and camp planning", function()
    S.reset()
    local pet = S.pet()
    local c = pet.components
    c.pal_bond = { data = {} }
    c.pal_genetics = { traits = {}, Multiplier = function() return 1 end }
    local estimate = require("palcraft/economy").DailyConsumption
    local original, daily = value.FoodRate(pet), estimate(pet)
    c.pal_bond.data.xp = 900
    c.pal_genetics.traits = {"planar"}
    H.equal(value.FoodRate(pet) > original, true)
    H.near(estimate(pet)/daily, value.FoodRate(pet)/original)
end)
