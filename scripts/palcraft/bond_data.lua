local M = { MAX_XP = 900, LEVEL_XP = 100, BASE_TRUST = 25 }

M.Ordered = { "pc_work_gear", "pc_travel_gear", "pc_shadow_medal", "pc_copper_bell" }
M.Gear = {
    pc_work_gear = { slot = "tool", name = "工匠齿轮", effect = "作业速度 +8%，受岗位上限约束",
        cost = { { "goldnugget", 2 }, { "flint", 3 }, { "twigs", 2 } } },
    pc_travel_gear = { slot = "tool", name = "行旅绑带", effect = "移动速度 +10%",
        cost = { { "rope", 2 }, { "silk", 2 } } },
    pc_shadow_medal = { slot = "charm", name = "暗影勋章", effect = "劳作基础理智损耗 -15%",
        cost = { { "nightmarefuel", 2 }, { "goldnugget", 2 } } },
    pc_copper_bell = { slot = "charm", name = "黄铜铃铛", effect = "满足进食需求时额外获得 2 点信赖",
        cost = { { "goldnugget", 1 }, { "rope", 1 }, { "rocks", 2 } } },
}

function M.Level(xp) return 1 + math.floor(xp / M.LEVEL_XP) end

M.Specialties = {
    grove = { name = "林地养护", detail = "补种时搜得更远" },
    freight = { name = "驮运", detail = "载量再加一半" },
    runner = { name = "疾行", detail = "移速再加 12%" },
    steady = { name = "沉着", detail = "劳作理智消耗 -20%" },
    recovery = { name = "休整", detail = "喜爱餐额外回血 12" },
    composure = { name = "镇定", detail = "战斗时每天回 8 理智" },
}
function M.Choices(def)
    if def.id == "pigman" then return { "grove", "freight", "runner" } end
    if def.skills.guard then return { "composure", def.skills.haul and "freight" or "runner", "recovery" } end
    if def.skills.haul then return { "freight", "runner", "recovery" } end
    return { "steady", "runner", "recovery" }
end
function M.Capacity(def, level, specialty)
    local base = def.ecology.carry
    if not def.skills.haul or level < 7 then return base end
    local trained = base + math.ceil(base / 4)
    return specialty == "freight" and trained + math.ceil(trained / 2) or trained
end
function M.Carry(pet)
    local bond = pet.components.pal_bond
    local saved = bond ~= nil and bond.data or nil
    local count = M.Capacity(pet.pal_species, saved and M.Level(saved.xp or 0) or 1, saved and saved.specialty)
    local rank = require("palcraft/imprints").WorkRank(pet)
    return count + (pet.pal_species.skills.haul and math.ceil(count * rank * .1) or 0)
end
function M.MealHealth(def, level, specialty)
    if level < 3 then return 0 end
    return 3 + (level >= 7 and not def.skills.haul and 5 or 0) + (specialty == "recovery" and 12 or 0)
end
function M.Speed(def, level, specialty)
    return 1 + (level >= 5 and (def.id == "crow" and .15 or .05) or 0)
        + (specialty == "runner" and .12 or 0)
end

local function bounded(value, limit)
    return type(value) == "number" and value >= 0 and value <= limit
end

function M.Clean(data)
    if data == nil then return { version = 1, xp = 0, trust = M.BASE_TRUST } end
    if type(data) ~= "table" or data.version ~= 1 or not bounded(data.xp, M.MAX_XP)
        or not bounded(data.trust, 100) then return nil end
    for _, slot in ipairs({ "tool", "charm" }) do
        local id = data[slot]
        if id ~= nil and (M.Gear[id] == nil or M.Gear[id].slot ~= slot) then return nil end
    end
    if data.specialty ~= nil and (M.Specialties[data.specialty] == nil or M.Level(data.xp) < 10) then return nil end
    for _, mark in ipairs({ "ward", "craft" }) do
        local rank = data[mark]
        if rank ~= nil and (not bounded(rank, 3) or rank ~= math.floor(rank)) then return nil end
        if rank and rank > 0 and M.Level(data.xp) < require("palcraft/imprints").Tiers[rank] then return nil end
    end
    if data.charge ~= nil and not bounded(data.charge, 1) then return nil end
    if (data.charge or 0) > 0 and not data.craft then return nil end
    return { version = 1, xp = data.xp, trust = data.trust, tool = data.tool, charm = data.charm,
        specialty = data.specialty, ward = data.ward, craft = data.craft, charge = data.charge }
end

return M
