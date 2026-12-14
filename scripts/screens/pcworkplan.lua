local C = require("palcraft/forgeui").colors
local catalog = require("palcraft/career_data")
local species = require("palcraft/species")
local orders = require("palcraft/work_plan")

local function find(list, id)
    for _, item in ipairs(list) do if item.id == id then return item end end
end

local function roster(self, data)
    self:Label("planCrew", "谁去工作？", 25, -391, 156, 280, C.gold)
    local offset = self:Pager("pal_page", data.pals, 6, 391, 156)
    if #data.pals == 0 then
        self:Label("planEmpty", "先把伙伴放到监工台附近。", 24, 0, 0, 700, C.cream)
    end
    for i = 1, 6 do
        local pal = data.pals[offset + i]
        if pal then
            local key = "planPal" .. i
            local x, y = i % 2 == 1 and -267 or 267, 65 - math.floor((i - 1) / 2) * 120
            local alert = pal.entry_block or pal.hunger < 30 or pal.sanity < 20 or pal.fighting
            self:Button(key, "", x, y, 520, 113, function()
                self:Navigate("jobs", pal)
            end, alert and "danger" or self.selected_pal == pal.id, nil, pal.entry_block or pal.status, "panel")
            self:Portrait(key, pal, x - 193, y + 3, 92)
            self:Label(key .. "Name", pal.name .. "  /  " .. pal.species, 21, x + 52, y + 31, 367, C.gold)
            self:Label(key .. "Job", pal.station, 17, x + 52, y + 6, 366, C.cream)
            self:Label(key .. "State", pal.entry_block or pal.status, 17, x + 52, y - 21, 370, alert and C.red or C.teal, 36)
            self:Meter(key .. "HP", x + 52, y - 43, 290, pal.health / math.max(1, pal.maxhealth), C.red)
        end
    end
end

local function help(self, pal)
    local status = pal.status_id
    local page, title
    if pal.entry_block then page, title = "upgrade", "查看驻守名额和后勤"
    elseif status == "combat" or pal.fighting then page, title = "locator", "查看伙伴位置"
    elseif status == "no_food" or pal.hunger < 30 then page, title = "supply", "查看饲料生产"
    elseif status == "maintenance" or status == "storage_full" then page, title = "warehouse", "检查仓库"
    elseif status == "wood_target" then page, title = "advanced", "调整木材目标"
    elseif status == "blocked" or status == "no_target" then page, title = "areas", "检查工作区域"
    elseif pal.sanity < 20 or status == "broken" then
        self:Button("planRest", "安排休养", -357, -203, 269, 39, function()
            self:Send("recover", pal.id, "")
        end, true, "bed", "先回家休息，恢复后再工作。")
        return
    else page, title = "advanced", "高级分工" end
    self:Button("planHelp", title, -357, -203, 269, 39, function() self:Navigate(page, pal) end, false, "paw")
end

return function(self, data)
    local plan = self.work_plan
    local pal = plan and find(data.pals, plan.id)
    if not pal then
        if plan then self.work_plan, self.pending = nil, nil end
        return roster(self, data)
    end
    local area = plan.site and find(data.routes, plan.site)
    if plan.site and (not area or not area.bound) then
        plan.site, plan.transport, self.pending, area = nil, nil, nil, nil
        self.notice, self.notice_until = "这块木牌已解除绑定，请重新选择工作范围。", GetTime() + 5
    end
    local boxes = data.logistics.warehouses
    local function back()
        self.pending = nil
        if plan.transport then plan.transport = nil
        elseif plan.site then plan.site = nil
        elseif plan.role then plan.role = nil
        else self.work_plan = nil end
        self:Render()
    end
    self:Button("planBack", "上一步", -440, 157, 180, 37, back, false, nil, "返回上一步，不会改动分工。")
    self:Button("planProfile", "伙伴详情", -243, 157, 171, 37, function() self:Navigate("pals", pal) end)
    local title = plan.transport and "运送方式" or area and "基地收货箱" or plan.role and "工作范围" or "选择工作"
    self:Label("planTitle", title, 24, 98, 157, 460, C.gold)
    self:Image("planInfo", "panel", -357, -53, 349, 376)
    self:Portrait("planDetail", pal, -357, 67, 114)
    self:Label("planName", pal.name .. "  /  " .. pal.species, 22, -357, -7, 306, C.gold)
    self:Label("planNeeds", "生命 " .. pal.health .. "   饱食 " .. pal.hunger .. "   理智 " .. pal.sanity,
        17, -357, -43, 307, C.cream)
    self:Label("planStatus", pal.entry_block or pal.status, 18, -357, -87, 297, pal.entry_block and C.red or C.teal, 51)
    self:Label("planSummary", plan.role and ((catalog.RoleNames[plan.role] or "自动分工") .. "  /  "
        .. (area and area.name or "待选范围")) or pal.station, 18, -357, -144, 298, C.gold, 50)
    help(self, pal)
    local function submit(target, box)
        local payload = orders.Encode(plan.role, pal, target, box and box.id)
        local warning = pal.station_id and not pal.duty.zone_id and "将解除原固定设施安排。" or ""
        if box then warning = warning .. "「" .. target.name .. "」全体伙伴改送「" .. box.name .. "」。" end
        if warning ~= "" then
            self:Confirm(warning, "work_plan", pal.id, payload)
        else
            self:Send("work_plan", pal.id, payload)
            self:Render()
        end
    end
    local function option(key, i, name, icon, detail, action, active, disabled)
        local y = 99 - (i - 1) * 60
        local reason = disabled or pal.entry_block
        self:Button("plan" .. key, name, -16, y, 275, 48, not reason and action or nil, active, icon, reason or detail)
        self:Label("planHint" .. key, detail, 17, 329, y, 385, active and C.teal or C.cream, 52)
    end
    if not plan.role then
        local i = 0
        for _, id in ipairs(catalog.Roles) do
            local role = id
            local level = species.Get(pal.species_id).skills[role]
            if level and level > 0 then
                i = i + 1
                option("Role" .. i, i, catalog.RoleNames[role] .. "  Lv." .. level, role,
                    catalog.JobHints[role] or "保卫营地，需要战备物资。", function()
                        plan.role, self.plan_area_page = role, 1
                        self:Render()
                    end, pal.duty.role == role)
            end
        end
        option("Auto", i + 1, "自动分工", "terminal", "按需要接手擅长的工作。", function()
            plan.role, self.plan_area_page = "auto", 1
            self:Render()
        end, pal.duty.mode == "auto")
    elseif not area then
        option("Base", 1, "基地范围", "terminal", "半径 " .. data.base_tiles .. " 格，自动入库。点击派工。",
            function() submit(nil) end, not pal.duty.zone_id)
        local first = self:Pager("plan_area_page", data.routes, 4, 425, 157)
        for i = 1, 4 do
            local site = data.routes[first + i]
            if site then
                local reason = not site.bound and "请基地主人在「工作区域」绑定这块木牌。" or nil
                local detail = site.location .. " " .. site.distance .. "格，半径 " .. site.radius_tiles .. "格"
                if site.forest_mode == "protect" then detail = detail .. "，区内禁伐" end
                option("Area" .. i, i + 1, site.name, "workpost", reason or detail, function()
                    plan.site, self.plan_box_page = site.id, 1
                    self:Render()
                end, site.id == pal.duty.zone_id, reason)
            end
        end
        self:Button("planBind", "管理木牌", 10, -208, 232, 39, function() self:Navigate("areas", pal) end,
            false, "workpost", "绑定、改名或调整半径。离开时不提交本次派工。")
        self:Label("planBindTip", "野外作业先立木牌，再绑定营地。", 17, 330, -208, 382, C.muted)
    elseif plan.transport then
        option("Direct", 1, "采集伙伴自己送", "cargo", "采集后直接送回基地，原箱物资保留。", function()
            self:Confirm("全区改为采集伙伴自己送回基地？", "route_source", "", area.id)
        end, not area.source)
        local sources = area.sources or {}
        local first = self:Pager("plan_source_page", sources, 4, 425, 157)
        for i = 1, 4 do
            local box = sources[first + i]
            if box then
                option("Source" .. i, i + 1, box.name, "storage", "交给同区专职搬运 · " .. box.location .. " " .. box.distance .. " 格", function()
                    self:Confirm("全区改用「" .. box.name .. "」交接？允许搬运伙伴取走超过保留量的可运物品。", "route_source", box.id, area.id)
                end, box.id == area.source)
            end
        end
        self:Label("planSourceHelp", "林场木牌旁 3 格内放自己的木箱或龙鳞箱。基地收货箱旁不用立牌。", 17, 183, -208, 650, C.gold, 50)
    else
        local current = find(boxes, area.destination)
        local label = current and current.name or area.destination and "原收货箱已失效" or "自动入库"
        option("Keep", 1, "沿用并派工", "cargo", "当前：" .. label, function() submit(area) end, true)
        local first = self:Pager("plan_box_page", boxes, 4, 425, 157)
        for i = 1, 4 do
            local box = boxes[first + i]
            if box then
                local selected = box.id == area.destination
                local reason = not self:IsOwner() and "只有基地主人能改收货箱，请点「沿用并派工」。"
                    or selected and "已选中，点「沿用并派工」。" or nil
                option("Box" .. i, i + 1, box.name, "storage",
                    box.filter_name .. "  /  已用 " .. box.used .. "/" .. box.slots .. " 格",
                    function() submit(area, box) end, selected, reason)
            end
        end
        if area.remote then
            self:Button("planTransport", "运送方式", 10, -208, 232, 39, self:IsOwner() and function()
                plan.transport, self.plan_source_page = true, 1
                self:Render()
            end or nil, false, "cargo", self:IsOwner() and area.source_hint or "请基地主人调整运送方式。")
            if area.source and self:IsOwner() then
                self:Button("planCarrier", "谁来搬", 211, -208, 135, 39, function() self:PickCarrier(area.id) end, false, "haul")
            end
            self:Label("planShared", area.source_label or "自己送回基地", 17, 409, -208, 238, C.gold)
        else
            self:Label("planShared", "同一块木牌共用收货箱。只有基地主人能改。", 18, 183, -208, 650, C.gold)
        end
    end
end
