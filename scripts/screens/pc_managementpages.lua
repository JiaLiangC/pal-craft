local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local network = require("palcraft/network")
local C, pages = UI.colors, {}
local function goto_page(self, page) return function() self:Navigate(page) end end
local function empty(self, text) self:Label("empty", text, 21, 0, 20, 790, C.muted, 80) end
local function tabs(self, selected)
    for i, entry in ipairs({ { "wanderers", "循香流浪宠" }, { "tribute", "猪王贡箱" }, { "bosses", "Boss 讨伐录" }, { "encyclopedia", "27 物种图鉴" } }) do
        self:Button("worldTab" .. i, entry[2], -306 + (i - 1) * 204, 158, 196, 36, goto_page(self, entry[1]), selected == entry[1])
    end
end
function pages.base(self, data)
    self:Card("care", 0, 186, 838, 48, "strip")
    self:Image("ration", "pal_ration", -380, 186, 33)
    self:Label("care", type(data.food_days) == "number" and string.format("口粮可撑 %.1f 天", data.food_days) or "口粮 · 样本不足", 19, -152, 186, 405, C.ink, 30, ANCHOR_LEFT)
    self:Card("tax", 306, 186, 202, 32, "primary")
    self:Label("tax", "吃饱睡好 · 零维护税", 16, 306, 186, 193, C.cream_light)
    local districts = data.districts or {}
    for i, id in ipairs(S.DistrictOrder) do
        local definition, state = S.Districts[id], districts[id] or {}
        local x, y = -282 + (i - 1) % 3 * 282, i <= 3 and 98 or -8
        self:Button("district" .. id, "", x, y, 270, 97, goto_page(self, "upgrade"), state.active, nil, state.active and definition.effect or state.missing or definition.need, "panel")
        self:Image("districtIcon" .. id, "district_" .. id, x - 98, y, 60)
        self:Label("districtName" .. id, (state.active and "★ " or "") .. definition.name, 19, x + 32, y + 24, 183, state.active and C.green or C.ink, 26, ANCHOR_LEFT)
        self:Label("districtNeed" .. id, state.active and definition.effect or state.missing or definition.need, 14, x + 32, y - 12, 183, C.muted, 46, ANCHOR_LEFT)
    end
    local reminder = data.priority_notice
    self:Card("priority", 0, -88, 838, 47, "strip")
    self:Label("reminder", reminder and reminder.text or "营地安稳，去看看伙伴吧。", 17, -81, -88, 630, C.ink, 30, ANCHOR_LEFT)
    self:Button("priority", "前往查看", 329, -88, 154, 34,
        function()
            if reminder and reminder.pal_id then self.selected_pal = reminder.pal_id end
            self:Navigate(reminder and reminder.page or "pals")
        end, false, nil, nil, "primary")
    self:Card("today", 0, -157, 838, 78)
    self:Label("todayTitle", "今日实收", 19, -193, -139, 400, C.green, 27, ANCHOR_LEFT)
    local history = data.logistics and data.logistics.history
    local today = history and history[1]
    local received = today and today.day == (TheWorld.state.cycles or 0)+1 and today.received
    self:Label("today", data.today_text or received or "成果会随着伙伴的真实劳作记在这里。", 16, -131, -170, 524, C.muted, 28, ANCHOR_LEFT)
    self:Button("upgrade", "建造与升级", 314, -140, 181, 30, goto_page(self, "upgrade"))
    self:Button("summary", "离屏摘要", 314, -175, 181, 30, goto_page(self, "summary"))
end
function pages.upgrade(self, data)
    self:Label("upgradeTitle", "监工台科技直升", 25, 100, 203, 620)
    local capacities, followers = { 4, 8, 12, 16, 20 }, { 1, 1, 2, 3, 3 }
    local requirements = { "科学机器\n木板4 石砖2 噩梦燃料2", "炼金引擎\n木板6 石砖4 金块4", "四季巨兽首杀\n齿轮4 红蓝宝石各1", "荒野强敌首杀\n紫宝石2 强敌掉落1", "织影者或天体英雄\n纯粹恐惧或辉煌3" }
    for level = 1, 5 do
        local x = -340 + (level - 1) * 170
        self:Card("level" .. level, x, 68, 162, 214, level <= (data.level or 1) and "active" or "parchment")
        local current = data.level or 1
        self:Image("levelIcon" .. level, level < current and "unlock" or level == current and "terminal" or "lock", x-38, 145, 38)
        self:Label("levelName" .. level, "Lv." .. level, 22, x+19, 145, 72, C.ink)
        self:Label("levelCap" .. level, "驻守 " .. capacities[level] .. " · 随行 " .. followers[level], 16, x, 111, 155)
        self:Label("levelCost" .. level, requirements[level], 15, x, 51, 150, C.ink, 84)
        self:Card("levelState" .. level, x, -11, 135, 34, level == current and "primary" or "inset")
        self:Label("levelState" .. level, level == current and "当前等级" or level < current and "已解锁" or level == current+1 and "下一级" or "未解锁", 16, x, -11, 130, level == current and C.cream_light or C.ink)
    end
    local upgrade = data.upgrade or {}
    self:Card("upgrade", 0, -79, 854, 61, "strip")
    self:Label("upgradeMissing", upgrade.reason or ((data.level or 1) == 5 and "营地已经满级。" or "把升级材料带来，或放进允许取料的授权仓。"), 18, -92, -80, 610, C.muted, 55)
    self:Button("doUpgrade", "升至下一级", 318, -79, 190, 40, upgrade.available and function() self:Confirm("按所列材料升级监工台？", "terminal_upgrade") end or nil, true, nil, upgrade.reason, "primary")
    self:Label("groundLines", "建造 / 选中建筑：绿线相性 4～5 格 · 金虚线 待发现相性 · 红虚线冲突 2～2.5 格", 17, 0, -135, 820, C.ink)
    self:Label("nativeBuild", "在原版制作栏建造设施；选中后在真实地面查看连线。", 17, 0, -169, 820, C.teal)
end
function pages.pals(self, data, pal)
    self:Button("stockTab", "仓库与备货 >", 318, 203, 190, 30, goto_page(self, "warehouse"))
    if not pal then empty(self, "还没有伙伴。带上精灵球去荒野结识一位吧。") return end
    self:Card("roster", -324, -9, 216, 379, "inset")
    local list, start = data.pals or {}, 1
    local selected
    for i, entry in ipairs(list) do
        if entry.id == pal.id then
            selected, start = i, math.floor((i - 1) / 6) * 6 + 1
            break
        end
    end
    self:Label("rosterTitle", "伙伴名册   " .. selected .. " / " .. #list, 19, -80, 201, 380, C.ink)
    for i = 1, 6 do
        local entry = list[start + i - 1]
        if entry then
            local y = 146 - (i - 1) * 53
            self:Button("roster" .. i, "", -324, y, 202, 49,
                function() self.selected_pal = entry.id self:Render() end, entry.id == pal.id, nil, entry.status, "card")
            self:Portrait("roster" .. i, entry, -400, y, 36)
            self:Label("rosterName" .. i, entry.name or S.Species[entry.species_id] or "伙伴",
                17, -327, y+10, 97, C.ink, 21, ANCHOR_LEFT)
            self:Label("rosterLevel" .. i, "Lv." .. (entry.level or 1), 15, -257, y+10, 50, C.ink, 21, ANCHOR_RIGHT)
            self:Label("rosterStatus" .. i, (S.Attributes[entry.attribute] or "伙伴") .. " · " .. (entry.downed and "倒下" or entry.status or "待命"),
                14, -302, y-10, 145, C.muted, 20, ANCHOR_LEFT)
        end
    end
    if #list > 6 then
        local total = math.ceil(#list/6)
        local function turn(delta)
            local page = (math.floor((start-1)/6) + delta) % total
            self.selected_pal = list[page*6+1].id
            self:Render()
        end
        self:Button("rosterPrev", "<", -392, -169, 48, 33, function() turn(-1) end)
        self:Label("rosterPage", math.ceil(start/6) .. " / " .. total, 17, -324, -169, 84)
        self:Button("rosterNext", ">", -256, -169, 48, 33, function() turn(1) end)
    else
        self:Label("rosterHint", "方向键切换伙伴", 15, -324, -168, 170, C.muted)
    end
    local profile = self:Keep("profile", function()
        local widget = self.content:AddChild(require("widgets/pccompanionprofile")(pal, function(action, args)
            local current
            for _, entry in ipairs(self.snapshot.pals or {}) do if entry.id == self.selected_pal then current = entry end end
            if not current then return end
            if action == "work" then self:Navigate("jobs", current)
            else
                local id = args and args.teacher_id or current.id
                if args then args.teacher_id = nil end
                self:Send(action, id, args)
            end
        end))
        widget:SetPosition(108, -5)
        return widget
    end)
    profile:SetPal(pal, data)
end
function pages.facilities(self, data)
    for i, entry in ipairs({ { "nursery", "孵化巢与联姻" }, { "archive", "收藏箱与换阵" }, { "vein", "远古再生矿脉" } }) do
        self:Button("facilityTab" .. i, entry[2], -272 + (i - 1) * 272, 156, 258, 36, function() self.facility_tab = entry[1] self:Render() end, (self.facility_tab or "nursery") == entry[1])
    end
    local tab = self.facility_tab or "nursery"
    if tab == "archive" then
        self:Card("archive", 0, -17, 806, 270)
        self:Image("archive", "archive", -253, -10, 203)
        self:Label("archiveDescription", "常规队 / 暗影队 / 月亮队\n收藏箱旁可保存三套小队，一键整队换阵。", 21, 106, 40, 525, C.cream, 100)
        local archive = data.archive
        self:Button("openArchive", "打开收藏箱", 106, -78, 250, 42, archive and function()
            TheFrontEnd:PushScreen(require("screens/pcarchivescreen")(archive))
        end or nil, true, nil, archive and "" or "请在自己的收藏箱旁操作。", "primary")
    elseif tab == "vein" then
        local vein = data.vein or {}
        self:Card("vein", 0, -30, 826, 318)
        self:Card("veinArt", -257, -16, 234, 233, "specimen")
        self:Image("vein", "vein", -257, -16, 210)
        self:Meter("vein", 125, 42, 389, (vein.durability or 0)/100, C.teal)
        self:Label("veinState", "矿脉耐久 " .. (vein.durability or 0) .. "/100", 24, 125, 78, 456)
        self:Label("veinCare", "地脉精华恢复 30 耐久\n自动维护不动四季核心、紫宝石或裂隙材料。", 18, 125, -9, 456, C.muted, 86)
        self:Button("veinMaintain", "补充一份地脉精华", 125, -86, 306, 42, vein.available and function() self:Send("vein_maintain", nil, { vein_id = vein.id }) end or nil, true, nil, vein.reason, "primary")
        self:Label("veinHint", vein.reason or "每次维护消耗 1 份地脉精华", 16, 125, -140, 456, C.muted, 45)
    else
        local nursery = data.nursery or {}
        local draft = self.nursery_draft or { advanced = false, shared = false, rainbow = false }
        self.nursery_draft = draft
        self:Card("pairing", 0, 19, 138, 222, "specimen")
        self:Image("nest", "nursery", 0, 67, 110)
        self:Image("egg", "egg", 0, -12, 44)
        local pair = not draft.parent1 and "选择亲代一" or not draft.parent2 and "选择亲代二"
            or draft.parent1 == draft.parent2 and "亲代不能相同" or "已选两位"
        self:Label("pairHint", nursery.locked and "孵化中" or pair, 16, 0, -60, 129, C.ink)
        for slot = 1, 2 do
            local index = slot
            local field, x = slot == 1 and "parent1" or "parent2", slot == 1 and -247 or 247
            self:Card("parents" .. slot, x, 19, 342, 222, "inset")
            self:Label("parentLabel" .. slot, "亲代 " .. slot, 19, x-69, 105, 90, C.ink)
            local candidates = nursery.parents or {}
            if #candidates == 0 then self:Label("parentEmpty" .. slot, "请将亲代球放入孵化巢", 17, x, 22, 306, C.ink) end
            local offset = self:Pager("parentPage" .. slot, candidates, 3, x+72, 105)
            for i = 1, 3 do
                local pal = candidates[offset + i]
                if pal then
                    local chosen = draft[field] == pal.id
                    local caption = pal.name .. (chosen and "  ·  已选" or "")
                    self:Button("parent" .. index .. i, caption, x, 63 - (i - 1) * 41, 316, 36,
                        not nursery.locked and function() draft[field] = pal.id draft["trait" .. index] = nil self:Render() end or nil, chosen, nil, pal.reason)
                end
            end
            local selected
            for _, entry in ipairs(candidates) do if entry.id == draft[field] then selected = entry end end
            if selected then
                local portrait = selected
                local site = (data.nurseries or {})[1]
                for _, entry in ipairs(site and site.parents or {}) do
                    if entry.id == selected.id then portrait = entry break end
                end
                for _, entry in ipairs(data.pals or {}) do if entry.id == selected.id then portrait = entry break end end
                self:Portrait("parent" .. slot, portrait, x - 136, 106, 38)
            end
            local trait_field = "trait" .. index
            local traits = selected and selected.abilities or {}
            local trait = S.Traits[draft[trait_field]]
            self:Button("inheritTrait" .. index, trait and "遗传：" .. trait.name or "点选遗传特性", x, -64, 316, 30,
                #traits > 0 and not nursery.locked and function()
                    local chosen = 0
                    for i, id in ipairs(traits) do if id == draft[trait_field] then chosen = i end end
                    draft[trait_field] = traits[chosen % #traits + 1]
                    if not draft.advanced then draft["trait" .. (index == 1 and 2 or 1)] = nil end
                    self:Render()
                end or nil, trait ~= nil, nil, "普通档只选一个特性；高级档双亲各选一个。")
        end
        self:Button("rainbowGem", draft.rainbow and "彩虹宝石必出：开" or "彩虹宝石必出：关", 0, -105, 262, 30,
            nursery.has_rainbow and not nursery.locked and function() draft.rainbow = not draft.rainbow self:Render() end or nil, draft.rainbow, nil, "冰火亲代可放彩虹宝石必出变种；确认开孵才扣料。")
        self:Button("nurseryAdvanced", draft.advanced and "高级：蜂王浆x1 双亲各选一特性" or "普通：蜂蜜x3 选一特性", -245, -149, 320, 34, not nursery.locked and function()
            draft.advanced = not draft.advanced
            if not draft.advanced then draft.trait2 = nil end
            self:Render()
        end or nil)
        self:Button("nurseryShared", draft.shared and "双人联姻：开" or "双人联姻：关", 34, -149, 210, 34, function() draft.shared = not draft.shared self:Render() end)
        self:Button("nurseryStart", nursery.locked and "孵化中 · 已锁果" or "开始孵化", 294, -149, 230, 34, not nursery.locked and draft.parent1 and draft.parent2 and draft.parent1 ~= draft.parent2 and function()
            self:Confirm("开始孵化后锁定结果与亲代，确认？", "nursery_start", nil, draft)
        end or nil, true, nil, nursery.reason, "primary")
        self:Label("nurseryPreview", nursery.preview or "选两位同科亲代；蛋孵出 Lv.1 幼崽，初亲密 25。", 16, 0, -187, 810, C.ink)
    end
end
function pages.world(self, data) pages.wanderers(self, data) end
function pages.wanderers(self, data)
    tabs(self, "wanderers")
    local visitors = data.wanderers or {}
    if #visitors == 0 then empty(self, "东口暂时没有访客。热乎的营地会吸引已见闻的伙伴，不接待也无惩罚。") return end
    local offset = self:Pager("visitor_page", visitors, 1, 300, 110)
    local visitor = visitors[offset + 1]
    self:Card("visitor", -267, -30, 276, 310, "specimen")
    self:Card("visitorInfo", 144, -30, 526, 310)
    self:Portrait("visitor", visitor, -267, 10, 216)
    self:Label("visitorName", (visitor.shiny and "★ " or "") .. visitor.name, 27, 144, 84, 475)
    self:Label("visitorTime", "东口停留还剩 " .. (visitor.days_left or 0) .. " 天 · 喂热饭 100% 和平收留", 17, 144, 40, 480, C.ink)
    self:Label("visitorWish", visitor.wish or "端一份热乎料理，或带它参观营地。", 19, 144, -7, 475, C.muted, 60)
    self:Button("visitorLocate", "去东口看看", -267, -130, 220, 38, function() network.Track(visitor) end)
    self:Button("visitorAdopt", "交付热饭并收留", 130, -90, 310, 41, visitor.can_adopt and function()
        self:Send("wanderer_adopt", nil, { visitor_id = visitor.id, method = "meal", item_guid = visitor.meal_guid })
    end or nil, true, nil, visitor.reason, "primary")
    self:Button("visitorVisit", "带去参观营地", 130, -143, 310, 34, visitor.can_visit and function() self:Send("wanderer_adopt", nil, { visitor_id = visitor.id, method = "visit" }) end or nil)
end
function pages.tribute(self, data)
    tabs(self, "tribute")
    local tribute = data.tribute or {}
    self:Label("tributeFlow", "打包实体贡箱  >  派牛送到真猪王  >  猪王当场抛下球 / 基础技能书", 21, 0, 100, 820)
    self:Label("tributeLimit", "本周 " .. (tribute.used or 0) .. "/3 箱 · 同类限 1 箱 · 只用超过仓库保留底线的余料", 18, 0, 59, 820, C.teal)
    for i, entry in ipairs({ { "timber", "林木贡箱" }, { "meals", "料理贡箱" }, { "honey_ore", "蜂蜜矿石贡箱" } }) do
        local state = (tribute.categories or {})[entry[1]] or {}
        local x = -278 + (i - 1) * 278
        self:Card("tribute" .. i, x, -42, 265, 158, state.available and "active" or "parchment")
        self:Image("crate" .. i, ({ "lumber", "pal_ration", "honey" })[i], x-88, 2, 58)
        self:Label("tribute" .. i, entry[2], 19, x+28, 12, 180)
        self:Label("tributeState" .. i, state.used and "已交付" or state.available and "可申请打包" or "条件未满足", 15, x+28, -10, 180, state.available and C.green or C.muted)
        self:Label("tributeCost" .. i, state.cost_text or "在授权仓里备齐富余库存", 15, x, -46, 242, C.muted, 40)
        self:Button("tributePack" .. i, state.used and "本周已交" or "打包贡箱", x, -92, 238, 34, state.available and function() self:Confirm("扣除超底线库存，生成实体贡箱？", "tribute_pack", nil, { category = entry[1] }) end or nil, true, nil, state.reason, "primary")
    end
    self:Button("tributeDelivery", "安排已打包贡箱运输", 0, -143, 395, 30, #(tribute.crates or {}) > 0 and goto_page(self, "tribute_delivery") or nil)
    self:Label("tributeRewards", "可换诱饵 / 夜行 / 重锤球与第一阶生活、通用技能书。高阶书和位面装由 Boss 掉落。", 16, 0, -184, 830, C.muted, 40)
end
function pages.tribute_delivery(self, data)
    tabs(self, "tribute")
    local tribute = data.tribute or {}
    self:Label("deliveryTitle", "把实体贡箱交给运输伙伴，送往真正的猪王。", 21, 0, 100, 800)
    local crates, carriers = tribute.crates or {}, tribute.carriers or {}
    for i = 1, math.min(3, #crates) do
        local crate = crates[i]
        self:Button("deliveryCrate" .. i, crate.name or "已打包贡箱", -211, 42 - (i - 1) * 48, 395, 40,
            function() self.tribute_crate = crate.id self:Render() end, self.tribute_crate == crate.id)
    end
    for i = 1, math.min(3, #carriers) do
        local carrier = carriers[i]
        self:Button("deliveryCarrier" .. i, carrier.name, 211, 42 - (i - 1) * 48, 395, 40, not carrier.reason and function()
            self.tribute_carrier = carrier.id self:Render()
        end or nil, self.tribute_carrier == carrier.id, nil, carrier.reason)
    end
    self:Button("startDelivery", "派牛送往猪王", 0, -135, 380, 40, self.tribute_crate and self.tribute_carrier and function()
        self:Send("tribute_deliver", nil, { crate_id = self.tribute_crate, carrier_id = self.tribute_carrier })
    end or nil, true, nil, nil, "primary")
    self:Label("deliveryHint", "也可以自己拿着贡箱去交付；奖励由猪王在现场抛下。", 17, 0, -184, 810, C.muted)
end
function pages.bosses(self, data)
    tabs(self, "bosses")
    local defeats = data.bosses or {}
    self:Label("winters", "一起熬过的寒冬：" .. (data.winters or 0), 16, 230, 201, 360, C.muted)
    for row, entries in ipairs(S.BossRows) do
        local y = 96 - (row - 1) * 75
        self:Label("bossRow" .. row, entries[1], 17, -382, y, 108, C.ink, 44)
        for col = 2, 5 do
            local id, x = entries[col], -194 + (col - 2) * 176
            local definition, state = S.Bosses[id], defeats[id] or {}
            self:Button("boss" .. id, "", x, y, 168, 66, function()
                if self.boss_detail == id then self.boss_detail = nil else self.boss_detail = id end
                self:Render()
            end, state.cleared, nil, definition.unlock, "panel")
            self:Image("bossArt" .. id, "boss_" .. id .. (state.cleared and "_cleared" or "_silhouette"), x - 53, y, 46)
            self:Label("bossName" .. id, definition.name, 15, x + 24, y + 10, 102, C.ink, 34, ANCHOR_RIGHT)
            for i, pal in ipairs(state.contributors or {}) do
                if i <= 3 then self:Portrait("hero" .. id .. i, pal, x + 13 + (i - 1) * 25, y - 18, 20) end
            end
        end
    end
    self:Card("bossDetail", 0, -185, 840, 34, "inset")
    if self.boss_detail then
        local boss = S.Bosses[self.boss_detail]
        self:Label("bossDetail", boss.name .. "：" .. boss.unlock .. " · 参战勋章「" .. boss.medal .. "」", 16, 0, -185, 813, C.ink, 32)
    else
        self:Label("bossHint", "选择首领，查看解锁条件和参战勋章", 16, 0, -185, 813, C.ink)
    end
end
function pages.encyclopedia(self, data)
    tabs(self, "encyclopedia")
    local seen = data.encyclopedia or {}
    local count = 0
    for _, id in ipairs(S.SpeciesOrder) do if seen[id] then count = count+1 end end
    self:Label("dexCount", "已见闻  " .. count .. " / " .. #S.SpeciesOrder, 18, -138, 201, 182)
    self:Meter("dexProgress", 85, 201, 232, count/#S.SpeciesOrder, C.green)
    local offset = self:Pager("dex_page", S.SpeciesOrder, 12, 300, 201)
    for i = 1, 12 do
        local id = S.SpeciesOrder[offset + i]
        if id then
            local x, y = -310 + (i - 1) % 4 * 207, 79 - math.floor((i - 1) / 4) * 111
            self:Card("dexCard" .. i, x, y, 197, 103, seen[id] and "card" or "inset")
            if seen[id] then self:Portrait("dex" .. i, { species_id = id, shiny = seen[id].shiny }, x - 54, y, 70)
            else self:Image("dexLock" .. i, "lock", x - 54, y, 42) end
            self:Label("dexIndex" .. i, string.format("No.%02d", offset+i), 15, x+35, y+17, 109, C.muted)
            self:Label("dexName" .. i, seen[id] and S.Species[id] or "未见闻", 17, x + 35, y-12, 115, seen[id] and C.cream or C.muted)
        end
    end
end
pages.jobs = require("screens/pcworkplan")
require("screens/pc_operationpages")(pages)
return pages
