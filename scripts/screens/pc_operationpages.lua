local C = require("palcraft/forgeui").colors
local jobs = require("palcraft/career_data")
local species = require("palcraft/species")
local network = require("palcraft/network")

local function find(entries, id)
    for index, item in ipairs(entries) do
        if item.id == id then return item, index end
    end
end

local function names(list)
    local result = {}
    for _, item in ipairs(list or {}) do result[#result + 1] = item.name end
    return #result > 0 and table.concat(result, "、") or "未指定"
end

local function choose(self, op, first, second)
    return function()
        self.area_action = nil
        self:Send(op, first or "", second or "")
    end
end

local function open(self, page)
    return function() self:Navigate(page) end
end

local function preview(self, location, area)
    return function()
        network.Preview({ x = location.x, z = location.z, configurable = area, radius_tiles = location.radius_tiles,
            forest_mode = location.forest_mode })
        TheFrontEnd:PopScreen(self)
    end
end

local function none(self, icon, title, detail)
    self:Image("opEmpty", icon, 0, 83, 82)
    self:Label("opEmptyTitle", title, 25, 0, 4, 930, C.gold)
    self:Label("opEmptyText", detail, 19, 0, -62, 840, C.cream, 80)
end

local function selector(self, list, key, title, describe)
    local field, page = "selected_" .. key, key .. "_page"
    local selected, index = find(list, self[field])
    if not selected then
        selected, index = list[1], 1
        self.area_action, self.pending = nil, nil
    end
    self[field] = selected.id
    if self[page] == nil then self[page] = math.ceil(index / 6) end
    self:Label(key .. "List", title .. "  " .. #list, 22, -379, 164, 308, C.gold)
    local offset = self:Pager(page, list, 6, -379, -225)
    for i = 1, 6 do
        local entry = list[offset + i]
        if entry then
            local y, head, body, icon = 106 - (i - 1) * 56, describe(entry)
            self:Button(key .. "Entry" .. i, head, -379, y, 310, 36, function()
                self[field], self.area_action, self.pending = entry.id, nil, nil
                self:Render()
            end, entry.id == selected.id, icon, body)
            self:Label(key .. "Detail" .. i, body, 15, -379, y - 25, 309, entry.id == selected.id and C.teal or C.muted)
        end
    end
    return selected
end

local function setAction(self, action)
    return function()
        self.area_action, self.area_picker_page, self.pending = action, 1, nil
        self:Render()
    end
end

local function rename(self, area)
    self:Image("renameFrame", "panel", 149, 48, 498, 63)
    local field = self:Keep("areaName" .. area.id, function()
        local edit = self.content:AddChild(require("widgets/textedit")(BODYTEXTFONT, 22, area.name))
        edit:SetPosition(149, 48)
        edit:SetRegionSize(432, 36)
        edit:SetIdleTextColour(unpack(C.cream))
        edit:SetEditTextColour(unpack(C.gold))
        edit:SetEditCursorColour(unpack(C.gold))
        edit:SetTextLengthLimit(36)
        edit:SetTextPrompt("区域名称，最多 12 个汉字", C.muted)
        return edit
    end)
    self:Button("areaSaveName", "保存名称", 149, -33, 242, 41, function()
        local name = field:GetString()
        if #name > 36 or not name:find("%S") then
            self.notice, self.notice_until = "区域名称不能为空，最长为 12 个汉字或 36 个英文字符。", GetTime() + 5
            self:Render()
            return
        end
        choose(self, "route_name", name, area.id)()
    end)
end

local function picker(self, data, area)
    local kind = self.area_action
    local title = ({ destination = "选择收货箱", worker = "指派" .. jobs.RoleNames[area.role], haul = "指定搬运伙伴", name = "更改名称" })[kind]
    self:Label("areaPickerTitle", area.name .. "  /  " .. title, 21, 66, 162, 520, C.gold)
    self:Button("areaPickerBack", "返回区域", 439, 162, 183, 36, setAction(self))
    if kind == "name" then return rename(self, area) end
    local options = {}
    if kind == "destination" then
        options[1] = { name = "自动分配", detail = "按仓库过滤条件和余量选择", selected = not area.destination,
            fn = choose(self, "route_dest", "", area.id), icon = "cargo" }
        for _, box in ipairs(data.logistics.warehouses) do
            options[#options + 1] = { name = box.name, icon = "storage", selected = box.id == area.destination,
                detail = box.filter_name .. " · 已用 " .. box.used .. "/" .. box.slots .. " 格 · 距营地 " .. box.distance .. " 格",
                fn = choose(self, "route_dest", box.id, area.id) }
        end
    else
        local haul = kind == "haul"
        local role = haul and "haul" or area.role
        for _, pal in ipairs(data.pals) do
            local level = species.Get(pal.species_id).skills[role] or 0
            if level > 0 then
                local hauling = find(area.haulers or {}, pal.id) ~= nil
                local active = (haul and hauling) or (not haul and not hauling and pal.station_id == area.id and not pal.reserve)
                local op = haul and "route_haul" or (active and "unassign" or "assign")
                local detail = active and "已安排 · 点击解除" or (pal.assigned and pal.station or "尚未驻守")
                local first, second = pal.id, area.id
                local action = choose(self, op, first, second)
                if not active and (pal.station_id or pal.following) then
                    action = function() self:Confirm("调动" .. pal.name .. "到" .. area.name .. "，替换原安排？", op, first, second) end
                end
                options[#options + 1] = { name = pal.name .. " · " .. pal.species, icon = role, selected = active,
                    detail = jobs.RoleNames[role] .. " Lv." .. level .. "  /  " .. detail, fn = action }
            end
        end
    end
    if #options == 0 then
        self:Label("noAreaChoices", "没有擅长这项工作的伙伴。\n先在基地附近释放合适的伙伴。", 19, 161, 12, 620, C.muted, 93)
    end
    local start = self:Pager("area_picker_page", options, 6, 165, -229)
    for i = 1, 6 do
        local item = options[start + i]
        if item then
            local y = 103 - (i - 1) * 55
            self:Button("pickArea" .. i, item.name, -39, y, 289, 44, item.fn, item.selected, item.icon, item.detail)
            self:Label("pickAreaHint" .. i, item.detail, 17, 320, y, 403, item.selected and C.teal or C.muted, 48)
        end
    end
end

local function areas(self, data)
    if #data.routes == 0 then
        return none(self, "workpost", "还没有工作区域", "请基地主人在林场或矿区建一块伙伴岗位牌（木板 ×2、莎草纸 ×1）。\n回到监工台绑定区域，再选工种、伙伴和收货箱。")
    end
    local area = selector(self, data.routes, "area", "岗位牌", function(entry)
        return entry.name, (entry.bound and jobs.RoleNames[entry.role] or "待绑定") .. "  /  距营地 " .. entry.distance .. " 格", entry.role
    end)
    local station = find(data.stations, area.id)
    local owner = self:IsOwner()
    if self.area_action and station and area.bound then return picker(self, data, area) end
    self:Label("areaHeading", area.name, 23, 20, 163, 412, C.gold)
    self:Button("areaShow", "显示位置", 443, 163, 176, 37, preview(self, station or area, true), false, "workpost",
        "在岗位牌附近标记区域边界，持续 20 秒")
    if not area.bound or not station then
        self:Label("areaUnbound", "距营地 " .. area.distance .. " 格  /  " .. jobs.RoleNames[area.role], 21, 156, 62, 655, C.muted)
        self:Button("bindArea", "绑定当前营地", 156, -16, 328, 45, owner and choose(self, "route_bind", "", area.id) or nil, true, "terminal")
        self:Label("bindRule", owner and "绑定后可指定工种、人员和收货箱。" or "只有基地主人能绑定岗位牌。", 18, 156, -72, 640)
        return
    end
    self:Button("areaRename", "改名", 281, 163, 122, 37, owner and setAction(self, "name") or nil, false, nil, "只有基地主人能更改区域名")
    local protected = station.role == "chop" and station.forest_mode == "protect"
    self:Button("areaRole", jobs.RoleNames[area.role] .. " · 换工种", -67, 102, 246, 42, function()
        self.selected_station, self.role_picker, self.pending = area.id, area.id, nil
        self:Render()
    end, true, area.role)
    self:Label("areaRadius", "工作半径", 18, 134, 102, 139, C.muted)
    for i, radius in ipairs({5, 8, 12, 18}) do
        self:Button("areaRadius" .. i, radius .. "格", 242 + (i - 1) * 82, 102, 77, 36,
            choose(self, "radius_set", tostring(radius), area.id), area.radius_tiles == radius)
    end
    local box = find(data.logistics.warehouses, area.destination)
    local destination = box and (box.name .. " · " .. box.filter_name) or (area.destination and "仓库已失效，请重新选择" or "自动选择可用仓库")
    local hasStaff = station.primary ~= ""
    local staff = hasStaff and station.primary or "未指派"
    if station.reserve ~= "" then staff = staff .. " · 替补 " .. station.reserve end
    local lines = {
        { "作业伙伴", staff, "worker", area.role }, { "搬运伙伴", names(area.haulers), "haul", "haul" },
        { "收货箱", destination, "destination", "storage" },
    }
    for i, row in ipairs(lines) do
        local y = 38 - (i - 1) * 58
        local allowed = not protected and (i == 1 or owner)
        self:Button("areaSelect" .. i, row[1], -68, y, 241, 41, allowed and setAction(self, row[3]) or nil,
            false, row[4], i ~= 1 and not owner and "请基地主人指定搬运伙伴和收货箱" or nil)
        self:Label("areaSelection" .. i, row[2], 18, 305, y, 439, C.cream, 50)
    end
    local hint = not hasStaff and "还未指派作业伙伴。" or "可另派搬运伙伴往返送货。"
    if area.role == "chop" then
        hint = protected and "禁伐区内所有树木均受保护。" or ("待搬木头 " .. (area.wood or 0) .. " 根 · " .. hint)
        self:Button("protectArea", protected and "恢复伐木" or "设为禁伐区", -68, -151, 241, 41,
            choose(self, "forest_mode", "", area.id), protected, "chop")
    end
    self:Label("areaHint", hint, 18, 305, -151, 439, C.teal, 52)
    self:Button("areaStore", "仓储设置", -68, -218, 241, 39, open(self, "warehouse"), false, "storage")
    if station.remote then
        self:Button("areaSource", area.source_label or "暂存：未启用", 179, -218, 239, 39,
            owner and choose(self, "route_source", "next", area.id) or nil, false, "cargo",
            owner and area.source_hint or "请基地主人设置野外暂存箱")
    end
    self:Button("areaDetach", "解除绑定", 421, -218, 216, 39, owner and area.can_unbind and function()
        self:Confirm("解除" .. area.name .. "的绑定和人员安排？", "route_unbind", "", area.id)
    end or nil, "danger", nil, area.can_unbind and "只有基地主人可解除绑定" or "旧牌或其他人建的岗位牌无法解绑")
end

local function warehouse(self, data)
    local boxes = data.logistics.warehouses
    if #boxes == 0 then
        return none(self, "storage", "营地内没有可用仓库", "在监工台附近放置伙伴分类箱、补给仓或木箱。\n普通箱默认只收货；补给仓默认可供伙伴消耗。")
    end
    local box = selector(self, boxes, "warehouse", "营地仓库", function(item)
        return item.name, item.filter_name .. "  /  已用 " .. item.used .. " 格  /  距营地 " .. item.distance .. " 格", "storage"
    end)
    local owner = ThePlayer and ThePlayer.userid == box.owner or (not box.owner and self:IsOwner())
    self:Label("boxName", box.name .. "  ·  已用 " .. box.used .. "/" .. box.slots .. " 格", 21, 53, 161, 489, C.gold)
    self:Button("boxPreview", "显示位置", 420, 161, 213, 36, preview(self, box), false, "storage")
    self:Label("boxSelection", box.summary, 17, 159, 110, 708, C.muted, 46)
    self:Label("boxFilterName", "伙伴可送入", 19, -97, 61, 180, C.teal)
    local filters = { {"all", "不限"}, {"wood", "木材"}, {"seeds", "种子"}, {"ore", "矿石"},
        {"food", "食物"}, {"supply", "补给"}, {"other", "其他"}, {"closed", "停止收货"} }
    for i, option in ipairs(filters) do
        local x, y = -103 + (i - 1) % 4 * 178, i <= 4 and 19 or -30
        self:Button("boxFilter" .. i, option[2], x, y, 169, 40,
            owner and choose(self, "warehouse_filter", option[1], box.id) or nil, box.filter == option[1])
    end
    self:Button("boxAuto", box.auto and "允许自动取用" or "禁止自动取用", -73, -108, 236, 43,
        owner and box.owner and choose(self, "warehouse_auto", "", box.id) or nil, box.auto, "gear")
    self:Button("boxReserve", "保留 " .. box.reserve .. " 件", 167, -108, 219, 43,
        owner and choose(self, "warehouse_reserve", "next", box.id) or nil, false, nil, "每种物品分别保留，不供自动生产与消耗")
    self:Button("boxLimit", "上限 " .. (box.limit > 0 and box.limit .. " 件" or "不限"), 409, -108, 219, 43,
        owner and choose(self, "warehouse_limit", "next", box.id) or nil, false, nil, "每种物品达到上限后不再送入")
    local note = not owner and "只有仓库主人能修改设置。" or (not box.owner and "旧仓库没有主人，无法开启自动取用。"
        or "保留和上限按每种物品分别计算；过滤只影响伙伴送货。")
    self:Label("boxNote", note, 18, 162, -163, 713, C.muted, 46)
    self:Button("boxAreas", "工作区域", -26, -222, 275, 39, open(self, "areas"), false, "workpost")
    self:Button("boxHistory", "查看出入库", 346, -222, 275, 39, open(self, "history"), false, "book")
end

local function history(self, data)
    local entries = data.logistics.history
    if #entries == 0 then
        return none(self, "book", "近七天还没有记录", "伙伴成功交货、自动加工或消耗物资后，账本会按天记录。")
    end
    local offset = self:Pager("history_page", entries, 1, 441, 156)
    local entry = entries[offset + 1]
    self:Label("historyTitle", "第 " .. entry.day .. " 天  /  营地账本", 24, -277, 156, 500, C.gold)
    for i, row in ipairs({ { "入库", "received", "haul" }, { "消耗", "used", "gear" }, { "生产", "produced", "workshop" } }) do
        local y = 58 - (i - 1) * 112
        self:Image("historyIcon" .. i, row[3], -489, y, 55)
        self:Label("historyTotal" .. i, row[1] .. " " .. entry[row[2] .. "_count"] .. " 件", 21, -341, y, 208, i == 2 and C.gold or C.teal)
        self:Label("historyItems" .. i, entry[row[2]], 18, 151, y, 742, C.cream, 93)
    end
end

local function battle(self, data)
    local state = data.readiness
    local owner = self:IsOwner()
    self:Label("battleTitle", "营地战备  /  " .. state.name, 23, -350, 163, 382, C.gold)
    self:Label("battleCount", "守卫 " .. state.guards .. " 只    出勤 " .. state.active .. " 只", 19, 337, 163, 400, C.teal)
    local policies = { {"rest", "休整"}, {"normal", "常规"}, {"high", "加强"}, {"full", "全面动员"} }
    for i, option in ipairs(policies) do
        local action = choose(self, "readiness_set", option[1], "")
        if option[1] == "full" then
            action = function() self:Confirm("全面动员消耗更多物资，确认全营进入高强度战备？", "readiness_set", "full", "") end
        end
        self:Button("battlePolicy" .. i, option[2], -398 + (i - 1) * 266, 108, 254, 43, owner and action or nil,
            state.policy == option[1], "guard", not owner and "只有基地主人能修改战备" or nil)
    end
    local days = state.daily > 0 and string.format("约 %.1f 天", state.days) or "当前无消耗"
    self:Label("battleEstimate", string.format("战备库存 %d 套    每天约 %.2f 套    %s", state.stock, state.daily, days),
        20, -263, 57, 543, C.teal)
    self:Label("battleCost", "每套：" .. state.cost, 17, -263, 21, 535, C.cream, 44)
    self:Label("battleHint", state.alert or state.hint, 17, 274, 39, 504, state.alert and C.red or C.muted, 71)
    local guards = {}
    for _, pal in ipairs(data.pals) do if pal.readiness then guards[#guards + 1] = pal end end
    if #guards == 0 then
        self:Label("battleEmpty", "还没有守卫伙伴。猎犬可以守家，蜘蛛战士也能胜任。", 20, 0, -108, 895, C.muted)
    end
    local offset = self:Pager("guard_page", guards, 3, 441, -220)
    for i = 1, 3 do
        local pal = guards[offset + i]
        if pal then
            local y = -39 - (i - 1) * 60
            local info = pal.readiness
            self:Button("guardPal" .. i, pal.name, -422, y, 218, 42, function() self:Navigate("jobs", pal) end, false, "guard", info.hint)
            self:Label("guardState" .. i, info.role .. " · " .. info.state, 18, -147, y, 311, C.cream, 52)
            self:Label("guardCost" .. i, string.format("耗粮 %.1f 倍", info.hunger), 17, 139, y, 190, C.gold)
            local posted = pal.station_id and pal.duty.role == "guard"
            local mine = ThePlayer ~= nil and ThePlayer.userid == pal.owner
            local label = not mine and "仅主人可调动" or not pal.assigned and "先安排驻守"
                or info.eligible == false and "先安排守卫" or posted and "已在区域护卫" or info.escort and "改为守家" or "护送货物"
            local action = choose(self, "readiness_escort", pal.id, "")
            if posted or not pal.assigned or info.eligible == false then action = function() self:Navigate("jobs", pal) end end
            self:Button("escort" .. i, label, 397, y, 246, 40, mine and action or nil, info.escort, "cargo",
                posted and "先切换为基地分工，再安排护送" or info.hint)
        end
    end
    self:Button("battleStock", "补充仓储", -401, -220, 261, 36, open(self, "warehouse"), false, "storage")
    self:Button("battleLog", "查看消耗记录", -111, -220, 267, 36, open(self, "history"), false, "book")
end

return function(pages, rolePicker)
    pages.hints.areas = "先绑定岗位牌，再选工种和人员。另派搬运伙伴时，请把收货箱设在基地里。"
    pages.hints.warehouse = "普通箱默认只收货，补给仓默认可用。自动消耗优先看仓库授权与保留量。"
    pages.hints.battle = "战备预算按当前出勤估算；遇敌和长时间护送会增加消耗。"
    pages.hints.history = "最近七天的实际收支。野外待搬和运输中的货物不计入库。"
    pages.areas = function(self, data, _, station)
        if station and self.role_picker == station.id then return rolePicker(self, station) end
        return areas(self, data)
    end
    pages.warehouse, pages.history, pages.battle = warehouse, history, battle
end
