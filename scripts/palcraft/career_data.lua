local M = {}
M.Roles = { "plant", "harvest", "gather", "haul", "water", "tend", "apiary", "mine", "chop", "kindle", "smelt", "cool", "extinguish", "guard" }
M.RoleNames = { plant = "播种", harvest = "收割", haul = "搬运", deliver = "送货", water = "浇水",
    mine = "采矿", chop = "伐木", gather = "浆果采集", tend = "农田照料", apiary = "养蜂采蜜",
    kindle = "生火", smelt = "冶炼", cool = "制冷", extinguish = "灭火", guard = "守卫", home = "住所" }
M.JobHints = { chop = "范围内需要成熟树；幼树和禁伐区不采伐", plant = "需要空耕地与种子箱内的种子",
    kindle = "等待范围内的锅开始烹饪", cool = "需要范围内有冰箱或盐箱", smelt = "需要熔炉、矿料与燃料",
    haul = "需要可拾取产物及可用仓库", mine = "普通矿石需要采矿岗位牌标记，且伙伴采矿等级足够",
    harvest = "等待作物成熟", gather = "等待浆果成熟", tend = "需要待照料的农作物", apiary = "蜂箱至少有三份蜂蜜，并准备木炭",
    extinguish = "范围内暂无需要扑灭的火种" }
M.Personalities = {
    timid = { name = "胆小", description = "雨天和夜间拒绝室外常规工作。" },
    tidy = { name = "爱干净", description = "附近散落物品过多时不满。" },
    gregarious = { name = "合群", description = "身边有同伴时更安心，独处时低落。" },
    homebody = { name = "恋家", description = "偏爱短途工作，拒绝离住所过远的岗位。" },
    foodie = { name = "美食家", description = "喜欢优质料理，普通口粮难以使它满足。" },
    hardy = { name = "随遇而安", description = "天气和住宿不适的满意度惩罚较轻。" },
}
M.Status = {
    idle = "等待派工", working = "正在工作", commute = "前往岗位", fetching = "前往种子箱",
    deliver = "运送产物", food = "前往食槽", eating = "正在吃饭", resting = "正在休息", going_rest = "前往住所休息",
    offshift = "当前不在班次内", breaktime = "轮休中", raw_materials = "缺少原料",
    storage_full = "等待箱子空位", blocked = "道路受阻，稍后重试", reserved = "等待岗位空缺",
    weather = "性格不适合当前天气", unsuitable = "物种不适合该资源", home_far = "岗位离住所太远", no_home = "没有可用住所",
    broken = "理智崩溃，等待安抚", shadow = "暗影暴走", combat = "正在战斗", standby = "替补待命",
    follow = "随行冒险", no_food = "食槽缺粮", dead = "已经死亡", no_target = "岗位暂无可做的工作",
    shortage = "补给短缺预警", strike = "长期缺供，正在罢工", deserted = "已叛逃，暂可追回", maintenance = "等待维护耗材", adjusting = "元素换岗调适中",
    out_of_zone = "目标在岗位范围外", protected = "树木位于禁伐区", sapling = "等待树木成熟", wood_target = "木材库存已达目标",
}
local metrics = { "work", "commute", "rest", "jobs", "production", "transported", "battles", "rescues", "meals",
    "food_consumed", "materials_consumed", "wait" }
local personalities = { "timid", "tidy", "gregarious", "homebody", "foodie", "hardy" }
local events = { captured = "加入队伍", born = "在孵化巢出生", migrated = "建立个人档案", promotion = "职业熟练度提升", rescue = "从理智崩溃中获救",
    assigned = "获得固定岗位", home = "有了自己的住所", buddy = "结成搭档", loss = "失去搭档", meal = "吃到喜爱的料理",
    strike = "因长期缺供而罢工", deserted = "因长期缺供而叛逃", recaptured = "被重新捕捉", restored = "持续供给后恢复信任",
    death = "在冒险中死亡", shadow = "被暗影吞噬" }
M.Events = events

function M.ID(prefix)
    return string.format("%s-%09d-%09d-%09d-%09d", prefix or "pal", math.random(1, 1000000000),
        math.random(1, 1000000000), math.random(1, 1000000000), math.random(1, 1000000000))
end
function M.ValidID(value)
    return type(value) == "string" and #value > 0 and #value <= 96 and value:match("^[%w_-]+$") ~= nil
end
local function number(value, maximum)
    return type(value) == "number" and value == value and value >= 0 and value <= maximum
end
local function copyMetrics(source)
    if source ~= nil and type(source) ~= "table" then return nil end
    local result = {}
    for _, key in ipairs(metrics) do
        local value = source ~= nil and source[key] or 0
        if not number(value, 1000000000) then return nil end
        result[key] = value
    end
    return result
end
function M.New(species, origin)
    local id = M.ID("pal")
    local day = TheWorld ~= nil and TheWorld.state.cycles or 0
    local ecology = require("palcraft/ecology").Get(species)
    local favorite = ecology.foods[math.random(#ecology.foods)]
    local event = origin == "born" and "born" or (origin == "migrated" and "migrated" or "captured")
    local names = { "团子", "阿苇", "煤球", "豆苗", "栗子", "小麦", "阿焰", "糯米" }
    return { version = 1, id = id, nickname = names[math.random(#names)] .. "·" .. id:sub(-2), day = day,
        personality = personalities[math.random(#personalities)], favorite = favorite,
        shift = ecology.nocturnal and "night" or "day", preferred = require("palcraft/species").Get(species).primary,
        xp = {}, totals = copyMetrics(), today = day, daily = copyMetrics(), journal = { { day = day, event = event } },
        meal_age = 1000, meal_quality = 0, liked_meal = false, grief = 0, break_left = 0, since_break = 0, adjust_left = 0, bonds = {}, bond = 0 }
end
function M.Clean(source)
    if type(source) ~= "table" or source.version ~= 1 or not M.ValidID(source.id)
        or not number(source.day, 10000000) or M.Personalities[source.personality] == nil
        or type(source.favorite) ~= "string" or #source.favorite > 64 or not source.favorite:match("^[%w_]+$") then return nil end
    local totals, daily = copyMetrics(source.totals), copyMetrics(source.daily)
    if totals == nil or daily == nil or type(source.xp) ~= "table" or type(source.journal) ~= "table" then return nil end
    local result = { version = 1, id = source.id, day = source.day, personality = source.personality,
        favorite = source.favorite, totals = totals, daily = daily, xp = {}, journal = {}, bonds = {} }
    if source.nickname ~= nil and (type(source.nickname) ~= "string" or #source.nickname == 0 or #source.nickname > 64) then return nil end
    result.nickname = source.nickname or ("伙伴·" .. source.id:sub(-4))
    for _, role in ipairs(M.Roles) do
        local value = source.xp[role] or 0
        if not number(value, 10000000) then return nil end
        result.xp[role] = value
    end
    for _, key in ipairs({ "today", "meal_age", "meal_quality", "grief", "break_left", "since_break", "bond", "adjust_left" }) do
        local value = source[key] or 0
        if not number(value, key == "meal_quality" and 3 or 10000000) then return nil end
        result[key] = value
    end
    if source.shift ~= "day" and source.shift ~= "night" then return nil end
    result.shift = source.shift
    if source.duty_mode ~= nil and source.duty_mode ~= "auto" and source.duty_mode ~= "prefer" and source.duty_mode ~= "only" then return nil end
    if source.duty_role ~= nil and (M.RoleNames[source.duty_role] == nil or source.duty_role == "home" or source.duty_role == "deliver") then return nil end
    result.duty_mode = source.duty_role ~= nil and (source.duty_mode or "only") or "auto"
    result.duty_role = result.duty_mode ~= "auto" and source.duty_role or nil
    result.liked_meal = source.liked_meal == true
    if source.last_role ~= nil then
        if source.last_role ~= "kindle" and source.last_role ~= "cool" then return nil end
        result.last_role = source.last_role
    end
    if source.preferred ~= nil then
        if M.RoleNames[source.preferred] == nil or source.preferred == "home" then return nil end
        result.preferred = source.preferred
    end
    for _, key in ipairs({ "station", "home", "buddy", "shell_id" }) do
        if source[key] ~= nil then
            if not M.ValidID(source[key]) then return nil end
            result[key] = source[key]
        end
    end
    for i, entry in ipairs(source.journal) do
        if i > 8 or type(entry) ~= "table" or not number(entry.day, 10000000) or events[entry.event] == nil then return nil end
        result.journal[i] = { day = entry.day, event = entry.event,
            detail = type(entry.detail) == "string" and entry.detail:sub(1, 120) or nil }
    end
    for i, entry in ipairs(source.bonds or {}) do
        if i > 3 or type(entry) ~= "table" or not M.ValidID(entry.id) or not number(entry.time, 100000) then return nil end
        result.bonds[i] = { id = entry.id, time = entry.time }
    end
    return result
end
function M.SkillLevel(seconds)
    local days = require("palcraft/calendar").ToDays(seconds)
    return days >= 7 and 3 or (days >= 3 and 2 or (days >= 1 and 1 or 0))
end
return M
