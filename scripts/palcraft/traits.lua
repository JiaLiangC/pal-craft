local pool = {
    shadowworker = { name = "暗影社畜", color = "gold", work = 1.4, work_sanity = 0, description = "工作速度 +40%；免除劳作造成的理智下降，仍需吃饭和维护。" },
    perpetual = { name = "永动机", color = "gold", hunger = 0.7, sleepless = true, description = "耗粮 -30%；可安排夜班，仍需轮休。" },
    planar = { name = "位面亲和", color = "gold", planar = 5, corruption = 0.5, description = "附加 5 点位面伤害；负面理智变化减半。" },
    nimble = { name = "手脚麻利", color = "white", move = 1.15, description = "移动速度 +15%。" },
    glutton = { name = "大胃王", color = "white", work = 1.15, hunger = 1.4, description = "工作速度 +15%；耗粮 +40%。" },
    fragile = { name = "玻璃心", color = "red", work_sanity = 2, description = "劳作造成的理智下降翻倍。" },
    picky = { name = "挑食", color = "red", picky = true, description = "拒绝怪物肉与普通生食；强喂会罢工 0.125 天。" },
    innate_worker = { name = "先天牛马圣体", color = "gold", hunger = 1.2,
        description = "饱食至少 60 时效率 +30%；耗粮 +20%，饱食低于 30 时劳作额外掉理智。" },
    slacker = { name = "摸鱼高手", color = "white", work = 0.85, hunger = 0.85, work_sanity = 0.65,
        description = "产出速度 -15%；耗粮 -15%，劳作理智消耗 -35%。" },
    paid_break = { name = "带薪如厕", color = "white", break_days = 0.125,
        description = "每次轮休额外休 0.125 天；开始轮休时恢复 2 点理智。" },
    offshift_hero = { name = "下班战神", color = "gold", work = 0.9,
        description = "工作速度 -10%；非当班期间协战伤害 +20%，仍受物种弱点限制。" },
    food_emperor = { name = "干饭皇帝", color = "red", hunger = 1.5, favorite_sanity = 2,
        description = "耗粮 +50%；吃到喜爱食物时额外恢复 2 点理智，崩溃期不生效。" },
    pretend_stable = { name = "情绪稳定（装的）", color = "white",
        description = "理智至少 50 时效率 +15%；理智低于 50 时劳作额外消耗 8 理智/天。" },
    coworker_dependent = { name = "搭子依赖症", color = "red",
        description = "附近有同伴时效率 +10%；独处时效率 -15%。" },
}
for id, data in pairs(require("palcraft/traits_extended")) do pool[id] = data end
local M = { Pool = pool }
local colors = { gold = {}, white = {}, red = {} }
for id, data in pairs(pool) do colors[data.color][#colors[data.color] + 1] = id end
for _, list in pairs(colors) do table.sort(list) end

function M.Clean(list)
    if list == nil then return {} end
    if type(list) ~= "table" then return nil end
    local result, seen = {}, {}
    for _, id in ipairs(list) do
        if type(id) ~= "string" or pool[id] == nil or seen[id] or #result >= 4 then
            return nil
        end
        seen[id] = true
        result[#result + 1] = id
    end
    return result
end

function M.Roll()
    local result = {}
    local count = math.random() < 0.25 and 2 or 1
    for _ = 1, count do
        local value = math.random()
        local group = value < 0.1 and colors.gold or (value < 0.35 and colors.red or colors.white)
        local id = group[math.random(#group)]
        local duplicate = false
        for _, existing in ipairs(result) do duplicate = duplicate or existing == id end
        if not duplicate then result[#result + 1] = id end
    end
    return result
end

function M.Breed(first, second, advanced)
    local result, seen = {}, {}
    first, second = M.Clean(first) or {}, M.Clean(second) or {}
    local guaranteed = first[1] or second[1]
    if guaranteed ~= nil then result[1], seen[guaranteed] = guaranteed, true end
    if advanced and second[1] ~= nil and not seen[second[1]] then
        result[#result + 1], seen[second[1]] = second[1], true
    end
    local inherit_gold = math.random() < 0.3
    for _, list in ipairs({ first, second }) do
        for _, id in ipairs(list or {}) do
            if pool[id] ~= nil and not seen[id] and #result < 4 then
                seen[id] = true
                if (pool[id].color == "gold" and inherit_gold)
                    or (pool[id].color ~= "gold" and math.random() < 0.5) then
                    result[#result + 1] = id
                end
            end
        end
    end
    return result
end

return M
