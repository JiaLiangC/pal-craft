local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local S = require("palcraft/strings")
local Portrait = require("widgets/pcportrait")
local LivePet = require("widgets/pc_live_pet")
local C = UI.colors
local roles = require("palcraft/career_data").RoleNames
local tabs = { "技能与装备", "进化与特性", "对比与带徒" }
local function idof(value) return type(value) == "table" and value.id or value end
local seen_growth, seen_world = {}, nil
local stage_rank = { cub = 0, stage1 = 1, morphed = 2, evolved = 3, ascended = 4 }
local function growthState(pal)
    local ids, count = {}, 0
    for _, entry in ipairs(pal.learned_skills or pal.skill_choices or pal.skills or {}) do
        -- Inventory books are choices, not skills this companion has learned.
        local id = idof(entry)
        if id and not (type(entry) == "table" and entry.book_guid) and not ids[id] then
            ids[id], count = true, count+1
        end
    end
    for _, entry in ipairs(pal.skills or {}) do
        local id = idof(entry)
        if id and not ids[id] then ids[id], count = true, count+1 end
    end
    return { level = tonumber(pal.level) or 1, stage = pal.stage or "stage1", form = pal.form or "", skill_count = count,
        skills_known = pal.learned_skills ~= nil or pal.active ~= false and (pal.skill_choices ~= nil or pal.skills ~= nil) }
end
local Profile = Class(Widget, function(self, pal, submit)
    Widget._ctor(self, "PalCompanionProfile")
    self.submit = submit or function(action, args)
        local teacher = args and args.teacher_id
        if args then args.teacher_id = nil end
        return require("palcraft/network").Request(action, { pal_id = teacher or self.pal.id }, args)
    end
    self.tab, self.drawer_page = 1, 1
    self.content = self:AddChild(Widget("ProfileCard"))
    self.focus_forward = function() return self.preferred_focus end
    self:SetPal(pal)
end)
function Profile:Send(action, args)
    local ok = self.submit(action, args or {})
    if ok == false then UI.PlayUI("deny") end
    self.drawer = nil
    return ok
end
function Profile:Button(caption, x, y, w, h, action, tip, selected, style)
    return self:ChildButton(self.content, caption, x, y, w, h, action, selected, tip, style)
end
function Profile:ChildButton(parent, caption, x, y, w, h, action, selected, tip, style)
    local button = UI.Button(parent, caption, x, y, w, h, action, selected, tip, style)
    button:SetOnGainFocus(function() self.preferred_focus = button end)
    self.focus_buttons[#self.focus_buttons + 1] = button
    return button
end
function Profile:SetPal(pal, snapshot)
    local changed = not self.pal or self.pal.id ~= pal.id
    if seen_world ~= TheWorld then seen_growth, seen_world = {}, TheWorld end
    local state = growthState(pal)
    local previous = pal.id and pal.id ~= "" and seen_growth[pal.id]
    local celebration
    if previous then
        local rank, oldrank = stage_rank[state.stage] or 1, stage_rank[previous.stage] or 1
        local evolved = rank > oldrank or rank >= oldrank and state.level >= previous.level
            and rank >= 3 and state.form ~= "" and state.form ~= previous.form
        if not changed and self:IsVisible() and not pal.downed then
            if evolved or state.level > previous.level then celebration = "evolve"
            elseif state.skills_known and previous.skills_known and state.skill_count > previous.skill_count then celebration = "unlock" end
        end
        -- Keep high-water marks so a stale/partial snapshot cannot replay growth.
        state.level = math.max(state.level, previous.level)
        state.skill_count = math.max(state.skill_count, previous.skill_count)
        state.skills_known = state.skills_known or previous.skills_known
        if rank < oldrank or rank == oldrank and ((tonumber(pal.level) or 1) < previous.level or state.form == "") then
            state.stage, state.form = previous.stage, previous.form
        end
    end
    if pal.id and pal.id ~= "" then seen_growth[pal.id] = state end
    if self.drawer == "skills" and self.pal and (self.pal.preset ~= pal.preset or pal.defending or pal.edit_blocked) then self.drawer = nil end
    self.pal, self.snapshot = pal, snapshot or self.snapshot or {}
    if changed then self.drawer, self.drawer_page, self.compare_index, self.show_locks, self.preview_index = nil, 1, 1, false, 0 end
    self:Render()
    if celebration then
        local face = self.live_preview
        if not face then
            face = self.content:AddChild(LivePet(pal, 140, 126))
            face:SetPosition(220, 60)
            self.celebration_preview = face
        end
        face:Celebrate(celebration, self.celebration_preview and function()
            if self.celebration_preview == face then self.celebration_preview = nil face:Kill() end
        end or nil)
    end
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
        if button then self.preferred_focus = button button:SetFocus() end
        return true
    end
    return false
end
function Profile:Header()
    local pal, parent = self.pal, self.content
    local header = UI.Card(parent, 0, 102, 604, 166, "card")
    UI.CornerFlourishes(header, 604, 166)
    local face = parent:AddChild(LivePet(pal, 185, 159))
    face:SetPosition(-205, 102)
    self.live_preview = face
    face.preview_index = self.preview_index or 0
    local demo = self:Button("演示动作", -205, 102+face.demo_y, 132, 27, face:CanPreview() and function()
        face:PreviewNext()
        self.preview_index = face.preview_index
    end or nil, face:CanPreview() and "依次演示招式、工作、行走与施法，结束后静止待机" or "当前使用静态画像")
    demo.pc_silent_click = true
    local gear_id = idof(pal.gear)
    if S.Gear[gear_id] then UI.Image(face, "gear_" .. gear_id, 65, -18, 30) end
    UI.Crest(parent, pal, -112, 161, 27)
    UI.Label(parent, (pal.shiny and "★ " or "") .. (pal.name or S.Species[pal.species_id] or "伙伴") .. "  Lv." .. (pal.level or 1), 22, 4, 161, 190, 37, C.ink, { font = HEADERFONT, align = ANCHOR_LEFT })
    UI.Label(parent, (S.Species[pal.species_id] or "") .. " · " .. (S.Stages[pal.stage] or "一阶") .. " · " .. (S.Personalities[pal.nature] or pal.nature or "稳重"), 18, 195, 161, 190, 30, C.muted, { align = ANCHOR_RIGHT })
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
    local talent = require("palcraft/talents").Get(pal.species_id) or pal.talent
    local aptitude = pal.aptitude
    if talent then
        local badge = self:Button("", -207, -63, 186, 26, function() self:OpenDrawer("talent") end, talent.description)
        badge.pc_label.pc_truncate = false
        UI.Style(badge, "天赋 · " .. talent.name, false)
    end
    if aptitude then
        UI.Label(parent, string.format("生产 %d  战斗 %d  辅助 %d", aptitude.production, aptitude.combat, aptitude.support),
            16, 7, -63, 224, 26, C.ink)
    end
    local camp = pal.preset ~= "adventure"
    local editable = not pal.defending and not pal.edit_blocked and pal.active ~= false and pal.owned ~= false
    local blocked = pal.edit_blocked or pal.defending and "临时防卫结束后自动恢复原预设" or pal.owned == false and "只有主人能换招。"
        or not editable and "先从收藏箱取出这位伙伴。" or nil
    self:Button(pal.defending and ((camp and "营地" or "冒险") .. " · 临时防卫") or (camp and "营地 · 切到冒险" or "冒险 · 切到营地"),
        212, -63, 177, 26, editable and function()
            self:Send("skill_preset", { preset = camp and "adventure" or "camp" })
        end or nil, blocked or "只切换生效技能。两套预设共享已学技能和冷却，不改变岗位。", true)
    local slots = require("palcraft/pal_skills").SlotCount(pal)
    for slot = 1, 3 do
        local index, x = slot, -203 + (slot - 1) * 203
        local id = idof((pal.skills or {})[slot])
        local skill = id and S.Skills[id]
        local unlocked = slot <= slots
        local lock = slot == 2 and "Lv.5 蜕变解锁" or "Lv.12 后正式进化解锁"
        local can_edit = editable and unlocked and slot <= #(pal.skills or {}) + 1
        local tip = blocked or not unlocked and lock or not can_edit and "请先补齐前面的空位" or "点技能卡直接换招"
        local card = self:Button("", x, -122, 195, 84, can_edit and function() self:OpenDrawer("skills", index) end or nil,
            tip, false, "card")
        if skill then
            UI.Image(card, "skill_" .. id, -65, 22, 32)
            UI.Label(card, skill.name, 18, 22, 25, 135, 26, C.ink, { truncate = false })
            UI.Label(card, S.SkillKinds[skill.kind] .. (skill.cooldown > 0 and " · " .. skill.cooldown .. "秒" or " · 自动"), 16, 22, 7, 134, 24, C.green, { truncate = false })
            UI.Label(card, skill.effect, 16, 0, -21, 185, 40, C.muted, { wrap = true, truncate = false })
        else
            UI.Image(card, unlocked and "book" or "lock",0,11,35)
            UI.Label(card, unlocked and "缺兼容技能 · 点此学招" or lock, 16,0,-19,184,32,C.muted, { wrap = true, truncate = false })
        end
    end
    local id = idof(pal.gear)
    local gear = id and S.Gear[id]
    local slot = self:Button("", 0, -182, 602, 30, function() self:OpenDrawer("gear") end,
        pal.edit_blocked or "从背包或本人授权仓选择已有装备。", false, "card")
    UI.Image(slot, gear and "gear_" .. id or "journal_slot", -268, 0, 28)
    local detail = pal.edit_blocked or gear and gear.effect or (pal.active == false and "先取出伙伴再换装" or "点此换装")
    UI.Label(slot, "携带装备 · " .. (gear and gear.name or "空格") .. " · " .. detail, 16, 7, 0, 528, 28)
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
            self:ChildButton(tile,"确认变身",shift,-88,171,35,function()
                self:Send(evolution and "evolve" or "ascend",evolution and {branch=choice.id,catalyst_guid=choice.catalyst_guid}
                    or {faction=choice.id,catalyst_guid=choice.catalyst_guid})
                self:Render()
            end,false,nil,"primary")
        end
    end
    if pages>1 then
        for _,d in ipairs({-1,1}) do
            self:ChildButton(root,d==-1 and "上一页" or "下一页",d*219,-157,99,30,function()
                self.drawer_page=(self.drawer_page-1+d)%pages+1 self:Render()
            end,false,nil,"tab")
        end
    end
    UI.Label(root,"完成变身后解锁对应立绘",15,0,-158,314,23,C.muted)
end
local function folioPage(profile, root, count, perPage)
    local pages = math.max(1, math.ceil(count / perPage))
    profile.drawer_page = math.max(1, math.min(profile.drawer_page, pages))
    if pages > 1 then
        for _, direction in ipairs({-1, 1}) do
            profile:ChildButton(root, direction == -1 and "<" or ">", direction*222, -152, 61, 30, function()
                profile.drawer_page = (profile.drawer_page - 1 + direction) % pages + 1
                profile:Render()
            end, false, nil, "tab")
        end
    end
    return (profile.drawer_page - 1) * perPage, pages > 1 and "   "..profile.drawer_page.."/"..pages or ""
end

function Profile:SkillDrawer(root)
    local pal, slot = self.pal, self.slot or 1
    local preset = pal.preset == "adventure" and "冒险" or "营地"
    local current = idof((pal.skills or {})[slot])
    local active = S.Skills[current]
    UI.Card(root,-183,-21,192,218,"specimen")
    UI.Label(root,preset.." · 第 "..slot.." 槽",17,-183,66,180,27,C.wood)
    UI.Image(root,active and "skill_"..current or "book",-183,12,76)
    UI.Label(root,active and active.name or "未装备",19,-183,-45,172,28)
    UI.Label(root,active and active.effect or "选一招加入当前预设",15,-183,-89,163,61,C.muted)
    local used, choices, locked = {}, {}, {}
    for i, id in ipairs(pal.skills or {}) do used[idof(id)] = i end
    for _, entry in ipairs(pal.skill_choices or pal.learned_skills or {}) do
        local id = idof(entry)
        if S.Skills[id] and id ~= current then
            local book = type(entry) == "table" and entry.book_guid or nil
            local reason = type(entry) == "table" and entry.reason or nil
            if used[id] then reason = "已在第 "..used[id].." 槽" end
            local list = reason and locked or choices
            list[#list+1] = { id=id, reason=reason, book=book }
        end
    end
    local hasChoice = #choices > 0
    for _, row in ipairs(locked) do choices[#choices+1] = row end
    local first, page = folioPage(self, root, #choices, 3)
    for i=1, math.min(3,#choices-first) do
        local row = choices[first+i]
        local skill = S.Skills[row.id]
        local action = not row.reason and function()
            self:Send("skill_replace", { slot=slot, skill_id=row.id, preset=pal.preset, book_guid=row.book })
            self:Render()
        end or nil
        local button = self:ChildButton(root,"",102,54-(i-1)*74,353,68,action,false,row.reason or skill.effect,"card")
        UI.Image(button,"skill_"..row.id,-143,0,48)
        UI.Label(button,skill.name,17,-39,14,142,25,C.ink,{align=ANCHOR_LEFT})
        local note = row.reason or (row.book and "消耗 1 本" or "已学 · 可换")
        UI.Label(button,note,15,96,14,142,24,row.reason and C.muted or row.book and C.red or C.green,{align=ANCHOR_RIGHT})
        UI.Label(button,skill.effect,15,26,-13,276,33,C.ink,{align=ANCHOR_LEFT})
    end
    if #choices == 0 then
        UI.Image(root,"journal_book",102,24,99)
        UI.Label(root,"还没有替换招式",19,102,-54,322,32,C.ink)
        UI.Label(root,"携带兼容技能书，或跟同职师傅学习。",16,102,-91,336,44,C.muted)
    elseif #choices < 3 then
        UI.Label(root,hasChoice and "选中即可替换，原招式仍然保留。" or "带上兼容技能书，或请同职师傅教招。",
            16,102,#choices == 1 and -48 or -94,343,49,C.muted)
    end
    local hint = pal.species_id=="butterfly" and "花艺预设 · 两组共用冷却"
        or "直伤技轮转 · 间隔 6 秒 · 换组不刷新"
    UI.Label(root,hint..page,16,0,-152,377,29,C.wood)
end

function Profile:MedalWall(root, rows)
    local first, page = folioPage(self, root, #rows, 6)
    local n = math.min(6,#rows-first)
    for i=1,n do
        local row = rows[first+i]
        local last = i>3
        local cols = last and n-3 or math.min(3,n)
        local x = ((i-1)%3-(cols-1)/2)*184
        local y = n<=3 and -17 or last and -72 or 35
        local big = n<=3
        UI.Card(root,x,y,176,big and 176 or 100,"specimen")
        UI.Image(root,"medal_"..row.id,x,y+(big and 23 or 17),big and 100 or 60)
        UI.Label(root,row.boss.medal,17,x,y-(big and 45 or 29),166,25)
        if big then UI.Label(root,row.boss.name,15,x,y-68,161,23,C.muted) end
    end
    UI.Label(root,"共同参战 · 已获 "..#rows.." 枚"..page,17,0,-152,378,28,C.wood)
end

function Profile:Drawer()
    local pal, kind = self.pal, self.drawer
    local root = self.content:AddChild(Widget("ProfileDrawer"))
    UI.Frame(root, 0, -6, 616, 384)
    local titles = { skills = "替换这一招 · 已学技能与兼容技能书", talent = "物种天赋与工作适性", gear = "换装 · 只列已有实体装备", medals = "一路同行的参战勋章", evolution = "催化进化预览", ascension = "老伙伴裂隙升华", mentor = "共享师傅教招" }
    UI.Image(root,"journal_knot",-250,141,58)
    UI.Label(root, titles[kind], 20, -20, 141, 396, 30)
    self:ChildButton(root, "返回", 237, 141, 83, 32, function() self:Back() end, false, nil, "tab")
    UI.Label(root,(pal.name or "伙伴").."  Lv."..(pal.level or 1),16,0,105,450,23,C.muted)
    local rows = {}
    if kind == "talent" then
        local talent = require("palcraft/talents").Get(pal.species_id) or pal.talent
        local def = require("palcraft/species").Get(pal.species_id)
        local jobs = {}
        for role, rank in pairs(def and def.work_roles or {}) do
            if role ~= "guard" then jobs[#jobs + 1] = (roles[role] or role) .. string.rep("★", rank) end
        end
        table.sort(jobs)
        UI.Card(root,-174,5,203,171,"specimen")
        UI.Image(root,"journal_pedestal",-173,-36,167,48)
        local face=root:AddChild(Portrait(pal,141))
        face:SetPosition(-173,20)
        UI.Card(root,-173,-58,176,30,"dark")
        UI.Label(root,talent.name,18,-173,-58,162,25,C.cream_light)
        local a=pal.aptitude
        if a then
            for i,stat in ipairs({{"生产",a.production,C.green},{"战斗",a.combat,C.red},{"辅助",a.support,C.gold}}) do
                local y=68-33*(i-1)
                UI.Label(root,stat[1],17,-29,y,50,25,C.ink)
                UI.Bar(root,111,y,198,stat[2],200,stat[3],12)
                UI.Label(root,stat[2],17,247,y,58,26,C.ink)
            end
        end
        UI.Label(root,"主业 · "..talent.primary,17,109,-30,327,25,C.ink)
        UI.Label(root,"副业 · "..talent.secondary,16,109,-57,330,26,C.muted)
        UI.Label(root,talent.description,16,0,-100,556,40,C.ink)
        UI.Card(root,0,-143,551,39,"inset")
        UI.Label(root,pal.garden_names and "花谱 · "..pal.garden_names
            or #jobs>0 and table.concat(jobs,"   ") or "擅长战斗与护主",16,0,-143,528,32,C.ink)
        return
    elseif kind == "skills" then
        self:SkillDrawer(root)
        return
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
                rows[#rows + 1] = { caption = gear.name .. " · " .. (entry.location or "背包") .. " · " .. gear.effect, icon="gear_"..entry.id, tip = pal.edit_blocked or entry.reason,
                    action = function() self:Send("gear_equip", { item_guid = entry.guid, gear_id = entry.id, box_id = entry.box_id }) end }
            end
        end
        if idof(pal.gear) then rows[#rows + 1] = { caption = "卸下当前装备并退回背包",
            tip = pal.edit_blocked or pal.active == false and "先取出伙伴再换装" or nil, action = function() self:Send("gear_unequip") end } end
        self:ChildButton(root, self.show_locks and "收起进度锁" or "查看四阶装备与前置 Boss", 0, -151, 392, 36, function() self.show_locks = not self.show_locks self:Render() end)
        if self.show_locks then
            rows = {}
            for _, id in ipairs(S.GearOrder) do
                local gear = S.Gear[id]
                rows[#rows + 1] = { caption = "第" .. gear.tier .. "阶 · " .. gear.name .. " · " .. (gear.boss and S.Bosses[gear.boss].name or "原版科学制作"), icon="gear_"..id, tip = "在原版制作栏制作后，已有装备才会出现在换装抽屉。" }
            end
        end
        if #rows==0 then
            UI.Image(root,"journal_slot",110,40,82)
            UI.Label(root,"还没有可换的装备",19,110,-24,328,30,C.ink)
            UI.Label(root,"把装备放入背包或本人授权仓。\n查看下方图鉴，了解解锁条件。",16,110,-69,324,59,C.muted)
            return
        end
    elseif kind == "medals" then
        for _, value in ipairs(pal.medals or {}) do
            local id = idof(value)
            local boss = S.Bosses[id]
            if boss then rows[#rows + 1] = { id=id, boss=boss } end
        end
        if #rows > 0 then self:MedalWall(root, rows) return end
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
                local button=self:ChildButton(root,"",110,y,335,52,action,false,row.tip,"card")
                UI.Image(button,row.icon or "journal_slot",-140,0,42)
                UI.Label(button,row.caption,15,20,0,279,45,C.ink,{align=ANCHOR_LEFT})
            else
                self:ChildButton(root, row.caption, 0, 57 - (i - 1) * 57, 554, 49, action, false, row.tip)
            end
        end
    end
    if #rows == 0 then
        local empty = {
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
        self:ChildButton(root, "<", -94, -108, 58, 27, function() self.drawer_page = (self.drawer_page - 2) % pages + 1 self:Render() end, false, nil, "tab")
        UI.Label(root, self.drawer_page .. "/" .. pages, 16, 0, -108, 100, 26)
        self:ChildButton(root, ">", 94, -108, 58, 27, function() self.drawer_page = self.drawer_page % pages + 1 self:Render() end, false, nil, "tab")
    end
end
function Profile:ViewKey()
    return table.concat({ tostring(self.pal.id), self.tab, self.drawer or "", self.drawer_page,
        self.compare_index or 1, self.slot or 0, tostring(self.show_locks) }, ":")
end
function Profile:Render()
    local focus, focused = TheFrontEnd:GetFocusWidget()
    local focused_tab = focus and focus.pc_profile_tab
    for i, button in ipairs(self.focus_buttons or {}) do if button == focus then focused = i end end
    local render_key = self:ViewKey()
    local switched = self.render_key and self.render_key ~= render_key
    local in_flight = self.content.pc_content_active
    Motion.Cancel(self.content)
    self.focus_buttons, self.preferred_focus = {}, nil
    if self.live_preview then self.live_preview:StopPreview() self.live_preview = nil end
    self.celebration_preview = nil
    self.content:KillAllChildren()
    if self.drawer and not self.pal.downed then self:Drawer()
    elseif self.pal.downed then self:Header() self:Revival()
    else
        if self.tab == 1 then self:Header() end
        for i, name in ipairs(tabs) do
            local button = self:Button(name, -203 + (i - 1) * 203, self.tab == 1 and -33 or 166, 195, 30,
                function() self.tab = i self.drawer = nil self:Render() end, nil, i == self.tab, "tab")
            button.pc_profile_tab = i
            if focused_tab == i then self.restore_tab = button end
            if self.tab == i then self.preferred_focus = button end
        end
        if self.tab == 1 then self:Skills() elseif self.tab == 2 then self:Growth() else self:Mentor() end
    end
    local restored = self.restore_tab or focused and self.focus_buttons[math.min(focused, #self.focus_buttons)]
    self.restore_tab = nil
    self.preferred_focus = restored or self.preferred_focus or self.focus_buttons[1]
    if restored then restored:SetFocus() end
    if switched or in_flight then Motion.Content(self.content) end
    self.render_key = self:ViewKey()
end
function Profile:OnHide()
    Motion.CancelTree(self.content, true)
    if self.live_preview then self.live_preview:StopPreview() end
    if self.celebration_preview then self.celebration_preview:Kill() self.celebration_preview = nil end
end
function Profile:Kill()
    Motion.CancelTree(self.content)
    if self.live_preview then self.live_preview:StopPreview() self.live_preview = nil end
    Profile._base.Kill(self)
end
return Profile
