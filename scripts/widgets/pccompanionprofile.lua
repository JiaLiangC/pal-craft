local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local Portrait = require("widgets/pcportrait")
local C = UI.colors
local roles = require("palcraft/career_data").RoleNames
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
    if changed then self.drawer, self.drawer_page, self.compare_index, self.show_locks = nil, 1, 1, false end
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
    UI.Card(parent, -205, 102, 185, 159, "specimen")
    UI.Image(parent,"journal_pedestal",-205,57,164,50)
    local face = parent:AddChild(Portrait(pal, 153, 153))
    face:SetPosition(-205, 110)
    local gear_id = idof(pal.gear)
    if S.Gear[gear_id] then UI.Image(face, "gear_" .. gear_id, 48, -40, 34) end
    UI.Label(parent, (pal.shiny and "★ " or "") .. (pal.name or S.Species[pal.species_id] or "伙伴") .. "  Lv." .. (pal.level or 1), 22, -16, 161, 166, 31, C.ink, { font = HEADERFONT, align = ANCHOR_LEFT })
    UI.Label(parent, (S.Species[pal.species_id] or "") .. " · " .. (S.Stages[pal.stage] or "一阶") .. " · " .. (S.Personalities[pal.nature] or pal.nature or "稳重"), 15, 176, 161, 217, 24, C.muted, { align = ANCHOR_RIGHT })
    local attribute = S.Attributes[pal.attribute] or ""
    UI.Card(parent, -205, 38, 162, 27, "dark")
    if attribute ~= "" and pal.attribute ~= "neutral" then UI.Image(parent, "attribute_" .. pal.attribute, -269, 38, 21) end
    UI.Label(parent, attribute .. " " .. (S.Attributes[pal.faction] or ""), 15, -197, 38, 118, 23, C.cream_light)
    local meters = { { "生命", pal.health or 0, pal.maxhealth or 100, C.red }, { "饱食", pal.hunger or 0, 100, C.food }, { "心情", pal.mood or 0, 100, C.teal } }
    for i, meter in ipairs(meters) do
        local y = 132 - (i - 1) * 22
        UI.Label(parent, meter[1], 16, -80, y, 46, 23)
        UI.Bar(parent, 56, y, 210, meter[2], meter[3], meter[4], 10)
        UI.Label(parent, math.ceil(meter[2]) .. "/" .. math.ceil(meter[3]), 16, 228, y, 106, 23, C.ink, { align = ANCHOR_RIGHT })
    end
    UI.Label(parent, "经验", 16, -80, 66, 46, 23)
    UI.Bar(parent, 56, 66, 210, pal.xp or 0, pal.xp_next or 1, C.gold, 10)
    UI.Label(parent, (pal.level or 1) >= 20 and "Lv.20 满级" or (pal.xp or 0) .. "/" .. (pal.xp_next or 0), 16, 228, 66, 106, 23, C.ink, { align = ANCHOR_RIGHT })
    local medals = pal.medals or {}
    for i = 1, math.min(4, #medals) do
        local id, x = idof(medals[i]), -74 + (i - 1) * 36
        local button = self:Button("", x, 38, 31, 28, function() self:OpenDrawer("medals") end, (S.Bosses[id] or {}).medal)
        UI.Image(button, "medal_" .. id, 0, 0, 28)
    end
    if #medals == 0 then
        UI.Label(parent, (roles[pal.role] or "伙伴").."  ·  亲密 "..math.floor(pal.bond or 0).."  ·  背包 "..(pal.pack or 0).." 格", 16, 71, 38, 400, 22, C.ink)
    end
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
            UI.Image(card, "skill_" .. id, -65, 19, 44)
            UI.Label(card, skill.name, 18, 22, 28, 135, 26)
            UI.Label(card, S.SkillKinds[skill.kind] .. (skill.cooldown > 0 and " · " .. skill.cooldown .. "秒" or " · 自动"), 15, 22, 5, 134, 21, C.green)
            UI.Label(card, skill.effect, 15, 0, -25, 175, 36, C.muted)
        else
            UI.Image(card, unlocked and "book" or "lock",0,14,42)
            UI.Label(card, unlocked and "点此学招 / 换招" or (slot == 2 and "Lv.5 解锁" or "Lv.12 解锁"), 17,0,-23,180,28,C.muted)
        end
    end
    local id = idof(pal.gear)
    local gear = id and S.Gear[id]
    local slot = self:Button("", 0, -177, 602, 40, function() self:OpenDrawer("gear") end, "在背包里携带装备后，点此更换。", false, "card")
    UI.Image(slot, gear and "gear_" .. id or "journal_slot", -268, 0, 35)
    UI.Label(slot, "携带装备 · " .. (gear and gear.name or "空格") .. (gear and " · " .. gear.effect or " · 点此换装"), 17, 7, 0, 528, 39)
end
function Profile:Growth()
    local pal, parent = self.pal, self.content
    local current = pal.stage == "ascended" and 3 or pal.stage == "evolved" and 2 or 1
    local choices = pal.evolution_choices or {}
    local target = choices[1]
    local names = {"基础形态", "进化形态", "裂隙升华"}
    for i, stage in ipairs({ "stage1", "evolved", "ascended" }) do
        local x = (i-2)*208
        local tile = UI.Card(parent, x, 52, 184, 176, current == i and "active" or "card")
        if i <= current then
            local portrait = tile:AddChild(Portrait({ species_id=pal.species_id, stage=stage,
                form=i>1 and pal.form or nil, shiny=pal.shiny, preview=true }, 122))
            portrait:SetPosition(0, 22)
        else
            UI.UnknownForm(tile,0,22,91)
        end
        UI.Label(tile, (i == current and "当前 · " or "") .. names[i], 17, 0, -51, 171, 23, C.ink)
        local desc = i==1 and (S.Species[pal.species_id] or pal.name)
            or i>current and (i==2 and "进化后解锁" or "升华后解锁")
            or i==2 and (#choices .. " 个进化分支") or "暗影 / 月亮"
        UI.Label(tile, desc, 15, 0, -73, 163, 21, C.muted)
        if i < 3 then UI.Image(parent, "journal_arrow", x+104, 52, 34,14) end
    end
    self:Button(pal.everstone and "外观锁定：开" or "外观锁定：关", -207, -60, 187, 36,
        function() self:Send("everstone", { enabled = not pal.everstone }) end, "只锁定幼崽或一阶外观")
    self:Button("查看进化分支", 0, -60, 187, 36, function() self:OpenDrawer("evolution") end, pal.evolve_reason, false, pal.can_evolve and "primary" or "secondary")
    self:Button("查看升华条件", 207, -60, 187, 36, function() self:OpenDrawer("ascension") end, pal.ascend_reason, false, pal.can_ascend and "primary" or "secondary")
    local reason = current==1 and (pal.evolve_reason or "可选择进化分支") or (pal.ascend_reason or "可选择升华阵营")
    UI.Label(parent, (pal.name or "伙伴").." Lv."..(pal.level or 1).."  ·  "..(roles[pal.role] or "伙伴").."  ·  "..reason, 18, 0, -105, 590, 44, C.ink)
    local abilities = pal.abilities or {}
    if #abilities < 2 then
        local x = #abilities == 1 and 153 or 0
        local hint = current == 1 and target and ("首个分支 · "..target.name.."\n"..target.cost_text) or "锁定外观不会降低能力"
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
    local peers = {}
    for _, candidate in ipairs(self.snapshot.pals or self.snapshot.entries or {}) do
        if pal.role and candidate.role == pal.role and candidate.id ~= pal.id and not candidate.downed then
            peers[#peers+1] = candidate
        end
    end
    self.compare_index = math.min(self.compare_index or 1, math.max(1,#peers))
    local other = peers[self.compare_index]
    local metrics = {{"maxhealth","生命"},{"attack","攻击"},{"work_percent","效率","%"},{"pack","背包","格"}}
    for i,p in ipairs({pal,other or {}}) do
        local x = i==1 and -153 or 153
        UI.Card(parent,x,61,294,151,"card")
        if p.id then
            local face = parent:AddChild(Portrait(p,110))
            face:SetPosition(x-74,65)
            UI.Label(parent,p.name or S.Species[p.species_id],19,x+56,92,154,28)
            UI.Label(parent,"Lv."..(p.level or 1),18,x+56,62,150,25,C.green)
            UI.Label(parent,roles[p.role] or "伙伴",17,x+56,30,153,26,C.muted)
        else
            UI.Image(parent,"journal_book",x,81,79)
            UI.Label(parent,"暂无同职伙伴",18,x,24,267,28,C.ink)
        end
    end
    for i,stat in ipairs(metrics) do
        local y = -34-(i-1)*28
        local first = math.floor(pal[stat[1]] or 0)
        local second = math.floor(other and other[stat[1]] or 0)
        local max = math.max(first,second,1)
        UI.Label(parent,stat[2],16,0,y,60,24)
        UI.Label(parent,first..(stat[3] or ""),16,-257,y,82,24,C.ink)
        UI.Bar(parent,-124,y,171,first,max,C.green,10)
        if other then
            UI.Label(parent,second..(stat[3] or ""),16,257,y,82,24,C.ink)
            UI.Bar(parent,124,y,171,second,max,C.gold,10)
        end
    end
    if not other then
        UI.Label(parent,"再派一位"..(roles[pal.role] or "同职").."伙伴到营地，\n就能比较工作和战斗能力。",16,159,-72,260,80,C.muted)
    end
    local mentor = pal.mentor or {}
    local two = mentor.can_share or #peers>1
    self:Button(mentor.available and "查看师徒教招" or "教招 · 需满级师傅与合适徒弟",two and -152 or 0,-166,two and 296 or 580,40,
        mentor.available and function() self:OpenDrawer("mentor") end or nil,mentor.reason)
    if mentor.can_share then
        self:Button(mentor.shared and "共享师傅：开" or "共享师傅：关",153,-166,284,40,
            function() self:Send("mentor_authorize", { shared = not mentor.shared }) end)
    end
    if #peers>1 then self:Button("切换 "..self.compare_index.."/"..#peers,209,3,128,28,
        function() self.compare_index=self.compare_index%#peers+1 self:Render() end) end
end

function Profile:Branches(root, choices, evolution)
    local pal=self.pal
    local pages=math.ceil(#choices/2)
    self.drawer_page=math.min(pages,self.drawer_page)
    local offset=2*(self.drawer_page-1)
    local count=math.min(2,#choices-offset)
    for i=1,count do
        local choice=choices[offset+i]
        local x=count==1 and 0 or (i==1 and -140 or 140)
        local tile=UI.Card(root,x,-19,count==1 and 548 or 272,232,"card")
        local form=choice.id
        if not evolution then
            form=pal.form
            for _,f in ipairs(require("palcraft/species").Get(pal.species_id).forms) do
                if f.faction==choice.id then form=f.id break end
            end
        end
        local shift=count==1 and 92 or 0
        if count==1 then
            local current=tile:AddChild(Portrait(pal,122))
            current:SetPosition(-136,8)
            UI.Image(tile,"journal_arrow",-44,9,48,18)
            UI.Label(tile,"当前形态",16,-136,-73,168,23,C.muted)
        end
        local learned = (self.snapshot.encyclopedia or {})[pal.species_id] or {}
        local unlocked = evolution and ((learned.forms or {})[choice.id] or
            ((pal.stage=="evolved" or pal.stage=="ascended") and pal.form==choice.id))
            or not evolution and pal.stage=="ascended" and pal.faction==choice.id
        if unlocked then
            UI.Image(tile,"journal_pedestal",shift,15,126,32)
            local portrait=tile:AddChild(Portrait({species_id=pal.species_id,stage="evolved",form=form,preview=true},104))
            portrait:SetPosition(shift,57)
        else
            UI.UnknownForm(tile,shift,57,77)
        end
        UI.Label(tile,choice.name,19,shift,-6,252,24,C.ink)
        local change=evolution and ((roles[pal.role] or "当前").." > "..(choice.role or "进化")) or "切换阵营"
        UI.Label(tile,change,15,shift,-32,245,23,C.green)
        UI.Label(tile,choice.cost_text or "无需材料",15,shift,-57,251,26,C.ink)
        if choice.reason then
            UI.Label(tile,choice.reason,15,shift,-88,246,40,C.red)
        else
            UI.Button(tile,"确认变身",shift,-88,171,35,function()
                self:Send(evolution and "evolve" or "ascend",evolution and {branch=choice.id,catalyst_guid=choice.catalyst_guid}
                    or {faction=choice.id,catalyst_guid=choice.catalyst_guid})
                self:Render()
            end,false,nil,"primary")
        end
    end
    if pages>1 then
        for _,d in ipairs({-1,1}) do
            UI.Button(root,d==-1 and "上一页" or "下一页",d*219,-157,99,30,function()
                self.drawer_page=(self.drawer_page-1+d)%pages+1 self:Render()
            end)
        end
    end
    UI.Label(root,"完成变身后解锁对应立绘",15,0,-158,314,23,C.muted)
end
function Profile:Drawer()
    local pal, kind = self.pal, self.drawer
    local root = self.content:AddChild(Widget("ProfileDrawer"))
    UI.Frame(root, 0, -6, 616, 384)
    local titles = { skills = "替换这一招 · 已学技能与兼容技能书", gear = "换装 · 只列已有实体装备", medals = "一路同行的参战勋章", evolution = "催化进化预览", ascension = "老伙伴裂隙升华", mentor = "共享师傅教招" }
    UI.Image(root,"journal_knot",-250,141,58)
    UI.Label(root, titles[kind], 20, -20, 141, 396, 30)
    UI.Button(root, "返回", 237, 141, 83, 32, function() self:Back() end)
    UI.Label(root,(pal.name or "伙伴").."  Lv."..(pal.level or 1),16,0,105,450,23,C.muted)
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
        local worn=idof(pal.gear)
        local info=S.Gear[worn]
        UI.Card(root,-176,-10,221,200,"specimen")
        UI.Image(root,"journal_pedestal",-176,-52,180,54)
        local portrait=root:AddChild(Portrait(pal,150))
        portrait:SetPosition(-176,13)
        UI.Image(root,info and "gear_"..worn or "journal_slot",-101,-47,55)
        UI.Label(root,info and info.name or "未携带装备",16,-176,-86,187,26,C.ink)
        for _, entry in ipairs(pal.gear_choices or self.snapshot.gear_items or {}) do
            local gear = S.Gear[entry.id]
            if gear and entry.guid and (entry.count or 1) > 0 then
                rows[#rows + 1] = { caption = gear.name .. " · " .. (entry.location or "背包") .. " · " .. gear.effect, icon="gear_"..entry.id, tip = entry.reason,
                    action = function() self:Send("gear_equip", { item_guid = entry.guid, gear_id = entry.id }) end }
            end
        end
        if idof(pal.gear) then rows[#rows + 1] = { caption = "卸下当前装备并退回背包", action = function() self:Send("gear_unequip") end } end
        UI.Button(root, self.show_locks and "收起进度锁" or "查看四阶装备与前置 Boss", 0, -151, 392, 36, function() self.show_locks = not self.show_locks self:Render() end)
        if self.show_locks then
            rows = {}
            for _, id in ipairs(S.GearOrder) do
                local gear = S.Gear[id]
                rows[#rows + 1] = { caption = "第" .. gear.tier .. "阶 · " .. gear.name .. " · " .. (gear.boss and S.Bosses[gear.boss].name or "原版科学制作"), icon="gear_"..id, tip = "在原版制作栏制作后，已有装备才会出现在换装抽屉。" }
            end
        end
        if #rows==0 then
            UI.Image(root,"journal_slot",110,40,82)
            UI.Label(root,"背包里没有可穿戴装备",19,110,-24,328,30,C.ink)
            UI.Label(root,"在制作栏打造装备并放进背包。\n查看下方图鉴，了解解锁条件。",16,110,-69,324,59,C.muted)
            return
        end
    elseif kind == "medals" then
        for _, value in ipairs(pal.medals or {}) do
            local id = idof(value)
            local boss = S.Bosses[id]
            if boss then rows[#rows + 1] = { caption = "「" .. boss.medal .. "」 · 与你共同击退" .. boss.name } end
        end
    elseif kind == "evolution" or kind == "ascension" then
        local choices = kind == "evolution" and pal.evolution_choices or pal.ascension_choices
        if choices and #choices>0 then self:Branches(root,choices,kind=="evolution") return end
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
            local action = not row.tip and row.action and function() row.action() self:Render() end or nil
            if kind=="gear" then
                local y=57-(i-1)*57
                local button=UI.Button(root,"",110,y,335,52,action,false,row.tip,"card")
                UI.Image(button,row.icon or "journal_slot",-140,0,42)
                UI.Label(button,row.caption,15,20,0,279,45,C.ink,{align=ANCHOR_LEFT})
            else
                UI.Button(root, row.caption, 0, 57 - (i - 1) * 57, 554, 49, action, false, row.tip)
            end
        end
    end
    if #rows == 0 then
        local empty = {
            skills={"book","还没有其他兼容招式","把适合这位伙伴的技能书放进背包再来。"},
            medals={"shadow_medal","还没有参战勋章","带上这位伙伴共同击败首领。"},
            mentor={"book","还没有合适的师徒","安排同营地的满级师傅和同工种徒弟。"},
            evolution={"lock","还没有进化方案","请先将伙伴从收藏箱中放出，再查看成长条件。"},
            ascension={"lock","还没有升华方案","先放出伙伴并完成基础进化。"},
        }
        local info = empty[kind]
        UI.Image(root, info[1], 0, 31, 97)
        UI.Label(root, info[2], 21, 0, -41, 544, 31, C.ink)
        UI.Label(root, info[3], 17, 0, -83, 535, 47, C.muted)
    end
    if pages > 1 then
        UI.Button(root, "<", -94, -108, 58, 27, function() self.drawer_page = (self.drawer_page - 2) % pages + 1 self:Render() end)
        UI.Label(root, self.drawer_page .. "/" .. pages, 16, 0, -108, 100, 26)
        UI.Button(root, ">", 94, -108, 58, 27, function() self.drawer_page = self.drawer_page % pages + 1 self:Render() end)
    end
end
function Profile:Render()
    local focus, focused = TheFrontEnd:GetFocusWidget()
    for i, button in ipairs(self.focus_buttons or {}) do if button == focus then focused = i end end
    self.focus_buttons = {}
    self.content:KillAllChildren()
    if self.drawer and not self.pal.downed then self:Drawer() return end
    if self.pal.downed then self:Header() self:Revival() return end
    if self.tab == 1 then self:Header() end
    for i, name in ipairs(tabs) do self:Button(name, -203 + (i - 1) * 203, self.tab == 1 and -33 or 166, 195, 30, function() self.tab = i self.drawer = nil self:Render() end, nil, i == self.tab, "tab") end
    if self.tab == 1 then self:Skills() elseif self.tab == 2 then self:Growth() else self:Mentor() end
    if focused and not self.drawer and self.focus_buttons[focused] then self.focus_buttons[focused]:SetFocus() end
end
return Profile
