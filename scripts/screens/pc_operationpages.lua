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
                self[field], self.area_action, self.pending, self.rename_box = entry.id, nil, nil, nil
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

local function location(entry)
    return (entry.location or "距营地") .. " " .. entry.distance .. "格"
        .. (entry.custom_name and "  #" .. entry.id:sub(-4) or "")
end

local function rename(self, entry, box)
    local title = box and "箱子" or "岗位牌"
    self:Label("renaming", "给" .. title .. "改名  /  " .. location(entry), 21, 149, 122, 646, C.gold)
    self:Image("renameFrame", "panel", 149, 48, 498, 63)
    local field = self:Keep("placeName" .. entry.id, function()
        local edit = self.content:AddChild(require("widgets/textedit")(BODYTEXTFONT, 22, entry.custom_name or ""))
        edit:SetPosition(149, 48)
        edit:SetRegionSize(432, 36)
        edit:SetIdleTextColour(unpack(C.cream))
        edit:SetEditTextColour(unpack(C.gold))
        edit:SetEditCursorColour(unpack(C.gold))
        edit:SetTextLengthLimit(36)
        edit:SetTextPrompt(box and "例如：家里木材箱" or "例如：北方松树林", C.muted)
        return edit
    end)
    self:Button("areaSaveName", "保存名称", 25, -33, 226, 41, function()
        local name = require("palcraft/place_names").Clean(field:GetString())
        if not name then
            self.notice, self.notice_until = "请输入名称，最多 12 个汉字或 36 个英文字符。", GetTime() + 5
            self:Render()
            return
        end
        self.rename_box = nil
        self:Send(box and "warehouse_name" or "route_name", name, entry.id)
        if not box then self.area_action = nil end
        self:Render()
    end)
    self:Button("cancelName", "取消", 275, -33, 226, 41, function()
        self.rename_box = nil
        if not box then self.area_action = nil end
        self:Render()
    end)
    self:Label("renameTip", "最多 12 个汉字。改名不会更改已有的工作和送货安排。", 17, 149, -99, 664, C.muted)
end

local function picker(self, data, area)
    local kind = self.area_action
    if kind == "name" then return rename(self, area, false) end
    if self.rename_box then
        local target = find(kind == "source" and area.sources or data.logistics.warehouses, self.rename_box)
        if target then return rename(self, target, true) end
        self.rename_box = nil
    end
    local title = ({ destination = "选择收货箱", source = "选择暂存箱", worker = "指派" .. jobs.RoleNames[area.role], haul = "指定搬运伙伴" })[kind]
    self:Label("areaPickerTitle", area.name .. "  /  " .. title, 21, 66, 162, 520, C.gold)
    self:Button("areaPickerBack", "返回区域", 439, 162, 183, 36, setAction(self))
    local options = {}
    if kind == "source" then
        options[1] = { name = "关闭暂存", detail = "牌旁 3 格内建自己的分类箱。选中即授权取货。",
            selected = not area.source, fn = choose(self, "route_source", "", area.id), icon = "cargo" }
        for _, box in ipairs(area.sources or {}) do
            options[#options + 1] = { name = box.name, icon = "storage", selected = box.id == area.source, box = box,
                detail = location(box) .. "\n野外暂存箱", fn = choose(self, "route_source", box.id, area.id) }
        end
    elseif kind == "destination" then
        options[1] = { name = "自动分配", detail = "按仓库过滤条件和余量选择", selected = not area.destination,
            fn = choose(self, "route_dest", "", area.id), icon = "cargo" }
        for _, box in ipairs(data.logistics.warehouses) do
            options[#options + 1] = { name = box.name, icon = "storage", selected = box.id == area.destination, box = box,
                detail = location(box) .. "\n" .. box.filter_name .. " · 已用 " .. box.used .. "/" .. box.slots .. " 格",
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
                if not active and pal.station_id and pal.station_id ~= area.id then
                    action = function() self:Confirm("调动" .. pal.name .. "到" .. area.name .. "，替换原安排？", op, first, second) end
                end
                local post = find(data.stations, area.id)
                if not active and ((haul and #area.haulers >= 2)
                    or (not haul and post and post.primary_count >= post.capacity)) then
                    action, detail = nil, haul and "已有两名搬运员，请先撤下一名。" or "岗位已满，请先撤下伙伴或增加编制。"
                elseif not active and pal.entry_block then
                    action, detail = nil, pal.entry_block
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
            if item.box then
                local box = item.box
                local own = (box.owner or data.owner) == ThePlayer.userid
                self:Label("pickBoxInfo" .. i, item.detail, 16, 226, y, 224, C.muted, 48)
                self:Button("pickRename" .. i, "改名", 386, y, 82, 34, own and function()
                    self.rename_box = box.id
                    self:Render()
                end or nil, false, nil, not own and "请让箱子主人改名。" or nil)
                self:Button("pickShow" .. i, "位置", 480, y, 82, 34, preview(self, box, false))
            else
                self:Label("pickAreaHint" .. i, item.detail, 17, 320, y, 403, item.selected and C.teal or C.muted, 48)
            end
        end
    end
end

local function areas(self, data)
    if #data.routes == 0 then
        return none(self, "workpost", "还没有工作区域", "请基地主人在林场或矿区建一块伙伴岗位牌（木板 ×2、莎草纸 ×1）。\n回到监工台绑定区域，再选工种、伙伴和收货箱。")
    end
    local area = selector(self, data.routes, "area", "岗位牌", function(entry)
        return entry.name, (entry.bound and jobs.RoleNames[entry.role] or "待绑定") .. "  /  " .. location(entry), entry.role
    end)
    local station = find(data.stations, area.id)
    local owner = self:IsOwner()
    if self.area_action == "name" or (self.area_action and station and area.bound) then return picker(self, data, area) end
    self:Label("areaHeading", area.name, 23, 20, 163, 412, C.gold)
    self:Button("areaShow", "显示位置", 443, 163, 176, 37, preview(self, station or area, true), false, "workpost",
        "在岗位牌附近标记区域边界，持续 20 秒")
    self:Button("areaRename", "改名", 281, 163, 122, 37, owner and setAction(self, "name") or nil, false, nil, not owner and "只有基地主人能更改区域名" or nil)
    if not area.bound or not station then
        self:Label("areaUnbound", "距营地 " .. area.distance .. " 格  /  " .. jobs.RoleNames[area.role], 21, 156, 62, 655, C.muted)
        self:Button("bindArea", "绑定当前营地", 156, -16, 328, 45, owner and choose(self, "route_bind", "", area.id) or nil,
            true, "terminal", not owner and "请基地主人绑定自己建造的岗位牌。" or "将这块岗位牌交给当前监工台管理。")
        self:Label("bindRule", owner and "绑定后可指定工种、人员和收货箱。" or "只有基地主人能绑定岗位牌。", 18, 156, -72, 640)
        return
    end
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
            false, row[4], protected and "这里是禁伐区，先点下方「恢复伐木」才能派工。" or
                i ~= 1 and not owner and "请基地主人指定搬运伙伴和收货箱" or nil)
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
            owner and setAction(self, "source") or nil, false, "cargo",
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
        return item.name, item.filter_name .. "  /  已用 " .. item.used .. " 格  /  " .. location(item), "storage"
    end)
    local owner = ThePlayer and ThePlayer.userid == box.owner or (not box.owner and self:IsOwner())
    if self.rename_box == box.id then return rename(self, box, true) end
    self:Label("boxName", box.name, 21, 0, 161, 380, C.gold)
    self:Button("boxRename", "改名", 252, 161, 117, 37, owner and function()
        self.rename_box = box.id
        self:Render()
    end or nil, false, nil, not owner and "只有仓库主人能改名。" or nil)
    self:Button("boxPreview", "显示位置", 420, 161, 213, 36, preview(self, box), false, "storage")
    self:Label("boxSelection", "已用 " .. box.used .. "/" .. box.slots .. " 格  /  " .. box.summary, 17, 159, 110, 708, C.muted, 46)
    self:Label("boxFilterName", "伙伴可送入", 19, -97, 61, 180, C.teal)
    local filters = { {"all", "不限"}, {"wood", "木材"}, {"seeds", "种子"}, {"ore", "矿石"},
        {"food", "食物"}, {"supply", "补给"}, {"other", "其他"}, {"closed", "停止收货"} }
    for i, option in ipairs(filters) do
        local x, y = -103 + (i - 1) % 4 * 178, i <= 4 and 19 or -30
        self:Button("boxFilter" .. i, option[2], x, y, 169, 40,
            owner and choose(self, "warehouse_filter", option[1], box.id) or nil, box.filter == option[1], nil,
            not owner and "请让仓库主人调整收货分类。" or "只影响伙伴送货，不影响手动放入。")
    end
    self:Button("boxAuto", box.auto and "允许自动取用" or "禁止自动取用", -73, -108, 236, 43,
        owner and box.owner and choose(self, "warehouse_auto", "", box.id) or nil, box.auto, "gear",
        not box.owner and "旧仓库无建造记录，仅能收货。请使用自己建的箱子。"
            or not owner and "请让仓库主人授权自动取用。" or "控制生产和战备是否能消耗箱内物资。")
    local function stepper(key, title, current, x, values, help)
        local index = 1
        for i, n in ipairs(values) do if n == current then index = i end end
        local amount = key == "limit" and current == 0 and "不限" or current
        self:Label("boxCount" .. key, title .. " " .. amount, 17, x, -108, 120, C.gold)
        for _, step in ipairs({-1, 1}) do
            local nextValue = values[index + step]
            local reason = not owner and "只有仓库主人能修改数量。"
                or not nextValue and (step == -1 and "已达最低档。" or "已达最高档。")
            self:Button("box" .. key .. step, step == -1 and "-" or "+", x + step * 88, -108, 43, 39,
                not reason and choose(self, "warehouse_" .. key, tostring(nextValue), box.id) or nil,
                false, nil, reason or help)
        end
    end
    stepper("reserve", "保留", box.reserve, 167, {0, 4, 8, 12, 20, 40, 80, 160}, "每种物品单独保留，不供生产和战备消耗。")
    stepper("limit", "上限", box.limit, 409, {4, 8, 12, 20, 40, 80, 160, 0}, "每种物品达到上限后停止入库，最高档为不限。")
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
                not mine and "只有伙伴主人能安排护送。" or posted and "先切换为基地分工，再安排护送" or info.hint)
        end
    end
    self:Button("battleStock", "补充仓储", -401, -220, 261, 36, open(self, "warehouse"), false, "storage")
    self:Button("battleLog", "查看消耗记录", -111, -220, 267, 36, open(self, "history"), false, "book")
end

local revivalStates = { lost = "待复活", healing = "复活中", ready = "可领取" }
local rarity = { "普通", "稀有", "变异" }
local function duration(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d 分 %02d 秒", math.floor(seconds / 60), seconds % 60)
end

local function revival(self, data)
    local entries = data.revivals or {}
    self.update_revival = nil
    if #entries == 0 then
        self.pending = nil
        return none(self, "heart", "暂无可复活的伙伴", "这里仅列出自己在当前世界层遇难、尚未领回的伙伴。")
    end
    local entry = selector(self, entries, "revival", "我的伙伴", function(item)
        return item.name, "Lv." .. item.level .. "   /   " .. revivalStates[item.state], "paw"
    end)
    local healing, ready = entry.state == "healing", entry.state == "ready"
    local canStart = entry.state == "lost" and entry.can_pay
    if self.pending and (self.pending.palid ~= entry.id or not canStart or self.pending.cost ~= entry.cost_text) then
        self.pending = nil
    end
    self:Portrait("revivalFace", entry, -128, 95, 132)
    local definition = species.Get(entry.species_id)
    self:Label("revivalName", entry.name .. "  ·  " .. (definition and definition.name or "伙伴"),
        25, 222, 143, 550, C.gold)
    self:Label("revivalRank", "Lv." .. entry.level .. "    /    " .. rarity[entry.tier] .. "    /    价值 " .. entry.value,
        19, 222, 99, 550, C.cream)
    self:Label("revivalStatus", revivalStates[entry.state], 21, 222, 56, 550, ready and C.teal or C.gold)
    self:Label("revivalQuote", (entry.state == "lost" and "复活费用：" or "已支付：") .. entry.cost_text,
        19, 158, -14, 722, C.cream, 76)
    local missing = not canStart and entry.state == "lost" and
        (entry.missing ~= "" and ("还缺：" .. entry.missing .. "。可随身携带或放入允许取用的仓库。") or "正在处理，请稍候。") or nil
    local detail = missing or (ready and "领取后生命恢复至一半。请留一个空位，右键伙伴球即可放出。"
        or healing and "可离开监工台，复活进度会随世界保存。" or "材料齐了。费用已含制球，不需要另备空球。")
    self:Label("revivalDetail", detail, 18, 158, -84, 716, missing and C.red or C.teal, 57)
    if healing then
        local shown
        self.update_revival = function()
            local time = math.max(0, math.ceil(entry.remaining - (GetTime() - self.received_at)))
            if time == shown then return end
            shown = time
            self:Label("revivalClock", time == 0 and "等待服务器确认" or "还需 " .. duration(time),
                18, 158, -135, 670, C.gold)
            self:Meter("revival", 158, -161, 524, 1 - time / math.max(1, entry.seconds), C.teal)
        end
        self.update_revival()
    else
        self:Label("revivalClock", ready and "已完成" or "需要 " .. duration(entry.seconds),
            18, 158, -135, 670, C.gold)
    end
    if ready then
        local reason = entry.can_claim == false and (entry.claim_reason ~= "" and entry.claim_reason or "正在处理，请稍候。") or nil
        self:Button("revivalClaim", "领取伙伴球", 158, -211, 344, 45,
            not reason and choose(self, "revive_claim", entry.id, "") or nil, true, "sphere_full",
            reason or "领到背包，不会重复收费。")
    else
        local function pay()
            self.pending = { message = "消耗所列材料复活" .. entry.name .. "？需要 " .. duration(entry.seconds) .. "。",
                operation = "revive_start", palid = entry.id, stationid = "", cost = entry.cost_text }
            self:Render()
        end
        self:Button("revivalPay", healing and "正在复活" or "支付并复活", 158, -211, 344, 45,
            canStart and pay or nil, canStart, "heart", missing or (healing and "已扣材料，完成后可领取伙伴球。" or "确认费用后开始复活。"))
    end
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
    pages.warehouse, pages.history, pages.battle, pages.revival = warehouse, history, battle, revival
end
