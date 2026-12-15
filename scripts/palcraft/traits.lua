local traits = require("palcraft/pal_traits")
local M = { Pool = traits.Abilities, Natures = traits.Natures, Clean = traits.CleanAbilities, RollWild = traits.RollWild }
function M.Roll(species_id, ctx)
    local result = traits.RollWild(species_id or "pigman", ctx)
    return result and result.abilities
end
function M.Breed(first, second, advanced)
    first, second = traits.CleanAbilities(first), traits.CleanAbilities(second)
    if not first or not second then return nil end
    local result = { first[1] }
    if advanced and second[1] ~= first[1] then result[2] = second[1] end
    return result
end
return M
