-- Only bounded layout parameters cross the wire. Preview and server regenerate
-- the same points; the server still checks the ground at the moment of planting.
local flowers = require("palcraft/flowers")
local M = {
    MAX_POINTS = 12, MAX_REACH = 24, SPACING = 1.1,
    Shapes = {
        { id = "single", name = "单株" }, { id = "scatter", name = "范围播撒" },
        { id = "ring", name = "圆环" }, { id = "heart", name = "心形" },
        { id = "path", name = "沿路" }, { id = "hive", name = "围蜂箱" },
        { id = "border", name = "建筑花边" }, { id = "free", name = "自绘" },
    },
    Names = {},
}
for _, shape in ipairs(M.Shapes) do M.Names[shape.id] = shape.name end

local function coordinate(n)
    return type(n) == "number" and math.abs(n) < 100000
end
local function copyPath(raw)
    if type(raw) ~= "table" then return nil end
    local result, count = {}, 0
    for i, p in pairs(raw) do
        if type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > M.MAX_POINTS or type(p) ~= "table"
            or not coordinate(p.x) or not coordinate(p.z) or p.x^2 + p.z^2 > 64
            or i == 1 and (p.x ~= 0 or p.z ~= 0) then return nil end
        for _, other in pairs(result) do
            if (other.x - p.x)^2 + (other.z - p.z)^2 < M.SPACING^2 then return nil end
        end
        result[i], count = { x = p.x, z = p.z }, count + 1
    end
    if count < 1 then return nil end
    for i = 1, count do if not result[i] then return nil end end
    return result
end
function M.Clean(raw)
    if type(raw) ~= "table" or type(raw.kind) ~= "string" or not M.Names[raw.kind]
        or not coordinate(raw.x) or not coordinate(raw.z) or not flowers.ByID[raw.flower]
        or raw.mix ~= nil and (not flowers.ByID[raw.mix] or raw.mix == raw.flower or raw.kind == "single") then return nil end
    local r, rot = raw.radius, raw.rotation
    if r == nil then r = 2 end
    if rot == nil then rot = 0 end
    if r ~= 2 and r ~= 4 and r ~= 6 and r ~= 8 or type(rot) ~= "number" or rot % 1 ~= 0 or rot < 0 or rot > 7 then return nil end
    local plan = { kind = raw.kind, flower = raw.flower, mix = raw.mix, x = raw.x, z = raw.z, radius = r, rotation = rot }
    if raw.kind == "free" then
        plan.path = copyPath(raw.path)
        if not plan.path then return nil end
    elseif raw.path ~= nil then return nil end
    return plan
end

local heart = { {0,1}, {1.5,2.5}, {3,2}, {3,.5}, {2,-.75}, {1,-2}, {0,-3},
    {-1,-2}, {-2,-.75}, {-3,.5}, {-3,2}, {-1.5,2.5} }
function M.Points(plan)
    local points, r, kind = {}, plan.radius, plan.kind
    local angle = (plan.rotation or 0) * math.pi / 4
    local cos, sin = math.cos(angle), math.sin(angle)
    local function add(x, z)
        points[#points + 1] = { x = plan.x + x * cos - z * sin, z = plan.z + z * cos + x * sin,
            flower = #points % 2 == 1 and plan.mix or plan.flower }
    end
    if kind == "single" then add(0, 0)
    elseif kind == "scatter" then
        for i = 0, r + 1 do
            local distance = r * math.sqrt(i / (r + 1))
            add(distance * math.cos(i * 2.4), distance * math.sin(i * 2.4))
        end
    elseif kind == "ring" or kind == "hive" then
        local count = r == 2 and 8 or 12
        for i = 0, count - 1 do
            local a = i * 2 * math.pi / count
            add(r * math.cos(a), r * math.sin(a))
        end
    elseif kind == "heart" then
        local scale = math.max(3, r) / 3
        for _, p in ipairs(heart) do add(p[1] * scale, p[2] * scale) end
    elseif kind == "border" then
        for i = 0, 2 do add(-r + i * 2 * r / 3, -r) end
        for i = 0, 2 do add(r, -r + i * 2 * r / 3) end
        for i = 0, 2 do add(r - i * 2 * r / 3, r) end
        for i = 0, 2 do add(-r, r - i * 2 * r / 3) end
    elseif kind == "path" then
        for i = -r, r, 2 do add(i, 0) end
    elseif kind == "free" then
        for _, p in ipairs(plan.path) do add(p.x, p.z) end
    end
    return points
end

function M.Missing(plan, garden)
    local missing = {}
    for _, id in ipairs({ plan.flower, plan.mix }) do
        if not flowers.Knows(garden, id) then missing[#missing + 1] = flowers.ByID[id].name end
    end
    if #missing > 0 then return "花谱缺少：" .. table.concat(missing, "、") end
end
function M.Blocked(plan, info, maintain)
    if maintain then
        if not info.maintain then return "需装备花圃维护（Lv.5）" end
    elseif plan.kind == "scatter" and not info.sow then return "需装备播撒花种"
    elseif plan.kind ~= "single" and plan.kind ~= "scatter" and not info.design then
        return "需进化花田巡游者并装备花艺造景"
    end
    if plan.kind == "free" or plan.mix then
        if not info.design or info.level < 20 then return "自绘及混色需 Lv.20 花艺造景" end
    end
    return M.Missing(plan, info.garden)
end
return M
