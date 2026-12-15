local traits = require("palcraft/pal_traits")
local M = { GetEffect = traits.GetEffect }
function M.Multiplier(inst, key) return traits.GetEffect(inst, key) end
function M.Matches(inst, condition)
    local c = require("palcraft/ecology").Context(inst)
    return c[condition] == true
end
return M
