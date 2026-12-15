local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local network = require("palcraft/network")
local C, pages = UI.colors, {}
local function goto_page(self, page) return function() self:Navigate(page) end end
local function empty(self, text) self:Label("empty", text, 21, 0, 20, 790, C.muted, 80) end
local function tabs(self, selected)
    for i, entry in ipairs({ { "wanderers", "循香流浪宠" }, { "tribute", "猪王贡箱" }, { "bosses", "Boss 讨伐录" }, { "encyclopedia", "27 物种图鉴" } }) do
        self:Button("worldTab" .. i, entry[2], -270 + (i - 1) * 180, 156, 172, 32, goto_page(self, entry[1]), selected == entry[1])
    end
end
function pages.base(self, data)
    self:Label("care", "吃饱睡好零维护税 · 口粮可撑 " .. (data.food_days or 0) .. " 天", 19, 0, 190, 800, C.teal)
    local districts = data.districts or {}
    for i, id in ipairs(S.DistrictOrder) do
        local definition, state = S.Districts[id], districts[id] or {}
        local x, y = -282 + (i - 1) % 3 * 282, i <= 3 and 98 or -8
        self:Button("district" .. id, "", x, y, 270, 97, goto_page(self, "upgrade"), state.active, nil, state.active and definition.effect or state.missing or definition.need, "panel")
        self:Image("districtIcon" .. id, "district_" .. id, x - 99, y + 17, 38)
        self:Label("districtName" .. id, (state.active and "★ " or "") .. definition.name, 21, x + 22, y + 21, 185, state.active and C.teal or C.cream)
        self:Label("districtNeed" .. id, state.active and definition.effect or state.missing or definition.need, 15, x + 12, y - 18, 235, C.muted, 42)
    end
    local reminder = data.priority_notice
    self:Button("priority", reminder and reminder.text or "营地安稳，去看看伙伴吧。", 0, -98, 828, 39,
        function()
            if reminder and reminder.pal_id then self.selected_pal = reminder.pal_id end
            self:Navigate(reminder and reminder.page or "pals")
        end, reminder ~= nil)
    self:Label("today", data.today_text or "成果会随着伙伴的真实劳作记在这里。", 17, -95, -144, 640, C.muted)
    self:Button("upgrade", "建造与升级", 328, -145, 158, 34, goto_page(self, "upgrade"))
    self:Button("summary", "离屏摘要", -316, -185, 180, 31, goto_page(self, "summary"))
end
function pages.upgrade(self, data)
    self:Label("upgradeTitle", "B02 · 监工台科技直升", 23, 100, 203, 620)
    local capacities, followers = { 4, 8, 12, 16, 20 }, { 1, 1, 2, 3, 3 }
    local requirements = { "科学机器\n木板4 石砖2 噩梦燃料2", "炼金引擎\n木板6 石砖4 金块4", "四季巨兽首杀\n齿轮4 红蓝宝石各1", "荒野强敌首杀\n紫宝石2 强敌掉落1", "织影者或天体英雄\n纯粹恐惧或辉煌3" }
    for level = 1, 5 do
        local x = -340 + (level - 1) * 170
        self:Image("level" .. level, "panel", x, 72, 162, 218)
        self:Label("levelName" .. level, "Lv." .. level, 24, x, 150, 142, level <= (data.level or 1) and C.teal or C.cream)
        self:Label("levelCap" .. level, "驻守 " .. capacities[level] .. " · 随行 " .. followers[level], 16, x, 111, 155)
        self:Label("levelCost" .. level, requirements[level], 16, x, 48, 143, C.muted, 90)
        self:Label("levelState" .. level, level <= (data.level or 1) and "已点亮" or "科技与首杀解锁", 15, x, -6, 149, C.teal)
    end
    local upgrade = data.upgrade or {}
    self:Label("upgradeMissing", upgrade.reason or ((data.level or 1) == 5 and "营地已经满级。" or "把升级材料带来，或放进允许取料的授权仓。"), 18, -92, -80, 610, C.muted, 55)
    self:Button("doUpgrade", "升至下一级", 318, -77, 190, 38, upgrade.available and function() self:Confirm("按所列材料升级监工台？", "terminal_upgrade") end or nil, true, nil, upgrade.reason)
    self:Label("groundLines", "建造 / 选中建筑：绿线相性 4～5 格 · 金虚线 ??? · 红虚线冲突 2～2.5 格", 17, 0, -137, 820, C.muted)
    self:Label("nativeBuild", "在原版制作栏建造设施；选中后在真实地面查看连线。", 17, 0, -174, 820, C.teal)
end
function pages.pals(self, data, pal)
    self:Button("stockTab", "仓库与备货 >", 318, 203, 190, 30, goto_page(self, "warehouse"))
    if not pal then empty(self, "还没有伙伴。带上精灵球去荒野结识一位吧。") return end
    local list, start = data.pals or {}, 1
    for i, entry in ipairs(list) do if entry.id == pal.id then start = math.floor((i - 1) / 6) * 6 + 1 end end
    for i = 1, 6 do
        local entry = list[start + i - 1]
        if entry then
            local y = 146 - (i - 1) * 53
            self:Button("roster" .. i, (entry.downed and "倒下 · " or entry.shiny and "★ " or "") .. (entry.name or S.Species[entry.species_id] or "伙伴") .. " Lv." .. (entry.level or 1), -335, y, 174, 48,
                function() self.selected_pal = entry.id self:Render() end, entry.id == pal.id, nil, entry.status)
        end
    end
    self:Label("rosterHint", "方向键切换伙伴", 15, -335, -179, 170, C.muted)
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
        widget:SetPosition(95, 0)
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
        self:Label("archiveDescription", "常规队 / 暗影队 ☾ / 月亮队 ☽\n收藏箱旁可保存三套小队，一键整队换阵。", 22, 0, 40, 780, C.cream, 100)
        local archive = data.archive
        self:Button("openArchive", "打开收藏箱", 0, -78, 250, 42, archive and function()
            TheFrontEnd:PushScreen(require("screens/pcarchivescreen")(archive))
        end or nil, true, nil, archive and "" or "请在自己的收藏箱旁操作。")
    elseif tab == "vein" then
        local vein = data.vein or {}
        self:Image("vein", "vein", -220, 40, 112)
        self:Label("veinState", "矿脉耐久 " .. (vein.durability or 0) .. "/100", 24, 92, 72, 480)
        self:Label("veinCare", "地脉精华恢复 30 耐久\n自动维护不动四季核心、紫宝石或裂隙材料。", 19, 92, 4, 490, C.muted, 86)
        self:Button("veinMaintain", "补充一份地脉精华", 92, -80, 290, 40, vein.available and function() self:Send("vein_maintain", nil, { vein_id = vein.id }) end or nil, true, nil, vein.reason)
    else
        local nursery = data.nursery or {}
        local draft = self.nursery_draft or { advanced = false, shared = false, rainbow = false }
        self.nursery_draft = draft
        for slot = 1, 2 do
            local index = slot
            local field, x = slot == 1 and "parent1" or "parent2", slot == 1 and -220 or 220
            self:Label("parentLabel" .. slot, "亲代 " .. slot, 19, x, 104, 350, C.muted)
            local candidates = nursery.parents or {}
            local offset = self:Pager("parentPage" .. slot, candidates, 3, x, -102)
            for i = 1, 3 do
                local pal = candidates[offset + i]
                if pal then self:Button("parent" .. index .. i, pal.name, x, 66 - (i - 1) * 43, 340, 37,
                    not nursery.locked and function() draft[field] = pal.id draft["trait" .. index] = nil self:Render() end or nil, draft[field] == pal.id, nil, pal.reason) end
            end
            local selected
            for _, entry in ipairs(candidates) do if entry.id == draft[field] then selected = entry end end
            local trait_field = "trait" .. index
            local traits = selected and selected.abilities or {}
            local trait = S.Traits[draft[trait_field]]
            self:Button("inheritTrait" .. index, trait and "遗传：" .. trait.name or "点选遗传特性", x, -69, 340, 29,
                #traits > 0 and not nursery.locked and function()
                    local chosen = 0
                    for i, id in ipairs(traits) do if id == draft[trait_field] then chosen = i end end
                    draft[trait_field] = traits[chosen % #traits + 1]
                    if not draft.advanced then draft["trait" .. (index == 1 and 2 or 1)] = nil end
                    self:Render()
                end or nil, trait ~= nil, nil, "普通档只选一个特性；高级档双亲各选一个。")
        end
        self:Button("rainbowGem", draft.rainbow and "彩虹宝石必出：开" or "彩虹宝石必出：关", 0, -110, 370, 29,
            nursery.has_rainbow and not nursery.locked and function() draft.rainbow = not draft.rainbow self:Render() end or nil, draft.rainbow, nil, "冰火亲代可放彩虹宝石必出变种；确认开孵才扣料。")
        self:Button("nurseryAdvanced", draft.advanced and "高级：蜂王浆×1 双亲各选一特性" or "普通：蜂蜜×3 选一特性", -245, -147, 320, 32, not nursery.locked and function()
            draft.advanced = not draft.advanced
            if not draft.advanced then draft.trait2 = nil end
            self:Render()
        end or nil)
        self:Button("nurseryShared", draft.shared and "双人联姻：开" or "双人联姻：关", 34, -147, 210, 32, function() draft.shared = not draft.shared self:Render() end)
        self:Button("nurseryStart", nursery.locked and "孵化中 · 已锁果" or "开始孵化", 294, -147, 230, 32, not nursery.locked and draft.parent1 and draft.parent2 and draft.parent1 ~= draft.parent2 and function()
            self:Confirm("开始孵化后锁定结果与亲代，确认？", "nursery_start", nil, draft)
        end or nil, true, nil, nursery.reason)
        self:Label("nurseryPreview", nursery.preview or "选两位同科亲代；蛋孵出 Lv.1 幼崽，初亲密 25。", 16, 0, -185, 810, C.muted)
    end
end
function pages.world(self, data) pages.wanderers(self, data) end
function pages.wanderers(self, data)
    tabs(self, "wanderers")
    local visitors = data.wanderers or {}
    if #visitors == 0 then empty(self, "东口暂时没有访客。热乎的营地会吸引已见闻的伙伴，不接待也无惩罚。") return end
    local offset = self:Pager("visitor_page", visitors, 1, 300, 110)
    local visitor = visitors[offset + 1]
    self:Portrait("visitor", visitor, -240, 10, 180)
    self:Label("visitorName", (visitor.shiny and "★ " or "") .. visitor.name, 27, 113, 84, 510)
    self:Label("visitorTime", "东口停留还剩 " .. (visitor.days_left or 0) .. " 天 · 喂热饭 100% 和平收留", 17, 113, 40, 540, C.teal)
    self:Label("visitorWish", visitor.wish or "端一份热乎料理，或带它参观营地。", 19, 113, -7, 530, C.muted, 60)
    self:Button("visitorLocate", "去东口看看", -222, -125, 220, 38, function() network.Track(visitor) end)
    self:Button("visitorAdopt", "交付热饭并收留", 130, -90, 310, 41, visitor.can_adopt and function()
        self:Send("wanderer_adopt", nil, { visitor_id = visitor.id, method = "meal", item_guid = visitor.meal_guid })
    end or nil, true, nil, visitor.reason)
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
        self:Label("tribute" .. i, entry[2], 23, x, 4, 260)
        self:Label("tributeCost" .. i, state.cost_text or "在授权仓里备齐富余库存", 16, x, -44, 256, C.muted, 50)
        self:Button("tributePack" .. i, state.used and "本周已交" or "打包贡箱", x, -101, 242, 38, state.available and function() self:Confirm("扣除超底线库存，生成实体贡箱？", "tribute_pack", nil, { category = entry[1] }) end or nil, true, nil, state.reason)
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
    end or nil, true)
    self:Label("deliveryHint", "也可以自己拿着贡箱去交付；奖励由猪王在现场抛下。", 17, 0, -184, 810, C.muted)
end
function pages.bosses(self, data)
    tabs(self, "bosses")
    local defeats = data.bosses or {}
    self:Label("winters", "一起熬过的寒冬：" .. (data.winters or 0), 16, 230, 201, 360, C.muted)
    for row, entries in ipairs(S.BossRows) do
        local y = 96 - (row - 1) * 83
        self:Label("bossRow" .. row, entries[1], 18, -357, y, 130, C.muted)
        for col = 2, 5 do
            local id, x = entries[col], -180 + (col - 2) * 169
            local definition, state = S.Bosses[id], defeats[id] or {}
            self:Button("boss" .. id, "", x, y, 156, 78, function() self.boss_detail = self.boss_detail == id and nil or id self:Render() end, state.cleared, nil, definition.unlock, "panel")
            self:Image("bossArt" .. id, "boss_" .. id .. (state.cleared and "_cleared" or "_silhouette"), x - 45, y + 5, 59)
            self:Label("bossName" .. id, definition.name, 15, x + 29, y + 12, 93)
            for i, pal in ipairs(state.contributors or {}) do
                if i <= 3 then self:Portrait("hero" .. id .. i, pal, x - 13 + (i - 1) * 25, y - 20, 24) end
            end
        end
    end
    if self.boss_detail then
        local boss = S.Bosses[self.boss_detail]
        self:Label("bossDetail", boss.name .. "：" .. boss.unlock .. " · 参战勋章「" .. boss.medal .. "」", 16, 0, -191, 830, C.teal, 33)
    end
end
function pages.encyclopedia(self, data)
    tabs(self, "encyclopedia")
    local seen = data.encyclopedia or {}
    local offset = self:Pager("dex_page", S.SpeciesOrder, 12, 300, 201)
    for i = 1, 12 do
        local id = S.SpeciesOrder[offset + i]
        if id then
            local x, y = -310 + (i - 1) % 4 * 207, 89 - math.floor((i - 1) / 4) * 89
            self:Image("dexCard" .. i, "panel", x, y, 197, 83)
            if seen[id] then self:Portrait("dex" .. i, { species_id = id, shiny = seen[id].shiny }, x - 54, y, 70) end
            self:Label("dexName" .. i, seen[id] and S.Species[id] or "未见闻", 19, x + 35, y, 109, seen[id] and C.cream or C.muted)
        end
    end
end
pages.jobs = require("screens/pcworkplan")
require("screens/pc_operationpages")(pages)
return pages
