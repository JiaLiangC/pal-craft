local calendar = require("palcraft/calendar")
local M = {
    FOOD_PER_POINT = 2,
    WARNING_TIME = 2,
    STRIKE_TIME = 5,
    DESERT_TIME = 10,
    STABLE_TIME = 2,
    RETURN_WINDOW = 2,
    LOW_HUNGER = 30,
    RECOVER_HUNGER = 50,
}
local definitions = {
    grassgekko = { points = 1, food = 0.8 }, rabbit = { points = 1, food = 0.6 },
    crow = { points = 1, food = 0.7 }, butterfly = { points = 1, food = 0.6 }, bee = { points = 1, food = 0.7 },
    otter = { points = 2, food = 1.1 }, catcoon = { points = 2, food = 1 },
    hound = { points = 2, food = 1.1 }, tallbird = { points = 3, food = 1.4 },
    pigman = { points = 2, food = 1.2, license = { pc_pal_toolkit = 1 }, maintenance = { pc_pal_toolkit = 1 }, interval = 3 },
    bunnyman = { points = 2, food = 1, license = { pc_pal_toolkit = 1 }, maintenance = { pc_pal_toolkit = 1 }, interval = 5 },
    mole = { points = 1, food = 0.8, license = { pc_pal_toolkit = 1 }, maintenance = { pc_pal_toolkit = 1 }, interval = 3 },
    beefalo = { points = 3, food = 1.7, license = { pc_pal_toolkit = 1 }, maintenance = { pc_pal_toolkit = 1 }, interval = 5 },
    rocky = { points = 3, food = 1.4, license = { pc_pal_toolkit = 2 }, maintenance = { pc_pal_toolkit = 1 }, interval = 3 },
    rook = { points = 4, food = 1.5, license = { gears = 2, pc_pal_toolkit = 1 }, maintenance = { pc_pal_toolkit = 1, nightmarefuel = 1 }, interval = 3 },
    firehound = { points = 2, food = 1.2, license = { pc_pal_spiritfeed = 1 }, maintenance = { pc_pal_spiritfeed = 1 }, interval = 5 },
    icehound = { points = 2, food = 1.2, license = { pc_pal_spiritfeed = 1 }, maintenance = { pc_pal_spiritfeed = 1 }, interval = 5 },
    penguin = { points = 2, food = 1.1, license = { pc_pal_spiritfeed = 1 }, maintenance = { pc_pal_spiritfeed = 1 }, interval = 5 },
    lavae = { points = 3, food = 1.4, license = { pc_pal_spiritfeed = 2 }, maintenance = { pc_pal_spiritfeed = 1 }, interval = 3 },
    leif = { points = 3, food = 1.4, license = { livinglog = 2 }, maintenance = { livinglog = 1 }, interval = 5 },
    lightninggoat = { points = 2, food = 1.2, license = { pc_pal_spiritfeed = 1 }, maintenance = { pc_pal_spiritfeed = 1 }, interval = 5 },
    spider_warrior = { points = 2, food = 1.1, license = { silk = 3 }, maintenance = { silk = 1 }, interval = 5 },
    frostfirehound = { points = 3, food = 1.4, license = { redgem = 1, bluegem = 1 }, maintenance = { pc_pal_spiritfeed = 2 }, interval = 5 },
}
function M.Species(id) return definitions[id] or { points = 2, food = 1 } end
function M.State(low, deserted)
    return deserted and 3 or (low >= M.STRIKE_TIME and 2 or (low >= M.WARNING_TIME and 1 or 0))
end
function M.Exposure(saved, dt, bad, healthy)
    if bad then saved.low = math.min(M.DESERT_TIME, saved.low + dt) saved.stable = 0
    elseif healthy then
        saved.stable = math.min(M.STABLE_TIME, saved.stable + dt)
        if saved.stable >= M.STABLE_TIME then saved.low = math.max(0, saved.low - dt * 2) end
    else saved.stable = 0 end
end
function M.Clean(saved)
    if saved == nil then return { version = 2, work = 0, low = 0, stable = 0, deserted = false, away = 0 } end
    if type(saved) ~= "table" or (saved.version ~= 1 and saved.version ~= 2) then return nil end
    local result = { version = 2, deserted = saved.deserted == true }
    for key, maximum in pairs({ work = 1000, low = M.DESERT_TIME, stable = M.STABLE_TIME, away = M.RETURN_WINDOW }) do
        local value = saved[key] or 0
        if type(value) == "number" and saved.version == 1 then value = calendar.ToDays(value) end
        if type(value) ~= "number" or value ~= value or value < 0 or value > maximum then return nil end
        result[key] = value
    end
    if saved.licensed ~= nil then
        if type(saved.licensed) ~= "string" or #saved.licensed > 128 then return nil end
        result.licensed = saved.licensed
    end
    return result
end
function M.Efficiency(data, hunger, sanity)
    if data.deserted or data.low >= M.STRIKE_TIME then return 0 end
    local shortage
    if data.low < M.WARNING_TIME then shortage = 1 - data.low / M.WARNING_TIME * 0.15
    else shortage = 0.85 - (data.low - M.WARNING_TIME) / (M.STRIKE_TIME - M.WARNING_TIME) * 0.35 end
    local nutrition = hunger >= 50 and 1 or math.max(0.65, 0.65 + hunger / 50 * 0.35)
    local mental = sanity >= 40 and 1 or math.max(0.7, 0.7 + sanity / 40 * 0.3)
    return math.max(0.25, math.min(1, shortage * nutrition * mental))
end
function M.CostText(cost)
    local names = {}
    for prefab in pairs(cost or {}) do names[#names + 1] = prefab end
    table.sort(names)
    local result = {}
    for _, prefab in ipairs(names) do
        result[#result + 1] = (STRINGS.NAMES[string.upper(prefab)] or prefab) .. "×" .. cost[prefab]
    end
    return #result > 0 and table.concat(result, "、") or "日常食物"
end
return M
