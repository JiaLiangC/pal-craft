local UI = require("palcraft/forgeui")
local C = UI.colors
local tuning = require("palcraft/tuning")
local catalog = require("palcraft/career_data")
local species = require("palcraft/species")
local supply_states = require("palcraft/strings").SupplyStatus
local network = require("palcraft/network")
local pages = {}

local function postIcon(role) return role == "home" and "bed" or role end
local shortRole = { gather = "采集", tend = "照料", apiary = "采蜜" }
local function minLabel(value) return value > 9999 and "9999+" or tostring(value) end
local function atRisk(pal)
    return pal.shadow_risk or pal.sanity < 20 or pal.hunger < 30 or pal.labor >= 2
end
local function jump(self, page, pal)
    return function() self:Navigate(page, pal) end
end
local function send(self, op, pal, station)
    return function() self:Send(op, pal, station) end
end
local function confirm(self, text, op, pal, station)
    return function() self:Confirm(text, op, pal, station) end
end

pages.hints = {
    base = "营地日报   /   统计随世界天数重置",
    upgrade = "先看缺什么。把材料放进允许取用的仓库或随身带到监工台。",
    pals = "伙伴手册   /   休养期间不领取工作，恢复后返回岗位",
    jobs = "专职只做这一项，优先有空还会帮其他忙。指定野外林场和收货箱请去「工作区域」。",
    supply = "饲料天数按当前消耗折算，未计其他食物、腐败及未来收成",
    welfare = "生火和制冷按标准制度计费，长期高压劳动会累积过劳风险",
    members = "仅主人可授权或撤销   /   成员共管本地设施、岗位与补给，伙伴仍归各自所有",
    locator = "仅显示自己在当前地表或洞穴的伙伴；已收进球内、其他层的伙伴不在本页。指引不会传送或移动镜头。",
    revival = "仅本人能复活和领取伙伴。材料已包含制球费用，原装备和携带物仍留在遇难处。",
}

function pages.base(self, data)
    local report, crew = data.report, data.pals
    self:Label("crew", "驻地与随行伙伴", 23, -437, 164, 220, C.gold)
    local offset = self:Pager("pal_page", crew, 8, 102, 164)
    for i = 1, 8 do
        local x, y = -450 + (i - 1) % 4 * 177, i > 4 and -108 or 59
        local pal = crew[offset + i]
        local key = "crew" .. i
        if pal then
            local risk = atRisk(pal)
            self:Button(key, "", x, y, 171, 160, jump(self, "pals", pal), risk and "danger",
                nil, pal.name .. " · " .. pal.species .. "\n" .. pal.status, "panel")
            self:Image(key .. "role", species.Get(pal.species_id).primary, x - 54, y + 51, 30)
            self:Portrait(key, pal, x, y + 27, 73)
            if risk then self:Image(key .. "alert", "alert", x + 52, y + 49, 29) end
            self:Label(key .. "name", pal.name, 21, x, y - 16, 153, C.cream)
            local state = (pal.duty and pal.duty.role and catalog.RoleNames[pal.duty.role] .. " · " or "")
                .. (pal.following and "随行" or catalog.Status[pal.status_id] or pal.status)
            self:Label(key .. "status", state, 16, x, y - 38, 151, risk and C.red or C.teal)
            self:Meter(key .. "hp", x, y - 56, 128, pal.health / math.max(1, pal.maxhealth), C.red)
        else
            self:Image(key .. "blank", "slot_iron", x, y, 145, 145)
            self:Label(key .. "vacancy", i <= data.worker_limit and "空位" or "升级解锁", 17, x, y, 128, C.muted)
        end
    end
    self:Button("crewJobs", "安排工作", -425, -222, 207, 42, jump(self, "jobs"), false, "workpost")
    self:Button("crewRest", "制度与轮休", -195, -222, 207, 42, jump(self, "welfare"), false, "bed")
    self:Button("crewFind", "伙伴定位", 35, -222, 207, 42, jump(self, "locator"), false, "paw")

    local x = 357
    self:Image("report", "panel", x, -30, 363, 430)
    self:Label("report", "今日经营", 24, x, 145, 300, C.gold)
    local metrics = { { "产物", report.production, "smelt" }, { "搬运", report.transported, "haul" },
        { "进食", report.food_consumed, "ration" }, { "耗材", report.materials_consumed, "toolkit" } }
    for i, entry in ipairs(metrics) do
        local mx, my = 248 + (i - 1) % 2 * 148, i <= 2 and 98 or 52
        self:Image("metric" .. i, entry[3], mx - 27, my, 29)
        self:Label("metric" .. i, entry[1] .. "  " .. minLabel(entry[2]), 19, mx + 34, my, 115)
    end
    self:Label("travel", "通勤占比   " .. report.commute_percent .. "%", 18, x, 4, 315, C.muted)
    self:Meter("travel", x, -14, 276, report.commute_percent / 100, report.commute_percent >= 40 and C.red or C.teal)
    self:Label("days", string.format("工作 %.2f  /  通勤 %.2f  /  等待 %.2f 天",
        report.work / data.day_length, report.commute / data.day_length, report.wait / data.day_length), 16, x, -39, 324, C.muted)
    local alerts = data.alerts
    local index = self:Pager("alert_page", alerts, 1, x + 64, -82) + 1
    self:Label("alert_title", #alerts > 0 and "待处理" or "运转正常", 21, #alerts > 1 and x - 78 or x,
        -82, 127, #alerts > 0 and C.red or C.teal)
    self:Label("alert_body", alerts[index] or ("通用饲料库存  " .. data.support.food .. " 份"), 19, x, -128, 280, C.cream, 59)
    local risk
    for _, entry in ipairs(crew) do
        if entry.shadow_risk and alerts[index] and alerts[index]:find(entry.name, 1, true) then risk = entry break end
    end
    local warning = alerts[index]
    local destination = warning and data.readiness.alert == warning and { "补充战备", "battle", "guard" }
        or warning and warning:find(catalog.Status.storage_full, 1, true) and { "检查收货箱", "warehouse", "storage" }
        or warning and warning:find(catalog.Status.blocked, 1, true) and { "查看受阻区域", "areas", "workpost" }
        or warning and warning:find(catalog.Status.no_food, 1, true) and { "检查口粮待遇", "welfare", "feeder" }
        or warning and warning:find(catalog.Status.maintenance, 1, true) and { "检查补给箱", "warehouse", "supply" }
        or warning and warning:find(catalog.Status.strike, 1, true) and { "查看伙伴状况", "pals", "paw" }
        or warning and warning:find("通勤", 1, true) and { "查看工作区域", "areas", "workpost" }
        or { "查看生产", "supply", "workshop" }
    self:Button("reportTarget", risk and "查看过劳伙伴" or destination[1], x, -193, 258, 40,
        risk and jump(self, "pals", risk) or jump(self, destination[2]), false, risk and "alert" or destination[3])
end

function pages.pals(self, data, pal)
    if pal == nil then
        self:Image("empty_pals", "paw", 0, 40, 110)
        self:Label("empty_pals", "基地范围内尚无可管理的伙伴", 24, 0, -56, 670, C.gold)
        return
    end
    local offset = self:Pager("pal_page", data.pals, 6, -448, -231)
    for i = 1, 6 do
        local entry = data.pals[offset + i]
        if entry then
            local y = 155 - (i - 1) * 42
            self:Button("pal" .. i, entry.name, -448, y, 176, 39, jump(self, "pals", entry),
                pal.id == entry.id, species.Get(entry.species_id).primary, entry.species .. " / " .. entry.status)
        end
    end
    local mine = ThePlayer and ThePlayer.userid == pal.owner
    self:Button("palOrders", "伙伴指令", -448, -107, 176, 39, mine and not pal.order_distant and send(self, "open_orders", pal.id, "") or nil,
        true, "paw", not mine and "这是其他玩家的伙伴，请由主人下令。" or pal.order_distant
            and "未驻守的伙伴需要靠近后右键，或先安排它在此驻守。" or "跟随、待命、休息及临时指令")
    self:Button("palDuty", "安排岗位", -448, -150, 176, 39, jump(self, "jobs", pal), false, "workpost")
    self:Button("palRecover", "安排休养", -448, -193, 176, 39, not pal.fighting and send(self, "recover") or nil,
        atRisk(pal), "bed", pal.fighting and "正在战斗，脱战后才能安排休养。" or "白班伙伴天黑回窝，手动休养可提前休息。")
    local profile = self:Keep("profile", function()
        local widget = self.content:AddChild(require("widgets/pccompanionprofile")(pal))
        widget:SetPosition(91, -24)
        return widget
    end)
    if profile.pc_data ~= pal then profile:SetPal(pal) profile.pc_data = pal end
end

local function rolePicker(self, station)
    self:Label("choose", "岗位牌   /   选择工种", 26, 0, 149, 700, C.gold)
    for i, role in ipairs(catalog.Roles) do
        local x, y = -450 + (i - 1) % 7 * 150, i > 7 and -72 or 47
        local selected = role == station.role
        local text = "更换为" .. catalog.RoleNames[role] .. "将解除该岗位现有员工。"
        local localOnly = station.remote and not require("palcraft/routes").IsFieldRole(role)
        local staffed = station.primary_count + station.reserve_count + station.hauler_count > 0
        local click
        if not selected and not localOnly then
            click = staffed and confirm(self, text, "role_set", role, station.id) or send(self, "role_set", role, station.id)
        end
        self:Button("role" .. i, "", x, y, 136, 112, click, selected, nil, selected and "当前工种，不需要重新设置。"
            or localOnly and "这个工种只能在基地内安排，请回到工作分配。" or nil, "panel")
        self:Image("role" .. i, role, x, y + 14, 59)
        self:Label("role" .. i, catalog.RoleNames[role] .. (localOnly and "·限基地" or ""), 17, x, y - 29, 122, selected and C.teal or C.cream)
    end
    self:Button("return", "返回岗位", 0, -193, 230, 44, function()
        self.pending, self.role_picker = nil, nil
        self:Render()
    end)
end

local function cell(self, pal, station, key, x, y)
    local home = station.role == "home"
    local level = species.Get(pal.species_id).skills[station.role]
    local assigned = pal.station_id == station.id
    local resident = pal.home_id == station.id
    local hauling = assigned and pal.hauler
    local badge = resident and "住" or assigned and (pal.reserve and "替" or "专") or ""
    local label = hauling and "运" or home and (resident and "住" or "+") or level and (badge .. ({ " I", " II", " III" })[level]) or "·"
    local op = self.reserve and not home and "reserve" or "assign"
    local action = hauling and "route_haul" or resident and "home_unassign" or (assigned and pal.reserve == (op == "reserve")) and "unassign" or op
    local tip = pal.name .. " · " .. station.name .. "\n"
    if hauling then tip = tip .. "解除该区域的搬运安排"
    elseif not home and not level then tip = tip .. "没有该适应性"
    elseif action == "unassign" or action == "home_unassign" then tip = tip .. "解除安排"
    else tip = tip .. (home and "分配住所" or op == "assign" and "指派专职" or "安排替补") end
    local function assign()
        self.selected_pal, self.selected_station = pal.id, station.id
        self:Send(action, pal.id, station.id)
    end
    local count = home and station.resident_count or op == "reserve" and station.reserve_count or station.primary_count
    local available = home or level or hauling
    if available and (action == "assign" or action == "reserve") and count >= station.capacity then
        available, tip = false, tip .. "：名额已满，请先解除其他伙伴的安排。"
    elseif hauling and not self:IsOwner() then
        available, tip = false, "只有基地主人可以解除区域搬运。"
    elseif pal.entry_block and (action == "assign" or action == "reserve") then
        available, tip = false, pal.entry_block
    end
    self:Button(key, label, x, y, 92, 33, available and assign or nil, resident or assigned, nil, tip)
end

local function facilityJobs(self, data, pal, station)
    if station and self.role_picker == station.id then return rolePicker(self, station) end
    local offset = self:Pager("station_page", data.stations, 6, 129, 162)
    local start = self:Pager("pal_page", data.pals, 8, -464, -222)
    self:Button("primary", "专职", -450, 162, 145, 37, function() self.reserve = false self:Render() end, not self.reserve)
    self:Button("reserve", "替补", -296, 162, 145, 37, function() self.reserve = true self:Render() end, self.reserve)
    self:Label("rowLabel", "伙伴  /  班次", 19, -450, 96, 170, C.muted)
    for row = 1, 8 do
        local current = data.pals[start + row]
        if current then
            local y = 41 - (row - 1) * 35
            self:Button("row" .. row, current.name .. (current.shift == "day" and " / 白" or " / 夜"), -450, y,
                164, 33, function() self.selected_pal = current.id self:Render() end, pal and pal.id == current.id,
                species.Get(current.species_id).primary, current.status)
        end
    end
    for col = 1, 6 do
        local current = data.stations[offset + col]
        if current then
            local x = -311 + (col - 1) * 96
            local key = "post" .. col
            local heading = current.sign_name or (shortRole[current.role] or current.role_name)
            if current.sign_name then heading = require("palcraft/place_names").Short(heading, 3) end
            self:Button(key, heading, x, 112, 93, 40, function()
                self.selected_station, self.pending = current.id, nil
                self:Render()
            end, station and station.id == current.id, nil, current.name)
            self:Label(key .. "_priority", "#" .. current.id:sub(-4) .. "  优" .. current.priority, 15, x, 74, 92, C.gold)
            for row = 1, 8 do
                local current_pal = data.pals[start + row]
                if current_pal then cell(self, current_pal, current, key .. "cell" .. row, x, 41 - (row - 1) * 35) end
            end
        end
    end
    if pal then
        self:Button("openPal", pal.name .. " · 详情", -270, -222, 198, 36, jump(self, "pals", pal))
        local canSwitch = pal.shift == "night" or pal.can_night
        self:Button("shift", pal.shift == "night" and "改上白班" or "改上夜班", -81, -222, 164, 36,
            canSwitch and send(self, "shift") or nil, false, nil,
            not canSwitch and "这只伙伴天黑要回窝。夜行物种或有「永动机」词条才能上夜班。" or "换班后从新班次开始工作。")
        self:Button("recover", "安排休养", 108, -222, 172, 36, not pal.fighting and send(self, "recover") or nil,
            false, nil, pal.fighting and "正在战斗，脱战后才能安排休养。" or "先去吃饭和休息，恢复后继续工作。")
    end
    if not station then
        self:Image("jobIcon", "workpost", 76, 31, 112)
        self:Label("jobsEmpty", "暂无岗位   /   可建造岗位牌、宠物窝或熔炉", 22, 76, -83, 735, C.gold)
        return
    end
    self:Image("postTools", "panel", 379, -29, 314, 435)
    self:Image("postIcon", postIcon(station.role), 278, 137, 54)
    self:Label("postName", station.sign_name or station.name, 17, 411, 147, 216, C.gold, 42)
    local home = station.role == "home"
    self:Label("postRole", station.role_name .. "  /  编制 " .. station.capacity, 18, 410, 117, 215)
    local staff = home and ("住户：" .. station.residents) or ("专职：" .. station.primary .. "\n替补：" .. station.reserve)
    self:Label("staff", staff, 17, 381, 61, 269, C.cream, 72)
    self:Label("priority", "岗位优先级", 18, 381, 6, 256, C.muted)
    for i, text in ipairs({ "低", "中", "高" }) do
        self:Button("priority" .. i, text, 292 + (i - 1) * 87, -31, 82, 35,
            send(self, "priority_set", tostring(i), station.id), station.priority == i)
    end
    if home then
        local quote = data.home_quote
        self:Button("homeUpgrade", station.quality == 1 and "改善住所" or "已改善", 380, -85, 252, 39,
            station.quality == 1 and quote and quote.ready and confirm(self, "消耗木板 ×2、草 ×4 改善住所？", "upgrade", nil, station.id) or nil,
            false, "bed", station.quality ~= 1 and "已达到最高舒适度。" or "只使用随身物资\n" .. (quote and quote.text or "正在核对背包，请稍候。"))
    else
        self:Button("jobRole", "换工种", 315, -85, 120, 39, station.configurable and function()
            self.role_picker, self.pending = station.id, nil
            self:Render()
        end or nil, false, nil, station.configurable and "选择岗位工种" or "该设施工种固定")
        local fixed = station.role == "kindle" or station.role == "cool"
        local full = station.capacity == 2 and (station.primary_count > 1 or station.reserve_count > 1)
        self:Button("jobSize", station.capacity == 1 and "增至两位" or "减至一位", 445, -85, 120, 39,
            not fixed and not full and send(self, "capacity") or nil, false, nil,
            fixed and "每处生火或制冷设施只能安排一名专职。" or full and "先把专职和替补各减至一人，再缩减编制。" or nil)
    end
    if station.configurable then
        self:Label("zone", "区域半径（格）", 16, 380, -122, 240, C.muted)
        for i, radius in ipairs({5, 8, 12, 18}) do
            self:Button("radius" .. i, tostring(radius), 280 + (i - 1) * 66, -154, 60, 29,
                send(self, "radius_set", tostring(radius), station.id), station.radius_tiles == radius)
        end
        if station.role == "chop" then
            self:Button("zoneMode", station.forest_mode == "protect" and "禁伐区" or "伐木区", 380, -191, 246, 31,
                send(self, "forest_mode", "", station.id), station.forest_mode == "protect")
        end
    end
    self:Button("clear", "清空名单", 315, -231, 120, 31, confirm(self, "解除当前岗位全部安排？", "clear", nil, station.id), "danger")
    self:Button("zonePreview", "显示位置", 445, -231, 120, 31, function()
        if network.Preview then network.Preview(station) TheFrontEnd:PopScreen(self) end
    end, false, nil, "显示设施位置与岗位范围，20 秒后消失")
end

local function signPicker(self, data, pal)
    self:Label("chooseSign", "给 " .. pal.name .. " 选择岗位牌", 23, -224, 159, 620, C.gold)
    self:Button("backToJobs", "返回分工", 419, 159, 202, 36, jump(self, "jobs", pal))
    local offset = self:Pager("sign_page", data.routes, 6, 0, -222)
    for i = 1, 6 do
        local area = data.routes[offset + i]
        if area then
            local y = 102 - (i - 1) * 56
            local active = pal.station_id == area.id
            local function manage()
                self.selected_area, self.area_page = area.id, math.ceil((offset+i)/6)
                self:Navigate("areas", pal)
            end
            local reason = not area.bound and "先绑定这块岗位牌" or area.forest_mode == "protect" and "禁伐区不能派工"
                or not species.Get(pal.species_id).skills[area.role] and "伙伴不会这个工种"
                or pal.entry_block or active and "已安排在这里" or nil
            local action = send(self, "assign", pal.id, area.id)
            if pal.station_id then action = confirm(self, "调动" .. pal.name .. "到「" .. area.name .. "」？", "assign", pal.id, area.id) end
            self:Button("assignSign" .. i, area.name, -377, y, 306, 44, not reason and action or nil, active, area.role, reason)
            local detail = catalog.RoleNames[area.role] .. "  /  " .. area.location .. " " .. area.distance .. "格  /  半径 " .. area.radius_tiles .. "格"
            self:Label("signInfo" .. i, detail .. "\n#" .. area.id:sub(-4) .. "  " .. (reason or "点击名字派工"), 17, 23, y, 450,
                active and C.teal or C.cream, 50)
            self:Button("manageSign" .. i, area.bound and "范围 / 改名" or "绑定 / 改名", 390, y, 235, 37, manage)
        end
    end
end

function pages.jobs(self, data, pal, station)
    if pal and self.pick_sign == pal.id and #data.routes > 0 then return signPicker(self, data, pal) end
    if self.facility_jobs then
        facilityJobs(self, data, pal, station)
        if not self.role_picker then
            self:Button("returnToDuty", "返回工种分配", -104, 162, 210, 35, function()
                self:Navigate("jobs", pal)
            end)
        end
        return
    end
    self:Button("jobView", "具体设施 / 岗位牌", 397, 165, 270, 35, function()
        self.facility_jobs, self.pending = true, nil
        for i, entry in ipairs(data.pals) do
            if entry.id == self.selected_pal then self.pal_page = math.ceil(i / 8) break end
        end
        self:Render()
    end, false, "workpost", "指定某口锅、某个冰箱、住所，或调整岗位牌的范围")
    local start = self:Pager("pal_page", data.pals, 7, -448, -228)
    self:Label("jobCrew", "选择伙伴", 21, -448, 165, 175, C.gold)
    for i = 1, 7 do
        local current = data.pals[start + i]
        if current then
            self:Button("dutyPal" .. i, current.name, -448, 107 - (i - 1) * 44, 176, 40, function()
                self.selected_pal, self.pending = current.id, nil self:Render()
            end, pal and pal.id == current.id, species.Get(current.species_id).primary, current.station .. "\n" .. current.status)
        end
    end
    local duty = pal and pal.duty or {}
    local function choose(op, role)
        if not pal or pal.entry_block then return nil end
        if pal.station_id then
            return confirm(self, "解除" .. pal.name .. "当前设施或区域的指派，改回基地分工？", op, pal.id, role)
        end
        return send(self, op, pal.id, role)
    end
    self:Label("dutyHeading", pal and (pal.species .. "能做的工作") or "基地内尚无伙伴", 21, -165, 165, 300, C.gold)
    self:Button("dutyAuto", "自动分工", 111, 165, 187, 35, choose("duty_auto", ""), duty.mode == "auto" and pal.assigned,
        nil, not pal and "先在营地附近释放伙伴。" or pal.entry_block or "解除固定岗位，保留住所；随行伙伴会转入驻守")
    local row = 0
    for i, role in ipairs(catalog.Roles) do
        local level = pal and species.Get(pal.species_id).skills[role] or 0
        if level > 0 then
            local y = 93 - row * 107
            row = row + 1
            local summary = data.role_summary[role]
            local active = duty.role == role and not pal.station_id
            self:Image("dutyIcon" .. i, role, -292, y, 50)
            self:Label("dutyRole" .. i, catalog.RoleNames[role] .. " Lv." .. level, 21, -157, y + 6, 202, C.cream)
            self:Button("dutyRole" .. i, "专职", 17, y + 6, 117, 39, choose("duty_only", role), active and duty.mode == "only",
                nil, pal.entry_block or "安排" .. pal.name .. "专职" .. catalog.RoleNames[role] .. "，无需岗位牌")
            self:Button("dutyPrefer" .. i, "优先", 148, y + 6, 117, 39, choose("duty_prefer", role), active and duty.mode == "prefer",
                nil, pal.entry_block or "有" .. catalog.RoleNames[role] .. "任务先做，空闲时接其他工作")
            local count = summary.facilities > 0 and (summary.facilities .. " 处设施，") or ""
            self:Label("dutySummary" .. i, count .. "已有 " .. summary.assigned .. " 只安排   " .. (catalog.JobHints[role] or ""),
                16, -39, y - 34, 540, C.muted, 38)
        end
    end
    if not pal then
        self:Image("noDuty", "sphere_full", -54, 58, 82)
        self:Label("noDuty", "先在营地附近释放一名伙伴。", 21, -54, -20, 510, C.gold)
    end
    self:Button("openAreas", "选择岗位牌", -203, -108, 241, 40, function()
        if not pal or #data.routes == 0 then return self:Navigate("areas", pal) end
        self.pick_sign, self.sign_page, self.pending = pal.id, 1, nil
        self:Render()
    end, false, "workpost", "在林场或矿区建好岗位牌，再分派工作和运输")
    self:Button("openLogistics", "设置收货箱", 81, -108, 243, 40, jump(self, "warehouse"), false, "storage")
    self:Label("forestStock", "木材已入库 " .. data.forestry.stock .. " 根", 18, -180, -165, 280, C.gold)
    self:Button("allAuto", "全员恢复自动", 90, -165, 223, 34, self:IsOwner() and
        confirm(self, "取消全营专职、替补和优先安排，保留住所？", "auto_all") or nil, "danger", nil, "仅基地主人可重置全营安排")
    self:Image("dutyInfo", "panel", 397, -45, 286, 370)
    self:Label("dutyTitle", pal and pal.name or "尚无伙伴", 23, 397, 108, 250, C.gold)
    self:Label("dutyAssigned", pal and ("安排：" .. (duty.label or pal.station)) or "把捕捉球右键释放到基地附近", 18, 397, 65, 249, C.teal, 42)
    self:Label("dutyState", pal and (pal.entry_block or pal.status) or "释放后即可按工种分配", 18, 397, 10, 247, C.cream, 55)
    local task = duty.task and ("任务：" .. duty.task .. "\n目标：" .. (duty.target or "—") .. " · " .. tostring(duty.distance or 0) .. "格")
        or "当前未领取任务\n请查看上方等待原因"
    self:Label("dutyTask", task, 17, 397, -49, 247, C.muted, 52)
    local zone = duty.zone_tiles and ((pal.area_name or "岗位牌") .. " · 半径 " .. duty.zone_tiles .. " 格")
        or ("基地半径 " .. tostring(data.base_tiles) .. " 格")
    if pal and not pal.assigned then zone = "尚未驻守 · 选工种后加入营地" end
    local cargo = duty.capacity and ("\n装载 " .. (duty.carrying or 0) .. " / " .. duty.capacity) or ""
    self:Label("dutyRange", zone .. cargo, 16, 397, -107, 247, C.muted, 50)
    self:Button("dutyDetails", "伙伴详情", 397, -164, 244, 35, pal and jump(self, "pals", pal) or nil,
        false, nil, not pal and "先在营地附近释放伙伴。" or nil)
    self:Button("dutyFind", "找不到伙伴？查看位置", 397, -207, 244, 35, jump(self, "locator"), false, "paw")
    local forest = data.forestry or {stock = 0, target = 80, replant = true}
    for i, n in ipairs({40, 80, 160, 0}) do
        self:Button("woodTarget" .. i, n == 0 and "不限" or tostring(n), -296 + (i-1)*61, -220, 58, 35,
            send(self, "wood_target", tostring(n), ""), forest.target == n, nil, n == 0 and "取消木材库存目标"
                or ("已入库木材达到 " .. n .. " 根后停砍，低于目标时恢复。"))
    end
    self:Button("replant", forest.replant and "补种已开 · 消耗树种" or "补种已关", 81, -220, 247, 36,
        send(self, "replant"), forest.replant, "plant", "消耗种子箱内对应树种，并检查种植空间；无种子时不补种")
end

function pages.locator(self, data)
    local entries = data.companions or {}
    self:Label("locatorTitle", "我的伙伴 · 当前世界层", 25, -243, 163, 580, C.gold)
    self:Button("locatorBack", "返回营地", 414, 163, 230, 36, jump(self, "base"))
    local start = self:Pager("locator_page", entries, 6, 0, -226)
    for i = 1, 6 do
        local entry = entries[start + i]
        if entry then
            local y = 100 - (i - 1) * 56
            self:Label("findName" .. i, entry.name .. " · " .. entry.species, 20, -341, y, 365, C.gold)
            self:Label("findState" .. i, entry.duty .. " / " .. entry.status, 17, 48, y, 383, C.cream)
            self:Button("findTrack" .. i, tostring(entry.distance) .. "格 · 指引", 411, y, 231, 40, function()
                if network.Track then network.Track(entry) end
                TheFrontEnd:PopScreen(self)
            end, false, "paw", "显示 90 秒方向与距离；远处使用定位快照，靠近后更新")
        end
    end
    if #entries == 0 then self:Label("findEmpty", "当前世界层没有已释放的自有伙伴", 24, 0, 0, 900, C.muted) end
end

local recipe_names = { ration = "伙伴饲料", toolkit = "维护包", spiritfeed = "灵性补给" }
local recipe_keys = { ration = "ration", toolkit = "toolkit", spiritfeed = "spirit" }
local ingredient_names = { berries = "浆果", seeds = "种子", rocks = "石头", flint = "燧石",
    twigs = "树枝", nightmarefuel = "噩梦燃料", petals = "花瓣" }

local function ingredients(cost)
    local words = {}
    for item, count in pairs(cost) do
        words[#words + 1] = (ingredient_names[item] or item) .. " ×" .. count
    end
    table.sort(words)
    return table.concat(words, "  ")
end

function pages.supply(self, data)
    local supply = data.support
    local index = self:Pager("workshop_page", data.workshops, 1, 137, 163) + 1
    local workshop = data.workshops[index]
    self:Label("supplyTitle", "自动补给台  /  " .. #data.workshops .. " 座", 23, -389, 164, 300, C.gold)
    if workshop then
        local enabled = workshop.enabled ~= false
        self:Button("supplyPause", enabled and "暂停" or "恢复", -125, 164, 144, 37,
            send(self, "supply_pause", "", workshop.id), enabled, "gear")
    end
    for i, recipe in ipairs(tuning.AUTOSUPPLY_RECIPES) do
        local y = 70 - (i - 1) * 129
        local active = workshop and workshop.recipe == recipe.id
        local locked = data.level < recipe.level
        local key = "recipe" .. i
        self:Image(key .. "back", "panel", -163, y, 751, 122)
        self:Image(key .. "icon", recipe.id, -477, y, 65)
        self:Label(key .. "title", recipe_names[recipe.id] .. "  ×" .. recipe.amount, 21, -345, y + 29, 165, C.gold)
        self:Label(key .. "cost", ingredients(recipe.cost), 17, -271, y - 2, 345, C.cream)
        local status = active and ("进度 " .. math.floor(workshop.progress or 0) .. "%   /   余 " .. math.ceil(workshop.remaining_time or 0) .. " 秒")
            or (locked and ("营地 " .. recipe.level .. " 级解锁") or "每批 " .. recipe.duration .. " 秒")
        self:Label(key .. "status", status, 17, -306, y - 30, 262, active and C.teal or C.muted)
        if active then self:Meter(key, -97, y - 30, 140, (workshop.progress or 0) / 100, C.teal) end
        if workshop then
            local amount = workshop.targets[recipe.output]
            local count = (workshop.available or workshop.inventory)[recipe.output] or 0
            local token = recipe_keys[recipe.id]
            self:Label(key .. "quantity", "可用  " .. count .. "    /    目标  " .. amount, 18, 74, y + 24, 232, C.cream)
            local lockTip = locked and ("营地 " .. recipe.level .. " 级解锁，请到「营地 → 基地升级」查看材料。") or nil
            self:Button(key .. "less", "-", 8, y - 15, 44, 39, not locked and amount > 0 and send(self, "supply_less", token, workshop.id) or nil, false, nil,
                lockTip or (amount <= 0 and "已是零，这项配方不会自动开工。" or "减少四件"))
            self:Label(key .. "target", tostring(amount), 23, 74, y - 15, 60, C.teal)
            self:Button(key .. "more", "+", 141, y - 15, 44, 39, not locked and amount < 40 and send(self, "supply_more", token, workshop.id) or nil, false, nil,
                lockTip or (amount >= 40 and "这项配方的库存目标最多 40 件。" or "增加四件"))
        end
    end
    self:Image("supplyGauge", "panel", 387, -29, 305, 435)
    self:Label("supplyScope", "可用库存：本台与授权仓库", 16, 387, 154, 291, C.teal)
    self:Image("supplyIcon", "workshop", 387, 93, 82)
    local status = not workshop and "尚未建造" or (workshop.enabled == false and "已暂停" or supply_states[workshop.status] or "等待原料")
    self:Label("supplyState", status, 23, 387, 23, 255, C.gold)
    local missing = workshop and workshop.missing or {}
    local needed = next(missing) ~= nil and ("缺少  " .. ingredients(missing)) or "当前材料充足"
    self:Label("supplyMissing", workshop and needed or "建造自动补给台可定量生产", 18, 387, -24, 248, C.cream, 68)
    local reserved = workshop and workshop.reserved and workshop.reserved.seeds or tuning.AUTOSUPPLY_SEED_RESERVE
    self:Label("supplyKeep", "播种预留  " .. reserved .. " 粒种子", 17, 387, -77, 250, C.muted)
    self:Label("supplyStock", "全营饲料库存  " .. supply.food, 20, 387, -117, 266, C.gold)
    self:Label("supplyRates", string.format("制粮折算  %.1f 份 / 天\n当前耗粮  %.1f 份 / 天",
        supply.daily_production, supply.daily_consumption), 17, 387, -161, 244, C.cream, 48)
    self:Label("supplyBalance", string.format("预计差额  %+.1f 份 / 天", supply.food_balance),
        19, 387, -205, 250, supply.food_balance < 0 and C.red or C.teal)
end

function pages.welfare(self, data)
    local owner = self:IsOwner()
    local choices = {
        { icon = "gear", title = "工作制度", op = "mode", labels = { "养生摸鱼", "标准劳作", "极限 996" },
          current = data.mode, detail = { "效率 80%   /   耗粮 80%   /   恢复压力", "效率 100%   /   耗粮 100%   /   逐步减压",
              "赶工倍率 1.6   /   耗粮 180%   /   过劳风险" } },
        { icon = "feeder", title = "伙食待遇", op = "rations", labels = { "基础口粮", "熟食待遇", "料理待遇" },
          current = data.rations, detail = { "允许基础口粮和符合食性的食物", "优先熟食，饥饿时可使用低档口粮", "优先料理，饥饿时可使用低档口粮" } },
        { icon = "bed", title = "轮休时长", op = "rest", labels = { "短休", "常规", "充裕" },
          current = data.rest, detail = { "每工作半天，休息 0.125 天", "每工作半天，休息 0.25 天", "每工作半天，休息 0.375 天" } },
    }
    for i, option in ipairs(choices) do
        local y = 118 - (i - 1) * 143
        self:Image("policyBack" .. i, "panel", -175, y, 723, 136)
        self:Image("policyIcon" .. i, option.icon, -465, y, 84)
        self:Label("policyName" .. i, option.title, 22, -329, y + 30, 157, C.gold)
        self:Label("policyDetail" .. i, option.detail[option.current], 17, -192, y - 33, 444, C.muted)
        for n, name in ipairs(option.labels) do
            local disabled = option.op == "mode" and (not owner or (data.level == 1 and n == 3))
            local click = not disabled and send(self, "policy", option.op, tostring(n)) or nil
            self:Button("policy" .. i .. n, option.op == "mode" and data.level == 1 and n == 3 and "二级解锁" or name,
                -193 + (n - 1) * 141, y + 13, 135, 43, click, option.current == n, nil,
                disabled and (not owner and "只有基地主人能调整全营工作制度。" or "营地升级到二级后才能赶工。") or option.detail[n])
        end
    end
    self:Image("upgradeBack", "panel", 375, -25, 326, 430)
    self:Image("upgradeIcon", "terminal", 375, 104, 102)
    self:Label("upgradeLevel", "营地 " .. data.level .. " 级", 23, 375, 23, 287, C.gold)
    local nextLevel = tuning.BASE_LEVELS[data.level + 1]
    local benefit = nextLevel and ("下级驻守 " .. nextLevel.workers .. "   后勤 " .. nextLevel.support .. "   随行 " .. nextLevel.followers) or "全部补给配方已解锁"
    self:Label("upgradeBenefit", benefit, 18, 375, -19, 285, C.teal)
    self:Label("upgradeCost", data.upgrade_cost, 18, 375, -81, 245, C.cream, 75)
    self:Button("viewUpgrade", "查看升级材料", 375, -167, 241, 47, jump(self, "upgrade"), true, "star")
end

function pages.upgrade(self, data)
    local level, target = tuning.BASE_LEVELS[data.level], tuning.BASE_LEVELS[data.level + 1]
    local quote = data.upgrade_quote
    local owner = self:IsOwner()
    local reason = not target and "营地已达最高等级。" or not owner and "只有基地主人能升级营地。"
        or not quote and "正在核对库存，请稍候。" or not quote.ready and ("升级材料不足\n" .. quote.text .. "\n可放进允许取用的仓库或随身携带。") or nil
    self:Image("baseUpIcon", "terminal", -265, 66, 147)
    self:Label("baseUpPlan", target and ("营地 " .. data.level .. " 级  →  " .. (data.level + 1) .. " 级") or "营地已满级",
        26, -265, -45, 468, C.gold)
    local function change(k) return level[k] .. (target and " → " .. target[k] or "") end
    self:Label("baseUpBenefits", "岗位 " .. change("workers") .. "    后勤 " .. change("support") .. "    随行 " .. change("followers"),
        19, -265, -98, 500, C.teal)
    self:Label("baseUpSource", "升级材料  /  现有与所需", 23, 249, 134, 501, C.gold)
    self:Label("baseUpStock", quote and quote.text or data.upgrade_cost, 21, 249, 23, 485, C.cream, 185)
    self:Label("baseUpState", not target and "已解锁所有基地等级" or not owner and "请基地主人查看背包和确认升级"
        or quote and quote.ready and "材料已齐，升级时扣除" or "补齐材料后可升级", 19, 249, -108, 469, reason and C.muted or C.teal)
    self:Button("upgradeBase", target and "升级基地" or "已达最高等级", 249, -190, 338, 44,
        not reason and confirm(self, "消耗所列物资升级当前营地？", "base_upgrade") or nil, true, "star", reason or data.upgrade_cost)
    self:Button("baseUpBoxes", "查看可用仓库", -265, -190, 338, 44, jump(self, "warehouse"), false, "storage")
end

function pages.members(self, data)
    self:Label("member_title", "基地成员", 23, -419, 163, 237, C.gold)
    self:Label("archive_title", "我的离队记录", 23, 273, 163, 321, C.gold)
    local offset = self:Pager("member_page", data.members, 7, -102, 163)
    if #data.members == 0 then
        self:Image("membersEmpty", "terminal", -277, 24, 113)
        self:Label("membersEmpty", "私人营地   /   附近暂无其他玩家", 20, -277, -81, 475, C.muted)
    end
    for i = 1, 7 do
        local member = data.members[offset + i]
        if member then
            local y = 98 - (i - 1) * 51
            self:Image("memberIcon" .. i, member.authorized and "star" or "paw", -503, y, 29)
            self:Label("memberName" .. i, member.name, 19, -348, y, 259, C.cream)
            local action = member.authorized and "撤销授权" or "授权共管"
            self:Button("memberAction" .. i, action, -105, y, 165, 40, self:IsOwner() and
                confirm(self, member.name .. "  /  " .. action .. "？", "member", member.id) or nil, member.authorized and "danger", nil,
                not self:IsOwner() and "只有基地主人能更改成员授权。" or nil)
        end
    end
    if #data.archive == 0 then
        self:Image("noRecords", "book", 267, 24, 113)
        self:Label("noRecords", "暂无离队伙伴", 20, 267, -81, 432, C.muted)
    else
        local start = self:Pager("archive_page", data.archive, 5, 265, -213)
        for i = 1, 5 do
            local line = data.archive[start + i]
            if line then self:Label("archive" .. i, line, 18, 274, 99 - (i - 1) * 62, 478, C.cream, 58) end
        end
    end
end

require("screens/pc_operationpages")(pages, rolePicker)
return pages
