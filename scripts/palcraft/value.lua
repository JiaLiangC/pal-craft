local balance = require("palcraft/balance")
local bond_data = require("palcraft/bond_data")
local calendar = require("palcraft/calendar")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local M = {}
local rarity = { 0, 6, 14 }

-- Only permanent traits count. Tools and charms can be taken off or dropped.
local function score(id, bond, genes)
    local level = bond_data.Level(bond and bond.xp or 0)
    local tier = species.Get(id).tier
    local value = level - 1 + rarity[tier]
    if bond then value = value + (bond.ward or 0) + (bond.craft or 0) end
    for _, gene in ipairs(genes or {}) do
        if traits.Pool[gene] and traits.Pool[gene].color == "gold" then value = value + 2 end
    end
    return value, level, tier
end

function M.FoodRate(pet)
    local c, id = pet.components, pet.pal_species.id
    local value = score(id, c.pal_bond and c.pal_bond.data, c.pal_genetics and c.pal_genetics.traits)
    return math.floor(balance.Species(id).food * (100 + value * 2) + .5) / 100
end

function M.Quote(id, bond, genes)
    local value, level, tier = score(id, bond, genes)
    local cost = { rope = 2, nightmarefuel = 1, cutgrass = 4, log = 2 + math.ceil(value / 2) }
    if value >= 2 then cost.rocks = math.floor(value / 2) end
    if tier >= 2 then
        cost.goldnugget, cost.nightmarefuel, cost.silk = 4, 2, 2
    end
    if tier == 3 then cost.redgem, cost.bluegem = 1, 1 end
    return { value = value, level = level, tier = tier, cost = cost,
        seconds = calendar.ToSeconds(.25 + value * .05) }
end
return M
