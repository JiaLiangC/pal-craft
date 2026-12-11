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
    self.detail_tab = "overview"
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
    if width ~= nil then widget:SetRegionSize(width, height or 40) widget:SetHAlign(ANCHOR_LEFT) end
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
function ManagementScreen:Send(operation)
    if network.Send ~= nil then network.Send(self.snapshot.id, operation, self.selected_pal or "", self.selected_station or "") end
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
    if data.support ~= nil then
        self:Label("后勤占用 " .. data.support.used .. " / " .. data.support.capacity .. " · 营位 " .. data.support.housing
            .. " · 饲料储备 " .. data.support.food .. "（每点后勤需两份储备）", 16, 0, 290)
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

    if self.detail_tab == "archive" then
        local lines = { "最近的离队记录：" }
        for _, entry in ipairs(data.archive or {}) do lines[#lines + 1] = entry end
        if #lines == 1 then lines[#lines + 1] = "暂无离队伙伴。" end
        local label = self:Label(table.concat(lines, "\n"), 16, 345, -8, 360, 350)
        label:SetVAlign(ANCHOR_TOP)
        self:Button("返回伙伴概况", 345, 176, function() self.detail_tab = "overview" self:Render() end)
    elseif selected_pal ~= nil then
        local pal = selected_pal
        self:Button("概况", 185, 176, function() self.detail_tab = "overview" self:Render() end)
        self:Button("专精", 245, 176, function() self.detail_tab = "specialty" self:Render() end)
        self:Button("词条", 305, 176, function() self.detail_tab = "traits" self:Render() end)
        self:Button("熟练", 365, 176, function() self.detail_tab = "skills" self:Render() end)
        self:Button("履历", 425, 176, function() self.detail_tab = "history" self:Render() end)
        self:Button("补给", 485, 176, function() self.detail_tab = "supply" self:Render() end)
        local lines = { pal.name .. " · " .. pal.title, pal.personality .. " / 偏好 " .. pal.preference,
            "满意度 " .. pal.satisfaction .. "（" .. pal.mood .. "）", "饱食 " .. pal.hunger .. " / 理智 " .. pal.sanity,
            pal.status, "岗位：" .. pal.station .. " / " .. (pal.shift == "night" and "夜班" or "白班"), "住所：" .. pal.home,
            "今日工作 " .. pal.work .. " 天 / 通勤 " .. pal.commute .. " 天", "今日休息 " .. pal.rest .. " 天",
            "累计产物 " .. pal.production .. " 件 / 送货 " .. pal.transported .. " 件",
            "战斗 " .. pal.battles .. " 次 / 获救 " .. pal.rescues .. " 次", "喜爱：" .. pal.favorite, "搭档：" .. pal.buddy }
        if pal.grief > 0 then lines[#lines + 1] = "哀伤剩余 " .. pal.grief .. " 天" end
        if self.detail_tab == "specialty" then
            lines = { "主职：" .. pal.main_role, "食性：" .. pal.diet, "当前喜爱：" .. pal.favorite,
                pal.has_haul and "拾运上限：" .. pal.carry .. " 件" or "没有搬运职能，只自运产物", "适应性：" .. table.concat(pal.adaptations, " / "),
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
            lines[#lines + 1] = "每级工作效率增加 10%，最多 30%。"
        elseif self.detail_tab == "history" then
            lines = { pal.name .. " · 档案始于第 " .. pal.day .. " 天", "最近八条经历：" }
            for _, entry in ipairs(pal.journal) do lines[#lines + 1] = entry end
        elseif self.detail_tab == "supply" then
            lines = { "后勤占用：" .. pal.points, "耗粮倍率：" .. pal.food_rate,
                "每次释放：饲料×" .. pal.points, "首次安置：" .. pal.license, "维护耗材：" .. pal.maintenance,
                pal.interval > 0 and "维护周期：" .. pal.interval .. " 个有效工作天" or "没有额外工具维护周期",
                pal.interval > 0 and "已累计负荷：" .. pal.wear .. " 天" or "仍需日常食物与后勤支持",
                "累计供给不足：" .. pal.shortage .. " 天", data.pacing.warning .. " 天预警，" .. data.pacing.strike .. " 天罢工，" .. data.pacing.desert .. " 天叛逃。",
                "供给稳定 " .. data.pacing.stable .. " 天后逐步恢复。", "叛逃后 " .. data.pacing.recover .. " 天内可尝试追回。",
                "当前供给与需求系数：" .. pal.supply_efficiency .. "%" }
        end
        local label = self:Label(table.concat(lines, "\n"), 17, 345, -8, 360, 320)
        label:SetVAlign(ANCHOR_TOP)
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
