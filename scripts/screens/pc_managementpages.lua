local UI = require("palcraft/forgeui")
local S = require("palcraft/strings")
local network = require("palcraft/network")
local C, pages = UI.colors, {}
local district_elements = { golden_forest = "earth", aroma_kitchen = "fire", bee_garden = "heal",
    recovery_court = "heal", logistics_hub = "earth", hearth_workshop = "fire" }
local function goto_page(self, page) return function() self:Navigate(page) end end
local function empty(self, text) self:Label("empty", text, 21, 0, 20, 790, C.muted, 80) end
local function tabs(self, selected)
    for i, entry in ipairs({ { "wanderers", "循香流浪宠" }, { "tribute", "猪王贡箱" }, { "bosses", "Boss 讨伐录" }, { "encyclopedia", "27 物种图鉴" } }) do
        self:Button("worldTab" .. i, entry[2], -306 + (i - 1) * 204, 158, 196, 36, goto_page(self, entry[1]), selected == entry[1])
    end
end
function pages.base(self, data)
    local districts = data.districts or {}
    local active = 0
    for _, id in ipairs(S.DistrictOrder) do if (districts[id] or {}).active then active=active+1 end end
    self:Image("panorama","camp_settlement",-242,163,342,114)
    self:Image("ration","pal_ration",-30,182,54)
    self:Label("care", type(data.food_days) == "number" and string.format("口粮可撑 %.1f 天", data.food_days) or "口粮 · 样本不足", 22, 152, 184, 290, C.ink, 33, ANCHOR_LEFT)
    self:Label("districtProgress","已激活 "..active.." / "..#S.DistrictOrder.." 个区域", 17, 79, 135, 239,C.ink)
    self:Meter("districtProgress",300,135,205,active/#S.DistrictOrder,C.green)
    self:Button("upgrade","建造与升级",302,184,195,40,goto_page(self,"upgrade"),false,nil,nil,"primary")
    for i, id in ipairs(S.DistrictOrder) do
        local definition, state = S.Districts[id], districts[id] or {}
        local x, y = -282 + (i - 1) % 3 * 282, i <= 3 and 62 or -23
        self:Button("district" .. id, "", x, y, 270, 80, goto_page(self, "upgrade"), state.active, nil, state.active and definition.effect or state.missing or definition.need, "panel")
        self:Image("districtIcon" .. id, "district_" .. id, x - 98, y, 60)
        self:Crest("district" .. id, district_elements[id], x-76, y-20, 25)
        self:Label("districtName" .. id, (state.active and "★ " or "") .. definition.name, 18, x + 32, y + 19, 183, state.active and C.green or C.ink, 24, ANCHOR_LEFT)
        self:Label("districtNeed" .. id, state.active and definition.effect or state.missing or definition.need, 16, x + 32, y - 13, 183, C.muted, 40, ANCHOR_LEFT)
    end
    local reminder = data.priority_notice
    self:Card("priority", 0, -88, 838, 47, "strip")
    self:Label("reminder", reminder and reminder.text or "营地安稳，去看看伙伴吧。", 17, -81, -88, 630, C.ink, 42, ANCHOR_LEFT)
    self:Button("priority", reminder and reminder.label or "前往查看", 329, -88, 154, 34,
        function()
            local pal
            if reminder and reminder.pal_id then
                for _, p in ipairs(data.pals or {}) do if p.id == reminder.pal_id then pal = p break end end
            end
            if reminder and reminder.page == "warehouse" and reminder.box_id then
                for i, box in ipairs(data.warehouses or {}) do
                    if box.id == reminder.box_id then
                        self.selected_box, self.box_page, self.box_draft = box.id, math.ceil(i / 4), nil
                        break
                    end
                end
            end
            self:Navigate(reminder and reminder.page or "pals", pal, reminder)
        end, false, nil, nil, "primary")
    self:Card("today", 0, -157, 838, 78)
    self:Label("todayTitle", "今日实收", 19, -193, -139, 400, C.green, 27, ANCHOR_LEFT)
    local history = data.logistics and data.logistics.history
    local today = history and history[1]
    local received = today and today.day == (TheWorld.state.cycles or 0)+1 and today.received
    self:Label("today", data.today_text or received or "成果会随着伙伴的真实劳作记在这里。", 16, -131, -170, 524, C.muted, 28, ANCHOR_LEFT)
    self:Button("summary", "离营收获", 328, -157, 148, 40, goto_page(self, "summary"))
    local defense=data.defense or {}
    self:Button("guards","值守 "..(defense.assigned or 0).." · 排班",
        163,-157,166,40,goto_page(self,"defense"),false,nil,defense.summary,defense.active and "danger" or "secondary")
end
function pages.upgrade(self, data)
    local capacities, followers = { 4, 8, 12, 16, 20 }, { 1, 1, 2, 3, 3 }
    local current = data.level or 1
    local selected = self.view_level or math.min(5,current+1)
    local dual = current>=2 and current<5 and data.industry_upgrade
    local industry = dual and self.upgrade_route~="boss"
    local route = industry and "industry" or "boss"
    local upgrade = industry and data.industry_upgrade or data.upgrade or {}
    if self.pending and self.pending.operation=="terminal_upgrade" and
        (self.pending.args.level~=current+1 or self.pending.args.route~=route or not upgrade.available) then
        self:InvalidateConfirmation("terminal_upgrade")
    end
    if dual then
        self:Label("upgradeTitle","升级路线",19,-214,201,141,C.ink)
        for i,id in ipairs({"industry","boss"}) do
            local option=id
            self:Button("path"..i,i==1 and "经营建设" or "首领讨伐",i==1 and -10 or 213,201,210,36,
                function() self.upgrade_route=option self.view_level=current+1 self:Render() end,option==route)
        end
    else
        self:Label("upgradeTitle","监工台建设进度",23,0,202,590)
    end
    local requirements = industry and {"科学机器","炼金引擎","农业与物流","多产业协作","大型生态营地"}
        or {"科学机器","炼金引擎","四季巨兽首杀","荒野强敌首杀","织影者或天体英雄"}
    self:Meter("techPath",0,94,676,(current-1)/4,C.gold)
    for level=1,5 do
        local x=-336+(level-1)*168
        local n=level
        self:Button("level"..n,"",x,91,145,168,function() self.view_level=n self:Render() end,
            n==selected,nil,"查看这一等级的条件与人口上限","card")
        self:Image("building"..n,"journal_lv"..n,x,113,106)
        self:Image("levelIcon"..n,n==current and "journal_seal" or n<current and "unlock" or "lock",x-50,151,31)
        self:Label("levelName"..n,"Lv."..n.." · "..(n==current and "当前" or n<current and "已建" or n==current+1 and "下一级" or "未建"),16,x,49,137,C.ink)
        self:Label("levelCap"..n,"驻守 "..capacities[n].." / 随行 "..followers[n],14,x,24,139,C.muted)
    end
    local missing={}
    for item,amount in pairs(upgrade.missing or {}) do
        missing[#missing+1]=(item=="boss_drop" and "对应首领掉落" or S.ItemName(item).."x"..amount)
    end
    table.sort(missing)
    local headline="Lv."..selected.." · "..(selected<=current and "已建成" or requirements[selected])
    local materials={}
    for item,n in pairs(upgrade.materials or {}) do materials[#materials+1]=S.ItemName(item).."x"..n end
    table.sort(materials)
    if upgrade.alternatives then materials[#materials+1]=current==4 and "对应阵营材料x3" or "强敌掉落x1" end
    local cost=table.concat(materials,"、")
    local hint=selected<=current and "已建成 · 可驻守 "..capacities[selected].." 位伙伴，同时携带 "..followers[selected].." 位。"
        or selected~=current+1 and "需要先完成前一等级的建设。"
        or not upgrade.boss_ready and upgrade.boss_hint
        or #missing>0 and "还缺 "..table.concat(missing,"、")
        or upgrade.reason or "材料已备齐，可确认升级。"
    self:Card("upgrade",0,-55,836,100,"strip")
    self:Label("levelCost",headline,21,-107,-32,556,C.ink,29,ANCHOR_LEFT)
    self:Label("upgradeMissing",hint,16,-107,-72,556,C.muted,47,ANCHOR_LEFT)
    local nextLevel=selected==current+1
    self:Button("doUpgrade",current==5 and "已满级" or nextLevel and "升级监工台" or "查看下一级",298,-55,194,45,
        current<5 and (not nextLevel and function() self.view_level=current+1 self:Render() end
        or upgrade.available and function()
            self:Confirm((industry and "经营建设" or current==1 and "科技升级" or "首领讨伐").." · Lv."..selected.." · "..cost.."？",
                "terminal_upgrade",nil,{route=route,level=selected})
        end)
        or nil,false,nil,upgrade.reason,"primary")
    self:Label("groundLines",nextLevel and "所需材料："..cost or "建造时绿线表示相性，金虚线表示待发现，红虚线表示冲突。",17,0,-135,820,C.ink)
    self:Label("nativeBuild",dual and "任选一条升级；经营不会解锁首领装备、技能书或勋章。" or "在原版制作栏建造设施，选中后查看连线。",17,0,-169,820,C.teal)
end
function pages.pals(self, data, pal)
    self:Button("stockTab", "仓库与备货 >", 318, 203, 190, 30, goto_page(self, "warehouse"))
    if not pal then empty(self, "还没有伙伴。带上精灵球去荒野结识一位吧。") return end
    self:Card("roster", -324, -9, 216, 379, "inset")
    local list = data.pals
    local roles = require("palcraft/career_data").RoleNames
    local selected
    for i, entry in ipairs(list) do
        if entry.id == pal.id then
            selected = i
            break
        end
    end
    -- Split at proportional boundaries, so the last page is never a single leftover.
    local total = math.ceil(#list/8)
    local page = math.ceil(selected*total/#list)
    local start = math.floor((page-1)*#list/total)+1
    local count = math.floor(page*#list/total)-start+1
    local step = math.min(58,math.floor(364/count))
    self:Label("rosterTitle", "伙伴名册   " .. selected .. " / " .. #list, 19, 15, 201, 290, C.ink)
    for i = 1, count do
        local entry = list[start + i - 1]
        if entry then
            local y = 173 - (i - .5) * step
            self:Button("roster" .. i, "", -324, y, 202, step-3,
                function() self.selected_pal = entry.id self:Render() end, entry.id == pal.id, nil, entry.status, "card")
            self:Portrait("roster" .. i, entry, -400, y, 36)
            self:Crest("roster" .. i, entry, -384, y-13, 21)
            self:Label("rosterName" .. i, entry.name or S.Species[entry.species_id] or "伙伴",
                18, -331, y+12, 90, C.ink, 28, ANCHOR_LEFT)
            self:Label("rosterLevel" .. i, "Lv." .. (entry.level or 1), 16, -257, y+12, 56, C.ink, 26, ANCHOR_RIGHT)
            local state = entry.downed and "倒下" or entry.status or "待命"
            if #list == 1 then
                state = (roles[entry.role] or "伙伴").." · "..(S.Stages[entry.stage] or "一阶")
            end
            if state:find("库存达标",1,true) then state="库存达标" end
            local ready = not entry.downed and not entry.defending and not entry.edit_blocked
                and (entry.can_evolve and "可进化" or entry.can_ascend and "可升华")
            self:Label("rosterStatus" .. i, state,
                16, ready and -331 or -302, y-12, ready and 87 or 145, C.muted, 26, ANCHOR_LEFT)
            if ready then
                self:Label("rosterReady" .. i, ready, 16, -255, y-12, 54, C.green, 26, ANCHOR_RIGHT)
            end
        end
    end
    if total > 1 then
        local function turn(delta)
            local nextPage = (page-1+delta)%total
            self.selected_pal = list[math.floor(nextPage*#list/total)+1].id
            self:Render()
        end
        self:Button("rosterPrev", "<", -289, 201, 44, 30, function() turn(-1) end)
        self:Label("rosterPage", page .. " / " .. total, 17, -221, 201, 84)
        self:Button("rosterNext", ">", -153, 201, 44, 30, function() turn(1) end)
    else
        self:Label("rosterHint", "方向键切换伙伴", 15, -220, 201, 182, C.muted)
    end
    if #list == 1 then
        local plan = pal.plan and pal.plan.role
        local task = pal.downed and "等待复活" or pal.defending and "临时防卫"
            or plan and (roles[plan] or "自动分配") or pal.following and "跟随主人"
            or pal.stationed and "驻营待命" or "未派工"
        self:Card("soloTask",-324,45,198,126,"card")
        self:Label("soloTaskName","任务 · "..task,17,-324,87,185,C.wood,24)
        self:Label("soloTaskStatus",pal.status or "暂无任务进度",16,-324,50,182,C.ink,44)
        self:Label("soloTaskVitals",string.format("饱食 %d   心情 %d",
            math.floor(pal.hunger or 0),math.floor(pal.mood or 0)),16,-324,6,182,C.teal,24)
    end
    if count<6 then
        self:Image("rosterCamp","camp_settlement",-324,-151,191,64)
        if count<5 then
            self:Label("rosterCampStats","驻守 "..(data.workers or 0).."   随行 "..(data.followers or 0),16,-324,-93,200,C.ink)
        end
        if count<4 then
            self:Button("rosterExplore","查看物种图鉴",-324,-44,173,37,goto_page(self,"encyclopedia"))
        end
    end
    local profile = self:Keep("profile", function()
        local widget
        widget = self.content:AddChild(require("widgets/pccompanionprofile")(pal, function(action, args)
            if self.page ~= "pals" or self.controls.profile ~= widget then return end
            local current = widget.pal
            if not current or current.id ~= self.selected_pal then return end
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
        local durability=vein.durability or 0
        self:Card("veinArt", -255,-32,307,307,"specimen")
        self:Image("veinRock","journal_rock",-255,-99,292,106)
        self:Image("vein", "vein", -255, -10, 245)
        self:Card("vein", 158, 65, 488, 111)
        self:Label("veinState", "矿脉耐久   " .. durability .. " / 100", 23, 158, 84, 454)
        self:Meter("vein",158,41,416,durability/100,C.teal)
        self:Card("maintenance",158,-69,488,135,"inset")
        self:Image("essence","ley_essence",-31,-36,54)
        self:Label("veinCare", "地脉精华 x1    耐久 "..durability.." > "..math.min(100,durability+30),18,193,-36,375,C.ink)
        self:Button("veinMaintain", "补充一份地脉精华", 158,-95,318,42, vein.available and function() self:Send("vein_maintain", nil, { vein_id = vein.id }) end or nil, true,nil,vein.reason,"primary")
        self:Label("veinHint", vein.reason or "自动维护不消耗核心、紫宝石或裂隙材料。", 16,158,-165,464,C.muted,42)
    else
        local nursery = data.nursery or {}
        local parents = {}
        for i,p in ipairs(nursery.parents or {}) do parents[p.slot or i] = p end
        local a, b = parents[1], parents[2]
        local advanced, shared, rainbow = nursery.advanced == true, nursery.shared == true, nursery.has_rainbow == true
        local ready = a and b and a.id ~= b.id and nursery.plan and not nursery.locked and nursery.ready ~= false
        local draft = self.nursery_draft
        if not draft or draft.parent1 ~= (a and a.id) or draft.parent2 ~= (b and b.id)
            or draft.advanced ~= advanced or draft.shared ~= shared or draft.rainbow ~= rainbow
            or self.nest_id ~= nursery.id or draft.plan ~= nursery.plan then
            draft = { plan=nursery.plan, parent1=a and a.id, parent2=b and b.id, advanced=advanced, shared=shared, rainbow=rainbow }
            self.nursery_draft, self.nest_id = draft, nursery.id
            self:InvalidateConfirmation("nursery_start")
        end
        if not ready or (self.pending and self.pending.facility ~= data.facility_id) then
            self:InvalidateConfirmation("nursery_start")
        end
        for slot = 1, 2 do
            local p, x = parents[slot], slot == 1 and -277 or 277
            self:Card("parents"..slot, x, 13, 280, 231, "card")
            self:Label("parentLabel"..slot, slot == 1 and "亲代一 · 左槽" or "亲代二 · 右槽", 16, x, 107, 253, C.muted)
            if p then
                self:Portrait("parent"..slot, p, x, 47, 96)
                self:Label("parentName"..slot, (p.name or S.Species[p.species_id] or "伙伴") .. "  Lv." .. (p.level or 1), 19, x, -13, 254)
                local key, choices = "trait"..slot, {}
                for _,id in ipairs(p.abilities or {}) do choices[#choices+1] = type(id)=="table" and id.id or id end
                table.sort(choices)
                local inherit = slot == 1 or advanced
                local trait = S.Traits[draft[key] or p.selected or choices[1]]
                local text = not inherit and "高级档可继承第二项" or "遗传 · "..(trait and trait.name or "无特性")
                local canPick = inherit and #choices > 1 and not nursery.locked and p.owned ~= false
                self:Button("inheritTrait"..slot, text, x, -50, 246, 32, canPick and function()
                    local current = draft[key] or p.selected or choices[1]
                    for i,id in ipairs(choices) do if id == current then draft[key] = choices[i % #choices + 1] break end end
                    self:Render()
                end or nil, draft[key] ~= nil, nil, canPick and "点击切换可继承的特性" or text)
                local owner = p.owned == false and "队友" or "我的"
                local changed = draft.trait1 and draft.trait1 ~= a.selected or draft.trait2 and draft.trait2 ~= b.selected
                self:Label("parentAuth"..slot, owner.."伙伴"..(shared and (p.approved and not changed and " · 已授权" or " · 待授权") or ""), 15, x, -83, 255, C.ink)
            else
                self:Image("absent"..slot, "sphere", x, 33, 78)
                self:Label("parentEmpty"..slot, "在巢的第 "..slot.." 格放入伙伴球", 17, x, -41, 245, C.muted, 50)
            end
        end
        self:Image("nest", "nursery", 0, 59, 130)
        self:Image("egg", "egg", 0, -15, 46)
        local result = "放入同科的两只伙伴"
        if a and b then
            result = "幼崽随双亲之一 · Lv.1"
            if advanced and ((a.species_id=="firehound" and b.species_id=="icehound") or
                (a.species_id=="icehound" and b.species_id=="firehound")) then
                result = (rainbow or nursery.guaranteed) and "冰火变种猎犬 · 必出" or "冰火变种猎犬 · 10%"
            end
        end
        self:Label("pairHint", nursery.locked and "孵化中 · "..(nursery.progress or 0).."%" or result, 17, 0, -60, 257, C.ink)
        if nursery.locked then self:Meter("nest",0,-86,214,(nursery.progress or 0)/100,C.green)
        else self:Label("shiny", a and b and ("特殊变异概率 "..(a.shiny and b.shiny and "10%" or (a.shiny or b.shiny) and "5%" or "0.5%")) or "等待双亲",15,0,-86,255,C.teal) end
        local cost = nursery.cost or (advanced and "蜂王浆x1" or "蜂蜜x3")
        self:Card("recipe", -117, -135, 600, 47, "inset")
        local recipe = nursery.locked and "已扣除材料，双亲与幼崽已锁定"
            or (advanced and "高级" or "普通").." · "..cost.."    "..(shared and "双人联姻 · 幼崽归左槽主人" or "单人孵化")
        self:Label("recipe", recipe, 16, -117, -135, 579)
        self:Button("nurseryStart", nursery.locked and "双亲已锁定" or shared and "确认联姻方案" or "开始孵化", 304, -135, 227, 44,
            ready and (a.owned ~= false or b.owned ~= false) and function()
                self:Confirm("锁定双亲 · "..cost..(shared and " · 双方同意后交给左槽主人" or " · 确认开孵？"), "nursery_start", nil, draft)
            end or nil, true, nil, nursery.reason, "primary")
        self:Label("nurseryPreview", nursery.preview or "第3格放蜂蜜或蜂王浆，材料决定档位。", 16, 0, -182, 828, C.ink, 38)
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
        self:Card("tribute" .. i, x, -42, 265, 158, "parchment")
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
    local cleared = 0
    for id in pairs(S.Bosses) do if (defeats[id] or {}).cleared then cleared=cleared+1 end end
    self:Image("trophy","journal_crest",-285,201,37)
    self:Label("wins","已击败 "..cleared.." / 16",18,-170,201,182,C.ink)
    self:Meter("wins",60,201,238,cleared/16,C.gold)
    self:Label("winters", "共度 "..(data.winters or 0).." 个寒冬", 16, 310, 201, 205, C.muted)
    for row, entries in ipairs(S.BossRows) do
        local y = 96 - (row - 1) * 75
        local clearedRow=0
        for col=2,5 do if (defeats[entries[col]] or {}).cleared then clearedRow=clearedRow+1 end end
        self:Card("rank"..row,-367,y,112,62,"dark")
        self:Label("bossRow" .. row, entries[1], 16, -367, y+10, 107, C.cream_light, 29)
        self:Label("bossProgress"..row,clearedRow.." / 4",15,-367,y-14,93,C.paper_deep)
        for col = 2, 5 do
            local id, x = entries[col], -194 + (col - 2) * 176
            local definition, state = S.Bosses[id], defeats[id] or {}
            self:Button("boss" .. id, "", x, y, 168, 66, function()
                if self.boss_detail == id then self.boss_detail = nil else self.boss_detail = id end
                self:Render()
            end, self.boss_detail == id, nil, definition.unlock, "panel")
            self:Image("bossArt" .. id, "boss_" .. id .. (state.cleared and "_cleared" or "_silhouette"), x - 51, y, 62)
            if state.cleared then self:Image("cleared"..id,"journal_seal",x-72,y-19,25) end
            self:Label("bossName" .. id, definition.name, 15, x + 30, y + (state.cleared and 10 or 0), 99, C.ink, 34)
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
local species = require("palcraft/species")
local roles = require("palcraft/career_data").RoleNames
local notes = require("palcraft/field_notes")
local habitats, diets, activity, fieldNotes = notes.habitats, notes.diets, notes.activity, notes.fieldNotes

local function specimen(id, form)
    return {species_id=id, stage=form and "evolved" or "stage1",
        form=form and form.id, shiny=form and form.shiny, preview=true}
end

local function fieldClue(self, id)
    local def, habitat = species.Get(id), habitats[id]
    self:Image("clueScene","journal_"..habitat,190,28,339,110)
    local shadow = self:Portrait("clueShadow",specimen(id),190,47,131)
    shadow.image:SetTint(.14,.13,.11,1)
    self:Label("clueTitle",def.bred_only and "未见闻 · 繁育线索" or
        "未见闻  /  "..habitats[habitat].." · "..(activity[def.activity] or "全天"),19,190,-51,416,C.ink)
    self:Label("clueNote",fieldNotes[id] or "到对应的栖息地寻找踪迹。",16,190,-91,430,C.wood,34)
    self:Card("clueGoal",190,-147,412,54,"inset")
    self:Label("clueHint",def.bred_only and "下一步 · 高级孵化，领取新伙伴" or
        "下一步 · 在野外检查生物，或靠近观察",17,190,-147,400,C.green,36)
end

local function nextDiscovery(id, def, entry, index, selected, forms)
    if selected.shiny then
        return entry.shiny and "特殊变异已收藏 · 保留原有物种天赋" or "寻找带星标的特殊变异，实际获得后点亮"
    end
    if not entry.owned then
        if def.bred_only then return "火猎犬与冰猎犬高级孵化，领取后点亮" end
        if def.sphere then
            local ball = require("palcraft/tuning").SPHERES[def.sphere]
            if ball then return "专属球种 · 制作"..ball.name.."，野外投球收服" end
        end
        return "下一步 · 观察捕捉率，收服后点亮印章"
    end
    local route = index > 1 and selected or nil
    if not route then
        for i=2,#forms-1 do if not forms[i].unlocked then route= forms[i] break end end
    end
    if route then
        local skill = require("palcraft/pal_skills").DefaultSkillFor(id, "evolved", route.id)
        local reward = S.Skills[skill] and S.Skills[skill].name or "分支招式"
        if route.unlocked then return "已收录 · 分支招式「"..reward.."」" end
        return "还有未收录形态 · Lv.12 到伙伴页查看条件"
    end
    if not entry.shiny then return "进化分支已齐 · 继续寻找特殊变异" end
    return "全部形态已收录 · 可在下方对照立绘"
end

local function dexDetail(self, id, entry)
    local def = species.Get(id)
    local habitat = habitats[id]
    local forms = {{name="基础", unlocked=entry.owned}}
    for _,f in ipairs(def.forms) do
        forms[#forms+1]={id=f.id,name=f.name,role=f.role,element=f.element,unlocked=(entry.forms or {})[f.id]}
    end
    forms[#forms+1]={name="特殊变异",shiny=true,unlocked=entry.shiny}
    local function drawForm(key, form, x, y, size)
        if form ~= forms[1] and not form.unlocked then
            local seal = self:Keep("unknown"..key,function()
                return UI.UnknownForm(self.content,x,y,math.floor(size*.7))
            end)
            seal:SetPosition(x,y)
            return
        end
        local view=specimen(id,form~=forms[1] and form or nil)
        if form.shiny and not entry.shiny_evolved then view.stage="stage1" end
        self:Portrait(key,view,x,y,size)
    end
    local index = self.dex_form or 1
    local selected = forms[index] or forms[1]
    self:Image("habitat","journal_"..habitat,70,22,193,68)
    drawForm("specimen",selected,70,55,143)
    local hidden = index > 1 and not selected.shiny and not selected.unlocked
    local specimen_name = S.Species[id].." · "..(hidden and "进化 "..(index-1) or selected.name)
    local name_units = 0
    for glyph in specimen_name:gmatch("[^\128-\191][\128-\191]*") do name_units = name_units + (#glyph > 1 and 1 or .56) end
    self:Label("speciesName",specimen_name,math.min(20,math.max(16,math.floor(241/name_units))),288,100,247,C.ink)
    self:Label("specialty",(S.Attributes[not hidden and selected.element or def.element] or "普通").." · "..(roles[not hidden and selected.role or def.primary] or "工作")..
        " · "..(selected.unlocked and "已获得" or index==1 and "已见闻" or "未解锁"),16,288,69,242,C.green)
    for i,stat in ipairs({{"生命",def.health,550,C.red},{"攻击",def.damage,60,C.gold}}) do
        local y=61-i*30
        self:Label("stat"..i,stat[1],15,188,y,43,C.ink)
        self:Meter("value"..i,279,y,118,stat[2]/stat[3],stat[4])
        self:Label("number"..i,stat[2],16,378,y,52,C.ink)
    end
    self:Label("habits",habitats[habitat].."  /  "..(activity[def.activity] or "全天").."  /  "..(diets[def.diet] or "杂食").."  ·  同级形态共享基础数值",15,190,-33,424,C.muted)
    self:Label("how",nextDiscovery(id,def,entry,index,selected,forms),16,190,-62,425,C.ink)
    local collected = 0
    for _, row in ipairs(forms) do if row.unlocked then collected=collected+1 end end
    self:Label("formsTitle","形态收录 "..collected.." / "..#forms.."  ·  点选查看",16,190,-91,416,C.muted)
    local stride=math.min(102,420/#forms)
    for i,f in ipairs(forms) do
        local x=190+(i-(#forms+1)/2)*stride
        self:Button("form"..i,"",x,-146,stride-5,78,function()
            self.dex_form=i self:Render()
        end,i==index,nil,f.unlocked and f.name.." · 已获得" or i==1 and "基础 · 已见闻" or "获得后解锁立绘","card")
        drawForm("thumb"..i,f,x,-136,49)
        self:Label("formLabel"..i,i==1 and "基础" or f.shiny and (stride-8 >= 70 and "特殊变异" or "变异") or "进化 "..(i-1),14,x,-171,stride-8,C.ink)
        if f.unlocked then self:Image("earned"..i,"journal_seal",x+stride/2-14,-119,19) end
    end
end

function pages.encyclopedia(self, data)
    tabs(self,"encyclopedia")
    local seen = data.encyclopedia or {}
    local total, owned, variant, list, selected = 0,0,0,{},nil
    self.dex_filter=self.dex_filter or 1
    for _,id in ipairs(S.SpeciesOrder) do
        local state=seen[id]
        if state then
            total=total+1
            if state.owned then owned=owned+1 end
            if state.shiny then variant=variant+1 end
        end
        local role=species.Get(id).primary
        local category=role=="guard" and 3 or role=="haul" and 4 or 2
        if self.dex_filter==1 or self.dex_filter==category then
            list[#list+1]=id
            if id==self.dex_selected or state and not selected then selected=id end
        end
    end
    selected = selected or list[1]
    if self.dex_selected~=selected then self.dex_selected,self.dex_form=selected,1 end
    self:Image("dexBook","journal_book",-286,201,41)
    self:Label("dexCount","见闻 "..total.." / "..#S.SpeciesOrder,18,-182,201,155)
    self:Meter("dexProgress",0,201,184,total/#S.SpeciesOrder,C.gold)
    self:Label("collected","收服 "..owned.."  ·  特殊变异 "..variant,17,266,201,290,C.ink)
    self:Card("indexPage",-233,-34,378,331,"inset")
    self:Card("fieldPage",190,-34,458,331,"parchment")
    for i,label in ipairs({"全部","生产","守卫","运输"}) do
        self:Button("dexFilter"..i,label,-368+(i-1)*90,105,85,31,function()
            self.dex_filter=i self:Render()
        end,i==self.dex_filter)
    end
    local cols = #list>20 and 7 or #list>9 and 5 or 3
    local rows = math.ceil(#list/cols)
    local side = math.min(92,math.floor(358/cols)-3,math.floor(256/rows)-3)
    for i,id in ipairs(list) do
        local row = math.floor((i-1)/cols)
        local inRow = math.min(cols,#list-row*cols)
        local x = -233+((i-1)%cols-(inRow-1)/2)*(side+3)
        local y = -49+((rows-1)/2-row)*(side+6)
        local known = seen[id]
        self:Button("dexCard"..i,"",x,y,side,side,function()
            self.dex_selected,self.dex_form=id,1 self:Render()
        end,selected==id,nil,known and S.Species[id] or "尚未见闻 · 查看线索","card")
        -- The key contains the size: portrait widgets retain their original dimensions.
        local icon=self:Portrait("dex"..i.."s"..side,specimen(id),x,y,side-6)
        if not known then icon.image:SetTint(.15,.13,.10,1) end
        if known and known.owned then self:Image("seal"..i,"journal_seal",x+side/2-7,y-side/2+7,16) end
    end
    if selected and seen[selected] then dexDetail(self,selected,seen[selected])
    elseif selected then fieldClue(self,selected)
    else
        self:Image("blankBook","journal_book",190,12,165)
        self:Label("dexPrompt","尚未见闻 · 靠近荒野生物即可记录",19,190,-106,423,C.ink)
    end
end
pages.jobs = require("screens/pcworkplan")
require("screens/pc_operationpages")(pages)
require("screens/pc_defensepages")(pages)
return pages
