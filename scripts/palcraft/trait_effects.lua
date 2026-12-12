local traits = require("palcraft/traits")
local calendar = require("palcraft/calendar")
local ecology = require("palcraft/ecology")
local M = {}
local function matches(inst, condition)
    local career = inst.components.pal_career
    local context = ecology.Context(inst)
    if condition == "day" then return not context.night and not TheWorld.state.isdusk end
    if condition == "night" then return context.night end
    if condition == "rain" then return context.rain end
    if condition == "alone" then return (career.nearby or 0) == 0 end
    if condition == "crowded" then return (career.nearby or 0) > 0 end
    if condition == "wellfed" then return inst.components.pal_sanity.hunger >= 60 end
    if condition == "offshift" then return not career:WorkWindow() end
    if condition == "favorite_meal" then return career.profile.liked_meal and career.profile.meal_age < calendar.ToSeconds(1) end
    if condition == "near_buddy" then
        local buddy = career:Buddy()
        return buddy ~= nil and inst:GetDistanceSqToInst(buddy) <= 8 ^ 2
    end
    if condition == "near_station" then
        local station = career:GetStation()
        return station ~= nil and inst:GetDistanceSqToInst(station) <= 6 ^ 2
    end
    if condition == "near_home" or condition == "far_home" then
        local home = career:GetHome()
        if home == nil then return false end
        local near = inst:GetDistanceSqToInst(home) <= 12 ^ 2
        return condition == "near_home" and near or condition == "far_home" and not near
    end
    return false
end
M.Matches = matches

function M.Multiplier(inst, field)
    local value = 1
    for _, id in ipairs(inst.components.pal_genetics.traits) do
        local rule = traits.Pool[id][field]
        if rule ~= nil then value = value * (matches(inst, rule.when) and rule.value or rule.otherwise) end
    end
    return value
end
return M
