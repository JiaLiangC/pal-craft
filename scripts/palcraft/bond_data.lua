local gear = require("palcraft/pal_gear")
local M = { BASE_BOND = 25, BASE_TRUST = 25, Gear = gear.Gear, Ordered = gear.Ordered,
    Tiers = { 0, 25, 40, 75, 90 } }
function M.Clean(value)
    if value == nil then return 25 end
    if type(value) ~= "number" or value ~= value or value < 0 or value > 100 then return nil end
    return value
end
function M.Tier(value)
    local result = 0
    for _, threshold in ipairs(M.Tiers) do if value >= threshold then result = threshold end end
    return result
end
function M.Level(xp) return require("palcraft/pal_growth").LevelForXp(xp) end
function M.Capacity(def, level, mode)
    local index = level >= 12 and 3 or (level >= 5 and 2 or 1)
    local pack = mode == "combat" and (def.combat_pack or def.pack) or (def.work_pack or def.pack)
    return pack[index]
end
function M.Carry(inst)
    return require("palcraft/pal_growth").GetStats(inst).cargo
end
function M.Speed(_, level) return 1 + (level - 1) * 0.005 end
return M
