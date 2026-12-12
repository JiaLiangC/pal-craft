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
    return { version = 1, xp = data.xp, trust = data.trust, tool = data.tool, charm = data.charm }
end

return M
