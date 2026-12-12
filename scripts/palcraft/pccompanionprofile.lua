local effects = require("palcraft/trait_effects")
local traits = require("palcraft/traits")
local M = {}

local function status(inst, id)
    local rule = traits.Pool[id]
    local conditional = rule.work_when or rule.combat_when
    if conditional ~= nil then
        return effects.Matches(inst, conditional.when) and "已激活" or "条件未满足"
    end
    local needs = inst.components.pal_sanity
    if id == "innate_worker" then
        if needs.hunger < 30 then return "低饱食惩罚" end
        return needs.hunger >= 60 and "已激活" or "未吃饱"
    elseif id == "pretend_stable" then
        return needs.sanity >= 50 and "效率提升" or "低理智惩罚"
    elseif id == "coworker_dependent" then
        return effects.Matches(inst, "crowded") and "结伴加成" or "独处惩罚"
    elseif id == "offshift_hero" then
        return effects.Matches(inst, "offshift") and "协战加成" or "当班中"
    end
    if rule.break_days then return "轮休时" end
    if rule.favorite_sanity or rule.meal_hunger or rule.picky then return "进食时" end
    if rule.rest_sanity then return "休息时" end
    return "常驻"
end

function M.TraitStates(inst)
    local result = {}
    for i, id in ipairs(inst.components.pal_genetics.traits) do result[i] = status(inst, id) end
    return result
end

function M.Proficiency(days)
    if days < 1 then return 0, days, 1 end
    if days < 3 then return 1, (days - 1) / 2, 3 end
    if days < 7 then return 2, (days - 3) / 4, 7 end
    return 3, 1
end

return M
