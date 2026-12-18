local S = require("palcraft/strings")
local M = { LOW_HUNGER = 30, RECOVER_HUNGER = 50, LOW_MOOD = 20 }
function M.Species(id)
    local p = require("palcraft/ecology").Get(id)
    return p and { food = 1, points = 1 } or nil
end
function M.Efficiency(_, hunger, mood)
    if hunger <= 0 then return 0 end
    return math.min(1, 0.8 + hunger / 150) * math.min(1, 0.8 + mood / 100)
end
function M.Clean(saved)
    if saved ~= nil and (type(saved) ~= "table" or saved.version ~= 4) then return nil end
    return { version = 4 }
end
function M.CostText(cost)
    local names, result = {}, {}
    for id in pairs(cost or {}) do names[#names + 1] = id end
    table.sort(names)
    for _, id in ipairs(names) do
        local label = S.ItemName(id)
        result[#result + 1] = label .. " x" .. cost[id]
    end
    return #result > 0 and table.concat(result, ", ") or "日常食物"
end
return M
