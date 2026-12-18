local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local Portrait = require("widgets/pcportrait")
local C = UI.colors
local tabs = { "技能与装备", "进化与特性", "对比与带徒" }
local function idof(value) return type(value) == "table" and value.id or value end
local Profile = Class(Widget, function(self, pal, submit)
    Widget._ctor(self, "PalCompanionProfile")
    self.submit = submit or function(action, args)
        local teacher = args and args.teacher_id
        if args then args.teacher_id = nil end
        require("palcraft/network").Request(action, { pal_id = teacher or self.pal.id }, args)
    end
    self.tab, self.drawer_page = 1, 1
    self.content = self:AddChild(Widget("ProfileCard"))
    self:SetPal(pal)
end)
function Profile:Send(action, args)
    self.submit(action, args or {})
    self.drawer = nil
end
function Profile:Button(caption, x, y, w, h, action, tip, selected, style)
    local button = UI.Button(self.content, caption, x, y, w, h, action, selected, tip, style)
    self.focus_buttons[#self.focus_buttons + 1] = button
    return button
end
function Profile:SetPal(pal, snapshot)
    local changed = not self.pal or self.pal.id ~= pal.id
    self.pal, self.snapshot = pal, snapshot or self.snapshot or {}
    if changed then self.drawer, self.drawer_page = nil, 1 end
    self:Render()
end
function Profile:OpenDrawer(kind, slot)
    local focus = TheFrontEnd:GetFocusWidget()
    for i, button in ipairs(self.focus_buttons) do if button == focus then self.return_focus = i end end
    self.drawer, self.slot, self.drawer_page = kind, slot, 1
    self:Render()
end
function Profile:Back()
    if self.drawer then
        self.drawer = nil
        self:Render()
        local button = self.focus_buttons[self.return_focus or 1]
        if button then button:SetFocus() end
        return true
    end
    return false
end
function Profile:Header()
    local pal, parent = self.pal, self.content
    UI.Card(parent, 0, 102, 604, 166, "card")
    UI.Card(parent, -224, 102, 143, 154, "specimen")
    local face = parent:AddChild(Portrait(pal, 124, 124))
    face:SetPosition(-225, 119)
    local gear_id = idof(pal.gear)
    if S.Gear[gear_id] then UI.Image(face, "gear_" .. gear_id, 48, -40, 34) end
    UI.Label(parent, (pal.shiny and "★ " or "") .. (pal.name or S.Species[pal.species_id] or "伙伴") .. "  Lv." .. (pal.level or 1), 22, -37, 161, 199, 31, C.ink, { font = HEADERFONT, align = ANCHOR_LEFT })
    UI.Label(parent, (S.Species[pal.species_id] or "") .. " · " .. (S.Stages[pal.stage] or "一阶") .. " · " .. (S.Personalities[pal.nature] or pal.nature or "稳重"), 15, 176, 161, 217, 24, C.muted, { align = ANCHOR_RIGHT })
    local attribute = S.Attributes[pal.attribute] or ""
    if attribute ~= "" and pal.attribute ~= "neutral" then UI.Image(parent, "attribute_" .. pal.attribute, -280, 39, 26) end
    UI.Label(parent, attribute .. " " .. (S.Attributes[pal.faction] or ""), 15, -211, 39, 108, 23, C.teal)
    local meters = { { "生命", pal.health or 0, pal.maxhealth or 100, C.red }, { "饱食", pal.hunger or 0, 100, C.food }, { "心情", pal.mood or 0, 100, C.teal } }
    for i, meter in ipairs(meters) do
        local y = 132 - (i - 1) * 22
        UI.Label(parent, meter[1], 16, -117, y, 46, 23)
        UI.Bar(parent, 40, y, 244, meter[2], meter[3], meter[4], 10)
        UI.Label(parent, math.ceil(meter[2]) .. "/" .. math.ceil(meter[3]), 16, 228, y, 106, 23, C.ink, { align = ANCHOR_RIGHT })
    end
    UI.Label(parent, "经验", 16, -117, 66, 46, 23)
    UI.Bar(parent, 40, 66, 244, pal.xp or 0, pal.xp_next or 1, C.gold, 10)
    UI.Label(parent, (pal.level or 1) >= 20 and "Lv.20 满级" or (pal.xp or 0) .. "/" .. (pal.xp_next or 0), 16, 228, 66, 106, 23, C.ink, { align = ANCHOR_RIGHT })
    local medals = pal.medals or {}
    for i = 1, math.min(4, #medals) do
        local id, x = idof(medals[i]), -94 + (i - 1) * 36
        local button = self:Button("", x, 38, 31, 28, function() self:OpenDrawer("medals") end, (S.Bosses[id] or {}).medal)
        UI.Image(button, "medal_" .. id, 0, 0, 28)
    end
    if #medals == 0 then UI.Label(parent, "与伙伴一起讨伐首领，获得参战勋章", 15, 71, 38, 400, 22, C.muted) end
    if #medals > 4 then self:Button("全部 " .. #medals, 164, 38, 130, 25, function() self:OpenDrawer("medals") end) end
    local recovery = pal.revival or {}
    local revival_label = recovery.state == "ready" and "领回原球" or recovery.state == "healing" and "复活中" or "开始复活"
    local shortcuts = pal.downed and { { revival_label, "revive" } } or { { "派工", "work" }, { pal.following and "待命" or "跟随", pal.following and "stay" or "follow" }, { "喂食", "feed" }, { "驮包", "bag" } }
    for i, action in ipairs(shortcuts) do
        local usable = not self.snapshot.entries or pal.active
        if pal.downed then usable = recovery.state == "lost" or recovery.state == "ready" and recovery.can_claim end
        self:Button(action[1], -226 + (i - 1) * 151, 0, 142, 32, usable and function() self:Send(action[2]) end or nil,
            not usable and "先从收藏箱取出这位伙伴。" or nil, false, i == 1 and "primary" or "secondary")
    end
end
function Profile:Revival()
    local recovery = self.pal.revival
    local state = recovery.state == "lost" and "等待支付材料" or recovery.state == "healing" and "正在恢复" or "可领回原球"
    UI.Label(self.content, "倒下伙伴 · " .. state, 25, 0, -66, 570, 40, C.red)
    UI.Label(self.content, "复活材料：" .. recovery.cost_text, 21, 0, -109, 570, 36)
    UI.Label(self.content, "倒计时 " .. math.ceil(recovery.remaining) .. " 秒 · 完整保留成长与勋章", 18, 0, -151, 570, 36, C.teal)
    UI.Label(self.content, recovery.claim_reason, 16, 0, -186, 570, 36, C.muted)
end
function Profile:Skills()
    local pal, parent = self.pal, self.content
    for slot = 1, 3 do
        local index, x = slot, -203 + (slot - 1) * 203
        local id = idof((pal.skills or {})[slot])
        local skill = id and S.Skills[id]
        local unlocked = slot == 1 or slot == 2 and (pal.level or 1) >= 5 or (pal.level or 1) >= 12
        local card = self:Button("", x, -101, 195, 98, unlocked and function() self:OpenDrawer("skills", index) end or nil,
            unlocked and "点技能卡直接换招" or "Lv.5 / Lv.12 解锁技能位", false, "card")
        if skill then
            UI.Rect(card, 0, 44, 172, 4, ({ life=C.green, active=C.red, aura=C.teal })[skill.kind] or C.gold)
            UI.Image(card, "skill_" .. id, -65, 21, 34)
            UI.Label(card, skill.name, 18, 22, 24, 135, 28)
            UI.Label(card, S.SkillKinds[skill.kind] .. (skill.cooldown > 0 and " · " .. skill.cooldown .. "秒" or " · 自动"), 15, 0, -1, 179, 21, C.teal)
            UI.Label(card, skill.effect, 15, 0, -25, 175, 36, C.muted)
        else UI.Label(card, unlocked and "点此学招 / 换招" or (slot == 2 and "Lv.5 解锁" or "Lv.12 解锁"), 17, 0, 0, 180, 40, C.muted) end
    end
    local id = idof(pal.gear)
    local gear = id and S.Gear[id]
    local slot = self:Button("", 0, -177, 602, 40, function() self:OpenDrawer("gear") end, "仅列背包与授权仓库里已有的装备")
    UI.Image(slot, gear and "gear_" .. id or "slot_iron", -268, 0, 35)
    UI.Label(slot, "携带装备 · " .. (gear and gear.name or "空格") .. (gear and " · " .. gear.effect or " · 点此换装"), 17, 7, 0, 528, 39)
end
function Profile:Growth()
    local pal, parent = self.pal, self.content
    local current = pal.stage == "ascended" and 3 or pal.stage == "evolved" and 2 or 1
    for i, stage in ipairs({ "stage1", "evolved", "ascended" }) do
        local x = (i-2) * 207
        local tile = UI.Card(parent, x, -77, 181, 50, current == i and "active" or "specimen")
        local previewShiny = pal.shiny == true or (i == 3 and current ~= 3)
        local portrait = tile:AddChild(Portrait({ species_id = pal.species_id, stage = stage,
            form = i > 1 and pal.form or nil, shiny = previewShiny, preview = true }, 46))
        portrait:SetPosition(-56, 0)
        UI.Label(tile, ({ "基础形态", "进化形态", "裂隙 / 闪光" })[i], 16, 23, 0, 106, 26)
        if i < 3 then UI.Label(parent, "→", 22, x+104, -78, 25, 32, C.gold) end
    end
    self:Button(pal.everstone and "不变之石：开" or "不变之石：关", -201, -120, 192, 29, function() self:Send("everstone", { enabled = not pal.everstone }) end, "只锁定幼崽或一阶外观")
    self:Button("催化进化", 0, -120, 192, 29, pal.can_evolve and function() self:OpenDrawer("evolution") end or nil, pal.evolve_reason, false, "primary")
    self:Button("裂隙升华", 201, -120, 192, 29, pal.can_ascend and function() self:OpenDrawer("ascension") end or nil, pal.ascend_reason)
    local abilities = pal.abilities or {}
    if #abilities < 2 then
        local x = #abilities == 1 and 153 or 0
        local hint = current == 3 and "已完成裂隙升华" or current == 2 and (pal.ascend_reason or "选择裂隙升华查看材料") or (pal.evolve_reason or "选择催化进化查看分支")
        UI.Card(parent, x, -166, #abilities == 1 and 297 or 602, 54, "inset")
        UI.Label(parent, hint, 16, x, -166, #abilities == 1 and 272 or 560, 46, C.ink)
    end
    for i = 1, math.min(2, #abilities) do
        local id, x = idof(abilities[i]), i == 1 and -153 or 153
        local trait = S.Traits[id]
        if trait then
            UI.Card(parent, x, -166, 297, 54)
            UI.Rect(parent, x-142, -166, 4, 44, C[trait.quality] or C.blue)
            UI.Image(parent, "trait_" .. id, x - 117, -155, 26)
            UI.Image(parent, "quality_" .. trait.quality, x + 124, -155, 21)
            UI.Label(parent, trait.name, 16, x, -155, 192, 22)
            UI.Label(parent, trait.effect, 15, x, -178, 282, 22, C.muted)
        end
    end
end
function Profile:Mentor()
    local parent, pal = self.content, self.pal
    local peers = pal.comparisons or {}
    local other = peers[self.compare_index or 1]
    for i, entry in ipairs({ pal, other or {} }) do
        local x = i == 1 and -152 or 152
        UI.Card(parent, x, -100, 294, 97)
        UI.Label(parent, entry.name or "同职伙伴尚未到场", 19, x, -67, 278, 27)
        UI.Label(parent, "Lv." .. (entry.level or 1) .. " · " .. (entry.role_text or "同职对比"), 16, x, -93, 275, 25, C.muted)
        UI.Label(parent, entry.comparison_text or "按生活与战斗定位比较", 15, x, -120, 273, 32, C.teal)
    end
    if #peers > 1 then self:Button("换一位对比", 157, -166, 285, 31, function() self.compare_index = (self.compare_index or 1) % #peers + 1 self:Render() end) end
    local mentor = pal.mentor or {}
    self:Button("Lv.20 共享师傅教招", -150, -166, 294, 31, mentor.available and function() self:OpenDrawer("mentor") end or nil, mentor.reason or "Lv.20 师傅在营地教招，支持成员共享。")
    UI.Bar(parent, -150, -194, 280, mentor.progress or 0, mentor.total or 1, C.teal)
    if mentor.can_share then self:Button(mentor.shared and "共享师傅：开" or "共享师傅：关", 155, -195, 280, 27,
        function() self:Send("mentor_authorize", { shared = not mentor.shared }) end) end
end
function Profile:Drawer()
    local pal, kind = self.pal, self.drawer
    local root = self.content:AddChild(Widget("ProfileDrawer"))
    UI.Frame(root, 0, -68, 616, 276)
    local titles = { skills = "替换这一招 · 已学技能与兼容技能书", gear = "换装 · 只列已有实体装备", medals = "一路同行的参战勋章", evolution = "催化进化预览", ascension = "老伙伴裂隙升华", mentor = "共享师傅教招" }
    UI.Label(root, titles[kind], 20, -35, 45, 509, 30)
    UI.Button(root, "返回", 254, 45, 77, 28, function() self:Back() end)
    local rows = {}
    if kind == "skills" then
        local choices = pal.skill_choices or pal.learned_skills or {}
        for _, entry in ipairs(choices) do
            local id = idof(entry)
            if S.Skills[id] then rows[#rows + 1] = { caption = S.Skills[id].name .. " · " .. S.Skills[id].effect,
                tip = type(entry) == "table" and entry.reason, action = function()
                    self:Send("skill_replace", { slot = self.slot, skill_id = id, book_guid = type(entry) == "table" and entry.book_guid or nil })
                end } end
        end
    elseif kind == "gear" then
        for _, entry in ipairs(pal.gear_choices or self.snapshot.gear_items or {}) do
            local gear = S.Gear[entry.id]
            if gear and entry.guid and (entry.count or 1) > 0 then
                rows[#rows + 1] = { caption = gear.name .. " · " .. (entry.location or "背包") .. " · " .. gear.effect, tip = entry.reason,
                    action = function() self:Send("gear_equip", { item_guid = entry.guid, gear_id = entry.id }) end }
            end
        end
        if idof(pal.gear) then rows[#rows + 1] = { caption = "卸下当前装备并退回背包", action = function() self:Send("gear_unequip") end } end
        UI.Button(root, self.show_locks and "收起进度锁" or "查看四阶装备与前置 Boss", 0, -185, 562, 28, function() self.show_locks = not self.show_locks self:Render() end)
        if self.show_locks then
            rows = {}
            for _, id in ipairs(S.GearOrder) do
                local gear = S.Gear[id]
                rows[#rows + 1] = { caption = "第" .. gear.tier .. "阶 · " .. gear.name .. " · " .. (gear.boss and S.Bosses[gear.boss].name or "原版科学制作"), tip = "在原版制作栏制作后，已有装备才会出现在换装抽屉。" }
            end
        end
    elseif kind == "medals" then
        for _, value in ipairs(pal.medals or {}) do
            local id = idof(value)
            local boss = S.Bosses[id]
            if boss then rows[#rows + 1] = { caption = "「" .. boss.medal .. "」 · 与你共同击退" .. boss.name } end
        end
    elseif kind == "evolution" or kind == "ascension" then
        UI.Label(root, (S.Stages[pal.stage] or "一阶") .. "  >  " .. (kind == "evolution" and "正式进化" or "暗影 / 月亮"), 17, 0, -157, 570, 31, C.teal)
        local choices = kind == "evolution" and pal.evolution_choices or pal.ascension_choices
        for _, choice in ipairs(choices or {}) do
            rows[#rows + 1] = { caption = (choice.name or "形态") .. " · " .. (choice.cost_text or "催化物") .. " · 确认变身", tip = choice.reason,
                action = function() self:Send(kind == "evolution" and "evolve" or "ascend", kind == "evolution" and { branch = choice.id, catalyst_guid = choice.catalyst_guid } or { faction = choice.id, catalyst_guid = choice.catalyst_guid }) end }
        end
    elseif kind == "mentor" then
        for _, choice in ipairs((pal.mentor or {}).choices or {}) do
            local skill = S.Skills[choice.skill_id]
            if skill then rows[#rows + 1] = { caption = choice.teacher_name .. " → " .. choice.pupil_name .. "「" .. skill.name .. "」 " .. choice.progress .. "/3", tip = choice.reason,
                action = function() self:Send("mentor_share", { teacher_id = choice.teacher_id, pupil_id = choice.pupil_id, skill_id = choice.skill_id, shared = true }) end } end
        end
    end
    local pages = math.max(1, math.ceil(#rows / 3))
    self.drawer_page = math.max(1, math.min(self.drawer_page, pages))
    for i = 1, 3 do
        local row = rows[(self.drawer_page - 1) * 3 + i]
        if row then
            UI.Button(root, row.caption, 0, -11 - (i - 1) * 48, 566, 42, not row.tip and row.action and function() row.action() self:Render() end or nil, false, row.tip)
        end
    end
    if #rows == 0 then UI.Label(root, "暂时没有可用选项。", 20, 0, -62, 560, 40, C.muted) end
    if pages > 1 then
        UI.Button(root, "<", -218, -152, 58, 27, function() self.drawer_page = (self.drawer_page - 2) % pages + 1 self:Render() end)
        UI.Label(root, self.drawer_page .. "/" .. pages, 16, 0, -152, 100, 26)
        UI.Button(root, ">", 218, -152, 58, 27, function() self.drawer_page = self.drawer_page % pages + 1 self:Render() end)
    end
end
function Profile:Render()
    local focus, focused = TheFrontEnd:GetFocusWidget()
    for i, button in ipairs(self.focus_buttons or {}) do if button == focus then focused = i end end
    self.focus_buttons = {}
    self.content:KillAllChildren()
    self:Header()
    if self.pal.downed then self:Revival() return end
    for i, name in ipairs(tabs) do self:Button(name, -203 + (i - 1) * 203, -33, 195, 27, function() self.tab = i self.drawer = nil self:Render() end, nil, i == self.tab, "tab") end
    if self.tab == 1 then self:Skills() elseif self.tab == 2 then self:Growth() else self:Mentor() end
    if self.drawer then self:Drawer() end
    if focused and not self.drawer and self.focus_buttons[focused] then self.focus_buttons[focused]:SetFocus() end
end
return Profile
