local Screen = require("widgets/screen")
local Widget = require("widgets/widget")
local Portrait = require("widgets/pcportrait")
local ImageButton = require("widgets/imagebutton")
local Image = require("widgets/image")
local network = require("palcraft/network")
local UI = require("palcraft/forgeui")
local C = UI.colors
local species = require("palcraft/species")
local pages = require("screens/pc_managementpages")
local nav = {
    { "营地", "terminal", { "base", "营地总览" }, { "upgrade", "基地升级" } },
    { "伙伴", "paw", { "pals", "伙伴手册" }, { "locator", "伙伴定位" }, { "revival", "伙伴复活" } },
    { "工作", "workpost", { "jobs", "工作分配" }, { "areas", "工作区域" }, { "advanced", "高级分工" } },
    { "物资", "storage", { "warehouse", "仓储" }, { "supply", "生产计划" }, { "history", "七天账本" } },
    { "管理", "gear", { "welfare", "生活保障" }, { "battle", "战备" }, { "members", "成员档案" } },
}
local NORMAL, ACTIVE, WARN = {.76,.79,.84,1}, {1,.92,.68,1}, {1,.56,.46,1}

local function selected(list, id)
    for i, value in ipairs(list) do
        if value.id == id then return value, i end
    end
    return list[1], 1
end

local ManagementScreen = Class(Screen, function(self, snapshot)
    Screen._ctor(self, "PalCraftManagement")
    self.root = self:AddChild(Widget("root"))
    self.root:SetHAnchor(ANCHOR_MIDDLE)
    self.root:SetVAnchor(ANCHOR_MIDDLE)
    self.root:SetScaleMode(SCALEMODE_PROPORTIONAL)
    local shade = self.root:AddChild(Image("images/global.xml", "square.tex"))
    shade:SetSize(3000, 1800)
    shade:SetTint(0, 0, 0, .68)
    UI.Image(self.root, "frame", 0, 0, 1160, 680)
    self.content = self.root:AddChild(Widget("management"))
    self.controls = {}
    self.page, self.pal_page, self.station_page = "base", 1, 1
    self.member_page, self.workshop_page, self.archive_page, self.alert_page = 1, 1, 1, 1
    self.locator_page = 1
    self:UpdateSnapshot(snapshot)
    if ThePlayer ~= nil then
        self.refresh_task = ThePlayer:DoPeriodicTask(3, function()
            if TheFrontEnd:GetActiveScreen() == self and GetTime() >= (self.next_refresh or 0) then
                self:Send("refresh")
            end
        end)
    end
end)

-- Reconcile named controls in place so a snapshot cannot steal focus or reset a profile tab.
function ManagementScreen:Keep(key, create)
    local control = self.controls[key]
    if control == nil then
        control = create()
        self.controls[key] = control
    end
    control.pc_generation = self.generation
    return control
end

function ManagementScreen:Label(key, value, size, x, y, width, color, height)
    local text = self:Keep("t" .. key, function()
        local label = UI.Label(self.content, "", size, x, y, width, height, color)
        if height ~= nil then label:EnableWordWrap(true) end
        return label
    end)
    text:SetPosition(x, y)
    if text.pc_color ~= color then text:SetColour(unpack(color or C.cream)) text.pc_color = color end
    if text.pc_value ~= value then text:SetString(tostring(value)) text.pc_value = value end
    return text
end

function ManagementScreen:Image(key, asset, x, y, w, h)
    local image = self:Keep("i" .. key, function() return UI.Image(self.content, asset, x, y, w, h) end)
    if image.pc_asset ~= asset then
        image:SetTexture(UI.atlas, UI.tex(asset))
        image:SetSize(w, h or w)
        image.pc_asset = asset
    end
    image:SetPosition(x, y)
end

function ManagementScreen:Meter(key, x, y, width, ratio, color)
    for i = 1, 2 do
        local w = i == 1 and width or math.max(.1, width * math.max(0, math.min(ratio, 1)))
        local bar = self:Keep("m" .. key .. i, function()
            local image = self.content:AddChild(Image("images/global.xml", "square.tex"))
            image:SetClickable(false)
            return image
        end)
        bar:SetTint(unpack(i == 1 and C.ink or color))
        bar:SetSize(w, i == 1 and 8 or 6)
        bar:SetPosition(x + (w - width) / 2, y)
    end
end

function ManagementScreen:Portrait(key, pal, x, y, size)
    local definition = species.Get(pal.species_id)
    if not definition then return self:Image(key, "paw", x, y, size) end
    local anchor = self:Keep("a" .. key, function()
        local viewport = self.content:AddChild(Widget("CrewPortrait"))
        viewport.portrait = viewport:AddChild(Portrait(definition, size, size))
        return viewport
    end)
    anchor.portrait:SetSpecies(definition)
    anchor:SetPosition(x, y)
end

function ManagementScreen:Button(key, label, x, y, w, h, click, active, icon, tip, texture)
    local asset = texture or (w <= 60 and "slot_iron" or "banner")
    local button = self:Keep("b" .. key, function()
        local tex = UI.tex(asset)
        local item = self.content:AddChild(ImageButton(UI.atlas, tex, tex, tex, tex, tex))
        item.scale_on_focus = false
        item:ForceImageSize(w, h)
        item:SetImageFocusColour(1, 1, 1, 1)
        item:SetImageDisabledColour(.52, .54, .56, .8)
        item:SetOnClick(function() if item.pc_action then item.pc_action() end end)
        if icon then item.pc_icon = UI.Image(item, icon, 17 - w / 2, 0, math.min(28, h - 6)) end
        local size = h < 36 and 17 or 20
        item.pc_caption = UI.Label(item, "", size, icon and 14 or 0, 0, w - (icon and 34 or 5), h, C.cream)
        return item
    end)
    button:SetPosition(x, y)
    button.pc_action = click
    UI.Available(button, click ~= nil, tip)
    if icon and button.pc_icon_key ~= icon then
        button.pc_icon:SetTexture(UI.atlas, UI.tex(icon))
        button.pc_icon:SetSize(math.min(28, h - 6), math.min(28, h - 6))
        button.pc_icon_key = icon
    end
    local tint = active == "danger" and WARN or (active and ACTIVE or NORMAL)
    if tint ~= button.pc_tint then button:SetImageNormalColour(unpack(tint)) button.pc_tint = tint end
    local color = not click and C.muted or (active == "danger" and C.red or active and C.gold or C.cream)
    button.pc_caption:SetColour(unpack(color))
    if button.pc_value ~= label then button.pc_caption:SetString(label) button.pc_value = label end
    return button
end

function ManagementScreen:Pager(field, list, count, x, y)
    local total = math.max(1, math.ceil(#list / count))
    self[field] = math.max(1, math.min(self[field] or 1, total))
    if total > 1 then
        local function step(delta)
            return function()
                self[field] = (self[field] - 1 + delta) % total + 1
                self.pending = nil
                self:Render()
            end
        end
        self:Button(field .. "_prev", "<", x - 55, y, 32, 30, step(-1), false, nil, "上一页")
        self:Label(field, self[field] .. " / " .. total, 18, x, y, 66)
        self:Button(field .. "_next", ">", x + 55, y, 32, 30, step(1), false, nil, "下一页")
    end
    return (self[field] - 1) * count
end

function ManagementScreen:IsOwner()
    return ThePlayer ~= nil and ThePlayer.userid == self.snapshot.owner
end

function ManagementScreen:Navigate(page, pal)
    self.pick_sign = nil
    self.carrier_area, self.awaiting_source = nil, nil
    self.work_plan = page == "jobs" and pal and { id = pal.id } or nil
    self.page, self.pending = page, nil
    self.facility_jobs, self.area_action, self.rename_box = false, nil, nil
    self.area_picker_page = 1
    if pal then self.selected_pal = pal.id end
    local current, idx = selected(self.snapshot.pals, self.selected_pal)
    self.pal_page = math.ceil(idx / (page == "advanced" and 7 or (page == "pals" or page == "jobs") and 6 or 8))
    if page == "advanced" and pal and current and current.station_id and not current.duty.zone_id then
        local _, station_index = selected(self.snapshot.stations, current.station_id)
        self.selected_station, self.station_page = current.station_id, math.ceil(station_index / 6)
    end
    self:Render()
end

function ManagementScreen:PickCarrier(id)
    self.carrier_area, self.carrier_page, self.pending = id, 1, nil
    self:Render()
end

function ManagementScreen:Send(operation, palid, stationid)
    if network.Send then
        if operation == "work_plan" then self.work_plan = nil end
        if operation == "route_source" then
            if self.work_plan then self.work_plan.transport = nil end
            self.area_action = nil
            self.awaiting_source = palid ~= "" and { id = stationid, box = palid } or nil
        elseif operation == "route_assign" or operation == "route_unassign" then
            self.carrier_area = nil
        end
        if operation ~= "refresh" then
            self.pending = nil
            self.next_refresh = GetTime() + 1
        end
        network.Send(self.snapshot.id, operation, palid or self.selected_pal or "", stationid or self.selected_station or "")
    end
end

function ManagementScreen:Confirm(message, operation, palid, stationid)
    self.pending = { message = message, operation = operation, palid = palid or "", stationid = stationid or "" }
    self:Render()
end

function ManagementScreen:UpdateSnapshot(snapshot)
    self.snapshot = snapshot
    if self.awaiting_source and snapshot.message then
        for _, area in ipairs(snapshot.routes) do
            if area.id == self.awaiting_source.id and area.source == self.awaiting_source.box
                and #area.haulers == 0 and self:IsOwner() then
                self.carrier_area, self.carrier_page = area.id, 1
            end
        end
        self.awaiting_source = nil
    end
    self.received_at = GetTime()
    local pal = selected(snapshot.pals, self.selected_pal)
    local station = selected(snapshot.stations, self.selected_station)
    self.selected_pal = pal and pal.id
    self.selected_station = station and station.id
    if snapshot.message then
        self.notice, self.notice_until = snapshot.message, GetTime() + 4
    end
    self:Render()
end

function ManagementScreen:OnUpdate(dt)
    if self.page == "revival" and self.update_revival then self.update_revival() end
    return ManagementScreen._base.OnUpdate(self, dt)
end

function ManagementScreen:Render()
    local data, support = self.snapshot, self.snapshot.support
    self.generation = (self.generation or 0) + 1
    self:Image("logo", "terminal", -500, 282, 60)
    self:Label("title", "暗影工坊", 32, -378, 285, 168, C.gold)
    self:Label("level", "营地 " .. data.level .. " 级", 19, -245, 294, 110, C.muted)
    self:Label("followers", "随行 " .. data.followers .. " / " .. data.follower_limit, 16, -245, 269, 110, C.teal)
    self:Image("people", "paw", -113, 282, 30)
    self:Label("people", "驻守 " .. data.report.workers .. " / " .. data.worker_limit, 20, -38, 282, 118)
    self:Image("points", "cargo", 70, 282, 32)
    self:Label("points", "后勤 " .. support.used .. " / " .. support.capacity, 20, 149, 282, 125)
    self:Image("food", "ration", 251, 282, 30)
    local days = support.daily_consumption > 0 and string.format("约 %.1f 天", support.food_days) or "暂无消耗"
    self:Label("food", "饲料 " .. days, 20, 353, 282, 166, C.teal)
    self:Button("close", "×", 506, 282, 42, 42, function() TheFrontEnd:PopScreen(self) end, false, nil, "关闭经营中心")
    for i, entry in ipairs(nav) do
        local active = false
        for j = 3, #entry do if entry[j][1] == self.page then active = true end end
        local page = entry[3][1]
        local x = -429 + (i - 1) * 214
        self:Button("tab" .. i, entry[1], x, 240, 207, 34, function() self:Navigate(page) end, active, entry[2])
        if active then
            for j = 3, #entry do
                local key, label = entry[j][1], entry[j][2]
                local sx = (j - 3 - (#entry - 3) / 2) * 239
                self:Button("sub" .. key, label, sx, 205, 231, 30, function() self:Navigate(key) end,
                    self.page == key, nil, pages.hints[key])
            end
        end
    end
    local area = self.carrier_area and selected(data.routes, self.carrier_area)
    if area and area.id == self.carrier_area and area.bound and self:IsOwner() then
        require("screens/pccarrierpicker")(self, data, area)
    else
        if self.carrier_area then self.carrier_area, self.pending = nil, nil end
        pages[self.page](self, data, selected(data.pals, self.selected_pal), selected(data.stations, self.selected_station))
    end
    local action = self.pending
    if action then
        self:Label("confirm", action.message, 19, -127, -285, 770, C.red)
        self:Button("confirm", "确认", 338, -285, 116, 38, function()
            self:Send(action.operation, action.palid, action.stationid)
            self:Render()
        end, "danger")
        self:Button("cancel", "取消", 467, -285, 116, 38, function() self.pending = nil self:Render() end)
    else
        local notice = self.notice and GetTime() <= self.notice_until and self.notice or pages.hints[self.page]
        self:Label("notice", notice, 18, 0, -285, 1030, C.gold)
    end
    for key, item in pairs(self.controls) do
        if item.pc_generation ~= self.generation then
            item:Kill()
            self.controls[key] = nil
        end
    end
end

function ManagementScreen:OnControl(control, down)
    if ManagementScreen._base.OnControl(self, control, down) then return true end
    if not down and (control == CONTROL_CANCEL or control == CONTROL_PAUSE) then
        if self.carrier_area and not self.pending then
            self:PickCarrier(nil)
        elseif self.work_plan and not self.pending then
            self.controls.bplanBack.pc_action()
        elseif self.pick_sign and not self.pending then
            self.pick_sign = nil
            self:Render()
        elseif self.rename_box then
            self.rename_box = nil
            self:Render()
        elseif self.pending or self.area_action then
            if self.pending then self.pending = nil else self.area_action = nil end
            self:Render()
        else TheFrontEnd:PopScreen(self) end
        return true
    end
end
function ManagementScreen:OnDestroy()
    if self.refresh_task then self.refresh_task:Cancel() end
    ManagementScreen._base.OnDestroy(self)
end
return ManagementScreen
