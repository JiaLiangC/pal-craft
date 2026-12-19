-- Individual knowledge travels with the ball. A player's planted bed is separate.
local M = {
    DAILY = 12,
    Wild = { id = "wild", name = "原版花", prefab = "planted_flower", tier = 0 },
    Pool = {
        { id = "daisy", name = "雏菊", tier = 1 },
        { id = "sunflower", name = "向日葵", tier = 1 },
        { id = "dandelion", name = "蒲公英", tier = 1 },
        { id = "pansy", name = "三色堇", tier = 1 },
        { id = "gypsophila", name = "满天星", tier = 1 },
        { id = "morning_glory", name = "牵牛花", tier = 1 },
        { id = "rose", name = "玫瑰", tier = 2 },
        { id = "tulip", name = "郁金香", tier = 2 },
        { id = "lavender", name = "薰衣草", tier = 2 },
        { id = "lily", name = "百合", tier = 2 },
        { id = "hydrangea", name = "绣球花", tier = 2 },
        { id = "bluebell", name = "蓝铃花", tier = 2 },
        { id = "spider_lily", name = "彼岸花", tier = 3, season = "autumn" },
        { id = "ghost_pipe", name = "水晶兰", tier = 3, season = "spring" },
        { id = "snow_lotus", name = "雪莲", tier = 3, season = "winter" },
        { id = "jessamine", name = "夜来香", tier = 3, season = "night" },
        { id = "moonflower", name = "月光花", tier = 4 },
        { id = "starflower", name = "星辰花", tier = 4 },
    },
}
M.ByID = { wild = M.Wild }
local weights = { 12, 6, 2, 1 }
for _, f in ipairs(M.Pool) do
    f.prefab = "pc_flower_" .. f.id
    M.ByID[f.id] = f
end

local function integer(n, lo, hi)
    return type(n) == "number" and n >= lo and n <= hi and n % 1 == 0
end
function M.Clean(source)
    if type(source) ~= "table" or type(source.known) ~= "table" or not integer(source.day, 0, 10000000)
        or not integer(source.used, 0, M.DAILY) then return nil end
    for key in pairs(source) do
        if key ~= "day" and key ~= "used" and key ~= "known" then return nil end
    end
    local known, seen, n = {}, {}, 0
    for i, id in pairs(source.known) do
        if not integer(i, 1, 4) or type(id) ~= "string" or not M.ByID[id] or id == "wild" or seen[id] then return nil end
        known[i], seen[id], n = id, true, n + 1
    end
    if n < 3 or not (known[1] and known[2] and known[3]) then return nil end
    return { known = known, day = source.day, used = source.used }
end

-- IDs are rolled once on the server. Replaying a missing v4 collection must not
-- use the shared RNG or grant new varieties each time a ball is inspected.
local function randomFor(id)
    local seed = 1
    for i = 1, #id do seed = (seed * 131 + id:byte(i)) % 2147483647 end
    return function(n)
        seed = (seed * 48271) % 2147483647
        return 1 + seed % n
    end
end
local function draw(excluded, random)
    local total = 0
    for _, f in ipairs(M.Pool) do
        if not excluded[f.id] then total = total + weights[f.tier] end
    end
    local pick = random(total)
    for _, f in ipairs(M.Pool) do
        if not excluded[f.id] then
            pick = pick - weights[f.tier]
            if pick <= 0 then return f.id end
        end
    end
end
function M.Normalize(state, career)
    if state.species ~= "butterfly" then return career.garden == nil end
    if type(state.id) ~= "string" then return false end
    local garden = career.garden
    if garden == nil then
        garden = { known = {}, used = 0, day = 0 }
    else
        garden = M.Clean(garden)
        if not garden then return false end
    end
    local level = state.level or (state.growth and state.growth.level) or 1
    local count = level < 5 and 3 or 4
    if #garden.known > count then return false end
    local excluded = {}
    for _, id in ipairs(garden.known) do excluded[id] = true end
    while #garden.known < count do
        local id = draw(excluded, randomFor(state.id .. ":flower" .. #garden.known))
        garden.known[#garden.known + 1], excluded[id] = id, true
    end
    career.garden = garden
    return true
end

function M.Inherit(child, a, b)
    if child.species ~= "butterfly" then return end
    local union, seen, known = {}, {}, {}
    for _, parent in ipairs({ a, b }) do
        local garden = parent.career.garden
        for _, id in ipairs(garden and garden.known or {}) do
            if not seen[id] then
                union[#union + 1], seen[id] = id, true
            end
        end
    end
    if #union < 3 then return end
    table.sort(union)
    local random = randomFor(child.id .. ":inherited")
    for i = 1, 3 do
        if i == 3 and random(10) == 1 then known[i] = draw(seen, random)
        else known[i] = table.remove(union, random(#union)) end
    end
    child.career.garden.known = known
end

function M.Knows(garden, id)
    if id == "wild" then return true end
    for _, known in ipairs(garden and garden.known or {}) do if known == id then return true end end
    return false
end
function M.Names(garden)
    local names = { M.Wild.name }
    for _, id in ipairs(garden and garden.known or {}) do names[#names + 1] = M.ByID[id].name end
    return table.concat(names, "、")
end
function M.Remaining(garden, day)
    -- A lagging cave shard must not issue a second allowance.
    return M.DAILY - (garden.day >= day and garden.used or 0)
end
return M
