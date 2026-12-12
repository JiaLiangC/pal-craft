local UI = require("palcraft/forgeui")
local species = require("palcraft/species")
local tuning = require("palcraft/tuning")
local C = UI.colors
local M = {}

local function strip(parent, x, y, w, h, color, alpha)
    local image = parent:AddChild(require("widgets/image")("images/global.xml", "square.tex"))
    image:SetSize(w, h)
    image:SetPosition(x, y)
    image:SetTint(color[1], color[2], color[3], alpha or 1)
    image:SetClickable(false)
    return image
end

local function sphere_kind(item)
    return item ~= nil and item._pal_species ~= nil and species.Get(item._pal_species:value()) or nil
end

local function nursery(bg, inst, spec)
    local labels = {}
    for i, title in ipairs({ "亲代一", "亲代二", "培养料", "催化蛋", "后代球" }) do
        local x = spec.slots[i].x
        UI.Label(bg, title, 23, x, 104, 100, 30, i == 5 and C.teal or C.gold)
        labels[i] = UI.Label(bg, "", 20, x, -10, 105, 30)
    end
    UI.Label(bg, "+", 36, -163, 46, 36, 40, C.gold)
    UI.Image(bg, "arrow", -51, 46, 35)
    UI.Image(bg, "arrow", 172, 46, 35)
    strip(bg, 0, -36, 490, 2, C.gold, .45)
    UI.Image(bg, "honey", -224, -67, 32)
    UI.Image(bg, "egg", -224, -105, 32)
    local status = UI.Label(bg, "", 23, 22, -67, 464, 34, C.cream)
    local inheritance = UI.Label(bg, "", 21, 22, -105, 464, 34, C.teal)
    return function(items)
        local a, b, child = sphere_kind(items[1]), sphere_kind(items[2]), sphere_kind(items[5])
        local advanced = items[3] ~= nil and items[3].prefab == "royal_jelly"
        local family = a ~= nil and a.family or b ~= nil and b.family or nil
        local catalyst = family == "bird" and "高脚鸟蛋" or family == "lavae" and "龙蝇蛋" or nil
        labels[1]:SetString(a and a.name or "未放入")
        labels[2]:SetString(b and b.name or "未放入")
        labels[3]:SetString(advanced and "蜂王浆" or "蜂蜜 ×3")
        labels[4]:SetString(catalyst or "无需蛋")
        labels[5]:SetString(child and child.name or "待孵化")
        local ready = inst._pal_ready:value()
        local variant = advanced and a and b and ((a.id == "firehound" and b.id == "icehound")
            or (a.id == "icehound" and b.id == "firehound"))
        local line = "普通：蜂蜜 ×3 / 高级：蜂王浆 ×1"
        if items[5] then line = "孵化完成，请先领取后代球"
        elseif a and b and a.family ~= b.family then line = "双亲不同科，无法孵化"
        elseif a and b and catalyst and not items[4] then line = "缺少催化材料：" .. catalyst
        elseif ready and variant then
            local attempt = inst._pal_misses:value() + 1
            line = string.format("高级 · 3 天 / 冰火变异 %s · 第 %d/%d 胎",
                attempt >= tuning.MUTATION_PITY and "100%" or "10%", attempt, tuning.MUTATION_PITY)
        elseif ready then line = advanced and "高级遗传 · 3 天" or "普通遗传 · 1 天"
        elseif a and b and items[3] then line = "检查双亲归属、培养料数量和蛋种" end
        status:SetString(line)
        local guaranteed = inst._pal_inheritance:value()
        inheritance:SetString(ready and guaranteed ~= "" and "确保继承：" .. guaranteed
            or "双亲同科、同主人 · 孵化期间锁定")
    end
end

local function production(bg, inst, workshop)
    local x = workshop and -120 or 124
    strip(bg, workshop and 7 or 6, -6, 2, 237, C.gold, .48)
    if workshop then
        for i, row in ipairs({ { "ration", "饲料 · 一级" }, { "toolkit", "维护包 · 二级" },
            { "spiritfeed", "灵性补给 · 三级" } }) do
            UI.Image(bg, row[1], x - 99, 88 - (i - 1) * 49, 42)
            UI.Label(bg, row[2], 22, x + 16, 88 - (i - 1) * 49, 184, 34, C.cream)
        end
    else
        UI.Image(bg, "fire", x, 81, 61)
        UI.Label(bg, "矿料 + 木炭 ×1", 25, x, 22, 217, 35, C.gold)
        UI.Label(bg, "需要冶炼伙伴", 22, x, -13, 217, 32, C.muted)
    end
    local status = UI.Label(bg, "", 23, x, -60, 236, 36, C.teal)
    strip(bg, x, -97, 198, 15, C.ink)
    local fill = strip(bg, x, -97, 194, 10, workshop and C.teal or C.red)
    UI.Label(bg, workshop and "达到库存目标后停产 · 留种 " .. tuning.AUTOSUPPLY_SEED_RESERVE .. " 粒"
        or "石头 ×3  /  月亮玻璃 ×3  /  铥矿碎片 ×6", 22, 0, -157, 500, 32, C.muted)
    return function()
        local percent = math.min(100, inst._pal_progress:value())
        local text = inst._pal_panel_status:value()
        status:SetString((text ~= "" and text or "待机") .. (percent > 0 and "  " .. percent .. "%" or ""))
        local w = 194 * percent / 100
        if w > 0 then
            fill:SetSize(w, 10)
            fill:SetPosition(x + (w - 194) / 2, -97)
            fill:Show()
        else fill:Hide() end
    end
end

local function inventory(bg, inst, spec)
    local icon, x, y = spec.icon, 0, -152
    if icon == "cargo" then
        for _, dx in ipairs({ -147, 0, 147 }) do
            strip(bg, dx, 3, 114, 240, C.ink, .42)
            strip(bg, dx, 122, 116, 4, C.gold, .72)
        end
        x, y = -118, -162
    elseif icon == "feeder" then
        UI.Label(bg, "进食范围 · 8", 21, -90, -116, 194, 32, C.muted)
        x, y = 104, -116
    elseif icon == "supply" then
        UI.Image(bg, "supply", -159, 38, 98)
        UI.Label(bg, "本地仓储", 24, -159, -43, 158, 34, C.cream)
        UI.Label(bg, "物资与耗材", 20, -159, -78, 158, 32, C.muted)
        strip(bg, -80, -5, 2, 229, C.gold, .45)
    end
    local capacity = UI.Label(bg, "", 23, x, y, 205, 34, C.teal)
    return function(items)
        local used = 0
        for i = 1, #spec.slots do if items[i] ~= nil then used = used + 1 end end
        capacity:SetString(string.format("已用 %d / %d 格", used, #spec.slots))
    end
end

function M.Decorate(window, inst, doer, spec)
    -- The native window owns hit-testing, focus, slot order and animated transfers.
    local bg = window.bgimage
    bg:SetSize(spec.width, spec.height)
    local y = spec.height / 2 - 58
    local nickname = inst._pal_nickname ~= nil and inst._pal_nickname:value() or ""
    local title = nickname ~= "" and (nickname .. " · 驮包") or spec.title
    UI.Image(bg, "banner", 0, y, math.min(347, spec.width - 64), 63)
    UI.Image(bg, spec.icon, -112, y, 50)
    UI.Label(bg, title, 29, 24, y, 213, 45, C.gold)
    local paint
    if spec.icon == "nursery" then paint = nursery(bg, inst, spec)
    elseif spec.icon == "smelt" or spec.icon == "workshop" then paint = production(bg, inst, spec.icon == "workshop")
    else paint = inventory(bg, inst, spec) end
    local function refresh()
        if not inst:IsValid() or inst.replica.container == nil then return end
        paint(inst.replica.container:GetItems())
        if spec.icon == "nursery" and window.button ~= nil then
            if inst._pal_ready:value() then window.button:Enable() else window.button:Disable() end
        end
    end
    refresh()
    for _, event in ipairs({ "itemget", "itemlose", "refresh", "pal_station_dirty" }) do
        bg.inst:ListenForEvent(event, refresh, inst)
    end
end

return M
