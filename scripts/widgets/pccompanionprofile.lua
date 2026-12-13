local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Button = require("widgets/imagebutton")
local Portrait = require("widgets/pcportrait")
local UI = require("palcraft/forgeui")
local profile = require("palcraft/pccompanionprofile")
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local roles = require("palcraft/career_data")
local bond = require("palcraft/bond_data")
local network = require("palcraft/network")
local C = UI.colors
local tabs = { "概况", "工种", "词条", "维护", "履历", "装备", "成长", "铭印" }
local ranks = { "新手", "熟手", "老手", "老师傅" }

local function button(parent, caption, x, y, width, callback)
    local control = parent:AddChild(Button(UI.atlas, UI.tex("banner")))
    control.scale_on_focus = false
    control:ForceImageSize(width, 39)
    control:SetPosition(x, y)
    control:SetFont(BODYTEXTFONT)
    control:SetTextSize(19)
    control:SetText(caption)
    control:SetTextColour(C.cream)
    control:SetTextFocusColour(C.teal)
    control:SetOnClick(callback)
    return control
end

local function strip(parent, x, y, width, height, color)
    local image = parent:AddChild(Image("images/global.xml", "square.tex"))
    image:SetClickable(false)
    image:SetPosition(x, y)
    image:SetTint(unpack(color))
    image:SetSize(width, height)
    return image
end

local function meter(parent, icon, caption, x, y, width, color)
    UI.Image(parent, icon, x, y, 29)
    UI.Label(parent, caption, 18, x + 42, y, 52, 27, C.cream)
    strip(parent, x + 77 + width / 2, y, width + 4, 14, C.muted)
    strip(parent, x + 77 + width / 2, y, width, 11, C.ink)
    local fill = strip(parent, x + 77, y, 1, 10, color)
    local value = UI.Label(parent, "", 18, x + width + 134, y, 103, 26, C.cream)
    return function(number, total, label)
        local filled = math.max(0, math.min(1, number / math.max(1, total))) * width
        if filled <= 0 then fill:Hide() else
            fill:SetPosition(x + 77 + filled / 2, y)
            fill:SetSize(filled, 10)
            fill:Show()
        end
        value:SetString(label or (math.ceil(number) .. " / " .. total))
    end
end

local function line(parent, x, y, width, size, color, height)
    local label = UI.Label(parent, "", size or 18, x + width / 2, y, width, height or 28, color)
    label:SetHAlign(ANCHOR_LEFT)
    if height ~= nil then label:EnableWordWrap(true) end
    return label
end

local function overview(parent)
    local hp = meter(parent, "heart", "生命", -249, 111, 331, C.red)
    local food = meter(parent, "ration", "饱食", -249, 71, 331, C.gold)
    local sanity = meter(parent, "brain", "理智", -249, 31, 331, C.teal)
    strip(parent, 0, -1, 510, 1, C.muted)
    local status = line(parent, -258, -29, 520, 20, C.gold)
    local station = line(parent, -258, -63, 520)
    local diet = line(parent, -258, -96, 520)
    local mood = line(parent, -258, -129, 520)
    local warning = line(parent, -258, -163, 520, 17, C.teal)
    return function(pal)
        hp(pal.health, pal.maxhealth)
        food(pal.hunger, 100)
        sanity(pal.sanity, 100)
        status:SetString(pal.status)
        station:SetString(pal.station .. "   /   " .. (pal.shift == "night" and "夜班" or "白班") .. "   /   住所：" .. pal.home)
        diet:SetString(pal.diet .. "   /   最爱：" .. pal.favorite .. "   /   搭档：" .. pal.buddy)
        mood:SetString(pal.personality .. "   /   满意度 " .. pal.satisfaction .. " · " .. pal.mood)
        local risk = pal.shadow_risk or pal.labor >= 2
        warning:SetColour(unpack(risk and C.red or C.teal))
        warning:SetString(pal.shadow_risk and "过劳高风险，停止 996 并安排休养"
            or (pal.labor >= 2 and "长期缺供罢工，请补给并安排休养"
            or (pal.grief > 0 and "哀伤剩余 " .. pal.grief .. " 天"
            or ("今日工作 " .. pal.work .. " 天    通勤 " .. pal.commute .. " 天    休息 " .. pal.rest .. " 天"))))
    end
end

local function specialty(parent, data)
    local rows = {}
    for _, id in ipairs(roles.Roles) do
        if data.skills[id] ~= nil then
            local y = 118 - #rows * 78
            rows[#rows + 1] = { id = id, title = line(parent, -260, y, 528, 18, C.gold),
                gauge = meter(parent, id, "进阶", -248, y - 30, 330, C.teal) }
        end
    end
    strip(parent, 0, -21, 512, 1, C.muted)
    local habitat = line(parent, -258, -45, 525, 17, C.muted)
    local strength = line(parent, -258, -76, 525, 17, C.cream)
    local weakness = line(parent, -258, -107, 525, 17, C.cream)
    local adventure = line(parent, -258, -151, 525, 17, C.teal, 54)
    return function(pal)
        for _, row in ipairs(rows) do
            local days = (pal.skill_days or {})[row.id] or 0
            local rank, progress, nextday = profile.Proficiency(days)
            local job = row.id == data.primary and "主职" or "副职"
            row.title:SetString(job .. " · " .. roles.RoleNames[row.id] .. "  Lv." .. data.skills[row.id]
                .. "      " .. ranks[rank + 1] .. string.format("   /   累计 %.2f 天", days))
            row.gauge(progress, 1, nextday and string.format("差 %.2f 天", nextday - days) or "已精通")
        end
        habitat:SetString("环境 " .. pal.habitat_efficiency .. "%     补给与需求 " .. pal.supply_efficiency .. "%"
            .. (pal.has_haul and ("     搬运上限 " .. pal.carry .. " 件") or ""))
        strength:SetString("长处   " .. pal.strength)
        weakness:SetString("短处   " .. pal.weakness)
        adventure:SetString("本领   " .. pal.adventure)
    end
end

local function genetics(parent)
    local slots = {}
    for i = 1, 4 do
        local y = 112 - (i - 1) * 78
        local icon = UI.Image(parent, "slot_iron", -234, y - 11, 52)
        local emblem = UI.Image(parent, "star", -234, y - 11, 31)
        local name = line(parent, -191, y + 4, 292, 20)
        local state = UI.Label(parent, "", 17, 183, y + 4, 155, 28, C.teal)
        local detail = line(parent, -191, y - 31, 458, 16, C.muted, 43)
        if i < 4 then strip(parent, 0, y - 58, 517, 1, { .49, .39, .23, .6 }) end
        slots[i] = function(id, condition)
            local trait = traits.Pool[id]
            local color = trait and ({ gold = C.gold, red = C.red, white = C.cream })[trait.color] or C.muted
            icon:SetTint(unpack(color))
            name:SetColour(unpack(color))
            if trait == nil then
                emblem:Hide()
                name:SetString("空词条槽")
                state:SetString("")
                detail:SetString("")
                return
            end
            emblem:Show()
            emblem:SetTint(unpack(color))
            name:SetString(({ gold = "金", white = "白", red = "红" })[trait.color] .. "  /  " .. trait.name)
            state:SetString(condition or "")
            detail:SetString(trait.description)
        end
    end
    return function(pal)
        for i, update in ipairs(slots) do update(pal.traits[i], pal.trait_states[i]) end
    end
end

local function ledger(parent)
    local fields = {}
    for i, field in ipairs({ "后勤", "许可", "维护", "负荷", "缺供", "过劳", "当餐" }) do
        local y = 117 - 43 * (i - 1)
        UI.Label(parent, field, 18, -220, y, 78, 28, C.gold)
        fields[i] = line(parent, -160, y, 422, 17, C.cream, 41)
    end
    return function(pal)
        fields[1]:SetString(pal.points .. " 点    /    耗粮倍率 " .. pal.food_rate .. "    /    正常收放免费")
        fields[2]:SetString(pal.license)
        fields[3]:SetString(pal.maintenance)
        fields[4]:SetString(pal.interval > 0 and ("已累计 " .. pal.wear .. " 天，基准周期 " .. pal.interval .. " 天") or "无额外工具维护周期")
        fields[5]:SetString(pal.shortage .. " 天，补给和休养可改善")
        fields[6]:SetString(pal.overwork .. " 天" .. (pal.shadow_risk and " · 高风险，请安排休养" or ""))
        fields[6]:SetColour(unpack(pal.shadow_risk and C.red or C.cream))
        fields[7]:SetString(pal.liked_meal and "最爱食物加成中" or "未获得最爱食物加成")
    end
end

local function journal(parent)
    local summary = line(parent, -259, 122, 525, 18, C.gold)
    local totals = line(parent, -259, 89, 525, 17, C.muted)
    strip(parent, 0, 64, 518, 1, C.muted)
    local log = {}
    for i = 1, 8 do log[i] = line(parent, -259, 44 - (i - 1) * 30, 526, 17) end
    return function(pal)
        summary:SetString("档案始于第 " .. pal.day .. " 天    /    战斗 " .. pal.battles .. " 次    /    获救 " .. pal.rescues .. " 次")
        totals:SetString("累计产物 " .. pal.production .. " 件    /    累计送货 " .. pal.transported .. " 件")
        for i, label in ipairs(log) do label:SetString(pal.journal[#pal.journal - i + 1] or "") end
    end
end

local function equipment(parent)
    local xp = meter(parent, "star", "成长", -249, 111, 331, C.gold)
    local trust = meter(parent, "heart", "信赖", -249, 77, 331, C.teal)
    local summary = line(parent, -258, 42, 520, 16, C.muted)
    local current, rows = nil, {}
    for i, id in ipairs(bond.Ordered) do
        local def, y = bond.Gear[id], 3 - 52 * (i - 1)
        UI.Image(parent, "slot_iron", -235, y, 47)
        UI.Image(parent, id:sub(4), -235, y, 40)
        local title = line(parent, -198, y + 11, 341, 18, C.gold)
        line(parent, -198, y - 11, 341, 15, C.muted):SetString(def.effect)
        local action = button(parent, "装备", 206, y, 103, function()
            local saved = current.bond
            if saved == nil or ThePlayer == nil or ThePlayer.userid ~= current.owner then return end
            local equipped = saved[def.slot]
            if network.Send and (equipped == nil or equipped == id) then
                network.Send(current.base_id, equipped and "unequip" or "equip", current.id, id)
            end
        end)
        rows[i] = function(saved)
            local equipped = saved[def.slot]
            local own = current.bond ~= nil and ThePlayer ~= nil and current.owner == ThePlayer.userid
            local label = def.slot == "tool" and "工具" or "饰品"
            title:SetString(label .. "  /  " .. def.name .. (equipped == id and "   已装备" or ""))
            title:SetColour(unpack(equipped == id and C.teal or C.cream))
            local inventory = own and ThePlayer.replica and ThePlayer.replica.inventory
            local reason
            if not current.bond then reason = "伙伴档案不可用，暂不能更换装备。"
            elseif not own then reason = "请让伙伴主人更换装备。"
            elseif current.at_camp == false then reason = "伙伴在营地外，回营后才能更换装备。"
            elseif equipped and equipped ~= id then reason = "请先卸下" .. bond.Gear[equipped].name .. "，腾出" .. label .. "槽。"
            elseif not equipped and inventory and not inventory:Has(id, 1) then
                reason = "背包里缺少" .. def.name .. " ×1，请先制作并随身携带。"
            end
            action:SetText(not own and "仅主人" or (equipped == id and "卸下" or (equipped and "已占用" or "装备")))
            UI.Available(action, not reason, reason or (equipped and "取回装备，背包满时落在脚下。" or def.effect))
        end
    end
    return function(pal)
        current = pal
        local saved = pal.bond or bond.Clean()
        local level = bond.Level(saved.xp)
        local progress = saved.xp >= bond.MAX_XP and 100 or math.floor(saved.xp % bond.LEVEL_XP)
        xp(progress, 100, "Lv." .. level .. "  " .. progress .. "%")
        trust(math.floor(saved.trust), 100)
        summary:SetString(string.format("等级作业加成 +%d%%    /    信赖减轻劳作理智损耗 %.1f%%",
            2 * (level - 1), saved.trust * .1))
        for _, update in ipairs(rows) do update(saved) end
    end
end

local function growth(parent, def)
    local xp = meter(parent, "star", "经验", -249, 110, 331, C.gold)
    local marks, choices, current = {}, {}
    local perks = {
        { level = 3, text = "吃到最爱的食物时，额外恢复 3 点生命" },
        { level = 5, text = "移动速度提高 " .. (def.id == "crow" and 15 or 5) .. "%" },
        { level = 7, text = def.skills.haul and ("单趟载量 " .. def.ecology.carry .. " → " .. bond.Capacity(def, 7) .. " 件")
            or "喜爱餐的额外治疗从 3 点提高到 8 点" },
    }
    for i, perk in ipairs(perks) do
        marks[i] = line(parent, -258, 100 - i * 33, 524, 18)
        marks[i]:SetString("Lv." .. perk.level .. "     " .. perk.text)
    end
    strip(parent, 0, -24, 512, 1, C.muted)
    local prompt = line(parent, -258, -49, 520, 17, C.gold)
    for i, option in ipairs(bond.Choices(def)) do
        local id, x = option, (i - 2) * 179
        local spec = bond.Specialties[id]
        local action = button(parent, spec.name, x, -96, 165, function()
            if network.Send and current and current.bond and ThePlayer and ThePlayer.userid == current.owner
                and bond.Level(current.bond.xp) >= 10 then
                network.Send(current.base_id, "specialize", current.id, id)
            end
        end)
        local detail = id == "freight" and ("单趟载量 " .. bond.Capacity(def, 10, id) .. " 件") or spec.detail
        UI.Label(parent, detail, 16, x, -144, 178, 36, C.muted)
        choices[i] = { id = id, action = action }
    end
    return function(pal)
        current = pal
        local saved = pal.bond or bond.Clean()
        local level = bond.Level(saved.xp)
        local owner = pal.bond ~= nil and ThePlayer ~= nil and pal.owner == ThePlayer.userid
        xp(saved.xp, bond.MAX_XP, math.floor(saved.xp) .. "/" .. bond.MAX_XP)
        for i, perk in ipairs(perks) do
            marks[i]:SetColour(unpack(level >= perk.level and C.teal or C.muted))
        end
        local sources = def.skills.guard and "值勤、战斗和随行" or "工作和随行"
        prompt:SetString(level < 10 and (sources .. "可积累经验，距满级选专长还差 " .. math.ceil(bond.MAX_XP - saved.xp) .. " 点")
            or not owner and "只有主人能更改专长" or "满级专长 · 三选一，可随时改选")
        for _, row in ipairs(choices) do
            local selected = saved.specialty == row.id
            row.action:SetText((selected and "已选 · " or "") .. bond.Specialties[row.id].name)
            row.action:SetTextColour(selected and C.teal or C.cream)
            local reason = not owner and "只有主人能选专长。"
                or level < 10 and ("达到 Lv.10 才能选专长，还差 " .. math.ceil(bond.MAX_XP - saved.xp) .. " 点经验。")
                or selected and "已启用。选择其他专长即可更换。"
            UI.Available(row.action, not reason, reason or bond.Specialties[row.id].detail)
        end
    end
end

local function imprints(parent, def)
    local marks = require("palcraft/imprints")
    local current, rows, confirmation = nil, {}, nil
    line(parent, -254, 116, 513, 16, C.muted):SetString("铭印随伙伴永久保留，不占装备槽。打造可用随身与营地材料。")
    for i, id in ipairs(marks.Order) do
        local spec, y = marks.Specs[id], 78 - (i - 1) * 139
        UI.Image(parent, spec.icon, -235, y, 36)
        local title = line(parent, -208, y, 352, 17, C.gold)
        local nextEffect = line(parent, -251, y - 31, 520, 16, C.teal)
        local prices = line(parent, -251, y - 60, 520, 15, C.cream, 34)
        local note = line(parent, -251, y - 93, 520, 15, C.muted, 35)
        local action
        action = button(parent, "打造", 203, y, 111, function()
            if not current.bond or not current.id or not ThePlayer or current.owner ~= ThePlayer.userid then return end
            local token = id .. ((current.bond[id] or 0) + 1)
            local key = current.id .. token
            if confirmation ~= key then
                confirmation = key
                for _, update in ipairs(rows) do update(current) end
            elseif network.Send then
                confirmation = nil
                network.Send(current.base_id, "imprint", current.id, token)
            end
        end)
        rows[i] = function(pal)
            local saved = pal.bond or bond.Clean()
            local rank = saved[id] or 0
            local nextRank = rank + 1
            local level = marks.Tiers[nextRank]
            local quote = pal.mark_quotes and pal.mark_quotes[id]
            local suitable = marks.Eligible(def, id)
            local active = id == "ward" and pal.readiness and (pal.readiness.bonus or 1) > 1
                or id == "craft" and (saved.charge or 0) > 0
            local benefit = marks.Effect(id, rank)
            if rank > 0 and not active then
                benefit = id == "ward" and "战力 +15%，减伤 5%" or "等待补充，保持基础效率"
            end
            title:SetString(spec.name .. "  " .. rank .. "/3  ·  " .. benefit)
            local reason
            if not suitable then
                reason = id == "ward" and "需要守卫适应性，猎犬和蜘蛛战士可以学习。" or "适用于搬运、采集、冶炼等计时工作。"
            elseif not level then reason = "已经升到最高阶。"
            elseif not pal.id or not pal.bond then reason = "伙伴档案未就绪，请重新打开手册。"
            elseif not ThePlayer or pal.owner ~= ThePlayer.userid then reason = "只有伙伴主人能打造。"
            elseif pal.at_camp == false then reason = "请等伙伴回营后再打造。"
            elseif bond.Level(saved.xp) < level then reason = "还需成长至 " .. level .. " 级。"
            elseif not quote then reason = "请在自己的监工台附近查看所需材料。"
            elseif not quote.ready then reason = "材料不足\n" .. quote.text .. "\n放入允许取用的仓库或随身携带。" end
            local confirm = not reason and confirmation == pal.id .. id .. nextRank
            action:SetText(not suitable and "不适用" or not level and "已满阶" or confirm and "确认消耗" or rank == 0 and "打造" or "升阶")
            UI.Available(action, not reason, reason or "确认后按所列数量消耗材料，不能拆解。")
            nextEffect:SetString(not suitable and reason or level and ("下阶 · Lv." .. level .. "   " .. marks.Effect(id, nextRank))
                or ("满阶 · " .. marks.Effect(id, rank)))
            local material = quote and quote.text:gsub("\n", "    ") or ""
            prices:SetString(material ~= "" and material or (suitable and reason or ""))
            if not suitable then note:SetString("")
            elseif id == "ward" then
                note:SetString("沿用战备，不重复扣料。战备不足仍有 15% 战力与 5% 减伤；战力总上限 2.65 倍。")
            else
                note:SetString("余量 " .. math.ceil((saved.charge or 0)*100) .. "% · 每工作日木头 2、石头 1、燧石 1。回营工作时从授权仓补充。")
            end
        end
    end
    return function(pal)
        if current and current.id ~= pal.id then confirmation = nil end
        current = pal
        for _, update in ipairs(rows) do update(pal) end
    end
end

local pages = { overview, specialty, genetics, ledger, journal, equipment, growth, imprints }
local Profile = Class(Widget, function(self, pal)
    Widget._ctor(self, "PalCompanionProfile")
    UI.Image(self, "leather", -298, 0, 288, 425)
    UI.Image(self, "gear", -298, 36, 210):SetTint(.68, .53, .35, .28)
    self.name_label = UI.Label(self, "", 28, -298, 177, 269, 36, C.gold)
    self.species = UI.Label(self, "", 18, -298, 144, 268, 28, C.cream)
    self.viewport = self:AddChild(Widget("PortraitRoot"))
    self.viewport:SetPosition(-298, 35)
    self.tool = UI.Image(self, "slot_iron", -391, -58, 43)
    self.charm = UI.Image(self, "slot_iron", -205, -58, 43)
    self.title = UI.Label(self, "", 19, -298, -101, 268, 31, C.teal)
    self.mode = UI.Label(self, "", 16, -298, -131, 264, 27, C.cream)
    button(self, "<", -384, -171, 48, function() self.portrait:Rotate(-1) end)
    button(self, "切换动作", -298, -171, 116, function()
        self.pose = self.pose % 3 + 1
        self.portrait:Play(({ self.data.idle, self.data.walk, self.data.attack })[self.pose])
    end)
    button(self, ">", -212, -171, 48, function() self.portrait:Rotate(1) end)
    UI.Image(self, "panel", 147, 0, 586, 425)
    self.page = self:AddChild(Widget("PalDetails"))
    self.page:SetPosition(147, 0)
    self.tabs = {}
    for i, caption in ipairs(tabs) do
        self.tabs[i] = button(self, caption, 147 + (i - 4.5) * 68, 161, 65, function() self:Select(i) end)
    end
    self:SetPal(pal)
end)

function Profile:Select(tab)
    if self.tab == tab and self.update ~= nil then return end
    self.tab = tab
    self.page:KillAllChildren()
    for i, control in ipairs(self.tabs) do
        control:SetTextColour(i == tab and C.teal or C.cream)
        control.image:SetTint(1, 1, 1, i == tab and 1 or .52)
    end
    self.update = pages[tab](self.page, self.data)
    self.update(self.pal)
end

function Profile:SetPal(pal)
    self.pal = pal
    local data = species.Get(pal.species_id)
    local saved = pal.bond or bond.Clean()
    self.name_label:SetString(pal.name .. "   Lv." .. bond.Level(saved.xp))
    for _, slot in ipairs({ "tool", "charm" }) do
        local id = saved[slot]
        local image = self[slot]
        if id ~= nil and bond.Gear[id] ~= nil then
            if image._gear ~= id then
                image:SetTexture(UI.atlas, UI.tex(id:sub(4)))
                image:SetSize(43, 43)
                image._gear = id
            end
            image:Show()
        else image:Hide() end
    end
    self.species:SetString(pal.species .. " · " .. pal.personality)
    self.title:SetString(pal.title)
    self.mode:SetString((pal.following and "随行冒险" or pal.station) .. "   /   信赖 " .. math.floor(saved.trust))
    if data ~= self.data then
        self.data, self.pose, self.update = data, 1, nil
        if self.portrait == nil then self.portrait = self.viewport:AddChild(Portrait(data, 215, 180))
        else self.portrait:SetSpecies(data) end
    end
    if self.update ~= nil then self.update(pal) else self:Select(self.tab or 1) end
end

return Profile
