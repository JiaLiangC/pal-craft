local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Image = require("widgets/image")
local Text = require("widgets/text")
local TextButton = require("widgets/textbutton")
local network = require("palcraft/network")

local ManagementScreen = Class(Screen, function(self, snapshot)
    Screen._ctor(self, "PalCraftManagement")
    self.root = self:AddChild(Widget("root"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    local background = self.root:AddChild(Image("images/global.xml", "square.tex"))
    background:SetSize(1160, 720)
    background:SetTint(0.07, 0.12, 0.11, 0.97)
    self.content = self.root:AddChild(Widget("content"))
    self.pal_page, self.station_page = 1, 1
    self.detail_tab = "base"
    self.member_page, self.workshop_page = 1, 1
    self:UpdateSnapshot(snapshot)
    if ThePlayer ~= nil then
        self.refresh_task = ThePlayer:DoPeriodicTask(3, function()
            if TheFrontEnd:GetActiveScreen() == self then self:Send("refresh") end
        end)
    end
end)

function ManagementScreen:Label(text, size, x, y, width, height)
    local widget = self.content:AddChild(Text(BODYTEXTFONT, size, text))
    widget:SetPosition(x, y)
    if width ~= nil then
        widget:SetRegionSize(width, height or 40)
        widget:SetHAlign(ANCHOR_LEFT)
        widget:EnableWordWrap(true)
    end
    return widget
end
function ManagementScreen:Button(text, x, y, callback)
    local button = self.content:AddChild(TextButton())
    button:SetText(text)
    button:SetTextSize(20)
    button:SetPosition(x, y)
    button:SetOnClick(callback)
    return button
end
function ManagementScreen:Send(operation, palid, stationid)
    if network.Send ~= nil then network.Send(self.snapshot.id, operation, palid or self.selected_pal or "", stationid or self.selected_station or "") end
end
function ManagementScreen:UpdateSnapshot(snapshot)
    self.snapshot = snapshot
    local function exists(list, id)
        for _, entry in ipairs(list) do if entry.id == id then return true end end
        return false
    end
    if not exists(snapshot.pals, self.selected_pal) then self.selected_pal = snapshot.pals[1] ~= nil and snapshot.pals[1].id or nil end
    if not exists(snapshot.stations, self.selected_station) then self.selected_station = snapshot.stations[1] ~= nil and snapshot.stations[1].id or nil end
    self.pal_page = math.max(1, math.min(self.pal_page, math.ceil(#snapshot.pals / 6)))
    self.station_page = math.max(1, math.min(self.station_page, math.ceil(#snapshot.stations / 6)))
    self:Render()
end
function ManagementScreen:Render()
    self.content:KillAllChildren()
    local data = self.snapshot
    self:Label("永恒领域 · 基地人事簿", 30, 0, 315)
    self:Button("离队记录", -455, 315, function() self.detail_tab = "archive" self:Render() end)
    self:Button("成员授权", -310, 315, function() self.detail_tab = "members" self:Render() end)
    self:Button("升级基地", 365, 315, function() self:Send("base_upgrade") end)
    if data.support ~= nil then
        local days = type(data.support.food_days) == "number" and string.format("%.1f 天", data.support.food_days) or "暂无消耗估算"
        self:Label("基地 " .. (data.level or 1) .. " 级 · 岗位 " .. (data.report and data.report.workers or #data.pals)
            .. "/" .. (data.worker_limit or 3) .. " · 后勤 " .. data.support.used .. "/" .. data.support.capacity
            .. " · 通用饲料折算约 " .. days, 16, 0, 290)
    end
    self:Button("制度：" .. ({ "养生摸鱼", "标准劳作", "极限 996" })[data.mode], -365, 268, function() self:Send("mode") end)
    self:Button("伙食：" .. ({ "基础口粮", "熟食待遇", "料理待遇" })[data.rations], -40, 268, function() self:Send("rations") end)
    self:Button("轮休：" .. ({ "短休 0.125 天", "常规 0.25 天", "充裕 0.375 天" })[data.rest], 285, 268, function() self:Send("rest") end)
    self:Button("关闭", 510, 315, function() TheFrontEnd:PopScreen(self) end)
    self:Label("伙伴 / 当天状态", 24, -395, 216)
    self:Label("岗位 / 住所", 24, -65, 216)
    self:Label("伙伴履历", 24, 340, 216)

    local selected_pal, selected_station
    for _, pal in ipairs(data.pals) do if pal.id == self.selected_pal then selected_pal = pal end end
    for _, station in ipairs(data.stations) do if station.id == self.selected_station then selected_station = station end end
    for row = 1, 6 do
        local pal = data.pals[(self.pal_page - 1) * 6 + row]
        if pal ~= nil then
            local current = pal
            self:Button((pal.id == self.selected_pal and "[选中] " or "") .. pal.name .. " / " .. pal.species,
                -390, 174 - (row - 1) * 44, function() self.selected_pal = current.id self:Render() end)
            self:Label(pal.status, 16, -390, 153 - (row - 1) * 44, 280, 22)
        end
        local station = data.stations[(self.station_page - 1) * 6 + row]
        if station ~= nil then
            local current = station
            self:Button((station.id == self.selected_station and "[选中] " or "") .. station.name,
                -65, 174 - (row - 1) * 44, function() self.selected_station = current.id self:Render() end)
            self:Label(station.role_name .. " / 编制 " .. station.capacity .. " / 优先 " .. station.priority,
                16, -65, 153 - (row - 1) * 44, 260, 22)
        end
    end
    self:Button("上一页", -470, -117, function() self.pal_page = math.max(1, self.pal_page - 1) self:Render() end)
    self:Button("下一页", -315, -117, function() self.pal_page = math.min(math.max(1, math.ceil(#data.pals / 6)), self.pal_page + 1) self:Render() end)
    self:Button("上一页", -140, -117, function() self.station_page = math.max(1, self.station_page - 1) self:Render() end)
    self:Button("下一页", 15, -117, function() self.station_page = math.min(math.max(1, math.ceil(#data.stations / 6)), self.station_page + 1) self:Render() end)

    self:Button("基地", 185, 176, function() self.detail_tab = "base" self:Render() end)
    self:Button("概况", 235, 176, function() self.detail_tab = "overview" self:Render() end)
    self:Button("专精", 285, 176, function() self.detail_tab = "specialty" self:Render() end)
    self:Button("词条", 335, 176, function() self.detail_tab = "traits" self:Render() end)
    self:Button("熟练", 385, 176, function() self.detail_tab = "skills" self:Render() end)
    self:Button("履历", 435, 176, function() self.detail_tab = "history" self:Render() end)
    self:Button("补给", 485, 176, function() self.detail_tab = "supply" self:Render() end)
    if self.detail_tab == "base" then
        local report = data.report or {}
        local days = type(data.support.food_days) == "number" and string.format("%.1f", data.support.food_days) or "未知"
        local lines = { "基地 " .. (data.level or 1) .. " 级 · 编制逐步开放 3 / 5 / 8",
            "升级需要：" .. (data.upgrade_cost or "查看基地等级"),
            "今日确认产物：" .. (report.production or 0) .. " 件",
            "今日搬运：" .. (report.transported or 0) .. " 件",
            "今日进食 " .. (report.food_consumed or 0) .. " / 耗材 " .. (report.materials_consumed or 0) .. " 件",
            "工作 / 通勤：" .. string.format("%.2f / %.2f 天", (report.work or 0) / (data.day_length or 480), (report.commute or 0) / (data.day_length or 480)),
            "通勤占比：" .. (report.commute_percent or 0) .. "%（仅工作与通勤）",
            "通用饲料库存：" .. data.support.food .. " 份",
            "当前队伍耗粮估算：" .. string.format("%.1f 份饲料 / 天", data.support.daily_consumption or 0),
            "已制作折算：" .. string.format("%.1f 份 / 天", data.support.daily_production or 0),
            "按当前消耗折算约 " .. days .. " 天",
            "今日等待：" .. string.format("%.2f 天", (report.wait or 0) / (data.day_length or 480)),
            "未计腐败、其他食品与未来收成。", "当前需要处理：" }
        for i, alert in ipairs(data.alerts or {}) do if i <= 2 then lines[#lines + 1] = alert end end
        if #(data.alerts or {}) == 0 then lines[#lines + 1] = "暂无紧急问题，可检查产线或外出探索。" end
        local label = self:Label(table.concat(lines, "\n"), 16, 345, -8, 360, 320)
        label:SetVAlign(ANCHOR_TOP)
        self:Button("安排选中伙伴休养", 345, -187, function() self:Send("recover") end)
    elseif self.detail_tab == "members" then
        local members = data.members or {}
        self.member_page = math.max(1, math.min(self.member_page, math.max(1, #members)))
        local member = members[self.member_page]
        local owner = ThePlayer ~= nil and ThePlayer.userid == data.owner
        local lines = { "私人基地 / 显式成员授权", "成员共用本地设施、补给与岗位。", "伙伴私人归属不会转移。",
            "只有基地主人能授权或撤销。", "新成员须在监工台附近。", "" }
        if member ~= nil then
            lines[#lines + 1] = "玩家：" .. member.name
            lines[#lines + 1] = member.authorized and "当前：已授权" or "当前：未授权"
            if owner then self:Button(member.authorized and "撤销授权" or "授权共管", 345, -90, function() self:Send("member", member.id, "") end) end
        else lines[#lines + 1] = "附近没有其他在线玩家。" end
        local label = self:Label(table.concat(lines, "\n"), 17, 345, 5, 360, 300)
        label:SetVAlign(ANCHOR_TOP)
        self:Button("切换玩家", 345, -140, function() self.member_page = self.member_page % math.max(1, #members) + 1 self:Render() end)
    elseif self.detail_tab == "supply" then
        local workshops = data.workshops or {}
        self.workshop_page = math.max(1, math.min(self.workshop_page, math.max(1, #workshops)))
        local workshop = workshops[self.workshop_page]
        local labels = require("palcraft/strings").SupplyStatus
        local lines = { "自动补给台：" .. #workshops .. " 座", "日常饲料不再决定队伍编制。", "正常收放免费，首次许可保留。",
            "制作会消耗真实原料，达到目标后停止。", "一级：饲料；二级：维护包；", "三级：灵性补给。" }
        if workshop ~= nil then
            local targets = workshop.targets or {}
            lines[#lines + 1] = "状态：" .. (labels[workshop.status] or tostring(workshop.status or "等待原料"))
            if workshop.recipe ~= nil then
                local recipes = { ration = "饲料", toolkit = "维护包", spiritfeed = "灵性补给" }
                lines[#lines + 1] = "制作：" .. (recipes[workshop.recipe] or workshop.recipe)
                    .. " " .. math.floor(workshop.progress or 0) .. "%"
                lines[#lines + 1] = "剩余约 " .. math.ceil(workshop.remaining_time or 0) .. " 秒"
            end
            if workshop.missing_text ~= nil then lines[#lines + 1] = "需要：" .. workshop.missing_text end
            if workshop.reserved ~= nil then lines[#lines + 1] = "保留种子 " .. (workshop.reserved.seeds or 0) .. " 粒供播种。" end
            lines[#lines + 1] = "目标：饲料 " .. (targets.pc_pal_ration or 0) .. " / 维护包 " .. (targets.pc_pal_toolkit or 0)
            lines[#lines + 1] = "灵性补给 " .. (targets.pc_pal_spiritfeed or 0)
            for i, setting in ipairs({ { "饲料", "ration" }, { "维护包", "toolkit" }, { "灵性补给", "spirit" } }) do
                local key = setting[2]
                self:Button(setting[1] .. "目标+4", 205 + (i - 1) * 135, -117, function() self:Send("supply_target", key, workshop.id) end)
            end
            self:Button("切换补给台", 345, -165, function() self.workshop_page = self.workshop_page % #workshops + 1 self:Render() end)
        else lines[#lines + 1] = "建造自动补给台并放入浆果和种子。" end
        local label = self:Label(table.concat(lines, "\n"), 16, 345, 25, 360, 260)
        label:SetVAlign(ANCHOR_TOP)
    elseif self.detail_tab == "archive" then
        local lines = { "最近的离队记录：" }
        for _, entry in ipairs(data.archive or {}) do lines[#lines + 1] = entry end
        if #lines == 1 then lines[#lines + 1] = "暂无离队伙伴。" end
        local label = self:Label(table.concat(lines, "\n"), 16, 345, -8, 360, 350)
        label:SetVAlign(ANCHOR_TOP)
    elseif selected_pal ~= nil then
        local pal = selected_pal
        local lines = { pal.name .. " · " .. pal.title, pal.personality .. " / 偏好 " .. pal.preference,
            "满意度 " .. pal.satisfaction .. "（" .. pal.mood .. "）", "饱食 " .. pal.hunger .. " / 理智 " .. pal.sanity,
            pal.status, "岗位：" .. pal.station .. " / " .. (pal.shift == "night" and "夜班" or "白班"), "住所：" .. pal.home,
            "今日工作 " .. pal.work .. " 天 / 通勤 " .. pal.commute .. " 天", "今日休息 " .. pal.rest .. " 天",
            "累计产物 " .. pal.production .. " 件 / 送货 " .. pal.transported .. " 件",
            "战斗 " .. pal.battles .. " 次 / 获救 " .. pal.rescues .. " 次", "喜爱：" .. pal.favorite, "搭档：" .. pal.buddy }
        if pal.grief > 0 then lines[#lines + 1] = "哀伤剩余 " .. pal.grief .. " 天" end
        if pal.shadow_risk then lines[#lines + 1] = "过劳高风险：停止996并安排休养。"
        elseif (pal.overwork or 0) > 0 then lines[#lines + 1] = "过劳累计 " .. pal.overwork .. " 天，休养可降低。" end
        if self.detail_tab == "specialty" then
            lines = { "主职：" .. pal.main_role, "食性：" .. pal.diet, "当前喜爱：" .. pal.favorite,
                "随行：" .. pal.adventure,
                pal.has_haul and "基础拾运上限：" .. pal.carry .. " 件" or "没有搬运职能，只自运产物", "适应性：" .. table.concat(pal.adaptations, " / "),
                "长处：", (pal.strength:gsub("，", "\n"):gsub("；", "\n")),
                "短处：", (pal.weakness:gsub("，", "\n"):gsub("；", "\n")),
                "环境系数：" .. pal.habitat_efficiency .. "%", "供给与需求系数：" .. pal.supply_efficiency .. "%",
                "最爱食物增益：" .. (pal.liked_meal and "生效中" or "无"),
                "熟练度不会增加新的适应性。" }
        elseif self.detail_tab == "traits" then
            lines = { "最多四个词条，不增加物种职能：" }
            for _, detail in ipairs(pal.trait_details) do
                lines[#lines + 1] = (detail:gsub("；", "\n"):gsub("，", "\n"))
            end
        elseif self.detail_tab == "skills" then
            lines = { pal.title, "累计从事各工种的实际工作时间：" }
            for _, skill in ipairs(pal.skills) do lines[#lines + 1] = skill end
            lines[#lines + 1] = "熟练门槛：1 / 3 / 7 个工作天"
            lines[#lines + 1] = "成长改善效率、工作量、运输或维护。"
        elseif self.detail_tab == "history" then
            lines = { pal.name .. " · 档案始于第 " .. pal.day .. " 天", "最近八条经历：" }
            for _, entry in ipairs(pal.journal) do lines[#lines + 1] = entry end
        elseif self.detail_tab == "personal_supply" then
            lines = { "后勤占用：" .. pal.points, "耗粮倍率：" .. pal.food_rate,
                "正常收放免费", "首次安置：" .. pal.license, "维护耗材：" .. pal.maintenance,
                pal.interval > 0 and "基准维护周期：" .. pal.interval .. " 个有效工作天" or "没有额外工具维护周期",
                pal.interval > 0 and "已累计负荷：" .. pal.wear .. " 天" or "仍需日常食物与后勤支持",
                "累计供给不足：" .. pal.shortage .. " 天", data.pacing.warning .. " 天预警，" .. data.pacing.strike .. " 天罢工。",
                "补给和休养立即开始改善。", "长期过劳才产生永久暗影风险。",
                "当前供给与需求系数：" .. pal.supply_efficiency .. "%" }
        end
        local label = self:Label(table.concat(lines, "\n"), 16, 345, -8, 360, 320)
        label:SetVAlign(ANCHOR_TOP)
        if self.detail_tab == "overview" or self.detail_tab == "personal_supply" then
            self:Button(self.detail_tab == "overview" and "个人维护账单" or "返回概况", 345, -185, function()
                self.detail_tab = self.detail_tab == "overview" and "personal_supply" or "overview"
                self:Render()
            end)
        end
    else self:Label("暂无可管理的伙伴。", 20, 340, 100) end
    if selected_station ~= nil then
        local station = selected_station
        local text = station.role == "home" and "住户：" .. station.residents
            or "专职：" .. station.primary .. "\n替补：" .. station.reserve
        self:Label(text, 17, -220, -160, 610, 55)
    end
    self:Button(selected_station ~= nil and selected_station.role == "home" and "设为住所" or "指派专职", -450, -220, function() self:Send("assign") end)
    self:Button("指派替补", -225, -220, function() self:Send("reserve") end)
    self:Button("解除岗位", 0, -220, function() self:Send("unassign") end)
    self:Button("切换班次", 225, -220, function() self:Send("shift") end)
    self:Button("解除住所", 450, -220, function() self:Send("home_unassign") end)
    self:Button("岗位牌换工种", -450, -267, function() self:Send("role") end)
    self:Button("调整编制", -225, -267, function() self:Send("capacity") end)
    self:Button("调整优先级", 0, -267, function() self:Send("priority") end)
    self:Button("改善住所", 225, -267, function() self:Send("upgrade") end)
    self:Button("清空岗位名单", 450, -267, function() self:Send("clear") end)
    self:Label(data.message, 18, 0, -323, 1080, 36)
end
function ManagementScreen:OnControl(control, down)
    if ManagementScreen._base.OnControl(self, control, down) then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then TheFrontEnd:PopScreen(self) return true end
end
function ManagementScreen:OnDestroy()
    if self.refresh_task ~= nil then self.refresh_task:Cancel() end
    ManagementScreen._base.OnDestroy(self)
end
return ManagementScreen
