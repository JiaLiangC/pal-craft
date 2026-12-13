local UI = require("palcraft/forgeui")
local species = require("palcraft/species")
local tuning = require("palcraft/tuning")
local network = require("palcraft/network")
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

local function nursery(bg, inst, spec, doer)
    local labels = {}
    for i, title in ipairs({ "亲代一", "亲代二", "培养料", "催化物", "后代球" }) do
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
    local status = UI.Label(bg, "", 19, 22, -67, 476, 34, C.cream)
    local inheritance = UI.Label(bg, "", 18, 22, -105, 476, 34, C.teal)
    local selectors = {}
    if network.CycleParent then
        for i = 1, 2 do
            local slot = i
            local button = bg:AddChild(require("widgets/imagebutton")(UI.atlas, UI.tex("banner")))
            button.scale_on_focus = false
            button:ForceImageSize(145, 40)
            button:SetPosition(i == 1 and -190 or 190, -163)
            button:SetFont(BODYTEXTFONT)
            button:SetTextSize(18)
            button:SetTextColour(C.cream)
            button:SetTextFocusColour(C.teal)
            button:SetText(i == 1 and "换亲代一词条" or "换亲代二词条")
            button:SetOnClick(function()
                if inst:IsValid() and inst.replica.container and not inst.replica.container:IsBusy() then
                    network.CycleParent(inst, slot)
                end
            end)
            selectors[i] = button
        end
    end
    return function(items)
        local a, b, child = sphere_kind(items[1]), sphere_kind(items[2]), sphere_kind(items[5])
        local advanced = items[3] ~= nil and items[3].prefab == "royal_jelly"
        local family = a ~= nil and a.family or b ~= nil and b.family or nil
        local catalyst = family == "bird" and "高脚鸟蛋" or family == "lavae" and "龙蝇蛋" or nil
        labels[1]:SetString(a and a.name or "未放入")
        labels[2]:SetString(b and b.name or "未放入")
        labels[3]:SetString(advanced and "蜂王浆" or "蜂蜜 ×3")
        local gem = items[4] ~= nil and items[4].prefab == "opalpreciousgem"
        labels[4]:SetString(gem and "彩虹宝石" or catalyst or "可留空")
        labels[5]:SetString(child and child.name or "待孵化")
        local owner = inst._pal_parent_owner and inst._pal_parent_owner:value() or ""
        local own = owner == "" or doer and doer.userid == owner
        local ready = inst._pal_ready:value() and own and not items[5]
        local variant = advanced and a and b and ((a.id == "firehound" and b.id == "icehound")
            or (a.id == "icehound" and b.id == "firehound"))
        local attempt = (inst._pal_misses:value() or 0) + 1
        local reason = inst._pal_nursery_hint and inst._pal_nursery_hint:value() or ""
        local line = "放入双亲球，再放蜂蜜 ×3 或蜂王浆 ×1"
        if items[5] then line = "孵化完成，请先领取后代球"
        elseif not own then line = "只有双亲的主人可以选词条和开始孵化。"
        elseif reason ~= "" then line = reason
        elseif ready and variant and gem then line = "消耗彩虹宝石 ×1 和蜂王浆 ×1 · 必得冰火猎犬"
        elseif ready and variant then
            line = attempt >= tuning.MUTATION_PITY and "3 天 · 本次保底 100% 冰火猎犬"
                or string.format("冰火 10%% · 第 %d/%d 胎 · 第 4 格加彩虹宝石必出", attempt, tuning.MUTATION_PITY)
        elseif ready then line = advanced and "高级 · 3 天 · 双亲各选一条" or "普通 · 1 天 · 选亲代一的词条"
        elseif a and b and items[3] then line = "检查双亲归属、培养料数量和蛋种" end
        status:SetColour(unpack(gem and C.gold or C.cream))
        status:SetString(line)
        local guaranteed = inst._pal_inheritance:value()
        inheritance:SetString(ready and guaranteed ~= "" and "确保继承：" .. guaranteed
            or "双亲同科、同主人 · 孵化期间锁定")
        local mask = inst._pal_trait_mask and inst._pal_trait_mask:value() or 0
        for slot, button in ipairs(selectors) do
            local can_choose = slot == 1 and mask % 2 == 1 or slot == 2 and mask >= 2
            local issue = not ready and line or slot == 2 and not advanced and "第 3 格换成蜂王浆 ×1，才能选亲代二的词条。"
                or not can_choose and "这位亲代没有其他词条可选。"
            UI.Available(button, not issue, issue or "切换必定继承的词条，不改变亲代。")
        end
        return ready, line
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
    if spec.icon == "nursery" then paint = nursery(bg, inst, spec, doer)
    elseif spec.icon == "smelt" or spec.icon == "workshop" then paint = production(bg, inst, spec.icon == "workshop")
    else paint = inventory(bg, inst, spec) end
    local function refresh()
        if not inst:IsValid() or inst.replica.container == nil then return end
        local items = inst.replica.container:GetItems()
        local enabled, tip = paint(items)
        if spec.icon == "nursery" and window.button ~= nil then
            local gem = items[4] and items[4].prefab == "opalpreciousgem"
            window.button:SetText(gem and "消耗宝石孵化" or "开始孵化")
            UI.Available(window.button, enabled, tip)
        elseif spec.icon == "cargo" and window.button ~= nil then
            UI.Available(window.button, next(items) ~= nil, next(items) and "把驮包物品移到背包，装不下的会保留。" or "驮包是空的。")
        end
    end
    refresh()
    if spec.icon == "nursery" or spec.icon == "cargo" then
        -- DST creates its native action button after bganim_visualfn.
        bg.inst:DoTaskInTime(0, refresh)
    end
    for _, event in ipairs({ "itemget", "itemlose", "refresh", "pal_station_dirty" }) do
        bg.inst:ListenForEvent(event, refresh, inst)
    end
end

return M
